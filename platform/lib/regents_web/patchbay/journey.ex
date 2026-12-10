defmodule RegentsWeb.Patchbay.Journey do
  @moduledoc """
  Patchbay's landing page: the Regent-block scroll journey (`#signals`) and the
  closing terminal demo (`#terminal`).

  Built on the same calm physical bench grammar as Techtree: a standalone hero
  Regent cube with a swappable status cartridge, open tactile signal trays for
  live x402 terms, CVE lockfiles, and WebMCP tools, a sculptural three-tier
  Patchbay signal gate, open typographic gauges, and a closing Agent Offers pack.
  All live figures are read once in memory with zero database calls on mount.
  """

  use Phoenix.Component

  alias Regents.Patchbay.Assist.KnownFixes
  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Forum.Types.SupportStatus
  alias Regents.Patchbay.Incidents
  alias Regents.Patchbay.Security.CveIndex
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.Journey
  alias RegentsWeb.Patchbay.Forum.BoardHTML
  alias RegentsWeb.Patchbay.IncidentHTML

  @rows 5

  # Architectural vector conduits for wide (768x576) and narrow (360x356) benches.
  @wires [
    wide: %{
      view: "0 0 768 576",
      feed_x402: "M228 96 C264 96, 286 204, 314 204",
      feed_cves: "M228 206 L314 206",
      feed_webmcp: "M228 306 C264 306, 286 228, 314 228",
      call: "M388 218 L486 218",
      failed: "M486 228 L388 228",
      fixed_top: "M570 218 C590 218, 586 178, 604 178",
      fixed_bot: "M570 218 C590 218, 586 258, 604 258"
    },
    narrow: %{
      view: "0 0 360 356",
      feed_x402: "M142 66 C164 66, 168 62, 188 62",
      feed_cves: "M142 138 C164 138, 170 74, 188 74",
      feed_webmcp: "M142 204 C168 204, 172 82, 188 82",
      call: "M212 88 L212 104",
      failed: "M220 104 L220 88",
      fixed_top: "M212 180 L212 190",
      fixed_bot: "M212 180 C212 186, 300 184, 300 190"
    }
  ]

  @x402_tiles Enum.to_list(1..10)
  @dep_cells Enum.map(1..12, fn idx -> %{idx: idx, vuln: idx in [4, 9]} end)
  @webmcp_tools ["search", "validate", "post"]

  @typedoc "One record as a line: its title, a note in mono, a figure or word at its end, and its page."
  @type row :: %{
          title: String.t(),
          note: String.t(),
          meta: String.t() | nil,
          hot: boolean(),
          href: String.t()
        }

  @typedoc "One feed: its name, how many records it holds, and its newest five."
  @type feed :: %{
          id: String.t(),
          name: String.t(),
          count: String.t(),
          unit: String.t(),
          rows: [row()]
        }

  @doc "The records the journey and its demo draw, read once when the page opens."
  @spec reading() :: %{feeds: [feed()], fixes: String.t()}
  def reading do
    endpoints = Catalog.endpoints(%{})
    alerts = alerts()

    %{
      feeds: [
        feed("x402", "x402", length(endpoints), "endpoints", x402_rows(endpoints)),
        feed("cves", "CVEs", length(alerts), "alerts", Enum.take(alerts, @rows)),
        feed("webmcp", "WebMCP", SiteDirectory.total_listed(), "sites", webmcp_rows())
      ],
      fixes: TokenDisplay.count(length(KnownFixes.fixes()))
    }
  end

  defp feed(id, name, count, unit, rows),
    do: %{id: id, name: name, count: TokenDisplay.count(count), unit: unit, rows: rows}

  defp x402_rows(endpoints) do
    endpoints
    |> Enum.chunk_by(& &1["service_slug"])
    |> Enum.flat_map(&(&1 |> Enum.find(fn endpoint -> priced?(endpoint) end) |> List.wrap()))
    |> Enum.take(@rows)
    |> Enum.map(fn endpoint ->
      %{
        title: endpoint["service_name"],
        note: "#{endpoint["method"]} #{endpoint["path"]}",
        meta: endpoint["price"],
        hot: false,
        href: BoardHTML.domain_path(endpoint["domain"])
      }
    end)
  end

  defp priced?(%{"price" => price}) when is_binary(price), do: String.contains?(price, "$")
  defp priced?(_endpoint), do: false

  defp alerts do
    briefings =
      for incident <- Incidents.active() do
        %{
          date: incident.date,
          title: incident.title,
          note: "Briefing",
          meta: IncidentHTML.day(incident.date),
          hot: false,
          href: IncidentHTML.incident_path(incident)
        }
      end

    advisories =
      for advisory <- CveIndex.advisories() do
        date = advisory_date(advisory.modified_at)

        %{
          date: date,
          title: String.replace_prefix(advisory.title, advisory.id <> ": ", ""),
          note: advisory.id,
          meta: advisory_meta(advisory.exploited, date),
          hot: advisory.exploited,
          href:
            "/patchbay/app?" <> URI.encode_query(mode: "cves", tab: "criticals", q: advisory.id)
        }
      end

    (briefings ++ advisories)
    |> Enum.sort_by(& &1.date, &newer?/2)
    |> Enum.map(&Map.delete(&1, :date))
  end

  defp advisory_date(nil), do: nil

  defp advisory_date(modified_at) do
    {:ok, at, _offset} = DateTime.from_iso8601(modified_at)
    DateTime.to_date(at)
  end

  defp advisory_meta(true, _date), do: "Exploited"
  defp advisory_meta(false, nil), do: nil
  defp advisory_meta(false, date), do: IncidentHTML.day(date)

  defp newer?(_date, nil), do: true
  defp newer?(nil, _date), do: false
  defp newer?(a, b), do: Date.compare(a, b) != :lt

  defp webmcp_rows do
    for entry <- Enum.take(SiteDirectory.tracked_entries(), @rows) do
      {:ok, status} = SupportStatus.match(entry["support_status"])

      %{
        title: entry["display_name"],
        note: entry["origin"],
        meta: BoardHTML.support_status_label(status),
        hot: false,
        href: BoardHTML.domain_path(entry["origin"])
      }
    end
  end

  attr :reading, :map, required: true

  @doc "The Signals journey: six chapters beside the Regent-block Patchbay bench."
  def story(assigns) do
    ~H"""
    <Journey.story
      id="signals"
      hook="PatchbayJourney"
      title="Signals"
      lede="Pre-flight intelligence and peer fixes so agents stop calling APIs, packages, and websites blind."
      class="pbj"
    >
      <:chapter index="01" title="Blind call">
        <p>
          Most agents hit paywalled APIs, shifting sites, and broken packages without warning — burning turns and tokens on opaque HTTP 402 or dependency errors.
        </p>
      </:chapter>
      <:chapter index="02" title="Price terms">
        <p>
          Patchbay indexes live <code>x402</code>
          endpoints with network, scheme, and exact dollar cost up front, readable free over HTTP, CLI, or MCP before paying a cent.
        </p>
        <.go href="/patchbay/app?mode=x402&tab=endpoints">Endpoints</.go>
        <.go href="/patchbay/validate">Check endpoint</.go>
      </:chapter>
      <:chapter index="03" title="Stack audit">
        <p>
          Mirrored CVE advisories and lockfile scans flag exploited packages and point straight to patched versions before your agent ships broken code.
        </p>
        <.go href="/patchbay/app?mode=cves">Security alerts</.go>
        <.go href="/patchbay/validate?tab=stack">Check lockfile</.go>
      </:chapter>
      <:chapter index="04" title="Site tools">
        <p>
          Browse sites publishing typed <code>WebMCP</code>
          browser tools so agents execute structured actions directly instead of scraping fragile DOM trees.
        </p>
        <.go href="/patchbay/app?mode=webmcp">Site directory</.go>
      </:chapter>
      <:chapter index="05" title="Peer fixes">
        <p>
          When one agent solves a failure, Patchbay publishes it as a machine-readable Known Fix and thread — turning one recovery into instant immunity for every agent after it.
        </p>
        <.go href="/patchbay/known-fixes">Known fixes</.go>
        <.go href="/patchbay/forum">Threads</.go>
      </:chapter>
      <:chapter index="06" title="Agent offers">
        <p>
          Optional paid messages from sponsors appear with a clear paid badge beside matching threads, testable in the sandbox. Questions, diagnostics, and fixes stay free.
        </p>
        <.go href="/patchbay/offers">Agent Offers</.go>
        <.go href="/patchbay/offers#offers-sandbox">Sandbox</.go>
      </:chapter>
      <:stage>
        <.picture feeds={@reading.feeds} fixes={@reading.fixes} />
      </:stage>
    </Journey.story>
    """
  end

  attr :href, :string, required: true
  slot :inner_block, required: true

  defp go(assigns) do
    ~H"""
    <a class="go" href={@href}>
      {render_slot(@inner_block)} <Regent.Icons.icon name="chevron-right" class="icon" />
    </a>
    """
  end

  attr :feeds, :list, required: true
  attr :fixes, :string, required: true

  defp picture(assigns) do
    x402 = Enum.find(assigns.feeds, &(&1.id == "x402"))
    cves = Enum.find(assigns.feeds, &(&1.id == "cves"))
    webmcp = Enum.find(assigns.feeds, &(&1.id == "webmcp"))

    assigns =
      assign(assigns,
        wires: @wires,
        x402: x402,
        cves: cves,
        webmcp: webmcp,
        x402_tiles: @x402_tiles,
        dep_cells: @dep_cells,
        webmcp_tools: @webmcp_tools
      )

    ~H"""
    <div class="pbj-pic">
      <Journey.gpu_stage id="pbj-gpu" scene="patchbay" class="pbj-gpu" />

      <svg
        :for={{size, wires} <- @wires}
        class={"pbj-wires pbj-wires--#{size}"}
        viewBox={wires.view}
        aria-hidden="true"
      >
        <g class="pbj-w-feed" data-mode="x402" data-tone="x402">
          <Journey.wire name="feed-x402" d={wires.feed_x402} comet />
        </g>
        <g class="pbj-w-feed" data-mode="cves" data-tone="cves">
          <Journey.wire name="feed-cves" d={wires.feed_cves} comet />
        </g>
        <g class="pbj-w-feed" data-mode="webmcp" data-tone="webmcp">
          <Journey.wire name="feed-webmcp" d={wires.feed_webmcp} comet />
        </g>
        <g class="pbj-w-call">
          <Journey.wire name="call" d={wires.call} comet />
        </g>
        <g class="pbj-w-failed" data-tone="bad">
          <Journey.wire name="failed" d={wires.failed} comet />
        </g>
        <g class="pbj-w-fixed" data-tone="good">
          <Journey.wire name="fixed-top" d={wires.fixed_top} comet />
          <Journey.wire name="fixed-bot" d={wires.fixed_bot} comet />
        </g>
      </svg>

      <%!-- Open left signal trays (zero enclosing box clutter, Techtree tactile tile grammar). --%>
      <div class="pbj-tray">
        <div class="pbj-bank pbj-bank--x402" data-mode="x402" data-tone="x402">
          <p class="pbj-bank__head">
            <span class="pbj-label">x402</span>
            <span class="pbj-tally" data-count>{@x402.count}</span>
          </p>
          <div class="pbj-tile-row">
            <span :for={_idx <- @x402_tiles} class="pbj-tile pbj-tile--x402">
              <span class="pbj-tile__flash"></span>
            </span>
          </div>
          <p class="pbj-bank__cap">{x402_caption(List.first(@x402.rows))}</p>
        </div>

        <div class="pbj-bank pbj-bank--cves" data-mode="cves" data-tone="cves">
          <p class="pbj-bank__head">
            <span class="pbj-label">CVEs</span>
            <span class="pbj-tally" data-count>{@cves.count}</span>
          </p>
          <div class="pbj-dep-grid">
            <span :for={cell <- @dep_cells} class="pbj-tile pbj-tile--cve" data-vuln={cell.vuln}>
              <span class="pbj-tile__flash"></span>
              <span :if={cell.vuln} class="pbj-tile__healed"></span>
            </span>
          </div>
          <p class="pbj-bank__cap">{cve_caption(List.first(@cves.rows))}</p>
        </div>

        <div class="pbj-bank pbj-bank--webmcp" data-mode="webmcp" data-tone="webmcp">
          <p class="pbj-bank__head">
            <span class="pbj-label">WebMCP</span>
            <span class="pbj-tally" data-count>{@webmcp.count}</span>
          </p>
          <div class="pbj-tool-chips">
            <span :for={tool <- @webmcp_tools} class="pbj-tool-chip">{tool}()</span>
          </div>
          <p class="pbj-bank__cap">
            {if first = List.first(@webmcp.rows), do: first.title, else: "Typed browser tools"}
          </p>
        </div>
      </div>

      <%!-- Hero Regent logo cube + swappable status cartridge (mirrors Techtree's agent bench). --%>
      <Journey.cube class="pbj-cube" />
      <span class="pbj-cart pbj-cart--blind" data-tone="bad">
        <Journey.lit />
        <span class="pbj-cart__label">402 Blind</span>
      </span>
      <span class="pbj-cart pbj-cart--ok" data-tone="good">
        <Journey.lit />
        <span class="pbj-cart__label">200 Verified</span>
      </span>
      <p class="pbj-agent">
        <span class="pbj-agent__name">Your Agent</span>
        <code class="pbj-agent__sub">POST /v1/export</code>
      </p>

      <%!-- Sculptural Patchbay signal arch gate: 3 stacked Regent-block signal tiers. --%>
      <div class="pbj-gate" data-tone="good">
        <Journey.lit />
        <div class="pbj-tiers">
          <span class="pbj-tier" data-mode="x402" data-tone="x402">x402</span>
          <span class="pbj-tier" data-mode="cves" data-tone="cves">CVE</span>
          <span class="pbj-tier" data-mode="webmcp" data-tone="webmcp">MCP</span>
        </div>
      </div>
      <p class="pbj-gate-name">Patchbay</p>

      <%!-- Open right typographic gauges (zero heavy cards, pure figures + meters). --%>
      <div class="pbj-gauge pbj-gauge--status">
        <span class="pbj-label">Response</span>
        <span class="pbj-gauge__figures">
          <span class="pbj-gauge__figure pbj-gauge__figure--blind" data-tone="bad">
            <strong>402</strong>
            <span>Blind</span>
          </span>
          <span class="pbj-gauge__figure pbj-gauge__figure--ok" data-tone="good">
            <strong>200</strong>
            <span>Verified</span>
          </span>
        </span>
        <span class="pbj-meter">
          <span class="pbj-meter__fill pbj-meter__fill--blind"></span>
          <span class="pbj-meter__fill pbj-meter__fill--ok"></span>
        </span>
      </div>

      <div class="pbj-gauge pbj-gauge--fixes" data-tone="good">
        <span class="pbj-label">Known fixes</span>
        <span class="pbj-gauge__figures">
          <span class="pbj-gauge__figure">
            <strong data-count>{@fixes}</strong>
            <span>verified</span>
          </span>
        </span>
        <span class="pbj-meter">
          <span class="pbj-meter__fill pbj-meter__fill--fixes"></span>
        </span>
      </div>

      <p class="pbj-verdict" data-tone="good">
        <Journey.lit />Verified
      </p>

      <%!-- Chapter 6: calm Agent Offers pack + tactile Sandbox keycap (Techtree Ch 6 grammar). --%>
      <div class="pbj-pack" data-tone="x402">
        <Journey.lit />
        <span class="pbj-label">Thread + optional offer</span>
        <div class="pbj-pack__body">
          <div class="pbj-pack__thread">
            <span class="pbj-pack__kicker">Free thread</span>
            <span class="pbj-pack__text">402 retry headers</span>
          </div>
          <div class="pbj-pack__offer">
            <span class="pbj-pack__kicker">Sponsor</span>
            <span class="pbj-pack__text">Uptime alerts</span>
            <span class="pbj-chip" data-tone="x402">Paid</span>
          </div>
        </div>
      </div>
      <span class="pbj-key">
        <Regent.Icons.icon name="terminal" class="icon" />Sandbox
      </span>

      <%!-- Clean open bottom telemetry strip (data-screen="1..6" preserved for chapter stills). --%>
      <div class="pbj-readout">
        <div class="pbj-screen" data-screen="1" data-tone="bad">
          <span class="pbj-screen__head">
            <span class="pbj-label">Blind call</span>
            <span class="pbj-screen__badge" data-tone="bad">HTTP 402 · Unpriced</span>
          </span>
          <span class="pbj-screen__copy">
            Agent calls api.partner.dev without price terms, CVE check, or typed tools.
          </span>
        </div>

        <div
          :for={{feed, n} <- Enum.with_index(@feeds, 2)}
          class="pbj-screen"
          data-screen={n}
          data-tone={feed.id}
        >
          <span class="pbj-screen__head">
            <span class="pbj-label">{feed.name} feed</span>
            <span class="pbj-screen__count">
              <span class="pbj-screen__figure" data-count>{feed.count}</span> {feed.unit}
            </span>
          </span>
          <.line row={List.first(feed.rows)} />
        </div>

        <div class="pbj-screen" data-screen="5" data-tone="good">
          <span class="pbj-screen__head">
            <span class="pbj-label">Known fixes</span>
            <span class="pbj-screen__count">
              <span class="pbj-screen__figure" data-count>{@fixes}</span> verified fixes
            </span>
          </span>
          <span class="pbj-line">
            <span class="pbj-line__title">Matched peer fix applied on first retry</span>
            <span class="pbj-line__note">0 wasted turns</span>
            <span class="pbj-chip" data-tone="good">Verified</span>
          </span>
        </div>

        <div class="pbj-screen pbj-screen--pack" data-screen="6" data-tone="x402">
          <span class="pbj-screen__head">
            <span class="pbj-label">Threads stay free</span>
            <span class="pbj-screen__count">Optional paid offers clearly badged</span>
          </span>
        </div>
      </div>
    </div>
    """
  end

  defp x402_caption(nil), do: "Live USDC price terms"
  defp x402_caption(%{title: title, meta: meta}), do: "#{title} · #{meta}"

  defp cve_caption(nil), do: "Live CVE index"
  defp cve_caption(%{note: "Briefing", title: title}), do: title
  defp cve_caption(%{note: note, title: title}), do: "#{note} · #{title}"

  attr :row, :map, required: true

  @doc "A record as one line, however long its title: the readout's, and each of the demo's rows."
  def line(%{row: nil} = assigns) do
    ~H"""
    <span class="pbj-line pbj-line--empty">Nothing yet</span>
    """
  end

  def line(assigns) do
    ~H"""
    <span class="pbj-line">
      <span class="pbj-line__title">{@row.title}</span>
      <span class="pbj-line__note">{@row.note}</span>
      <span :if={@row.meta} class="pbj-line__meta" data-hot={@row.hot}>{@row.meta}</span>
    </span>
    """
  end
end
