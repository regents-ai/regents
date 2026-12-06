defmodule Regents.Autolaunch.LaunchChain do
  @moduledoc false
  @chains [:base, :robinhood]

  def chains, do: @chains
  def label(:base), do: "Base"
  def label(:robinhood), do: "Robinhood"

  def time_estimate(chain, blocks) when is_integer(blocks) and blocks >= 0 do
    seconds = seconds(chain, blocks)

    cond do
      seconds < 60 -> "less than a minute"
      seconds < 90 * 60 -> about(seconds / 60, "minute")
      seconds < 36 * 3600 -> about(seconds / 3600, "hour")
      true -> about(seconds / 86_400, "day")
    end
  end

  def seconds(chain, blocks) when is_integer(blocks), do: blocks * seconds_per_block(chain)
  defp seconds_per_block(:base), do: 0.2
  defp seconds_per_block(:robinhood), do: 0.1

  defp about(amount, unit) do
    case round(amount) do
      1 -> "about 1 #{unit}"
      count -> "about #{count} #{unit}s"
    end
  end
end
