defmodule RegentsWeb.Autolaunch.ShareVideo.MarketStory do
  @moduledoc false

  alias Regents.Autolaunch.{CoveredCalls, Exposure, PriceFeedHistory}
  alias Regents.Autolaunch.Stocks.Assets
  alias RegentsWeb.Autolaunch.{CoveredCallsFormat, ExposureFormat, PublicDocuments, UsdValue}
  alias RegentsWeb.Autolaunch.ShareVideo.Canvas

  @covered_calls_days 14
  @exposure_lead 2 * 86_400
  @exposure_days 7
  @strikes 3
  @usdc 1_000_000
  @wad 1_000_000_000_000_000_000

  @type t :: map()

  @spec samples(t(), pos_integer()) :: [float()]
  def samples(story, count) do
    for step <- 0..(count - 1),
        do: price_at(story.line, story.from + (story.now - story.from) * step / (count - 1))
  end

  @spec price_at([{number(), float()}], number()) :: float()
  def price_at(line, at), do: Canvas.step_value(line, at)

  @spec read(:covered_calls | :exposure, String.t(), String.t() | nil) ::
          {:ok, t()} | {:error, atom()}
  def read(:covered_calls, symbol, wallet) do
    with {:ok, config} <- CoveredCalls.Deployment.current(),
         {:ok, %{market: market} = book} <- CoveredCalls.Book.read(symbol),
         {:ok, block, opts} <- CoveredCalls.Chain.latest(config.lab),
         from = block.timestamp - @covered_calls_days * 86_400,
         {:ok, history} <- PriceFeedHistory.since(market.feed, from, block, opts),
         {:ok, figures} <- covered_call_figures(book, wallet) do
      {:ok,
       %{
         kind: :covered_calls,
         title: title("/autolaunch/stock/covered-call"),
         badge: open_badge(book.listings_total),
         symbol: market.symbol,
         ticker: Assets.ticker(market.symbol),
         from: from,
         now: block.timestamp,
         line: line(history, from, block.timestamp),
         bands: [],
         dots: [],
         levels: strikes(book.listings),
         figures: figures
       }}
    end
  end

  def read(:exposure, address, wallet) do
    with {:ok, config} <- Exposure.Deployment.current(),
         {:ok, address} <- Exposure.Deployment.series(address),
         {:ok, block, opts} <- Exposure.Chain.latest(config.lab),
         {:ok, series} <- Exposure.Chain.series(address, config, block, opts),
         from =
           min(hd(series.boundaries) - @exposure_lead, block.timestamp - @exposure_days * 86_400),
         {:ok, history} <- PriceFeedHistory.since(series.feed, from, block, opts),
         {:ok, figures} <- exposure_figures(series, history, wallet, block, opts) do
      {:ok,
       %{
         kind: :exposure,
         title: title("/autolaunch/stock/isolated-afters"),
         badge: %{pending: "Opens soon", active: "Live", ended: "Ended"}[series.status],
         symbol: series.stock.symbol,
         ticker: Assets.ticker(series.stock.symbol),
         from: from,
         now: block.timestamp,
         line: line(history, from, block.timestamp),
         bands: bands(series, block.timestamp),
         dots: Enum.map(series.prints, &{&1.at, &1.price / @wad}),
         levels: [],
         figures: figures
       }}
    end
  end

  defp title(path), do: Keyword.fetch!(PublicDocuments.page(path), :page_title)

  defp line(%{decimals: dec, points: points}, from, now) do
    scale = :math.pow(10, dec)
    pts = Enum.map(points, fn {at, ans} -> {max(at, from), ans / scale} end)
    pts ++ [{now, pts |> List.last() |> elem(1)}]
  end

  defp strikes(open) do
    open
    |> Enum.group_by(& &1.strike_per_token)
    |> Enum.map(fn {strike, list} ->
      %{
        price: strike / @usdc,
        label: "#{UsdValue.dollars(usdc(strike))} strike",
        expiry: list |> Enum.map(& &1.expiry) |> Enum.min()
      }
    end)
    |> Enum.sort_by(& &1.price)
    |> Enum.take(@strikes)
  end

  defp open_badge(0), do: "No calls open"
  defp open_badge(1), do: "1 call open"
  defp open_badge(n), do: "#{n} calls open"

  defp covered_call_figures(book, nil) do
    price =
      case CoveredCalls.Quote.spot(book) do
        {:ok, spot} -> UsdValue.dollars(usdc(spot))
        {:error, :price_unavailable} -> "—"
      end

    {:ok, [{"Reference", price}, {"Lowest ask", lowest_ask(book.listings)}]}
  end

  defp covered_call_figures(%{market: market}, wallet) do
    with {:ok, pos} <- CoveredCalls.Positions.read(market.symbol, wallet) do
      earned =
        Enum.reduce(pos.sold, 0, fn l, acc ->
          p = CoveredCalls.Terms.usdc_for(l.filled, l.premium_per_token, pos.unit)
          acc + p - CoveredCalls.Terms.fee(p)
        end)

      held =
        Enum.sum(
          for %{listing: l, held: h} <- pos.holdings,
              CoveredCalls.Terms.stage(l, pos.now) in [:open, :sold, :exercise],
              do: h
        )

      digits = (pos.unit |> Integer.digits() |> length()) - 1

      {:ok,
       [
         {"Earned", UsdValue.dollars(usdc(earned))},
         {"Calls held", "#{RegentFormat.token_amount(held, digits)} #{market.symbol}"}
       ]}
    end
  end

  defp lowest_ask([]), do: "None open"

  defp lowest_ask(open) do
    ask = Enum.min_by(open, & &1.premium_per_token)

    "#{UsdValue.dollars(usdc(ask.premium_per_token))}, #{UsdValue.dollars(usdc(ask.strike_per_token))} strike, #{CoveredCallsFormat.date(ask.expiry)}"
  end

  defp usdc(micro), do: Decimal.new(1, micro, -6)

  defp bands(series, now) do
    until = if series.status == :ended, do: last_print_at(series), else: now

    series.boundaries
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.with_index()
    |> Enum.filter(fn {[from, _], _} -> from < until end)
    |> Enum.map(fn {[from, to], i} ->
      %{from: from, to: to, window: if(rem(i, 2) == 0, do: :after, else: :market)}
    end)
  end

  defp last_print_at(%{settled: 0, boundaries: [first | _]}), do: first
  defp last_print_at(%{settled: s, boundaries: bs}), do: Enum.at(bs, s - 1)

  defp exposure_figures(%{status: :pending} = s, hist, nil, _, _),
    do: {:ok, [feed_price(hist), {"Opens", ExposureFormat.moment(s.next.at)}]}

  defp exposure_figures(%{settled: 0}, hist, nil, _, _),
    do: {:ok, [feed_price(hist), {"Prices", "None applied"}]}

  defp exposure_figures(s, _, nil, _, _),
    do: {:ok, [{"After-hours", leg_value(s, s.night)}, {"Market-hours", leg_value(s, s.day)}]}

  defp exposure_figures(s, _, wallet, block, opts) do
    with {:ok, held} <- Exposure.Chain.holdings(s, wallet, block, opts) do
      dec = s.stock.decimals

      {:ok,
       [
         {"After-hours",
          "#{RegentFormat.token_amount(held.overnight, dec)} #{s.overnight.symbol}"},
         {"Market-hours", "#{RegentFormat.token_amount(held.session, dec)} #{s.session.symbol}"}
       ]}
    end
  end

  defp feed_price(%{decimals: dec, points: pts}) do
    {_, ans} = List.last(pts)
    {"Price", UsdValue.dollars(Decimal.new(1, ans, -dec))}
  end

  defp leg_value(%{status: :ended, stock: stock, price: price}, ledger),
    do:
      "#{RegentFormat.token_amount(div(ledger * Integer.pow(10, stock.decimals), price), stock.decimals)} #{stock.symbol}"

  defp leg_value(_, ledger), do: UsdValue.dollars(Decimal.new(1, ledger, -18))
end
