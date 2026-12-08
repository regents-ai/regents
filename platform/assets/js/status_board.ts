// Progressive enhancement for /status:
// 1. Synchronized hover crosshair + live readout across CPU, Memory, Traffic/Status, and Latency charts.
// 2. 1h / 6h / 24h / 7d time-range switcher + Deploy release pin markers toggle.
// 3. HTTP Traffic view switch (By Service vs By Status Code 2xx/4xx/5xx).
// 4. 90-day Uptime Calendar service filter tabs + rich hover detail bar.
// 5. Interactive Fleet Topology dependency path highlighting.

type Point = [number, number]

interface Series {
  index: number
  key: string
  name: string
  now?: number | null
  peak?: number | null
  day?: number | null
  tone?: string
  points: Point[]
}

interface ReleasePin {
  app: string
  version: number
  unix: number
  out_at?: string | null
  status: string
  summary: string
}

interface ChartDataset {
  until: number
  cpu: Series[]
  memory: Series[]
  traffic: Series[]
  latency: Series[]
  status_codes: Series[]
  release_pins: ReleasePin[]
  ranges_7d?: {
    until: number | null
    cpu: Series[]
    memory: Series[]
    traffic: Series[]
    latency: Series[]
    status_codes: Series[]
  } | null
}

interface CalendarCell {
  date: string
  status: string
  uptime_percent: number | null
  operational_hours: number
  total_hours: number
}

interface CalendarPayload {
  daily: CalendarCell[]
  by_service: Record<string, CalendarCell[]>
}

const PLOT_H = 200
const SVG_NS = "http://www.w3.org/2000/svg"
const SERIES_VARS = [
  "var(--status-s0)",
  "var(--status-s1)",
  "var(--status-s2)",
  "var(--status-s3)",
  "var(--status-s4)",
  "var(--status-s5)",
  "var(--status-s6)",
  "var(--status-s7)",
]
const STATUS_VARS: Record<string, string> = {
  "2xx": "var(--color-success)",
  "4xx": "var(--color-warning)",
  "5xx": "var(--color-error)",
}

const RANGES: Record<string, {seconds: number; gap: number; ticks: number[]}> = {
  "1h": {seconds: 3_600, gap: 900, ticks: [60, 45, 30, 15, 0]},
  "6h": {seconds: 21_600, gap: 900, ticks: [360, 270, 180, 90, 0]},
  "24h": {seconds: 86_400, gap: 900, ticks: [1440, 1080, 720, 360, 0]},
  "7d": {seconds: 604_800, gap: 5_400, ticks: [10080, 7560, 5040, 2520, 0]},
}

function fmtUtc(unix: number, showDay: boolean): string {
  const d = new Date(unix * 1000)
  const hh = String(d.getUTCHours()).padStart(2, "0")
  const mm = String(d.getUTCMinutes()).padStart(2, "0")
  if (!showDay) return `${hh}:${mm}`
  const mon = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getUTCMonth()]
  return `${mon} ${d.getUTCDate()} ${hh}:${mm}`
}

function fmtVal(kind: string, v: number): string {
  if (kind === "cpu" || kind === "memory") return `${v >= 10 ? Math.round(v) : v.toFixed(1)}%`
  if (kind === "latency") return v >= 1000 ? `${(v / 1000).toFixed(2)}s` : `${Math.round(v)}ms`
  return v >= 10 ? `${v.toFixed(1)}/s` : v >= 0.1 ? `${v.toFixed(2)}/s` : `${v.toFixed(3)}/s`
}

function niceTrafficMax(series: Series[]): number {
  let peak = 1
  for (const s of series) {
    for (const [, v] of s.points) if (v > peak) peak = v
  }
  if (peak <= 1) return 1
  if (peak <= 2) return 2
  if (peak <= 5) return 5
  if (peak <= 10) return 10
  if (peak <= 20) return 20
  if (peak <= 50) return 50
  if (peak <= 100) return 100
  return Math.ceil(peak / 50) * 50
}

function niceLatencyMax(series: Series[]): number {
  let peak = 100
  for (const s of series) {
    for (const [, v] of s.points) if (v > peak) peak = v
  }
  if (peak <= 100) return 100
  if (peak <= 250) return 250
  if (peak <= 500) return 500
  if (peak <= 1000) return 1000
  if (peak <= 2000) return 2000
  return Math.ceil(peak / 500) * 500
}

