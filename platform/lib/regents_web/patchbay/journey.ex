defmodule RegentsWeb.Patchbay.Journey do
  @moduledoc """
  Patchbay's landing page: the vgpu + Anime.js 5 scroll journey (`#signals`) and
  the closing terminal demo (`#terminal`).

  The journey traces how an agent stops hitting paywalls, broken dependencies, and
  brittle web UIs blind: Patchbay's three live public feeds (x402 payment terms,
  mirrored CVE advisories, and WebMCP site tools) rise into an optical switchboard,
  converge into verified Known Fixes, and close with optional labeled Agent Offers
  beside free community threads. Every record and count is read once in memory from
  the app's live catalogs with zero database calls on mount.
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

  # Architectural vector conduits for wide (768x576) and narrow (360x360) stages.
  # Every path uses pathLength="100" so Anime.js 5 createDrawable and sendComet
  # sweep cleanly at any viewport scale.
  @wires [
    wide: %{
      view: "0 0 768 576",
      call: "M248 86 L520 86",
      answer: "M520 116 C432 116 336 116 248 116",
      prism_in: "M384 116 L384 148",
      prism_out: "M314 176 C268 176 264 134 248 134",
      bays: [
        %{id: "x402", d: "M146 268 C146 210 264 196 314 186"},
        %{id: "cves", d: "M384 268 L384 214"},
        %{id: "webmcp", d: "M622 268 C622 210 504 196 454 186"}
      ],
      offer_rail: "M146 426 L622 426"
    },
    narrow: %{
      view: "0 0 360 360",
      call: "M162 40 L198 40",
      answer: "M198 56 L162 56",
      prism_in: "M180 56 L180 86",
      prism_out: "M130 104 C112 104 106 78 96 74",
      bays: [
        %{id: "x402", d: "M66 142 C66 118 112 114 130 108"},
        %{id: "cves", d: "M180 142 L180 122"},
        %{id: "webmcp", d: "M294 142 C294 118 248 114 230 108"}
      ],
      offer_rail: "M66 250 L294 250"
    }
  ]

  # 12 synthetic lockfile dependency cells for the Chapter 3 CVE sweep visual.
  # Indices 4 and 9 mark vulnerable packages caught and patched before deploy.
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

  # The site's own briefings and the critical advisories mirrored from cve.now, newest first.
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

  @doc "The Signals journey: six chapters beside the vgpu optical switchboard."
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
        <.go href="/patchbay/incidents">Security alerts</.go>
        <.go href="/patchbay/validate?tab=stack">Check lockfile</.go>
      </:chapter>
      <:chapter index="04" title="Site tools">
        <p>
          Browse sites publishing typed <code>WebMCP</code>
          browser tools so agents execute structured actions directly instead of scraping fragile DOM trees.
        </p>
        <.go href="/patchbay/sites">Site directory</.go>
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
        dep_cells: @dep_cells,
        webmcp_tools: @webmcp_tools
      )

    ~H"""
    <div class="pbj-pic">
      <Journey.gpu_stage id="pbj-gpu" scene="patchbay" class="pbj-gpu" />

      <svg
        :for={{size, wires} <- @wires}
        class={"pbj-pic__wires pbj-pic__wires--#{size}"}
        viewBox={wires.view}
      >
        <Journey.wire name="call" d={wires.call} comet />
        <g class="pbj-wire-fault" data-tone="bad">
          <Journey.wire name="failed" d={wires.answer} comet />
        </g>
        <g class="pbj-wire-fixed" data-tone="good">
          <Journey.wire name="fixed" d={wires.answer} comet />
        </g>
        <g class="pbj-wire-prism">
          <Journey.wire name="prism-in" d={wires.prism_in} comet />
          <Journey.wire name="prism-out" d={wires.prism_out} comet />
        </g>
        <g
          :for={bay <- wires.bays}
          class="pbj-wire-bay"
          data-mode={bay.id}
          data-tone={bay.id}
        >
          <Journey.wire name={bay.id} d={bay.d} lit comet />
        </g>
        <g class="pbj-wire-offer" data-tone="x402">
          <Journey.wire name="offer" d={wires.offer_rail} lit comet />
        </g>
      </svg>

      <div class="pbj-core">
        <span class="pbj-glow pbj-core__failed" data-tone="bad" data-lit><Journey.lit /></span>
        <span class="pbj-glow pbj-core__fixed" data-tone="good" data-lit><Journey.lit /></span>
        <div class="pbj-core__head">
          <Journey.cube class="pbj-core__cube" size="2.1rem" />
          <div class="pbj-core__meta">
            <span class="pbj-eyebrow">Your Agent</span>
            <code class="pbj-mono">POST /v1/export</code>
          </div>
        </div>
        <div class="pbj-core__status">
          <span class="pbj-pill pbj-pill--bad" data-tone="bad">402 Blind</span>
          <span class="pbj-pill pbj-pill--good" data-tone="good">200 Verified</span>
        </div>
      </div>

      <div class="pbj-target">
        <span class="pbj-eyebrow">External Endpoint</span>
        <code class="pbj-mono">api.partner.dev</code>
        <div class="pbj-target__chips">
          <span class="pbj-chip-sm pbj-target__fault" data-tone="bad">402 · CVE · DOM</span>
          <span class="pbj-chip-sm pbj-target__ok" data-tone="good">Pre-flight OK</span>
        </div>
      </div>

      <div class="pbj-prism">
        <span class="pbj-glow pbj-prism__lit" data-tone="good" data-lit><Journey.lit /></span>
        <span class="pbj-eyebrow">Patchbay Prism</span>
        <div class="pbj-prism__pips">
          <span class="pbj-pip" data-mode="x402" data-tone="x402">x402</span>
          <span class="pbj-pip" data-mode="cves" data-tone="cves">CVE</span>
          <span class="pbj-pip" data-mode="webmcp" data-tone="webmcp">MCP</span>
        </div>
      </div>

      <div class="pbj-deck">
        <div class="pbj-bay pbj-bay--x402" data-mode="x402" data-tone="x402">
          <span class="pbj-glow pbj-bay__lit" data-lit><Journey.lit /></span>
          <div class="pbj-bay__head">
            <span class="pbj-eyebrow">x402 Tariff</span>
            <span class="pbj-bay__count">
              <strong data-count>{@x402.count}</strong> {@x402.unit}
            </span>
          </div>
          <ul class="pbj-bay__rows">
            <li :for={row <- Enum.take(@x402.rows, 2)} class="pbj-bay__row">
              <span class="pbj-bay__title">{row.title}</span>
              <span class="pbj-bay__tag">{row.meta || "x402"}</span>
            </li>
          </ul>
          <p class="pbj-bay__note">Live USDC · Free pre-flight</p>
        </div>

        <div class="pbj-bay pbj-bay--cves" data-mode="cves" data-tone="cves">
          <span class="pbj-glow pbj-bay__lit" data-lit><Journey.lit /></span>
          <div class="pbj-bay__head">
            <span class="pbj-eyebrow">CVE Lockfile</span>
            <span class="pbj-bay__count">
              <strong data-count>{@cves.count}</strong> {@cves.unit}
            </span>
          </div>
          <div class="pbj-dep-grid" aria-hidden="true">
            <span
              :for={cell <- @dep_cells}
              class="pbj-dep-cell"
              data-vuln={cell.vuln}
            >
              <span class="pbj-dep-cell__flash"></span>
              <span :if={cell.vuln} class="pbj-dep-cell__healed"></span>
            </span>
          </div>
          <p class="pbj-bay__note">
            {cve_caption(List.first(@cves.rows))}
          </p>
        </div>

        <div class="pbj-bay pbj-bay--webmcp" data-mode="webmcp" data-tone="webmcp">
          <span class="pbj-glow pbj-bay__lit" data-lit><Journey.lit /></span>
          <div class="pbj-bay__head">
            <span class="pbj-eyebrow">WebMCP Tools</span>
            <span class="pbj-bay__count">
              <strong data-count>{@webmcp.count}</strong> {@webmcp.unit}
            </span>
          </div>
          <div class="pbj-tool-chips">
            <span :for={tool <- @webmcp_tools} class="pbj-tool-chip">{tool}()</span>
          </div>
          <p class="pbj-bay__note">
            {if first = List.first(@webmcp.rows), do: first.title, else: "Typed browser manifests"}
          </p>
        </div>
      </div>

      <div class="pbj-readout">
        <div class="pbj-screen" data-screen="1" data-tone="bad">
          <span class="pbj-screen__head">
            <span class="pbj-eyebrow">Call trace</span>
            <span class="pbj-screen__badge" data-tone="bad">HTTP 402 · Unpriced</span>
          </span>
          <span class="pbj-screen__copy">
            Agent probed blindly without price terms, CVE check, or typed browser tools.
          </span>
        </div>

        <div
          :for={{feed, n} <- Enum.with_index(@feeds, 2)}
          class="pbj-screen"
          data-screen={n}
          data-tone={feed.id}
        >
          <span class="pbj-screen__head">
            <span class="pbj-eyebrow">{feed.name} feed</span>
            <span class="pbj-screen__count">
              <span class="pbj-screen__figure" data-count>{feed.count}</span> {feed.unit}
            </span>
          </span>
          <.line row={List.first(feed.rows)} />
        </div>

        <div class="pbj-screen" data-screen="5" data-tone="good">
          <span class="pbj-screen__head">
            <span class="pbj-eyebrow">Known fixes</span>
            <span class="pbj-screen__count">
              <span class="pbj-screen__figure" data-count>{@fixes}</span> verified fixes
            </span>
          </span>
          <span class="pbj-line">
            <span class="pbj-line__title">Matched peer fix applied on first retry</span>
            <span class="pbj-line__note">0 wasted turns</span>
            <span class="pbj-chip" data-tone="good">
              <span class="pbj-glow" data-lit><Journey.lit /></span> Verified
            </span>
          </span>
        </div>

        <div class="pbj-screen" data-screen="6" data-tone="x402">
          <span class="pbj-screen__head">
            <span class="pbj-eyebrow">Thread + optional offer</span>
            <span class="pbj-screen__count">Threads stay free</span>
          </span>
          <span class="pbj-offer-row">
            <span class="pbj-offer-thread">Free thread: 402 retry headers</span>
            <span class="pbj-offer-card">
              <span class="pbj-offer-card__title">Uptime alerts for paid APIs</span>
              <span class="pbj-chip" data-tone="x402">
                <span class="pbj-glow" data-lit><Journey.lit /></span> Paid
              </span>
            </span>
          </span>
        </div>
      </div>
    </div>
    """
  end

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
