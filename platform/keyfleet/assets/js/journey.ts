/**
 * Keyfleet's Regent-block scroll journey (#fleet-loop) and closing fleet board (#fleet-demo).
 *
 * Verified against /review-animations + choreograph standards:
 *   - Progressive bench build: Hero Regent Cube -> 6-Cube bossless peer ring -> ActiveGraph ->
 *     Return Loop cartridge -> Peer-Check arch gate -> 13-Block Regent Crown Treasury pack
 *   - One entrance per container, weighted non-uniform staggers, scale >= 0.92
 *   - Demand-rendered vgpu 0.6.0 studio bench lighting (`keyfleet/journey/shader.ts`)
 */
import {svg} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../../../assets/js/journey/story"
import {mountJourneyGpu} from "../../../assets/js/journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../../../assets/js/journey/motion"
import {railDemoHook} from "../../../assets/js/journey/panel"
import {EASE_IN_OUT, EASE_OUT} from "../../../assets/js/hooks/motion/shared"

const MODES = ["rooms", "work", "treasury"] as const

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".kfj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(el => el.getClientRects().length > 0)
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "keyfleet", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const siwaCart = one(".kfj-cart--siwa")
  const packCart = one(".kfj-cart--pack")
  const gate = one(".kfj-gate")
  const pack = one(".kfj-pack")
  const key = one(".kfj-key")
  const screens = all(pic, ".kfj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const fleetsCount = bindOdo(one(".kfj-ring-head [data-count]"))
  const goalsCount = bindOdo(one(".kfj-dag-name [data-count]"))
  const gaugeKeysCount = bindOdo(one(".kfj-gauge--keys [data-count]"))
  const packKeysCount = bindOdo(one(".kfj-pack [data-count]"))

  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of ["peer-ring", "dag-top", "dag-bot", "return-loop"]) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${wire}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) drawables.set(wire, svg.createDrawable(paths, 0, 0))
  }

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], duration: length * 0.08, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], duration: length * 0.12, ease: EASE_OUT}, at + length * 0.02)
    const count = screens[n - 1]?.querySelector<HTMLElement>("[data-count]")
    if (!count) return
    const odo = odometer(count)
    odo.count(tl, at + length * 0.02, length * 0.18)
    figures.push(odo)
  }

  // 1. Pair once: Your standalone Regent cube lights its local SIWA Key #1 cartridge.
  {
    const c1 = chapter(1)
    const l = c1.length
    runRim(tl, siwaCart, c1.start + l * 0.14, l * 0.24)
    tl.add(siwaCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, c1.start + l * 0.16)
  }

  // 2. Open rooms: Five sibling Regent cubes join around the bossless hexagonal peer ring (scale >= 0.92).
  {
    const c2 = chapter(2)
    const l = c2.length
    tl.add(
      [one(".kfj-ring-head"), one(".kfj-ring-cap"), ...drawn(".kfj-w-ring")],
      {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT},
      c2.start + l * 0.04,
    )
    const ringLine = drawables.get("peer-ring")
    if (ringLine) tl.add(ringLine, {draw: ["0 0", "0 1"], duration: l * 0.28, ease: EASE_IN_OUT}, c2.start + l * 0.06)
    fleetsCount?.count(tl, c2.start + l * 0.08, l * 0.26)

    // Weighted non-uniform arrival around the hexagonal peer ring (organic wave, scale 0.92 -> 1).
    const offsets = [0.08, 0.14, 0.19, 0.23, 0.26]
    all(pic, ".kfj-peer").forEach((peer, i) => {
      tl.add(peer, {opacity: [0, 1], scale: [0.92, 1], duration: l * 0.16, ease: EASE_OUT}, c2.start + (offsets[i] ?? 0.2) * l)
    })
    sendComet(tl, cometOf(pic, "peer-ring"), c2.start + l * 0.28, l * 0.28, l * 0.08)
    showScreen(2, c2.start + l * 0.2, c2)
  }

  // 3. Active graph: Causal DAG draws Goal -> Git Commit & Marimo Notebook cleanly in open space.
  {
    const c3 = chapter(3)
    const l = c3.length
    tl.add(
      [one(".kfj-dag"), one(".kfj-dag-name"), ...drawn(".kfj-w-graph")],
      {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT},
      c3.start + l * 0.04,
    )
    const hit = sendComet(tl, cometOf(pic, "to-graph"), c3.start + l * 0.08, l * 0.16, l * 0.06)
    goalsCount?.count(tl, c3.start + l * 0.1, l * 0.26)
    const dagTop = drawables.get("dag-top")
    const dagBot = drawables.get("dag-bot")
    if (dagTop) tl.add(dagTop, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_OUT}, hit)
    if (dagBot) tl.add(dagBot, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_OUT}, hit + l * 0.04)
    sendComet(tl, cometOf(pic, "dag-top"), hit + l * 0.12, l * 0.18, l * 0.07)
    sendComet(tl, cometOf(pic, "dag-bot"), hit + l * 0.16, l * 0.18, l * 0.07)
    showScreen(3, c3.start + l * 0.2, c3)
  }

  // 4. Return loop: Skill Pack cartridge slots cleanly above ActiveGraph and sends a return comet to the peer ring.
  {
    const c4 = chapter(4)
    const l = c4.length
    tl.add(packCart, {y: [-16, 0], opacity: [0, 1], duration: l * 0.18, ease: EASE_OUT}, c4.start + l * 0.06)
    runRim(tl, packCart, c4.start + l * 0.2, l * 0.16)
    tl.add(packCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c4.start + l * 0.22)
    tl.add(drawn(".kfj-w-loop"), {opacity: [0, 1], duration: l * 0.1}, c4.start + l * 0.16)
    const loopLine = drawables.get("return-loop")
    if (loopLine) tl.add(loopLine, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_IN_OUT}, c4.start + l * 0.18)
    sendComet(tl, cometOf(pic, "return-loop"), c4.start + l * 0.28, l * 0.22, l * 0.08)
    showScreen(4, c4.start + l * 0.2, c4)
  }

  // 5. Peer check: Dual comets converge on the Peer-Check arch gate, 2 pips light, and 2/2 Verified illuminates.
  {
    const c5 = chapter(5)
    const l = c5.length
    tl.add(
      [gate, one(".kfj-gate-name"), ...drawn(".kfj-w-verify")],
      {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT},
      c5.start + l * 0.04,
    )
    const hitA = sendComet(tl, cometOf(pic, "to-gate-a"), c5.start + l * 0.1, l * 0.16, l * 0.06)
    const hitB = sendComet(tl, cometOf(pic, "to-gate-b"), c5.start + l * 0.14, l * 0.16, l * 0.06)
    const verifiedAt = Math.max(hitA, hitB)

    const pips = all(gate, ".kfj-pip__on")
    pips.forEach((pip, i) => {
      tl.add(pip, {opacity: [0, 1], scale: [0.92, 1], duration: l * 0.1, ease: EASE_OUT}, verifiedAt + i * l * 0.06)
    })
    runRim(tl, gate, verifiedAt + l * 0.06, l * 0.16)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, verifiedAt + l * 0.08)

    const outHit = sendComet(tl, cometOf(pic, "out-check"), verifiedAt + l * 0.08, l * 0.14, l * 0.06)
    tl.add(one(".kfj-gauge--check"), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, outHit)
    tl.add(one(".kfj-meter__fill--check"), {scaleX: [0, 1], duration: l * 0.22, ease: EASE_OUT}, outHit + l * 0.02)

    const verdict = one(".kfj-verdict")
    tl.add(verdict, {opacity: [0, 1], duration: l * 0.1}, outHit + l * 0.16)
    runRim(tl, verdict, outHit + l * 0.2, l * 0.16)
    tl.add(verdict.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, outHit + l * 0.22)
    showScreen(5, c5.start + l * 0.22, c5)
  }

  // 6. Fleet keys: Upper bench quiets to 0.25; the 13-Block Regent Crown Treasury Pack & Key #1 keycap illuminate.
  {
    const c6 = chapter(6)
    const l = c6.length
    const dimTargets: Element[] = [
      one(".kfj-ring"),
      one(".kfj-ring-head"),
      one(".kfj-ring-cap"),
      packCart,
      one(".kfj-dag"),
      one(".kfj-dag-name"),
      gate,
      one(".kfj-gate-name"),
      ...drawn(".journey-wire"),
    ]
    if (pic.clientWidth < 520) {
      dimTargets.push(one(".kfj-gauge--check"), one(".kfj-verdict"))
    }
    tl.add(dimTargets, {opacity: [1, 0.25], duration: l * 0.16, ease: EASE_IN_OUT}, c6.start + l * 0.04)
    if (pic.clientWidth >= 520) {
      tl.add(drawn(".kfj-w-keys"), {opacity: [0, 0.4], duration: l * 0.1}, c6.start + l * 0.08)
      tl.add(one(".kfj-gauge--keys"), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, c6.start + l * 0.12)
      gaugeKeysCount?.count(tl, c6.start + l * 0.14, l * 0.26)
      tl.add(one(".kfj-meter__fill--keys"), {scaleX: [0, 0.88], duration: l * 0.24, ease: EASE_OUT}, c6.start + l * 0.14)
    }

    tl.add(pack, {opacity: [0, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c6.start + l * 0.14)
    tl.add(key, {opacity: [0, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, c6.start + l * 0.22)
    packKeysCount?.count(tl, c6.start + l * 0.2, l * 0.26)

    // Light the 13 Regent Crown unit blocks from the base row upward into the three peaks.
    const glows = all(pack, ".kfj-crown__glow")
    glows.forEach((glow, i) => {
      const offset = (i * 0.016 - i * i * 0.0004) * l
      tl.add(glow, {opacity: [0, 1], duration: l * 0.14, ease: EASE_OUT}, c6.start + l * 0.24 + offset)
    })

    runRim(tl, pack, c6.start + l * 0.36, l * 0.2)
    tl.add(pack.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c6.start + l * 0.4)
    showScreen(6, c6.start + l * 0.16, c6)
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