function calcX(at: number, from: number, span: number): number {
  return Math.round(Math.min(Math.max((at - from) / span, 0), 1) * 10000) / 10
}

function calcY(v: number, maxVal: number): number {
  const c = Math.min(Math.max(v, 0), maxVal)
  return Math.round((PLOT_H - (c / maxVal) * (PLOT_H - 2) - 1) * 100) / 100
}

function buildPath(points: Point[], from: number, span: number, maxVal: number, gap: number): string {
  const runs: Point[][] = []
  let cur: Point[] = []
  for (const pt of points) {
    if (pt[0] < from - gap) continue
    if (cur.length > 0 && pt[0] - cur[cur.length - 1][0] > gap) {
      runs.push(cur)
      cur = [pt]
    } else {
      cur.push(pt)
    }
  }
  if (cur.length > 0) runs.push(cur)
  return runs
    .map((run) => {
      if (run.length === 1) return `M${calcX(run[0][0], from, span)},${calcY(run[0][1], maxVal)} h3`
      return (
        `M${calcX(run[0][0], from, span)},${calcY(run[0][1], maxVal)} ` +
        run
          .slice(1)
          .map(([t, v]) => `L${calcX(t, from, span)},${calcY(v, maxVal)}`)
          .join(" ")
      )
    })
    .join(" ")
}

function nearestPoint(points: Point[], targetUnix: number, maxDelta: number): Point | null {
  let best: Point | null = null
  let bestDist = Infinity
  for (const pt of points) {
    const dist = Math.abs(pt[0] - targetUnix)
    if (dist < bestDist) {
      bestDist = dist
      best = pt
    }
  }
  return best && bestDist <= maxDelta ? best : null
}

function elSvg(tag: string, attrs: Record<string, string | number>): SVGElement {
  const node = document.createElementNS(SVG_NS, tag)
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, String(v))
  return node
}

