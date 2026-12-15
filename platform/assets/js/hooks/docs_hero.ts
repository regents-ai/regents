/**
 * LiveView hooks for the Docs homepage (`/docs`):
 * - `DocsHeroShader`: WebGPU (`vgpu 0.6.0` + Canvas 2D fallback) spectral
 *   prism particle wave & console rail via `createCanvasIsland`.
 * - `DocsHeroInteractive`: Anime.js 5 staggered entrance, spectrum mode
 *   switcher, and reduced-motion pause toggle.
 * - `DocsGalleryInteractive`: Interactive category & search filtering with
 *   Anime.js micro-choreography for the colorful company guides gallery.
 */
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import {
  createDocsGalleryMotion,
  createDocsHeroMotion,
  type DocsMotionController,
} from "../docs_hero/motion"
import type {DocsHeroMode, DocsHeroRenderer} from "../docs_hero/renderer"
import type {Hook} from "../hook_composition"
import {still} from "./motion/shared"

type DocsHeroShaderHook = Hook & {
  el: HTMLElement
  island?: CanvasIslandController
  syncState?: () => void
}

type DocsMotionHook = Hook & {
  el: HTMLElement
  controller?: DocsMotionController
}

function readMode(raw: string | undefined): DocsHeroMode {
  if (raw === "cloak" || raw === "techtree" || raw === "protocols") return raw
  return "all"
}

function isMotionPaused(el: HTMLElement): boolean {
  return still(el) || el.closest("[data-docs-motion-paused='true']") !== null
}

function pointerAcross(
  event: PointerEvent,
  canvas: HTMLCanvasElement,
): readonly [number, number] | null {
  const rect = canvas.getBoundingClientRect()
  if (rect.width <= 0 || rect.height <= 0) return null
  return [
    Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width)),
    Math.min(1, Math.max(0, (event.clientY - rect.top) / rect.height)),
  ]
}

export const DocsHeroShader: Hook = {
  mounted(this: DocsHeroShaderHook) {
    const root = this.el
    const hero = root.closest<HTMLElement>(".docs-hero") ?? root
    let mode: DocsHeroMode = readMode(root.dataset.docsHeroMode)
    let paused = isMotionPaused(root)
    let strained = false

    this.island = createCanvasIsland<DocsHeroRenderer>(
      root,
      {
        // Renderer handles WebGPU first and falls back to Canvas 2D when
        // no WebGPU adapter is available.
        supportsWebGpu: () => true,
      },
      {
        canvasSelector: ".docs-hero__canvas",
        readyFlag: "docsHeroReady",
        motionSensitive: true,
        continuous: true,
        maxDevicePixelRatio: 2,
        maxDrawingBufferPixels: 2_000_000,
        browserLoad: async (canvas, size, onDeviceLost) => {
          const {createDocsHeroRenderer} = await import("../docs_hero/renderer")
          return createDocsHeroRenderer(canvas, size, onDeviceLost, {
            mode,
            paused: paused || strained,
          })
        },
        interact: ({canvas, renderer, nudge, onReady, onStrain}) => {
          const events = new AbortController()
          const passive = {passive: true, signal: events.signal}

          const apply = () => {
            const current = renderer()
            if (!current) return
            current.setMode(mode)
            current.setPaused(paused || strained)
            nudge()
          }

          this.syncState = () => {
            mode = readMode(root.dataset.docsHeroMode)
            paused = isMotionPaused(root)
            apply()
          }

          hero.addEventListener(
            "pointermove",
            (event: PointerEvent) => {
              if (paused || event.pointerType !== "mouse") return
              const pos = pointerAcross(event, canvas())
              if (!pos) return
              renderer()?.point(pos)
              nudge()
            },
            passive,
          )

          hero.addEventListener(
            "pointerleave",
            () => {
              if (paused) return
              renderer()?.point(null)
              nudge()
            },
            passive,
          )

          window.addEventListener(
            "docs:hero-mode",
            event => {
              const detail = (event as CustomEvent<{mode?: string}>).detail
              mode = readMode(detail?.mode)
              root.dataset.docsHeroMode = mode
              renderer()?.setMode(mode)
              nudge()
            },
            {signal: events.signal},
          )

          window.addEventListener(
            "docs:motion-toggle",
            event => {
              const detail = (event as CustomEvent<{paused?: boolean}>).detail
              paused = Boolean(detail?.paused) || isMotionPaused(root)
              renderer()?.setPaused(paused || strained)
              nudge()
            },
            {signal: events.signal},
          )

          onStrain(nextStrained => {
            strained = nextStrained
            renderer()?.setPaused(paused || strained)
            nudge()
          })

          onReady(apply)

          return () => {
            this.syncState = undefined
            events.abort()
          }
        },
      },
    )

    this.island.mount()
  },

  updated(this: DocsHeroShaderHook) {
    this.syncState?.()
  },

  disconnected(this: DocsHeroShaderHook) {
    this.island?.pause()
  },

  reconnected(this: DocsHeroShaderHook) {
    this.island?.resume()
  },

  destroyed(this: DocsHeroShaderHook) {
    this.island?.destroy()
    this.island = undefined
  },
}

export const DocsHeroInteractive: Hook = {
  mounted(this: DocsMotionHook) {
    this.controller = createDocsHeroMotion(this.el)
    this.controller.mount()
  },

  destroyed(this: DocsMotionHook) {
    this.controller?.destroy()
    this.controller = undefined
  },
}

export const DocsGalleryInteractive: Hook = {
  mounted(this: DocsMotionHook) {
    this.controller = createDocsGalleryMotion(this.el)
    this.controller.mount()
  },

  destroyed(this: DocsMotionHook) {
    this.controller?.destroy()
    this.controller = undefined
  },
}
