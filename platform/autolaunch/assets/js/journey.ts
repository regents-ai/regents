/**
 * Autolaunch's Regent-block scroll journey (#clearing) and closing market desk (#markets-demo).
 *
 * Verified against /review-animations + choreograph standards:
 *   - Progressive bench build from calm ground -> Base -> 24/7 Robinhood -> v4 CCA -> Vault -> Agent Desk
 *   - One entrance per container, weighted non-uniform tile waves, scale >= 0.92
 *   - Exact synchronized Clearing Price Laser + winning bid compression (zero timing drift)
 *   - Demand-rendered vgpu 0.6.0 studio bench lighting (`autolaunch/journey/shader.ts`)
 */
import {svg} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../../../assets/js/journey/story"
import {mountJourneyGpu} from "../../../assets/js/journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../../../assets/js/journey/motion"
import {railDemoHook} from "../../../assets/js/journey/panel"
import {EASE_IN_OUT, EASE_OUT} from "../../../assets/js/hooks/motion/shared"

const MODES = ["base", "robinhood", "auction"] as const
const UNIFORM_CLEAR = 0.56

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".alj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(el => el.getClientRects().length > 0)
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "autolaunch", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const localCart = one(".alj-cart--local")
  const settledCart = one(".alj-cart--settled")
  const cca = one(".alj-cca")
  const pack = one(".alj-pack")
  const key = one(".alj-key")
  const screens = all(pic, ".alj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const baseCount = bindOdo(one(".alj-bank--base [data-count]"))
  const rhCount = bindOdo(one(".alj-bank--rh [data-count]"))
  const pairCount = bindOdo(one(".alj-spread-note [data-count]"))
  const vaultCount = bindOdo(one(".alj-gauge--vault [data-count]"))
  const packStocks = bindOdo(one(".alj-pack [data-count]"))

  const shacklePath = pic.querySelector<SVGPathElement>('[data-lock-part="shackle"]')
  const shackle = shacklePath ? svg.createDrawable(shacklePath, 0, 0) : undefined

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], duration: length * 0.08, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], duration: length * 0.12, ease: EASE_OUT}, at + length * 0.02)
    const count = screens[n - 1]?.querySelector<HTMLElement>("[data-count]")
    if (!count) return
    const odo = odometer(count)
    odo.count(tl, at + length * 0.02, length * 0.18)
    figures.push(odo)
  }

  // 1. Your keys: Standalone Regent signer cube lights its local non-custodial key cartridge.
  {
    const c1 = chapter(1)
    const l = c1.length
    runRim(tl, localCart, c1.start + l * 0.14, l * 0.24)
    tl.add(localCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.14}, c1.start + l * 0.16)
  }

  // 2. Base stocks: Base equity tray enters once, tiles sweep in a diagonal wave, comet routes into the Signer cube.
  {
    const c2 = chapter(2)
    const l = c2.length
    const bank = one(".alj-bank--base")
    tl.add([bank, ...drawn(".alj-w-base")], {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c2.start + l * 0.04)
    baseCount?.count(tl, c2.start + l * 0.08, l * 0.28)
    all(bank, ".alj-tile__flash").forEach((flash, i) => {
      const col = i % 6
      const row = Math.floor(i / 6)
      tl.add(flash, {opacity: [0, 0.85, 0], duration: l * 0.16}, c2.start + l * 0.12 + (col * 0.03 + row * 0.045) * l)
    })
    sendComet(tl, cometOf(pic, "feed-base"), c2.start + l * 0.24, l * 0.2, l * 0.08)
    showScreen(2, c2.start + l * 0.22, c2)
  }

  // 3. 24/7 markets: Robinhood 24/7 equity tray & dual-chain spread note appear cleanly beside Base.
  {
    const c3 = chapter(3)
    const l = c3.length
    const bank = one(".alj-bank--rh")
    tl.add(
      [bank, one(".alj-spread-note"), ...drawn(".alj-w-rh")],
      {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT},
      c3.start + l * 0.04,
    )
    rhCount?.count(tl, c3.start + l * 0.08, l * 0.28)
    pairCount?.count(tl, c3.start + l * 0.1, l * 0.26)
    all(bank, ".alj-tile__flash").forEach((flash, i) => {
      const col = i % 6
      const row = Math.floor(i / 6)
      tl.add(flash, {opacity: [0, 0.85, 0], duration: l * 0.16}, c3.start + l * 0.12 + (col * 0.03 + row * 0.045) * l)
    })
    sendComet(tl, cometOf(pic, "feed-rh"), c3.start + l * 0.24, l * 0.2, l * 0.08)
    showScreen(3, c3.start + l * 0.22, c3)
  }

  // 4. Fair clearing: Uniswap v4 CCA chamber enters cleanly, 8 bid columns rise in a weighted wave,
  // then the Clearing Laser descends in exact lockstep with winning bids compressing to uniform price.
  {
    const c4 = chapter(4)
    const l = c4.length
    tl.add([cca, one(".alj-cca-name"), ...drawn(".alj-w-cca")], {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.04)
    const atCca = sendComet(tl, cometOf(pic, "to-cca"), c4.start + l * 0.08, l * 0.16, l * 0.06)
    runRim(tl, cca, atCca, l * 0.16)
    tl.add(cca.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, atCca)

    const bids = all(cca, ".alj-bid")
    const bars = bids.map(b => b.querySelector<HTMLElement>(".alj-bid__bar")!)
    const ghosts = bids.map(b => b.querySelector<HTMLElement>(".alj-bid__ghost")!)
    const limits = bids.map(b => Number(b.style.getPropertyValue("--bid-h")) || 0.5)

    // Phase A: bids rise with diminishing gaps (organic wave, not uniform metronome).
    bids.forEach((bid, i) => {
      const h = limits[i]!
      const offset = (i * 0.014 - i * i * 0.0005) * l
      if (bid.dataset.win !== undefined) {
        tl.add(ghosts[i]!, {scaleY: [0, h], opacity: [0, 0.34], duration: l * 0.12, ease: EASE_OUT}, c4.start + l * 0.08 + offset)
      }
      tl.add(bars[i]!, {scaleY: [0, h], duration: l * 0.14, ease: EASE_OUT}, c4.start + l * 0.08 + offset)
    })

    // Phase B: Laser sweep and winning bid compression locked to the exact same start, duration, and curve.
    const lockAt = c4.start + l * 0.24
    const lockDur = l * 0.16
    tl.add(one(".alj-cca__laser"), {opacity: [0, 1], y: [-34, 0], duration: lockDur, ease: EASE_IN_OUT}, lockAt)
    bids.forEach((bid, i) => {
      const h = limits[i]!
      if (bid.dataset.win !== undefined) {
        tl.add(bars[i]!, {scaleY: [h, UNIFORM_CLEAR], duration: lockDur, ease: EASE_IN_OUT}, lockAt)
      } else {
        tl.add(bars[i]!, {opacity: [1, 0.24], duration: lockDur, ease: EASE_OUT}, lockAt)
      }
    })

    const outHit = sendComet(tl, cometOf(pic, "out-clear"), lockAt + lockDur * 0.5, l * 0.1, l * 0.05)
    tl.add(one(".alj-gauge--clear"), {opacity: [0, 1], duration: l * 0.1, ease: EASE_OUT}, outHit)
    tl.add(one(".alj-meter__fill--clear"), {scaleX: [0, 0.92], duration: l * 0.16, ease: EASE_OUT}, outHit + l * 0.01)
    showScreen(4, c4.start + l * 0.2, c4)
  }

  // 5. Locked pools: Signer cartridge swaps to Onchain Settled, padlock shackle draws closed,
  // Locked LP gauge rolls up, and LOCKED verdict pill lights emerald.
  {
    const c5 = chapter(5)
    const l = c5.length
    tl.add(localCart, {y: [0, -14], opacity: [1, 0], duration: l * 0.14, ease: EASE_IN_OUT}, c5.start + l * 0.02)
    tl.add(settledCart, {y: [-14, 0], opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c5.start + l * 0.14)
    runRim(tl, settledCart, c5.start + l * 0.3, l * 0.16)

    tl.add(drawn(".alj-w-vault"), {opacity: [0, 1], duration: l * 0.1}, c5.start + l * 0.08)
    const locked = sendComet(tl, cometOf(pic, "out-vault"), c5.start + l * 0.12, l * 0.16, l * 0.06)
    tl.add(one(".alj-gauge--vault"), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, locked)
    if (shackle) {
      tl.add(shackle, {draw: ["0 0", "0 1"], duration: l * 0.22, ease: EASE_OUT}, locked + l * 0.02)
    }
    vaultCount?.count(tl, locked + l * 0.02, l * 0.24)
    tl.add(one(".alj-meter__fill--vault"), {scaleX: [0, 1], duration: l * 0.24, ease: EASE_OUT}, locked + l * 0.04)

    const verdict = one(".alj-verdict")
    tl.add(verdict, {opacity: [0, 1], duration: l * 0.1}, locked + l * 0.2)
    runRim(tl, verdict, locked + l * 0.24, l * 0.16)
    tl.add(verdict.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, locked + l * 0.26)
    showScreen(5, locked, c5)
  }

  // 6. Agent desk: Upper bench quiets to 0.25; Agent Desk Pack with companion Regent Agent Cube & /mcp keycap rises.
  {
    const c6 = chapter(6)
    const l = c6.length
    const dimTargets: Element[] = [
      one(".alj-tray"),
      one(".alj-cube"),
      settledCart,
      one(".alj-signer-name"),
      cca,
      one(".alj-cca-name"),
      ...drawn(".journey-wire"),
    ]
    if (pic.clientWidth < 520) {
      dimTargets.push(one(".alj-gauge--clear"), one(".alj-gauge--vault"), one(".alj-verdict"))
    }
    tl.add(dimTargets, {opacity: [1, 0.25], duration: l * 0.16, ease: EASE_IN_OUT}, c6.start + l * 0.04)
    tl.add(pack, {opacity: [0, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c6.start + l * 0.14)
    tl.add(key, {opacity: [0, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, c6.start + l * 0.22)
    packStocks?.count(tl, c6.start + l * 0.18, l * 0.26)
    runRim(tl, pack, c6.start + l * 0.34, l * 0.2)
    tl.add(pack.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c6.start + l * 0.38)
    showScreen(6, c6.start + l * 0.16, c6)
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
