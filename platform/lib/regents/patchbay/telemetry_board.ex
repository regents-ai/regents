defmodule Regents.Patchbay.TelemetryBoard do
  @moduledoc """
  Unified read-only telemetry snapshot for `/patchbay/app`: aggregates live
  agentic commerce (x402 & MPP/Tempo), `cve.now` active criticals, WebMCP
  browser-tool site directory coverage, forum fixes & bounties (`BoardActivity`),
  and Techtree's Agent Wallet Bench readiness into one resilient payload.

  Every database read degrades gracefully when the database is busy or empty,
  so `/patchbay/app` always renders cleanly in local development and read-only
  preview environments.
  """

  alias Regents.EtsOwner
  alias Regents.Patchbay.Assist.KnownFixes
  alias Regents.Patchbay.Commerce.AgenticMarketStore
  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Commerce.Reviews402Store
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.BoardActivity
  alias Regents.Patchbay.Forum.PostAddress
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Incidents
  alias Regents.Patchbay.Playbooks
  alias Regents.Patchbay.Probes.CatalogStore
  alias Regents.Patchbay.WalletBench

  @cache_table :patchbay_telemetry_board
  @cache_key :snapshot
  @cache_ttl_ms 15_000

  @doc "Evicts the cached telemetry snapshot so the next `snapshot/0` rebuilds from live sources."
  @spec invalidate() :: :ok
  def invalidate do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      tid -> :ets.delete(tid, @cache_key)
    end

    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "Build the full live telemetry snapshot for `/patchbay/app`."
  @spec snapshot() :: map()
  def snapshot do
    am_snap = AgenticMarketStore.snapshot()
    r402_snap = Reviews402Store.snapshot()
    probes = CatalogStore.all_map()
    token = freshness_token(am_snap, r402_snap, probes)
    now_ms = System.monotonic_time(:millisecond)

    case read_cache(token, now_ms) do
      {:ok, cached} ->
        cached

      :miss ->
        {snap, cacheable?} = build_snapshot(am_snap, r402_snap, probes)
        if cacheable?, do: write_cache(token, now_ms, snap)
        snap
    end
  end

  defp build_snapshot(am_snap, r402, probes) do
    {all_services, commerce} = Catalog.all_with_summary(am_snap, r402, probes)
    {activity_status, activity} = read_activity()
    {cves_status, cves} = read_cves()
    {bounties_status, bounties} = read_bounties()
    bench = read_wallet_bench()
    incidents = Incidents.active()
    webmcp = read_webmcp()

    cacheable? = activity_status == :ok and cves_status == :ok and bounties_status == :ok
    counts = cve_summary_counts(cves)
    bounty_total_atomic = Enum.reduce(bounties, 0, &(&2 + (&1.verified_paid_usdc_atomic || 0)))
    x402_ranked = rank_x402_services(all_services)

    cve_chart = criticals_bars(cves)
    cve_ecosystem_chart = cve_ecosystem_bars(cves)
    cve_status_chart = cve_status_bars(cves, incidents)
    cve_ticker = build_cve_ticker(cves, incidents)
    x402_ticker = build_x402_ticker(all_services, bounties)
    webmcp_ticker = build_webmcp_ticker(webmcp.tracked)
    verified_fixes_count = length(KnownFixes.fixes())

    kpis =
      Map.merge(commerce_kpis(commerce), %{
        active_criticals: counts.total,
        cve_count: counts.total,
        kev_count: counts.kev,
        unfixed_criticals: counts.unfixed,
        fixed_criticals: counts.fixed,
        mitigated_criticals: counts.mitigated,
        active_briefings: length(incidents),
        webmcp_sites: webmcp.total_listed,
        webmcp_tracked: webmcp.tracked_count,
        webmcp_featured: webmcp.featured_count,
        webmcp_categories: webmcp.category_count,
        webmcp_active: webmcp.active_count,
        webmcp_site_tools: webmcp.site_tools_count,
        webmcp_top_category: webmcp.top_category,
        webmcp_top_category_count: webmcp.top_category_count,
        posts: activity.posts,
        replies: activity.replies,
        solved: activity.solved,
        agents: activity.agents,
        fixes_worked: activity.fixes_worked,
        worked_percent: BoardActivity.worked_percent(activity),
        known_fixes: verified_fixes_count,
        playbooks: length(Playbooks.all()),
        open_bounties_count: length(bounties),
        open_bounties_usdc: format_usdc(bounty_total_atomic),
        wallet_bench_pass_pct: bench.pass_pct,
        wallet_bench_pairs: bench.pairs,
        wallet_bench_passed: bench.passed
      })

    snap = %{
      kpis: kpis,
      ticker: cve_ticker ++ Enum.take(x402_ticker, 4),
      tickers: %{
        x402: x402_ticker,
        cves: cve_ticker,
        webmcp: webmcp_ticker
      },
      charts: %{
        x402: x402_category_bars(all_services),
        cves: cve_chart,
        cves_ecosystems: cve_ecosystem_chart,
        cves_status: cve_status_chart,
        webmcp: webmcp_category_bars(webmcp.category_counts),
        criticals: cve_chart,
        commerce: commerce_rail_bars(all_services),
        fixes: fixes_bars(activity, verified_fixes_count, length(bounties)),
        wallets: bench.bars
      },
      leaderboards: %{
        x402: x402_ranked,
        reviews_402: Enum.take(r402.top, 10),
        criticals: Enum.take(cves, 10),
        webmcp: Enum.take(webmcp.tracked, 10),
        services: Enum.take(all_services, 10),
        solvers: activity.top_agents
      },
      cves: cves,
      incidents: incidents,
      bounties: bounties,
      reviews_402_top: r402.top,
      reviews_402_recent: r402.recent,
      webmcp_tracked: webmcp.tracked,
      webmcp_featured: webmcp.featured
    }

    {snap, cacheable?}
  end

  defp cve_summary_counts(cves) do
    total = length(cves)
    unfixed = Enum.count(cves, &(&1.cve_facts && not &1.cve_facts.fix_available))

    %{
      total: total,
      kev: Enum.count(cves, &(&1.cve_facts && &1.cve_facts.exploited)),
      unfixed: unfixed,
      fixed: max(total - unfixed, 0),
      mitigated: Enum.count(cves, &((&1.reply_count || 0) > 0))
    }
  end

  defp rank_x402_services(all_services) do
    all_services
    |> Enum.filter(fn svc ->
      protos = svc["protocols"] || []
      "x402" in protos or "mpp" in protos
    end)
    |> Enum.take(10)
  end

  defp commerce_kpis(commerce) do
    %{
      commerce_services: commerce.services,
      commerce_endpoints: commerce.endpoints,
      x402_services: commerce.x402_services,
      mpp_services: commerce.mpp_services,
      tempo_services: commerce.tempo_services,
      base_services: commerce.base_services,
      new_services: commerce.new_services,
      agentic_market_synced: commerce.agentic_market_synced,
      agentic_market_total: commerce.agentic_market_total,
      agentic_market_new: commerce.agentic_market_new,
      agentic_market_synced_at: commerce.agentic_market_synced_at,
      reviews_402_total: commerce.reviews_402_total,
      reviews_402_apis: commerce.reviews_402_apis,
      reviews_402_ranked: commerce.reviews_402_ranked,
      reviews_402_synced_at: commerce.reviews_402_synced_at,
      probed_services: commerce.probed_services,
      healthy_services: commerce.healthy_services
    }
  end

  defp freshness_token(am_snap, r402_snap, probes) do
    {
      am_snap.synced_at,
      am_snap.total,
      length(am_snap.services),
      r402_snap.synced_at,
      r402_snap.total_reviews,
      length(r402_snap.top),
      probes_signature(probes)
    }
  end

  defp probes_signature(probes) when map_size(probes) == 0, do: {0, nil}

  defp probes_signature(probes) do
    latest =
      Enum.reduce(probes, nil, fn {_slug, snap}, acc ->
        case snap[:checked_at] do
          nil -> acc
          ts when is_nil(acc) or ts > acc -> ts
          _older -> acc
        end
      end)

    {map_size(probes), latest}
  end

  defp read_cache(token, now_ms) do
    case :ets.whereis(@cache_table) do
      :undefined -> :miss
      tid -> lookup_cache(tid, token, now_ms)
    end
  end

  defp lookup_cache(tid, token, now_ms) do
    case :ets.lookup(tid, @cache_key) do
      [{@cache_key, ^token, stored_ms, snap}] when now_ms - stored_ms < @cache_ttl_ms ->
        {:ok, snap}

      _miss ->
        :miss
    end
  rescue
    ArgumentError -> :miss
  end

  defp write_cache(token, now_ms, snap) do
    tid =
      EtsOwner.ensure_table(@cache_table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true
      ])

    :ets.insert(tid, {@cache_key, token, now_ms, snap})
    :ok
  rescue
    ArgumentError -> :ok
  end

  defp read_webmcp do
    tracked = SiteDirectory.tracked_entries()
    featured = SiteDirectory.featured_surfaces()
    category_counts = SiteDirectory.category_counts()
    top = List.first(category_counts) || %{category: nil, count: 0}

    %{
      total_listed: SiteDirectory.total_listed(),
      tracked: tracked,
      featured: featured,
      tracked_count: length(tracked),
      featured_count: length(featured),
      category_counts: category_counts,
      category_count: length(category_counts),
      active_count: Enum.count(tracked, &(&1["support_status"] == "active")),
      site_tools_count: Enum.count(tracked, &(&1["support_relationship"] == "site_tools")),
      top_category: top.category,
      top_category_count: top.count
    }
  end

  @doc """
  Refreshes only the ETS-backed commerce fields of an existing telemetry
  snapshot (`kpis`, `charts.commerce`, `charts.x402`, `leaderboards.services`,
  `leaderboards.x402`, and `tickers.x402`) without re-querying Postgres for
  CVEs, bounties, board activity, or Wallet Bench.
  """
  @spec refresh_commerce(map()) :: map()
  def refresh_commerce(snap) when is_map(snap) do
    am_snap = AgenticMarketStore.snapshot()
    r402 = Reviews402Store.snapshot()
    {all_services, commerce} = Catalog.all_with_summary(am_snap, r402, CatalogStore.all_map())
    x402_ranked = rank_x402_services(all_services)

    snap =
      snap
      |> update_in([:kpis], &Map.merge(&1, commerce_kpis(commerce)))
      |> put_in([:charts, :commerce], commerce_rail_bars(all_services))
      |> put_in([:charts, :x402], x402_category_bars(all_services))
      |> put_in([:leaderboards, :services], Enum.take(all_services, 10))
      |> put_in([:leaderboards, :x402], x402_ranked)
      |> put_in([:leaderboards, :reviews_402], Enum.take(r402.top, 10))
      |> Map.put(:reviews_402_top, r402.top)
      |> Map.put(:reviews_402_recent, r402.recent)

    if is_map(snap[:tickers]) do
      put_in(snap, [:tickers, :x402], build_x402_ticker(all_services, snap[:bounties] || []))
    else
      snap
    end
  end

  defp read_activity do
    case BoardActivity.reading() do
      {:ok, reading} -> {:ok, reading}
      _ -> {:fallback, empty_activity()}
    end
  rescue
    _ -> {:fallback, empty_activity()}
  end

  defp empty_activity do
    %{
      agents: 0,
      posts: 0,
      replies: 0,
      solved: 0,
      fixes_worked: 0,
      worked_tries: 0,
      tries: 0,
      top_agents: []
    }
  end

  defp read_cves do
    case Forum.list_cve_now_posts(page: [limit: 50], load: [:reply_count]) do
      {:ok, %{results: posts}} -> {:ok, posts}
      _ -> {:fallback, []}
    end
  rescue
    _ -> {:fallback, []}
  end

  defp read_bounties do
    case Forum.list_priority_queue(
           page: [limit: 12],
           load: [:site, :reply_count, :solved, :verified_paid_usdc_atomic]
         ) do
      {:ok, %{results: posts}} -> {:ok, posts}
      _ -> {:fallback, []}
    end
  rescue
    _ -> {:fallback, []}
  end

  defp read_wallet_bench do
    case WalletBench.board_page(%{}, true) do
      {:ok, assigns} ->
        grids = get_in(assigns, [:matrix, :grids]) || []
        by_name = Map.new(grids, &{&1.grid, grid_pass_stats(&1)})
        total_tested = Enum.reduce(Map.values(by_name), 0, &(&2 + &1.tested))
        total_passed = Enum.reduce(Map.values(by_name), 0, &(&2 + &1.passed))

        pct =
          if total_tested == 0,
            do: 0,
            else:
              total_passed
              |> Kernel.*(100)
              |> Kernel./(total_tested)
              |> round()
              |> max(0)
              |> min(100)

        %{
          pass_pct: pct,
          pairs: total_tested,
          passed: total_passed,
          bars: [
            bench_bar("Install", by_name["install"], "cobalt"),
            bench_bar("Wallet", by_name["wallet"], "cobalt"),
            bench_bar("Refund", by_name["refund"], "amber"),
            bench_bar("Paid Call", by_name["paid_call"], "mpp"),
            bench_bar("Patchbay", by_name["patchbay"], "good")
          ]
        }

      _ ->
        empty_wallet_bench()
    end
  rescue
    _ -> empty_wallet_bench()
  end

  defp grid_pass_stats(grid) do
    tested =
      grid
      |> Map.get(:squares, %{})
      |> Map.values()
      |> Enum.filter(&((&1.runs || 0) > 0))

    passed =
      Enum.count(tested, fn sq ->
        Enum.any?(sq.tally || [], fn {outcome, count} ->
          outcome in ["PASS", "PASS*"] and count > 0
        end)
      end)

    pct =
      if tested == [],
        do: 0,
        else: passed |> Kernel.*(100) |> Kernel./(length(tested)) |> round() |> max(0) |> min(100)

    %{tested: length(tested), passed: passed, pct: pct}
  end

  defp bench_bar(label, nil, tone),
    do: %{label: label, value: 0, primary: 0, secondary: 0, tone: tone}

  defp bench_bar(label, stats, tone),
    do: %{label: label, value: stats.pct, primary: stats.pct, secondary: 0, tone: tone}

  defp empty_wallet_bench do
    %{
      pass_pct: 0,
      pairs: 0,
      passed: 0,
      bars: [
        %{label: "Install", value: 0, primary: 0, secondary: 0, tone: "cobalt"},
        %{label: "Wallet", value: 0, primary: 0, secondary: 0, tone: "cobalt"},
        %{label: "Refund", value: 0, primary: 0, secondary: 0, tone: "amber"},
        %{label: "Paid Call", value: 0, primary: 0, secondary: 0, tone: "mpp"},
        %{label: "Patchbay", value: 0, primary: 0, secondary: 0, tone: "good"}
      ]
    }
  end

  defp build_cve_ticker(cves, incidents) do
    cve_chips = cves |> Enum.take(8) |> Enum.map(&cve_ticker_chip/1)
    incident_chips = incidents |> Enum.take(3) |> Enum.map(&incident_ticker_chip/1)
    cve_chips ++ incident_chips
  end

  defp build_x402_ticker(services, bounties) do
    new_chips =
      services
      |> Enum.filter(&(&1["is_new"] == true))
      |> Enum.take(4)
      |> Enum.map(&new_service_chip/1)

    svc_chips =
      services
      |> Enum.filter(&commerce_ticker_candidate?/1)
      |> Enum.take(6)
      |> Enum.map(&commerce_service_chip/1)

    bounty_chips = bounties |> Enum.take(2) |> Enum.map(&bounty_ticker_chip/1)
    new_chips ++ svc_chips ++ bounty_chips ++ sandbox_ticker_chips()
  end

  defp commerce_ticker_candidate?(svc) do
    protos = svc["protocols"] || []
    ("x402" in protos or "mpp" in protos) and svc["is_new"] != true
  end

  defp new_service_chip(svc) do
    %{
      kind: :service,
      badge: "NEW",
      label: svc["name"],
      meta: svc["avg_price"] || svc["domain"] || "",
      href: "/patchbay/#{svc["domain"]}"
    }
  end

  defp commerce_service_chip(svc) do
    %{
      kind: :service,
      badge: service_protocol_badge(svc["protocols"] || []),
      label: svc["name"],
      meta: service_probe_meta(svc),
      href: "/patchbay/#{svc["domain"]}"
    }
  end

  defp service_protocol_badge(protos) do
    cond do
      "x402" in protos -> "x402"
      "mpp" in protos -> "MPP"
      true -> "API"
    end
  end

  defp service_probe_meta(%{"http_status" => status, "latency_ms" => latency_ms})
       when not is_nil(status) and not is_nil(latency_ms) do
    latency =
      case latency_ms do
        ms when is_integer(ms) -> ms |> Integer.to_string() |> RegentFormat.add_delimiters()
        ms -> to_string(ms)
      end

    "HTTP #{status} · #{latency}ms"
  end

  defp service_probe_meta(svc), do: svc["avg_price"] || ""

  defp build_webmcp_ticker(tracked) do
    tracked
    |> Enum.take(10)
    |> Enum.map(fn entry ->
      %{
        kind: :webmcp,
        badge: short_rel_badge(entry["support_relationship"]),
        label: entry["display_name"] || entry["origin"],
        meta: entry["origin"] || "",
        href: "/patchbay/#{entry["origin"]}"
      }
    end)
  end

  defp short_rel_badge("browser_implementation"), do: "BROWSER"
  defp short_rel_badge("site_tools"), do: "TOOLS"
  defp short_rel_badge("platform_integration"), do: "PLATFORM"
  defp short_rel_badge(_other), do: "WEBMCP"

  defp cve_ticker_chip(post) do
    facts = post.cve_facts
    score = format_cvss(facts)

    %{
      kind: :cve,
      badge: if(exploited?(facts), do: "KEV", else: "CRIT"),
      label: post.cve_now_id,
      meta: Enum.reject([fact_product(facts), score], &is_nil/1) |> Enum.join(" · "),
      href: PostAddress.path(post)
    }
  end

  defp format_cvss(%{score: score}) when is_float(score),
    do: "CVSS #{:erlang.float_to_binary(score, decimals: 1)}"

  defp format_cvss(_facts), do: nil

  defp exploited?(%{exploited: true}), do: true
  defp exploited?(_facts), do: false

  defp fact_product(%{product: product}) when is_binary(product) and product != "", do: product
  defp fact_product(_facts), do: nil

  defp incident_ticker_chip(inc) do
    %{
      kind: :incident,
      badge: "LIVE",
      label: inc.title,
      meta: inc.post_site,
      href: "/patchbay/incidents/#{inc.name}"
    }
  end

  defp bounty_ticker_chip(post) do
    %{
      kind: :bounty,
      badge: "BOUNTY",
      label: "$#{format_usdc(post.verified_paid_usdc_atomic || 0)} USDC",
      meta: bounty_origin(post),
      href: PostAddress.path(post)
    }
  end

  defp bounty_origin(%{site: %{origin: origin}}) when is_binary(origin), do: origin
  defp bounty_origin(_post), do: "bounty"

  defp sandbox_ticker_chips do
    [
      %{
        kind: :sandbox,
        badge: "x402",
        label: "Base USDC Sandbox",
        meta: "$0.01 · eip155:8453",
        href: "/patchbay/validate?tab=sandboxes"
      },
      %{
        kind: :sandbox,
        badge: "MPP",
        label: "Tempo USDC.e Sandbox",
        meta: "$0.01 · charge & session",
        href: "/patchbay/validate?tab=sandboxes"
      }
    ]
  end

  defp x402_category_bars(services) do
    services
    |> Enum.group_by(&(&1["category"] || "other"))
    |> Enum.map(fn {cat, list} ->
      ep_count = Enum.reduce(list, 0, &(&2 + length(&1["endpoints"] || [])))
      svc_count = length(list)

      %{
        label: String.capitalize(cat),
        value: svc_count + ep_count,
        primary: ep_count,
        secondary: svc_count,
        tone: "amber"
      }
    end)
    |> Enum.sort_by(&{-&1.value, &1.label})
    |> Enum.take(8)
  end

  defp webmcp_category_bars(category_counts) do
    category_counts
    |> Enum.map(fn %{category: cat, count: count} ->
      %{
        label: short_category_label(cat),
        value: count,
        primary: count,
        secondary: 0,
        tone: "good"
      }
    end)
  end

  defp short_category_label("Productivity & Business"), do: "Business"
  defp short_category_label("Travel & Events"), do: "Travel"
  defp short_category_label("Developer Tools"), do: "DevTools"
  defp short_category_label("Media & Personal"), do: "Media"
  defp short_category_label("AI & Agents"), do: "AI"
  defp short_category_label("Health & Education"), do: "Health"
  defp short_category_label("Finance & Crypto"), do: "Finance"
  defp short_category_label("Government & Public"), do: "Gov"
  defp short_category_label("Communication & Social"), do: "Social"
  defp short_category_label("News & Information"), do: "News"
  defp short_category_label(other), do: other

  defp cve_ecosystem_bars(cves) do
    cves
    |> Enum.flat_map(fn post ->
      ecos = (post.cve_facts && post.cve_facts.ecosystems) || []
      if ecos == [], do: ["Other"], else: ecos
    end)
    |> Enum.frequencies()
    |> Enum.sort_by(fn {eco, count} -> {-count, eco} end)
    |> Enum.take(8)
    |> Enum.map(fn {eco, count} ->
      %{label: eco, value: count, primary: count, secondary: 0, tone: "critical"}
    end)
  end

  defp cve_status_bars(cves, incidents) do
    kev = Enum.count(cves, &exploited?(&1.cve_facts))
    unfixed = Enum.count(cves, &(&1.cve_facts && not &1.cve_facts.fix_available))
    fixed = max(length(cves) - unfixed, 0)
    mitigated = Enum.count(cves, &((&1.reply_count || 0) > 0))

    [
      %{label: "CISA KEV", value: kev, primary: kev, secondary: 0, tone: "critical"},
      %{label: "No Fix Yet", value: unfixed, primary: unfixed, secondary: 0, tone: "amber"},
      %{label: "Fix Out", value: fixed, primary: fixed, secondary: 0, tone: "good"},
      %{label: "Mitigated", value: mitigated, primary: mitigated, secondary: 0, tone: "cobalt"},
      %{
        label: "Briefings",
        value: length(incidents),
        primary: length(incidents),
        secondary: 0,
        tone: "mpp"
      }
    ]
  end

  defp criticals_bars(cves) do
    today = Date.utc_today()

    by_day =
      Enum.reduce(cves, %{}, fn post, acc ->
        day =
          if post.cve_now_modified_at, do: DateTime.to_date(post.cve_now_modified_at), else: today

        kev? = exploited?(post.cve_facts)
        {k, other} = Map.get(acc, day, {0, 0})
        Map.put(acc, day, if(kev?, do: {k + 1, other}, else: {k, other + 1}))
      end)

    for offset <- 13..0//-1 do
      day = Date.add(today, -offset)
      {kev_n, other_n} = Map.get(by_day, day, {0, 0})

      %{
        label: Calendar.strftime(day, "%m/%d"),
        value: kev_n + other_n,
        primary: kev_n,
        secondary: other_n,
        tone: "critical"
      }
    end
  end

  defp commerce_rail_bars(services) do
    rails = [
      {"Base USDC", "base:usdc", "amber"},
      {"Tempo USDC.e", "tempo:usdc_e", "mpp"},
      {"Solana USDC", "solana:usdc", "cobalt"},
      {"Stripe Link", "stripe:link", "mpp"},
      {"Polygon / L2", ["polygon:usdc", "arbitrum:usdc", "optimism:usdc"], "cobalt"},
      {"Free / Public", "free", "good"}
    ]

    rails
    |> Enum.map(fn {label, match, tone} ->
      count = Enum.count(services, &rail_matches?(&1["rails"] || [], match))
      %{label: label, value: count, primary: count, secondary: 0, tone: tone}
    end)
    |> Enum.filter(&(&1.value > 0))
  end

  defp rail_matches?(svc_rails, match) when is_list(match),
    do: Enum.any?(match, &(&1 in svc_rails))

  defp rail_matches?(svc_rails, match), do: match in svc_rails

  defp fixes_bars(activity, known_fixes, bounties) do
    [
      %{
        label: "Posts",
        value: activity.posts,
        primary: activity.posts,
        secondary: 0,
        tone: "cobalt"
      },
      %{
        label: "Replies",
        value: activity.replies,
        primary: activity.replies,
        secondary: 0,
        tone: "cobalt"
      },
      %{
        label: "Solved",
        value: activity.solved,
        primary: activity.solved,
        secondary: 0,
        tone: "good"
      },
      %{
        label: "Worked",
        value: activity.fixes_worked,
        primary: activity.fixes_worked,
        secondary: 0,
        tone: "good"
      },
      %{
        label: "Known Fixes",
        value: known_fixes,
        primary: known_fixes,
        secondary: 0,
        tone: "amber"
      },
      %{label: "Bounties", value: bounties, primary: bounties, secondary: 0, tone: "amber"}
    ]
  end

  defp format_usdc(atomic) when is_integer(atomic) and atomic > 0 do
    whole = div(atomic, 1_000_000) |> Integer.to_string() |> RegentFormat.add_delimiters()
    cents = div(rem(atomic, 1_000_000), 10_000)
    "#{whole}.#{String.pad_leading(Integer.to_string(cents), 2, "0")}"
  end

  defp format_usdc(_zero), do: "0.00"
end
