defmodule Regents.Autolaunch.Stocks.UpcomingCatalog do
  @moduledoc false
  @source Application.app_dir(:regents, "priv/autolaunch/stocks/upcoming-2026-11-30.json")
  @external_resource @source
  @snapshot @source |> File.read!() |> Jason.decode!()
  @stocks Map.fetch!(@snapshot, "stocks")
  @snapshot_date Map.fetch!(@snapshot, "snapshot_date")
  @chains [base: "Base", robinhood: "Robinhood"]

  alias Regents.Autolaunch.Search

  def filters(params) do
    %{
      q: Search.normalize(params["q"]),
      chain: choice(params["chain"], ~w(base robinhood)),
      availability: choice(params["availability"], ~w(available soon feed_required))
    }
    |> Map.reject(fn {_key, value} -> value == "" end)
  end

  defp choice(value, allowed), do: if(value in allowed, do: value, else: "")
  def snapshot_date, do: @snapshot_date
  def stocks, do: @stocks

  def chains do
    Enum.map(@chains, fn {chain, name} ->
      grouped =
        @stocks
        |> Enum.filter(&(&1["chain"] == Atom.to_string(chain)))
        |> Enum.map(&status/1)
        |> Enum.group_by(& &1["section"])

      %{
        chain: chain,
        name: name,
        available: sorted(grouped, "available"),
        eligible: sorted(grouped, "soon"),
        feed_required: sorted(grouped, "feed_required")
      }
    end)
  end

  def search(query, network, availability) do
    terms = query |> String.downcase() |> String.split()

    for %{chain: chain} = column <- chains(), network in ["", Atom.to_string(chain)] do
      %{
        column
        | available: matching(column.available, terms, availability in ["", "available"]),
          eligible: matching(column.eligible, terms, availability in ["", "soon"]),
          feed_required:
            matching(column.feed_required, terms, availability in ["", "feed_required"])
      }
    end
  end

  defp matching(stocks, terms, true), do: Enum.filter(stocks, &matches?(&1, terms))
  defp matching(_stocks, _terms, false), do: []
  defp matches?(_stock, []), do: true

  defp matches?(stock, terms) do
    fields =
      stock
      |> Map.take(~w(name symbol ticker chain token_address))
      |> Map.values()
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.downcase/1)

    Enum.all?(terms, fn term -> Enum.any?(fields, &String.contains?(&1, term)) end)
  end

  def stock(symbol) do
    wanted = String.downcase(symbol)

    with %{} = stock <- Enum.find(@stocks, &(String.downcase(&1["symbol"]) == wanted)) do
      chain = String.to_existing_atom(stock["chain"])
      {status(stock), %{chain: chain, name: Keyword.fetch!(@chains, chain)}}
    end
  end

  defp status(%{"section" => "available"} = stock), do: Map.put(stock, "status", nil)

  defp status(%{"section" => "soon"} = stock),
    do: Map.put(stock, "status", "Not open for launches yet")

  defp status(%{"section" => "feed_required"} = stock),
    do: Map.put(stock, "status", "Chainlink feed required; other checks may also be pending")

  defp sorted(grouped, "available"),
    do: grouped |> Map.get("available", []) |> Enum.sort_by(& &1["symbol"])

  defp sorted(grouped, section) do
    grouped
    |> Map.get(section, [])
    |> Enum.sort_by(&{&1["rank"] || 1_000, &1["ticker"], &1["id"]})
  end
end
