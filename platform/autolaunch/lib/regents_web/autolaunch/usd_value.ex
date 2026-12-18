defmodule RegentsWeb.Autolaunch.UsdValue do
  @moduledoc false
  use Phoenix.Component
  import Phoenix.LiveView, only: [assign_async: 4]
  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.Lab
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.{Assets, MarketData}

  @plain_decimal ~r/\A-?(?:\d+(?:\.\d+)?|\.\d+)\z/

  def assign_rate(socket, key, chain, read) do
    if test_network?(chain),
      do: assign(socket, key, AsyncResult.ok(:test_network)),
      else: assign_async(socket, key, read, reset: true)
  end

  def assign_auction_rate(%{assigns: %{usd_rate_for: id}} = s, %{id: id}), do: s

  def assign_auction_rate(s, %{id: id} = a),
    do:
      s
      |> assign(:usd_rate_for, id)
      |> assign_rate(:usd_rate, :base, fn -> {:ok, %{usd_rate: rate(a)}} end)

  defp test_network?(:base), do: Lab.test_chain?()
  defp test_network?(:robinhood), do: RobinhoodLab.test_chain?()
  def rate(%{kind: :agent}), do: MarketData.regent_price()

  def rate(%{kind: :stocks, quote_token_symbol: symbol}),
    do: MarketData.stock_price(:base, symbol)

  def rates do
    %{
      regent: if(!Lab.test_chain?(), do: MarketData.regent_price()),
      base: if(!Lab.test_chain?(), do: MarketData.prices(:base)),
      robinhood: if(!RobinhoodLab.test_chain?(), do: MarketData.prices(:robinhood))
    }
  end

  @doc """
  Non-blocking rate lookup for synchronous HTTP API endpoints. Serves warm or
  stale cached prices immediately (<1 ms, triggering background SWR refresh
  when stale) and bounds any cold-boot wait across all sources to `wait_ms`
  total while background tasks finish warming the cache.
  """
  def cached_rates(wait_ms \\ 1_000) do
    entries = [
      {:regent, if(Lab.test_chain?(), do: {:hit, nil}, else: MarketData.regent_price_async())},
      {:base, if(Lab.test_chain?(), do: {:hit, nil}, else: MarketData.prices_async(:base))},
      {:robinhood,
       if(RobinhoodLab.test_chain?(), do: {:hit, nil}, else: MarketData.prices_async(:robinhood))}
    ]

    {result, pending} =
      Enum.reduce(entries, {%{}, %{}}, fn
        {k, {:hit, v}}, {acc, pend} ->
          {Map.put(acc, k, v), pend}

        {k, {:warming, ref, empty}}, {acc, pend} ->
          {Map.put(acc, k, empty), Map.put(pend, ref, k)}
      end)

    if map_size(pending) == 0 do
      result
    else
      deadline = System.monotonic_time(:millisecond) + wait_ms
      collect_warming(result, pending, deadline)
    end
  end

  defp collect_warming(result, pending, _deadline) when map_size(pending) == 0, do: result

  defp collect_warming(result, pending, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {ref, value} when is_map_key(pending, ref) ->
        {key, rest} = Map.pop!(pending, ref)
        collect_warming(Map.put(result, key, value), rest, deadline)
    after
      remaining -> result
    end
  end

  def auction_rate(rates, auction) do
    cond do
      RobinhoodLab.chain?(auction.chain_id) ->
        stock_rate(Map.get(rates, :robinhood), auction.quote_token_symbol)

      auction.kind == :agent ->
        Map.get(rates, :regent)

      true ->
        stock_rate(Map.get(rates, :base), auction.quote_token_symbol)
    end
  end

  def stock_rate(:test_network, _symbol), do: :test_network

  def stock_rate(prices, symbol) when is_map(prices) and is_binary(symbol),
    do: prices[Assets.ticker(symbol)]

  def stock_rate(_prices, _symbol), do: nil

  attr :amount, :any, required: true
  attr :rate, :any, required: true
  attr :per, :string, default: nil
  attr :class, :string, default: nil

  def usd(assigns) do
    assigns = assign(assigns, :text, text(decimal(assigns.amount), assigns.rate, assigns.per))

    ~H"""
    <span :if={@text} class={["usd-value", @class]}>{@text}</span>
    """
  end

  defp text(nil, _rate, _per), do: nil
  defp text(_amount, :test_network, _per), do: nil
  defp text(_amount, nil, _per), do: "$—"
  defp text(amount, rate, nil), do: "≈ " <> dollars(Decimal.mult(amount, rate))
  defp text(amount, rate, per), do: text(amount, rate, nil) <> " " <> per
  defp decimal(%Decimal{} = amount), do: amount

  defp decimal(amount) when is_binary(amount) and byte_size(amount) <= 256 do
    amount = String.trim(amount)

    if Regex.match?(@plain_decimal, amount),
      do: Decimal.new(amount, max_digits: :infinity)
  end

  defp decimal(_amount), do: nil

  def dollars(%Decimal{sign: -1, coef: coef} = value) when coef != 0,
    do: "-" <> dollars(%{value | sign: 1})

  def dollars(value), do: "$" <> RegentFormat.amount(value)
end
