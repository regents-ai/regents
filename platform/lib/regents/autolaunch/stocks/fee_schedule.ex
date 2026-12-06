defmodule Regents.Autolaunch.Stocks.FeeSchedule do
  @moduledoc false

  @v2 %{pool_fee: 3_000, lanes: [creator: 30, regent: 100, stakers: 300]}
  @v1 %{pool_fee: 3_000, lanes: [regent: 100, stakers: 100]}
  @schedules %{
    {:base, :v3} => @v2,
    {:base, :v2} => @v2,
    {:robinhood, :v2} => @v2,
    {:base, :v1} => @v1,
    {:robinhood, :v1} => @v1
  }

  @receivers %{
    creator: {"Creator's fee", "the wallet that created the launch"},
    regent: {"REGENT stakers' fee", "REGENT staking"},
    stakers: {"Token stakers' fee", "the token’s staking, which sends 2% of it to Regent"}
  }

  @type chain :: :base | :robinhood
  @type version :: :v1 | :v2 | :v3
  @type lane :: %{
          key: :pool | :creator | :regent | :stakers,
          label: String.t(),
          rate: String.t(),
          charged_on: :paid | :stock,
          receiver: String.t()
        }

  def pool_fee(chain, version), do: Map.fetch!(@schedules, {chain, version}).pool_fee

  def lanes(chain, version) do
    schedule = Map.fetch!(@schedules, {chain, version})

    pool = %{
      key: :pool,
      label: "Pool fee",
      rate: percent(div(schedule.pool_fee, 100)),
      charged_on: :paid,
      receiver:
        "the pool’s liquidity; the fees the locked liquidity collects go to the token’s staking"
    }

    [
      pool
      | Enum.map(schedule.lanes, fn {key, bps} ->
          {label, receiver} = Map.fetch!(@receivers, key)

          %{
            key: key,
            label: label,
            rate: percent(bps),
            charged_on: :stock,
            receiver: receiver(key, chain, receiver)
          }
        end)
    ]
  end

  def lane(chain, version, key), do: Enum.find(lanes(chain, version), &(&1.key == key))
  def charged_on(:paid), do: "the token the trader pays with"
  def charged_on(:stock), do: "the stock amount of every trade, before fees"

  def terms(chain),
    do:
      Enum.map(
        lanes(chain, :v2),
        &{&1.label, "#{&1.rate} of #{charged_on(&1.charged_on)}, to #{&1.receiver}"}
      )

  defp receiver(:regent, :base, _default), do: "REGENT staking after conversion to USDC"

  defp receiver(:regent, :robinhood, _default),
    do: "a Regent contract on Robinhood Chain as USDG, held until the transfer to Base is set up"

  defp receiver(_lane, _chain, default), do: default

  defp percent(hundredths),
    do:
      "#{div(hundredths, 100)}.#{hundredths |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")}%"
end
