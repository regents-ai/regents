/**
 * Keyfleet's bespoke vgpu + Anime.js 5 scroll journey (#fleet-loop) and closing
 * interactive fleet board demo (#fleet-demo).
 *
 * Drives `keyfleet_journey.wgsl` on demand from one scroll-scrubbed Anime.js 5
 * timeline (`journey/story.ts`) across six distinct multi-agent chapters:
 *   1. Pair once: Local agent pairs cryptographically into Key #1 SIWA Seal.
 *   2. Open rooms: Three peer agent cubes expand cleanly inside Open Peer Rooms
 *      with staggered presence (zero central boss) and fleet count odometer.
 *   3. Active graph: Causal DAG draws Goal -> Git Commit & Marimo Notebook edges
 *      via Anime.js 5 `svg.createDrawable`, rolling real starting goals count.
 *   4. Return loop: Recurring Skill Packs card lights, orbital schedule rail draws
 *      down into the workspace, and pack chips stagger in.
 *   5. Peer check: Dual opposing verification comets converge on the ActiveGraph
 *      artifacts, stamping `2/2 Independent Peer Checks` and flipping the SIWA
 *      seal to verified emerald.
 *   6. Fleet keys: Personal, Trading, and Classic #1 Treasury pillars rise in
 *      staggered quorum formation as 1,024 Keys counts up and treasury splits light.
 */
import {stagger, svg} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {railDemoHook} from "../journey/panel"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"

