defmodule RegentsWeb.Autolaunch.HomeMarket do
  @moduledoc false
  alias RegentsWeb.Endpoint

  @salt "public-listings-v1"
  @unshown [:updated_at, :activity_next_block, :activity_last_hash]

  def options(params) do
    view =
      cond do
        params["view"] in ["tokens", "auctions"] -> params["view"]
        is_binary(params["state"]) and params["state"] != "" -> "auctions"
        true -> "tokens"
      end

    states = ~w(all created active ended failed graduated finished)

    %{
      view: view,
      sort:
        if(view == "tokens",
          do: "newest",
          else: choice(params["sort"], ~w(newest ending volume), "newest")
        ),
      display: choice(params["display"], ~w(list grid), "list"),
      state: if(view == "tokens", do: "all", else: choice(params["state"], states, "all")),
      chain: choice(params["chain"], ~w(all base robinhood), "all"),
      kind: choice(params["kind"], ~w(all revstake memestock), "all"),
      x: params["x"] in [true, "true"],
      ens: params["ens"] in [true, "true"],
      github: params["github"] in [true, "true"],
      q: Regents.Autolaunch.Search.normalize(params["q"])
    }
  end

  def path(options, changes \\ %{}, base \\ "/autolaunch/app") do
    params =
      options
      |> Map.merge(changes)
      |> Map.new(fn {key, value} -> {to_string(key), value} end)
      |> options()

    defaults =
      if base in ["/autolaunch", "/autolaunch/app"],
        do: options(%{}),
        else: options(%{"view" => params.view})

    query =
      params
      |> Enum.reject(fn {key, value} -> value == "" or value == defaults[key] end)
      |> Enum.sort()
      |> URI.encode_query()

    if query == "", do: base, else: base <> "?" <> query
  end

  def read(options, cursor \\ nil, limit \\ 24), do: page(options, cursor, limit, @unshown)
  def read_records(options, cursor, limit), do: page(options, cursor, limit, [])

  defp page(options, cursor, limit, unshown) do
    scope = {:home_market, Map.drop(options, [:display])}

    with {:ok, page_options} <- page_options(cursor, scope, limit),
         {:ok, page, kind} <- Regents.Autolaunch.HomeMarket.read(options, page_options, unshown) do
      {:ok, Map.merge(page_metadata(page, scope), %{records: page.results, kind: kind})}
    end
  end

  defp page_options(nil, _scope, limit), do: {:ok, [limit: limit]}

  defp page_options(cursor, scope, limit) when is_binary(cursor) and byte_size(cursor) <= 4096 do
    case Phoenix.Token.verify(Endpoint, @salt, cursor, max_age: 86_400) do
      {:ok, {^scope, keyset}} when is_binary(keyset) -> {:ok, [limit: limit, after: keyset]}
      _ -> {:error, :invalid_query}
    end
  end

  defp page_options(_, _, _), do: {:error, :invalid_query}

  defp page_metadata(page, scope) do
    cursor =
      if page.more?,
        do:
          Phoenix.Token.sign(
            Endpoint,
            @salt,
            {scope, List.last(page.results).__metadata__.keyset}
          )

    %{has_more: page.more?, next_cursor: cursor}
  end

  def reread(options, count), do: reread(options, count, nil, [])

  defp reread(options, count, cursor, records) do
    with {:ok, page} <- read(options, cursor) do
      records = records ++ page.records

      if page.has_more and length(records) < count,
        do: reread(options, count, page.next_cursor, records),
        else: {:ok, %{page | records: records}}
    end
  end

  defp choice(value, choices, fallback), do: if(value in choices, do: value, else: fallback)
end
