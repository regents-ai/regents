/**
 * `SiwaActivityChart`: demand-rendered vgpu 0.6.0 Daily Activity bar chart +
 * accessible interactive day readout for SIWA Site Detail (`#siwa-site-stats`).
 *
 * - Reads daily bar metrics directly from the server-rendered `.siwa-chart__col`
 *   DOM nodes so HTML/SSR stays the single source of truth.
 * - Always provides crisp hover & keyboard-focus day readouts inside
 *   `[data-chart-readout]` (even without WebGPU or under reduced motion).
 * - When WebGPU + motion are active, lazily loads `siwa/activity_chart/renderer.ts`
 *   inside `createCanvasIsland` (`continuous: false`) to draw crisp GPU gradient
 *   bars, smooth 30d <-> 90d height morphs, and a subtle active-day crosshair halo.
 */
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island.ts"
import type {Hook} from "../hook_composition.ts"
import {readSiwaGpuPalette} from "../siwa/palette.ts"
import type {
  ActivityBarDatum,
  SiwaActivityChartRenderer,
} from "../siwa/activity_chart/renderer.ts"

type SiwaActivityChartHook = {
  el: HTMLElement
  js(): {ignoreAttributes(el: HTMLElement, attrs: string[]): void}
  island?: CanvasIslandController
  syncSeries?: () => void
  stopReadout?: () => void
}

function readSeries(root: HTMLElement): ActivityBarDatum[] {
  const cols = root.querySelectorAll<HTMLElement>(".siwa-chart__col[data-day]")
  const items: ActivityBarDatum[] = []
  for (const col of cols) {
    const verified = Number.parseInt(col.dataset.verified ?? "0", 10) || 0
    const refused = Number.parseInt(col.dataset.refused ?? "0", 10) || 0
    const agents = Number.parseInt(col.dataset.agents ?? "0", 10) || 0
    const verPct = Number.parseFloat(col.dataset.verifiedPct ?? "0") || 0
    const refPct = Number.parseFloat(col.dataset.refusedPct ?? "0") || 0
    items.push({
      day: col.dataset.day ?? "",
      verified,
      refused,
      agents,
      verifiedNorm: Math.min(1, Math.max(0, verPct / 100)),
      refusedNorm: Math.min(1, Math.max(0, refPct / 100)),
    })
  }
  return items
}

function formatReadout(item: ActivityBarDatum): string {
  const agentsWord = item.agents === 1 ? "agent" : "agents"
  return `${item.day} · ${item.verified.toLocaleString()} verified · ${item.refused.toLocaleString()} refused · ${item.agents.toLocaleString()} ${agentsWord}`
}