function installCharts(root: HTMLElement): void {
  const raw = root.dataset.chartPayload
  if (!raw) return
  let data: ChartDataset
  try {
    data = JSON.parse(raw)
  } catch {
    return
  }

  let activeRange = "24h"
  let showPins = true
  let trafficMode: "service" | "status" = "service"

  const chartEls = Array.from(root.querySelectorAll<HTMLElement>("[data-status-chart]"))
  const rangeBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-range]"))
  const pinToggle = root.querySelector<HTMLButtonElement>("[data-toggle-pins]")
  const trafficBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-traffic-mode]"))
  const crosshairStatus = root.querySelector<HTMLElement>("[data-crosshair-bar]")

  function activeSeriesFor(kind: string): {series: Series[]; until: number; from: number; span: number; gap: number} {
    const cfg = RANGES[activeRange] ?? RANGES["24h"]
    const use7d = activeRange === "7d" && data.ranges_7d && data.ranges_7d.until
    const until = (use7d ? data.ranges_7d!.until : data.until) || Math.floor(Date.now() / 1000)
    const from = until - cfg.seconds
    let src: Series[] = []
    if (kind === "cpu") src = (use7d ? data.ranges_7d!.cpu : data.cpu) || []
    else if (kind === "memory") src = (use7d ? data.ranges_7d!.memory : data.memory) || []
    else if (kind === "latency") src = (use7d ? data.ranges_7d!.latency : data.latency) || []
    else if (kind === "traffic") {
      if (trafficMode === "status") src = (use7d ? data.ranges_7d!.status_codes : data.status_codes) || []
      else src = (use7d ? data.ranges_7d!.traffic : data.traffic) || []
    }
    const filtered = src.map((s) => ({
      ...s,
      points: (s.points || []).filter(([t]) => t >= from - cfg.gap && t <= until + cfg.gap),
    }))
    return {series: filtered, until, from, span: cfg.seconds, gap: cfg.gap}
  }

  function renderAll(): void {
    const cfg = RANGES[activeRange] ?? RANGES["24h"]
    const showDay = activeRange === "7d"

    for (const card of chartEls) {
      const kind = card.dataset.statusChart ?? ""
      const svg = card.querySelector<SVGSVGElement>("svg")
      const yaxis = card.querySelector<HTMLElement>(".status-yaxis")
      const xaxis = card.querySelector<HTMLElement>(".status-xaxis")
      const legend = card.querySelector<HTMLElement>(".status-chart__legend")
      if (!svg) continue

      const {series, until, from, span, gap} = activeSeriesFor(kind)
      let maxVal = 100
      let ticks: number[] = [0, 25, 50, 75, 100]
      let unit = "%"
      if (kind === "cpu") {
        maxVal = 200
        ticks = [0, 50, 100, 150, 200]
        unit = "%"
      } else if (kind === "memory") {
        maxVal = 100
        ticks = [0, 25, 50, 75, 100]
        unit = "%"
      } else if (kind === "traffic") {
        maxVal = niceTrafficMax(series)
        ticks = [0, 0.25, 0.5, 0.75, 1].map((f) => {
          const v = f * maxVal
          return v === Math.trunc(v) ? v : Math.round(v * 100) / 100
        })
        unit = ""
      } else if (kind === "latency") {
        maxVal = niceLatencyMax(series)
        const step = Math.round(maxVal / 4)
        ticks = [0, step, step * 2, step * 3, maxVal]
        unit = "ms"
      }

      svg.replaceChildren()
      for (const tick of ticks) {
        const yPos = calcY(tick, maxVal)
        svg.appendChild(
          elSvg("line", {
            class: "status-grid-line",
            x1: 0,
            x2: 1000,
            y1: yPos,
            y2: yPos,
            "vector-effect": "non-scaling-stroke",
          }),
        )
      }

      if (kind === "cpu") {
        svg.appendChild(elSvg("line", {class: "status-mark status-mark--warning", x1: 0, x2: 1000, y1: calcY(80, 200), y2: calcY(80, 200), "vector-effect": "non-scaling-stroke"}))
        svg.appendChild(elSvg("line", {class: "status-mark status-mark--critical", x1: 0, x2: 1000, y1: calcY(100, 200), y2: calcY(100, 200), "vector-effect": "non-scaling-stroke"}))
      } else if (kind === "memory") {
        svg.appendChild(elSvg("line", {class: "status-mark status-mark--critical", x1: 0, x2: 1000, y1: calcY(90, 100), y2: calcY(90, 100), "vector-effect": "non-scaling-stroke"}))
      }

      for (const s of series) {
        const d = buildPath(s.points, from, span, maxVal, gap)
        if (!d) continue
        const stroke =
          kind === "traffic" && trafficMode === "status"
            ? STATUS_VARS[s.key] ?? SERIES_VARS[s.index % SERIES_VARS.length]
            : SERIES_VARS[s.index % SERIES_VARS.length]
        const path = elSvg("path", {
          class: "status-line",
          "data-s": s.index,
          d,
          stroke,
          "vector-effect": "non-scaling-stroke",
        })
        svg.appendChild(path)
      }

      if (showPins && data.release_pins) {
        for (const pin of data.release_pins) {
          if (pin.unix < from || pin.unix > until) continue
          const xPos = calcX(pin.unix, from, span)
          const line = elSvg("line", {
            class: "status-deploy-pin",
            x1: xPos,
            x2: xPos,
            y1: 0,
            y2: PLOT_H,
            "vector-effect": "non-scaling-stroke",
          })
          const title = document.createElementNS(SVG_NS, "title")
          title.textContent = `Deploy ${pin.app} v${pin.version} · ${fmtUtc(pin.unix, true)} UTC`
          line.appendChild(title)
          svg.appendChild(line)
        }
      }

      // Synchronized crosshair line (hidden until hover)
      const cursor = elSvg("line", {
        class: "status-crosshair",
        x1: 0,
        x2: 0,
        y1: 0,
        y2: PLOT_H,
        visibility: "hidden",
        "vector-effect": "non-scaling-stroke",
      })
      svg.appendChild(cursor)

      if (yaxis) {
        yaxis.replaceChildren()
        for (const tick of ticks) {
          const sp = document.createElement("span")
          sp.style.bottom = `${(tick / maxVal) * 100}%`
          sp.textContent = `${tick}${unit}`
          yaxis.appendChild(sp)
        }
      }

      if (xaxis) {
        xaxis.replaceChildren()
        const minsList = cfg.ticks
        const totalMin = minsList[0]
        for (const backMin of minsList) {
          const sp = document.createElement("span")
          sp.style.left = `${((totalMin - backMin) / totalMin) * 100}%`
          sp.textContent = backMin === 0 ? "now" : fmtUtc(until - backMin * 60, showDay)
          xaxis.appendChild(sp)
        }
      }

      if (legend && kind === "traffic") {
        legend.replaceChildren()
        for (const s of series) {
          const li = document.createElement("li")
          li.dataset.s = String(s.index)
          const dot = document.createElement("i")
          dot.style.background =
            trafficMode === "status"
              ? STATUS_VARS[s.key] ?? SERIES_VARS[s.index % SERIES_VARS.length]
              : SERIES_VARS[s.index % SERIES_VARS.length]
          const nm = document.createElement("span")
          nm.textContent = s.name
          const st = document.createElement("strong")
          const latest = s.now ?? (s.points.length ? s.points[s.points.length - 1][1] : 0)
          st.textContent = fmtVal("traffic", latest)
          li.append(dot, nm, st)
          legend.appendChild(li)
        }
      }
    }
  }

  function updateCrosshair(ratio: number | null): void {
    const cfg = RANGES[activeRange] ?? RANGES["24h"]
    const use7d = activeRange === "7d" && data.ranges_7d && data.ranges_7d.until
    const until = (use7d ? data.ranges_7d!.until : data.until) || Math.floor(Date.now() / 1000)
    const from = until - cfg.seconds

    if (ratio === null) {
      for (const card of chartEls) {
        card.querySelector(".status-crosshair")?.setAttribute("visibility", "hidden")
        const ro = card.querySelector<HTMLElement>("[data-chart-readout]")
        if (ro) ro.textContent = ""
      }
      if (crosshairStatus) crosshairStatus.textContent = "Hover any chart to correlate CPU, memory, traffic, latency, and deploys across the exact same minute."
      return
    }

    const clamped = Math.min(Math.max(ratio, 0), 1)
    const targetUnix = Math.round(from + clamped * cfg.seconds)
    const svgX = Math.round(clamped * 10000) / 10
    const maxDelta = Math.max(cfg.gap, Math.round(cfg.seconds / 24))

    for (const card of chartEls) {
      const kind = card.dataset.statusChart ?? ""
      const line = card.querySelector(".status-crosshair")
      if (line) {
        line.setAttribute("x1", String(svgX))
        line.setAttribute("x2", String(svgX))
        line.setAttribute("visibility", "visible")
      }
      const ro = card.querySelector<HTMLElement>("[data-chart-readout]")
      if (ro) {
        const {series} = activeSeriesFor(kind)
        const hits: {name: string; val: number}[] = []
        for (const s of series) {
          const pt = nearestPoint(s.points, targetUnix, maxDelta)
          if (pt) hits.push({name: s.name, val: pt[1]})
        }
        hits.sort((a, b) => b.val - a.val)
        ro.textContent = hits
          .slice(0, 3)
          .map((h) => `${h.name}: ${fmtVal(kind, h.val)}`)
          .join(" · ")
      }
    }

    if (crosshairStatus) {
      const nearPin = showPins
        ? (data.release_pins || []).find((p) => Math.abs(p.unix - targetUnix) <= Math.max(cfg.seconds * 0.025, 600))
        : undefined
      const stamp = `${fmtUtc(targetUnix, true)} UTC`
      crosshairStatus.textContent = nearPin
        ? `${stamp} · Deploy ${nearPin.app} v${nearPin.version} (${nearPin.summary || nearPin.status})`
        : `${stamp} · Synchronized readout across all 4 graphs`
    }
  }

  for (const card of chartEls) {
    const canvas = card.querySelector<HTMLElement>(".status-canvas")
    if (!canvas) continue
    canvas.addEventListener("pointermove", (ev) => {
      const rect = canvas.getBoundingClientRect()
      if (rect.width <= 0) return
      updateCrosshair((ev.clientX - rect.left) / rect.width)
    })
    canvas.addEventListener("pointerleave", () => updateCrosshair(null))
  }

  for (const btn of rangeBtns) {
    btn.addEventListener("click", () => {
      activeRange = btn.dataset.range ?? "24h"
      for (const b of rangeBtns) b.setAttribute("aria-pressed", String(b === btn))
      renderAll()
      updateCrosshair(null)
    })
  }

  if (pinToggle) {
    pinToggle.addEventListener("click", () => {
      showPins = !showPins
      pinToggle.setAttribute("aria-pressed", String(showPins))
      renderAll()
    })
  }

  for (const btn of trafficBtns) {
    btn.addEventListener("click", () => {
      trafficMode = btn.dataset.trafficMode === "status" ? "status" : "service"
      for (const b of trafficBtns) b.setAttribute("aria-pressed", String(b === btn))
      renderAll()
      updateCrosshair(null)
    })
  }

  renderAll()
}

