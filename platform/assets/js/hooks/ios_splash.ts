/**
 * LiveView hooks for https://regents.sh/ios:
 * - `IosHeroShader`: WebGPU (`vgpu 0.6.0`) organic noise-mesh & chapter aurora
 *   behind the Companion and iPhone Twin hero cards.
 * - `IosMatrixShader`: WebGPU (`vgpu 0.6.0`) phosphor dot-matrix + row-tracked
 *   inspection beam (accordion) and iridescent glass-foil sheen (3D security stack).
 * - `IosSplashInteractive`: Anime.js 5 interactive layer for iPhone twin tabs,
 *   Slide-to-Sign drag demo, 6-row accordion, surface switcher, 3D stack tilt,
 *   and motion pause/resume control.
 *
 * Both shader hooks dynamically import `../ios_page/renderer` inside
 * `createCanvasIsland`'s `browserLoad`, ensuring `vgpu` and `@vgpu/wgsl` never
 * enter the main `app.js` bundle on other pages.
 */
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import type {Hook} from "../hook_composition"
import {createIosSplashMotion, type IosSplashMotionController} from "../ios_page/motion"
import type {
  IosChapter,
  IosHeroRenderer,
  IosHeroVariant,
  IosMatrixRenderer,
  IosMatrixVariant,
} from "../ios_page/renderer"
import {showingTheme, watchTheme} from "../theme"
import {still} from "./motion/shared"

type ShaderHook = Hook & {
  el: HTMLElement
  island?: CanvasIslandController
  syncState?: () => void
}

type InteractiveHook = Hook & {
  el: HTMLElement
  controller?: IosSplashMotionController
}

function readHeroVariant(el: HTMLElement): IosHeroVariant {
  return el.dataset.iosShaderVariant === "phone" ? "phone" : "companion"
}

function readChapter(raw: string | undefined): IosChapter {
  if (raw === "lime" || raw === "coral") return raw
  return "lilac"
}

function readMatrixVariant(el: HTMLElement): IosMatrixVariant {
  return el.dataset.iosShaderVariant === "sheen" ? "sheen" : "matrix"
}

function readActiveRow(el: HTMLElement): number {
  const parsed = Number(el.dataset.iosActiveRow ?? 0)
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : 0
}

function isMotionPaused(el: HTMLElement): boolean {
  return still(el) || el.closest("[data-ios-motion-paused='true']") !== null
}

function pointerAcross(event: PointerEvent, canvas: HTMLCanvasElement): readonly [number, number] | null {
  const rect = canvas.getBoundingClientRect()
  if (rect.width <= 0 || rect.height <= 0) return null
  return [
    Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width)),
    Math.min(1, Math.max(0, (event.clientY - rect.top) / rect.height)),
  ]
}

export const IosHeroShader: Hook = {
  mounted(this: ShaderHook) {
    const root = this.el
    const variant = readHeroVariant(root)
    let chapter: IosChapter = readChapter(root.dataset.iosChapter)
    let paused = isMotionPaused(root)
    let strained = false

    this.island = createCanvasIsland<IosHeroRenderer>(
      root,
      {},
      {
        canvasSelector: ".ios-shader-canvas",
        readyFlag: "iosHeroReady",
        motionSensitive: true,
        continuous: true,
        maxDevicePixelRatio: 1.5,
        browserLoad: async (canvas, size, onDeviceLost) => {
          const {createIosHeroRenderer} = await import("../ios_page/renderer")
          return createIosHeroRenderer(canvas, size, onDeviceLost, {
            variant,
            chapter,
            themeLight: showingTheme() === "light",
            paused: paused || strained,
          })
        },
        interact: ({canvas, renderer, nudge, onReady, onStrain}) => {
          const events = new AbortController()
          const passive = {passive: true, signal: events.signal}

          const apply = () => {
            const current = renderer()
            if (!current) return
            current.setChapter(chapter)
            current.setThemeLight(showingTheme() === "light")
            current.setPaused(paused || strained)
            nudge()
          }

          this.syncState = () => {
            chapter = readChapter(root.dataset.iosChapter)
            paused = isMotionPaused(root)
            apply()
          }

          root.addEventListener(
            "pointermove",
            (event: PointerEvent) => {
              if (event.pointerType !== "mouse") return
              const pos = pointerAcross(event, canvas())
              if (!pos) return
              renderer()?.point(pos)
              nudge()
            },
            passive,
          )
          root.addEventListener(
            "pointerleave",
            () => {
              renderer()?.point(null)
              nudge()
            },
            passive,
          )

          if (variant === "phone") {
            window.addEventListener(
              "ios:chapter-change",
              event => {
                const detail = (event as CustomEvent<{chapter?: string}>).detail
                chapter = readChapter(detail?.chapter)
                root.dataset.iosChapter = chapter
                renderer()?.setChapter(chapter)
                nudge()
              },
              {signal: events.signal},
            )
          }

          window.addEventListener(
            "ios:motion-toggle",
            event => {
              const detail = (event as CustomEvent<{paused?: boolean}>).detail
              paused = Boolean(detail?.paused) || isMotionPaused(root)
              renderer()?.setPaused(paused || strained)
              nudge()
            },
            {signal: events.signal},
          )

          const unwatchTheme = watchTheme(theme => {
            renderer()?.setThemeLight(theme === "light")
            nudge()
          })

          onStrain(nextStrained => {
            strained = nextStrained
            renderer()?.setPaused(paused || strained)
            nudge()
          })

          onReady(apply)

          return () => {
            this.syncState = undefined
            unwatchTheme()
            events.abort()
          }
        },
      },
    )

    this.island.mount()
  },

  updated(this: ShaderHook) {
    this.syncState?.()
  },

  disconnected(this: ShaderHook) {
    this.island?.pause()
  },

  reconnected(this: ShaderHook) {
    this.island?.resume()
  },

  destroyed(this: ShaderHook) {
    this.island?.destroy()
    this.island = undefined
  },
}

