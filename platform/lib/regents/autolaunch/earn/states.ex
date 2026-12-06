defmodule Regents.Autolaunch.Earn.States do
  @moduledoc false

  @kinds [:deposit, :withdraw]
  @everything 2 ** 256 - 1
  @ray 10 ** 27

  @type kind :: :deposit | :withdraw
  @type status :: :open | :frozen | :paused | :inactive
  @type capacity :: :uncapped | {:left, pos_integer()} | :full
  @type availability :: :available | {:short, non_neg_integer()}
  @type readiness :: :needs_approval | :approved
  @type withdrawal :: {:amount, pos_integer()} | :everything
  @type position :: :none | {:held, pos_integer()}
  @type reason ::
          :market_inactive
          | :market_paused
          | :market_frozen
          | :not_enough_usdc
          | :over_supply_cap
          | :over_balance
          | :not_available_now

  def kinds, do: @kinds

  def withdraw_units({:amount, units}), do: units
  def withdraw_units(:everything), do: @everything

  def status(%{active: false}), do: :inactive
  def status(%{active: true, paused: true}), do: :paused
  def status(%{active: true, paused: false, frozen: true}), do: :frozen
  def status(%{active: true, paused: false, frozen: false}), do: :open

  def allows?(:open, kind) when kind in @kinds, do: true
  def allows?(:frozen, :withdraw), do: true

  def allows?(status, kind) when status in [:frozen, :paused, :inactive] and kind in @kinds,
    do: false

  def capacity(%{cap: 0}), do: :uncapped

  def capacity(%{cap: cap, decimals: decimals, scaled: scaled, index: index}) when cap > 0 do
    most = div((cap * 10 ** decimals + 1) * @ray - 1, index)

    case most - scaled do
      short when short < 0 -> :full
      fits -> left(div((fits + 1) * index - 1, @ray))
    end
  end

  defp left(0), do: :full
  defp left(units) when units > 0, do: {:left, units}

  def availability(units, liquidity) when units <= liquidity, do: :available
  def availability(units, liquidity) when units > liquidity, do: {:short, liquidity}

  def readiness(units, allowance) when allowance >= units, do: :approved
  def readiness(units, allowance) when allowance < units, do: :needs_approval

  def withdrawal(:everything), do: :everything
  def withdrawal(units) when is_integer(units) and units > 0, do: {:amount, units}

  def position(0), do: :none
  def position(balance) when is_integer(balance) and balance > 0, do: {:held, balance}

  def blocked(%{kind: kind, status: status} = facts) do
    with :ok <- market(status, kind),
         :ok <- held(kind, facts),
         do: market_capacity(kind, facts)
  end

  defp market(status, kind) do
    case {allows?(status, kind), status} do
      {true, _} -> :ok
      {false, :inactive} -> {:blocked, :market_inactive}
      {false, :paused} -> {:blocked, :market_paused}
      {false, :frozen} -> {:blocked, :market_frozen}
    end
  end

  defp held(:deposit, %{units: u, funds: f}) when u <= f, do: :ok
  defp held(:deposit, %{units: u, funds: f}) when u > f, do: {:blocked, :not_enough_usdc}
  defp held(:withdraw, %{position: :none}), do: {:blocked, :over_balance}
  defp held(:withdraw, %{position: {:held, _}, withdrawal: :everything}), do: :ok
  defp held(:withdraw, %{position: {:held, b}, withdrawal: {:amount, u}}) when u <= b, do: :ok

  defp held(:withdraw, %{position: {:held, b}, withdrawal: {:amount, u}}) when u > b,
    do: {:blocked, :over_balance}

  defp market_capacity(:deposit, %{capacity: :uncapped}), do: :ok
  defp market_capacity(:deposit, %{capacity: {:left, left}, units: u}) when u <= left, do: :ok

  defp market_capacity(:deposit, %{capacity: {:left, left}, units: u}) when u > left,
    do: {:blocked, :over_supply_cap}

  defp market_capacity(:deposit, %{capacity: :full}), do: {:blocked, :over_supply_cap}

  defp market_capacity(:withdraw, %{position: {:held, balance}} = facts) do
    case availability(withdrawn(facts.withdrawal, balance), facts.liquidity) do
      :available -> :ok
      {:short, _} -> {:blocked, :not_available_now}
    end
  end

  def withdrawn(:everything, balance), do: balance
  def withdrawn({:amount, units}, _balance), do: units
end
