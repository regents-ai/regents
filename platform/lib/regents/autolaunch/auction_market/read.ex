defmodule Regents.Autolaunch.AuctionMarket.Read do
  @moduledoc false
  require Logger
  alias Regents.Autolaunch.Auction.MarketState

  alias Regents.Autolaunch.{AuctionFigures, AuctionSnapshot, Lab, LabAbi, LabPositions}
  alias Regents.Autolaunch.{LabRpc, Pool}

  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Launchpad
  alias Regents.Autolaunch.Stocks.Amounts
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

  @token_decimals 18

  def venues do
    for {lab, kind} <- [{Lab, :agent}, {StocksLab, :stocks}, {RobinhoodLab, :stocks}],
        {:ok, cfg} <- [lab.current()],
        uniq: true,
        do: {cfg.chain_id, kind}
  end

  def venue(%{chain_id: chain, kind: kind}) do
    cond do
      RobinhoodLab.chain?(chain) ->
        venue(:robinhood, RobinhoodLab.current(), chain, &RobinhoodLab.rpc_opts/1)

      kind == :stocks ->
        venue(:stocks, StocksLab.current(), chain, &StocksLab.rpc_opts(&1, "auction market"))

      true ->
        venue(:agent, Lab.current(), chain, &Lab.rpc_opts(&1, "auction market"))
    end
  end

  def head(%{venue: :agent}) do
    with {:ok, _, block, _} <- LabRpc.current([:strategy]),
         do: {:ok, %{block: block, clock: block.number}}
  end

  def head(%{venue: :stocks, opts: opts}) do
    with {:ok, block} <- Rpc.latest_block(opts), do: {:ok, %{block: block, clock: block.number}}
  end

  def head(%{venue: :robinhood}), do: Launchpad.head()

  def snapshot(%{venue: v, config: cfg, opts: opts}, %{block: block}, auction, ladder)
      when v in [:agent, :stocks] do
    addr = auction.auction_address
    abi = Map.fetch!(cfg.abis, "auction")
    {price, dec} = units(v, auction)

    with {:ok, pad} <- launchpad(v, cfg, auction),
         :ok <- LabRpc.ensure_contract(addr, block, opts),
         {:ok, f} <- figures(abi, addr, block, opts),
         {:ok, terms} <- AuctionFigures.read_terms(auction, price, block, opts),
         {:ok, lc, pq} <- launch(pad, cfg, auction, block, opts),
         state = MarketState.observed(lc, block.number, f.start_block, f.end_block),
         {:ok, pos} <- positions(abi, auction, f, block, opts),
         {:ok, page} <- page(auction, state, cfg, block, opts, ladder) do
      raised = Rpc.format_units(f.raised, dec)

      {:ok,
       %{
         block: block,
         state: state,
         current_clearing_price: price.(f.clearing),
         minimum_reached: f.minimum_reached,
         currency_raised: raised,
         terms: terms,
         positions: pos,
         price_quote: pq,
         market: %{
           start_block: f.start_block,
           end_block: f.end_block,
           claim_block: f.claim_block,
           currency_raised: raised,
           remaining_supply: Rpc.format_units(f.remaining, @token_decimals),
           price_quote: pq
         },
         page: page
       }}
    end
  end

  def snapshot(%{venue: :robinhood}, head, auction, _) do
    dec = auction.quote_token_decimals
    price = &Amounts.format_cca_price(&1, dec, @token_decimals)

    with {:ok, m} <- Launchpad.market(head, auction),
         {:ok, terms} <- Launchpad.terms(head, auction, price) do
      raised = Rpc.format_units(m.currency_raised, dec)
      pq = pool_price(head, auction, m.pool)

      {:ok,
       %{
         block: head.block,
         state: MarketState.observed(m.lifecycle, head.clock, m.start_block, m.end_block),
         current_clearing_price: price.(m.clearing_price_q96),
         minimum_reached: m.minimum_reached,
         currency_raised: raised,
         terms: terms,
         positions: [],
         price_quote: pq,
         market: %{
           start_block: m.start_block,
           end_block: m.end_block,
           claim_block: nil,
           currency_raised: raised,
           remaining_supply: nil,
           price_quote: pq
         },
         page: nil
       }}
    end
  end

  defp venue(v, {:ok, %{chain_id: c} = cfg}, c, opts),
    do: {:ok, %{venue: v, config: cfg, opts: opts.(cfg)}}

  defp venue(_, _, _, _), do: {:error, :chain_unavailable}
  defp pool_price(_, _, nil), do: nil

  defp pool_price(head, auction, pool) do
    case Launchpad.price_quote(head, pool, auction.quote_token_decimals) do
      {:ok, pq} ->
        pq

      {:error, r} ->
        Logger.warning("Pool price for auction #{auction.id} not read: #{inspect(r)}")
        nil
    end
  end

  defp positions(abi, auction, %{end_block: eb} = f, block, opts) do
    if block.number >= eb do
      with {:ok, rows} <- LabPositions.positions(auction.id) do
        LabPositions.read(
          abi,
          rows,
          auction.auction_address,
          Map.take(f, [:end_block, :claim_block]),
          block,
          opts
        )
      end
    else
      {:ok, []}
    end
  end

  defp page(auction, state, cfg, block, opts, ladder) do
    state = MarketState.join(auction.state, state)
    pool = Pool.read_at(%{auction | state: state}, cfg, block, opts, history?: false)

    case AuctionSnapshot.page(auction, state, pool, block, opts, ladder) do
      {:ok, p} ->
        if not p.ladder.complete?,
          do: :telemetry.execute([:autolaunch, :auction_page, :ladder_stopped], %{count: 1}, %{})

        {:ok, p}

      {:error, r} ->
        Logger.warning("Page of auction #{auction.id} not read: #{inspect(r)}")
        {:ok, :unread}
    end
  end

  defp figures(abi, addr, block, opts) do
    u = &Rpc.call_uint(addr, LabAbi.encode(abi, &1, []), block, opts)

    with {:ok, sb} <- u.("startBlock()"),
         {:ok, eb} <- u.("endBlock()"),
         {:ok, cb} <- u.("claimBlock()"),
         {:ok, min_r} <- Rpc.call_bool(addr, LabAbi.encode(abi, "isGraduated()", []), block, opts),
         {:ok, clr} <- u.("clearingPrice()"),
         {:ok, rsd} <- u.("currencyRaised()"),
         {:ok, rem_s} <- u.("remainingSupply()") do
      {:ok,
       %{
         start_block: sb,
         end_block: eb,
         claim_block: cb,
         minimum_reached: min_r,
         clearing: clr,
         raised: rsd,
         remaining: rem_s
       }}
    end
  end

  defp units(:agent, _), do: {&Lab.format_price/1, @token_decimals}

  defp units(:stocks, %{quote_token_decimals: d}),
    do: {&Amounts.format_cca_price(&1, d, @token_decimals), d}

  defp launchpad(:agent, cfg, a) do
    with {:ok, c} <- Lab.contracts(cfg, a.contracts_version), do: {:ok, {:strategy, c}}
  end

  defp launchpad(:stocks, cfg, a), do: StocksLab.contracts(cfg, a.contracts_version)

  defp launch({:strategy, c}, cfg, a, block, opts) do
    with {:ok, d} <-
           LabRpc.words(
             c,
             :strategy,
             "distribution(address)",
             [a.auction_address],
             LabAbi.distribution_words(),
             block,
             opts
           ),
         {:ok, pq} <- Pool.agent_price_quote(cfg, d, block, opts),
         do: {:ok, LabAbi.distribution(d).lifecycle, pq}
  end

  defp launch(c, cfg, a, block, opts) do
    abi = c.abis["launchpad"]

    with {:ok, id} <-
           Rpc.call_uint(
             c.launchpad,
             LabAbi.encode(abi, "launchIdOfAuction(address)", [a.auction_address]),
             block,
             opts
           ),
         {:ok, w} <-
           Rpc.call_words(
             c.launchpad,
             LabAbi.encode(abi, "launches(uint256)", [id]),
             block,
             c.record_words,
             opts
           ),
         rec = StocksLabAbi.record(c, w),
         {:ok, pq} <- Pool.stocks_price_quote(cfg, rec, a.quote_token_decimals, block, opts),
         do: {:ok, rec.lifecycle, pq}
  end
end
