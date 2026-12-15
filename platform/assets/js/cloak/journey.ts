/**
 * Cloak's 4-mode Live Schematic scroll journey (#cloak-journey, RegentsWeb.Cloak.Journey).
 *
 * Wires the real Cloak macOS window directly into the animated SVG conduit bench:
 * airgap loop, 127.0.0.1:8742 firewall gate, Idle Cap peer fan-out, and split
 * shielded vault vs. non-shielded public payment rails.
 *
 * All motion uses GPU-composited `transform`, `opacity`, and SVG `stroke-dashoffset`.
 */
import {svg, type Timeline} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function makeDrawables(pic: HTMLElement, names: readonly string[]) {
  const map = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of names) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${wire}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) map.set(wire, svg.createDrawable(paths, 0, 0))
  }
  return map
}

function bindScreenHeader(pic: HTMLElement, tl: Timeline) {
  const screens = all(pic, ".ckj-screen")
  const modePills = all(pic, ".ckj-mode-pill")

  return (n: number, at: number, {length}: Chapter) => {
    if (n > 1) {
      const prevScreen = screens[n - 2]
      if (prevScreen) tl.add(prevScreen, {opacity: [1, 0], duration: length * 0.1, ease: EASE_IN_OUT}, at)
      const prevPill = modePills[n - 2]
      if (prevPill) tl.add(prevPill, {opacity: [1, 0.42], duration: length * 0.12, ease: EASE_IN_OUT}, at)
    }
    const nextScreen = screens[n - 1]
    if (nextScreen) tl.add(nextScreen, {opacity: [0, 1], duration: length * 0.14, ease: EASE_OUT}, at + length * 0.03)
    const nextPill = modePills[n - 1]
    if (nextPill) tl.add(nextPill, {opacity: [0.42, 1], duration: length * 0.14, ease: EASE_OUT}, at + length * 0.03)
  }
}