function installCalendar(root: HTMLElement): void {
  const raw = root.dataset.calendarPayload
  if (!raw) return
  let payload: CalendarPayload
  try {
    payload = JSON.parse(raw)
  } catch {
    return
  }

  const grid = root.querySelector<HTMLElement>("[data-calendar-grid]")
  const readout = root.querySelector<HTMLElement>("[data-calendar-readout]")
  const tabs = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-calendar-service]"))
  if (!grid) return

  function renderCells(cells: CalendarCell[]): void {
    if (!grid) return
    grid.replaceChildren()
    for (const c of cells) {
      const span = document.createElement("span")
      span.className = `status-cal-cell status-bar--${c.status}`
      const desc =
        c.status === "no_data"
          ? `${c.date} · No data recorded`
          : `${c.date} · ${c.status[0].toUpperCase()}${c.status.slice(1)} · ${c.uptime_percent ?? 100}% (${c.operational_hours}/${c.total_hours}h)`
      span.title = desc
      span.addEventListener("pointerenter", () => {
        if (readout) readout.textContent = desc
      })
      grid.appendChild(span)
    }
  }

  for (const tab of tabs) {
    tab.addEventListener("click", () => {
      const key = tab.dataset.calendarService ?? "fleet"
      for (const t of tabs) t.setAttribute("aria-pressed", String(t === tab))
      const cells = key === "fleet" ? payload.daily : payload.by_service[key] ?? payload.daily
      renderCells(cells)
      if (readout) readout.textContent = "Hover any day for uptime breakdown"
    })
  }

  renderCells(payload.daily)
}

