/**
 * Autolaunch's bespoke vgpu + Anime.js 5 scroll journey (#clearing) and closing
 * interactive market catalog demo (#markets-demo).
 *
 * Drives `autolaunch_journey.wgsl` on demand from one scroll-scrubbed Anime.js 5
 * timeline (`journey/story.ts`) across six mechanical chapters:
 *   1. Your keys: Non-custodial signer lights and verifies local key ownership.
 *   2. Base stocks: Base rail rises, real stock tickers stagger in, odometer counts.
 *   3. 24/7 markets: Robinhood rail deploys beside Base; equal-notional bridge locks.
 *   4. Fair clearing: Eight staggered limit-bid bars rise in the Uniswap v4 CCA
 *      chamber, then the Clearing Price Laser descends and compresses every winning
 *      bid down to one uniform clearing height while under-limit bids step back.
 *   5. Locked pools: SVG padlock shackle draws closed, locked LP vault lights emerald,
 *      and Staker/LP fee meters fill cleanly.
 *   6. Agent desk: Agent MCP/SSE card activates and streams unsigned-tx comets across
 *      the live Base & Robinhood rails.
 */
import {stagger, svg} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {railDemoHook} from "../journey/panel"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"

const MODES = ["base", "robinhood", "auction"] as const
const UNIFORM_CLEAR = 0.56

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".alj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "autolaunch", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const signer = one(".alj-signer")
  const mcp = one(".alj-mcp")
  const baseRail = one(".alj-rail--base")
  const rhRail = one(".alj-rail--rh")
  const bridge = one(".alj-bridge")
  const cca = one(".alj-cca")
  const vault = one(".alj-vault")
  const readout = one(".alj-readout")
  const screens = all(pic, ".alj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const baseCount = bindOdo(baseRail.querySelector<HTMLElement>("[data-count]"))
  const rhCount = bindOdo(rhRail.querySelector<HTMLElement>("[data-count]"))
  const pairCount = bindOdo(bridge.querySelector<HTMLElement>("[data-count]"))
  const vaultCount = bindOdo(vault.querySelector<HTMLElement>("[data-count]"))
  const mcpCount = bindOdo(mcp.querySelector<HTMLElement>("[data-count]"))

  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const wire of ["sign-base", "sign-rh", "spread", "to-cca", "to-vault", "agent-bus", "agent-cca"]) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${wire}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) drawables.set(wire, svg.createDrawable(paths, 0, 0))
  }
  const shacklePath = pic.querySelector<SVGPathElement>('[data-lock-part="shackle"]')
  const shackle = shacklePath ? svg.createDrawable(shacklePath, 0, 0) : undefined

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

  // 1. Your keys: Non-custodial signer pulses with local signature readiness.
  {
    const c1 = chapter(1)
    const l = c1.length
    runRim(tl, signer, c1.start + l * 0.14, l * 0.26)
    tl.add(one(".alj-signer__cube"), {scale: [0.94, 1.04, 1], duration: l * 0.34, ease: EASE_OUT}, c1.start + l * 0.12)
  }

  // 2. Base stocks: Conduit draws into Base rail, tickers stagger in, odometer counts.
  {
    const c2 = chapter(2)
    const l = c2.length
    const wire = drawables.get("sign-base")
    if (wire) tl.add(wire, {draw: ["0 0", "0 1"], duration: l * 0.2, ease: EASE_OUT}, c2.start + l * 0.04)
    const hit = sendComet(tl, cometOf(pic, "sign-base"), c2.start + l * 0.14, l * 0.22, l * 0.08)
    tl.add(baseRail, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.22, ease: EASE_OUT}, c2.start + l * 0.1)
    tl.add(baseRail.querySelector(".alj-rail__lit")!, {opacity: [0, 1], duration: l * 0.14}, hit)
    runRim(tl, baseRail, hit, l * 0.18)
    baseCount?.count(tl, c2.start + l * 0.12, l * 0.22)
    tl.add(
      all(baseRail, ".alj-ticker"),
      {opacity: [0.2, 1], y: [8, 0], duration: l * 0.18, delay: stagger(l * 0.06), ease: EASE_OUT},
      c2.start + l * 0.2,
    )
    showScreen(2, hit, c2)
  }

  // 3. 24/7 markets: Robinhood rail deploys alongside Base and equal-notional bridge snaps in.
  {
    const c3 = chapter(3)
    const l = c3.length
    const wireRh = drawables.get("sign-rh")
    if (wireRh) tl.add(wireRh, {draw: ["0 0", "0 1"], duration: l * 0.2, ease: EASE_OUT}, c3.start + l * 0.04)
    const hit = sendComet(tl, cometOf(pic, "sign-rh"), c3.start + l * 0.14, l * 0.22, l * 0.08)
    tl.add(rhRail, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.22, ease: EASE_OUT}, c3.start + l * 0.1)
    tl.add(rhRail.querySelector(".alj-rail__lit")!, {opacity: [0, 1], duration: l * 0.14}, hit)
    runRim(tl, rhRail, hit, l * 0.18)
    rhCount?.count(tl, c3.start + l * 0.12, l * 0.22)
    tl.add(
      all(rhRail, ".alj-ticker"),
      {opacity: [0.2, 1], y: [8, 0], duration: l * 0.18, delay: stagger(l * 0.06), ease: EASE_OUT},
      c3.start + l * 0.18,
    )
    const wireSpread = drawables.get("spread")
    if (wireSpread) tl.add(wireSpread, {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_OUT}, hit)
    tl.add(bridge, {opacity: [0, 1], scale: [0.88, 1], duration: l * 0.16, ease: EASE_OUT}, hit + l * 0.03)
    pairCount?.count(tl, hit + l * 0.04, l * 0.2)
    sendComet(tl, cometOf(pic, "spread"), hit + l * 0.06, l * 0.2, l * 0.08)
    showScreen(3, hit, c3)
  }

  // 4. Fair clearing: Uniswap v4 Continuous Clearing Auction — 8 limit bids rise, the
  // horizontal Clearing Price Laser sweeps down, and winning bids compress to one uniform height.
  {
    const c4 = chapter(4)
    const l = c4.length
    const toCca = drawables.get("to-cca")
    if (toCca) tl.add(toCca, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.02)
    const arrived = sendComet(tl, cometOf(pic, "to-cca"), c4.start + l * 0.08, l * 0.16, l * 0.06)
    tl.add(cca, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c4.start + l * 0.06)
    tl.add(cca.querySelector(".alj-cca__lit")!, {opacity: [0, 1], duration: l * 0.14}, arrived)
    runRim(tl, cca, arrived, l * 0.18)

    const bids = all(cca, ".alj-bid")
    const bars = bids.map(b => b.querySelector<HTMLElement>(".alj-bid__bar")!)
    const ghosts = bids.map(b => b.querySelector<HTMLElement>(".alj-bid__ghost")!)
    const limits = bids.map(b => Number(b.style.getPropertyValue("--bid-h")) || 0.5)

    // Phase A: all 8 limit bids rise to their individual limit prices; winning bids keep
    // a dashed surplus silhouette showing the spread saved by uniform clearing.
    bids.forEach((bid, i) => {
      const h = limits[i]!
      if (bid.dataset.win !== undefined) {
        tl.add(ghosts[i]!, {scaleY: [0, h], opacity: [0, 0.36], duration: l * 0.12, ease: EASE_OUT}, c4.start + l * 0.06 + i * l * 0.012)
      }
      tl.add(bars[i]!, {scaleY: [0, h], duration: l * 0.14, ease: EASE_OUT}, c4.start + l * 0.06 + i * l * 0.012)
    })

    // Phase B: Clearing Price Laser descends smoothly and snaps every winning bid to uniform clearing price.
    const laser = one(".alj-cca__laser")
    tl.add(laser, {opacity: [0, 1], y: [-38, 0], duration: l * 0.16, ease: EASE_IN_OUT}, c4.start + l * 0.18)
    bids.forEach((bid, i) => {
      const h = limits[i]!
      if (bid.dataset.win !== undefined) {
        tl.add(bars[i]!, {scaleY: [h, UNIFORM_CLEAR], duration: l * 0.16, ease: EASE_IN_OUT}, c4.start + l * 0.22 + i * l * 0.01)
      } else {
        tl.add(bars[i]!, {opacity: [1, 0.24], duration: l * 0.14, ease: EASE_OUT}, c4.start + l * 0.24)
      }
    })
    showScreen(4, c4.start + l * 0.2, c4)
  }

  // 5. Locked pools: Liquidity transfers into the Uniswap v4 Vault, padlock draws closed,
  // and staker + LP fee streams fill cleanly.
  {
    const c5 = chapter(5)
    const l = c5.length
    const toVault = drawables.get("to-vault")
    if (toVault) tl.add(toVault, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c5.start + l * 0.04)
    const locked = sendComet(tl, cometOf(pic, "to-vault"), c5.start + l * 0.1, l * 0.18, l * 0.06)
    tl.add(vault, {opacity: [0.34, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c5.start + l * 0.08)
    tl.add(vault.querySelector(".alj-vault__lit")!, {opacity: [0, 1], duration: l * 0.14}, locked)
    runRim(tl, vault, locked, l * 0.18)
    if (shackle) {
      tl.add(shackle, {draw: ["0 0", "0 1"], duration: l * 0.24, ease: EASE_OUT}, locked)
    }
    vaultCount?.count(tl, locked, l * 0.22)
    tl.add(one(".alj-meter__fill--fees"), {scaleX: [0, 0.88], duration: l * 0.22, ease: EASE_OUT}, locked + l * 0.05)
    tl.add(one(".alj-meter__fill--lp"), {scaleX: [0, 1], duration: l * 0.22, ease: EASE_OUT}, locked + l * 0.1)
    tl.add(one(".alj-signer__lit"), {opacity: [1, 0], duration: l * 0.1}, locked)
    tl.add(one(".alj-signer__settled"), {opacity: [0, 1], duration: l * 0.12}, locked)
    tl.add(one(".alj-pill--vault"), {opacity: [0.25, 1], duration: l * 0.12}, locked)
    showScreen(5, locked, c5)
  }

  // 6. Agent desk: Hosted MCP & SSE bridge activates and runs quotes over the same rails.
  {
    const c6 = chapter(6)
    const l = c6.length
    tl.add(mcp, {opacity: [0.36, 1], y: [6, 0], duration: l * 0.2, ease: EASE_OUT}, c6.start + l * 0.04)
    tl.add(mcp.querySelector(".alj-mcp__lit")!, {opacity: [0, 1], duration: l * 0.14}, c6.start + l * 0.14)
    runRim(tl, mcp, c6.start + l * 0.14, l * 0.18)
    mcpCount?.count(tl, c6.start + l * 0.1, l * 0.22)
    tl.add(
      all(mcp, ".alj-tag-sm"),
      {opacity: [0.3, 1], y: [5, 0], duration: l * 0.14, delay: stagger(l * 0.05), ease: EASE_OUT},
      c6.start + l * 0.14,
    )
    const bus = drawables.get("agent-bus")
    const ccaBus = drawables.get("agent-cca")
    if (bus) tl.add(bus, {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_OUT}, c6.start + l * 0.14)
    if (ccaBus) tl.add(ccaBus, {draw: ["0 0", "0 1"], duration: l * 0.16, ease: EASE_OUT}, c6.start + l * 0.18)
    sendComet(tl, cometOf(pic, "agent-bus"), c6.start + l * 0.22, l * 0.18, l * 0.07)
    sendComet(tl, cometOf(pic, "agent-cca"), c6.start + l * 0.26, l * 0.18, l * 0.07)
    showScreen(6, c6.start + l * 0.2, c6)
  }

  return () => {
    gpu.destroy()
    for (const figure of figures) figure.restore()
  }
}

export const AutolaunchJourney = journeyHook(story)

export const AutolaunchDemo = railDemoHook({
  prefix: "alj",
  modes: MODES,
})