export const SiwaActivityChart: Hook = {
  mounted(this: SiwaActivityChartHook) {
    const root = this.el
    this.js().ignoreAttributes(root, ["data-siwa-chart-ready"])

    let series = readSeries(root)
    let setHoverGpu: ((idx: number | null) => void) | undefined
    let syncSeriesGpu: ((next: readonly ActivityBarDatum[]) => void) | undefined
    let pinnedIdx: number | null = null
    let hoverIdx: number | null = null
    let displayedIdx: number | null = null

    const readoutEl = () => root.querySelector<HTMLElement>("[data-chart-readout]")
    const barsEl = () => root.querySelector<HTMLElement>(".siwa-chart__bars")

    const syncReadout = (force = false) => {
      const candidate = hoverIdx ?? pinnedIdx
      const nextIdx =
        candidate !== null && candidate >= 0 && candidate < series.length ? candidate : null
      if (!force && nextIdx === displayedIdx) return
      displayedIdx = nextIdx
      const el = readoutEl()
      if (el) {
        const fallback = el.dataset.chartSpan ?? ""
        if (nextIdx === null) {
          el.textContent = fallback
          el.removeAttribute("data-active")
        } else {
          el.textContent = formatReadout(series[nextIdx]!)
          el.dataset.active = "true"
        }
      }
      setHoverGpu?.(nextIdx)
    }

    const indexFromClientX = (clientX: number): number | null => {
      const container = barsEl()
      if (!container || series.length === 0) return null
      const rect = container.getBoundingClientRect()
      if (rect.width <= 0) return null
      const rtl = getComputedStyle(container).direction === "rtl"
      const ratio = rtl ? (rect.right - clientX) / rect.width : (clientX - rect.left) / rect.width
      if (ratio < 0 || ratio > 1) return null
      return Math.min(series.length - 1, Math.max(0, Math.floor(ratio * series.length)))
    }

    const columnIndex = (target: EventTarget | null): number | null => {
      const col = (target as Element | null)?.closest<HTMLElement>(".siwa-chart__col[data-index]")
      if (!col) return null
      const idx = Number.parseInt(col.dataset.index ?? "-1", 10)
      return Number.isFinite(idx) && idx >= 0 ? idx : null
    }

    const togglePin = (idx: number) => {
      if (pinnedIdx === idx) {
        pinnedIdx = null
        if (hoverIdx === idx) hoverIdx = null
      } else {
        pinnedIdx = idx
      }
      syncReadout()
    }

    const domEvents = new AbortController()
    const opts = {passive: true, signal: domEvents.signal}

    const onPointerMove = (event: PointerEvent) => {
      if (event.pointerType === "touch") return
      const idx = indexFromClientX(event.clientX)
      if (idx !== hoverIdx) {
        hoverIdx = idx
        syncReadout()
      }
    }

    const onPointerLeave = () => {
      if (hoverIdx !== null) {
        hoverIdx = null
        syncReadout()
      }
    }

    const onFocusIn = (event: FocusEvent) => {
      const idx = columnIndex(event.target)
      if (idx === null) return
      if (idx !== hoverIdx) {
        hoverIdx = idx
        syncReadout()
      }
    }

    const onFocusOut = (event: FocusEvent) => {
      const next = event.relatedTarget as Node | null
      if (!next || !root.contains(next)) {
        if (hoverIdx !== null) {
          hoverIdx = null
          syncReadout()
        }
      }
    }

    const onClick = (event: MouseEvent) => {
      const idx = columnIndex(event.target)
      if (idx === null) return
      togglePin(idx)
    }

    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        if (pinnedIdx !== null || hoverIdx !== null) {
          pinnedIdx = null
          hoverIdx = null
          syncReadout()
        }
        return
      }
      if (event.key !== "Enter" && event.key !== " ") return
      const idx = columnIndex(event.target)
      if (idx === null) return
      event.preventDefault()
      togglePin(idx)
    }

    const stage = root.querySelector<HTMLElement>(".siwa-chart__plot") ?? root
    stage.addEventListener("pointermove", onPointerMove, opts)
    stage.addEventListener("pointerleave", onPointerLeave, opts)
    stage.addEventListener("focusin", onFocusIn, {signal: domEvents.signal})
    stage.addEventListener("focusout", onFocusOut, {signal: domEvents.signal})
    stage.addEventListener("click", onClick, {signal: domEvents.signal})
    stage.addEventListener("keydown", onKeyDown, {signal: domEvents.signal})
    this.stopReadout = () => domEvents.abort()

    this.island = createCanvasIsland<SiwaActivityChartRenderer>(root, {}, {
      canvasSelector: "[data-siwa-chart-canvas]",
      readyFlag: "siwaChartReady",
      motionSensitive: true,
      continuous: false,
      maxDevicePixelRatio: 2,
      browserLoad: async (canvas, size, onDeviceLost) => {
        const {createSiwaActivityChartRenderer} = await import("../siwa/activity_chart/renderer")
        return createSiwaActivityChartRenderer(
          canvas,
          size,
          onDeviceLost,
          readSiwaGpuPalette(root),
          series,
        )
      },
      interact({renderer, nudge, onReady}) {
        const events = new AbortController()

        const repaint = () => {
          renderer()?.paint(readSiwaGpuPalette(root))
          nudge()
        }

        setHoverGpu = (idx: number | null) => {
          renderer()?.setHover(idx)
          nudge()
        }

        syncSeriesGpu = (next: readonly ActivityBarDatum[]) => {
          renderer()?.setSeries(next, false)
          nudge()
        }

        const themeObserver = new MutationObserver(() => repaint())
        themeObserver.observe(document.documentElement, {
          attributes: true,
          attributeFilter: ["data-theme", "class"],
        })

        const scheme = matchMedia("(prefers-color-scheme: light)")
        scheme.addEventListener("change", repaint, {signal: events.signal})

        onReady(() => {
          repaint()
          renderer()?.setSeries(series, true)
          if (displayedIdx !== null) renderer()?.setHover(displayedIdx)
          nudge()
        })

        return () => {
          events.abort()
          themeObserver.disconnect()
          setHoverGpu = undefined
          syncSeriesGpu = undefined
        }
      },
    })

    this.syncSeries = () => {
      series = readSeries(root)
      pinnedIdx = null
      hoverIdx = null
      syncReadout(true)
      syncSeriesGpu?.(series)
    }

    this.island.mount()
  },

  updated(this: SiwaActivityChartHook) {
    this.syncSeries?.()
  },

  disconnected(this: SiwaActivityChartHook) {
    this.island?.pause()
  },

  reconnected(this: SiwaActivityChartHook) {
    this.island?.resume()
  },

  destroyed(this: SiwaActivityChartHook) {
    this.stopReadout?.()
    this.island?.destroy()
  },
}
