defmodule Regents.Autolaunch.LaunchLinks do
  @moduledoc false
  @others [:other_link_1, :other_link_2, :other_link_3]
  @fields [:telegram, :discord | @others]

  @patterns %{
    telegram: ~r{\Ahttps://t\.me/[A-Za-z0-9_+/-]+\z},
    discord: ~r{\Ahttps://(discord\.gg|discord\.com/invite)/[A-Za-z0-9-]+\z}
  }

  @hints %{
    telegram: "Use a link that starts with https://t.me/",
    discord: "Use an invite link that starts with https://discord.gg/"
  }

  @other_hint "Use a full link that starts with https://"

  def fields, do: @fields

  def problems(draft) do
    for field <- @fields, problem?(field, Map.get(draft, field)), do: {field, hint(field)}
  end

  defp problem?(_field, value) when value in [nil, ""], do: false
  defp problem?(field, value), do: not link?(field, value)

  def others(draft),
    do: @others |> Enum.map(&Map.get(draft, &1)) |> Enum.reject(&(&1 in [nil, ""]))

  defp link?(field, value) when field in [:telegram, :discord],
    do: byte_size(value) <= 256 and value =~ Map.fetch!(@patterns, field)

  defp link?(_other, value), do: web_link?(value)

  def web_link?(value) do
    byte_size(value) <= 256 and
      match?(%URI{scheme: "https", host: host} when host not in [nil, ""], URI.parse(value)) and
      not String.contains?(value, [" ", "\n", "\t"])
  end

  def web_link_hint, do: @other_hint
  defp hint(field), do: Map.get(@hints, field, @other_hint)
end
