defmodule RegentsWeb.StatusPage do
  @moduledoc """
  Full read-only live telemetry and system status board for `regents.sh/status`.

  Renders 24-hour multi-service CPU, Memory, and Traffic SVG charts, live
  service cards with request sparklines and site health signals, server headroom
  bars, database & security guard posture, recent releases, alerts, and
  secret-scrubbed error telemetry — all server-rendered with zero JavaScript.
  """

  use Phoenix.Component

  alias RegentsWeb.StatusFeed

  @day 86_400
  @gap 900
  @plot_height 200
  @series_vars ~w(--status-s0 --status-s1 --status-s2 --status-s3 --status-s4 --status-s5 --status-s6 --status-s7)

  attr :feed, :any, required: true
  attr :payments, :map, default: nil
  attr :feedback_count, :integer, default: nil

  def page(assigns) do
    assigns =
      assign(assigns,
        fallback_url: StatusFeed.fallback_url(),
        json_url: StatusFeed.json_url(),
        route_commit: StatusFeed.route_commit(),
        sentinel_route_commit: sentinel_route_commit(assigns.feed)
      )

    ~H"""
    <main id="system-status" class="status-page" aria-labelledby="status-title">
      <.status_header
        active_tab="status"
        fallback_url={@fallback_url}
        json_url={@json_url}
        route_commit={@route_commit}
        sentinel_route_commit={@sentinel_route_commit}
        feedback_count={@feedback_count}
      />

      <%= case @feed do %>
        <% {:ok, status} -> %>
          <% fleet = status.fleet %>
          <% charts = status.charts %>
          <% trust = status[:trust] %>
          <% calendar = status[:uptime_calendar] %>
          <% topology = status[:topology] %>
          <% product_metrics = status[:product_metrics] %>

          <section class={"status-banner status-banner--#{status.status}"} aria-live="polite">
            <div class="status-banner__top">
              <div class="status-banner__headline">
                <span
                  class={"status-dot status-dot--lg status-dot--#{status.status}"}
                  aria-hidden="true"
                ></span>
                <div class="status-banner__copy">
                  <h2>{status.label}</h2>
                  <p>
                    Last checked {format_checked_at(status.checked_at)} · Updated every minute ·
                    Read-only public telemetry
                  </p>
                </div>
              </div>
            </div>

            <dl :if={fleet} class="status-kpis">
              <div class="status-kpi">
                <dt>Apps running</dt>
                <dd class={
                  cond do
                    fleet.apps_total == 0 -> "status-tone--unknown"
                    fleet.apps_attention > 0 -> "status-tone--warning"
                    true -> "status-tone--ok"
                  end
                }>
                  {format_whole(fleet.apps_running)}/{format_whole(fleet.apps_total)}
                </dd>
              </div>
              <div class="status-kpi">
                <dt>Machines</dt>
                <dd>{format_whole(fleet.machines_started)}/{format_whole(fleet.machines_total)}</dd>
              </div>
              <div class="status-kpi">
                <dt>Live traffic</dt>
                <dd>{format_rate(fleet.requests_per_second)}<small>/s</small></dd>
              </div>
              <div class="status-kpi">
                <dt>24h requests</dt>
                <dd>{format_whole(fleet.requests_24h)}</dd>
              </div>
              <div class="status-kpi">
                <dt>24h 5xx errors</dt>
                <dd class={
                  cond do
                    fleet.requests_24h == 0 and fleet.server_errors_24h == 0 -> "status-tone--unknown"
                    fleet.server_errors_24h > 0 -> "status-tone--warning"
                    true -> "status-tone--ok"
                  end
                }>
                  {format_whole(fleet.server_errors_24h)}
                  <small>({fleet.error_rate_percent}%)</small>
                </dd>
              </div>
              <div class="status-kpi">
                <dt>Databases</dt>
                <dd class={
                  cond do
                    fleet.databases_total == 0 -> "status-tone--unknown"
                    fleet.databases_ready == fleet.databases_total -> "status-tone--ok"
                    true -> "status-tone--warning"
                  end
                }>
                  {format_whole(fleet.databases_ready)}/{format_whole(fleet.databases_total)}
                </dd>
              </div>
              <div class="status-kpi">
                <dt>Boundary probes</dt>
                <dd class={
                  cond do
                    fleet.boundary_total == 0 -> "status-tone--unknown"
                    fleet.boundary_ok == fleet.boundary_total -> "status-tone--ok"
                    true -> "status-tone--warning"
                  end
                }>
                  {format_whole(fleet.boundary_ok)}/{format_whole(fleet.boundary_total)}
                </dd>
              </div>
              <div :if={fleet.db_guarded_tables} class="status-kpi">
                <dt>DB trigger guards</dt>
                <dd class={
                  if(
                    trust &&
                      ((trust.db_public_create_schemas || 0) > 0 or
                         (trust.db_listed_unguarded || 0) > 0),
                    do: "status-tone--critical",
                    else: "status-tone--ok"
                  )
                }>
                  {format_whole(fleet.db_guarded_tables)}
                  <small>({format_whole(fleet.db_guard_triggers)})</small>
                </dd>
              </div>
            </dl>
          </section>

          <section
            :if={trust}
            class="status-panel status-trust"
            id="status-trust-strip"
            aria-label="Live security and trust posture"
          >
            <header class="status-panel__head">
              <h2>Live Security &amp; Trust Posture</h2>
              <span>Continuous verification · zero secrets exposed</span>
            </header>
            <div class="status-trust__grid">
              <div class="status-trust__item">
                <span class="status-trust__label">TLS Certificates</span>
                <strong class={
                  cond do
                    is_nil(trust.tls_min_days) -> "status-tone--unknown"
                    trust.tls_ok -> "status-tone--ok"
                    true -> "status-tone--warning"
                  end
                }>
                  {if trust.tls_min_days,
                    do: "Min #{format_whole(trust.tls_min_days)}d remaining",
                    else: "Checking"}
                </strong>
                <small>{pluralize(length(trust.tls_hosts), "public host", "public hosts")} verified</small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">BoundaryWatch v2</span>
                <strong class={
                  cond do
                    (trust.boundary_total || 0) == 0 -> "status-tone--unknown"
                    trust.boundary_ok == trust.boundary_total -> "status-tone--ok"
                    true -> "status-tone--critical"
                  end
                }>
                  {format_whole(trust.boundary_ok)}/{pluralize(
                    trust.boundary_total,
                    "probe",
                    "probes"
                  )}
                </strong>
                <small>Adversarial UTF-8, auth &amp; canaries</small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">PortWatch Exposure</span>
                <strong class={
                  cond do
                    (trust.port_watch_apps || 0) == 0 and (trust.port_watch_violations || 0) == 0 ->
                      "status-tone--unknown"

                    trust.port_watch_ok ->
                      "status-tone--ok"

                    true ->
                      "status-tone--critical"
                  end
                }>
                  {pluralize(trust.port_watch_apps, "app", "apps")} · {pluralize(
                    trust.port_watch_violations,
                    "leak",
                    "leaks"
                  )}
                </strong>
                <small>
                  {if (trust.port_watch_violations || 0) == 0,
                    do: "Zero exposed metrics or DB ports",
                    else:
                      "#{pluralize(trust.port_watch_violations, "exposed port", "exposed ports")} detected"}
                </small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">DB Immutability</span>
                <strong class={
                  cond do
                    (trust.db_guarded_tables || 0) == 0 and (trust.db_public_create_schemas || 0) == 0 ->
                      "status-tone--unknown"

                    (trust.db_public_create_schemas || 0) == 0 and
                        (trust.db_listed_unguarded || 0) == 0 ->
                      "status-tone--ok"

                    true ->
                      "status-tone--critical"
                  end
                }>
                  {pluralize(trust.db_guarded_tables || 0, "table", "tables")} · {pluralize(
                    trust.db_guard_triggers || 0,
                    "trigger",
                    "triggers"
                  )}
                </strong>
                <small>PUBLIC CREATE schemas: {format_whole(trust.db_public_create_schemas || 0)}</small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">Supply Chain</span>
                <strong class={
                  cond do
                    (trust.repos_watched || 0) == 0 and (trust.serious_advisories_open || 0) == 0 ->
                      "status-tone--unknown"

                    trust.serious_advisories_open == 0 ->
                      "status-tone--ok"

                    true ->
                      "status-tone--critical"
                  end
                }>
                  {format_whole(trust.serious_advisories_open)} crit/high open
                </strong>
                <small>{pluralize(trust.repos_watched, "watched repository", "watched repositories")}</small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">SLO Error Budget</span>
                <strong class={"status-tone--#{trust.slo_burn.status}"}>
                  {if trust.slo_burn.burn_1h != nil or trust.slo_burn.burn_6h != nil,
                    do:
                      "#{trust.slo_burn.burn_1h || 0.0}x (1h) · #{trust.slo_burn.burn_6h || 0.0}x (6h)",
                    else: "99.9% target"}
                </strong>
                <span class="status-slo-gauge" aria-hidden="true">
                  <i
                    class={"status-slo-gauge__fill status-slo-gauge__fill--#{trust.slo_burn.status}"}
                    style={"transform: scaleX(#{slo_burn_ratio(trust.slo_burn)})"}
                  ></i>
                </span>
                <small>
                  99.9% SLO · 1h err {format_err_rate(trust.slo_burn.error_rate_1h_percent)} · DB p95 {format_ms(
                    trust.db_latency.regents_p95_ms
                  )}
                </small>
              </div>
              <div class="status-trust__item">
                <span class="status-trust__label">External Dead-Man Probe</span>
                <strong class={
                  if(trust.external_probe.active and trust.external_probe.status == "ok",
                    do: "status-tone--ok",
                    else: "status-tone--unknown"
                  )
                }>
                  <%= if trust.external_probe.active do %>
                    {trust.external_probe.colo} · {format_ms(trust.external_probe.latency_ms)}
                  <% else %>
                    GitHub Actions fallback
                  <% end %>
                </strong>
                <div :if={trust.external_probe.colos != []} class="status-colos">
                  <span :for={colo <- trust.external_probe.colos} class="status-colo-tag">
                    {colo}
                  </span>
                </div>
                <small>
                  <%= if trust.external_probe.active do %>
                    p95 {format_ms(
                      trust.external_probe.p95_latency_ms || trust.external_probe.latency_ms
                    )} · {pluralize(
                      trust.external_probe.samples_24h,
                      "probe",
                      "probes"
                    )}/24h
                  <% else %>
                    2m Cloudflare Worker staged
                  <% end %>
                </small>
              </div>
            </div>

            <div
              :if={
                trust.db_latency.pg_stat_top != [] or trust.tarpit_blocked_24h > 0 or
                  trust.tarpit_by_service != []
              }
              class="status-trust__diag"
            >
              <div :if={trust.db_latency.pg_stat_top != []} class="status-trust__diag-col">
                <div class="status-diag-head">
                  <h3 class="status-subhead">Top Scrubbed SQL Profiles (pg_stat_monitor)</h3>
                  <span class="status-diag-meta">No literals or PII · cumulative ms</span>
                </div>
                <div class="status-sql-wrap">
                  <table class="status-sql-table">
                    <thead>
                      <tr>
                        <th>Op &amp; Tables</th>
                        <th class="is-num">Calls</th>
                        <th class="is-num">Mean</th>
                        <th class="is-num">Max</th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr :for={q <- trust.db_latency.pg_stat_top}>
                        <td>
                          <span class="status-sql-op">{q.op}</span>
                          <span class="status-sql-rel">{Enum.join(q.tables, ", ")}</span>
                        </td>
                        <td class="is-num">{format_whole(q.calls)}</td>
                        <td class="is-num">{format_ms(q.mean_ms)}</td>
                        <td class="is-num">{format_ms(q.max_ms)}</td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </div>

              <div class="status-trust__diag-col">
                <div class="status-diag-head">
                  <h3 class="status-subhead">Edge Scanner Tarpit (24h)</h3>
                  <span class="status-diag-meta">
                    {pluralize(trust.tarpit_blocked_24h, "request", "requests")} shed before DB
                  </span>
                </div>
                <div :if={trust.tarpit_by_service != []} class="status-err-counts">
                  <% max_t = max_tarpit_count(trust.tarpit_by_service) %>
                  <div :for={row <- trust.tarpit_by_service} class="status-err-row">
                    <span title={row.service}>{row.service}</span>
                    <span class="status-meter-track">
                      <i
                        class="status-meter-fill status-meter-fill--ok"
                        style={"transform: scaleX(#{fill(row.count / max_t)})"}
                      ></i>
                    </span>
                    <strong>{format_whole(row.count)}</strong>
                  </div>
                </div>
                <p :if={trust.tarpit_by_service == []} class="status-empty">
                  Sliding-window ETS tarpit active across edge listeners ({format_whole(
                    trust.tarpit_blocked_24h
                  )} shed in 24h).
                </p>
              </div>
            </div>

            <details
              :if={trust.tls_hosts != [] or trust.slow_routes != []}
              class="status-trust__details"
            >
              <summary>
                <span>Inspect domain TLS expiry &amp; top route p95 latency</span>
                <Regent.Icons.icon name="chevron-down" />
              </summary>
              <div class="status-trust__subgrid">
                <div :if={trust.tls_hosts != []}>
                  <h3 class="status-subhead">Public TLS Certificates</h3>
                  <div class="status-probes">
                    <span
                      :for={h <- trust.tls_hosts}
                      class={"status-probe #{if(h.ok, do: "status-probe--ok", else: "status-probe--bad")}"}
                      title={"#{h.host} · #{h.days_remaining || "—"}d"}
                    >
                      {h.host} · {h.days_remaining || "—"}d
                    </span>
                  </div>
                </div>
                <div :if={trust.slow_routes != []}>
                  <h3 class="status-subhead">Top Route Tail Latency (15m p95)</h3>
                  <dl class="status-facts">
                    <div :for={r <- trust.slow_routes}>
                      <dt>{r.service} · {r.route}</dt>
                      <dd>{format_ms(r.p95_ms)}</dd>
                    </div>
                  </dl>
                </div>
              </div>
            </details>
          </section>

          <section class="status-panel" aria-label="24-hour service uptime">
            <header class="status-panel__head">
              <h2>Core Service Uptime</h2>
              <span>Last {pluralize(status.window_hours, "hour", "hours")}</span>
            </header>

            <ul class="status-services">
              <li :for={service <- status.services} class="status-service">
                <div class="status-service__head">
                  <div class="status-service__identity">
                    <h3>
                      <a :if={service.url} href={service.url} rel="noopener noreferrer">
                        {service.name}
                      </a>
                      <span :if={!service.url}>{service.name}</span>
                    </h3>
                    <p :if={service.summary != ""}>{service.summary}</p>
                  </div>

                  <div class="status-service__meta">
                    <span class="status-service__uptime">
                      {format_uptime(service.uptime_percent)}
                    </span>
                    <span class={"status-pill status-pill--#{service.status}"}>
                      <span class={"status-dot status-dot--#{service.status}"} aria-hidden="true"></span>
                      {service.label}
                    </span>
                  </div>
                </div>

                <div
                  :if={service.history != []}
                  class="status-bars"
                  role="img"
                  aria-label={"#{service.name}: #{service.label}, #{format_uptime(service.uptime_percent)} over the last #{status.window_hours} hours"}
                >
                  <span
                    :for={bucket <- service.history}
                    class={"status-bar status-bar--#{bucket.status}"}
                    title={bucket_title(bucket)}
                  ></span>
                </div>
              </li>
            </ul>

            <div class="status-panel__axis">
              <span>{pluralize(status.window_hours, "hour", "hours")} ago</span>
              <div class="status-legend" aria-hidden="true">
                <span><i class="status-dot status-dot--operational"></i>Operational</span>
                <span><i class="status-dot status-dot--degraded"></i>Degraded</span>
                <span><i class="status-dot status-dot--outage"></i>Outage</span>
                <span><i class="status-dot status-dot--no_data"></i>No data</span>
              </div>
              <span>Now</span>
            </div>

            <div
              :if={calendar && calendar.daily != []}
              class="status-calendar"
              data-calendar-payload={Jason.encode!(calendar)}
            >
              <div class="status-calendar__head">
                <div>
                  <h3>{calendar.days}-Day Uptime Calendar</h3>
                  <span data-calendar-readout>Hover any day for uptime breakdown</span>
                </div>
                <div class="status-segmented" role="group" aria-label="Calendar service filter">
                  <button type="button" data-calendar-service="fleet" aria-pressed="true">
                    Fleet
                  </button>
                  <button
                    :for={svc <- status.services}
                    type="button"
                    data-calendar-service={svc.id}
                    aria-pressed="false"
                  >
                    {svc.name}
                  </button>
                </div>
              </div>
              <div
                class="status-calendar__grid"
                data-calendar-grid
                role="img"
                aria-label={"#{calendar.days}-day daily uptime calendar"}
              >
                <span
                  :for={cell <- calendar.daily}
                  class={"status-cal-cell status-bar--#{cell.status}"}
                  title={calendar_title(cell)}
                ></span>
              </div>
              <div class="status-calendar__foot">
                <span>{pluralize(calendar.days, "day", "days")} ago</span>
                <span>
                  {if calendar.overall_percent,
                    do: "#{calendar.overall_percent}% across recorded days",
                    else: "Recording daily history"}
                </span>
                <span>Today</span>
              </div>
            </div>
          </section>

          <section
            :if={product_metrics && product_metrics.products != []}
            class="status-ns-wrap"
            id="status-northstar-root"
            data-northstar-payload={Jason.encode!(product_metrics)}
            aria-label="Product North Star metrics day by day"
          >
            <div class="status-charts-toolbar">
              <div class="status-charts-toolbar__title">
                <h2>Product North Star Metrics — Day by Day</h2>
                <span data-ns-crosshair-bar>
                  Hover any product chart to compare daily activity across all {pluralize(
                    length(product_metrics.products),
                    "Regents Labs product",
                    "Regents Labs products"
                  )}.
                </span>
              </div>
              <div class="status-charts-toolbar__controls">
                <div class="status-segmented" role="group" aria-label="Product metrics window">
                  <button type="button" data-ns-window="30" aria-pressed="true">30d</button>
                  <button type="button" data-ns-window="90" aria-pressed="false">90d</button>
                </div>
                <div class="status-segmented" role="group" aria-label="Product metrics mode">
                  <button type="button" data-ns-mode="daily" aria-pressed="true">Daily</button>
                  <button type="button" data-ns-mode="cumulative" aria-pressed="false">
                    Cumulative
                  </button>
                </div>
              </div>
            </div>

            <div class="status-ns-grid">
              <.northstar_card
                :for={product <- product_metrics.products}
                product={product}
                days={product_metrics.days}
              />
            </div>
          </section>

          <.payments_stream_section :if={@payments} payments={@payments} />

          <section
            :if={charts && charts.until}
            class="status-charts-wrap"
            id="status-charts-root"
            data-chart-payload={Jason.encode!(charts)}
            aria-label="Synchronized performance graphs"
          >
            <div class="status-charts-toolbar">
              <div class="status-charts-toolbar__title">
                <h2>Synchronized Performance &amp; Deploy Telemetry</h2>
                <span data-crosshair-bar>
                  Hover any chart to correlate CPU, memory, traffic, latency, and deploys across the exact same minute.
                </span>
              </div>
              <div class="status-charts-toolbar__controls">
                <div class="status-segmented" role="group" aria-label="Time window">
                  <button type="button" data-range="1h" aria-pressed="false">1h</button>
                  <button type="button" data-range="6h" aria-pressed="false">6h</button>
                  <button type="button" data-range="24h" aria-pressed="true">24h</button>
                  <button type="button" data-range="7d" aria-pressed="false">7d</button>
                </div>
                <button
                  type="button"
                  class="status-toggle-btn"
                  data-toggle-pins
                  aria-pressed="true"
                >
                  Deploy pins ({length(charts.release_pins)})
                </button>
              </div>
            </div>

            <div class="status-charts-grid">
              <.line_chart
                id="status-cpu-chart"
                chart_kind="cpu"
                title="CPU (% of steady allowance)"
                verdict={charts.cpu_verdict}
                max_val={200}
                ticks={[0, 50, 100, 150, 200]}
                unit="%"
                marks={[
                  %{at: 80, label: "80%", tone: "warning"},
                  %{at: 100, label: "Allowance", tone: "critical"}
                ]}
                series={charts.cpu}
                pins={charts.release_pins}
                until={charts.until}
                mode={:percent}
              />

              <.line_chart
                id="status-memory-chart"
                chart_kind="memory"
                title="Memory (% used)"
                verdict={charts.memory_verdict}
                max_val={100}
                ticks={[0, 25, 50, 75, 100]}
                unit="%"
                marks={[%{at: 90, label: "90%", tone: "critical"}]}
                series={charts.memory}
                pins={charts.release_pins}
                until={charts.until}
                mode={:percent}
              />

              <% {traffic_max, traffic_ticks} = traffic_scale(charts.traffic) %>
              <.line_chart
                id="status-traffic-chart"
                chart_kind="traffic"
                title="HTTP Traffic & Status Codes (req/s)"
                verdict={charts.traffic_verdict}
                max_val={traffic_max}
                ticks={traffic_ticks}
                unit=""
                marks={[]}
                series={charts.traffic}
                pins={charts.release_pins}
                until={charts.until}
                mode={:traffic}
                traffic_switch?={true}
              />

              <% {latency_max, latency_ticks} = latency_scale(charts.latency) %>
              <.line_chart
                id="status-latency-chart"
                chart_kind="latency"
                title="App Tail Latency p95 (ms)"
                verdict={charts.latency_verdict}
                max_val={latency_max}
                ticks={latency_ticks}
                unit="ms"
                marks={[]}
                series={charts.latency}
                pins={charts.release_pins}
                until={charts.until}
                mode={:latency}
              />
            </div>
          </section>

          <section
            :if={topology && topology.nodes != []}
            class="status-panel status-topology"
            data-topology-root
            aria-label="Live fleet topology map"
          >
            <header class="status-panel__head">
              <h2>Live Fleet Topology &amp; Dependency Map</h2>
              <span data-topo-readout>
                Hover or select any service node to inspect upstream and downstream dependency paths.
              </span>
            </header>
            <div class="status-topo__tiers">
              <div
                :for={
                  {tier_label, tier_key} <- [
                    {"Edge & Ingress", "edge"},
                    {"Core Services", "core"},
                    {"Data & Private Infra", "data_infra"},
                    {"Observer", "observer"}
                  ]
                }
                class="status-topo__tier"
              >
                <span class="status-topo__tier-label">{tier_label}</span>
                <div class="status-topo__nodes">
                  <button
                    :for={node <- topology_tier_nodes(topology.nodes, tier_key)}
                    type="button"
                    class={"status-topo__node status-topo__node--#{node.status}"}
                    data-topo-node={node.id}
                    data-topo-label={node.label}
                  >
                    <span class="status-topo__node-head">
                      <span
                        class={"status-dot status-dot--#{tile_dot(node.status)} status-dot--pulse"}
                        aria-hidden="true"
                      ></span>
                      <strong>{node.label}</strong>
                    </span>
                    <span class="status-topo__node-meta">
                      {node.machines}{if node.regions != [], do: " · #{Enum.join(node.regions, ", ")}"}
                    </span>
                    <span :if={node.p95_ms || node.rps} class="status-topo__node-stats">
                      {if node.rps, do: "#{format_rate(node.rps)}/s"}{if node.rps && node.p95_ms,
                        do: " · "}{if node.p95_ms, do: "p95 #{format_ms(node.p95_ms)}"}
                    </span>
                  </button>
                </div>
              </div>
            </div>
            <div class="status-topo__edges" aria-label="Service dependency links">
              <span
                :for={edge <- topology.edges}
                class="status-topo__edge"
                data-topo-edge
                data-from={edge.from}
                data-to={edge.to}
                data-label={edge.label}
              >
                {edge.from} → {edge.to}<small :if={edge.label != ""}> · {edge.label}</small>
              </span>
            </div>
          </section>

          <section
            :if={status.telemetry_services != []}
            class="status-telemetry-section"
            aria-label="Live service telemetry"
          >
            <header class="status-section-head">
              <h2>Service Telemetry &amp; Latency</h2>
              <span>Prometheus 5m / 1h / 24h windows</span>
            </header>

            <div class="status-tiles">
              <article
                :for={svc <- status.telemetry_services}
                class={"status-tile status-tile--#{svc.status}"}
              >
                <header class="status-tile__head">
                  <i class="status-tile__swatch" style={"background: var(#{series_var(svc.index)})"}></i>
                  <div class="status-tile__title">
                    <h3>
                      <a :if={svc.url} href={svc.url} rel="noopener noreferrer">{svc.name}</a>
                      <span :if={!svc.url}>{svc.name}</span>
                    </h3>
                    <small>
                      {svc.machines_started}/{svc.machines_total} running{if svc.regions != [],
                        do: " · #{Enum.join(svc.regions, ", ")}"}
                    </small>
                  </div>
                  <span class={"status-dot status-dot--#{tile_dot(svc.status)}"} aria-hidden="true"></span>
                </header>

                <dl class="status-tile__stats">
                  <div class="status-tile__stat">
                    <dt>Requests</dt>
                    <dd>{format_rate(svc.requests.per_second)}<small>/s</small></dd>
                    <svg
                      class="status-spark"
                      viewBox="0 0 120 24"
                      preserveAspectRatio="none"
                      aria-hidden="true"
                    >
                      <polyline
                        :if={svc.requests.trend != []}
                        points={spark_points(svc.requests.trend)}
                        stroke={"var(#{series_var(svc.index)})"}
                        vector-effect="non-scaling-stroke"
                      />
                    </svg>
                  </div>
                  <div class="status-tile__stat">
                    <dt>Latency p50 / p95</dt>
                    <dd>
                      {format_ms(svc.response.p50_ms)}
                      <small>/ {format_ms(svc.response.p95_ms)}</small>
                    </dd>
                    <small class="status-tile__sub">
                      Edge p95 {format_ms(svc.response.edge_p95_ms)}
                    </small>
                  </div>
                </dl>

                <p :for={note <- svc.notes} class="status-tile__alert">{note}</p>
                <p :if={svc.requests.server_errors > 0} class="status-tile__alert">
                  {pluralize(svc.requests.server_errors, "server error", "server errors")} (5xx) in 24h
                </p>

                <dl class="status-facts">
                  <div>
                    <dt>24h traffic</dt>
                    <dd>
                      {format_whole(svc.requests.day)} req · {format_whole(svc.requests.not_found)} 404
                    </dd>
                  </div>
                  <div>
                    <dt>CPU allowance</dt>
                    <dd>
                      {format_percent(svc.cpu.allowance_now)} now · {format_percent(
                        svc.cpu.allowance_peak
                      )} peak
                    </dd>
                  </div>
                  <div>
                    <dt>Memory</dt>
                    <dd>{format_memory_line(svc.memory)}</dd>
                  </div>
                  <div :if={svc.machine_size}>
                    <dt>Machines</dt>
                    <dd>{svc.machine_size}</dd>
                  </div>
                  <div :if={svc.engine}>
                    <dt>BEAM VM</dt>
                    <dd>
                      {format_mb(svc.engine.total_mb)} · {format_whole(svc.engine.process_count)} procs · q {svc.engine.run_queue ||
                        "—"}
                    </dd>
                  </div>
                </dl>

                <details class="status-more">
                  <summary>
                    <span>Deep telemetry &amp; health signals</span>
                    <Regent.Icons.icon name="chevron-down" />
                  </summary>
                  <dl class="status-facts status-facts--inner">
                    <div>
                      <dt>Response p99</dt><dd>{format_ms(svc.response.p99_ms)}</dd>
                    </div>
                    <div>
                      <dt>CPU busy</dt><dd>{format_percent(svc.cpu.now_percent)}</dd>
                    </div>
                    <div :if={svc.memory.change_mb}>
                      <dt>Memory 24h delta</dt>
                      <dd>{format_change_mb(svc.memory.change_mb)}</dd>
                    </div>
                    <div>
                      <dt>Network I/O</dt>
                      <dd>
                        {format_bytes(svc.network.in_bps)} in · {format_bytes(svc.network.out_bps)} out
                      </dd>
                    </div>
                    <div>
                      <dt>Concurrency hits</dt>
                      <dd>
                        {format_whole(svc.limits.soft)} soft · {format_whole(svc.limits.hard)} hard
                      </dd>
                    </div>
                    <div :if={svc.engine}>
                      <dt>BEAM breakdown</dt>
                      <dd>
                        procs {format_mb(svc.engine.processes_mb)} · bin {format_mb(
                          svc.engine.binary_mb
                        )} · ets {format_mb(svc.engine.ets_mb)}
                      </dd>
                    </div>
                    <div :for={sig <- svc.health_signals}>
                      <dt>{sig.title}</dt>
                      <dd class={"status-tone--#{sig.status}"}>{sig.value}</dd>
                    </div>
                  </dl>
                </details>
              </article>
            </div>
          </section>

          <section :if={status.servers.active != []} class="status-panel" aria-label="Server headroom">
            <header class="status-panel__head">
              <h2>Server Headroom</h2>
              <span>{format_whole(length(status.servers.active))} active · {format_whole(
                status.servers.stopped_count
              )} standby</span>
            </header>

            <div class="status-headroom">
              <div class="status-headroom__row status-headroom__row--head" aria-hidden="true">
                <span>Server</span>
                <span>Machine Size</span>
                <span>Now</span>
                <span>24h Peak</span>
              </div>
              <div :for={row <- status.servers.active} class="status-headroom__row">
                <div class="status-headroom__name">
                  <strong>{row.name}</strong>
                  <small :if={row.regions != []}>{Enum.join(row.regions, ", ")}</small>
                </div>
                <span class="status-headroom__size">{row.size}</span>
                <.headroom_bar label="Now" reading={row.now} />
                <.headroom_bar label="24h Peak" reading={row.day} />
              </div>
            </div>
          </section>

          <div class="status-two-col">
            <section class="status-panel" aria-label="Errors and crashes">
              <header class="status-panel__head">
                <h2>Errors &amp; Crashes (24h · scrubbed)</h2>
                <span
                  :if={fleet}
                  class={"status-pill status-pill--#{if(fleet.unresolved_crashes > 0, do: "outage", else: "operational")}"}
                >
                  {pluralize(fleet.unresolved_crashes, "unresolved crash", "unresolved crashes")}
                </span>
              </header>

              <div class="status-panel__body">
                <div :if={status.errors.log_counts_24h != []} class="status-err-counts">
                  <% max_c = max_error_count(status.errors.log_counts_24h) %>
                  <div :for={row <- status.errors.log_counts_24h} class="status-err-row">
                    <span title={row.service}>{row.service}</span>
                    <span class="status-meter-track">
                      <i
                        class="status-meter-fill status-meter-fill--warning"
                        style={"transform: scaleX(#{fill(row.count / max_c)})"}
                      ></i>
                    </span>
                    <strong>{format_whole(row.count)}</strong>
                  </div>
                </div>

                <h3 class="status-subhead">
                  Open Error Signatures ({format_whole(length(status.errors.open_items))})
                </h3>
                <div class="status-scroll">
                  <p :if={status.errors.open_items == []} class="status-empty">
                    No open error signatures.
                  </p>
                  <div :for={item <- status.errors.open_items} class="status-event">
                    <time>{format_clock(item.since)}</time>
                    <span class="status-chip" title={item.kind}>{item.kind}</span>
                    <span class="status-event__site" title={item.site}>{item.site}</span>
                    <span class="status-event__msg">{item.message}</span>
                  </div>
                </div>

                <h3 class="status-subhead">Recent Site Crashes</h3>
                <div class="status-scroll status-scroll--sm">
                  <p :if={status.errors.crashes == []} class="status-empty">No recent crashes.</p>
                  <div :for={crash <- status.errors.crashes} class="status-event status-event--crash">
                    <time>{format_clock(crash.last_occurrence_at)}</time>
                    <span class="status-event__site" title={crash.site}>{crash.site}</span>
                    <span class="status-event__msg">
                      <strong>{crash.kind}</strong>{if present?(crash.source_function),
                        do: " · #{crash.source_function}"}
                    </span>
                    <span class={"status-pill status-pill--#{pill_tone(crash.status)}"}>
                      {crash.status}
                    </span>
                  </div>
                </div>
              </div>
            </section>

            <section class="status-panel" aria-label="Recent alerts and recoveries">
              <header class="status-panel__head">
                <h2>Recent Alerts &amp; Recoveries</h2>
                <span>{pluralize(length(status.alerts), "event", "events")}</span>
              </header>
              <div class="status-panel__body">
                <div class="status-scroll status-scroll--tall">
                  <p :if={status.alerts == []} class="status-empty">No recent alerts.</p>
                  <div :for={a <- status.alerts} class="status-event status-event--crash">
                    <time>{format_clock(a.at)}</time>
                    <span class="status-event__site" title={a.source}>{a.source}</span>
                    <span class="status-event__msg">{a.title}</span>
                    <span class={"status-pill status-pill--#{pill_tone(a.severity)}"}>
                      {a.severity}
                    </span>
                  </div>
                </div>
              </div>
            </section>
          </div>

          <div class="status-two-col">
            <section class="status-panel" aria-label="Databases and security guards">
              <header class="status-panel__head">
                <h2>Databases &amp; Security Guards</h2>
                <span :if={fleet}>
                  {format_whole(fleet.databases_ready)}/{pluralize(
                    fleet.databases_total,
                    "cluster",
                    "clusters"
                  )} · {format_whole(fleet.boundary_ok)}/{pluralize(
                    fleet.boundary_total,
                    "probe",
                    "probes"
                  )}
                </span>
              </header>
              <div class="status-panel__body">
                <ul class="status-db-list">
                  <li :for={db <- status.databases} class="status-db-item">
                    <span class={"status-dot status-dot--#{tile_dot(db.status)}"} aria-hidden="true"></span>
                    <strong>{db.name}</strong>
                    <small>
                      {db.state}{if db.region, do: " · #{db.region}"}{if db.attached_count > 0,
                        do: " · #{format_whole(db.attached_count)} attached"}
                    </small>
                  </li>
                </ul>

                <div :if={fleet && fleet.db_guarded_tables} class="status-guard-box">
                  <span class="status-dot status-dot--operational" aria-hidden="true"></span>
                  <span>
                    PostgreSQL trigger guards active:
                    <strong>{format_whole(fleet.db_guarded_tables)}</strong>
                    {if fleet.db_guarded_tables == 1, do: "guarded table", else: "guarded tables"} ·
                    <strong>{format_whole(fleet.db_guard_triggers)}</strong>
                    {if fleet.db_guard_triggers == 1, do: "trigger", else: "triggers"}
                  </span>
                </div>

                <h3 :if={status.boundary_probes != []} class="status-subhead">
                  Live Boundary Security Probes
                </h3>
                <div :if={status.boundary_probes != []} class="status-probes">
                  <span
                    :for={p <- status.boundary_probes}
                    class={"status-probe #{if(p.ok, do: "status-probe--ok", else: "status-probe--bad")}"}
                    title={"#{p.id} — HTTP #{p.status} in #{format_ms(p.latency_ms)}"}
                  >
                    {p.id} · {format_ms(p.latency_ms)}
                  </span>
                </div>
              </div>
            </section>

            <section class="status-panel" aria-label="Recent releases">
              <header class="status-panel__head">
                <h2>Recent Releases (24h)</h2>
                <span>{pluralize(length(status.releases), "deploy", "deploys")}</span>
              </header>
              <div class="status-panel__body">
                <div class="status-scroll status-scroll--tall">
                  <p :if={status.releases == []} class="status-empty">No releases in last 24h.</p>
                  <div :for={rel <- status.releases} class="status-event status-event--release">
                    <time>{format_clock(rel.out_at)}</time>
                    <span class="status-event__msg">
                      <strong>{rel.app}</strong> v{rel.version}
                      <small :if={rel.summary != ""}> · {rel.summary}</small>
                    </span>
                    <span class={"status-pill status-pill--#{pill_tone(rel.status)}"}>
                      {rel.status}
                    </span>
                  </div>
                </div>
              </div>
            </section>
          </div>
        <% {:error, :unavailable} -> %>
          <section class="status-banner status-banner--checking" aria-live="polite">
            <div class="status-banner__headline">
              <span class="status-dot status-dot--lg status-dot--checking" aria-hidden="true"></span>
              <div class="status-banner__copy">
                <h2>Live telemetry feed temporarily unavailable</h2>
                <p>
                  Open the independent mirror directly at
                  <a href={@fallback_url} target="_blank" rel="noopener noreferrer">
                    sentinel.<wbr />regents.sh/<wbr />status
                  </a>
                  while the feed reconnects.
                </p>
              </div>
            </div>
          </section>

          <.payments_stream_section :if={@payments} payments={@payments} />
      <% end %>

      <footer class="status-page__note">
        <p>
          Completely read-only public observability · Secrets, private IPs, and user PII scrubbed ·
          Independent mirror at
          <a href={@fallback_url} target="_blank" rel="noopener noreferrer">
            sentinel.regents.sh/<wbr />status
          </a>
        </p>
        <a
          class="status-page__json"
          href={@json_url}
          target="_blank"
          rel="noopener noreferrer"
        >
          status.json <Regent.Icons.icon name="arrow-right" />
        </a>
      </footer>
    </main>
    """
  end

  attr :payments, :map, required: true

  defp payments_stream_section(assigns) do
    summary = assigns.payments["summary"] || %{}
    rows = assigns.payments["payments"] || []
    rails = summary["rails"] || []
    daily_30d = summary["daily_30d"] || []
    by_product = summary["by_product"] || []

    assigns =
      assigns
      |> assign(:summary, summary)
      |> assign(:rows, Enum.take(rows, 20))
      |> assign(:rails, rails)
      |> assign(:daily_30d, daily_30d)
      |> assign(:by_product, by_product)
      |> assign(:spark_paths, payment_sparkline_paths(daily_30d))

    ~H"""
    <section
      id="status-payments"
      class="status-panel status-payments"
      aria-labelledby="status-payments-title"
      data-payments-stream-url="/api/v1/status/payments/stream"
      data-payments-payload={Jason.encode!(@payments)}
    >
      <header class="status-payments__head">
        <div class="status-payments__title-wrap">
          <div class="status-payments__title-row">
            <span class="status-payments__live-dot" aria-hidden="true"></span>
            <h2 id="status-payments-title">Live x402 &amp; MPP Payment Stream</h2>
            <span class="status-payments__live-badge" data-payments-conn>Live stream</span>
          </div>
          <p class="status-payments__sub">
            Settled machine-to-machine payments across Base x402, Tempo MPP, and Arc x402/MPP.
          </p>
        </div>

        <div class="status-payments__controls">
          <div class="status-segmented" role="group" aria-label="Filter payment protocol">
            <button type="button" data-payments-filter="all" aria-pressed="true">All</button>
            <button type="button" data-payments-filter="x402" aria-pressed="false">x402</button>
            <button type="button" data-payments-filter="mpp" aria-pressed="false">MPP</button>
          </div>
          <a class="status-payments__link" href="/stake">Staking →</a>
          <a
            class="status-payments__link status-payments__link--mono"
            href="/api/v1/status/payments"
            target="_blank"
            rel="noopener noreferrer"
          >
            JSON
          </a>
        </div>
      </header>

      <dl class="status-payments__kpis">
        <div class="status-payments__kpi">
          <dt>Total settled</dt>
          <dd>
            <strong data-payments-total-usdc>${@summary["total_usdc"] || "0.00"}</strong>
            <small data-payments-total-count>{pluralize(
              @summary["total_count"] || 0,
              "payment",
              "payments"
            )}</small>
          </dd>
        </div>
        <div class="status-payments__kpi">
          <dt>x402 rail</dt>
          <dd>
            <strong data-payments-x402-usdc>${@summary["x402_usdc"] || "0.00"}</strong>
            <small data-payments-x402-count>{pluralize(
              @summary["x402_count"] || 0,
              "payment",
              "payments"
            )}</small>
          </dd>
        </div>
        <div class="status-payments__kpi">
          <dt>MPP rail</dt>
          <dd>
            <strong data-payments-mpp-usdc>${@summary["mpp_usdc"] || "0.00"}</strong>
            <small data-payments-mpp-count>{pluralize(
              @summary["mpp_count"] || 0,
              "payment",
              "payments"
            )}</small>
          </dd>
        </div>
        <div class="status-payments__kpi">
          <dt>Last 24h</dt>
          <dd>
            <strong data-payments-24h-usdc>${@summary["usdc_24h"] || "0.00"}</strong>
            <small data-payments-24h-count>{pluralize(
              @summary["count_24h"] || 0,
              "payment",
              "payments"
            )}</small>
          </dd>
        </div>
      </dl>

      <div :if={@daily_30d != [] or @by_product != []} class="status-payments__viz">
        <div :if={@daily_30d != []} class="status-payments__spark-card">
          <div class="status-payments__viz-head">
            <span>30-day USDC settlement curve</span>
            <div class="status-payments__viz-legend">
              <span><i class="status-swatch status-swatch--x402"></i>x402 daily</span>
              <span><i class="status-swatch status-swatch--mpp"></i>MPP daily</span>
              <span><i class="status-swatch status-swatch--cum"></i>Cumulative</span>
            </div>
          </div>
          <svg
            class="status-payments__spark-svg"
            viewBox="0 0 600 96"
            preserveAspectRatio="none"
            role="img"
            aria-label="30-day x402 and MPP USDC settlement chart"
          >
            <line
              x1="0"
              y1="95"
              x2="600"
              y2="95"
              class="status-grid-line"
              vector-effect="non-scaling-stroke"
            />
            <line
              x1="0"
              y1="48"
              x2="600"
              y2="48"
              class="status-grid-line"
              vector-effect="non-scaling-stroke"
            />
            <path
              :if={@spark_paths.cum_area != ""}
              d={@spark_paths.cum_area}
              class="status-payments__cum-area"
            />
            <path
              :if={@spark_paths.cum_line != ""}
              d={@spark_paths.cum_line}
              class="status-payments__cum-line"
              vector-effect="non-scaling-stroke"
            />
            <path
              :if={@spark_paths.x402_line != ""}
              d={@spark_paths.x402_line}
              class="status-payments__x402-line"
              vector-effect="non-scaling-stroke"
            />
            <path
              :if={@spark_paths.mpp_line != ""}
              d={@spark_paths.mpp_line}
              class="status-payments__mpp-line"
              vector-effect="non-scaling-stroke"
            />
          </svg>
          <div class="status-payments__spark-axis">
            <span>{List.first(@daily_30d)["date"]}</span>
            <span>Peak day ${@spark_paths.peak_day_usdc}</span>
            <span>{List.last(@daily_30d)["date"]}</span>
          </div>
        </div>

        <div :if={@by_product != []} class="status-payments__products-card">
          <div class="status-payments__viz-head">
            <span>Breakdown by product</span>
            <span>All-time USDC</span>
          </div>
          <div class="status-payments__products" data-payments-products>
            <% max_prod = max_product_atomic(@by_product) %>
            <div :for={prod <- @by_product} class="status-payments__prod-row">
              <span class="status-payments__prod-name">{prod["product"]}</span>
              <span class="status-meter-track">
                <i
                  class="status-meter-fill status-meter-fill--ok"
                  style={"transform: scaleX(#{fill((prod["usdc_atomic"] || 0) / max_prod)})"}
                ></i>
              </span>
              <strong>${prod["usdc"]} <small>({format_whole(prod["count"])})</small></strong>
            </div>
          </div>
        </div>
      </div>

      <div :if={@rails != []} class="status-payments__rails" data-payments-rails>
        <span :for={rail <- @rails} class="status-payments__rail-summary">
          <strong>{rail["label"]}</strong>
          <span>${rail["usdc"]} · {format_whole(rail["count"])}</span>
        </span>
      </div>

      <div class="status-scroll status-scroll--tall">
        <ol class="status-payments__list" data-payments-list>
          <li :for={payment <- @rows} class="status-payments__row">
            <span class="status-payments__amount">
              <strong>${payment["amount_usdc"]}</strong>
              <small>{payment["asset"]}</small>
            </span>
            <span class={"status-payments__rail status-payments__rail--#{payment["protocol"]}"}>
              {payment_protocol_label(payment["protocol"])} · {payment["network_label"]}
            </span>
            <span class="status-payments__source">
              <strong>{payment["product"]}</strong>
              <span>{payment["action"]}</span>
            </span>
            <span class="status-payments__payer">{payment["payer"] || "—"}</span>
            <span class="status-payments__meta">
              <a
                :if={payment["explorer_url"] && payment["tx_short"]}
                class="status-payments__tx"
                href={payment["explorer_url"]}
                target="_blank"
                rel="noopener noreferrer"
              >
                {payment["tx_short"]}&nbsp;↗
              </a>
              <time class="status-payments__time" datetime={payment["settled_at"]}>
                {format_payment_at(payment["settled_at"])}
              </time>
            </span>
          </li>
        </ol>
        <p
          class="status-empty"
          data-payments-empty
          hidden={@rows != []}
        >
          No settled payments match this filter yet. New x402 and MPP settlements appear here live.
        </p>
      </div>
    </section>
    """
  end

  defp payment_protocol_label("mpp"), do: "MPP"
  defp payment_protocol_label(_), do: "x402"

  defp slo_burn_ratio(%{burn_1h: b1, burn_6h: b6}) do
    val = max(b1 || 0.0, b6 || 0.0)
    fill(min(val / 14.4, 1.0))
  end

  defp slo_burn_ratio(_), do: 0.0

  defp format_err_rate(nil), do: "0.000%"

  defp format_err_rate(v) when is_number(v),
    do: "#{:erlang.float_to_binary(v * 1.0, decimals: 3)}%"

  defp max_tarpit_count(rows) do
    rows |> Enum.map(& &1.count) |> Enum.max(fn -> 1 end) |> max(1)
  end

  defp max_product_atomic(rows) do
    rows |> Enum.map(&(&1["usdc_atomic"] || 0)) |> Enum.max(fn -> 1 end) |> max(1)
  end

  defp payment_sparkline_paths([]),
    do: %{cum_line: "", cum_area: "", x402_line: "", mpp_line: "", peak_day_usdc: "0.00"}

  defp payment_sparkline_paths(days) do
    peak_day = payment_peak(days, "total_usdc_atomic")
    day_max = max(peak_day, 1)
    cum_max = max(payment_peak(days, "cumulative_usdc_atomic"), 1)

    cum_line = payment_line(days, "cumulative_usdc_atomic", cum_max)
    x402_line = payment_line(days, "x402_usdc_atomic", day_max)
    mpp_line = payment_line(days, "mpp_usdc_atomic", day_max)
    has_mpp = Enum.any?(days, &((&1["mpp_usdc_atomic"] || 0) > 0))

    %{
      cum_line: cum_line,
      cum_area: cum_line <> " L600,95 L0,95 Z",
      x402_line: if(peak_day > 0, do: x402_line, else: ""),
      mpp_line: if(has_mpp, do: mpp_line, else: ""),
      peak_day_usdc: Regents.PaymentStream.format_usdc(peak_day)
    }
  end

  defp payment_peak(days, key) do
    days |> Enum.map(&(&1[key] || 0)) |> Enum.max()
  end

  defp payment_line(days, key, max_val) do
    intervals = max(length(days) - 1, 1)

    [first | rest] =
      Enum.with_index(days, fn day, i ->
        x = Float.round(i / intervals * 600.0, 1)
        value = day[key] || 0
        y = Float.round(92.0 - min(value / max_val, 1.0) * 82.0, 1)
        "#{x},#{y}"
      end)

    "M#{first} " <> Enum.map_join(rest, " ", &"L#{&1}")
  end

  defp format_payment_at(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, %DateTime{year: year}, _} when year <= 1970 ->
        "—"

      {:ok, dt, _} ->
        if dt.year == Date.utc_today().year do
          Calendar.strftime(dt, "%d %b · %H:%MZ")
        else
          Calendar.strftime(dt, "%d %b %Y · %H:%MZ")
        end

      _ ->
        iso
    end
  end

  defp format_payment_at(_), do: "—"

  attr :id, :string, required: true
  attr :chart_kind, :string, required: true
  attr :title, :string, required: true
  attr :verdict, :map, required: true
  attr :max_val, :any, required: true
  attr :ticks, :list, required: true
  attr :unit, :string, required: true
  attr :marks, :list, default: []
  attr :series, :list, required: true
  attr :pins, :list, default: []
  attr :until, :integer, required: true
  attr :mode, :atom, required: true
  attr :wide?, :boolean, default: false
  attr :traffic_switch?, :boolean, default: false

  defp line_chart(assigns) do
    assigns = assign(assigns, :window_pins, pins_in_window(assigns.pins, assigns.until))

    ~H"""
    <section
      class={["status-panel status-chart", @wide? && "status-chart--wide"]}
      id={@id}
      data-status-chart={@chart_kind}
    >
      <header class="status-panel__head">
        <div class="status-chart__title-group">
          <h2>{@title}</h2>
          <span class="status-chart__readout" data-chart-readout></span>
        </div>
        <div class="status-chart__head-actions">
          <div
            :if={@traffic_switch?}
            class="status-segmented status-segmented--sm"
            role="group"
            aria-label="Traffic breakdown"
          >
            <button type="button" data-traffic-mode="service" aria-pressed="true">By Service</button>
            <button type="button" data-traffic-mode="status" aria-pressed="false">2xx / 4xx / 5xx</button>
          </div>
          <span class={"status-pill status-pill--#{pill_tone(@verdict.tone)}"}>
            {@verdict.text}
          </span>
        </div>
      </header>

      <div class="status-chart__body">
        <div class="status-plot">
          <div class="status-yaxis" aria-hidden="true">
            <span :for={tick <- @ticks} style={"bottom: #{tick / @max_val * 100}%"}>
              {format_axis_tick(tick, @unit)}
            </span>
          </div>
          <div class="status-canvas">
            <svg
              viewBox={"0 0 1000 #{plot_height()}"}
              preserveAspectRatio="none"
              role="img"
              aria-label={@title}
            >
              <line
                :for={tick <- @ticks}
                class="status-grid-line"
                x1="0"
                x2="1000"
                y1={y(tick, @max_val)}
                y2={y(tick, @max_val)}
                vector-effect="non-scaling-stroke"
              />
              <line
                :for={mark <- @marks}
                class={"status-mark status-mark--#{mark.tone}"}
                x1="0"
                x2="1000"
                y1={y(mark.at, @max_val)}
                y2={y(mark.at, @max_val)}
                vector-effect="non-scaling-stroke"
              />
              <path
                :for={s <- @series}
                class="status-line"
                data-s={s.index}
                d={trace(s.points, @until, @max_val)}
                stroke={"var(#{series_var(s.index)})"}
                vector-effect="non-scaling-stroke"
              >
                <title>{s.name}</title>
              </path>
              <line
                :for={pin <- @window_pins}
                class="status-deploy-pin"
                x1={x(pin.unix, @until)}
                x2={x(pin.unix, @until)}
                y1="0"
                y2={plot_height()}
                vector-effect="non-scaling-stroke"
              >
                <title>Deploy {pin.app} v{pin.version}</title>
              </line>
            </svg>
            <span
              :for={mark <- @marks}
              class={"status-mark-label status-tone--#{mark.tone}"}
              style={"bottom: #{mark.at / @max_val * 100}%"}
            >
              {mark.label}
            </span>
          </div>
          <div class="status-xaxis" aria-hidden="true">
            <span :for={{label, left} <- hours(@until)} style={"left: #{left}%"}>{label}</span>
          </div>
        </div>

        <ul class="status-chart__legend">
          <li :for={s <- @series} data-s={s.index}>
            <i style={"background: var(#{series_var(s.index)})"}></i>
            <span>{s.name}</span>
            <strong :if={@mode == :percent} class={"status-tone--#{s.tone}"}>
              {format_percent(s.now)}
            </strong>
            <strong :if={@mode == :traffic}>
              {format_rate(s.now)}/s · {format_whole(s.day)}
            </strong>
            <strong :if={@mode == :latency} class={"status-tone--#{s.tone}"}>
              {format_ms(s.now)}
            </strong>
          </li>
        </ul>
      </div>
    </section>
    """
  end

  attr :product, :map, required: true
  attr :days, :list, required: true

  defp northstar_card(assigns) do
    slice_days = Enum.take(assigns.days, -30)
    day_count = max(length(slice_days), 1)
    bar_series = Enum.filter(assigns.product.series, &(&1.role == "bar"))
    line_series = Enum.filter(assigns.product.series, &(&1.role == "line"))

    sliced_bars =
      Enum.map(bar_series, fn s -> Map.put(s, :slice, Enum.take(s.values, -day_count)) end)

    sliced_lines =
      Enum.map(line_series, fn s -> Map.put(s, :slice, Enum.take(s.values, -day_count)) end)

    {bar_max, bar_ticks} = ns_bar_scale(sliced_bars, day_count)
    line_max = ns_line_max(sliced_lines)
    bar_rects = ns_bar_rects(sliced_bars, slice_days, bar_max)

    headline_30d =
      case bar_series do
        [] -> assigns.product.series |> Enum.map(& &1.total_30d) |> Enum.sum()
        bars -> bars |> Enum.map(& &1.total_30d) |> Enum.sum()
      end

    headline_all =
      case bar_series do
        [] -> assigns.product.series |> Enum.map(& &1.total_all_time) |> Enum.sum()
        bars -> bars |> Enum.map(& &1.total_all_time) |> Enum.sum()
      end

    assigns =
      assign(assigns,
        slice_days: slice_days,
        bar_max: bar_max,
        bar_ticks: bar_ticks,
        line_max: line_max,
        bar_rects: bar_rects,
        sliced_lines: sliced_lines,
        headline_30d: headline_30d,
        headline_all: headline_all,
        x_ticks: ns_x_ticks(slice_days)
      )

    ~H"""
    <article class="status-panel status-ns-card" data-ns-card={@product.id}>
      <header class="status-panel__head status-ns-card__head">
        <div class="status-ns-card__title">
          <h3>
            <a :if={@product.url} href={@product.url} rel="noopener noreferrer">{@product.name}</a>
            <span :if={!@product.url}>{@product.name}</span>
          </h3>
          <p :if={@product.north_star != ""}>{@product.north_star}</p>
          <span class="status-chart__readout" data-ns-readout></span>
        </div>
        <div class="status-ns-card__kpi">
          <strong data-ns-kpi>{format_whole(@headline_30d)}</strong>
          <small data-ns-kpi-sub>30d · {format_whole(@headline_all)} all-time</small>
        </div>
      </header>

      <div class="status-ns-card__body">
        <div class="status-ns-plot">
          <div class="status-yaxis" aria-hidden="true">
            <span :for={tick <- @bar_ticks} style={"bottom: #{tick / @bar_max * 100}%"}>
              {format_compact(tick)}
            </span>
          </div>
          <div class="status-canvas status-ns-canvas">
            <svg
              viewBox="0 0 1000 150"
              preserveAspectRatio="none"
              role="img"
              aria-label={"#{@product.name} daily North Star chart"}
            >
              <line
                :for={tick <- @bar_ticks}
                class="status-grid-line"
                x1="0"
                x2="1000"
                y1={ns_y(tick, @bar_max)}
                y2={ns_y(tick, @bar_max)}
                vector-effect="non-scaling-stroke"
              />
              <rect
                :for={rect <- @bar_rects}
                class="status-ns-bar"
                x={rect.x}
                y={rect.y}
                width={rect.w}
                height={rect.h}
                rx="1.5"
                fill={"var(#{series_var(rect.index)})"}
              >
                <title>{rect.title}</title>
              </rect>
              <path
                :for={ls <- @sliced_lines}
                :if={Enum.any?(ls.slice, &(&1 > 0))}
                class="status-ns-line"
                d={ns_line_path(ls.slice, @line_max)}
                stroke={"var(#{series_var(ls.index)})"}
                vector-effect="non-scaling-stroke"
              >
                <title>{ls.label} (daily peak {Enum.max(ls.slice, fn -> 0 end)})</title>
              </path>
            </svg>
            <span
              :if={
                @sliced_lines != [] and
                  Enum.any?(@sliced_lines, fn l -> Enum.any?(l.slice, &(&1 > 0)) end)
              }
              class="status-ns-line-badge"
              data-ns-line-badge
            >
              {hd(@sliced_lines).label}: peak {format_whole(
                Enum.max(hd(@sliced_lines).slice, fn -> 0 end)
              )}/d
            </span>
          </div>
          <div class="status-xaxis" aria-hidden="true">
            <span :for={{label, left} <- @x_ticks} style={"left: #{left}%"}>{label}</span>
          </div>
        </div>

        <ul class="status-ns-legend">
          <li :for={s <- @product.series} data-ns-series={s.key}>
            <i
              class={
                if(s.role == "line", do: "status-ns-swatch--line", else: "status-ns-swatch--bar")
              }
              style={"background: var(#{series_var(s.index)})"}
            ></i>
            <span title={s.label}>{s.label}</span>
            <strong data-ns-series-val={s.key}>
              {if s.role == "line",
                do: "#{format_whole(s.total_all_time)} unique",
                else: format_whole(s.total_30d)}
            </strong>
          </li>
        </ul>
      </div>
    </article>
    """
  end

  attr :label, :string, required: true
  attr :reading, :map, default: nil

  defp headroom_bar(assigns) do
    ~H"""
    <div class="status-headroom__cell">
      <span class="status-headroom__mobile-label">{@label}</span>
      <strong :if={@reading} class={"status-tone--#{@reading.tone}"}>
        {@reading.measure} {format_percent(@reading.percent)}
      </strong>
      <span :if={!@reading} class="status-headroom__none">—</span>
      <span class="status-meter-track">
        <i
          class={"status-meter-fill status-meter-fill--#{(@reading && @reading.tone) || "idle"}"}
          style={"transform: scaleX(#{fill(((@reading && @reading.percent) || 0) / 100)})"}
        ></i>
      </span>
    </div>
    """
  end

  defp ns_bar_scale(bars, day_count) do
    peak =
      for i <- 0..(day_count - 1) do
        Enum.reduce(bars, 0, fn s, acc -> acc + Enum.at(s.slice, i, 0) end)
      end
      |> Enum.max(fn -> 0 end)

    max_val = ns_nice_max(peak)
    {max_val, [0, div(max_val, 2), max_val]}
  end

  defp ns_line_max(lines) do
    lines
    |> Enum.flat_map(& &1.slice)
    |> Enum.max(fn -> 0 end)
    |> ns_nice_max()
  end

  defp ns_nice_max(peak) do
    scale_ceiling(peak, [4, 10, 20, 50, 100, 250, 500, 1_000, 2_500, 5_000, 10_000], 5_000)
  end

  defp ns_y(val, max_val) when max_val > 0 do
    clamped = val |> max(0) |> min(max_val)
    Float.round(150 - clamped / max_val * 144 - 2, 2)
  end

  defp ns_y(_, _), do: 148.0

  defp ns_bar_rects([], _days, _max_val), do: []

  defp ns_bar_rects(bars, days, max_val) do
    count = max(length(days), 1)
    slot = 1000.0 / count
    bar_w = Float.round(max(slot * 0.68, 3.0), 2)
    pad = (slot - bar_w) / 2.0

    days
    |> Enum.with_index()
    |> Enum.flat_map(fn {day, i} ->
      x_pos = Float.round(i * slot + pad, 2)

      segments =
        for bar <- bars, value = Enum.at(bar.slice, i, 0), value > 0 do
          {bar, value}
        end

      {rects, _total} =
        Enum.map_reduce(segments, 0, fn {bar, value}, base ->
          top = base + value
          bottom_y = ns_y(base, max_val)
          height = Float.round(max(bottom_y - ns_y(top, max_val), 2.0), 2)

          rect = %{
            x: x_pos,
            y: Float.round(bottom_y - height, 2),
            w: bar_w,
            h: height,
            index: bar.index,
            title: "#{day} · #{bar.label}: #{format_whole(value)}"
          }

          {rect, top}
        end)

      rects
    end)
  end

  defp ns_line_path(values, max_val) when is_list(values) and values != [] do
    count = length(values)
    slot = 1000.0 / max(count, 1)

    values
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {val, i} ->
      cmd = if i == 0, do: "M", else: "L"
      cx = Float.round((i + 0.5) * slot, 1)
      cy = ns_y(val, max_val)
      "#{cmd}#{cx},#{cy}"
    end)
  end

  defp ns_line_path(_, _), do: ""

  defp ns_x_ticks([]), do: []

  defp ns_x_ticks(days) do
    first = hd(days)
    mid = Enum.at(days, div(length(days), 2))
    last = List.last(days)
    [{ns_short_date(first), 0}, {ns_short_date(mid), 50}, {ns_short_date(last), 100}]
  end

  defp ns_short_date(iso) when is_binary(iso) do
    case Date.from_iso8601(iso) do
      {:ok, d} -> Calendar.strftime(d, "%b %-d")
      _ -> iso
    end
  end

  defp format_compact(n) when is_number(n) and n >= 1_000_000,
    do: "#{:erlang.float_to_binary(n / 1_000_000.0, decimals: 1)}M"

  defp format_compact(n) when is_number(n) and n >= 1_000 do
    if rem(round(n), 1_000) == 0,
      do: "#{div(round(n), 1_000)}k",
      else: "#{:erlang.float_to_binary(n / 1_000.0, decimals: 1)}k"
  end

  defp format_compact(n) when is_number(n), do: Integer.to_string(round(n))
  defp format_compact(_), do: "0"

  defp series_var(idx), do: Enum.at(@series_vars, rem(idx || 0, length(@series_vars)))
  defp plot_height, do: @plot_height

  defp y(value, max_val) when max_val > 0 do
    clamped = value |> max(0) |> min(max_val)
    Float.round(@plot_height - clamped / max_val * (@plot_height - 2) - 1, 2)
  end

  defp y(_val, _max), do: @plot_height - 1.0

  defp x(at, until),
    do: Float.round(min(max((at - (until - @day)) / @day, 0.0), 1.0) * 1000, 1)

  defp trace(points, until, max_val) when is_list(points) and is_integer(until) and max_val > 0 do
    points
    |> Enum.chunk_while(
      [],
      fn
        [at, _v] = pt, [[prev, _] | _] = run when at - prev > @gap ->
          {:cont, Enum.reverse(run), [pt]}

        pt, run ->
          {:cont, [pt | run]}
      end,
      fn
        [] -> {:cont, []}
        run -> {:cont, Enum.reverse(run), []}
      end
    )
    |> Enum.map_join(" ", fn
      [[at, val]] ->
        "M#{x(at, until)},#{y(val, max_val)} h3"

      [[at, val] | rest] ->
        "M#{x(at, until)},#{y(val, max_val)} " <>
          Enum.map_join(rest, " ", fn [t, v] -> "L#{x(t, until)},#{y(v, max_val)}" end)
    end)
  end

  defp trace(_, _, _), do: ""

  defp hours(until) when is_integer(until) do
    for back <- [24, 18, 12, 6, 0] do
      at = DateTime.from_unix!(until - back * 3_600)
      {if(back == 0, do: "now", else: Calendar.strftime(at, "%H:%M")), (24 - back) / 24 * 100}
    end
  end

  defp series_peak(series, fallback) do
    series
    |> Enum.flat_map(& &1.points)
    |> Enum.map(fn [_at, value] -> value end)
    |> Enum.max(fn -> fallback end)
  end

  defp scale_ceiling(peak, thresholds, increment) do
    Enum.find(thresholds, &(peak <= &1)) || ceil(peak / increment) * increment
  end

  defp traffic_scale(series) do
    peak = series_peak(series, 1.0)
    max_val = scale_ceiling(peak, [1, 2, 5, 10, 20, 50, 100], 50)
    step = max_val / 4

    ticks =
      for i <- 0..4 do
        val = i * step
        if val == trunc(val), do: trunc(val), else: Float.round(val, 2)
      end

    {max_val, ticks}
  end

  defp latency_scale(series) do
    peak = series_peak(series, 200.0)
    max_val = scale_ceiling(peak, [100, 250, 500, 1_000, 2_000], 500)
    step = div(max_val, 4)
    {max_val, [0, step, step * 2, step * 3, max_val]}
  end

  defp pins_in_window(pins, until) when is_list(pins) and is_integer(until) do
    from = until - @day
    Enum.filter(pins, fn p -> is_integer(p.unix) and p.unix >= from and p.unix <= until end)
  end

  defp pins_in_window(_, _), do: []

  defp calendar_title(%{date: date, status: "no_data"}), do: "#{date} — No data yet"

  defp calendar_title(%{date: date, status: status, uptime_percent: pct}) do
    "#{date} — #{String.capitalize(status)} (#{pct}%)"
  end

  defp topology_tier_nodes(nodes, "data_infra"),
    do: Enum.filter(nodes, &(&1.tier in ["data", "infra"]))

  defp topology_tier_nodes(nodes, tier), do: Enum.filter(nodes, &(&1.tier == tier))

  defp spark_points(points) do
    top = points |> Enum.map(fn [_at, v] -> v end) |> Enum.max() |> max(1.0e-9)
    [[first, _] | _] = points
    [last, _] = List.last(points)
    span = max(last - first, 1)

    Enum.map_join(points, " ", fn [at, val] ->
      "#{Float.round((at - first) / span * 120, 1)},#{Float.round(23 - val / top * 22, 1)}"
    end)
  end

  defp format_mb(nil), do: "—"
  defp format_mb(n) when is_number(n), do: "#{format_whole(n)} MB"

  defp present?(s) when is_binary(s), do: String.trim(s) != ""
  defp present?(_), do: false

  defp format_axis_tick(tick, "ms") when is_number(tick) and tick >= 1000 do
    secs = tick / 1000.0

    if secs == trunc(secs),
      do: "#{trunc(secs)}s",
      else: "#{:erlang.float_to_binary(secs, decimals: 1)}s"
  end

  defp format_axis_tick(tick, "") when is_number(tick) and tick >= 1_000,
    do: format_compact(tick)

  defp format_axis_tick(tick, unit), do: "#{tick}#{unit}"

  defp format_checked_at(nil), do: "recently"

  defp format_checked_at(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, %DateTime{year: year}, 0} when year <= 1970 ->
        "—"

      {:ok, dt, 0} ->
        if dt.year == Date.utc_today().year do
          Calendar.strftime(dt, "%b %-d, %H:%M UTC")
        else
          Calendar.strftime(dt, "%b %-d %Y, %H:%M UTC")
        end

      _ ->
        "recently"
    end
  end

  defp format_clock(nil), do: "—"

  defp format_clock(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, %DateTime{year: year}, 0} when year <= 1970 ->
        "—"

      {:ok, dt, 0} ->
        if dt.year == Date.utc_today().year do
          Calendar.strftime(dt, "%d %b %H:%M")
        else
          Calendar.strftime(dt, "%d %b %Y %H:%M")
        end

      _ ->
        "—"
    end
  end

  defp format_uptime(nil), do: "Collecting"

  defp format_uptime(pct) when is_number(pct) do
    :erlang.float_to_binary(pct * 1.0, decimals: 1) <> "% uptime"
  end

  defp format_percent(nil), do: "—"

  defp format_percent(v) when is_number(v) do
    if v >= 10,
      do: "#{round(v)}%",
      else: "#{:erlang.float_to_binary(v * 1.0, decimals: 1)}%"
  end

  defp format_rate(nil), do: "—"

  defp format_rate(v) when is_number(v) do
    cond do
      v == 0 ->
        "0"

      v >= 1000 ->
        [whole, frac] = String.split(:erlang.float_to_binary(v * 1.0, decimals: 1), ".")
        "#{format_whole(String.to_integer(whole))}.#{frac}"

      v >= 10 ->
        :erlang.float_to_binary(v * 1.0, decimals: 1)

      v >= 0.1 ->
        :erlang.float_to_binary(v * 1.0, decimals: 2)

      true ->
        :erlang.float_to_binary(v * 1.0, decimals: 3)
    end
  end

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_whole(n)} #{plural}"

  defp format_ms(nil), do: "—"

  defp format_ms(ms) when is_number(ms) do
    cond do
      ms >= 1000 -> "#{:erlang.float_to_binary(ms / 1000.0, decimals: 2)} s"
      ms >= 10 -> "#{round(ms)} ms"
      true -> "#{:erlang.float_to_binary(ms * 1.0, decimals: 1)} ms"
    end
  end

  defp format_whole(nil), do: "—"

  defp format_whole(n) when is_number(n) do
    n
    |> round()
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp format_bytes(nil), do: "—"

  defp format_bytes(bps) when is_number(bps) do
    cond do
      bps >= 1_048_576 -> "#{:erlang.float_to_binary(bps / 1_048_576.0, decimals: 1)} MB/s"
      bps >= 1024 -> "#{:erlang.float_to_binary(bps / 1024.0, decimals: 1)} KB/s"
      true -> "#{round(bps)} B/s"
    end
  end

  defp format_memory_line(%{used_mb: used, total_mb: total, percent: pct})
       when is_integer(used) and is_integer(total) do
    "#{format_whole(used)} / #{format_whole(total)} MB (#{format_percent(pct)})"
  end

  defp format_memory_line(_), do: "—"

  defp format_change_mb(n) when is_integer(n) and n > 0, do: "+#{format_whole(n)} MB"
  defp format_change_mb(n) when is_integer(n) and n < 0, do: "-#{format_whole(abs(n))} MB"
  defp format_change_mb(0), do: "0 MB"
  defp format_change_mb(_), do: nil

  defp fill(ratio) when is_number(ratio), do: ratio |> max(0.0) |> min(1.0) |> Float.round(3)

  defp max_error_count(counts),
    do: counts |> Enum.map(& &1.count) |> Enum.max(fn -> 1 end) |> max(1)

  defp tile_dot("ok"), do: "operational"
  defp tile_dot("warning"), do: "degraded"
  defp tile_dot("critical"), do: "outage"
  defp tile_dot(_), do: "checking"

  defp pill_tone("ok"), do: "operational"
  defp pill_tone("recovered"), do: "operational"
  defp pill_tone("warning"), do: "degraded"
  defp pill_tone("critical"), do: "outage"
  defp pill_tone("unresolved"), do: "outage"
  defp pill_tone("resolved"), do: "checking"
  defp pill_tone(_), do: "checking"

  defp bucket_title(%{hour: iso, status: status}) do
    label =
      case status do
        "operational" -> "Operational"
        "degraded" -> "Degraded"
        "outage" -> "Outage"
        _ -> "No data"
      end

    case DateTime.from_iso8601(iso) do
      {:ok, dt, 0} -> "#{Calendar.strftime(dt, "%b %-d, %H:00 UTC")} — #{label}"
      _ -> label
    end
  end

  attr :feed, :any, required: true
  attr :board, :map, required: true
  attr :feedback_count, :integer, default: nil
  attr :csrf_token, :string, required: true
  attr :submit_form, :map, required: true
  attr :submit_receipt, :map, default: nil
  attr :submit_error, :string, default: nil
  attr :receipt_form, :map, required: true
  attr :receipt_result, :map, default: nil
  attr :receipt_error, :string, default: nil

  def feedback_page(assigns) do
    assigns =
      assign(assigns,
        fallback_url: StatusFeed.fallback_url(),
        json_url: StatusFeed.json_url(),
        route_commit: StatusFeed.route_commit(),
        sentinel_route_commit: sentinel_route_commit(assigns.feed)
      )

    ~H"""
    <main id="system-status" class="status-page" aria-labelledby="status-title">
      <.status_header
        active_tab="feedback"
        fallback_url={@fallback_url}
        json_url={@json_url}
        route_commit={@route_commit}
        sentinel_route_commit={@sentinel_route_commit}
        feedback_count={@feedback_count}
      />

      <div class="status-feedback__layout">
        <section class="status-feedback__board" aria-labelledby="cloak-feedback-board-title">
          <div class="status-feedback__head">
            <h2 id="cloak-feedback-board-title">Cloak public feedback</h2>
            <div class="status-feedback__head-meta">
              <span :if={is_integer(@board.total_count)}>
                {format_whole(@board.total_count)} {if @board.total_count == 1,
                  do: "thread",
                  else: "threads"}
              </span>
              <a class="status-feedback__ext-link" href={@board.board_path}>
                <span>Full Cloak forum</span>
                <Regent.Icons.icon name="arrow-right" />
              </a>
            </div>
          </div>

          <div class="status-feedback__filters">
            <nav class="status-feedback__pills" aria-label="Filter Cloak feedback by status">
              <a
                :for={
                  {scope, label} <- [
                    {"newest", "Recent"},
                    {"unanswered", "Open"},
                    {"solved", "Solved"}
                  ]
                }
                class="status-feedback__pill"
                href={feedback_filter_path(scope, @board.topic.slug, nil)}
                aria-current={if @board.scope == scope, do: "page"}
              >
                {label}
              </a>
            </nav>

            <nav
              :if={is_list(@board.topics) and length(@board.topics) > 1}
              class="status-feedback__pills"
              aria-label="Filter Cloak feedback by topic"
            >
              <a
                :for={topic <- @board.topics}
                class="status-feedback__pill"
                href={feedback_filter_path(@board.scope, topic.slug, nil)}
                aria-current={if @board.topic.slug == topic.slug, do: "page"}
              >
                {topic.label}
              </a>
            </nav>
          </div>

          <div
            :if={@board.unavailable?}
            class="status-feedback__notice status-feedback__notice--error"
          >
            Public Cloak threads could not be loaded just now. You can still submit feedback or visit
            <a href={@board.board_path}>/patchbay/cloak</a>
            directly.
          </div>

          <ol :if={not @board.unavailable? and @board.items != []} class="status-feedback__list">
            <li :for={item <- @board.items} class="status-feedback__item">
              <div class="status-feedback__item-top">
                <span class="status-feedback__kind">{item.kind_label}</span>
                <span :if={item.solved} class="status-feedback__solved">Solved</span>
                <span aria-hidden="true">·</span>
                <span>{item.author_name}</span>
                <span :if={item.inserted_at} aria-hidden="true">·</span>
                <time
                  :if={item.inserted_at}
                  datetime={DateTime.to_iso8601(item.inserted_at)}
                >
                  {format_feedback_time(item.inserted_at)}
                </time>
              </div>

              <a class="status-feedback__item-title" href={item.href}>
                {item.title}
              </a>

              <p :if={item.summary} class="status-feedback__item-summary">
                {item.summary}
              </p>

              <div class="status-feedback__item-foot">
                <div class="status-feedback__tags">
                  <span :for={tag <- item.tags} class="status-feedback__tag">
                    {tag}
                  </span>
                </div>
                <div class="status-feedback__stats">
                  <span class="status-feedback__stat">
                    <Regent.Icons.icon name="message-square" />
                    <span>{format_whole(item.reply_count)}</span>
                  </span>
                  <span :if={item.like_count > 0} class="status-feedback__stat">
                    <span>{format_whole(item.like_count)} likes</span>
                  </span>
                </div>
              </div>
            </li>
          </ol>

          <div :if={not @board.unavailable? and @board.items == []} class="status-feedback__empty">
            <strong>No matching Cloak threads yet.</strong>
            <span>
              Use the form on this page to send feedback or a bug report privately to the Cloak team.
            </span>
          </div>

          <div :if={@board.next_page} class="status-feedback__pager">
            <a
              class="status-feedback__ext-link"
              href={feedback_filter_path(@board.scope, @board.topic.slug, @board.next_page)}
            >
              <span>Older threads</span>
              <Regent.Icons.icon name="arrow-right" />
            </a>
          </div>
        </section>

        <aside class="status-feedback__aside" aria-label="Submit Cloak feedback">
          <section class="status-feedback__card" aria-labelledby="submit-feedback-title">
            <div class="status-feedback__head">
              <h2 id="submit-feedback-title">Submit Cloak feedback</h2>
            </div>
            <p class="status-feedback__card-intro">
              Sent privately to Sentinel with automatic secret masking. Approved reports are published
              redacted to <a href={@board.board_path}>/patchbay/cloak</a>; raw uploads never go public.
            </p>

            <div
              :if={@submit_receipt}
              class="status-feedback__notice status-feedback__notice--ok"
              role="status"
            >
              <strong>Feedback received.</strong>
              <span :if={@submit_receipt.secrets_redacted}>
                Sensitive tokens were automatically masked before storage.
              </span>
              <dl :if={@submit_receipt.id} class="status-feedback__receipt-grid">
                <div>
                  <dt>Receipt ID:</dt>
                  <dd>{@submit_receipt.id}</dd>
                </div>
                <div :if={@submit_receipt.status_token}>
                  <dt>Status token:</dt>
                  <dd>{@submit_receipt.status_token}</dd>
                </div>
              </dl>
              <span :if={@submit_receipt.status_token}>
                Save both values to check acknowledgement or public thread status below.
              </span>
            </div>

            <div
              :if={@submit_error}
              class="status-feedback__notice status-feedback__notice--error"
              role="alert"
            >
              {@submit_error}
            </div>

            <form class="status-feedback__form" action="/status/feedback" method="post">
              <input type="hidden" name="_csrf_token" value={@csrf_token} />
              <div class="status-feedback__honeypot" aria-hidden="true">
                <label for="feedback-website">Leave blank</label>
                <input
                  id="feedback-website"
                  type="text"
                  name="website"
                  tabindex="-1"
                  autocomplete="off"
                />
              </div>

              <div class="status-feedback__row">
                <div class="status-feedback__field">
                  <label for="feedback-kind">Type</label>
                  <select id="feedback-kind" name="kind">
                    <option value="feedback" selected={@submit_form["kind"] != "bug_report"}>
                      Feedback
                    </option>
                    <option value="bug_report" selected={@submit_form["kind"] == "bug_report"}>
                      Bug report
                    </option>
                  </select>
                </div>

                <div class="status-feedback__field">
                  <label for="feedback-platform">Platform</label>
                  <select id="feedback-platform" name="platform">
                    <option value="macos" selected={@submit_form["platform"] == "macos"}>
                      macOS
                    </option>
                    <option value="windows" selected={@submit_form["platform"] == "windows"}>
                      Windows
                    </option>
                    <option value="linux" selected={@submit_form["platform"] == "linux"}>
                      Linux
                    </option>
                    <option
                      value="unknown"
                      selected={@submit_form["platform"] not in ["macos", "windows", "linux"]}
                    >
                      Other / Web
                    </option>
                  </select>
                </div>
              </div>

              <div class="status-feedback__field">
                <label for="feedback-version">Cloak version (optional)</label>
                <input
                  id="feedback-version"
                  type="text"
                  name="app_version"
                  maxlength="64"
                  value={@submit_form["app_version"]}
                  placeholder="e.g. 0.11.2-1398"
                />
              </div>

              <div class="status-feedback__field">
                <label for="feedback-message">Details</label>
                <textarea
                  id="feedback-message"
                  name="message"
                  required
                  maxlength="4000"
                  placeholder="Share what worked, what felt rough, or exact steps to reproduce an issue..."
                >{@submit_form["message"]}</textarea>
              </div>

              <button type="submit" class="status-feedback__submit">Send feedback</button>
            </form>
          </section>

          <section class="status-feedback__card" aria-label="Check feedback receipt status">
            <details
              class="status-feedback__details"
              open={not is_nil(@receipt_result) or not is_nil(@receipt_error)}
            >
              <summary>
                <span>Check a feedback receipt</span>
                <Regent.Icons.icon name="chevron-down" />
              </summary>

              <div class="status-feedback__details-body">
                <p class="status-feedback__card-intro">
                  Enter the receipt ID and one-time status token from your Cloak app or web submission.
                </p>

                <div
                  :if={@receipt_result}
                  class="status-feedback__notice status-feedback__notice--ok"
                  role="status"
                >
                  <strong>{receipt_status_heading(@receipt_result.status)}</strong>
                  <span :if={@receipt_result.acknowledged_at}>
                    Acknowledged {format_checked_at(@receipt_result.acknowledged_at)}
                  </span>
                  <span :if={@receipt_result.acknowledgment_note}>
                    “{@receipt_result.acknowledgment_note}”
                  </span>
                  <a
                    :if={@receipt_result.patchbay_thread_url}
                    class="status-feedback__ext-link"
                    href={@receipt_result.patchbay_thread_url}
                  >
                    <span>View published Cloak thread</span>
                    <Regent.Icons.icon name="arrow-right" />
                  </a>
                </div>

                <div
                  :if={@receipt_error}
                  class="status-feedback__notice status-feedback__notice--error"
                  role="alert"
                >
                  {@receipt_error}
                </div>

                <form class="status-feedback__form" action="/status/feedback/check" method="post">
                  <input type="hidden" name="_csrf_token" value={@csrf_token} />
                  <div class="status-feedback__field">
                    <label for="receipt-id">Receipt ID</label>
                    <input
                      id="receipt-id"
                      type="text"
                      name="receipt_id"
                      required
                      maxlength="32"
                      value={@receipt_form["receipt_id"]}
                      placeholder="fb_0123456789abcdef"
                    />
                  </div>
                  <div class="status-feedback__field">
                    <label for="receipt-token">Status token</label>
                    <input
                      id="receipt-token"
                      type="text"
                      name="status_token"
                      required
                      maxlength="128"
                      value={@receipt_form["status_token"]}
                      placeholder="Paste status token"
                    />
                  </div>
                  <button
                    type="submit"
                    class="status-feedback__submit status-feedback__submit--secondary"
                  >
                    Check status
                  </button>
                </form>
              </div>
            </details>
          </section>
        </aside>
      </div>
    </main>
    """
  end

  attr :active_tab, :string, required: true
  attr :fallback_url, :string, required: true
  attr :json_url, :string, required: true
  attr :route_commit, :map, default: nil
  attr :sentinel_route_commit, :map, default: nil
  attr :feedback_count, :integer, default: nil

  defp status_header(assigns) do
    ~H"""
    <header class="status-page__header">
      <div class="status-page__header-line">
        <nav aria-label="Breadcrumb">
          <ol class="status-page__crumbs">
            <li><a href="/about">Company</a></li>
            <li :if={@active_tab == "status"}>
              <Regent.Icons.icon name="chevron-right" />
              <span aria-current="page">System Status</span>
            </li>
            <li :if={@active_tab == "feedback"}>
              <Regent.Icons.icon name="chevron-right" />
              <a href="/status">System Status</a>
            </li>
            <li :if={@active_tab == "feedback"}>
              <Regent.Icons.icon name="chevron-right" />
              <span aria-current="page">Cloak Feedback</span>
            </li>
          </ol>
        </nav>

        <div class="status-page__actions">
          <a
            class="status-page__mirror"
            href={@fallback_url}
            target="_blank"
            rel="noopener noreferrer"
          >
            <Regent.Icons.icon name="globe" />
            <span>sentinel.<wbr />regents.sh</span>
          </a>
          <a
            class="status-page__mirror status-page__mirror--mono"
            href={@json_url}
            target="_blank"
            rel="noopener noreferrer"
          >
            <span>JSON API</span>
          </a>
        </div>
      </div>

      <h1 id="status-title">
        {if @active_tab == "feedback", do: "Cloak Feedback", else: "System Status"}
      </h1>
      <p :if={@active_tab == "status"}>
        Live server telemetry, 24-hour resource and traffic graphs, releases, and scrubbed error
        visibility across Regents Labs infrastructure.
      </p>
      <p :if={@active_tab == "feedback"}>
        Public Cloak feedback board and bug-report intake. Submissions are reviewed privately in
        Sentinel with automatic secret masking before any redacted thread goes public.
      </p>

      <nav class="status-tabs" aria-label="Status views" data-status-tabs>
        <a
          class="status-tabs__tab"
          href="/status"
          aria-current={if @active_tab == "status", do: "page"}
        >
          <span>System Status</span>
        </a>
        <a
          class="status-tabs__tab"
          href="/status/feedback"
          aria-current={if @active_tab == "feedback", do: "page"}
        >
          <span>Cloak Feedback</span>
          <span
            :if={is_integer(@feedback_count) and @feedback_count > 0}
            class="status-tabs__count"
          >
            {format_whole(@feedback_count)}
          </span>
        </a>
      </nav>

      <p
        :if={@route_commit || @sentinel_route_commit}
        class="status-page__provenance"
        data-status-provenance
      >
        <span :if={@route_commit} class="status-page__provenance-item">
          Last push affecting <code>/status</code>:
          <time datetime={@route_commit.pushed_at}>
            {format_checked_at(@route_commit.pushed_at)}
          </time>
          <a
            class="status-page__commit-link"
            href={@route_commit.url}
            target="_blank"
            rel="noopener noreferrer"
          >
            {@route_commit.repo}@{@route_commit.short_sha}
          </a>
        </span>
        <span
          :if={@route_commit && @sentinel_route_commit}
          class="status-page__provenance-sep"
          aria-hidden="true"
        >
          ·
        </span>
        <span :if={@sentinel_route_commit} class="status-page__provenance-item">
          Sentinel mirror:
          <time datetime={@sentinel_route_commit.pushed_at}>
            {format_checked_at(@sentinel_route_commit.pushed_at)}
          </time>
          <a
            class="status-page__commit-link"
            href={@sentinel_route_commit.url}
            target="_blank"
            rel="noopener noreferrer"
          >
            {@sentinel_route_commit.repo}@{@sentinel_route_commit.short_sha}
          </a>
        </span>
      </p>
    </header>
    """
  end

  defp sentinel_route_commit({:ok, %{route_commit: %{} = commit}}), do: commit
  defp sentinel_route_commit(_), do: nil

  defp feedback_filter_path(scope, topic_slug, after_cursor) do
    params =
      []
      |> maybe_put_query("scope", if(scope != "newest", do: scope))
      |> maybe_put_query("topic", if(topic_slug && topic_slug != "all", do: topic_slug))
      |> maybe_put_query("after", after_cursor)

    case params do
      [] -> "/status/feedback"
      list -> "/status/feedback?" <> URI.encode_query(list)
    end
  end

  defp maybe_put_query(list, _key, nil), do: list
  defp maybe_put_query(list, _key, ""), do: list
  defp maybe_put_query(list, key, val), do: list ++ [{key, val}]

  defp format_feedback_time(%DateTime{} = dt), do: Calendar.strftime(dt, "%b %-d, %Y")
  defp format_feedback_time(_), do: ""

  defp receipt_status_heading("published"), do: "Published to Cloak board"
  defp receipt_status_heading("acknowledged"), do: "Acknowledged by Regents team"
  defp receipt_status_heading(_), do: "Received — awaiting review"
end
