/**
 * Cloak's 4-mode scroll journey (#cloak-journey, RegentsWeb.Cloak.Journey).
 *
 * Built on Regent's shared scroll-journey engine (`journeyHook`) with:
 * - Anime.js 5.0.0 scrubbed timeline (`svg.createDrawable`, `sendComet`, `runRim`, `odometer`)
 * - Demand-rendered vgpu 0.6.0 WebGPU studio bench (`cloak/journey/shader.ts`)
 * - Progressive 4-station reveal:
 *   01 Local AI -> 02 Private Cloud (Cloak Incognito + TEE) -> 03 P2P Work to Earn -> 04 Private Payments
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
  const pic = picture.querySelector<HTMLElement>(".ckj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(el => el.getClientRects().length > 0)
  const chapters = [1, 2, 3, 4].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "cloak", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const localBox = one(".ckj-local")
  const localCart = one(".ckj-cart--local")
  const gate = one(".ckj-gate")
  const blockBadge = one(".ckj-block")
  const cloud = one(".ckj-cloud")
  const cap = one(".ckj-cap")
  const earnGauge = one(".ckj-gauge--earn")
  const vault = one(".ckj-vault")
  const publicRails = one(".ckj-public")
  const key = one(".ckj-key")
  const screens = all(pic, ".ckj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const earnCutCount = bindOdo(earnGauge.querySelector<HTMLElement>("[data-count]"))

  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of [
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

  // 01. Local AI: Offline airgap perimeter seals around the local machine; MLX/GGUF cartridge & local models light.
  {
    const c1 = chapter(1)
    const l = c1.length
    const airgap = drawables.get("airgap")
    if (airgap) tl.add(airgap, {draw: ["0 0", "0 1"], duration: l * 0.34, ease: EASE_IN_OUT}, c1.start + l * 0.04)
    runRim(tl, localCart, c1.start + l * 0.12, l * 0.24)
    tl.add(localCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, c1.start + l * 0.14)
    all(pic, ".ckj-model").forEach((pill, i) => {
      tl.add(pill, {opacity: [0.78, 1], scale: [0.97, 1], duration: l * 0.16, ease: EASE_OUT}, c1.start + l * (0.18 + i * 0.1))
    })
    sendComet(tl, cometOf(pic, "airgap"), c1.start + l * 0.3, l * 0.38, l * 0.12)
    runRim(tl, localBox, c1.start + l * 0.42, l * 0.24)
    tl.add(localBox.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.16}, c1.start + l * 0.46)
  }

  // 02. Private Cloud: Cloak Incognito (127.0.0.1:8742) intercepts secrets, lights 3 guard pips, and forwards masked prompts to TEE cloud.
  {
    const c2 = chapter(2)
    const l = c2.length
    tl.add(
      [gate, one(".ckj-gate-name"), ...drawn(".ckj-w-cloud")],
      {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT},
      c2.start + l * 0.02,
    )
    const toGate = drawables.get("to-gate")
    if (toGate) tl.add(toGate, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_IN_OUT}, c2.start + l * 0.03)
    const gateHit = sendComet(tl, cometOf(pic, "to-gate"), c2.start + l * 0.05, l * 0.14, l * 0.06)

    // Private Data Mask catches synthetic leaked secret pre-send, then clears 3 guard pips.
    tl.add(blockBadge, {opacity: [0, 1], y: [6, 0], duration: l * 0.1, ease: EASE_OUT}, gateHit)
    all(gate, ".ckj-pip__on").forEach((pip, i) => {
      tl.add(pip, {opacity: [0, 1], scale: [0.92, 1], duration: l * 0.08, ease: EASE_OUT}, gateHit + i * l * 0.035)
    })
    runRim(tl, gate, gateHit + l * 0.03, l * 0.14)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, gateHit + l * 0.05)

    const toCloud = drawables.get("to-cloud")
    if (toCloud) tl.add(toCloud, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_OUT}, gateHit + l * 0.04)
    const cloudHit = sendComet(tl, cometOf(pic, "to-cloud"), gateHit + l * 0.06, l * 0.14, l * 0.06)
    tl.add(cloud, {opacity: [0, 1], y: [8, 0], duration: l * 0.12, ease: EASE_OUT}, cloudHit - l * 0.05)
    all(cloud, ".ckj-provider").forEach((row, i) => {
      tl.add(row, {opacity: [0, 1], x: [-6, 0], duration: l * 0.1, ease: EASE_OUT}, cloudHit + i * l * 0.035)
    })
    runRim(tl, cloud, cloudHit + l * 0.05, l * 0.15)
    tl.add(cloud.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, cloudHit + l * 0.07)
    showScreen(2, c2.start + l * 0.08, c2)
  }

  // 03. P2P Work to Earn: Idle Cap governor opens metered GPU cycles to Darkbloom, Antseed, and Taskmarket with P2P USDC gauge.
  {
    const c3 = chapter(3)
    const l = c3.length
    tl.add(
      [cap, ...drawn(".ckj-w-earn")],
      {opacity: [0, 1], duration: l * 0.1, ease: EASE_OUT},
      c3.start + l * 0.02,
    )
    const toEarn = drawables.get("to-earn")
    if (toEarn) tl.add(toEarn, {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_IN_OUT}, c3.start + l * 0.03)
    const capHit = sendComet(tl, cometOf(pic, "to-earn"), c3.start + l * 0.05, l * 0.14, l * 0.06)
    runRim(tl, cap, capHit, l * 0.12)
    tl.add(cap.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.08}, capHit + l * 0.02)

    const peerWires = ["earn-p1", "earn-p2", "earn-p3"] as const
    const peers = all(pic, ".ckj-peer")
    peerWires.forEach((wireName, i) => {
      const line = drawables.get(wireName)
      const at = capHit + i * l * 0.035
      if (line) tl.add(line, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_OUT}, at)
      sendComet(tl, cometOf(pic, wireName), at + l * 0.02, l * 0.12, l * 0.05)
      const peer = peers[i]
      if (peer) tl.add(peer, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.1, ease: EASE_OUT}, at + l * 0.04)
    })

    const earnPay = drawables.get("earn-pay")
    if (earnPay) tl.add(earnPay, {draw: ["0 0", "0 1"], duration: l * 0.1, ease: EASE_OUT}, capHit + l * 0.14)
    const gaugeHit = sendComet(tl, cometOf(pic, "earn-pay"), capHit + l * 0.16, l * 0.12, l * 0.05)
    tl.add(earnGauge, {opacity: [0, 1], y: [6, 0], duration: l * 0.1, ease: EASE_OUT}, gaugeHit - l * 0.04)
    earnCutCount?.count(tl, gaugeHit, l * 0.16)
    tl.add(one(".ckj-meter__fill--earn"), {scaleX: [0, 0.86], duration: l * 0.18, ease: EASE_OUT}, gaugeHit)
    showScreen(3, c3.start + l * 0.08, c3)
  }

  // 04. Private Payments: Upper stations settle to quiet 0.28; Shielded Vault Pack (RAILGUN, Privacy Pools v2, Zcash, zkAPI), separate Public Rails card (Base x402, Tempo MPP) & Touch ID keycap illuminate.
  {
    const c4 = chapter(4)
    const l = c4.length
    const quietTargets: Element[] = [
      localBox,
      localCart,
      gate,
      one(".ckj-gate-name"),
      blockBadge,
      cloud,
      cap,
      ...all(pic, ".ckj-peer"),
      earnGauge,
      ...drawn(".ckj-w-local"),
      ...drawn(".ckj-w-cloud"),
      ...drawn(".ckj-w-earn"),
    ]
    tl.add(quietTargets, {opacity: [1, 0.28], duration: l * 0.18, ease: EASE_IN_OUT}, c4.start + l * 0.04)
    tl.add(drawn(".ckj-w-pay"), {opacity: [0, 0.9], duration: l * 0.12}, c4.start + l * 0.08)
    tl.add(drawn(".ckj-w-public"), {opacity: [0, 0.65], duration: l * 0.12}, c4.start + l * 0.1)

    const toVault = drawables.get("to-vault")
    const earnToPublic = drawables.get("earn-to-public")
    if (toVault) tl.add(toVault, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.1)
    if (earnToPublic) tl.add(earnToPublic, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.14)
    const vHitA = sendComet(tl, cometOf(pic, "to-vault"), c4.start + l * 0.12, l * 0.18, l * 0.08)
    const vHitB = sendComet(tl, cometOf(pic, "earn-to-public"), c4.start + l * 0.16, l * 0.18, l * 0.08)
    const settledAt = Math.max(vHitA, vHitB)

    tl.add(vault, {opacity: [0, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c4.start + l * 0.16)
    all(vault, ".ckj-rail").forEach((chip, i) => {
      tl.add(chip, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.12, ease: EASE_OUT}, settledAt + i * l * 0.045)
    })
    tl.add(one(".ckj-meter__fill--pay"), {scaleX: [0, 1], duration: l * 0.24, ease: EASE_OUT}, settledAt + l * 0.06)
    tl.add(publicRails, {opacity: [0, 1], y: [10, 0], duration: l * 0.18, ease: EASE_OUT}, settledAt + l * 0.04)
    all(publicRails, ".ckj-public__rail").forEach((chip, i) => {
      tl.add(chip, {opacity: [0, 1], scale: [0.94, 1], duration: l * 0.12, ease: EASE_OUT}, settledAt + l * 0.08 + i * l * 0.045)
    })
    if (pic.clientWidth >= 520) {
      tl.add(key, {opacity: [0, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, settledAt + l * 0.08)
    }

    runRim(tl, vault, settledAt + l * 0.12, l * 0.22)
    tl.add(vault.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, settledAt + l * 0.16)
    showScreen(4, c4.start + l * 0.16, c4)
  }

  return () => {
    gpu.destroy()
    for (const figure of figures) figure.restore()
  }
}

export const CloakJourney = journeyHook(story)
