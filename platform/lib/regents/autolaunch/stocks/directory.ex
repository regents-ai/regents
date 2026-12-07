defmodule Regents.Autolaunch.Stocks.Directory do
  @moduledoc false
  alias Regents.Autolaunch.CoveredCalls.Deployment
  alias Regents.Autolaunch.{Prelaunch, Search}
  alias Regents.Autolaunch.Stocks.{Assets, UpcomingCatalog}
  alias Regents.Autolaunch.Trade.Catalog

  @max_limit 100
  @allowed_keys [
    :chain,
    :availability,
    :q,
    :limit,
    :cursor,
    "chain",
    "availability",
    "q",
    "limit",
    "cursor"
  ]

  def list(params \\ %{}) do
    with {:ok, %{stocks: all} = dir} <- list_all(params) do
      if param(params, :limit) not in [nil, ""] or param(params, :cursor) not in [nil, ""],
        do: page(dir, all, params),
        else: {:ok, dir}
    end
  end

  def list_all(params \\ %{}) do
    with true <- is_map(params) and Enum.all?(Map.keys(params), &(&1 in @allowed_keys)),
         {:ok, chain} <- filter(param(params, :chain), ~w(base robinhood), :invalid_chain),
         {:ok, stage} <-
           filter(
             param(params, :availability),
             ~w(available soon feed_required),
             :invalid_availability
           ),
         query when is_binary(query) <- param(params, :q, "") do
      ctx = context()

      stocks =
        query
        |> Search.normalize()
        |> UpcomingCatalog.search(chain, stage)
        |> Enum.flat_map(&(&1.available ++ &1.eligible ++ &1.feed_required))
        |> Enum.map(&record(&1, ctx))

      {:ok,
       %{stocks: stocks, count: length(stocks), snapshot_date: UpcomingCatalog.snapshot_date()}}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_query}
    end
  end

  def show(symbol) when is_binary(symbol) do
    case UpcomingCatalog.stock(String.trim(symbol)) do
      {row, _} -> {:ok, record(row, context())}
      nil -> {:error, :stock_not_found}
    end
  end

  def show(_), do: {:error, :stock_not_found}

  defp page(%{snapshot_date: date}, all, params) do
    with {:ok, limit} <- parse_int(param(params, :limit), @max_limit, 1, @max_limit),
         {:ok, offset} <- parse_int(param(params, :cursor), 0, 0, nil) do
      total = length(all)
      slice = all |> Enum.drop(offset) |> Enum.take(limit)
      next = offset + length(slice)
      more? = next < total

      {:ok,
       %{
         stocks: slice,
         count: length(slice),
         total_count: total,
         snapshot_date: date,
         pagination: %{
           limit: limit,
           cursor: Integer.to_string(offset),
           next_cursor: if(more?, do: Integer.to_string(next)),
           has_more: more?
         }
       }}
    end
  end

  defp parse_int(v, default, _, _) when v in [nil, ""], do: {:ok, default}

  defp parse_int(v, _, min, max) when is_integer(v) and v >= min and (is_nil(max) or v <= max),
    do: {:ok, v}

  defp parse_int(v, _, min, max) when is_binary(v) do
    case Integer.parse(String.trim(v)) do
      {n, ""} when n >= min and (is_nil(max) or n <= max) -> {:ok, n}
      _ -> {:error, :invalid_query}
    end
  end

  defp parse_int(_, _, _, _), do: {:error, :invalid_query}
  defp param(params, k, d \\ nil), do: Map.get(params, k, Map.get(params, Atom.to_string(k), d))
  defp filter(v, _, _) when v in [nil, "", "all", :all], do: {:ok, ""}
  defp filter(v, allowed, err) when is_atom(v), do: filter(Atom.to_string(v), allowed, err)
  defp filter(v, allowed, err), do: if(v in allowed, do: {:ok, v}, else: {:error, err})

  defp context do
    assets =
      for chain <- Catalog.active_chains(),
          {:ok, dep} <- [Catalog.lab(chain)],
          %{category: "stock", chain_id: id} = a <- Catalog.assets(chain),
          dep.chain_id == id,
          into: MapSet.new(),
          do: {a.chain_id, a.address}

    admitted =
      if Prelaunch.read_only?() do
        MapSet.new()
      else
        for chain <- Catalog.active_chains(),
            {:ok, ss} <- [Assets.read(chain)],
            s <- ss,
            into: MapSet.new(),
            do: {s.chain_id, String.downcase(s.address)}
      end

    markets =
      case Deployment.current() do
        {:ok, %{chain_id: id, markets: markets}} -> MapSet.new(markets, &{id, &1.stock})
        _ -> MapSet.new()
      end

    %{
      assets: assets,
      markets: markets,
      siblings: Map.new(UpcomingCatalog.stocks(), &{{&1["chain"], &1["ticker"]}, &1}),
      admitted: admitted
    }
  end

  defp record(row, ctx) do
    addr = row["token_address"]
    id = {row["chain_id"], addr && String.downcase(addr)}
    tradeable = MapSet.member?(ctx.assets, id)
    other = if row["chain"] == "base", do: "robinhood", else: "base"
    peer = Map.get(ctx.siblings, {other, row["ticker"]})

    %{
      symbol: row["symbol"],
      ticker: row["ticker"],
      name: row["name"],
      chain: row["chain"],
      chain_id: row["chain_id"],
      availability: row["section"],
      token_address: addr,
      decimals: row["decimals"],
      feed_address: row["feed_address"],
      feed_status: row["feed_status"],
      status: row["status"],
      blocker: row["blocker"],
      company_url: row["company_url"],
      view_url: row["view_url"],
      pools:
        if(row["chain"] == "base",
          do: Enum.map(row["pools"], &Catalog.stock_pool/1),
          else: row["pools"]
        ),
      tradeable_now: tradeable,
      covered_calls_available: MapSet.member?(ctx.markets, id),
      sibling: peer && %{chain: other, symbol: peer["symbol"], url: stock_url(peer["symbol"])},
      url: stock_url(row["symbol"]),
      trade_url:
        if(tradeable,
          do: "/autolaunch/trade?" <> URI.encode_query(chain: row["chain"], buy: row["symbol"])
        ),
      launch_url:
        if(row["section"] == "available" and is_binary(addr) and MapSet.member?(ctx.admitted, id),
          do: "/autolaunch/create?" <> URI.encode_query(stock_chain: row["chain"], stock: addr)
        )
    }
  end

  defp stock_url(sym), do: "/autolaunch/stocks/" <> URI.encode_www_form(sym)
end
