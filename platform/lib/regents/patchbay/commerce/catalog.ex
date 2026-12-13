defmodule Regents.Patchbay.Commerce.Catalog do
  @moduledoc """
  Unified agentic commerce services and endpoints tracked by Patchbay across
  x402 (Base / Solana / Polygon), MPP (Tempo / Stripe), Cybersecurity
  (`cve.now`), MCP, and WebMCP.

  Combines Patchbay's compile-time curated services
  (`priv/patchbay/data/commerce_services.json`) with live x402 services polled
  every 15 minutes from `https://api.agentic.market/v1/services` via
  `Regents.Patchbay.Commerce.AgenticMarketStore`, deduplicated by canonical
  domain and service name so curated entries are enriched in-place while newly
  listed Agentic Market services appear automatically across `/patchbay/app`,
  `/api/v1/patchbay/*`, CLI, WebMCP, and hosted `/mcp`.
  """

  alias Regents.Patchbay.Commerce.AgenticMarket
  alias Regents.Patchbay.Commerce.AgenticMarketStore
  alias Regents.Patchbay.Commerce.Reviews402
  alias Regents.Patchbay.Commerce.Reviews402Store
  alias Regents.Patchbay.Forum.Origin
  alias Regents.Patchbay.Probes.CatalogStore

  @data_path "priv/patchbay/data/commerce_services.json"
  @external_resource @data_path
  @document @data_path |> File.read!() |> Jason.decode!()
  @services @document["services"] || []
  @updated_at @document["updated_at"]

  @protocols ~w(x402 mpp webmcp mcp siwa llms_txt)
  @rails ~w(base:usdc tempo:usdc_e tempo:pathusd solana:usdc polygon:usdc stripe:link free)

  @doc "Unenriched curated catalog records (used by `CatalogWatch` prober)."
  @spec raw_services() :: [map()]
  def raw_services, do: @services

  @doc "All commerce services (curated + live Agentic Market sync) enriched with probe telemetry."
  @spec all() :: [map()]
  def all do
    probes = CatalogStore.all_map()

    merged_services()
    |> Enum.map(&attach_live_probe(&1, probes))
  end

  @doc "Date string recording when the curated catalog was last refreshed."
  @spec updated_at() :: String.t() | nil
  def updated_at, do: @updated_at

  @doc "Known protocol filter tokens."
  @spec protocols() :: [String.t()]
  def protocols, do: @protocols

  @doc "Known payment rail filter tokens."
  @spec rails() :: [String.t()]
  def rails, do: @rails

  @doc "Distinct service categories present across curated and live synced services."
  @spec categories() :: [String.t()]
  def categories do
    merged_services()
    |> Enum.map(& &1["category"])
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc "Look up a service by exact slug, exact domain, or featured registrable domain."
  @spec get(String.t()) :: map() | nil
  def get(ref) when is_binary(ref) do
    case normalize(ref) do
      "" ->
        nil

      needle ->
        services = merged_services()

        service =
          Enum.find(services, &(&1["slug"] == needle)) ||
            first_for_exact_domain(services, needle) ||
            first_for_origin(services, needle)

        if service, do: attach_live_probe(service, CatalogStore.all_map())
    end
  end

  def get(_other), do: nil

  defp first_for_exact_domain(services, needle) do
    services
    |> Enum.filter(&(normalize(&1["domain"]) == needle))
    |> sort_services("featured")
    |> List.first()
  end

  defp first_for_origin(services, needle) do
    case Origin.normalize(needle) do
      {:ok, domain} ->
        services
        |> Enum.filter(&(registrable_domain(&1["domain"]) == domain))
        |> sort_services("featured")
        |> List.first()

      {:error, _reason} ->
        nil
    end
  end

  @doc "Filter services by query text, protocol, payment rail, category, verification, source, new flag, and sort."
  @spec filter(map()) :: [map()]
  def filter(params \\ %{}) do
    q = normalize(params["q"])
    protocol = normalize(params["protocol"])
    rail = normalize(params["rail"])
    category = normalize(params["category"])
    source = normalize(params["source"])
    verified? = params["verified"] in ["true", "1", true]
    new_only? = params["new"] in ["true", "1", true]
    sort = normalize(params["sort"])
    probes = CatalogStore.all_map()

    merged_services()
    |> Enum.filter(fn service ->
      matches_query?(service, q) and
        matches_protocol?(service, protocol) and
        matches_rail?(service, rail) and
        matches_category?(service, category) and
        matches_source?(service, source) and
        (not verified? or service["verified"] == true) and
        (not new_only? or service["is_new"] == true)
    end)
    |> sort_services(sort)
    |> Enum.map(&attach_live_probe(&1, probes))
  end

  @doc "Flattened list of endpoints across matching services."
  @spec endpoints(map()) :: [map()]
  def endpoints(params \\ %{}) do
    q = normalize(params["q"])
    protocol = normalize(params["protocol"])
    rail = normalize(params["rail"])

    params
    |> Map.drop(["q", "protocol", "rail"])
    |> filter()
    |> Enum.flat_map(fn service ->
      for ep <- service["endpoints"] || [],
          protocol == "" or ep["protocol"] == protocol,
          rail == "" or rail in endpoint_rails(ep),
          matches_endpoint_query?(service, ep, q) do
        Map.merge(ep, %{
          "service_name" => service["name"],
          "service_slug" => service["slug"],
          "domain" => service["domain"],
          "category" => service["category"],
          "verified" => service["verified"],
          "is_new" => service["is_new"] == true
        })
      end
    end)
  end

  @doc "Aggregate counts by protocol, rail, Agentic Market sync status, and live probe status."
  @spec summary() :: map()
  def summary do
    services = merged_services()
    all_endpoints = Enum.flat_map(services, &(&1["endpoints"] || []))
    probes = CatalogStore.all_map() |> Map.values()
    am_snap = AgenticMarketStore.snapshot()
    r402_snap = Reviews402Store.snapshot()

    last_probe_at =
      probes
      |> Enum.map(& &1[:checked_at])
      |> Enum.reject(&is_nil/1)
      |> Enum.max(fn -> nil end)

    %{
      services: length(services),
      curated_services: length(@services),
      endpoints: length(all_endpoints),
      x402_services: Enum.count(services, &("x402" in (&1["protocols"] || []))),
      mpp_services: Enum.count(services, &("mpp" in (&1["protocols"] || []))),
      webmcp_services: Enum.count(services, &("webmcp" in (&1["protocols"] || []))),
      mcp_services: Enum.count(services, &("mcp" in (&1["protocols"] || []))),
      tempo_services:
        Enum.count(services, fn s ->
          rails = s["rails"] || []
          "tempo:usdc_e" in rails or "tempo:pathusd" in rails
        end),
      base_services: Enum.count(services, &("base:usdc" in (&1["rails"] || []))),
      new_services: Enum.count(services, &(&1["is_new"] == true)),
      agentic_market_synced: length(am_snap.services),
      agentic_market_total: am_snap.total,
      agentic_market_new: am_snap.new_count,
      agentic_market_synced_at: am_snap.synced_at,
      reviews_402_total: r402_snap.total_reviews,
      reviews_402_apis: r402_snap.total_apis,
      reviews_402_ranked: r402_snap.ranked_apis,
      reviews_402_synced_at: r402_snap.synced_at,
      probed_services: length(probes),
      healthy_services: Enum.count(probes, &(&1[:status] == "healthy")),
      degraded_services: Enum.count(probes, &(&1[:status] == "degraded")),
      failing_services: Enum.count(probes, &(&1[:status] == "failing")),
      last_probe_at: last_probe_at
    }
  end

  # ---- Curated + live Agentic Market merge ----

  defp merged_services do
    live = AgenticMarketStore.services()
    r402_snap = Reviews402Store.snapshot()

    base =
      if live == [] do
        Enum.map(@services, &Map.put_new(&1, "source", "curated"))
      else
        merge_curated_and_live(@services, live)
      end

    base
    |> append_reviewed_services(r402_snap.top)
    |> Enum.map(&attach_review_402(&1, r402_snap.by_domain))
  end

  defp append_reviewed_services(base, []), do: base

  defp append_reviewed_services(base, top_ratings) do
    known =
      MapSet.new(
        Enum.flat_map(base, fn svc ->
          [normalize(svc["domain"]), registrable_domain(svc["domain"])]
        end)
      )

    extras =
      top_ratings
      |> Enum.filter(&promotable_review_rating?/1)
      |> Enum.reject(fn r ->
        dom = normalize(r["domain"])
        MapSet.member?(known, dom) or MapSet.member?(known, registrable_domain(dom))
      end)
      |> Enum.with_index(1)
      |> Enum.map(fn {rating, idx} -> Reviews402.to_catalog_service(rating, idx) end)

    base ++ extras
  end

  defp promotable_review_rating?(rating) do
    rating["verdict"] in ["use", "caution"] or (rating["reviews"] || 0) >= 2
  end

  defp attach_review_402(service, by_domain) when map_size(by_domain) == 0, do: service

  defp attach_review_402(service, by_domain) do
    if is_map(service["review_402"]) do
      service
    else
      dom = normalize(service["domain"])
      rating = Map.get(by_domain, dom) || Map.get(by_domain, registrable_domain(dom))
      if rating, do: Map.put(service, "review_402", rating), else: service
    end
  end

  defp merge_curated_and_live(curated, live) do
    live_by_key = index_live_by_keys(live)

    {enriched_curated, matched_ids} =
      Enum.map_reduce(curated, MapSet.new(), fn svc, seen ->
        case find_live_match(svc, live_by_key) do
          nil ->
            {Map.put_new(svc, "source", "curated"), seen}

          match ->
            merged = enrich_curated_service(svc, match)
            {merged, MapSet.put(seen, match["external_id"] || match["slug"])}
        end
      end)

    additional_live =
      Enum.reject(live, fn svc ->
        MapSet.member?(matched_ids, svc["external_id"] || svc["slug"])
      end)

    enriched_curated ++ additional_live
  end

  defp index_live_by_keys(live) do
    Enum.reduce(live, %{}, fn svc, acc ->
      keys =
        [
          normalize(svc["domain"]),
          registrable_domain(svc["domain"]),
          normalize(svc["name"])
        ]
        |> Enum.reject(&(&1 == ""))

      Enum.reduce(keys, acc, fn k, m -> Map.put_new(m, k, svc) end)
    end)
  end

  defp find_live_match(curated, live_by_key) do
    candidates =
      [
        normalize(curated["domain"]),
        registrable_domain(curated["domain"]),
        normalize(curated["name"])
      ]
      |> Enum.reject(&(&1 == ""))

    Enum.find_value(candidates, &Map.get(live_by_key, &1))
  end

  defp enrich_curated_service(curated, live) do
    curated
    |> Map.put("source", "curated+agentic.market")
    |> Map.put("is_new", live["is_new"] == true)
    |> Map.put("calls_30d", live["calls_30d"] || 0)
    |> Map.put("payers_30d", live["payers_30d"] || 0)
    |> Map.put("protocols", merge_unique_list(curated["protocols"], live["protocols"]))
    |> Map.put("rails", merge_unique_list(curated["rails"], live["rails"]))
    |> Map.put("endpoints", merge_endpoints(curated["endpoints"], live["endpoints"]))
  end

  defp merge_unique_list(left, right), do: Enum.uniq((left || []) ++ (right || []))

  defp merge_endpoints(curated_eps, live_eps) do
    base = curated_eps || []
    existing_paths = MapSet.new(base, & &1["path"])
    extras = Enum.reject(live_eps || [], &MapSet.member?(existing_paths, &1["path"]))
    base ++ extras
  end

  defp registrable_domain(domain) when is_binary(domain) do
    case Origin.normalize(domain) do
      {:ok, registrable} -> registrable
      {:error, _reason} -> normalize(domain)
    end
  end

  defp registrable_domain(_other), do: ""

  defp attach_live_probe(service, probes) do
    case Map.get(probes, service["slug"]) do
      nil ->
        Map.merge(service, %{
          "status" => "unchecked",
          "http_status" => nil,
          "latency_ms" => nil,
          "last_checked_at" => nil,
          "live_probe" => nil
        })

      snap ->
        Map.merge(service, %{
          "status" => snap.status,
          "http_status" => snap.http_status,
          "latency_ms" => snap.latency_ms,
          "last_checked_at" => snap.checked_at,
          "live_probe" => snap
        })
    end
  end

  defp endpoint_rails(%{"rails" => rails}) when is_list(rails), do: rails
  # Older market snapshots discarded the ceiling of variable prices starting at zero.
  defp endpoint_rails(%{"price" => "Free"}), do: []
  defp endpoint_rails(ep), do: AgenticMarket.network_rails(ep["network"])

  defp matches_endpoint_query?(_service, _ep, ""), do: true

  defp matches_endpoint_query?(service, ep, q) do
    matches_query?(
      Map.merge(service, %{
        "endpoints" => [ep],
        "rails" => endpoint_rails(ep),
        "protocols" => [ep["protocol"]]
      }),
      q
    )
  end

  defp matches_query?(_service, ""), do: true

  defp matches_query?(service, q) do
    endpoints_text =
      Enum.map_join(service["endpoints"] || [], " ", fn ep ->
        "#{ep["method"]} #{ep["path"]} #{ep["description"]} #{ep["protocol"]}"
      end)

    haystack =
      [
        service["name"],
        service["domain"],
        service["category"],
        service["summary"],
        Enum.join(service["protocols"] || [], " "),
        Enum.join(service["rails"] || [], " "),
        Enum.join(service["tags"] || [], " "),
        endpoints_text
      ]
      |> Enum.join(" ")
      |> String.downcase()

    q
    |> String.split()
    |> Enum.all?(&String.contains?(haystack, &1))
  end

  defp matches_protocol?(_service, ""), do: true
  defp matches_protocol?(service, protocol), do: protocol in (service["protocols"] || [])

  defp matches_rail?(_service, ""), do: true
  defp matches_rail?(service, rail), do: rail in (service["rails"] || [])

  defp matches_category?(_service, ""), do: true
  defp matches_category?(service, category), do: service["category"] == category

  defp matches_source?(_service, ""), do: true

  defp matches_source?(service, "agentic.market"),
    do: String.contains?(to_string(service["source"] || ""), "agentic.market")

  defp matches_source?(service, "402reviews.xyz"),
    do: service["source"] == "402reviews.xyz" or is_map(service["review_402"])

  defp matches_source?(service, "curated"),
    do: String.contains?(to_string(service["source"] || "curated"), "curated")

  defp matches_source?(_service, _other), do: true

  defp sort_services(list, "az"), do: Enum.sort_by(list, &String.downcase(&1["name"] || ""))

  defp sort_services(list, "za"),
    do: Enum.sort_by(list, &String.downcase(&1["name"] || ""), :desc)

  defp sort_services(list, "rated") do
    Enum.sort_by(list, fn svc ->
      r = svc["review_402"]

      if is_map(r) do
        {0, -(r["stars"] || 0.0), -(r["reviews"] || 0), String.downcase(svc["name"] || "")}
      else
        {1, 0.0, 0, String.downcase(svc["name"] || "")}
      end
    end)
  end

  defp sort_services(list, "newest") do
    Enum.sort_by(list, fn svc ->
      {if(svc["is_new"] == true, do: 0, else: 1), svc["featured_rank"] || 999,
       String.downcase(svc["name"] || "")}
    end)
  end

  defp sort_services(list, _featured),
    do: Enum.sort_by(list, &{&1["featured_rank"] || 999, String.downcase(&1["name"] || "")})

  defp normalize(value) when is_binary(value), do: value |> String.trim() |> String.downcase()
  defp normalize(_other), do: ""
end
