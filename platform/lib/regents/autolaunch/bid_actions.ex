defmodule Regents.Autolaunch.BidActions do
  @moduledoc false

  alias RegentChain.{Address, Review}
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}

  alias Regents.Autolaunch.{
    Auction,
    AuctionFigures,
    BidPrice,
    BidSlippage,
    Lab,
    LabAbi,
    LabBidChainClient,
    TreasurySecurity
  }

  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @usdc_decimals 6
  @new_decimals 18
  @usdc_deadline_seconds 900
  @q96 79_228_162_514_264_337_593_543_950_336
  @uint128_max Integer.pow(2, 128) - 1
  @uint256_max Integer.pow(2, 256) - 1
  @token_decimals 18
  @permit2_seconds 1800
  @reuse_seconds 600

  def quote(auction_id, amount, max_price, opts \\ []) do
    with {:ok, auction} <- quoted_auction(auction_id, opts),
         {:ok, amount} <- positive_decimal(amount, :invalid_amount),
         {:ok, max_price} <- positive_decimal(max_price, :invalid_max_price),
         {:ok, current_price} <- stored_price(auction.current_clearing_price) do
      projected = if Decimal.gt?(current_price, 0), do: current_price, else: max_price
      reaches? = Decimal.compare(max_price, current_price) != :lt
      active? = auction.state == :active and reaches?

      estimated =
        if active? and Decimal.gt?(projected, 0),
          do: tokens_at(amount, projected),
          else: Decimal.new(0)

      {:ok,
       %{
         auction_id: auction.id,
         amount: decimal_string(amount),
         max_price: decimal_string(max_price),
         quote_token: %{
           address: auction.quote_token_address,
           symbol: auction.quote_token_symbol,
           decimals: auction.quote_token_decimals
         },
         current_clearing_price: AuctionFigures.stated(current_price),
         projected_clearing_price: AuctionFigures.stated(projected),
         would_be_active_now: active?,
         status_band: status_band(active?, max_price, projected),
         estimated_tokens_if_end_now: decimal_string(estimated),
         warnings:
           for(
             {true, w} <- [
               {auction.state != :active, "auction_not_biddable"},
               {not reaches?, "max_price_below_current_clearing_price"}
             ],
             do: w
           )
       }}
    end
  end

  def position(input, %{actor: %Human{}} = context) do
    with {:ok, %{signer: signer}} <-
           LaunchOperations.signed_in_wallet(
             input.arguments.expected_signer,
             [actor: context.actor, context: context.source_context],
             Auction
           ),
         {:ok, auction} <- auction(input.arguments.auction_id),
         {:ok, auction_address} <-
           LaunchOperations.address(auction.auction_address, :invalid_address, Auction),
         {:ok, balances} <-
           chain(
             LabBidChainClient.balances(%{
               auction: auction_address,
               signer: signer,
               usdc: auction.kind == :stocks and StocksLab.configured?()
             })
           ),
         :ok <- bound_currency(balances, auction) do
      own = %{
        auction.quote_token_symbol =>
          Rpc.format_units(balances.currency_balance, auction.quote_token_decimals)
      }

      shown =
        if balances.usdc_balance,
          do: Map.put(own, "USDC", Rpc.format_units(balances.usdc_balance, @usdc_decimals)),
          else: own

      {:ok, %{signer: signer, balances: shown}}
    end
  end

  def position(_input, _context), do: {:error, :authentication_required}

  @spec prepare(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(request, address, opts) do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts, Auction),
         do: review(request, signer)
  end

  @spec review(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(%{auction_id: auction_id, amount: amount, max_price: max_price} = request, signer) do
    with {:ok, auction} <- auction(auction_id),
         {:ok, max_price_q96} <- refusable(price_q96(max_price, auction.quote_token_decimals)),
         {:ok, payment} <- payment(request, amount, auction),
         :ok <- verified_treasury(auction),
         {:ok, auction_address} <-
           LaunchOperations.address(auction.auction_address, :invalid_address, Auction),
         {:ok, snapshot} <-
           chain(
             LabBidChainClient.snapshot(%{
               auction: auction_address,
               signer: signer,
               max_price_q96: max_price_q96
             })
           ),
         {:ok, max_price_q96} <- refusable(BidPrice.align(max_price_q96, snapshot)),
         :ok <- bound_currency(snapshot, auction),
         :ok <- bounded_predecessor(snapshot, max_price_q96),
         bid = %{
           auction: auction,
           auction_address: auction_address,
           signer: signer,
           max_price_q96: max_price_q96,
           snapshot: Map.put(snapshot, :auction, auction_address)
         },
         {:ok, reviewed} <- review_bid(bid, payment) do
      {:ok,
       Map.merge(reviewed, %{
         block: snapshot.block.number,
         blocked: if(snapshot.block.number + 1 >= snapshot.end_block, do: :bidding_ended)
       })}
    end
  end

  defp payment(%{pay_with: "USDC"} = request, typed, auction) do
    with {:ok, bps} <-
           refusable(
             BidSlippage.parse(Map.get(request, :slippage_percent, BidSlippage.default()))
           ),
         :ok <- if(auction.kind == :stocks, do: :ok, else: unavailable(:usdc_bids_unavailable)),
         {:ok, usdc_amount} <- refusable(atomic_amount(typed, @usdc_decimals)),
         do: {:ok, {:usdc, usdc_amount, bps}}
  end

  defp payment(_request, typed, auction) do
    with {:ok, amount} <- refusable(atomic_amount(typed, auction.quote_token_decimals)),
         do: {:ok, {:currency, amount}}
  end

  defp review_bid(bid, {:currency, amount}), do: currency_bid(bid, amount)
  defp review_bid(bid, {:usdc, usdc_amount, bps}), do: usdc_bid(bid, usdc_amount, bps)

  @spec result(map(), String.t(), [map()]) :: map() | nil
  def result(context, "bid", logs) do
    with {:ok, config} <- Lab.current(),
         {:ok, {[bid_id, owner_word], [price, amount]}} <-
           LabAbi.event_words(
             Lab.abi!(config, :auction),
             "BidSubmitted(uint256,address,uint256,uint128)",
             logs,
             context.auction_address
           ),
         {:ok, owner} <- Abi.word_address(owner_word),
         true <-
           Address.equal?(owner, context.signer) and price == context.max_price_q96 and
             amount == context.amount_atomic do
      placed(context, bid_id, amount)
    else
      _ -> nil
    end
  end

  def result(context, "usdc_bid", logs) do
    with {:ok, stocks} <- StocksLab.current(),
         {:ok, {[auction_w, owner_w, bid_id], [usdc_spent, stock_committed, price]}} <-
           LabAbi.event_words(
             StocksLab.abi!(stocks, :bid_adapter),
             StocksLabAbi.bid_placed_signature(),
             logs,
             context.adapter
           ),
         {:ok, auction} <- Abi.word_address(auction_w),
         {:ok, owner} <- Abi.word_address(owner_w),
         true <-
           Address.equal?(auction, context.auction_address) and
             Address.equal?(owner, context.signer) and price == context.max_price_q96 and
             usdc_spent == context.usdc_atomic do
      placed(context, bid_id, stock_committed)
    else
      _ -> nil
    end
  end

  def result(_context, _approval, _logs), do: nil

  defp placed(context, bid_id, committed),
    do: %{
      "onchain_bid_id" => Integer.to_string(bid_id),
      "amount" => Rpc.format_units(committed, context.currency_decimals)
    }

  defp currency_bid(bid, amount) do
    %{auction: auction, auction_address: address, signer: signer, snapshot: snapshot} = bid

    with :ok <-
           if(snapshot.currency_balance >= amount,
             do: :ok,
             else: unavailable(:amount_above_balance)
           ),
         {:ok, config} <- lab(Lab) do
      expiration = DateTime.to_unix(DateTime.utc_now()) + @permit2_seconds

      data =
        LabAbi.encode(
          Lab.abi!(config, :auction),
          "submitBid(uint256,uint128,address,uint256,bytes)",
          [bid.max_price_q96, amount, signer, snapshot.prev_tick_price_q96, "0x"]
        )

      steps =
        token_approval(config, snapshot, amount) ++
          permit2_approval(config, snapshot, amount, expiration) ++
          [Review.step("bid", address, data)]

      {:ok,
       %{
         chain: Client.chain(config),
         steps: steps,
         facts:
           facts(
             bid,
             Rpc.format_units(amount, auction.quote_token_decimals),
             auction.quote_token_symbol,
             nil
           ),
         context:
           context(bid, %{
             currency_symbol: auction.quote_token_symbol,
             amount_atomic: amount
           })
       }}
    end
  end

  defp usdc_bid(%{auction: auction, snapshot: snapshot, signer: signer} = bid, usdc_amount, bps) do
    with {:ok, usdc} <-
           chain(
             LabBidChainClient.usdc_snapshot(%{
               stock: snapshot.currency,
               signer: signer,
               usdc_amount: usdc_amount,
               version: auction.contracts_version
             })
           ),
         :ok <-
           if(usdc.usdc_balance >= usdc_amount, do: :ok, else: unavailable(:amount_above_balance)),
         {:ok, min_stock_out} <- min_stock_out(usdc.stock_quote, bps),
         minimum_units = Rpc.format_units(min_stock_out, auction.quote_token_decimals),
         {:ok, config} <- lab(StocksLab) do
      deadline = DateTime.to_unix(DateTime.utc_now()) + @usdc_deadline_seconds

      data =
        LabAbi.encode(
          StocksLab.abi!(config, :bid_adapter),
          "bidWithUsdc(address,uint256,uint128,uint256,uint256,uint256)",
          [
            bid.auction_address,
            usdc_amount,
            min_stock_out,
            bid.max_price_q96,
            snapshot.prev_tick_price_q96,
            deadline
          ]
        )

      approval =
        if usdc.usdc_allowance >= usdc_amount,
          do: [],
          else: [
            Review.step(
              "usdc_approval",
              usdc.usdc,
              LabAbi.encode(StocksLab.abi!(config, :erc20), "approve(address,uint256)", [
                usdc.adapter,
                usdc_amount
              ])
            )
          ]

      {:ok,
       %{
         chain: Client.chain(config),
         steps: approval ++ [Review.step("usdc_bid", usdc.adapter, data)],
         facts:
           bid
           |> facts(Rpc.format_units(usdc_amount, @usdc_decimals), "USDC", minimum_units)
           |> Map.put(:slippage_percent, BidSlippage.percent(bps)),
         context:
           context(bid, %{
             currency_symbol: "USDC",
             adapter: usdc.adapter,
             usdc_atomic: usdc_amount
           })
       }}
    end
  end

  defp facts(%{auction: auction, max_price_q96: max_price_q96}, pay, pay_symbol, min_stock_out) do
    %{
      pay: pay,
      pay_symbol: pay_symbol,
      max_price: BidPrice.decimal(max_price_q96, auction.quote_token_decimals),
      currency_symbol: auction.quote_token_symbol,
      token_symbol: auction.token_symbol,
      min_stock_out: min_stock_out
    }
  end

  defp context(bid, fields) do
    Map.merge(
      %{
        auction_id: bid.auction.id,
        auction_address: bid.auction_address,
        signer: bid.signer,
        max_price_q96: bid.max_price_q96,
        max_price: BidPrice.decimal(bid.max_price_q96, bid.auction.quote_token_decimals),
        currency_decimals: bid.auction.quote_token_decimals
      },
      fields
    )
  end

  defp min_stock_out(quote, bps) when quote > 0 do
    minimum = BidSlippage.minimum(quote, bps)
    if minimum in 1..@uint128_max, do: {:ok, minimum}, else: unavailable(:usdc_route_unavailable)
  end

  defp min_stock_out(_quote, _bps), do: unavailable(:usdc_route_unavailable)

  defp token_approval(_config, %{token_allowance: allowance}, amount) when allowance >= amount,
    do: []

  defp token_approval(config, snapshot, amount) do
    [
      Review.step(
        "token_approval",
        snapshot.currency,
        LabAbi.encode(Lab.abi!(config, :token), "approve(address,uint256)", [
          snapshot.permit2,
          amount
        ])
      )
    ]
  end

  defp permit2_approval(config, snapshot, amount, expiration) do
    if snapshot.permit2_amount >= amount and
         snapshot.permit2_expiration >= DateTime.to_unix(DateTime.utc_now()) + @reuse_seconds do
      []
    else
      [
        Review.step(
          "permit2_approval",
          snapshot.permit2,
          LabAbi.encode(
            Lab.abi!(config, :permit2),
            "approve(address,address,uint160,uint48)",
            [snapshot.currency, snapshot.auction, amount, expiration]
          )
        )
      ]
    end
  end

  defp lab(module) do
    case module.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:bid_preparation_unavailable)
    end
  end

  defp bound_currency(%{currency: currency}, %{quote_token_address: recorded}) do
    if Address.equal?(currency, recorded), do: :ok, else: unavailable(:auction_currency_changed)
  end

  defp bounded_predecessor(
         %{prev_tick_price_q96: hint, predecessor_source: source},
         max_price_q96
       )
       when hint in 0..@uint256_max and hint < max_price_q96 and is_binary(source) and
              source != "",
       do: :ok

  defp bounded_predecessor(_snapshot, _max_price_q96),
    do: unavailable(:bid_preparation_unavailable)

  defp auction(auction_id) do
    case Regents.Autolaunch.get_public_auction(auction_id, actor: nil) do
      {:ok, nil} -> unavailable(:auction_not_found)
      result -> result
    end
  end

  defp quoted_auction(auction_id, opts) do
    opts = Keyword.put(opts, :actor, nil)

    case Ash.Type.UUID.cast_input(auction_id, []) do
      {:ok, id} when is_binary(id) ->
        quoted_auction(Regents.Autolaunch.get_public_auction(id, opts), id, opts)

      _ ->
        {:error, :auction_not_found}
    end
  end

  defp quoted_auction({:ok, %Auction{} = auction}, _id, _opts), do: {:ok, auction}

  defp quoted_auction({:ok, nil}, id, opts) do
    case Regents.Autolaunch.get_listed_auction(id, opts) do
      {:ok, %Auction{chain_id: chain_id}} ->
        if RobinhoodLab.chain?(chain_id),
          do: {:error, :estimate_not_offered},
          else: {:error, :auction_not_found}

      {:ok, nil} ->
        {:error, :auction_not_found}

      {:error, _} ->
        {:error, :database_unavailable}
    end
  end

  defp quoted_auction({:error, _}, _id, _opts), do: {:error, :database_unavailable}

  defp verified_treasury(auction) do
    cond do
      Lab.test_chain?() ->
        with {:ok, _} <-
               LaunchOperations.address(auction.treasury_address, :invalid_address, Auction),
             do: :ok

      auction.kind == :stocks ->
        launchpad_treasury(auction)

      true ->
        verified_production_treasury(auction)
    end
  end

  defp launchpad_treasury(%{treasury_address: treasury_address, contracts_version: version}) do
    with {:ok, config} <- StocksLab.current(),
         {:ok, contracts} <- StocksLab.contracts(config, version),
         {:ok, launchpad} <- Address.normalize(contracts.launchpad) do
      if Address.equal?(treasury_address, launchpad),
        do: :ok,
        else: unavailable(:treasury_security_changed)
    else
      _ -> unavailable(:bid_preparation_unavailable)
    end
  end

  defp verified_production_treasury(%{treasury_security_report: report})
       when is_nil(report) or is_struct(report, Ash.NotLoaded),
       do: unavailable(:treasury_report_missing)

  defp verified_production_treasury(%{
         treasury_address: address,
         treasury_security_report: %{address: address} = report
       }) do
    with {:ok, _report} <- TreasurySecurity.revalidate_bound(report), do: :ok
  end

  defp verified_production_treasury(_auction), do: unavailable(:treasury_security_changed)

  @spec atomic_amount(term(), non_neg_integer()) :: {:ok, pos_integer()} | {:error, atom()}
  def atomic_amount(value, decimals) when is_binary(value) and is_integer(decimals) do
    value = String.trim(value)

    with true <- byte_size(value) <= 100 and value =~ ~r/^\d+(?:\.\d{1,#{decimals}})?$/,
         [whole | fraction] <- String.split(value, "."),
         fraction = String.pad_trailing(List.first(fraction) || "", decimals, "0"),
         amount when amount in 1..@uint128_max <- String.to_integer(whole <> fraction) do
      {:ok, amount}
    else
      _ -> {:error, :invalid_amount}
    end
  end

  def atomic_amount(_value, _decimals), do: {:error, :invalid_amount}

  @spec price_q96(term(), non_neg_integer()) :: {:ok, pos_integer()} | {:error, atom()}
  def price_q96(value, currency_decimals)
      when is_binary(value) and is_integer(currency_decimals) do
    value = String.trim(value)

    with true <- byte_size(value) <= 100 and value =~ ~r/^(?:\d+(?:\.\d+)?|\.\d+)\z/,
         [whole | fraction] <- String.split(value, "."),
         fraction = List.first(fraction) || "",
         numerator when numerator > 0 <- String.to_integer(whole <> fraction) do
      scaled = numerator * @q96 * Integer.pow(10, currency_decimals)
      quotient = div(scaled, Integer.pow(10, byte_size(fraction) + @new_decimals))
      if quotient in 1..@uint256_max, do: {:ok, quotient}, else: {:error, :invalid_price}
    else
      _ -> {:error, :invalid_decimal}
    end
  end

  def price_q96(_, _), do: {:error, :invalid_decimal}

  defp positive_decimal(value, refusal) when is_binary(value) do
    value = String.trim(value)

    with true <- byte_size(value) <= 100 and value =~ ~r/^(?:\d+(?:\.\d+)?|\.\d+)$/,
         {decimal, ""} <- Decimal.parse(value, max_digits: :infinity),
         :gt <- Decimal.compare(decimal, 0) do
      {:ok, decimal}
    else
      _ -> {:error, refusal}
    end
  end

  defp positive_decimal(_value, refusal), do: {:error, refusal}

  defp stored_price(value) when is_binary(value) do
    with true <- value =~ ~r/^\d+(?:\.\d+)?$/,
         {decimal, ""} <- Decimal.parse(value, max_digits: :infinity) do
      {:ok, decimal}
    else
      _ -> {:error, :price_unreadable}
    end
  end

  defp stored_price(_value), do: {:error, :price_unreadable}

  defp tokens_at(%Decimal{coef: amount, exp: amount_exp}, %Decimal{coef: price, exp: price_exp}) do
    shift = amount_exp + @token_decimals - price_exp

    units =
      if shift >= 0,
        do: div(amount * Integer.pow(10, shift), price),
        else: div(amount, price * Integer.pow(10, -shift))

    Decimal.new(1, units, -@token_decimals)
  end

  defp decimal_string(%Decimal{coef: coef, exp: exp} = decimal)
       when exp < 0 and rem(coef, 10) == 0,
       do: decimal_string(%{decimal | coef: div(coef, 10), exp: exp + 1})

  defp decimal_string(decimal), do: Decimal.to_string(decimal, :normal)

  defp status_band(false, _, _), do: "inactive"

  defp status_band(true, max_price, projected),
    do: if(Decimal.equal?(max_price, projected), do: "borderline", else: "active")

  defp chain(result), do: LaunchOperations.chain(result, Auction)
  defp refusable(result), do: LaunchOperations.refusable(result, Auction)
  defp unavailable(reason), do: LaunchOperations.unavailable(reason, Auction)
end
