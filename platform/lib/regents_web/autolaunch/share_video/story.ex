defmodule RegentsWeb.Autolaunch.ShareVideo.Story do
  @moduledoc false

  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.{Pool, TokenTrades, WalletHistory}
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.StakeActions
  alias RegentsWeb.Autolaunch.ShareCard.Draw
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}

  @token_decimals 18
  @type t :: map()

  @spec token(struct(), struct(), String.t() | nil) :: {:ok, t()} | {:error, term()}
  def token(auction, token, wallet) do
    with {:ok, supply} <- supply(auction),
         {:ok, pool} <- pool(auction),
         %{points: [_ | _] = history} <- pool.prices || {:error, :no_trading_history},
         {:ok, venue} <- TokenTrades.venue(auction),
         {:ok, opened_time} <- block_time(pool.logs_from, venue),
         {:ok, points} <- Regents.Autolaunch.auction_price_points(auction.id, actor: nil),
         {:ok, bids} <- Regents.Autolaunch.auction_bids(auction.id, actor: nil),
         {:ok, trades} <- Regents.Autolaunch.token_trades(token.id, actor: nil) do
      clock =
        clock(bids, trades, [
          {pool.logs_from, opened_time},
          {pool.block.number, pool.block.timestamp}
        ])

      story = %{
        auction: auction,
        ticker: Draw.ticker(auction),
        earn_symbol: pool.currency.symbol,
        token_symbol: pool.token.symbol,
        rate: Draw.rate(auction),
        supply: supply,
        auction_line:
          Enum.map(points, &{clock.(&1.block_number), Decimal.to_float(&1.clearing_price)}),
        trade_line: Enum.map(history, fn [b, p] -> {clock.(b), p} end),
        now: pool.block.timestamp,
        marks: [],
        stake: nil
      }

      if wallet,
        do: with_wallet(story, pool, venue, wallet, bids, trades, clock),
        else: {:ok, story}
    end
  end

  @spec auction(struct(), String.t() | nil) :: {:ok, t()} | {:error, term()}
  def auction(auction, wallet) do
    with {:ok, supply} <- supply(auction),
         {:ok, venue} <- TokenTrades.venue(auction),
         {:ok, head} <- Rpc.latest_block(venue.opts),
         {:ok, points} <- Regents.Autolaunch.auction_price_points(auction.id, actor: nil),
         {:ok, bids} <- Regents.Autolaunch.auction_bids(auction.id, actor: nil),
         {:ok, first} <- first_point(points, venue),
         clock = clock(bids, [], first ++ [{head.number, head.timestamp}]),
         {:ok, line} <- running_line(auction, points, clock, head) do
      story = %{
        auction: auction,
        ticker: Draw.ticker(auction),
        token_symbol: auction.token_symbol,
        rate: Draw.rate(auction),
        supply: supply,
        auction_line: line,
        trade_line: [],
        now: head.timestamp,
        marks: [],
        stake: nil
      }

      {:ok, %{story | marks: bid_marks(story, bids, wallet, clock)}}
    end
  end

  defp first_point([], _), do: {:ok, []}

  defp first_point([p | _], venue) do
    with {:ok, t} <- block_time(p.block_number, venue), do: {:ok, [{p.block_number, t}]}
  end

  defp running_line(auction, [], _, head) do
    with %DateTime{} = opened <- auction.opened_at || {:error, :not_open},
         {:ok, floor} <- price(auction.floor_price) do
      {:ok, [{DateTime.to_unix(opened), floor}, {head.timestamp, now_price(auction, floor)}]}
    end
  end

  defp running_line(auction, points, clock, head) do
    line = Enum.map(points, &{clock.(&1.block_number), Decimal.to_float(&1.clearing_price)})
    {:ok, line ++ [{head.timestamp, now_price(auction, line |> List.last() |> elem(1))}]}
  end

  defp now_price(auction, standing) do
    case price(auction.current_clearing_price) do
      {:ok, current} when current > 0 -> current
      _ -> standing
    end
  end

  defp price(v) when is_binary(v),
    do: {:ok, v |> Decimal.new(max_digits: :infinity) |> Decimal.to_float()}

  defp price(_), do: {:error, :price_unknown}

  defp bid_marks(_, _, nil, _), do: []

  defp bid_marks(story, bids, wallet, clock) do
    for bid <- bids,
        bid.bidder == wallet,
        do: %{
          at: clock.(bid.block_number),
          side: :buy,
          verb: "Bid",
          amount: bid_amount(bid, story)
        }
  end

  defp supply(%{token_supply: %Decimal{} = s}), do: {:ok, Decimal.to_float(s)}
  defp supply(_), do: {:error, :supply_unknown}

  defp pool(a), do: if(Draw.chain(a) == :robinhood, do: RobinhoodPool.read(a), else: Pool.read(a))

  defp with_wallet(story, pool, venue, wallet, bids, trades, clock) do
    with {:ok, moved} <-
           WalletHistory.transfers(
             pool.token.address,
             wallet,
             pool.logs_from,
             pool.block,
             venue.opts
           ),
         {:ok, stakes} <-
           WalletHistory.stakes(
             pool.fees.splitter.address,
             wallet,
             pool.logs_from,
             pool.block,
             venue.opts
           ),
         {:ok, pos} <- StakeActions.position(pool, wallet) do
      trade_marks =
        for t <- trades, mark = trade_mark(t, moved), mark do
          Map.merge(mark, %{
            at: clock.(t.block_number),
            amount: Draw.money(t.currency_amount, story.rate, story.auction)
          })
        end

      {:ok,
       %{
         story
         | marks: Enum.sort_by(bid_marks(story, bids, wallet, clock) ++ trade_marks, & &1.at),
           stake: stake(stakes, pos, trades, story, clock)
       }}
    end
  end

  defp block_time(number, venue) do
    case Rpc.request(
           "eth_getBlockByNumber",
           ["0x" <> Integer.to_string(number, 16), false],
           venue.opts
         ) do
      {:ok, %{"timestamp" => "0x" <> s}} -> {:ok, String.to_integer(s, 16)}
      {:ok, _} -> {:error, :invalid_chain_response}
      error -> error
    end
  end

  defp trade_mark(%{side: :buy, transaction_hash: h}, moved),
    do: if(MapSet.member?(moved.received, h), do: %{side: :buy, verb: "Bought"})

  defp trade_mark(%{side: :sell, transaction_hash: h}, moved),
    do: if(MapSet.member?(moved.sent, h), do: %{side: :sell, verb: "Sold"})

  defp bid_amount(bid, story) do
    cond do
      bid.display_symbol == story.auction.quote_token_symbol ->
        Draw.money(bid.display_amount, story.rate, story.auction)

      bid.display_symbol in ["USDC", "USDG"] ->
        UsdValue.dollars(bid.display_amount)

      true ->
        TokenDisplay.short(bid.display_amount) <> " " <> bid.display_symbol
    end
  end

  defp stake([], _, _, _, _), do: nil

  defp stake([first | _], pos, trades, story, clock) do
    at = clock.(first.block_number)
    dec = pos.claimable.stock.decimals

    %{
      at: at,
      first: first.amount / 10 ** @token_decimals,
      staked: pos.staked.atomic / 10 ** @token_decimals,
      earned: (pos.claimed.stock.atomic + pos.claimable.stock.atomic) / 10 ** dec,
      earned_curve: earned_curve(at, story.now, trades, clock)
    }
  end

  defp earned_curve(from, now, trades, clock) do
    vols =
      for t <- trades,
          (at = clock.(t.block_number)) > from,
          do: {at, Decimal.to_float(t.currency_amount)}

    total = Enum.reduce(vols, 0.0, &(elem(&1, 1) + &2))

    if total > 0 do
      {steps, _} =
        Enum.map_reduce(vols, 0.0, fn {at, v}, sum -> {{at, (sum + v) / total}, sum + v} end)

      [{from, 0.0} | steps] ++ [{now, 1.0}]
    else
      [{from, 0.0}, {now, 1.0}]
    end
  end

  defp clock(bids, trades, blocks) do
    known =
      (Enum.map(bids, &{&1.block_number, DateTime.to_unix(&1.occurred_at)}) ++
         Enum.map(trades, &{&1.block_number, DateTime.to_unix(&1.occurred_at)}) ++ blocks)
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.sort()
      |> List.to_tuple()

    &place(known, &1)
  end

  defp place({{_, time}}, _), do: time

  defp place(known, number) do
    last = tuple_size(known) - 1
    i = Enum.find(1..last, last, &(elem(elem(known, &1), 0) >= number))
    {{ba, ta}, {bb, tb}} = {elem(known, i - 1), elem(known, i)}
    ta + (number - ba) * (tb - ta) / (bb - ba)
  end
end