function installTopology(root: HTMLElement): void {
  const nodes = Array.from(root.querySelectorAll<HTMLElement>("[data-topo-node]"))
  const edges = Array.from(root.querySelectorAll<HTMLElement>("[data-topo-edge]"))
  const readout = root.querySelector<HTMLElement>("[data-topo-readout]")
  if (!nodes.length) return

  function focusNode(id: string | null): void {
    if (!id) {
      for (const n of nodes) n.classList.remove("is-active", "is-dimmed", "is-linked")
      for (const e of edges) e.classList.remove("is-active", "is-dimmed")
      if (readout) readout.textContent = "Hover or select any service node to inspect upstream and downstream dependency paths."
      return
    }

    const linked = new Set<string>([id])
    const activeLabels: string[] = []
    for (const e of edges) {
      const from = e.dataset.from ?? ""
      const to = e.dataset.to ?? ""
      if (from === id || to === id) {
        linked.add(from)
        linked.add(to)
        e.classList.add("is-active")
        e.classList.remove("is-dimmed")
        activeLabels.push(`${from} → ${to}${e.dataset.label ? ` (${e.dataset.label})` : ""}`)
      } else {
        e.classList.remove("is-active")
        e.classList.add("is-dimmed")
      }
    }

    for (const n of nodes) {
      const nid = n.dataset.topoNode ?? ""
      n.classList.toggle("is-active", nid === id)
      n.classList.toggle("is-linked", nid !== id && linked.has(nid))
      n.classList.toggle("is-dimmed", !linked.has(nid))
    }

    if (readout) {
      const target = nodes.find((n) => n.dataset.topoNode === id)
      const name = target?.dataset.topoLabel ?? id
      readout.textContent = activeLabels.length
        ? `${name} paths: ${activeLabels.join(" · ")}`
        : name
    }
  }

  for (const n of nodes) {
    const id = n.dataset.topoNode ?? ""
    n.addEventListener("pointerenter", () => focusNode(id))
    n.addEventListener("focus", () => focusNode(id))
  }
  root.addEventListener("pointerleave", () => focusNode(null))
}

export function installStatusBoard(): void {
  const page = document.getElementById("system-status")
  if (!page) return

  const chartsRoot = page.querySelector<HTMLElement>("[data-chart-payload]")
  if (chartsRoot) installCharts(chartsRoot)

  const calRoot = page.querySelector<HTMLElement>("[data-calendar-payload]")
  if (calRoot) installCalendar(calRoot)

  const topoRoot = page.querySelector<HTMLElement>("[data-topology-root]")
  if (topoRoot) installTopology(topoRoot)
}
