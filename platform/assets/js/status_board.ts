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

interface NorthStarSeries {
  index: number
  key: string
  label: string
  role: "bar" | "line"
  values: number[]
  total_30d: number
  total_90d: number
  total_all_time: number
}

interface NorthStarProduct {
  id: string
  name: string
  url: string | null
  north_star: string
  series: NorthStarSeries[]
}

interface NorthStarPayload {
  generated_at: string | null
  window_days: number
  days: string[]
  products: NorthStarProduct[]
}

const PLOT_H = 200
const NS_PLOT_H = 150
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
      pinnedRatio = null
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

  let pinnedRatio: number | null = null

  for (const card of chartEls) {
    const canvas = card.querySelector<HTMLElement>(".status-canvas")
    if (!canvas) continue
    canvas.addEventListener("pointermove", (ev) => {
      if (ev.pointerType === "touch") return
      const rect = canvas.getBoundingClientRect()
      if (rect.width <= 0) return
      pinnedRatio = null
      updateCrosshair((ev.clientX - rect.left) / rect.width)
    })
    canvas.addEventListener("pointerdown", (ev) => {
      if (ev.pointerType === "mouse") return
      const rect = canvas.getBoundingClientRect()
      if (rect.width <= 0) return
      const ratio = Math.min(Math.max((ev.clientX - rect.left) / rect.width, 0), 1)
      if (pinnedRatio !== null && Math.abs(pinnedRatio - ratio) < 0.04) {
        updateCrosshair(null)
      } else {
        pinnedRatio = ratio
        updateCrosshair(ratio)
      }
    })
    canvas.addEventListener("pointerleave", () => {
      if (pinnedRatio === null) updateCrosshair(null)
    })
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
      updateCrosshair(null)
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
      span.addEventListener("click", () => {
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

function fmtWhole(n: number): string {
  return Math.round(n).toLocaleString("en-US")
}

function fmtCompact(n: number): string {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`
  if (n >= 1_000) return n % 1_000 === 0 ? `${Math.round(n / 1_000)}k` : `${(n / 1_000).toFixed(1)}k`
  return String(Math.round(n))
}

function fmtShortDate(iso: string): string {
  const parts = iso.split("-")
  if (parts.length !== 3) return iso
  const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  const m = Number(parts[1]) - 1
  const d = Number(parts[2])
  return `${months[m] ?? parts[1]} ${d}`
}

function niceNorthStarMax(peak: number): number {
  if (peak <= 4) return 4
  if (peak <= 10) return 10
  if (peak <= 20) return 20
  if (peak <= 50) return 50
  if (peak <= 100) return 100
  if (peak <= 250) return 250
  if (peak <= 500) return 500
  if (peak <= 1_000) return 1_000
  if (peak <= 2_500) return 2_500
  if (peak <= 5_000) return 5_000
  if (peak <= 10_000) return 10_000
  if (peak <= 25_000) return 25_000
  if (peak <= 50_000) return 50_000
  if (peak <= 100_000) return 100_000
  return Math.ceil(peak / 25_000) * 25_000
}

function nsY(val: number, maxVal: number): number {
  const c = Math.min(Math.max(val, 0), maxVal)
  return Math.round((NS_PLOT_H - (c / maxVal) * (NS_PLOT_H - 6) - 2) * 100) / 100
}

function installNorthStar(root: HTMLElement): void {
  const raw = root.dataset.northstarPayload
  if (!raw) return
  let payload: NorthStarPayload
  try {
    payload = JSON.parse(raw)
  } catch {
    return
  }
  if (!payload.days?.length || !payload.products?.length) return

  let windowDays: 30 | 90 = 30
  let mode: "daily" | "cumulative" = "daily"

  const windowBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-ns-window]"))
  const modeBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-ns-mode]"))
  const crosshairBar = root.querySelector<HTMLElement>("[data-ns-crosshair-bar]")
  const cardEls = Array.from(root.querySelectorAll<HTMLElement>("[data-ns-card]"))
  const byId = new Map<string, NorthStarProduct>(payload.products.map((p) => [p.id, p]))

  function slicedDays(): string[] {
    return payload.days.slice(-windowDays)
  }

  function slicedVals(s: NorthStarSeries, count: number): number[] {
    const rawSlice = s.values.slice(-count)
    if (mode === "cumulative" && s.role === "bar") {
      let running = 0
      return rawSlice.map((v) => {
        running += v
        return running
      })
    }
    return rawSlice
  }

  function renderAll(): void {
    const days = slicedDays()
    const count = Math.max(days.length, 1)
    const slot = 1000 / count
    const barW = Math.round(Math.max(slot * 0.68, 3) * 100) / 100
    const pad = (slot - barW) / 2

    for (const card of cardEls) {
      const id = card.dataset.nsCard ?? ""
      const prod = byId.get(id)
      if (!prod) continue

      const svg = card.querySelector<SVGSVGElement>("svg")
      const yaxis = card.querySelector<HTMLElement>(".status-yaxis")
      const xaxis = card.querySelector<HTMLElement>(".status-xaxis")
      const kpiEl = card.querySelector<HTMLElement>("[data-ns-kpi]")
      const kpiSubEl = card.querySelector<HTMLElement>("[data-ns-kpi-sub]")
      const lineBadgeEl = card.querySelector<HTMLElement>("[data-ns-line-badge]")
      if (!svg) continue

      const bars = prod.series.filter((s) => s.role === "bar")
      const lines = prod.series.filter((s) => s.role === "line")
      const barSlices = bars.map((s) => ({s, vals: slicedVals(s, count)}))
      const lineSlices = lines.map((s) => ({s, vals: s.values.slice(-count)}))

      let barPeak = 0
      if (mode === "daily") {
        for (let i = 0; i < count; i++) {
          let sum = 0
          for (const bs of barSlices) sum += bs.vals[i] ?? 0
          if (sum > barPeak) barPeak = sum
        }
      } else {
        for (const bs of barSlices) {
          for (const v of bs.vals) if (v > barPeak) barPeak = v
        }
      }
      const barMax = niceNorthStarMax(barPeak)
      const barTicks = [0, Math.round(barMax / 2), barMax]

      let linePeak = 0
      for (const ls of lineSlices) {
        for (const v of ls.vals) if (v > linePeak) linePeak = v
      }
      const lineMax = niceNorthStarMax(linePeak)

      svg.replaceChildren()
      for (const tick of barTicks) {
        const yPos = nsY(tick, barMax)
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

      // Hover column highlight (hidden until pointermove)
      svg.appendChild(
        elSvg("rect", {
          class: "status-ns-hover-col",
          x: 0,
          y: 0,
          width: Math.round(slot * 100) / 100,
          height: NS_PLOT_H,
          visibility: "hidden",
        }),
      )

      if (mode === "daily") {
        for (let i = 0; i < count; i++) {
          let base = 0
          const xPos = Math.round((i * slot + pad) * 100) / 100
          for (const {s, vals} of barSlices) {
            const v = vals[i] ?? 0
            if (v <= 0) continue
            const topY = nsY(base + v, barMax)
            const botY = nsY(base, barMax)
            const h = Math.round(Math.max(botY - topY, 2) * 100) / 100
            const rect = elSvg("rect", {
              class: "status-ns-bar",
              x: xPos,
              y: Math.round((botY - h) * 100) / 100,
              width: barW,
              height: h,
              rx: 1.5,
              fill: SERIES_VARS[s.index % SERIES_VARS.length],
            })
            const title = document.createElementNS(SVG_NS, "title")
            title.textContent = `${days[i]} · ${s.label}: ${fmtWhole(v)}`
            rect.appendChild(title)
            svg.appendChild(rect)
            base += v
          }
        }
      } else {
        for (const {s, vals} of barSlices) {
          if (!vals.some((v) => v > 0)) continue
          const color = SERIES_VARS[s.index % SERIES_VARS.length]
          const pts = vals.map((v, i) => [Math.round((i + 0.5) * slot * 10) / 10, nsY(v, barMax)])
          const lineD = pts.map(([px, py], i) => `${i === 0 ? "M" : "L"}${px},${py}`).join(" ")
          const firstX = pts[0][0]
          const lastX = pts[pts.length - 1][0]
          const baseY = nsY(0, barMax)
          svg.appendChild(
            elSvg("path", {
              class: "status-ns-area",
              d: `${lineD} L${lastX},${baseY} L${firstX},${baseY} Z`,
              fill: color,
            }),
          )
          svg.appendChild(
            elSvg("path", {
              class: "status-ns-line",
              d: lineD,
              stroke: color,
              "vector-effect": "non-scaling-stroke",
            }),
          )
        }
      }

      for (const {s, vals} of lineSlices) {
        if (!vals.some((v) => v > 0)) continue
        const color = SERIES_VARS[s.index % SERIES_VARS.length]
        const d = vals
          .map((v, i) => `${i === 0 ? "M" : "L"}${Math.round((i + 0.5) * slot * 10) / 10},${nsY(v, lineMax)}`)
          .join(" ")
        svg.appendChild(
          elSvg("path", {
            class: "status-ns-line status-ns-line--secondary",
            d,
            stroke: color,
            "vector-effect": "non-scaling-stroke",
          }),
        )
      }

      if (yaxis) {
        yaxis.replaceChildren()
        for (const tick of barTicks) {
          const sp = document.createElement("span")
          sp.style.bottom = `${(tick / barMax) * 100}%`
          sp.textContent = fmtCompact(tick)
          yaxis.appendChild(sp)
        }
      }

      if (xaxis) {
        xaxis.replaceChildren()
        const ticks: [string, number][] = [
          [fmtShortDate(days[0]), 0],
          [fmtShortDate(days[Math.floor(days.length / 2)]), 50],
          [fmtShortDate(days[days.length - 1]), 100],
        ]
        for (const [label, left] of ticks) {
          const sp = document.createElement("span")
          sp.style.left = `${left}%`
          sp.textContent = label
          xaxis.appendChild(sp)
        }
      }

      const kpiSrc = bars.length ? bars : prod.series
      const winSum = kpiSrc.reduce((acc, s) => acc + (windowDays === 30 ? s.total_30d : s.total_90d), 0)
      const allSum = kpiSrc.reduce((acc, s) => acc + s.total_all_time, 0)
      if (kpiEl) kpiEl.textContent = fmtWhole(winSum)
      if (kpiSubEl) kpiSubEl.textContent = `${windowDays}d · ${fmtWhole(allSum)} all-time`

      if (lineBadgeEl && lineSlices.length) {
        lineBadgeEl.textContent = `${lineSlices[0].s.label}: peak ${fmtWhole(linePeak)}/d`
      }

      for (const s of prod.series) {
        const valEl = card.querySelector<HTMLElement>(`[data-ns-series-val="${s.key}"]`)
        if (!valEl) continue
        if (s.role === "line") {
          valEl.textContent = `${fmtWhole(s.total_all_time)} unique`
        } else {
          const win = windowDays === 30 ? s.total_30d : s.total_90d
          valEl.textContent = fmtWhole(win)
        }
      }
    }
  }

  function updateHover(idx: number | null): void {
    const days = slicedDays()
    const count = Math.max(days.length, 1)
    const slot = 1000 / count

    if (idx === null || idx < 0 || idx >= days.length) {
      pinnedIdx = null
      for (const card of cardEls) {
        card.querySelector(".status-ns-hover-col")?.setAttribute("visibility", "hidden")
        const ro = card.querySelector<HTMLElement>("[data-ns-readout]")
        if (ro) ro.textContent = ""
        const prod = byId.get(card.dataset.nsCard ?? "")
        if (prod) {
          for (const s of prod.series) {
            const valEl = card.querySelector<HTMLElement>(`[data-ns-series-val="${s.key}"]`)
            if (!valEl) continue
            valEl.textContent =
              s.role === "line"
                ? `${fmtWhole(s.total_all_time)} unique`
                : fmtWhole(windowDays === 30 ? s.total_30d : s.total_90d)
          }
        }
      }
      if (crosshairBar) {
        crosshairBar.textContent = `Hover any product chart to compare daily activity across all ${payload.products.length} Regents Labs products.`
      }
      return
    }

    const dayLabel = days[idx]
    const colX = Math.round(idx * slot * 100) / 100

    for (const card of cardEls) {
      const col = card.querySelector(".status-ns-hover-col")
      if (col) {
        col.setAttribute("x", String(colX))
        col.setAttribute("visibility", "visible")
      }
      const prod = byId.get(card.dataset.nsCard ?? "")
      if (!prod) continue

      const parts: string[] = []
      for (const s of prod.series) {
        const vals = slicedVals(s, count)
        const v = vals[idx] ?? 0
        const valEl = card.querySelector<HTMLElement>(`[data-ns-series-val="${s.key}"]`)
        if (valEl) valEl.textContent = mode === "cumulative" && s.role === "bar" ? `${fmtWhole(v)} cum.` : fmtWhole(v)
        parts.push(`${s.label}: ${fmtWhole(v)}`)
      }
      const ro = card.querySelector<HTMLElement>("[data-ns-readout]")
      if (ro) ro.textContent = `${fmtShortDate(dayLabel)} · ${parts.join(" · ")}`
    }

    if (crosshairBar) {
      const modeLabel = mode === "cumulative" ? `${windowDays}d cumulative` : "daily"
      crosshairBar.textContent = `${dayLabel} UTC · Synchronized ${modeLabel} readout across all ${payload.products.length} products`
    }
  }

  let pinnedIdx: number | null = null

  for (const card of cardEls) {
    const canvas = card.querySelector<HTMLElement>(".status-ns-canvas")
    if (!canvas) continue
    canvas.addEventListener("pointermove", (ev) => {
      if (ev.pointerType === "touch") return
      const rect = canvas.getBoundingClientRect()
      if (rect.width <= 0) return
      pinnedIdx = null
      const ratio = Math.min(Math.max((ev.clientX - rect.left) / rect.width, 0), 0.9999)
      const idx = Math.floor(ratio * slicedDays().length)
      updateHover(idx)
    })
    canvas.addEventListener("pointerdown", (ev) => {
      if (ev.pointerType === "mouse") return
      const rect = canvas.getBoundingClientRect()
      if (rect.width <= 0) return
      const ratio = Math.min(Math.max((ev.clientX - rect.left) / rect.width, 0), 0.9999)
      const idx = Math.floor(ratio * slicedDays().length)
      if (pinnedIdx === idx) {
        updateHover(null)
      } else {
        pinnedIdx = idx
        updateHover(idx)
      }
    })
    canvas.addEventListener("pointerleave", () => {
      if (pinnedIdx === null) updateHover(null)
    })
  }

  for (const btn of windowBtns) {
    btn.addEventListener("click", () => {
      windowDays = btn.dataset.nsWindow === "90" ? 90 : 30
      for (const b of windowBtns) b.setAttribute("aria-pressed", String(b === btn))
      renderAll()
      updateHover(null)
    })
  }

  for (const btn of modeBtns) {
    btn.addEventListener("click", () => {
      mode = btn.dataset.nsMode === "cumulative" ? "cumulative" : "daily"
      for (const b of modeBtns) b.setAttribute("aria-pressed", String(b === btn))
      renderAll()
      updateHover(null)
    })
  }

  renderAll()
}

interface PaymentRailSummary {
  id: string
  label: string
  protocol: string
  network_label: string
  count: number
  usdc_atomic?: number
  usdc: string
}

interface PaymentProductSummary {
  product: string
  count: number
  usdc_atomic?: number
  usdc: string
}

interface PaymentSummary {
  total_count: number
  x402_count: number
  mpp_count: number
  total_usdc: string
  x402_usdc: string
  mpp_usdc: string
  count_24h: number
  usdc_24h: string
  rails?: PaymentRailSummary[]
  by_product?: PaymentProductSummary[]
}

interface PaymentEvent {
  id: string
  protocol: string
  rail: string
  network: string
  network_label: string
  asset: string
  amount_atomic: number
  amount_usdc: string
  product: string
  action: string
  payer: string | null
  tx_hash: string | null
  tx_short: string | null
  explorer_url: string | null
  settled_at: string
}

interface PaymentStreamPayload {
  generated_at?: string | null
  summary: PaymentSummary
  payments: PaymentEvent[]
}

const MONTHS_SHORT = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

function formatPaymentAt(iso: string | null | undefined): string {
  if (!iso) return "—"
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return iso
  const day = String(d.getUTCDate()).padStart(2, "0")
  const mon = MONTHS_SHORT[d.getUTCMonth()]
  const hh = String(d.getUTCHours()).padStart(2, "0")
  const mm = String(d.getUTCMinutes()).padStart(2, "0")
  return `${day} ${mon} · ${hh}:${mm}Z`
}

function isSafeExplorerUrl(url: string | null | undefined): url is string {
  if (!url) return false
  return (
    url.startsWith("https://basescan.org/tx/0x") ||
    url.startsWith("https://explore.tempo.xyz/tx/0x") ||
    url.startsWith("https://explorer.arc.io/tx/0x")
  )
}

function installPaymentsStream(root: HTMLElement): void {
  const raw = root.dataset.paymentsPayload
  const streamUrl = root.dataset.paymentsStreamUrl
  const listEl = root.querySelector<HTMLElement>("[data-payments-list]")
  const emptyEl = root.querySelector<HTMLElement>("[data-payments-empty]")
  const connEl = root.querySelector<HTMLElement>("[data-payments-conn]")
  const railsEl = root.querySelector<HTMLElement>("[data-payments-rails]")
  const productsEl = root.querySelector<HTMLElement>("[data-payments-products]")
  const filterBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-payments-filter]"))

  if (!raw || !listEl) return

  let state: PaymentStreamPayload
  try {
    state = JSON.parse(raw) as PaymentStreamPayload
  } catch {
    return
  }

  let activeFilter: "all" | "x402" | "mpp" = "all"

  const setText = (sel: string, value: string): void => {
    const el = root.querySelector<HTMLElement>(sel)
    if (el) el.textContent = value
  }

  const dedupKey = (ev: PaymentEvent): string =>
    ev.tx_hash ? `tx:${ev.network}:${ev.tx_hash}` : `id:${ev.id}`

  const pluralPayments = (n: number): string =>
    `${fmtWhole(n)} ${Math.round(n) === 1 ? "payment" : "payments"}`

  const renderSummary = (): void => {
    const s = state.summary
    if (!s) return
    setText("[data-payments-total-usdc]", `$${s.total_usdc || "0.00"}`)
    setText("[data-payments-total-count]", pluralPayments(s.total_count ?? 0))
    setText("[data-payments-x402-usdc]", `$${s.x402_usdc || "0.00"}`)
    setText("[data-payments-x402-count]", pluralPayments(s.x402_count ?? 0))
    setText("[data-payments-mpp-usdc]", `$${s.mpp_usdc || "0.00"}`)
    setText("[data-payments-mpp-count]", pluralPayments(s.mpp_count ?? 0))
    setText("[data-payments-24h-usdc]", `$${s.usdc_24h || "0.00"}`)
    setText("[data-payments-24h-count]", pluralPayments(s.count_24h ?? 0))

    if (railsEl && Array.isArray(s.rails)) {
      railsEl.replaceChildren()
      for (const r of s.rails) {
        const chip = document.createElement("span")
        chip.className = "status-payments__rail-summary"
        const label = document.createElement("strong")
        label.textContent = r.label
        const stat = document.createElement("span")
        stat.textContent = `$${r.usdc} · ${fmtWhole(r.count ?? 0)}`
        chip.append(label, stat)
        railsEl.append(chip)
      }
    }

    if (productsEl && Array.isArray(s.by_product) && s.by_product.length > 0) {
      const maxAtomic = Math.max(1, ...s.by_product.map((p) => p.usdc_atomic || 0))
      productsEl.replaceChildren()
      for (const p of s.by_product) {
        const row = document.createElement("div")
        row.className = "status-payments__prod-row"
        const name = document.createElement("span")
        name.className = "status-payments__prod-name"
        name.textContent = p.product
        name.title = p.product
        const track = document.createElement("span")
        track.className = "status-meter-track"
        const fill = document.createElement("i")
        fill.className = "status-meter-fill status-meter-fill--ok"
        const ratio = Math.min(Math.max((p.usdc_atomic || 0) / maxAtomic, 0), 1)
        fill.style.transform = `scaleX(${ratio.toFixed(3)})`
        track.append(fill)
        const val = document.createElement("strong")
        val.textContent = `$${p.usdc} `
        const cnt = document.createElement("small")
        cnt.textContent = `(${fmtWhole(p.count ?? 0)})`
        val.append(cnt)
        row.append(name, track, val)
        productsEl.append(row)
      }
    }
  }

  const renderRows = (highlightId?: string): void => {
    const visible = (state.payments || [])
      .filter((p) => activeFilter === "all" || p.protocol === activeFilter)
      .slice(0, 25)

    listEl.replaceChildren()
    for (const p of visible) {
      const li = document.createElement("li")
      li.className =
        highlightId && p.id === highlightId
          ? "status-payments__row status-payments__row--new"
          : "status-payments__row"

      const amount = document.createElement("span")
      amount.className = "status-payments__amount"
      const amtStrong = document.createElement("strong")
      amtStrong.textContent = `$${p.amount_usdc}`
      const amtUnit = document.createElement("small")
      amtUnit.textContent = p.asset
      amount.append(amtStrong, amtUnit)

      const rail = document.createElement("span")
      rail.className = `status-payments__rail status-payments__rail--${p.protocol === "mpp" ? "mpp" : "x402"}`
      rail.textContent = `${p.protocol === "mpp" ? "MPP" : "x402"} · ${p.network_label}`

      const source = document.createElement("span")
      source.className = "status-payments__source"
      const prod = document.createElement("strong")
      prod.textContent = p.product
      const act = document.createElement("span")
      act.textContent = p.action
      source.append(prod, act)

      const payer = document.createElement("span")
      payer.className = "status-payments__payer"
      payer.textContent = p.payer || "—"

      const meta = document.createElement("span")
      meta.className = "status-payments__meta"
      if (isSafeExplorerUrl(p.explorer_url) && p.tx_short) {
        const link = document.createElement("a")
        link.className = "status-payments__tx"
        link.href = p.explorer_url
        link.target = "_blank"
        link.rel = "noopener noreferrer"
        link.textContent = `${p.tx_short}\u00a0↗`
        meta.append(link)
      }
      const time = document.createElement("time")
      time.className = "status-payments__time"
      time.dateTime = p.settled_at
      time.textContent = formatPaymentAt(p.settled_at)
      meta.append(time)

      li.append(amount, rail, source, payer, meta)
      listEl.append(li)
    }

    if (emptyEl) emptyEl.hidden = visible.length > 0
  }

  for (const btn of filterBtns) {
    btn.addEventListener("click", () => {
      const f = btn.dataset.paymentsFilter
      activeFilter = f === "x402" || f === "mpp" ? f : "all"
      for (const b of filterBtns) b.setAttribute("aria-pressed", String(b === btn))
      renderRows()
    })
  }

  if (streamUrl && typeof EventSource !== "undefined") {
    const es = new EventSource(streamUrl)

    es.addEventListener("open", () => {
      if (connEl) connEl.textContent = "Live connected"
    })

    es.addEventListener("snapshot", (ev: MessageEvent) => {
      try {
        const snap = JSON.parse(ev.data) as PaymentStreamPayload
        if (snap && Array.isArray(snap.payments)) {
          state = snap
          renderSummary()
          renderRows()
        }
      } catch {
        // Ignore malformed SSE frame
      }
    })

    es.addEventListener("payment", (ev: MessageEvent) => {
      try {
        const msg = JSON.parse(ev.data) as { event?: PaymentEvent; summary?: PaymentSummary }
        if (!msg.event) return
        const incomingKey = dedupKey(msg.event)
        const rest = (state.payments || []).filter((p) => dedupKey(p) !== incomingKey)
        state.payments = [msg.event, ...rest].slice(0, 40)
        if (msg.summary) state.summary = msg.summary
        renderSummary()
        renderRows(msg.event.id)
      } catch {
        // Ignore malformed SSE frame
      }
    })

    es.addEventListener("error", () => {
      if (connEl) connEl.textContent = "Reconnecting…"
    })

    window.addEventListener(
      "pagehide",
      () => {
        es.close()
      },
      { once: true }
    )
  }
}

export function installStatusBoard(): void {
  const page = document.getElementById("system-status")
  if (!page) return

  const nsRoot = page.querySelector<HTMLElement>("[data-northstar-payload]")
  if (nsRoot) installNorthStar(nsRoot)

  const payRoot = page.querySelector<HTMLElement>("[data-payments-payload]")
  if (payRoot) installPaymentsStream(payRoot)

  const chartsRoot = page.querySelector<HTMLElement>("[data-chart-payload]")
  if (chartsRoot) installCharts(chartsRoot)

  const calRoot = page.querySelector<HTMLElement>("[data-calendar-payload]")
  if (calRoot) installCalendar(calRoot)

  const topoRoot = page.querySelector<HTMLElement>("[data-topology-root]")
  if (topoRoot) installTopology(topoRoot)
}
