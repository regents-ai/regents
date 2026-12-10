/**
 * SIWA's 4-chapter scroll journey (#siwa-journey, RegentsWeb.Siwa.Journey).
 *
 * Built on Regent's shared scroll-journey engine (`journeyHook`) with:
 * - Anime.js 5.0.0 scrubbed timeline (`svg.createDrawable`, `sendComet`, `runRim`, `odometer`)
 * - Demand-rendered vgpu 0.6.0 WebGPU studio bench (`siwa/journey/shader.ts`)
 * - Progressive 4-station reveal:
 *   01 Agent Keygen -> 02 Signed HTTP + PQ Hybrid -> 03 Identity Signals -> 04 5-Min Site SDK
 */
import {svg} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".swj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(el => el.getClientRects().length > 0)
  const chapters = [1, 2, 3, 4].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "siwa", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const agentBox = one(".swj-agent")
  const keyCart = one(".swj-cart--key")
  const gate = one(".swj-gate")
  const blockBadge = one(".swj-block")
  const verifier = one(".swj-verifier")
  const broker = one(".swj-broker")
  const freeGauge = one(".swj-gauge--free")
  const siteBox = one(".swj-site")
  const badge = one(".swj-key")
  const screens = all(pic, ".swj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const freeAgentCount = bindOdo(freeGauge.querySelector<HTMLElement>("[data-count]"))

  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of [
    "keyloop",
    "to-gate",
    "to-verifier",
    "to-signals",
    "sig-1",
    "sig-2",
    "sig-3",
    "sig-meter",
    "to-site",
    "sig-to-site",
  ]) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${wire}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) drawables.set(wire, svg.createDrawable(paths, 0, 0))
  }

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], duration: length * 0.1, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], duration: length * 0.14, ease: EASE_OUT}, at + length * 0.03)
  }

  // 01. Agent Keygen: Local EVM + optional ML-DSA-65 seed generated on the agent's machine.
  {
    const c1 = chapter(1)
    const l = c1.length
    const keyloop = drawables.get("keyloop")
    if (keyloop) tl.add(keyloop, {draw: ["0 0", "0 1"], duration: l * 0.34, ease: EASE_IN_OUT}, c1.start + l * 0.04)
    runRim(tl, keyCart, c1.start + l * 0.12, l * 0.24)
    tl.add(keyCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, c1.start + l * 0.14)
    all(pic, ".swj-chip").forEach((pill, i) => {
      tl.add(pill, {opacity: [0.78, 1], scale: [0.97, 1], duration: l * 0.16, ease: EASE_OUT}, c1.start + l * (0.18 + i * 0.1))
    })
    sendComet(tl, cometOf(pic, "keyloop"), c1.start + l * 0.3, l * 0.38, l * 0.12)
    runRim(tl, agentBox, c1.start + l * 0.42, l * 0.24)
    tl.add(agentBox.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.16}, c1.start + l * 0.46)
  }

  // 02. Signed Requests & PQ Hybrid: RFC 9421 + ML-DSA-65 signed HTTP envelope verified fail-closed.
  {
    const c2 = chapter(2)
    const l = c2.length
    tl.add(
      [gate, one(".swj-gate-name"), ...drawn(".swj-w-wire")],
      {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT},
      c2.start + l * 0.02,
    )
    const toGate = drawables.get("to-gate")
    if (toGate) tl.add(toGate, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_IN_OUT}, c2.start + l * 0.03)
    const gateHit = sendComet(tl, cometOf(pic, "to-gate"), c2.start + l * 0.05, l * 0.14, l * 0.06)

    tl.add(blockBadge, {opacity: [0, 1], y: [6, 0], duration: l * 0.1, ease: EASE_OUT}, gateHit)
    all(gate, ".swj-pip__on").forEach((pip, i) => {
      tl.add(pip, {opacity: [0, 1], scale: [0.92, 1], duration: l * 0.08, ease: EASE_OUT}, gateHit + i * l * 0.035)
    })
    runRim(tl, gate, gateHit + l * 0.03, l * 0.14)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, gateHit + l * 0.05)

    const toVerifier = drawables.get("to-verifier")
    if (toVerifier) tl.add(toVerifier, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, gateHit + l * 0.04)
    const verHit = sendComet(tl, cometOf(pic, "to-verifier"), gateHit + l * 0.06, l * 0.14, l * 0.06)
    tl.add(verifier, {opacity: [0, 1], y: [8, 0], duration: l * 0.12, ease: EASE_OUT}, verHit - l * 0.05)
    all(verifier, ".swj-check").forEach((row, i) => {
      tl.add(row, {opacity: [0, 1], x: [-6, 0], duration: l * 0.1, ease: EASE_OUT}, verHit + i * l * 0.035)
    })
    runRim(tl, verifier, verHit + l * 0.05, l * 0.15)
    tl.add(verifier.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, verHit + l * 0.07)
    showScreen(2, c2.start + l * 0.08, c2)
  }

  // 03. Trust Signals: Hello Cards, ERC-8004 registry, and World AgentBook enrich the verified identity.
  {
    const c3 = chapter(3)
    const l = c3.length
    tl.add(
      [broker, ...drawn(".swj-w-signals")],
      {opacity: [0, 1], duration: l * 0.1, ease: EASE_OUT},
      c3.start + l * 0.02,
    )
    const toSignals = drawables.get("to-signals")
    if (toSignals) tl.add(toSignals, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_IN_OUT}, c3.start + l * 0.03)
    const sigHit = sendComet(tl, cometOf(pic, "to-signals"), c3.start + l * 0.05, l * 0.14, l * 0.06)
    runRim(tl, broker, sigHit, l * 0.12)
    tl.add(broker.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.08}, sigHit + l * 0.02)

    const sigWires = ["sig-1", "sig-2", "sig-3"] as const
    const signals = all(pic, ".swj-signal")
    sigWires.forEach((wireName, i) => {
      const line = drawables.get(wireName)
      const at = sigHit + i * l * 0.035
      if (line) tl.add(line, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_OUT}, at)
      sendComet(tl, cometOf(pic, wireName), at + l * 0.02, l * 0.12, l * 0.05)
      const node = signals[i]
      if (node) tl.add(node, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.1, ease: EASE_OUT}, at + l * 0.04)
    })

    const sigMeter = drawables.get("sig-meter")
    if (sigMeter) tl.add(sigMeter, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_OUT}, sigHit + l * 0.14)
    const gaugeHit = sendComet(tl, cometOf(pic, "sig-meter"), sigHit + l * 0.16, l * 0.12, l * 0.05)
    tl.add(freeGauge, {opacity: [0, 1], y: [6, 0], duration: l * 0.1, ease: EASE_OUT}, gaugeHit - l * 0.04)
    freeAgentCount?.count(tl, gaugeHit, l * 0.18)
    tl.add(one(".swj-meter__fill--free"), {scaleX: [0, 0.86], duration: l * 0.18, ease: EASE_OUT}, gaugeHit)
    showScreen(3, c3.start + l * 0.08, c3)
  }

  // 04. 5-Minute Site Integration: Upper stations quiet down; `checkAgent(request)` & site console illuminate.
  {
    const c4 = chapter(4)
    const l = c4.length
    const quietTargets: Element[] = [
      agentBox,
      keyCart,
      gate,
      one(".swj-gate-name"),
      blockBadge,
      verifier,
      broker,
      ...all(pic, ".swj-signal"),
      freeGauge,
      ...drawn(".swj-w-key"),
      ...drawn(".swj-w-wire"),
      ...drawn(".swj-w-signals"),
    ]
    tl.add(quietTargets, {opacity: [1, 0.28], duration: l * 0.18, ease: EASE_IN_OUT}, c4.start + l * 0.04)
    tl.add(drawn(".swj-w-site"), {opacity: [0, 0.9], duration: l * 0.12}, c4.start + l * 0.08)

    const toSite = drawables.get("to-site")
    const sigToSite = drawables.get("sig-to-site")
    if (toSite) tl.add(toSite, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.1)
    if (sigToSite) tl.add(sigToSite, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.14)
    const sHitA = sendComet(tl, cometOf(pic, "to-site"), c4.start + l * 0.12, l * 0.18, l * 0.08)
    const sHitB = sendComet(tl, cometOf(pic, "sig-to-site"), c4.start + l * 0.16, l * 0.18, l * 0.08)
    const settledAt = Math.max(sHitA, sHitB)

    tl.add(siteBox, {opacity: [0, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c4.start + l * 0.16)
    all(siteBox, ".swj-sdk").forEach((chip, i) => {
      tl.add(chip, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.12, ease: EASE_OUT}, settledAt + i * l * 0.045)
    })
    tl.add(one(".swj-meter__fill--site"), {scaleX: [0, 1], duration: l * 0.24, ease: EASE_OUT}, settledAt + l * 0.06)
    if (pic.clientWidth >= 520) {
      tl.add(badge, {opacity: [0, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, settledAt + l * 0.08)
    }

    runRim(tl, siteBox, settledAt + l * 0.12, l * 0.22)
    tl.add(siteBox.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, settledAt + l * 0.16)
    showScreen(4, c4.start + l * 0.16, c4)
  }

  return () => {
    gpu.destroy()
    for (const figure of figures) figure.restore()
  }
}

export const SiwaJourney = journeyHook(story)
