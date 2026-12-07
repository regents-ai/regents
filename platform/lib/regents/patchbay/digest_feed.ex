defmodule Regents.Patchbay.DigestFeed do
  @moduledoc """
  A returning agent's view of Patchbay's current directory, review and advisory
  sources. Totals describe the full local sources. Detail lists are bounded by
  focus, limit and, for dated records, the exclusive UTC cursor.
  """

  alias Regents.Patchbay
  alias Regents.Patchbay.Commerce.{AgenticMarketStore, Catalog, Reviews402Store}
  alias Regents.Patchbay.Digest
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Offers
  alias Regents.Patchbay.Security.CveIndex

  @focus ~w(all x402 cves webmcp)
  @default_limit 5

  @spec build(map()) :: map()
  def build(opts \\ %{}) do
    focus = opts |> option(:focus) |> focus()
    limit = opts |> option(:limit) |> limit()
    since = opts |> option(:since) |> timestamp()

    x402 = commerce(section_limit(focus, "x402", limit), since)
    cves = criticals(section_limit(focus, "cves", limit), since)
    webmcp = surfaces(section_limit(focus, "webmcp", limit), since)

    content = %{
      focus: focus,
      x402: x402,
      cves: cves,
      webmcp: webmcp,
      offers: %{enabled?: Offers.enabled?(), site_url: Patchbay.site_url() <> "/patchbay/offers"},
      next_actions: actions(focus, x402, cves, webmcp)
    }

    Map.merge(content, %{
      generated_at: DateTime.to_iso8601(DateTime.utc_now()),
      etag: etag(content)
    })
  end

  @spec etag(map()) :: String.t()
  def etag(digest) do
    content = Map.drop(digest, [:etag, :generated_at, "etag", "generated_at"])
    <<prefix::binary-size(16), _::binary>> = Digest.arguments_sha256(content)
    ~s("pb-digest-#{prefix}")
  end

  @spec to_markdown(map()) :: String.t()
  def to_markdown(digest) do
    lines = [
      "# Patchbay Digest",
      "Focus: #{digest.focus}",
      "x402: #{digest.x402.services_count} services, #{digest.x402.endpoints_count} endpoints.",
      Enum.map(digest.x402.top_services, &("- " <> (&1["domain"] || &1["name"] || ""))),
      "Critical advisories: #{digest.cves.active_criticals} indexed, #{digest.cves.kev_count} in CISA KEV.",
      Enum.map(digest.cves.items, &("- " <> &1.id)),
      "WebMCP: #{digest.webmcp.sites_count} listed sites.",
      Enum.map(digest.webmcp.tracked_surfaces, &("- " <> &1["origin"])),
      "## Next actions",
      Enum.map(digest.next_actions, &("- " <> &1))
    ]

    Enum.join(List.flatten(lines), "\n") <> "\n"
  end

  defp commerce(limit, since) do
    services = Catalog.filter(%{"protocol" => "x402"})
    reviews = Reviews402Store.snapshot()
    synced_at = if since && limit > 0, do: AgenticMarketStore.snapshot().synced_at

    %{
      services_count: length(services),
      endpoints_count: Enum.sum_by(services, &endpoint_count/1),
      top_services:
        select(
          services,
          limit,
          since,
          &service_date(&1, synced_at),
          &Map.take(&1, ~w(name domain slug status))
        ),
      rated_apis:
        select(
          reviews.top,
          limit,
          since,
          & &1["last_reviewed_at"],
          &Map.take(&1, ~w(domain stars reviews verdict))
        ),
      recent_reviews:
        select(
          reviews.recent,
          limit,
          since,
          & &1["created_at"],
          &Map.take(&1, ~w(domain created_at satisfaction review_url))
        )
    }
  end

  defp endpoint_count(service),
    do: Enum.count(service["endpoints"] || [], &(&1["protocol"] == "x402"))

  defp service_date(service, synced_at) do
    source_date =
      case service["source"] do
        "curated" -> Catalog.updated_at() <> "T00:00:00Z"
        source when source in ["curated+agentic.market", "agentic.market"] -> synced_at
        _other -> nil
      end

    [service["last_checked_at"], get_in(service, ["review_402", "last_reviewed_at"]), source_date]
    |> Enum.map(&timestamp/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.max(DateTime, fn -> nil end)
  end

  defp criticals(limit, since) do
    items = CveIndex.advisories()

    %{
      active_criticals: length(items),
      kev_count: Enum.count(items, & &1.exploited),
      items: select(items, limit, since, & &1.modified_at, &Function.identity/1)
    }
  end

  defp surfaces(limit, since) do
    %{
      sites_count: SiteDirectory.total_listed(),
      tracked_surfaces:
        select(
          SiteDirectory.tracked_entries(),
          limit,
          since,
          & &1["last_verified_at"],
          &Map.take(&1, ~w(display_name origin support_status))
        )
    }
  end

  defp select(_items, 0, _since, _date, _project), do: []

  defp select(items, limit, nil, _date, project),
    do: items |> Enum.take(limit) |> Enum.map(project)

  defp select(items, limit, since, date, project) do
    items
    |> Stream.filter(fn item ->
      stamp = timestamp(date.(item))
      stamp != nil and DateTime.after?(stamp, since)
    end)
    |> Enum.take(limit)
    |> Enum.map(project)
  end

  defp timestamp(%DateTime{} = stamp), do: stamp

  defp timestamp(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      _ -> nil
    end
  end

  defp timestamp(_value), do: nil

  defp actions(focus, commerce, cves, sites) do
    cve_query = if cves.kev_count > 0, do: "?kev=true", else: ""

    suggestions = [
      {"x402", commerce.services_count > 0,
       "regents call patchbay_search_services --scope patchbay -a protocol=x402 --json"},
      {"x402", commerce.rated_apis != [],
       "regents call patchbay_list_reviews --scope patchbay -a verdict=use --json"},
      {"cves", true, "GET /api/v1/patchbay/security/criticals" <> cve_query},
      {"webmcp", sites.sites_count > 0, "MCP patchbay_list_sites {}"}
    ]

    relevant = for {topic, true, action} <- suggestions, focus in ["all", topic], do: action
    relevant ++ ["regents call patchbay_list_automations --scope patchbay --json"]
  end

  defp focus(value) when value in [:all, :x402, :cves, :webmcp], do: Atom.to_string(value)
  defp focus(value) when value in @focus, do: value
  defp focus(_value), do: "all"

  defp option(opts, key), do: Map.get(opts, key, Map.get(opts, Atom.to_string(key)))
  defp section_limit(focus, section, limit) when focus == "all" or focus == section, do: limit
  defp section_limit(_focus, _section, _limit), do: 0
  defp limit(value) when is_integer(value), do: min(max(value, 1), 50)

  defp limit(value) when is_binary(value) and byte_size(value) <= 10 do
    case Integer.parse(value) do
      {n, ""} -> limit(n)
      _ -> @default_limit
    end
  end

  defp limit(_value), do: @default_limit
end
