import {createScope, createTimeline, svg, type Scope, type Timeline} from "animejs"
import {still} from "../hooks/motion/shared"

// Walk the projected edges, so a point stays on the plotted slope at any size.
export function climb(land: SVGSVGElement, tl: Timeline, start: number, duration: number) {
  const path = land.querySelector<SVGPathElement>(".tt-land__route")!
  const {translateX, translateY} = svg.createMotionPath(path)
  tl.add(land.querySelector(".tt-land__cursor")!, {
    translateX, translateY, duration, ease: "linear",
    opacity: [
      {from: 0, to: 1, duration: duration * 0.06},
      {to: 1, duration: duration * 0.88},
      {to: 0, duration: duration * 0.06},
    ],
  }, start)
  tl.add(land.querySelector(".tt-land__halo")!, {
    opacity: [0.18, 0.5, 0.18], duration: duration * 0.2,
  }, start + duration * 0.95)
}

type AscentHook = {el: SVGSVGElement; scope?: Scope; motion?: MutationObserver}

export const TechtreeAscent = {
  mounted(this: AscentHook) {
    const root = this.el
    const scope = createScope({root, mediaQueries: {reduced: "(prefers-reduced-motion: reduce)"}})
    this.scope = scope.add(() => {
      if (still(root)) return
      const tl = createTimeline({autoplay: false})
      climb(root, tl, 0, 3800)
      const watch = new IntersectionObserver(([entry]) => {
        if (entry?.isIntersecting) {
          watch.disconnect()
          tl.play()
        }
      })
      watch.observe(root)
      return () => watch.disconnect()
    })
    this.motion = new MutationObserver(() => scope.refresh())
    this.motion.observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ["data-motion"]})
  },
  destroyed(this: AscentHook) {
    this.motion?.disconnect()
    this.scope?.revert()
  },
}
