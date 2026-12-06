/**
 * Shared scroll-scrubbed panel story and vertical-rail closing demo builders for
 * product journeys that plug a user's wallet or agent into three live channels
 * (Autolaunch and Keyfleet), using the shared kit (`journey/story.ts`, `journey/motion.ts`).
 */
import {createScope, createTimeline, type Scope, type Timeline} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "./story"
import {cometOf, odometer, runRim, sendComet} from "./motion"
import {EASE_OUT, lastInputByPointer, still} from "../hooks/motion/shared"
import {onFirstSight} from "../hooks/motion/reveals"

export type PanelStoryConfig = {
  prefix: string
  modes: readonly [string, string, string]
  callWire: string
  firstAnswerWire: string
  secondAnswerWire: string
  actorSelector: string
  topSelector: string
  firstGlowSelector: string
  secondGlowSelector: string
}

export type RailDemoConfig = {
  prefix: string
  modes: readonly [string, string, string]
}

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) =>
  [...root.querySelectorAll<E>(selector)]

export function panelJourneyHook(config: PanelStoryConfig) {
  const {
    prefix,
    modes,
    callWire,
    firstAnswerWire,
    secondAnswerWire,
    actorSelector,
    topSelector,
    firstGlowSelector,
    secondGlowSelector,
  } = config

  return journeyHook(({stage, timeline: tl, chapter}: Scene) => {
    const one = (selector: string) => all(stage, selector).find(el => el.getClientRects().length > 0)!
    const of = (selector: string, mode: string) => one(`${selector}[data-mode="${mode}"]`)
    const actor = one(actorSelector)
    const firstGlow = one(firstGlowSelector)
    const secondGlow = one(secondGlowSelector)
    const topNode = one(topSelector)
    const readout = one(`.${prefix}-readout`)
    const screens = all(stage, `.${prefix}-screen`)
    const chip = (n: number) => screens[n - 1].querySelector<HTMLElement>(`.${prefix}-chip`)!
    const figures: ReturnType<typeof odometer>[] = []

    const show = (n: number, at: number, {length}: Chapter) => {
      tl.add(screens[n - 2], {opacity: [1, 0], duration: length * 0.05}, at)
      tl.add(screens[n - 1], {opacity: [0, 1], duration: length * 0.06}, at)
      runRim(tl, readout, at, length * 0.14)
      const count = screens[n - 1].querySelector<HTMLElement>("[data-count]")
      if (!count) return
      const figure = odometer(count)
      figure.count(tl, at, length * 0.22)
      figures.push(figure)
    }

    // Chapter 1: actor sends intent/pairing up to the top badge and receives confirmation.
    const c1 = chapter(1)
    tl.add(firstGlow, {opacity: [1, 0], duration: c1.length * 0.06}, c1.start + c1.length * 0.04)
    const reached = sendComet(
      tl,
      cometOf(stage, callWire),
      c1.start + c1.length * 0.12,
      c1.length * 0.26,
      c1.length * 0.08,
    )
    runRim(tl, topNode, reached, c1.length * 0.14)
    const returned = sendComet(
      tl,
      cometOf(stage, firstAnswerWire),
      reached + c1.length * 0.04,
      c1.length * 0.26,
      c1.length * 0.08,
    )
    tl.add(firstGlow, {opacity: [0, 1], duration: c1.length * 0.06}, returned)
    runRim(tl, actor, returned, c1.length * 0.16)

    // Chapters 2-4: each channel cable plugs into its socket on the hub, lights its stream,
    // and carries comets into the actor while the readout updates with its live count.
    modes.forEach((mode, i) => {
      const c = chapter(i + 2)
      const {start, length} = c
      if (i === 0) tl.add(firstGlow, {opacity: [1, 0], duration: length * 0.08}, start)
      tl.add(of(`.${prefix}-loose`, mode), {opacity: [1, 0], duration: length * 0.12}, start + length * 0.04)
      const cable = of(`.${prefix}-cable`, mode).querySelector("[data-wire]")!
      tl.add(cable, {strokeDashoffset: [-100, 0], duration: length * 0.22, ease: EASE_OUT}, start + length * 0.08)
      const plugged = start + length * 0.3
      const socket = of(`.${prefix}-socket`, mode)
      runRim(tl, socket.querySelector(`.${prefix}-socket__port`)!, plugged, length * 0.14, true)
      tl.add(socket.querySelector(`.${prefix}-glow`)!, {opacity: [0, 1], duration: length * 0.08}, plugged)
      const intake = of(`.${prefix}-feed`, mode)
      tl.add(intake, {opacity: [0, 1], duration: length * 0.1}, plugged)
      tl.add(intake.querySelector(".journey-flow")!, {x: ["0%", "-30%"], duration: LENGTH - 1 - plugged}, plugged)
      const comet = cometOf(stage, mode)
      const lands = sendComet(tl, comet, plugged + length * 0.04, length * 0.2, length * 0.08)
      sendComet(tl, comet, plugged + length * 0.28, length * 0.2, length * 0.08)
      show(i + 2, lands, c)
    })

    // Chapter 5: all three channels fire together, round-trip completes, and actor lights settled/verified.
    const c5 = chapter(5)
    for (const mode of modes) {
      sendComet(tl, cometOf(stage, mode), c5.start + c5.length * 0.02, c5.length * 0.14, c5.length * 0.05)
    }
    const again = sendComet(tl, cometOf(stage, callWire), c5.start + c5.length * 0.08, c5.length * 0.16, c5.length * 0.05)
    runRim(tl, topNode, again, c5.length * 0.12)
    const settled = sendComet(
      tl,
      cometOf(stage, secondAnswerWire),
      again + c5.length * 0.02,
      c5.length * 0.16,
      c5.length * 0.05,
    )
    tl.add(secondGlow, {opacity: [0, 1], duration: c5.length * 0.06}, settled)
    runRim(tl, actor, settled, c5.length * 0.14)
    show(5, settled, c5)
    runRim(tl, chip(5), settled + c5.length * 0.06, c5.length * 0.12)

    // Chapter 6: readout turns to the closing chapter and highlights its status chip.
    const c6 = chapter(6)
    const closing = c6.start + c6.length * 0.08
    show(6, closing, c6)
    runRim(tl, chip(6), closing + c6.length * 0.14, c6.length * 0.12)

    return () => {
      for (const figure of figures) figure.restore()
    }
  })
}

type DemoHook = {el: HTMLElement; scope?: Scope; mode?: string}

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
          const run = 640
          const passes = (y: number) => (run * ((1 - (end - y) / length) * 100 + 4)) / 128

          flight = createTimeline({onComplete: self => self.revert()})
          sendComet(flight, cometOf(root, `rail-${mode}`), 0, run, 240)
          rows.forEach((row, i) => {
            const at = passes(Number(nodes[i]?.getAttribute("cy") ?? end))
            flight!.add(row, {opacity: {from: 0}, x: {from: -8}, duration: 260, ease: EASE_OUT}, at)
            if (nodes[i]) flight!.add(nodes[i], {opacity: [0.4, 1, 0.4], duration: 360}, at)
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