export const IosMatrixShader: Hook = {
  mounted(this: ShaderHook) {
    const root = this.el
    const variant = readMatrixVariant(root)
    let activeRow = readActiveRow(root)
    let rowCount = 6
    let paused = isMotionPaused(root)
    let strained = false

    this.island = createCanvasIsland<IosMatrixRenderer>(
      root,
      {},
      {
        canvasSelector: ".ios-shader-canvas",
        readyFlag: "iosMatrixReady",
        motionSensitive: true,
        continuous: true,
        maxDevicePixelRatio: 1.5,
        browserLoad: async (canvas, size, onDeviceLost) => {
          const {createIosMatrixRenderer} = await import("../ios_page/renderer")
          return createIosMatrixRenderer(canvas, size, onDeviceLost, {
            variant,
            activeRow,
            rowCount,
            themeLight: showingTheme() === "light",
            paused: paused || strained,
          })
        },
        interact: ({canvas, renderer, nudge, onReady, onStrain}) => {
          const events = new AbortController()
          const passive = {passive: true, signal: events.signal}

          const apply = () => {
            const current = renderer()
            if (!current) return
            current.setActiveRow(activeRow, rowCount)
            current.setThemeLight(showingTheme() === "light")
            current.setPaused(paused || strained)
            nudge()
          }

          this.syncState = () => {
            activeRow = readActiveRow(root)
            paused = isMotionPaused(root)
            apply()
          }

          root.addEventListener(
            "pointermove",
            (event: PointerEvent) => {
              if (event.pointerType !== "mouse") return
              const pos = pointerAcross(event, canvas())
              if (!pos) return
              renderer()?.point(pos)
              nudge()
            },
            passive,
          )
          root.addEventListener(
            "pointerleave",
            () => {
              renderer()?.point(null)
              nudge()
            },
            passive,
          )

          if (variant === "matrix") {
            window.addEventListener(
              "ios:accordion-change",
              event => {
                const detail = (event as CustomEvent<{index?: number; count?: number}>).detail
                if (typeof detail?.index === "number") activeRow = detail.index
                if (typeof detail?.count === "number" && detail.count > 0) rowCount = detail.count
                root.dataset.iosActiveRow = String(activeRow)
                renderer()?.setActiveRow(activeRow, rowCount)
                nudge()
              },
              {signal: events.signal},
            )
          }

          window.addEventListener(
            "ios:motion-toggle",
            event => {
              const detail = (event as CustomEvent<{paused?: boolean}>).detail
              paused = Boolean(detail?.paused) || isMotionPaused(root)
              renderer()?.setPaused(paused || strained)
              nudge()
            },
            {signal: events.signal},
          )

          const unwatchTheme = watchTheme(theme => {
            renderer()?.setThemeLight(theme === "light")
            nudge()
          })

          onStrain(nextStrained => {
            strained = nextStrained
            renderer()?.setPaused(paused || strained)
            nudge()
          })

          onReady(apply)

          return () => {
            this.syncState = undefined
            unwatchTheme()
            events.abort()
          }
        },
      },
    )

    this.island.mount()
  },

  updated(this: ShaderHook) {
    this.syncState?.()
  },

  disconnected(this: ShaderHook) {
    this.island?.pause()
  },

  reconnected(this: ShaderHook) {
    this.island?.resume()
  },

  destroyed(this: ShaderHook) {
    this.island?.destroy()
    this.island = undefined
  },
}

export const IosSplashInteractive: Hook = {
  mounted(this: InteractiveHook) {
    this.controller = createIosSplashMotion(this.el)
    this.controller.mount()
  },

  destroyed(this: InteractiveHook) {
    this.controller?.destroy()
    this.controller = undefined
  },
}
