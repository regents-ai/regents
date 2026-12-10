/**
 * `SiwaHalo`: demand-rendered vgpu 0.6.0 "One Light" perimeter sheen for SIWA
 * Console telemetry panels (`#siwa-usage`, `#siwa-summary`, `#siwa-policies`,
 * `#siwa-plan`).
 *
 * - Lazily loads `siwa/halo/renderer.ts` via dynamic `import()` inside
 *   `createCanvasIsland`, so `vgpu` never enters the initial JS bundle.
 * - `continuous: false` (zero idle GPU burn): draws on first frame, pointer
 *   approach on fine pointers, theme changes, and confirmed server-action pulses
 *   (`push_event("siwa-halo:pulse", %{id, tone})`), then stops once eased home.
 * - Reduced motion or browsers without WebGPU keep the crisp flat server panel.
 */
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import type {Hook} from "../hook_composition"
import {readSiwaGpuPalette} from "../siwa/palette"
import type {HaloTone, SiwaHaloRenderer} from "../siwa/halo/renderer"

type SiwaHaloHook = {
  el: HTMLElement
  js(): {ignoreAttributes(el: HTMLElement, attrs: string[]): void}
  handleEvent(event: string, callback: (payload: {id?: unknown; tone?: unknown}) => void): void
  island?: CanvasIslandController
  syncState?: () => void
  triggerPulse?: (tone?: HaloTone) => void
}

function parseTone(value: string | undefined): HaloTone {
  if (value === "success" || value === "warning") return value
  return "default"
}

function parseEnergy(value: string | undefined): number {
  const n = Number.parseFloat(value ?? "0.25")
  return Number.isFinite(n) ? Math.min(1, Math.max(0, n)) : 0.25
}

function readRadiusPx(el: HTMLElement): number {
  const raw = Number.parseFloat(getComputedStyle(el).borderTopLeftRadius)
  return Number.isFinite(raw) ? raw : 0
}

export const SiwaHalo: Hook = {
  mounted(this: SiwaHaloHook) {
    const root = this.el
    this.js().ignoreAttributes(root, ["data-siwa-halo-ready"])

    let syncState: (() => void) | undefined
    let triggerPulse: ((tone?: HaloTone) => void) | undefined

    this.island = createCanvasIsland<SiwaHaloRenderer>(root, {}, {
      canvasSelector: "[data-siwa-halo-canvas]",
      readyFlag: "siwaHaloReady",
      motionSensitive: true,
      continuous: false,
      maxDevicePixelRatio: 1.5,
      browserLoad: async (canvas, size, onDeviceLost) => {
        const {createSiwaHaloRenderer} = await import("../siwa/halo/renderer")
        return createSiwaHaloRenderer(
          canvas,
          size,
          onDeviceLost,
          readSiwaGpuPalette(root),
          parseTone(root.dataset.haloTone),
          parseEnergy(root.dataset.haloEnergy),
          readRadiusPx(root),
        )
      },
      interact({canvas, renderer, nudge, onReady}) {
        const events = new AbortController()
        const opts = {passive: true, signal: events.signal}

        const pushState = () => {
          renderer()?.setState(
            parseTone(root.dataset.haloTone),
            parseEnergy(root.dataset.haloEnergy),
            readRadiusPx(root),
          )
          nudge()
        }

        const repaint = () => {
          renderer()?.paint(readSiwaGpuPalette(root))
          nudge()
        }

        syncState = pushState
        triggerPulse = (tone?: HaloTone) => {
          renderer()?.pulse(tone)
          nudge()
        }

        const track = (event: PointerEvent) => {
          if (event.pointerType === "touch") return
          const rect = canvas().getBoundingClientRect()
          if (rect.width <= 0 || rect.height <= 0) return
          const x = (event.clientX - rect.left) / rect.width
          const y = (event.clientY - rect.top) / rect.height
          renderer()?.aim(x, y, 1)
          nudge()
        }

        const leave = (event: PointerEvent) => {
          if (event.pointerType === "touch") return
          renderer()?.aim(0.5, 0.25, 0)
          nudge()
        }

        root.addEventListener("pointerenter", track, opts)
        root.addEventListener("pointermove", track, opts)
        root.addEventListener("pointerleave", leave, opts)

        const themeObserver = new MutationObserver(() => repaint())
        themeObserver.observe(document.documentElement, {
          attributes: true,
          attributeFilter: ["data-theme", "class"],
        })

        const scheme = matchMedia("(prefers-color-scheme: light)")
        scheme.addEventListener("change", repaint, {signal: events.signal})

        onReady(() => {
          repaint()
          pushState()
        })

        return () => {
          events.abort()
          themeObserver.disconnect()
          syncState = undefined
          triggerPulse = undefined
        }
      },
    })

    this.syncState = () => syncState?.()
    this.triggerPulse = (tone?: HaloTone) => triggerPulse?.(tone)

    this.handleEvent("siwa-halo:pulse", ({id, tone}) => {
      if (typeof id === "string" && id === this.el.id) {
        const parsed = typeof tone === "string" ? parseTone(tone) : undefined
        this.triggerPulse?.(parsed)
      }
    })

    this.island.mount()
  },

  updated(this: SiwaHaloHook) {
    this.syncState?.()
  },

  disconnected(this: SiwaHaloHook) {
    this.island?.pause()
  },

  reconnected(this: SiwaHaloHook) {
    this.island?.resume()
  },

  destroyed(this: SiwaHaloHook) {
    this.island?.destroy()
  },
}
