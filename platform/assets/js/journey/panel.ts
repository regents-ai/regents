/**
 * Shared vertical-rail closing demo builder for Autolaunch (#markets-demo) and
 * Keyfleet (#fleet-demo). Each product's scroll journey now owns its own bespoke
 * vgpu 0.6.0 + Anime.js 5 story.
 */
import {createScope, createTimeline, type Scope, type Timeline} from "animejs"
import {cometOf, sendComet} from "./motion"
import {EASE_OUT, lastInputByPointer, still} from "../hooks/motion/shared"
import {onFirstSight} from "../hooks/motion/reveals"

export type RailDemoConfig = {
  prefix: string
  modes: readonly [string, string, string]
}

type DemoHook = {el: HTMLElement; scope?: Scope; mode?: string}

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

export function railDemoHook({prefix, modes}: RailDemoConfig) {
  return {
    mounted(this: DemoHook) {
      const root = this.el
      const scope = createScope({root})
      this.mode = root.dataset.mode
      let flight: Timeline | undefined

      this.scope = scope.add(() => {
        scope.add("arrive", (play: boolean) => {
          flight?.revert()
          flight = undefined
          if (!play || still(root)) return
          const mode = root.dataset.mode ?? modes[0]
          const rail = root.querySelector<SVGPathElement>(`[data-wire="rail-${mode}"]`)
          if (!rail) return
          const rows = all(root, `.${prefix}-demo__row`)
          const nodes = all<SVGCircleElement>(root, `.${prefix}-demo__node`)
          const length = rail.getTotalLength()
          const end = rail.getPointAtLength(length).y
          const run = 240
          const passes = (y: number) => Math.min(110, (run * ((1 - (end - y) / length) * 100 + 4)) / 128)

          flight = createTimeline({onComplete: self => self.revert()})
          sendComet(flight, cometOf(root, `rail-${mode}`), 0, run, 140)
          rows.forEach((row, i) => {
            const at = Math.min(90, passes(Number(nodes[i]?.getAttribute("cy") ?? end)))
            flight!.add(row, {opacity: {from: 0}, x: {from: -6}, duration: 180, ease: EASE_OUT}, at)
            if (nodes[i]) flight!.add(nodes[i], {opacity: [0.4, 1, 0.4], duration: 220, ease: EASE_OUT}, at)
          })
        })

        const tabs = all(root, "[role='tab']")
        const keys = (event: KeyboardEvent) => {
          const here = tabs.indexOf(event.target as HTMLElement)
          if (here < 0) return
          const to = {ArrowRight: here + 1, ArrowLeft: here - 1 + tabs.length, Home: 0, End: tabs.length - 1}[
            event.key
          ]
          if (to === undefined) return
          event.preventDefault()
          const next = tabs[to % tabs.length]
          next.focus()
          next.click()
        }
        root.addEventListener("keydown", keys)
        const screen = root.querySelector<HTMLElement>(`.${prefix}-demo__screen`)
        const sight = screen ? onFirstSight(screen, () => scope.methods.arrive(true)) : () => {}
        return () => {
          root.removeEventListener("keydown", keys)
          sight()
          flight?.revert()
        }
      })
    },

    updated(this: DemoHook) {
      const mode = this.el.dataset.mode
      if (mode === this.mode) return
      this.mode = mode
      this.scope?.methods.arrive(lastInputByPointer())
    },

    destroyed(this: DemoHook) {
      this.scope?.revert()
    },
  }
}
