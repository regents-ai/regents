defmodule Regents.Autolaunch.Exposure.Ledger do
  @moduledoc false

  @type step :: %{
          index: non_neg_integer(),
          price: pos_integer(),
          night: non_neg_integer(),
          day: non_neg_integer(),
          ended: nil | :overnight_depleted | :session_depleted
        }

  def path(prices) do
    prices
    |> Enum.with_index()
    |> Enum.reduce_while({[], nil}, fn {price, index}, {applied, before} ->
      step = apply_print(before, index, price)

      if step.ended,
        do: {:halt, {[step | applied], step}},
        else: {:cont, {[step | applied], step}}
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp apply_print(nil, 0, price) do
    night = div(price, 2)
    step(0, price, night, if(night == 0, do: :overnight_depleted))
  end

  defp apply_print(%{price: last, night: night}, index, price) when rem(index, 2) == 1 do
    day = last - night

    if price <= day,
      do: step(index, price, 0, :overnight_depleted),
      else: step(index, price, price - day, nil)
  end

  defp apply_print(%{night: night}, index, price) do
    if price <= night,
      do: step(index, price, price, :session_depleted),
      else: step(index, price, night, nil)
  end

  defp step(index, price, night, ended),
    do: %{index: index, price: price, night: night, day: price - night, ended: ended}

  def owed(overnight, session, price, night) when overnight > session,
    do: session + div((overnight - session) * night, price)

  def owed(overnight, session, price, night),
    do: overnight + div((session - overnight) * (price - night), price)

  def paid(owed, balance, accounted) when balance < accounted, do: div(owed * balance, accounted)
  def paid(owed, _balance, _accounted), do: owed
end