function story(scene: Scene) {
  const {root, stage, picture, timeline: tl, chapter} = scene
  const pic = picture.querySelector<HTMLElement>(".ckj-pic")
  if (!pic) return

  const chapters = [1, 2, 3, 4].map(chapter)
  const gpu = mountJourneyGpu(root, stage, "cloak", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const showScreen = bindScreenHeader(pic, tl)
  const drawn = (sel: string) => all(pic, sel).filter(el => el.getClientRects().length > 0)
  const one = (sel: string) => pic.querySelector<HTMLElement>(sel)!

  const appFrame = one(".ckj-v2-app")
  const shots = [1, 2, 3, 4].map(n => one(`.ckj-v2-shot--${n}`))
  const focuses = [1, 2, 3, 4].map(n => one(`.ckj-v2-focus--${n}`))
  const navPin = one(".ckj-v2-navpin")
  const localCard = one(".ckj-v2-local-card")
  const gate = one(".ckj-v2-gate")
  const blockBadge = one(".ckj-v2-block")
  const cloud = one(".ckj-v2-cloud")
  const cap = one(".ckj-v2-cap")
  const peers = all(pic, ".ckj-v2-peer")
  const gauge = one(".ckj-v2-gauge")
  const bridge = one(".ckj-v2-bridge")
  const vault = one(".ckj-v2-vault")
  const publicRails = one(".ckj-v2-public")
  const key = one(".ckj-v2-key")

  const figures: ReturnType<typeof odometer>[] = []
  const countEl = gauge.querySelector<HTMLElement>("[data-count]")
  const earnCutCount = countEl ? odometer(countEl) : undefined
  if (earnCutCount) figures.push(earnCutCount)

  const drawables = makeDrawables(pic, [
    "airgap",
    "to-gate",
    "to-cloud",
    "to-earn",
    "earn-p1",
    "earn-p2",
    "earn-p3",
    "earn-pay",
    "to-vault",
    "earn-to-public",
  ])

  // 01. Local AI: Airgap wire wraps the live Cloak window, Local card & model chips illuminate
  {
    const c1 = chapter(1)
    const l = c1.length
    const airgap = drawables.get("airgap")
    if (airgap) tl.add(airgap, {draw: ["0 0", "0 1"], duration: l * 0.36, ease: EASE_IN_OUT}, c1.start + l * 0.04)
    sendComet(tl, cometOf(pic, "airgap"), c1.start + l * 0.22, l * 0.36, l * 0.12)
    tl.add(focuses[0]!, {opacity: [0.85, 1], duration: l * 0.2, ease: EASE_OUT}, c1.start)
    runRim(tl, appFrame, c1.start + l * 0.26, l * 0.26)
    tl.add(appFrame.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.16}, c1.start + l * 0.3)
    runRim(tl, localCard, c1.start + l * 0.18, l * 0.24)
    tl.add(localCard.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.16}, c1.start + l * 0.22)
    all(localCard, ".ckj-model").forEach((pill, i) => {
      tl.add(pill, {opacity: [0.74, 1], scale: [0.96, 1], duration: l * 0.16, ease: EASE_OUT}, c1.start + l * (0.2 + i * 0.08))
    })
  }

  // 02. Private Cloud: App swaps to Firewall Test, sidebar beacon moves to Cloud, comet fires through 127.0.0.1:8742 gate to Cloud Providers card
  {
    const c2 = chapter(2)
    const l = c2.length
    tl.add([localCard, focuses[0]!], {opacity: [1, 0], duration: l * 0.12, ease: EASE_IN_OUT}, c2.start)
    tl.add(shots[0]!, {opacity: [1, 0], duration: l * 0.14, ease: EASE_IN_OUT}, c2.start + l * 0.02)
    tl.add(shots[1]!, {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c2.start + l * 0.02)
    tl.add(navPin, {y: [0, 44.8], duration: l * 0.16, ease: EASE_OUT}, c2.start + l * 0.04)
    tl.add(focuses[1]!, {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c2.start + l * 0.06)

    tl.add([gate, ...drawn(".ckj-w-cloud")], {opacity: [0, 1], duration: l * 0.1, ease: EASE_OUT}, c2.start + l * 0.04)
    const toGate = drawables.get("to-gate")
    if (toGate) tl.add(toGate, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_IN_OUT}, c2.start + l * 0.04)
    const gateHit = sendComet(tl, cometOf(pic, "to-gate"), c2.start + l * 0.05, l * 0.11, l * 0.05)

    tl.add(blockBadge, {opacity: [0, 1], y: [5, 0], duration: l * 0.08, ease: EASE_OUT}, gateHit)
    all(gate, ".ckj-pip__on").forEach((pip, i) => {
      tl.add(pip, {opacity: [0, 1], scale: [0.9, 1], duration: l * 0.06, ease: EASE_OUT}, gateHit + i * l * 0.025)
    })
    runRim(tl, gate, gateHit + l * 0.01, l * 0.14)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.08}, gateHit + l * 0.02)

    const toCloud = drawables.get("to-cloud")
    if (toCloud) tl.add(toCloud, {draw: ["0 0", "0 1"], duration: l * 0.09, ease: EASE_OUT}, gateHit + l * 0.02)
    const cloudHit = sendComet(tl, cometOf(pic, "to-cloud"), gateHit + l * 0.03, l * 0.1, l * 0.05)
    tl.add(cloud, {opacity: [0, 1], y: [8, 0], duration: l * 0.12, ease: EASE_OUT}, cloudHit - l * 0.06)
    all(cloud, ".ckj-provider").forEach((row, i) => {
      tl.add(row, {opacity: [0, 1], x: [-6, 0], duration: l * 0.08, ease: EASE_OUT}, cloudHit - l * 0.02 + i * l * 0.025)
    })
    runRim(tl, cloud, cloudHit + l * 0.02, l * 0.14)
    tl.add(cloud.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.08}, cloudHit + l * 0.03)
    showScreen(2, c2.start + l * 0.05, c2)
  }

  const narrow = pic.clientWidth < 520

  // 03. P2P Work to Earn: App swaps to Darkbloom, comet fans through Idle Cap to Darkbloom/Antseed/Taskmarket + 0% cut gauge
  {
    const c3 = chapter(3)
    const l = c3.length
    tl.add(focuses[1]!, {opacity: [1, 0], duration: l * 0.1}, c3.start)
    if (narrow) {
      tl.add([gate, cloud, ...drawn(".ckj-w-cloud")], {opacity: [1, 0], duration: l * 0.1, ease: EASE_IN_OUT}, c3.start)
    }
    tl.add(shots[1]!, {opacity: [1, 0], duration: l * 0.14, ease: EASE_IN_OUT}, c3.start + l * 0.02)
    tl.add(shots[2]!, {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.02)
    tl.add(navPin, {y: [44.8, 89.6], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.04)
    tl.add(focuses[2]!, {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.06)

    tl.add([cap, ...drawn(".ckj-w-earn")], {opacity: [0, 1], duration: l * 0.09, ease: EASE_OUT}, c3.start + l * 0.03)
    const toEarn = drawables.get("to-earn")
    if (toEarn) tl.add(toEarn, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_IN_OUT}, c3.start + l * 0.03)
    const capHit = sendComet(tl, cometOf(pic, "to-earn"), c3.start + l * 0.04, l * 0.11, l * 0.05)
    runRim(tl, cap, capHit, l * 0.12)
    tl.add(cap.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.07}, capHit + l * 0.01)

    ;(["earn-p1", "earn-p2", "earn-p3"] as const).forEach((wireName, i) => {
      const line = drawables.get(wireName)
      const at = capHit + i * l * 0.025
      if (line) tl.add(line, {draw: ["0 0", "0 1"], duration: l * 0.09, ease: EASE_OUT}, at)
      sendComet(tl, cometOf(pic, wireName), at + l * 0.015, l * 0.1, l * 0.04)
      const peer = peers[i]
      if (peer) tl.add(peer, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.09, ease: EASE_OUT}, at + l * 0.03)
    })

    const earnPay = drawables.get("earn-pay")
    if (earnPay) tl.add(earnPay, {draw: ["0 0", "0 1"], duration: l * 0.09, ease: EASE_OUT}, capHit + l * 0.08)
    const gaugeHit = sendComet(tl, cometOf(pic, "earn-pay"), capHit + l * 0.09, l * 0.1, l * 0.04)
    tl.add(gauge, {opacity: [0, 1], y: [6, 0], duration: l * 0.09, ease: EASE_OUT}, gaugeHit - l * 0.04)
    earnCutCount?.count(tl, gaugeHit, l * 0.14)
    const earnFill = gauge.querySelector<HTMLElement>(".ckj-meter__fill--earn")
    if (earnFill) tl.add(earnFill, {scaleX: [0, 0.88], duration: l * 0.14, ease: EASE_OUT}, gaugeHit)
    showScreen(3, c3.start + l * 0.05, c3)
  }

  // 04. Private Payments: App switches to EVM Shielded, upper circuit settles to quiet 0.28, bottom vault + real Send-to-Private sheet + split Public Rails & Touch ID illuminate
  {
    const c4 = chapter(4)
    const l = c4.length
    tl.add(focuses[2]!, {opacity: [1, 0], duration: l * 0.1}, c4.start)
    tl.add(shots[2]!, {opacity: [1, 0], duration: l * 0.14, ease: EASE_IN_OUT}, c4.start + l * 0.02)
    tl.add(shots[3]!, {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.02)
    tl.add(navPin, {y: [89.6, 67.2], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.04)
    tl.add(focuses[3]!, {opacity: [0, 1], duration: l * 0.18, ease: EASE_OUT}, c4.start + l * 0.08)

    const quietTargets: Element[] = narrow
      ? [cap, ...peers, gauge, ...drawn(".ckj-w-local"), ...drawn(".ckj-w-earn")]
      : [
          gate,
          cloud,
          cap,
          ...peers,
          gauge,
          ...drawn(".ckj-w-local"),
          ...drawn(".ckj-w-cloud"),
          ...drawn(".ckj-w-earn"),
        ]
    tl.add(
      quietTargets,
      {opacity: [1, narrow ? 0 : 0.28], duration: l * 0.14, ease: EASE_IN_OUT},
      c4.start + l * 0.04,
    )
    tl.add(drawn(".ckj-w-pay"), {opacity: [0, 0.92], duration: l * 0.12}, c4.start + l * 0.08)
    tl.add(drawn(".ckj-w-public"), {opacity: [0, 0.68], duration: l * 0.12}, c4.start + l * 0.1)

    const toVault = drawables.get("to-vault")
    const earnToPublic = drawables.get("earn-to-public")
    if (toVault) tl.add(toVault, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, c4.start + l * 0.06)
    if (earnToPublic) tl.add(earnToPublic, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, c4.start + l * 0.08)
    const vHitA = sendComet(tl, cometOf(pic, "to-vault"), c4.start + l * 0.08, l * 0.14, l * 0.06)
    const vHitB = sendComet(tl, cometOf(pic, "earn-to-public"), c4.start + l * 0.1, l * 0.14, l * 0.06)
    const settledAt = Math.max(vHitA, vHitB)

    tl.add(bridge, {opacity: [0, 1], y: [10, 0], scale: [0.96, 1], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.08)
    runRim(tl, bridge, c4.start + l * 0.12, l * 0.18)
    tl.add(bridge.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c4.start + l * 0.14)

    tl.add(vault, {opacity: [0, 1], y: [10, 0], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.1)
    all(vault, ".ckj-rail").forEach((chip, i) => {
      tl.add(chip, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.1, ease: EASE_OUT}, c4.start + l * (0.14 + i * 0.03))
    })
    const payFill = vault.querySelector<HTMLElement>(".ckj-meter__fill--pay")
    if (payFill) tl.add(payFill, {scaleX: [0, 1], duration: l * 0.2, ease: EASE_OUT}, c4.start + l * 0.16)

    tl.add(publicRails, {opacity: [0, 1], y: [10, 0], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.12)
    all(publicRails, ".ckj-public__rail").forEach((chip, i) => {
      tl.add(chip, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.1, ease: EASE_OUT}, c4.start + l * (0.16 + i * 0.035))
    })
    if (!narrow) {
      tl.add(key, {opacity: [0, 1], y: [8, 0], duration: l * 0.14, ease: EASE_OUT}, c4.start + l * 0.16)
    }

    runRim(tl, vault, settledAt, l * 0.18)
    tl.add(vault.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, settledAt)
    showScreen(4, c4.start + l * 0.03, c4)
  }

  return () => {
    for (const f of figures) f.restore()
    gpu.destroy()
  }
}

export const CloakJourney = journeyHook(story)
