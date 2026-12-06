defmodule Regents.Autolaunch.Exposure.Chain do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Exposure.Ledger
  alias Regents.Autolaunch.Lab

  @statuses %{0 => :pending, 1 => :active, 2 => :ended}
  @end_reasons %{
    0 => nil,
    1 => :maturity,
    2 => :overnight_depleted,
    3 => :session_depleted,
    4 => :missing_print
  }
  @record_delay 3_600

  @head_specs [
    {:asset, "asset()", :address},
    {:overnight, "overnight()", :address},
    {:session, "session()", :address},
    {:oracle, "oracle()", :address},
    {:feed_id, "feedId()", :word_hex},
    {:terms_hash, "termsHash()", :word_hex},
    {:max_report_delay, "maxReportDelay()", :uint},
    {:deposit_cap, "depositCap()", :uint},
    {:boundary_count, "boundaryCount()", :uint},
    {:status, "status()", {:enum, @statuses}},
    {:end_reason, "endReason()", {:enum, @end_reasons}},
    {:settled, "settled()", :uint},
    {:price, "lastPriceWad()", :uint},
    {:night, "overnightLedgerWad()", :uint},
    {:accounted, "accountedAssets()", :uint}
  ]

  def latest(lab) do
    opts = Lab.rpc_opts(lab, "autolaunch exposure")
    with {:ok, block} <- Rpc.latest_block(opts), do: {:ok, block, opts}
  end

  def series(address, config, block, opts) do
    with {:ok, head} <- read_head(address, block, opts),
         {:ok, details} <- read_details(address, head, config, block, opts),
         {:ok, prints, pools} <- read_prints_and_pools(head, details, config, block, opts) do
      terms =
        head
        |> Map.take([:asset, :oracle, :feed_id, :terms_hash, :max_report_delay, :deposit_cap])
        |> Map.merge(
          Map.take(details, [:boundaries, :feed, :phase, :stock, :overnight, :session])
        )

      state = %{
        status: head.status,
        end_reason: head.end_reason,
        settled: head.settled,
        price: head.price,
        night: head.night,
        day: head.price - head.night,
        accounted: head.accounted,
        held: details.held,
        supply: %{overnight: details.overnight_supply, session: details.session_supply}
      }

      {:ok,
       terms
       |> Map.merge(state)
       |> Map.merge(%{
         address: address,
         block: block.number,
         now: block.timestamp,
         prints: prints,
         next: next(terms, state, block),
         pools: pools
       })}
    end
  end

  defp read_head(address, block, opts) do
    reads = for {_k, sig, _t} <- @head_specs, do: {address, Call.encode(sig, [])}
    specs = for {k, _sig, t} <- @head_specs, do: {k, t}

    with {:ok, answers} <- Multicall.read(reads, block, opts),
         do: DefiCodec.decode_map(answers, specs, :refused)
  end

  defp read_details(address, head, config, block, opts) do
    boundary_reads =
      for i <- 0..(head.boundary_count - 1)//1,
          do: {address, Call.encode("boundaries(uint256)", [i])}

    meta_reads =
      [
        {head.oracle, Call.encode("feed()", [])},
        {head.oracle, Call.encode("phase()", [])}
      ] ++
        token_reads(head.asset) ++
        token_reads(head.overnight) ++
        token_reads(head.session) ++
        [
          {head.asset, Abi.encode_erc20("balance_of", [address])},
          {head.overnight, Call.encode("totalSupply()", [])},
          {head.session, Call.encode("totalSupply()", [])},
          pool_call(config, head.overnight),
          pool_call(config, head.session)
        ]

    meta_specs = [
      {:feed, :address},
      {:phase, :uint},
      {:s_sym, :string},
      {:s_name, :string},
      {:s_dec, :uint},
      {:o_sym, :string},
      {:o_name, :string},
      {:o_dec, :uint},
      {:e_sym, :string},
      {:e_name, :string},
      {:e_dec, :uint},
      {:held, :uint},
      {:overnight_supply, :uint},
      {:session_supply, :uint},
      {:overnight_pool, :optional_address},
      {:session_pool, :optional_address}
    ]

    with {:ok, answers} <- Multicall.read(boundary_reads ++ meta_reads, block, opts),
         {boundary_raws, meta_raws} = Enum.split(answers, head.boundary_count),
         {:ok, boundaries} <- DefiCodec.each(boundary_raws, &DefiCodec.uint(&1, :refused)),
         {:ok, m} <- DefiCodec.decode_map(meta_raws, meta_specs, :refused) do
      {:ok,
       %{
         boundaries: boundaries,
         feed: m.feed,
         phase: m.phase,
         stock: %{address: head.asset, symbol: m.s_sym, name: m.s_name, decimals: m.s_dec},
         overnight: %{address: head.overnight, symbol: m.o_sym, name: m.o_name, decimals: m.o_dec},
         session: %{address: head.session, symbol: m.e_sym, name: m.e_name, decimals: m.e_dec},
         held: m.held,
         overnight_supply: m.overnight_supply,
         session_supply: m.session_supply,
         overnight_pool: m.overnight_pool,
         session_pool: m.session_pool
       }}
    end
  end

  defp token_reads(addr),
    do: for(sig <- ~w|symbol() name() decimals()|, do: {addr, Call.encode(sig, [])})

  defp pool_call(config, token),
    do:
      {config.pool_factory,
       Call.encode("getPool(address,address,bool)", [token, config.usdc, false])}

  defp read_prints_and_pools(head, details, config, block, opts) do
    applied = details.boundaries |> Enum.take(head.settled) |> Enum.with_index()

    print_reads =
      Enum.flat_map(applied, fn {at, index} ->
        open? = rem(index, 2) == 1

        [
          {head.oracle, Call.encode("getPrint(bytes32,uint64,bool)", [head.feed_id, at, open?])},
          {head.oracle, Call.encode("sourceOf(uint64,bool)", [at, open?])}
        ]
      end)

    pool_specs = [
      {:overnight, details.overnight_pool, details.overnight},
      {:session, details.session_pool, details.session}
    ]

    existing = Enum.filter(pool_specs, fn {_leg, addr, _tok} -> not is_nil(addr) end)

    reserve_reads =
      Enum.map(existing, fn {_leg, addr, _tok} -> {addr, Call.encode("getReserves()", [])} end)

    with {:ok, answers} <- read_optional_batch(print_reads ++ reserve_reads, block, opts),
         {print_raws, reserve_raws} = Enum.split(answers, length(print_reads)),
         {:ok, recorded} <- decode_prints(applied, print_raws),
         {:ok, prices} <- decode_pool_prices(existing, reserve_raws, config.usdc) do
      steps = recorded |> Enum.map(& &1.price) |> Ledger.path()
      prints = Enum.zip_with(recorded, steps, &Map.merge(&1, Map.take(&2, [:night, :day])))

      pools =
        Map.new(pool_specs, fn {leg, addr, _} ->
          {leg, addr && %{address: addr, usdc_per_token: prices[leg]}}
        end)

      {:ok, prints, pools}
    end
  end

  def recorded(terms, at, index, block, opts) do
    open? = rem(index, 2) == 1

    reads = [
      {terms.oracle, Call.encode("getPrint(bytes32,uint64,bool)", [terms.feed_id, at, open?])},
      {terms.oracle, Call.encode("sourceOf(uint64,bool)", [at, open?])}
    ]

    with {:ok, [print_raw, source_raw]} <- Multicall.read(reads, block, opts),
         do: decode_print({{at, index}, [print_raw, source_raw]})
  end

  defp next(_terms, %{status: :ended}, _block), do: nil

  defp next(terms, state, block) do
    at = Enum.at(terms.boundaries, state.settled)

    %{
      index: state.settled,
      at: at,
      open?: rem(state.settled, 2) == 1,
      recordable_at: at + @record_delay,
      deadline: at + terms.max_report_delay,
      due?: block.timestamp >= at + @record_delay
    }
  end

  def pools(terms, config, block, opts) do
    reads = [pool_call(config, terms.overnight.address), pool_call(config, terms.session.address)]

    with {:ok, [on_raw, ses_raw]} <- Multicall.read(reads, block, opts),
         {:ok, on_pool} <- DefiCodec.optional_address(on_raw, :refused),
         {:ok, ses_pool} <- DefiCodec.optional_address(ses_raw, :refused) do
      specs = [{:overnight, on_pool, terms.overnight}, {:session, ses_pool, terms.session}]
      existing = Enum.filter(specs, fn {_leg, addr, _tok} -> not is_nil(addr) end)

      res_reads =
        Enum.map(existing, fn {_leg, addr, _tok} -> {addr, Call.encode("getReserves()", [])} end)

      with {:ok, raws} <- read_optional_batch(res_reads, block, opts),
           {:ok, prices} <- decode_pool_prices(existing, raws, config.usdc) do
        {:ok,
         Map.new(specs, fn {leg, addr, _} ->
           {leg, addr && %{address: addr, usdc_per_token: prices[leg]}}
         end)}
      end
    end
  end

  defp read_optional_batch([], _block, _opts), do: {:ok, []}
  defp read_optional_batch(reads, block, opts), do: Multicall.read(reads, block, opts)

  def holdings(series, wallet, block, opts) do
    reads = [
      {series.overnight.address, Abi.encode_erc20("balance_of", [wallet])},
      {series.session.address, Abi.encode_erc20("balance_of", [wallet])},
      {series.stock.address, Abi.encode_erc20("balance_of", [wallet])},
      {series.stock.address, Abi.encode_erc20("allowance", [wallet, series.address])}
    ]

    with {:ok, [overnight, session, stock, allowance]} <-
           DefiCodec.amounts(reads, block, opts, :refused) do
      {:ok,
       %{
         wallet: wallet,
         overnight: overnight,
         session: session,
         stock: stock,
         allowance: allowance,
         redeemable: redeemable(series, overnight, session)
       }}
    end
  end

  def redeemable(%{status: :ended} = series, overnight, session),
    do: %{overnight: overnight, session: session, paid: paid(series, overnight, session)}

  def redeemable(series, overnight, session) do
    pairs = min(overnight, session)
    %{overnight: pairs, session: pairs, paid: paid(series, pairs, pairs)}
  end

  def paid(series, overnight, session),
    do: series |> owed(overnight, session) |> Ledger.paid(series.held, series.accounted)

  def owed(_series, 0, 0), do: 0

  def owed(%{status: :ended} = series, overnight, session),
    do: Ledger.owed(overnight, session, series.price, series.night)

  def owed(_series, pairs, pairs), do: pairs

  def round_in_force(series, at, block, opts) do
    with {:ok, high} <- upper(series, 1, block, opts),
         {:ok, round} <- search(series, at, 0, high, block, opts),
         true <- round > 0 || {:error, :no_round},
         {:ok, updated_at} <- updated_at(series, round, block, opts),
         do: {:ok, %{round: round, updated_at: updated_at}}
  end

  defp upper(series, high, block, opts) do
    case updated_at(series, high, block, opts) do
      {:ok, 0} -> {:ok, high}
      {:ok, _} -> upper(series, high * 2, block, opts)
      error -> error
    end
  end

  defp search(_series, _at, low, high, _block, _opts) when high - low <= 1, do: {:ok, low}

  defp search(series, at, low, high, block, opts) do
    mid = low + div(high - low, 2)

    case updated_at(series, mid, block, opts) do
      {:ok, updated} when updated != 0 and updated <= at ->
        search(series, at, mid, high, block, opts)

      {:ok, _} ->
        search(series, at, low, mid, block, opts)

      error ->
        error
    end
  end

  defp updated_at(series, round, block, opts) do
    round_id = Bitwise.bsl(series.phase, 64) + round

    with {:ok, [_, _, _, updated_at, _]} <-
           Rpc.call_words(
             series.feed,
             Call.encode("getRoundData(uint80)", [round_id]),
             block,
             5,
             opts
           ),
         do: {:ok, updated_at}
  end

  def trade_position(series, config, leg, wallet, block, opts) do
    token = Map.fetch!(series, leg).address

    reads = [
      pool_call(config, token),
      {config.usdc, Abi.encode_erc20("balance_of", [wallet])},
      {config.usdc, Abi.encode_erc20("allowance", [wallet, config.router])},
      {token, Abi.encode_erc20("balance_of", [wallet])},
      {token, Abi.encode_erc20("allowance", [wallet, config.router])}
    ]

    specs = [
      {:pool, :optional_address},
      {:usdc, :uint},
      {:usdc_allowance, :uint},
      {:leg, :uint},
      {:leg_allowance, :uint}
    ]

    with {:ok, answers} <- Multicall.read(reads, block, opts),
         do: DefiCodec.decode_map(answers, specs, :refused)
  end

  def amount_out(pool, amount, token_in, block, opts) do
    with {:ok, [r0, r1, _]} <-
           Rpc.call_words(pool, Call.encode("getReserves()", []), block, 3, opts) do
      if r0 == 0 or r1 == 0,
        do: {:ok, nil},
        else:
          Rpc.call_uint(
            pool,
            Call.encode("getAmountOut(uint256,address)", [amount, token_in]),
            block,
            opts
          )
    end
  end

  def token_balance(token, holder, block, opts),
    do: Rpc.call_uint(token, Abi.encode_erc20("balance_of", [holder]), block, opts)

  defp decode_prints(applied, print_raws),
    do: applied |> Enum.zip(Enum.chunk_every(print_raws, 2)) |> DefiCodec.each(&decode_print/1)

  defp decode_print({{at, index}, [print_raw, source_raw]}) do
    with {:ok, [price, observed_at, finalized_at]} <- DefiCodec.words(print_raw, 3, :refused),
         {:ok, [round_id, updated_at]} <- DefiCodec.words(source_raw, 2, :refused) do
      {:ok,
       %{
         index: index,
         at: at,
         open?: rem(index, 2) == 1,
         price: price,
         observed_at: observed_at,
         finalized_at: finalized_at,
         round_id: round_id,
         updated_at: updated_at
       }}
    end
  end

  defp decode_pool_prices(existing, reserve_raws, usdc) do
    existing
    |> Enum.zip(reserve_raws)
    |> DefiCodec.each(fn {{leg, _addr, token}, raw} ->
      with {:ok, [r0, r1, _]} <- DefiCodec.words(raw, 3, :refused),
           do: {:ok, {leg, pool_price(token, usdc, r0, r1)}}
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      error -> error
    end
  end

  defp pool_price(token, usdc, r0, r1) do
    {held, dollars} =
      if String.downcase(token.address) < String.downcase(usdc), do: {r0, r1}, else: {r1, r0}

    if held > 0 and dollars > 0, do: div(dollars * Integer.pow(10, token.decimals), held)
  end
end
