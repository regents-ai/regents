/**
 * Shared vgpu 0.6.0 backdrop bridge for product scroll journeys (`Journey.gpu_stage`).
 *
 * Resolves live CSS palette tokens through a hidden probe inside the journey root so
 * `light-dark()`, `color-mix()`, and `oklch()` evaluate against the active theme and
 * color-scheme accurately, converts them to linear-light RGBA uniforms, mounts
 * `createCanvasIsland` with `continuous: false` (zero idle GPU burn), and advances
 * the shader strictly on demand from the Anime.js 5 timeline's `onUpdate` and theme
 * changes. Never imports `vgpu` in the main bundle — the renderer loads lazily via
 * dynamic `import()`.
 */
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import type {Chapter} from "./story"
import type {JourneyGpuPalette, JourneyGpuRenderer, JourneyGpuScene} from "./gpu_renderer"

export type JourneyGpuHandle = {
  /** Feeds Anime.js 5 scrubbed timeline time (`0..10_000`) into the shader uniforms. */
  sync(currentTime: number, totalLength: number): void
  destroy(): void
}

type Rgba = [number, number, number, number]

let probeCtx: CanvasRenderingContext2D | null | undefined

function toLinear(u8: number): number {
  const v = u8 / 255
  return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4
}

/**
 * Resolves a CSS custom property (including `light-dark(...)`, `color-mix(...)`,
 * and `oklch(...)`) against `root`'s active `color-scheme` and `data-theme`, then
 * converts the resolved sRGB pixel to linear-light `[r, g, b, 1]`.
 */
function resolveTokenLinear(root: HTMLElement, probe: HTMLElement, varName: string, fallback: Rgba): Rgba {
  probe.style.color = ""
  probe.style.color = `var(${varName})`
  const computed = getComputedStyle(probe).color.trim()
  if (!computed) return fallback

  // Fast-path for standard `rgb(r, g, b)` / `rgba(r, g, b, a)` returned by Chromium/WebKit.
  const rgbMatch = computed.match(/^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i)
  if (rgbMatch) {
    return [
      toLinear(Number(rgbMatch[1])),
      toLinear(Number(rgbMatch[2])),
      toLinear(Number(rgbMatch[3])),
      1,
    ]
  }

  // Fallback via isolated 1x1 Canvas2D for `color(srgb ...)` / `oklab(...)` / `oklch(...)`.
  if (probeCtx === undefined) {
    const c = document.createElement("canvas")
    c.width = 1
    c.height = 1
    probeCtx = c.getContext("2d", {willReadFrequently: true})
  }
  if (!probeCtx) return fallback

  // Reset fillStyle to a deterministic sentinel so a rejected value can never bleed
  // a previous token's colour into the next read.
  probeCtx.clearRect(0, 0, 1, 1)
  probeCtx.fillStyle = "rgb(0, 0, 0)"
  probeCtx.fillStyle = computed
  probeCtx.fillRect(0, 0, 1, 1)
  const data = probeCtx.getImageData(0, 0, 1, 1).data
  return [toLinear(data[0]), toLinear(data[1]), toLinear(data[2]), 1]
}

function readPalette(root: HTMLElement): JourneyGpuPalette {
  const probe = document.createElement("span")
  probe.setAttribute("aria-hidden", "true")
  probe.style.position = "absolute"
  probe.style.visibility = "hidden"
  probe.style.pointerEvents = "none"
  root.append(probe)

  try {
    const ground = resolveTokenLinear(root, probe, "--journey-ground", [0.008, 0.012, 0.022, 1])
    const ink = resolveTokenLinear(root, probe, "--journey-ink", [0.88, 0.9, 0.95, 1])
    const accent = resolveTokenLinear(root, probe, "--journey-accent", [0.22, 0.44, 0.94, 1])
    const c1 = resolveTokenLinear(root, probe, "--journey-c1", accent)
    const c2 = resolveTokenLinear(root, probe, "--journey-c2", [0.85, 0.2, 0.3, 1])
    const c3 = resolveTokenLinear(root, probe, "--journey-c3", [0.12, 0.72, 0.46, 1])
    const lum = 0.2126 * ground[0] + 0.7152 * ground[1] + 0.0722 * ground[2]
    const light = lum > 0.25 ? 1 : 0
    return {ground, ink, accent, c1, c2, c3, light}
  } finally {
    probe.remove()
  }
}

/**
 * Maps scrubbed timeline time (`0..totalLength`) into a smooth continuous chapter coordinate
 * (`0..chapterCount - 1`) using the exact measured chapter boundaries from `story.ts`.
 */
function continuousChapter(time: number, chapters: readonly Chapter[]): number {
  const count = chapters.length
  if (count <= 1) return 0
  for (let i = 0; i < count; i++) {
    const ch = chapters[i]!
    if (time <= ch.end || i === count - 1) {
      const span = Math.max(1, ch.length)
      const local = Math.min(1, Math.max(0, (time - ch.start) / span))
      const blend = local <= 0.62 ? 0 : (local - 0.62) / 0.38
      const smooth = blend * blend * (3 - 2 * blend)
      return Math.min(count - 1, i + smooth)
    }
  }
  return count - 1
}

export function mountJourneyGpu(
  root: HTMLElement,
  stage: HTMLElement,
  scene: JourneyGpuScene,
  chapters: readonly Chapter[],
): JourneyGpuHandle {
  const host = stage.querySelector<HTMLElement>("[data-journey-gpu]")
  if (!host) {
    return {
      sync() {},
      destroy() {},
    }
  }

  let progress = 0
  let chapterFloat = 0
  let pushState: (() => void) | undefined
  let repaint: (() => void) | undefined

  const island: CanvasIslandController = createCanvasIsland<JourneyGpuRenderer>(
    host,
    {},
    {
      canvasSelector: "[data-journey-gpu-canvas]",
      readyFlag: "journeyGpuReady",
      motionSensitive: true,
      continuous: false,
      maxDevicePixelRatio: 1.5,
      browserLoad: async (canvas, size, onDeviceLost) => {
        const {createJourneyGpuRenderer} = await import("./gpu_renderer")
        return createJourneyGpuRenderer(canvas, size, onDeviceLost, scene, readPalette(root))
      },
      interact({renderer, nudge, onReady}) {
        const events = new AbortController()

        pushState = () => {
          renderer()?.setTimeline(progress, chapterFloat)
          nudge()
        }

        repaint = () => {
          renderer()?.paint(readPalette(root))
          nudge()
        }

        const theme = new MutationObserver(() => repaint?.())
        theme.observe(document.documentElement, {
          attributes: true,
          attributeFilter: ["data-theme", "class"],
        })
        const scheme = matchMedia("(prefers-color-scheme: dark)")
        scheme.addEventListener("change", () => repaint?.(), {signal: events.signal})

        onReady(() => {
          renderer()?.paint(readPalette(root))
          renderer()?.setTimeline(progress, chapterFloat)
          nudge()
        })

        return () => {
          pushState = undefined
          repaint = undefined
          theme.disconnect()
          events.abort()
        }
      },
    },
  )

  island.mount()

  return {
    sync(currentTime, totalLength) {
      const nextProgress = Math.min(1, Math.max(0, currentTime / Math.max(1, totalLength)))
      const nextChapter = continuousChapter(currentTime, chapters)
      if (Math.abs(nextProgress - progress) < 0.0002 && Math.abs(nextChapter - chapterFloat) < 0.0005) {
        return
      }
      progress = nextProgress
      chapterFloat = nextChapter
      pushState?.()
    },
    destroy() {
      island.destroy()
    },
  }
}
