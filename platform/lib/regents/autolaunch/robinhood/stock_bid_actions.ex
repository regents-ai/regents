defmodule Regents.Autolaunch.Robinhood.StockBidActions do
  @moduledoc false

  import Regents.Autolaunch.Stocks.LaunchOperations,
    only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{BidSlippage, LabAbi}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.Robinhood.{BlockClock, Lab, StockBidChainClient}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.{Amounts, Assets, LaunchOperations}

  @new_decimals 18
  @usdg_decimals 6
  @deadline_seconds 900
  @uint128_max Integer.pow(2, 128) - 1
  @max_header_seconds 253_402_300_799 - @deadline_seconds
  @bid_record_words 7

  @spec prepare(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(request, address, opts) do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts),
         do: review(request, signer)
  end

  @spec review(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(
        %{auction: auction, usdg_amount: usdg_amount, max_price: max_price} = request,
        signer
      ) do
    with {:ok, bps} <-
           refusable(
             BidSlippage.parse(Map.get(request, :slippage_percent, BidSlippage.default()))
           ),
         {:ok, config} <- robinhood_lab(),
         {:ok, auction} <- address(auction, :invalid_auction),
         {:ok, usdg_amount} <- usdg_amount(usdg_amount),
         :ok <- price_text(max_price),
         {:ok, discovery} <- snapshot(auction, signer, usdg_amount, nil),
         {:ok, price} <-
           Amounts.cca_price(max_price, discovery.stock_decimals, @new_decimals) |> refusable(),
         {:ok, snapshot} <- snapshot(auction, signer, usdg_amount, price.candidate_price_q96),
         :ok <- consistent(discovery, snapshot),
         {:ok, header} <- block_header(snapshot.block, Lab.rpc_opts(config)),
         {:ok, asset} <- listed_stock(snapshot.stock),
         {:ok, executable} <- executable(usdg_amount, price, snapshot, header, bps) do
      {:ok,
       Map.merge(build(executable, asset, snapshot, config), %{
         block: snapshot.block.number,
         start_block: snapshot.auction.start_block,
         blocked: blocked(snapshot)
       })}
    end
  end

  defp blocked(%{clock: clock, auction: %{start_block: start}}) when clock + 1 < start,
    do: :auction_not_started

  defp blocked(%{clock: clock, auction: %{end_block: ending}}) when clock >= ending,
    do: :bidding_ended

  defp blocked(_), do: nil

  @spec bids(String.t(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def bids(auction, address, opts) do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts),
         {:ok, config} <- robinhood_lab(),
         {:ok, auction} <- address(auction, :invalid_auction),
         rpc = Lab.rpc_opts(config),
         {:ok, block} <- chain(Rpc.latest_block(rpc)),
         {:ok, clock} <- chain(BlockClock.read(block, rpc)),
         {:ok, stock, decimals} <- stock_decimals(auction, block, config, rpc),
         {:ok, asset} <- listed_stock(stock),
         {:ok, window} <- bidding_window(auction, block, config, rpc),
         {:ok, graduated?} <-
           chain(
             Rpc.call_bool(
               auction,
               LabAbi.encode(Lab.abi!(config, :auction), "isGraduated()", []),
               block,
               rpc
             )
           ),
         {:ok, logs} <- bid_logs(auction, signer, block, rpc),
         {:ok, bids} <- bid_records(logs, auction, signer, decimals, block, config, rpc),
         {:ok, usdg_balance} <-
           chain(
             Rpc.call_uint(
               Lab.address!(config, :usdg),
               LabAbi.encode(Lab.abi!(config, :erc20), "balanceOf(address)", [signer]),
               block,
               rpc
             )
           ) do
      {:ok,
       %{
         block: block,
         clock: clock,
         bids: bids,
         usdg_balance: Rpc.format_units(usdg_balance, @usdg_decimals),
         stock: %{"address" => stock, "symbol" => asset.symbol},
         window: window,
         graduated?: graduated?
       }}
    end
  end

  defp usdg_amount(value) when is_binary(value) do
    with {:ok, amount} <- Amounts.parse_units(value, @usdg_decimals) |> refusable(),
         true <- amount > 0 || unavailable(:amount_required),
         do: {:ok, amount}
  end

  defp usdg_amount(_), do: unavailable(:amount_required)

  defp price_text(value) when is_binary(value) do
    case Amounts.decimal_ratio(value) do
      {:ok, 0, _} -> unavailable(:price_out_of_range)
      {:ok, _, _} -> :ok
      error -> refusable(error)
    end
  end

  defp price_text(_), do: unavailable(:max_price_required)

  defp consistent(d, s) do
    if Address.equal?(d.auction.address, s.auction.address) and
         Address.equal?(d.stock, s.stock) and d.stock_decimals == s.stock_decimals,
       do: :ok,
       else: unavailable(:invalid_chain_response)
  end

  defp listed_stock(stock) do
    case Assets.fetch(Lab.chain_id(), stock) do
      {:ok, asset} -> {:ok, asset}
      _ -> unavailable(:stock_not_listed)
    end
  end

  defp executable(usdg_amount, price, snapshot, header, bps) do
    with :ok <- biddable(usdg_amount, snapshot),
         min when is_integer(min) and min in 1..@uint128_max <-
           BidSlippage.minimum(snapshot.stock_quote, bps) do
      {:ok,
       %{
         usdg_amount: usdg_amount,
         stock_quote: snapshot.stock_quote,
         min_stock_out: min,
         slippage_percent: BidSlippage.percent(bps),
         max_price_entered: price.entered_stock_per_new,
         max_price_q96: snapshot.max_price_q96,
         max_price_adjusted:
           price.adjustment_required or snapshot.max_price_q96 != price.candidate_price_q96,
         prev_tick_price_q96: snapshot.prev_tick_price_q96,
         deadline: header.timestamp + @deadline_seconds,
         block_timestamp: header.timestamp,
         stock_decimals: snapshot.stock_decimals
       }}
    else
      {:error, _} = err -> err
      _ -> unavailable(:quote_out_of_range)
    end
  end

  defp biddable(usdg_amount, %{usdg_balance: balance}) when balance < usdg_amount,
    do: unavailable(:amount_above_balance)

  defp biddable(_, %{stock_quote: 0}), do: unavailable(:usdg_route_unavailable)
  defp biddable(_, _), do: :ok

  defp build(executable, asset, snapshot, config) do
    approval =
      if snapshot.usdg_allowance >= executable.usdg_amount do
        []
      else
        [
          Review.step(
            "usdg_approval",
            snapshot.usdg,
            LabAbi.encode(Lab.abi!(config, :erc20), "approve(address,uint256)", [
              snapshot.adapter,
              executable.usdg_amount
            ])
          )
        ]
      end

    bid_data =
      LabAbi.encode(
        Lab.abi!(config, :bid_adapter),
        "bidWithUsdg(address,uint256,uint128,uint256,uint256,uint256)",
        [
          snapshot.auction.address,
          executable.usdg_amount,
          executable.min_stock_out,
          executable.max_price_q96,
          executable.prev_tick_price_q96,
          executable.deadline
        ]
      )

    %{
      chain: Client.chain(config),
      steps: approval ++ [Review.step("usdg_bid", snapshot.adapter, bid_data)],
      facts: %{
        usdg_amount: Rpc.format_units(executable.usdg_amount, @usdg_decimals),
        slippage_percent: executable.slippage_percent,
        stock_symbol: asset.symbol,
        max_price:
          Amounts.format_cca_price(
            executable.max_price_q96,
            executable.stock_decimals,
            @new_decimals
          ),
        max_price_adjusted: executable.max_price_adjusted,
        max_price_entered: executable.max_price_entered,
        stock_quote: Rpc.format_units(executable.stock_quote, executable.stock_decimals),
        min_stock_out: Rpc.format_units(executable.min_stock_out, executable.stock_decimals)
      }
    }
  end

  defp bid_logs(auction, "0x" <> signer_hex, block, rpc) do
    filter = %{
      address: auction,
      fromBlock: "0x0",
      toBlock: "0x" <> Integer.to_string(block.number, 16),
      topics: [
        LabAbi.topic(RobinhoodLabAbi.bid_submitted_signature()),
        nil,
        "0x" <> String.pad_leading(signer_hex, 64, "0")
      ]
    }

    case Rpc.request("eth_getLogs", [filter], rpc) do
      {:ok, logs} when is_list(logs) -> {:ok, logs}
      {:ok, _} -> unavailable(:invalid_chain_response)
      {:error, reason} -> chain({:error, reason})
    end
  end

  defp bid_records(logs, auction, signer, decimals, block, config, rpc) do
    abi = Lab.abi!(config, :auction)

    Enum.reduce_while(logs, {:ok, []}, fn log, {:ok, bids} ->
      with {:ok, submitted} <- bid_submitted(abi, log, auction, signer),
           {:ok, record} <-
             Rpc.call_words(
               auction,
               LabAbi.encode(abi, "bids(uint256)", [submitted.bid_id]),
               block,
               @bid_record_words,
               rpc
             ),
           {:ok, bid} <- bid_record(submitted, record, decimals) do
        {:cont, {:ok, [bid | bids]}}
      else
        {:error, :chain_unavailable} -> {:halt, unavailable(:chain_unavailable)}
        _ -> {:halt, unavailable(:invalid_chain_response)}
      end
    end)
    |> case do
      {:ok, bids} -> {:ok, Enum.reverse(bids)}
      error -> error
    end
  end

  defp bid_submitted(abi, log, auction, signer) do
    with {:ok, {[bid_id, owner_word], [price_q96, amount]}} <-
           LabAbi.event_words(abi, RobinhoodLabAbi.bid_submitted_signature(), [log], auction),
         {:ok, owner} <- Abi.word_address(owner_word),
         true <- Address.equal?(owner, signer) do
      {:ok, %{bid_id: bid_id, owner: owner, price_q96: price_q96, amount: amount}}
    else
      _ -> :error
    end
  end

  defp bid_record(
         submitted,
         [start_block, _, exited_block, max_price, owner_w, amount_q96, tokens_filled],
         decimals
       ) do
    with {:ok, owner} <- Abi.word_address(owner_w),
         true <-
           Address.equal?(owner, submitted.owner) and max_price == submitted.price_q96 and
             amount_q96 == Bitwise.bsl(submitted.amount, 96) do
      {:ok,
       %{
         "bid_id" => Integer.to_string(submitted.bid_id),
         "owner" => owner,
         "max_price_q96" => Integer.to_string(max_price),
         "stock_committed_atomic" => Integer.to_string(submitted.amount),
         "stock_committed_units" => Rpc.format_units(submitted.amount, decimals),
         "start_block" => Integer.to_string(start_block),
         "exited_block" => Integer.to_string(exited_block),
         "tokens_filled_now" => Integer.to_string(tokens_filled)
       }}
    else
      _ -> :error
    end
  end

  defp bid_record(_, _, _), do: :error

  defp stock_decimals(auction, block, config, rpc) do
    launchpad = Lab.address!(config, :stocks_launchpad)

    with {:ok, stock} <-
           Rpc.call_address(
             auction,
             LabAbi.encode(Lab.abi!(config, :auction), "currency()", []),
             block,
             rpc
           ),
         {:ok, [_, decimals, _]} <-
           Rpc.call_words(
             launchpad,
             LabAbi.encode(Lab.abi!(config, :stocks_launchpad), "stockAdmission(address)", [stock]),
             block,
             3,
             rpc
           ),
         true <- decimals in 0..255 do
      {:ok, stock, decimals}
    else
      {:error, reason} -> chain({:error, reason})
      _ -> unavailable(:invalid_chain_response)
    end
  end

  defp bidding_window(auction, block, config, rpc) do
    abi = Lab.abi!(config, :auction)

    with {:ok, start_block} <-
           Rpc.call_uint(auction, LabAbi.encode(abi, "startBlock()", []), block, rpc),
         {:ok, end_block} <-
           Rpc.call_uint(auction, LabAbi.encode(abi, "endBlock()", []), block, rpc) do
      {:ok, %{"start_block" => start_block, "end_block" => end_block}}
    else
      {:error, reason} -> chain({:error, reason})
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:robinhood_unavailable)
    end
  end

  defp snapshot(auction, signer, usdg_amount, max_price_q96) do
    chain(
      StockBidChainClient.snapshot(%{
        auction: auction,
        signer: signer,
        usdg_amount: usdg_amount,
        max_price_q96: max_price_q96
      })
    )
  end

  defp block_header(%{hash: hash}, rpc) do
    with {:ok, %{"hash" => header_hash, "timestamp" => "0x" <> hex}}
         when is_binary(header_hash) and is_binary(hex) <-
           Rpc.request("eth_getBlockByHash", [hash, false], rpc),
         true <- String.downcase(header_hash) == hash and hex =~ ~r/^[0-9a-f]+$/i,
         {timestamp, ""} when timestamp in 0..@max_header_seconds <- Integer.parse(hex, 16) do
      {:ok, %{timestamp: timestamp}}
    else
      {:error, reason} -> chain({:error, reason})
      _ -> unavailable(:invalid_block_header)
    end
  end

  defp refusable({:error, reason}), do: unavailable(reason)
  defp refusable(result), do: result
end