const MODES = ["rooms", "work", "treasury"] as const

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".kfj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "keyfleet", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const local = one(".kfj-local")
  const seal = one(".kfj-seal")
  const schedule = one(".kfj-schedule")
  const rooms = one(".kfj-rooms")
  const graph = one(".kfj-graph")
  const verify = one(".kfj-verify")
  const modes = all(pic, ".kfj-mode")
  const classicMode = one(".kfj-mode--classic")
  const readout = one(".kfj-readout")
  const screens = all(pic, ".kfj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const fleetsCount = bindOdo(rooms.querySelector<HTMLElement>("[data-count]"))
  const goalsCount = bindOdo(graph.querySelector<HTMLElement>("[data-count]"))
  const packsCount = bindOdo(schedule.querySelector<HTMLElement>("[data-count]"))
  const keysCount = bindOdo(classicMode.querySelector<HTMLElement>("[data-count]"))

  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of [
    "pair",
    "to-rooms",
    "rooms-graph",
    "dag-top",
    "dag-bot",
    "loop-rail",
    "verify-a",
    "verify-b",
    "quorum-l",
    "quorum-c",
    "quorum-r",
  ]) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${wire}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) drawables.set(wire, svg.createDrawable(paths, 0, 0))
  }

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], y: [0, -6], duration: length * 0.08, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], y: [8, 0], duration: length * 0.12, ease: EASE_OUT}, at + length * 0.02)
    runRim(tl, readout, at, length * 0.16)
    const count = screens[n - 1]?.querySelector<HTMLElement>("[data-count]")
    if (!count) return
    const odo = odometer(count)
    odo.count(tl, at + length * 0.02, length * 0.16)
    figures.push(odo)
  }

  // 1. Pair once: Local runtime signs into Key #1 SIWA Seal.
  {
    const c1 = chapter(1)
    const l = c1.length
    const pairWire = drawables.get("pair")
    if (pairWire) tl.add(pairWire, {draw: ["0 0", "0 1"], duration: l * 0.24, ease: EASE_OUT}, c1.start + l * 0.08)
    const reached = sendComet(tl, cometOf(pic, "pair"), c1.start + l * 0.2, l * 0.28, l * 0.1)
    runRim(tl, local, c1.start + l * 0.1, l * 0.2)
    tl.add(one(".kfj-seal__lit"), {opacity: [0, 1], duration: l * 0.14}, reached)
    runRim(tl, seal, reached, l * 0.2)
  }

  // 2. Open rooms: Peer cluster expands inside Open Peer Rooms (no central boss).
  {
    const c2 = chapter(2)
    const l = c2.length
    const toRooms = drawables.get("to-rooms")
    if (toRooms) tl.add(toRooms, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_OUT}, c2.start + l * 0.04)
    const hit = sendComet(tl, cometOf(pic, "to-rooms"), c2.start + l * 0.12, l * 0.22, l * 0.08)
    tl.add(rooms, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.22, ease: EASE_OUT}, c2.start + l * 0.08)
    tl.add(rooms.querySelector(".kfj-rooms__lit")!, {opacity: [0, 1], duration: l * 0.14}, hit)
    runRim(tl, rooms, hit, l * 0.18)
    fleetsCount?.count(tl, c2.start + l * 0.12, l * 0.22)
    tl.add(
      all(rooms, ".kfj-peer"),
      {opacity: [0.25, 1], scale: [0.86, 1], y: [8, 0], duration: l * 0.2, delay: stagger(l * 0.07), ease: EASE_OUT},
      c2.start + l * 0.22,
    )
    showScreen(2, hit, c2)
  }

  // 3. Active graph: Causal DAG builds Goal -> Git Commit & Marimo Notebook edges.
  {
    const c3 = chapter(3)
    const l = c3.length
    const bridge = drawables.get("rooms-graph")
    if (bridge) tl.add(bridge, {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_OUT}, c3.start + l * 0.04)
    const hit = sendComet(tl, cometOf(pic, "rooms-graph"), c3.start + l * 0.1, l * 0.18, l * 0.06)
    tl.add(graph, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.22, ease: EASE_OUT}, c3.start + l * 0.08)
    tl.add(graph.querySelector(".kfj-graph__lit")!, {opacity: [0, 1], duration: l * 0.14}, hit)
    runRim(tl, graph, hit, l * 0.18)
    goalsCount?.count(tl, c3.start + l * 0.12, l * 0.22)

    tl.add(
      all(graph, ".kfj-node"),
      {opacity: [0.25, 1], x: [-8, 0], duration: l * 0.16, delay: stagger(l * 0.06), ease: EASE_OUT},
      c3.start + l * 0.12,
    )
    const dagTop = drawables.get("dag-top")
    const dagBot = drawables.get("dag-bot")
    if (dagTop) tl.add(dagTop, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.2)
    if (dagBot) tl.add(dagBot, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.24)
    sendComet(tl, cometOf(pic, "dag-top"), c3.start + l * 0.3, l * 0.18, l * 0.07)
    sendComet(tl, cometOf(pic, "dag-bot"), c3.start + l * 0.34, l * 0.18, l * 0.07)
    showScreen(3, c3.start + l * 0.18, c3)
  }

  // 4. Return loop: Installable Skill Packs card activates and loops back into the graph.
  {
    const c4 = chapter(4)
    const l = c4.length
    tl.add(schedule, {opacity: [0.34, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, c4.start + l * 0.04)
    tl.add(schedule.querySelector(".kfj-schedule__lit")!, {opacity: [0, 1], duration: l * 0.12}, c4.start + l * 0.12)
    runRim(tl, schedule, c4.start + l * 0.12, l * 0.16)
    packsCount?.count(tl, c4.start + l * 0.1, l * 0.22)
    tl.add(
      all(schedule, ".kfj-pack-chip"),
      {opacity: [0.25, 1], y: [6, 0], duration: l * 0.16, delay: stagger(l * 0.06), ease: EASE_OUT},
      c4.start + l * 0.14,
    )
    const loopRail = drawables.get("loop-rail")
    if (loopRail) tl.add(loopRail, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_IN_OUT}, c4.start + l * 0.16)
    const looped = sendComet(tl, cometOf(pic, "loop-rail"), c4.start + l * 0.24, l * 0.2, l * 0.08)
    runRim(tl, graph, looped, l * 0.14)
    showScreen(4, c4.start + l * 0.2, c4)
  }

  // 5. Peer check: Dual independent verification conduits converge, stamping 2/2 Verified
  // and cleanly swapping the SIWA seal badge without overlap.
  {
    const c5 = chapter(5)
    const l = c5.length
    const va = drawables.get("verify-a")
    const vb = drawables.get("verify-b")
    if (va) tl.add(va, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, c5.start + l * 0.02)
    if (vb) tl.add(vb, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, c5.start + l * 0.05)
    const hitA = sendComet(tl, cometOf(pic, "verify-a"), c5.start + l * 0.08, l * 0.12, l * 0.05)
    const hitB = sendComet(tl, cometOf(pic, "verify-b"), c5.start + l * 0.1, l * 0.12, l * 0.05)
    const verifiedAt = Math.max(hitA, hitB)

    tl.add(verify, {opacity: [0, 1], y: [6, 0], scale: [0.97, 1], duration: l * 0.14, ease: EASE_OUT}, verifiedAt)
    runRim(tl, verify, verifiedAt + l * 0.02, l * 0.16)
    tl.add(one(".kfj-seal__lit"), {opacity: [1, 0], duration: l * 0.05}, verifiedAt - l * 0.02)
    tl.add(one(".kfj-seal__verified"), {opacity: [0, 1], duration: l * 0.1}, verifiedAt)
    tl.add(one(".kfj-badge--pair"), {opacity: [1, 0], y: [0, -3], duration: l * 0.04, ease: EASE_IN_OUT}, verifiedAt - l * 0.02)
    tl.add(one(".kfj-badge--ok"), {opacity: [0, 1], y: [3, 0], duration: l * 0.06, ease: EASE_OUT}, verifiedAt + l * 0.03)
    showScreen(5, c5.start + l * 0.18, c5)
  }

  // 6. Fleet keys: Personal, Trading, and Classic #1 Treasury pillars rise in quorum formation.
  {
    const c6 = chapter(6)
    const l = c6.length
    for (const id of ["quorum-l", "quorum-c", "quorum-r"]) {
      const w = drawables.get(id)
      if (w) tl.add(w, {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_OUT}, c6.start + l * 0.03)
    }
    sendComet(tl, cometOf(pic, "quorum-l"), c6.start + l * 0.1, l * 0.14, l * 0.05)
    sendComet(tl, cometOf(pic, "quorum-c"), c6.start + l * 0.11, l * 0.14, l * 0.05)
    const arrived = sendComet(tl, cometOf(pic, "quorum-r"), c6.start + l * 0.12, l * 0.14, l * 0.05)

    tl.add(
      modes,
      {opacity: [0.34, 1], y: [10, 0], duration: l * 0.18, delay: stagger(l * 0.05), ease: EASE_OUT},
      c6.start + l * 0.1,
    )
    tl.add(classicMode.querySelector(".kfj-mode__lit")!, {opacity: [0, 1], duration: l * 0.12}, arrived)
    runRim(tl, classicMode, arrived, l * 0.16)
    keysCount?.count(tl, c6.start + l * 0.16, l * 0.22)
    showScreen(6, c6.start + l * 0.18, c6)
  }

  return () => {
    gpu.destroy()
    for (const figure of figures) figure.restore()
  }
}

export const KeyfleetJourney = journeyHook(story)

export const KeyfleetDemo = railDemoHook({
  prefix: "kfj",
  modes: MODES,
})
