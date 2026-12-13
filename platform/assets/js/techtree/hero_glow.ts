import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import type {GlowRenderer} from "./hero_glow_renderer"

type GlowHook = {
  el: HTMLElement
  island?: CanvasIslandController
  motion?: MutationObserver
  sync?: () => void
}

export const TechtreeGlow = {
  mounted(this: GlowHook) {
    const root = this.el
    const island = createCanvasIsland<GlowRenderer>(root, {
      motionQuery: () => matchMedia("(prefers-reduced-motion: reduce), (forced-colors: active)"),
    }, {
      canvasSelector: "canvas",
      readyFlag: "glowReady",
      motionSensitive: true,
      continuous: true,
      // The picture contains only broad, soft washes. Keep the full-size text in HTML.
      maxDevicePixelRatio: 0.5,
      maxDrawingBufferPixels: 160_000,
      browserLoad: async (canvas, size, lost) => {
        const {createGlow} = await import("./hero_glow_renderer")
        return createGlow(canvas, size, lost)
      },
      interact({renderer, onStrain}) {
        onStrain(held => renderer()?.hold(held))
        return () => {}
      },
    })
    this.island = island
    this.sync = () => {
      if (root.closest('[data-motion="reduced"]')) island.destroy()
      else island.mount()
    }
    this.motion = new MutationObserver(this.sync)
    this.motion.observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ["data-motion"]})
    this.sync()
  },
  disconnected(this: GlowHook) {
    this.motion?.disconnect()
    this.island?.pause()
  },
  reconnected(this: GlowHook) {
    this.motion?.observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ["data-motion"]})
    this.sync?.()
    if (!this.el.closest('[data-motion="reduced"]')) this.island?.resume()
  },
  destroyed(this: GlowHook) {
    this.motion?.disconnect()
    this.island?.destroy()
  },
}
