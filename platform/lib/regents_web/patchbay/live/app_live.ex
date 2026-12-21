defmodule RegentsWeb.Patchbay.AppLive do
  @moduledoc """
  Primary Patchbay application at `/patchbay/app`: a live operations,
  diagnostics, and support terminal with a top 3-way workspace toggle between
  `x402` (agentic commerce & MPP), `CVEs` (`cve.now` active criticals), and
  `WebMCP` (browser tools & site directory).
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Patchbay.Search,
    only: [cve_matches_query?: 3, filter_incidents: 2, filter_known_fixes: 3]

  alias Regents.Patchbay.Assist.KnownFixes
  alias Regents.Patchbay.Automations
  alias Regents.Patchbay.Commerce.AgenticMarket
  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Commerce.Reviews402
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Incidents.CveNow
  alias Regents.Patchbay.Offers
  alias Regents.Patchbay.Offers.Serving
  alias Regents.Patchbay.Playbooks
  alias Regents.Patchbay.Probes.CatalogStore
  alias Regents.Patchbay.TelemetryBoard
  alias RegentsWeb.Components.{Tour, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Patchbay.AppDashboard
  alias RegentsWeb.Patchbay.BreakUiFixtures
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.Forum.Discussions
  alias RegentsWeb.Patchbay.PaidOffers
  alias RegentsWeb.Showcase.BreakUi

  @tour [
    %{
      target: "#pbt-mode-x402",
      title: "x402",
      text:
        "Inspect paid agentic APIs, HTTP 402 price terms, and MPP payment rails before spending a cent."
    },
    %{
      target: "#pbt-mode-cves",
      title: "CVEs",
      text:
        "Track live critical vulnerabilities, CISA KEV flags, and affected agent-stack packages."
    },
    %{
      target: "#pbt-mode-webmcp",
      title: "WebMCP",
      text:
        "Browse indexed browser-tool manifests so agents call structured site actions cleanly."
    },
    %{
      target: "#pbt-bento-hero",
      title: "Telemetry",
      text:
        "Switch live breakdowns, watch ranked leaderboards, or copy the zero-auth skill and MCP setup."
    },
    %{
      target: "#pbt-directory",
      title: "Directory",
      text:
        "Filter live services, endpoints, vulnerabilities, and verified community fixes in one table."
    }
  ]

  @modes ~w(x402 cves webmcp)
  @chart_views ~w(primary rails wallets ecosystems status)
  @boards ~w(services reviews_402 solvers criticals briefings webmcp featured)
  @tabs ~w(services endpoints reviews_402 criticals briefings webmcp_sites webmcp_surfaces threads fixes)
  @cve_refresh_debounce_ms 1_500

  defp onboarding_steps(kpis) do
    sites_label = Format.pluralize(kpis.webmcp_sites, "indexed website", "indexed websites")

    [
      %{
        step: 1,
        label: "INSTALL",
        command: "curl -fsSL https://regents.sh/patchbay/skill.md",
        actor: "Agent",
        output:
          "Loaded Patchbay skill · Connected to https://regents.sh/mcp (patchbay_check_stack, patchbay_validate_endpoint, patchbay_search_services, patchbay_search_threads)."
      },
      %{
        step: 2,
        label: "SECURITY CHECK (cve.now)",
        command: "patchbay_check_stack(manifest: \"package-lock.json\")",
        actor: "Patchbay Security",
        output:
          "Scanned active criticals & CISA KEV catalog (synced every 15m from cve.now) in <1ms · Matched vulnerable packages, CWE/SSVC signals, and exact patch versions."
      },
      %{
        step: 3,
        label: "DIAGNOSE HTTP 402 (x402 / MPP)",
        command:
          "patchbay_validate_endpoint(url: \"https://regents.sh/patchbay/bench/x402-test\")",
        actor: "Patchbay Validator",
        output:
          "HTTP 402 · Decoded x402 v2 PAYMENT-REQUIRED & Bazaar metadata ($0.01 USDC on Base) + MPP Tempo WWW-Authenticate challenges · Verified CORS & recipient integrity."
      },
      %{
        step: 4,
        label: "DISCOVER WEBMCP TOOLS",
        command: "regents call patchbay_list_sites --scope patchbay-public -a q=shopify --json",
        actor: "WebMCP Directory",
        output:
          "Resolved public WebMCP tool manifests and domain support boards across #{sites_label} so browser agents execute cleanly on the first try."
      }
    ]
  end

  @impl true
  def mount(_params, session, socket) do
    if connected?(socket) do
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, CveNow.topic())
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, CatalogStore.topic())
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, AgenticMarket.topic())
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, Reviews402.topic())
    end

    snap = TelemetryBoard.snapshot()

    {:ok,
     socket
     |> assign(RegentsWeb.Patchbay.PublicDocuments.page("/patchbay/app"))
     |> assign(
       client_tag: session["client_tag"] || "anon",
       snap: snap,
       mode: "x402",
       chart_view: "primary",
       board: "services",
       tab: "services",
       q: "",
       protocol: "",
       rail: "",
       category: "",
       source: "",
       verified: false,
       sort: "featured",
       kev_only: false,
       unfixed_only: false,
       agent_stack_only: false,
       ecosystem: "",
       webmcp_category: "",
       webmcp_page_num: 1,
       thread_scope: "newest",
       thread_sort: "recent",
       services: [],
       endpoints: [],
       services_page: 1,
       endpoints_page: 1,
       reviews_page: 1,
       cves_page: 1,
       briefings_page: 1,
       surfaces_page: 1,
       threads_page: 1,
       fixes_page: 1,
       cve_offers: [],
       cve_refresh_timer: nil,
       filtered_cves: snap.cves,
       filtered_incidents: snap.incidents,
       webmcp_page: nil,
       tracked_webmcp: snap.webmcp_tracked,
       threads: [],
       known_fixes: KnownFixes.fixes(),
       playbooks: Playbooks.all(),
       automations: Automations.all(),
       onboarding_open?: false,
       onboarding_step: 1,
       onboarding_steps: onboarding_steps(snap.kpis),
       skill_url: RegentsWeb.Endpoint.url() <> "/patchbay/skill.md",
       mcp_url: RegentsWeb.Endpoint.url() <> "/mcp",
       break_ui_mode: :demo,
       break_ui_dir: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    ctx = parse_app_route_context(params, socket.assigns)

    if ctx.break_ui_mode != :demo do
      {:noreply, apply_break_ui_app_params(socket, params, ctx)}
    else
      {:noreply, apply_live_app_params(socket, params, ctx)}
    end
  end

  defp parse_app_route_context(params, assigns) do
    mode = resolve_mode(params)

    %{
      break_ui_mode: if(BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo),
      break_ui_dir: if(BreakUi.enabled?() and BreakUi.rtl?(params), do: "rtl", else: nil),
      mode: mode,
      tab: resolve_tab(params, mode),
      board: resolve_board(params["board"], mode, assigns.board),
      chart_view: if(params["view"] in @chart_views, do: params["view"], else: "primary"),
      filters: parse_filters(params),
      webmcp_page_num: parse_positive_int(params["webmcp_page"] || params["webmcp_page_num"], 1)
    }
  end

  defp apply_break_ui_app_params(socket, params, ctx) do
    fx =
      BreakUiFixtures.app_assigns(ctx.break_ui_mode, %{
        mode: ctx.mode,
        tab: ctx.tab,
        filters: ctx.filters,
        webmcp_page_num: ctx.webmcp_page_num,
        cves_page: params["page"] || 1
      })

    filtered_cves = filter_cves(fx.snap.cves, ctx.filters)
    cves_page = resolve_cves_page(ctx.mode, params["page"], filtered_cves)

    socket
    |> assign(ctx.filters)
    |> assign(fx)
    |> assign(
      break_ui_mode: ctx.break_ui_mode,
      break_ui_dir: ctx.break_ui_dir,
      mode: ctx.mode,
      tab: ctx.tab,
      board: ctx.board,
      chart_view: ctx.chart_view,
      filtered_cves: filtered_cves,
      services_page: 1,
      endpoints_page: 1,
      reviews_page: 1,
      cves_page: cves_page,
      briefings_page: 1,
      surfaces_page: 1,
      threads_page: 1,
      fixes_page: 1,
      filtered_incidents: filter_incidents(fx.snap.incidents, ctx.filters.q),
      tracked_webmcp: filter_tracked_webmcp(fx.snap.webmcp_tracked, ctx.filters.q)
    )
  end

  defp apply_live_app_params(socket, params, ctx) do
    socket = maybe_restore_live_snapshot(socket)
    filtered_cves = filter_cves(socket.assigns.snap.cves, ctx.filters)
    cves_page = resolve_cves_page(ctx.mode, params["page"], filtered_cves)

    webmcp_page =
      if ctx.tab == "webmcp_sites",
        do: load_webmcp_page(ctx.filters.q, ctx.filters.webmcp_category, ctx.webmcp_page_num)

    service_params = service_filter_params(ctx.filters)

    socket
    |> assign(ctx.filters)
    |> assign(
      break_ui_mode: :demo,
      break_ui_dir: ctx.break_ui_dir,
      mode: ctx.mode,
      tab: ctx.tab,
      board: ctx.board,
      chart_view: ctx.chart_view,
      services: Catalog.filter(service_params),
      endpoints: Catalog.endpoints(service_params),
      services_page: 1,
      endpoints_page: 1,
      reviews_page: 1,
      cves_page: cves_page,
      briefings_page: 1,
      surfaces_page: 1,
      threads_page: 1,
      fixes_page: 1,
      cve_offers: if(ctx.mode == "cves", do: load_cve_offers(socket), else: []),
      filtered_cves: filtered_cves,
      filtered_incidents: filter_incidents(socket.assigns.snap.incidents, ctx.filters.q),
      webmcp_page: webmcp_page,
      webmcp_page_num: (webmcp_page && webmcp_page[:page]) || ctx.webmcp_page_num,
      tracked_webmcp: filter_tracked_webmcp(socket.assigns.snap.webmcp_tracked, ctx.filters.q),
      threads: maybe_load_threads(ctx.tab, ctx.filters, socket.assigns.threads),
      known_fixes: filter_known_fixes(KnownFixes.fixes(), ctx.filters.q, ctx.filters.protocol)
    )
  end

  defp maybe_restore_live_snapshot(socket) do
    if socket.assigns[:break_ui_mode] != :demo do
      snap = TelemetryBoard.snapshot()

      assign(socket,
        snap: snap,
        playbooks: Playbooks.all(),
        automations: Automations.all(),
        onboarding_steps: onboarding_steps(snap.kpis)
      )
    else
      socket
    end
  end

  defp resolve_cves_page("cves", raw_page, filtered_cves),
    do: clamp_page(raw_page || 1, length(filtered_cves))

  defp resolve_cves_page(_mode, _raw_page, _filtered_cves), do: 1

  defp service_filter_params(filters) do
    %{
      "q" => filters.q,
      "protocol" => filters.protocol,
      "rail" => filters.rail,
      "category" => filters.category,
      "source" => filters.source,
      "verified" => filters.verified,
      "sort" => filters.sort
    }
  end

  defp maybe_load_threads("threads", filters, _existing),
    do: load_threads(filters.thread_scope, filters.thread_sort, filters.q)

  defp maybe_load_threads(_tab, _filters, existing), do: existing

  @impl true
  def handle_event("select_mode", %{"mode" => mode}, socket) when mode in @modes do
    {:noreply,
     push_patch(socket,
       to:
         build_path(%{
           mode: mode,
           tab: default_tab_for_mode(mode),
           chart_view: "primary",
           q: "",
           protocol: "",
           rail: "",
           category: "",
           source: "",
           verified: false,
           sort: "featured",
           kev_only: false,
           unfixed_only: false,
           agent_stack_only: false,
           ecosystem: "",
           webmcp_category: "",
           webmcp_page_num: 1,
           thread_scope: "newest",
           thread_sort: "recent",
           break_ui_mode: socket.assigns[:break_ui_mode],
           break_ui_dir: socket.assigns[:break_ui_dir]
         })
     )}
  end

  def handle_event("select_chart_view", %{"view" => view}, socket) when view in @chart_views do
    {:noreply, assign(socket, chart_view: view)}
  end

  def handle_event("select_board", %{"board" => board}, socket) when board in @boards do
    {:noreply, assign(socket, board: board)}
  end

  def handle_event("select_tab", %{"tab" => tab}, socket) when tab in @tabs do
    {:noreply, push_patch(socket, to: build_path(socket.assigns, tab: tab))}
  end

  def handle_event("filter_services", params, socket) do
    tab = if socket.assigns.tab == "endpoints", do: "endpoints", else: "services"

    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           mode: "x402",
           tab: tab,
           q: clean(params["q"], 120),
           protocol: clean(params["protocol"], 32),
           rail: clean(params["rail"], 32),
           category: clean(params["category"], 40),
           source: clean(params["source"], 32),
           verified: params["verified"] in ["true", "1", "on"],
           sort:
             if(params["sort"] in ~w(featured rated newest az za),
               do: params["sort"],
               else: "featured"
             )
         )
     )}
  end

  def handle_event("filter_reviews_402", params, socket) do
    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           mode: "x402",
           tab: "reviews_402",
           q: clean(params["q"], 120)
         )
     )}
  end

  def handle_event("filter_criticals", params, socket) do
    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           mode: "cves",
           tab: "criticals",
           q: clean(params["q"], 120),
           kev_only: params["kev"] in ["true", "1", "on"],
           unfixed_only: params["unfixed"] in ["true", "1", "on"],
           agent_stack_only: params["agent_stack"] in ["true", "1", "on"],
           ecosystem: clean(params["ecosystem"], 32)
         )
     )}
  end

  def handle_event("filter_briefings", params, socket) do
    {:noreply,
     push_patch(socket,
       to: build_path(socket.assigns, mode: "cves", tab: "briefings", q: clean(params["q"], 120))
     )}
  end

  def handle_event("filter_webmcp", params, socket) do
    tab =
      if socket.assigns.tab == "webmcp_surfaces", do: "webmcp_surfaces", else: "webmcp_sites"

    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           mode: "webmcp",
           tab: tab,
           q: clean(params["q"], 120),
           webmcp_category: clean(params["webmcp_category"], 80),
           webmcp_page_num: 1
         )
     )}
  end

  def handle_event("filter_threads", params, socket) do
    scope =
      if params["scope"] in ~w(newest unanswered solved), do: params["scope"], else: "newest"

    sort = if params["sort"] == "popular", do: "popular", else: "recent"

    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           tab: "threads",
           q: clean(params["q"], 120),
           thread_scope: scope,
           thread_sort: sort
         )
     )}
  end

  def handle_event("filter_fixes", params, socket) do
    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           tab: "fixes",
           q: clean(params["q"], 120),
           protocol: clean(params["protocol"], 32)
         )
     )}
  end

  def handle_event("paginate_services", %{"page" => raw_page}, socket) do
    page = clamp_page(raw_page, length(socket.assigns.services))
    {:noreply, assign(socket, services_page: page)}
  end

  def handle_event("paginate_endpoints", %{"page" => raw_page}, socket) do
    page = clamp_page(raw_page, length(socket.assigns.endpoints))
    {:noreply, assign(socket, endpoints_page: page)}
  end

  def handle_event("paginate_cves", %{"page" => raw_page}, socket) do
    page = clamp_page(raw_page, length(socket.assigns.filtered_cves))
    {:noreply, assign(socket, cves_page: page)}
  end

  def handle_event("paginate_reviews", %{"page" => raw_page}, socket) do
    total = length(socket.assigns.snap[:reviews_402_top] || [])
    page = clamp_list_page(raw_page, total)
    {:noreply, assign(socket, reviews_page: page)}
  end

  def handle_event("paginate_briefings", %{"page" => raw_page}, socket) do
    page = clamp_list_page(raw_page, length(socket.assigns.filtered_incidents))
    {:noreply, assign(socket, briefings_page: page)}
  end

  def handle_event("paginate_surfaces", %{"page" => raw_page}, socket) do
    page = clamp_list_page(raw_page, length(socket.assigns.tracked_webmcp))
    {:noreply, assign(socket, surfaces_page: page)}
  end

  def handle_event("paginate_threads", %{"page" => raw_page}, socket) do
    page = clamp_list_page(raw_page, length(socket.assigns.threads))
    {:noreply, assign(socket, threads_page: page)}
  end

  def handle_event("paginate_fixes", %{"page" => raw_page}, socket) do
    page = clamp_list_page(raw_page, length(socket.assigns.known_fixes))
    {:noreply, assign(socket, fixes_page: page)}
  end

  def handle_event("paginate_webmcp", %{"page" => raw_page}, socket) do
    max_pages = (socket.assigns.webmcp_page && socket.assigns.webmcp_page[:pages]) || 1
    page = raw_page |> parse_positive_int(1) |> min(max(max_pages, 1))

    {:noreply,
     push_patch(socket,
       to:
         build_path(socket.assigns,
           mode: "webmcp",
           tab: "webmcp_sites",
           webmcp_page_num: page
         )
     )}
  end

  def handle_event("open_onboarding", _params, socket) do
    {:noreply, assign(socket, onboarding_open?: true, onboarding_step: 1)}
  end

  def handle_event("close_onboarding", _params, socket) do
    {:noreply, assign(socket, onboarding_open?: false)}
  end

  def handle_event("onboarding_next", _params, socket) do
    next = min(socket.assigns.onboarding_step + 1, length(socket.assigns.onboarding_steps))
    {:noreply, assign(socket, onboarding_step: next)}
  end

  def handle_event("onboarding_all", _params, socket) do
    {:noreply, assign(socket, onboarding_step: length(socket.assigns.onboarding_steps))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, %{assigns: %{break_ui_mode: mode}} = socket) when mode != :demo do
    {:noreply, socket}
  end

  def handle_info({:cve_updated, _id}, socket) do
    cancel_cve_refresh_timer(socket.assigns[:cve_refresh_timer])
    timer = Process.send_after(self(), :refresh_cves_debounced, @cve_refresh_debounce_ms)
    {:noreply, assign(socket, :cve_refresh_timer, timer)}
  end

  def handle_info(:refresh_cves_debounced, socket) do
    cancel_cve_refresh_timer(socket.assigns[:cve_refresh_timer])
    TelemetryBoard.invalidate()
    snap = TelemetryBoard.snapshot()
    filtered = filter_cves(snap.cves, socket.assigns)

    {:noreply,
     socket
     |> assign(
       cve_refresh_timer: nil,
       snap: snap,
       filtered_cves: filtered,
       cves_page: clamp_page(socket.assigns.cves_page, length(filtered))
     )
     |> RegentsWeb.TabBadge.notify(reason: "cve_updated")}
  end

  def handle_info({:catalog_probes_updated, _snapshots}, socket) do
    refresh_commerce_assigns(socket)
  end

  def handle_info({:agentic_market_updated, _snap}, socket) do
    refresh_commerce_assigns(socket)
  end

  def handle_info({:reviews_402_updated, _snap}, socket) do
    refresh_commerce_assigns(socket)
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp cancel_cve_refresh_timer(ref) when is_reference(ref) do
    _ = Process.cancel_timer(ref)
    :ok
  end

  defp cancel_cve_refresh_timer(_other), do: :ok

  defp refresh_commerce_assigns(socket) do
    service_params = %{
      "q" => socket.assigns.q,
      "protocol" => socket.assigns.protocol,
      "rail" => socket.assigns.rail,
      "category" => socket.assigns.category,
      "source" => socket.assigns.source,
      "verified" => socket.assigns.verified,
      "sort" => socket.assigns.sort
    }

    services = Catalog.filter(service_params)
    endpoints = Catalog.endpoints(service_params)

    {:noreply,
     socket
     |> assign(
       snap: TelemetryBoard.refresh_commerce(socket.assigns.snap),
       services: services,
       endpoints: endpoints,
       services_page: clamp_page(socket.assigns.services_page, length(services)),
       endpoints_page: clamp_page(socket.assigns.endpoints_page, length(endpoints))
     )
     |> RegentsWeb.TabBadge.notify(reason: "catalog_updated")}
  end

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:ecosystems, available_ecosystems(assigns.snap.cves))
      |> assign(:directory_path, webmcp_directory_path(assigns.webmcp_page))
      |> assign(:tour, @tour)

    ~H"""
    <div
      id="pb-terminal-app"
      class={["pbt-shell", "pbt-mode--" <> @mode]}
      phx-hook=".TerminalShortcuts"
    >
      <AppDashboard.topbar mode={@mode} snap={@snap} directory_path={@directory_path} />
      <AppDashboard.mode_switcher mode={@mode} kpis={@snap.kpis} />
      <AppDashboard.live_ticker mode={@mode} snap={@snap} />
      <AppDashboard.bento_hero
        mode={@mode}
        chart_view={@chart_view}
        board={@board}
        snap={@snap}
        skill_url={@skill_url}
        mcp_url={@mcp_url}
        directory_path={@directory_path}
      />

      <AppDashboard.directory_section
        mode={@mode}
        tab={@tab}
        snap={@snap}
        q={@q}
        protocol={@protocol}
        rail={@rail}
        category={@category}
        source={@source}
        verified={@verified}
        sort={@sort}
        kev_only={@kev_only}
        unfixed_only={@unfixed_only}
        agent_stack_only={@agent_stack_only}
        ecosystem={@ecosystem}
        ecosystems={@ecosystems}
        webmcp_category={@webmcp_category}
        webmcp_page={@webmcp_page}
        tracked_webmcp={@tracked_webmcp}
        services={@services}
        endpoints={@endpoints}
        services_page={@services_page}
        endpoints_page={@endpoints_page}
        reviews_page={@reviews_page}
        cves_page={@cves_page}
        briefings_page={@briefings_page}
        surfaces_page={@surfaces_page}
        threads_page={@threads_page}
        fixes_page={@fixes_page}
        cve_offers={@cve_offers}
        filtered_cves={@filtered_cves}
        filtered_incidents={@filtered_incidents}
        threads={@threads}
        thread_scope={@thread_scope}
        thread_sort={@thread_sort}
        known_fixes={@known_fixes}
      />

      <AppDashboard.resources_band
        playbooks_count={length(@playbooks)}
        automations_count={length(@automations)}
        fixes_count={@snap.kpis.known_fixes}
      />
      <section class="pbt-section" aria-labelledby="pbt-mode-cards-title">
        <div class="pbt-section__head">
          <h2 id="pbt-mode-cards-title">{mode_cards_heading(@mode)}</h2>
        </div>
        <ValueCards.value_cards
          id={"pbt-mode-cards-#{@mode}"}
          label={mode_cards_heading(@mode)}
          layout="compact"
          cards={mode_cards(@mode)}
        />
      </section>
      <Tour.tour id="patchbay-tour" name="patchbay-app" steps={@tour} />

      <%!-- Interactive Get Started Terminal Modal --%>
      <div
        :if={@onboarding_open?}
        id="pb-onboarding-backdrop"
        class="pbt-modal-backdrop"
        role="dialog"
        aria-modal="true"
        aria-label="Get started with Patchbay"
      >
        <div id="pb-onboarding-modal" class="pbt-modal pbt-onboarding">
          <div class="pbt-onboarding__head">
            <div>
              <h2>Get started with Patchbay</h2>
            </div>
            <button type="button" class="pbt-kbd" phx-click="close_onboarding">ESC</button>
          </div>

          <div class="pbt-terminal-screen">
            <div
              :for={item <- Enum.take(@onboarding_steps, @onboarding_step)}
              class="pbt-term-block"
            >
              <div class="pbt-term-step">
                <span class="pbt-badge pbt-badge--amber">0{item.step} · {item.label}</span>
              </div>
              <div class="pbt-term-cmd">
                <span class="pbt-term-prompt">❯</span>
                <code>{item.command}</code>
              </div>
              <div class="pbt-term-out">
                <strong>{item.actor}:</strong> {item.output}
              </div>
            </div>
          </div>

          <div class="pbt-onboarding__foot">
            <div class="pbt-pill-group">
              <button
                :if={@onboarding_step < length(@onboarding_steps)}
                type="button"
                class="pbt-btn pbt-btn--contrast"
                phx-click="onboarding_next"
              >
                Run next step →
              </button>
              <button
                :if={@onboarding_step < length(@onboarding_steps)}
                type="button"
                class="pbt-btn pbt-btn--ghost"
                phx-click="onboarding_all"
              >
                Show all steps
              </button>
              <a
                :if={@onboarding_step >= length(@onboarding_steps)}
                class="pbt-btn pbt-btn--contrast"
                href={~p"/patchbay/validate"}
              >
                Open Live Validator →
              </a>
            </div>
            <button
              type="button"
              class="pbt-copy-pill pbt-copy-pill--x402"
              data-copy-text={@skill_url}
            >
              <span>Copy regents.sh/patchbay/skill.md</span>
              <span class="pbt-copy-pill__tag">Copy</span>
            </button>
          </div>
        </div>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".TerminalShortcuts">
        export default {
          mounted() {
            this.onKeyDown = (e) => {
              if (e.metaKey || e.ctrlKey || e.altKey) return
              if (e.key === "Escape") {
                if (this.el.querySelector("#pb-onboarding-modal")) {
                  e.preventDefault()
                  e.stopPropagation()
                  this.pushEvent("close_onboarding", {})
                }
                return
              }
              if (e.defaultPrevented) return
              const tag = (e.target && e.target.tagName || "").toLowerCase()
              const typing = tag === "input" || tag === "textarea" || tag === "select" || (e.target && e.target.isContentEditable)
              if (!typing && !this.el.querySelector("#pb-onboarding-modal")) {
                if (e.key === "1") this.pushEvent("select_mode", {mode: "x402"})
                if (e.key === "2") this.pushEvent("select_mode", {mode: "cves"})
                if (e.key === "3") this.pushEvent("select_mode", {mode: "webmcp"})
              }
            }
            this.onClick = async (e) => {
              if (e.target && e.target.id === "pb-onboarding-backdrop") {
                e.preventDefault()
                e.stopPropagation()
                this.pushEvent("close_onboarding", {})
                return
              }
              const btn = e.target.closest("[data-copy-text]")
              if (!btn) return
              const text = btn.getAttribute("data-copy-text")
              if (!text) return
              const tag = btn.querySelector(".pbt-copy-pill__tag")
              const prev = tag ? (btn.dataset.copyIdle || tag.textContent) : ""
              if (tag && !btn.dataset.copyIdle) btn.dataset.copyIdle = prev
              let state = "copied"
              try {
                if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
                  await navigator.clipboard.writeText(text)
                } else {
                  throw new Error("clipboard_unavailable")
                }
              } catch (_err) {
                const scratch = document.createElement("textarea")
                scratch.value = text
                scratch.setAttribute("readonly", "")
                scratch.style.position = "fixed"
                scratch.style.top = "-9999px"
                scratch.style.opacity = "0"
                document.body.appendChild(scratch)
                scratch.focus({preventScroll: true})
                scratch.select()
                let ok = false
                try { ok = typeof document.execCommand === "function" && document.execCommand("copy") } catch (_) { ok = false }
                scratch.remove()
                if (!ok) state = "failed"
              }
              btn.dataset.copyState = state
              if (tag) {
                tag.textContent = state === "copied" ? "Copied" : "Couldn't copy"
                clearTimeout(btn._copyTimer)
                btn._copyTimer = setTimeout(() => {
                  delete btn.dataset.copyState
                  tag.textContent = prev
                }, 1500)
              }
            }
            window.addEventListener("keydown", this.onKeyDown, true)
            this.el.addEventListener("click", this.onClick)
          },
          destroyed() {
            window.removeEventListener("keydown", this.onKeyDown, true)
            this.el.removeEventListener("click", this.onClick)
          }
        }
      </script>
    </div>
    """
  end

  # ---- Routing & filter helpers ----

  defp resolve_mode(%{"mode" => mode}) when mode in @modes, do: mode
  defp resolve_mode(%{"tab" => tab}) when tab in ["criticals", "briefings"], do: "cves"
  defp resolve_mode(%{"tab" => tab}) when tab in ["webmcp_sites", "webmcp_surfaces"], do: "webmcp"
  defp resolve_mode(%{"chart" => "criticals"}), do: "cves"
  defp resolve_mode(_params), do: "x402"

  defp default_tab_for_mode("cves"), do: "criticals"
  defp default_tab_for_mode("webmcp"), do: "webmcp_sites"
  defp default_tab_for_mode(_x402), do: "services"

  defp allowed_tabs_for_mode("cves"), do: ~w(criticals briefings fixes)
  defp allowed_tabs_for_mode("webmcp"), do: ~w(webmcp_sites webmcp_surfaces threads)
  defp allowed_tabs_for_mode(_x402), do: ~w(services endpoints reviews_402 threads fixes)

  defp resolve_tab(%{"subtab" => "endpoints"}, "x402"), do: "endpoints"

  defp resolve_tab(%{"tab" => tab}, mode) do
    if tab in allowed_tabs_for_mode(mode), do: tab, else: default_tab_for_mode(mode)
  end

  defp resolve_tab(_params, mode), do: default_tab_for_mode(mode)

  defp allowed_boards_for_mode("cves"), do: ~w(criticals briefings)
  defp allowed_boards_for_mode("webmcp"), do: ~w(webmcp featured)
  defp allowed_boards_for_mode(_x402), do: ~w(services reviews_402 solvers)

  defp resolve_board(param_board, mode, current_board) do
    allowed = allowed_boards_for_mode(mode)

    cond do
      param_board in allowed -> param_board
      current_board in allowed -> current_board
      true -> List.first(allowed)
    end
  end

  defp parse_filters(params) do
    %{
      q: clean(params["q"], 120),
      protocol: clean(params["protocol"], 32),
      rail: clean(params["rail"], 32),
      category: clean(params["category"], 40),
      source: clean(params["source"], 32),
      verified: params["verified"] in ["true", "1"],
      sort:
        if(params["sort"] in ~w(featured rated newest az za),
          do: params["sort"],
          else: "featured"
        ),
      kev_only: params["kev"] in ["true", "1"],
      unfixed_only: params["unfixed"] in ["true", "1"],
      agent_stack_only: params["agent_stack"] in ["true", "1"],
      ecosystem: clean(params["ecosystem"], 32),
      webmcp_category: clean(params["webmcp_category"], 80),
      thread_scope:
        if(params["scope"] in ~w(newest unanswered solved), do: params["scope"], else: "newest"),
      thread_sort: if(params["sort"] == "popular", do: "popular", else: "recent")
    }
  end

  defp mode_cards_heading("cves"), do: "Live incident radar & repairs"
  defp mode_cards_heading("webmcp"), do: "How WebMCP browser tools work"
  defp mode_cards_heading(_), do: "Agentic commerce reports & repairs"

  defp mode_cards("cves"),
    do: ValueCardCatalog.cards([:pb_incidents, :pb_known_fixes, :pb_repairs])

  defp mode_cards("webmcp"),
    do: ValueCardCatalog.cards([:wm_tools, :wm_call, :wm_scope])

  defp mode_cards(_),
    do: ValueCardCatalog.cards([:pb_reports, :pb_evidence, :pb_repairs])

  defp available_ecosystems(cves) do
    cves
    |> Enum.flat_map(&((&1.cve_facts && &1.cve_facts.ecosystems) || []))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp filter_cves(cves, opts) do
    q = String.downcase(opts.q || "")
    eco = String.downcase(opts.ecosystem || "")
    Enum.filter(cves, &matches_cve_row?(&1, opts, q, eco))
  end

  defp matches_cve_row?(post, opts, q, eco) do
    facts = post.cve_facts || %{}
    ecosystems = Map.get(facts, :ecosystems) || []

    flag_ok?(opts.kev_only, Map.get(facts, :exploited) == true) and
      flag_ok?(opts.unfixed_only, Map.get(facts, :fix_available) != true) and
      flag_ok?(opts.agent_stack_only, Map.get(facts, :agent_ecosystem) == true) and
      (eco == "" or eco in ecosystems) and
      cve_matches_query?(post, post.cve_facts, q)
  end

  defp flag_ok?(false, _value), do: true
  defp flag_ok?(true, value), do: value

  defp load_webmcp_page(q, category, page_num) do
    params = %{"q" => q, "category" => category, "page" => Integer.to_string(max(page_num, 1))}

    case SiteDirectory.page(params) do
      {:ok, page} -> page
      _ -> SiteDirectory.search_listed(params)
    end
  end

  defp webmcp_directory_path(_page), do: "#pbt-directory"

  defp load_cve_offers(socket) do
    if Offers.enabled?() and Process.whereis(Regents.Repo) != nil do
      try do
        Serving.serve(PaidOffers.incidents(:page), cve_offers_reader(socket))
      rescue
        _ -> []
      catch
        :exit, _ -> []
      end
    else
      []
    end
  end

  defp cve_offers_reader(%{assigns: %{current_profile: %{id: id, wallet_address: wallet}}}),
    do: %{kind: :person, id: id, wallet: wallet && String.downcase(wallet), evidence: []}

  defp cve_offers_reader(%{assigns: %{client_tag: tag}}) when is_binary(tag) and tag != "",
    do: %{kind: :visitor, id: tag, wallet: nil, evidence: []}

  defp cve_offers_reader(_socket),
    do: %{kind: :visitor, id: "anon", wallet: nil, evidence: []}

  defp filter_tracked_webmcp(entries, ""), do: entries

  defp filter_tracked_webmcp(entries, q) do
    words = q |> String.downcase() |> String.split()

    Enum.filter(entries, fn entry ->
      haystack =
        [
          entry["display_name"],
          entry["origin"],
          entry["organization_name"],
          entry["entity_type"],
          entry["support_relationship"],
          entry["support_status"]
        ]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(" ")
        |> String.downcase()

      Enum.all?(words, &String.contains?(haystack, &1))
    end)
  end

  defp load_threads(scope, sort, q) do
    case Discussions.filters(%{"scope" => scope, "sort" => sort, "q" => q}) do
      {:ok, filters} ->
        case Discussions.page(filters, [], nil) do
          {:ok, reports, _next} -> reports
          _ -> []
        end

      _ ->
        []
    end
  end

  defp build_path(assigns, overrides \\ []) do
    merged =
      assigns
      |> Map.take([
        :mode,
        :tab,
        :chart_view,
        :q,
        :protocol,
        :rail,
        :category,
        :source,
        :verified,
        :sort,
        :kev_only,
        :unfixed_only,
        :agent_stack_only,
        :ecosystem,
        :webmcp_category,
        :webmcp_page_num,
        :thread_scope,
        :thread_sort,
        :break_ui_mode,
        :break_ui_dir
      ])
      |> Map.merge(Map.new(overrides))

    params =
      [{"mode", merged.mode}]
      |> put_break_ui_params(merged)
      |> put_if(merged.tab != default_tab_for_mode(merged.mode), "tab", merged.tab)
      |> put_nonempty("q", merged.q)
      |> put_nonempty("protocol", merged.protocol)
      |> put_nonempty("rail", merged.rail)
      |> put_nonempty("category", merged.category)
      |> put_nonempty("source", merged.source)
      |> put_if(merged.verified, "verified", "true")
      |> put_if(merged.kev_only, "kev", "true")
      |> put_if(merged.unfixed_only, "unfixed", "true")
      |> put_if(merged.agent_stack_only, "agent_stack", "true")
      |> put_nonempty("ecosystem", merged.ecosystem)
      |> put_nonempty("webmcp_category", merged.webmcp_category)
      |> put_tab_specific_params(merged)

    ~p"/patchbay/app" <> "?" <> URI.encode_query(params)
  end

  defp put_break_ui_params(params, merged) do
    mode = merged[:break_ui_mode] || :demo

    params
    |> put_if(BreakUi.enabled?() and mode != :demo, "data", Atom.to_string(mode))
    |> put_if(BreakUi.enabled?() and merged[:break_ui_dir] == "rtl", "dir", "rtl")
  end

  defp put_tab_specific_params(params, merged) do
    page_num = merged[:webmcp_page_num] || 1

    params
    |> put_if(
      merged.tab in ["services", "endpoints"] and merged.sort != "featured",
      "sort",
      merged.sort
    )
    |> put_if(
      merged.tab == "webmcp_sites" and page_num > 1,
      "webmcp_page",
      Integer.to_string(page_num)
    )
    |> put_if(
      merged.tab == "threads" and merged.thread_scope != "newest",
      "scope",
      merged.thread_scope
    )
    |> put_if(
      merged.tab == "threads" and merged.thread_sort != "recent",
      "sort",
      merged.thread_sort
    )
  end

  defp parse_positive_int(val, _default) when is_integer(val) and val >= 1, do: val

  defp parse_positive_int(val, default) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n >= 1 -> n
      _ -> default
    end
  end

  defp parse_positive_int(_val, default), do: default

  defp put_if(list, true, key, value), do: list ++ [{key, value}]
  defp put_if(list, _false, _key, _value), do: list

  defp put_nonempty(list, key, value) when is_binary(value) and value != "",
    do: list ++ [{key, value}]

  defp put_nonempty(list, _key, _value), do: list

  defp clean(val, max) when is_binary(val), do: val |> String.trim() |> String.slice(0, max)
  defp clean(_val, _max), do: ""

  defp clamp_page(page, total, size \\ AppDashboard.page_size())

  defp clamp_page(page, total, size) when is_binary(page) do
    case Integer.parse(page) do
      {n, ""} -> clamp_page(n, total, size)
      _ -> 1
    end
  end

  defp clamp_page(page, total, size) when is_integer(page) do
    pages = max(div(total + size - 1, size), 1)
    page |> max(1) |> min(pages)
  end

  defp clamp_page(_page, _total, _size), do: 1

  defp clamp_list_page(page, total), do: clamp_page(page, total, AppDashboard.list_page_size())
end
