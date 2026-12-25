import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import type {FooterRenderer} from "../footer_art/renderer"
import {watchTheme} from "../theme"
import type {Hook} from "../hook_composition"

type FooterHook = {el: HTMLElement; art?: CanvasIslandController}

export const FooterArt: Hook = {
  mounted(this: FooterHook) {
    const root = this.el
    const cloak = root.dataset.footerArt === "cloak"
    this.art = createCanvasIsland<FooterRenderer>(
      root,
      {supportsWebGpu: () => typeof WebGL2RenderingContext !== "undefined"},
      {
        canvasSelector: "canvas",
        readyFlag: "artReady",
        continuous: true,
        motionSensitive: true,
        maxDevicePixelRatio: 2,
        maxDrawingBufferPixels: 2_073_600,
        async browserLoad(canvas, size, lost) {
          const {loadArt} = await import("../footer_art/renderer")
          return loadArt(canvas, size, lost, cloak)
        },
        interact(island) {
          const control = root.querySelector("button")!
          const toggle = () => {
            const paused = root.toggleAttribute("data-paused")
            control.setAttribute("aria-label", paused ? "Play animation" : "Pause animation")
            island.nudge()
          }
          control.addEventListener("click", toggle)
          const unwatch = cloak && watchTheme((theme) => {
            const renderer = island.renderer()
            if (renderer) {
              renderer.theme = theme
              island.nudge()
            }
          })
          return () => {
            if (unwatch) unwatch()
            control.removeEventListener("click", toggle)
          }
        },
      },
    )
    this.art.mount()
  },
  destroyed(this: FooterHook) {
    this.art?.destroy()
  },
}
