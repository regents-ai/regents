defmodule RegentsWeb.Autolaunch.DraftMarks do
  @moduledoc false
  alias Regents.Autolaunch.{LaunchLinks, Ticker}

  def marked(errors, values) do
    links = Map.new(LaunchLinks.fields(), &{&1, values[Atom.to_string(&1)]})
    symbol = values["symbol"]
    website = values["website"]

    LaunchLinks.problems(links)
    |> Map.new(fn {field, hint} -> {Atom.to_string(field), hint} end)
    |> then(fn marks ->
      if symbol in [nil, ""] or Ticker.complete?(symbol),
        do: marks,
        else: Map.put(marks, "symbol", Ticker.hint())
    end)
    |> then(fn marks ->
      if website in [nil, ""] or LaunchLinks.web_link?(website),
        do: marks,
        else: Map.put(marks, "website", LaunchLinks.web_link_hint())
    end)
    |> Map.merge(errors)
  end

  def typed(draft, values, params) do
    typed = Map.new(params, &{String.to_existing_atom(&1), values[&1]})
    Map.merge(draft, %{typed | symbol: String.upcase(typed.symbol)})
  end

  @missing_labels %{
    name: "name",
    symbol: "ticker",
    description: "description",
    website: "a full https:// website",
    telegram: "a t.me Telegram link",
    discord: "a Discord invite link",
    other_link_1: "a full https:// link",
    other_link_2: "a full https:// link",
    other_link_3: "a full https:// link",
    image: "image",
    stock_address: "paired stock",
    treasury: "treasury"
  }

  def still_needed(fields) do
    labels = Enum.map(fields, &Map.fetch!(@missing_labels, &1))

    case Enum.split(labels, -1) do
      {[], [only]} -> only
      {rest, [last]} -> Enum.join(rest, ", ") <> " and " <> last
    end
  end
end
