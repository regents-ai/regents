/**
 * Patchbay's landing journey (#signals) and closing terminal demo (#terminal).
 *
 * Built to match Techtree's restrained physical-bench choreography and verified
 * against /review-animations + choreograph standards:
 *   - Progressive bench build (calm ground -> signals -> prism -> verified -> offers pack)
 *   - One entrance per container (no double parent+child stagger)
 *   - Weighted non-uniform tile sweeps, zero cartoonish error shakes, scale >= 0.92
 *   - Demand-rendered vgpu 0.6.0 studio bench lighting (`patchbay/journey/shader.ts`)
 *   - Sub-300ms closing terminal demo tab switches (instant on keyboard)
 */
import {createScope, createTimeline, type Scope, type Timeline} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {EASE_IN_OUT, EASE_OUT, lastInputByPointer, still} from "../hooks/motion/shared"
import {onFirstSight} from "../hooks/motion/reveals"

const FEEDS = ["x402", "cves", "webmcp"] as const

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".pbj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(el => el.getClientRects().length > 0)
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  const gpu = mountJourneyGpu(root, stage, "patchbay", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const gate = one(".pbj-gate")
  const blindCart = one(".pbj-cart--blind")
  const okCart = one(".pbj-cart--ok")
  const pack = one(".pbj-pack")
  const key = one(".pbj-key")
  const screens = all(pic, ".pbj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  const bindOdo = (el: HTMLElement | null) => {
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  }

  const bankCounts = {
    x402: bindOdo(one(".pbj-bank--x402 [data-count]")),
    cves: bindOdo(one(".pbj-bank--cves [data-count]")),
    webmcp: bindOdo(one(".pbj-bank--webmcp [data-count]")),
  }
  const fixesGaugeCount = bindOdo(one(".pbj-gauge--fixes [data-count]"))

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], duration: length * 0.08, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], duration: length * 0.12, ease: EASE_OUT}, at + length * 0.02)
    const count = screens[n - 1]?.querySelector<HTMLElement>("[data-count]")
    if (!count) return
    const odo = odometer(count)
    odo.count(tl, at + length * 0.02, length * 0.18)
    figures.push(odo)
  }

  // 1. Blind call: Agent cube sends a probe to the gate; HTTP 402 bounces back and lights the fault cartridge.
  {
    const c1 = chapter(1)
    const l = c1.length
    const hit = sendComet(tl, cometOf(pic, "call"), c1.start + l * 0.1, l * 0.24, l * 0.08)
    const back = sendComet(tl, cometOf(pic, "failed"), hit + l * 0.04, l * 0.24, l * 0.08)
    runRim(tl, blindCart, back, l * 0.2)
    tl.add(blindCart.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, back)
    tl.add(one(".pbj-gauge--status"), {opacity: [0, 1], duration: l * 0.14, ease: EASE_OUT}, back + l * 0.02)
    tl.add(one(".pbj-meter__fill--blind"), {scaleX: [0, 0.28], duration: l * 0.22, ease: EASE_OUT}, back + l * 0.04)
  }

  // 2. Price terms (x402): x402 tile bank enters cleanly (one container entrance), tiles flash in a weighted wave,
  // comet runs through the cube into the top Prism tier.
  {
    const c2 = chapter(2)
    const l = c2.length
    const bank = one(".pbj-bank--x402")
    tl.add([bank, ...drawn('[data-mode="x402"].pbj-w-feed')], {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c2.start + l * 0.04)
    bankCounts.x402?.count(tl, c2.start + l * 0.08, l * 0.28)
    all(bank, ".pbj-tile__flash").forEach((flash, i) => {
      // Shrinking non-uniform offset so the bank sweeps like one organic wave.
      const offset = (i * 0.036 - i * i * 0.0014) * l
      tl.add(flash, {opacity: [0, 0.9, 0], duration: l * 0.18}, c2.start + l * 0.12 + offset)
    })
    const toCube = sendComet(tl, cometOf(pic, "feed-x402"), c2.start + l * 0.22, l * 0.2, l * 0.08)
    const atPrism = sendComet(tl, cometOf(pic, "call"), toCube - l * 0.02, l * 0.16, l * 0.06)
    tl.add(one('.pbj-tier[data-mode="x402"]'), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, atPrism)
    showScreen(2, c2.start + l * 0.2, c2)
  }

  // 3. Stack audit (CVEs): CVE lockfile grid enters cleanly, weighted sweep flags vulnerable cells, middle Prism tier lights.
  {
    const c3 = chapter(3)
    const l = c3.length
    const bank = one(".pbj-bank--cves")
    tl.add([bank, ...drawn('[data-mode="cves"].pbj-w-feed')], {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c3.start + l * 0.04)
    bankCounts.cves?.count(tl, c3.start + l * 0.08, l * 0.28)
    all(bank, ".pbj-tile__flash").forEach((flash, i) => {
      const col = i % 6
      const row = Math.floor(i / 6)
      const offset = (col * 0.032 + row * 0.045) * l
      tl.add(flash, {opacity: [0, 0.85, 0], duration: l * 0.16}, c3.start + l * 0.12 + offset)
    })
    const toCube = sendComet(tl, cometOf(pic, "feed-cves"), c3.start + l * 0.24, l * 0.18, l * 0.08)
    const atPrism = sendComet(tl, cometOf(pic, "call"), toCube - l * 0.02, l * 0.16, l * 0.06)
    tl.add(one('.pbj-tier[data-mode="cves"]'), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, atPrism)
    showScreen(3, c3.start + l * 0.2, c3)
  }

  // 4. Site tools (WebMCP): Typed browser tools appear cleanly and light the third Prism tier.
  {
    const c4 = chapter(4)
    const l = c4.length
    const bank = one(".pbj-bank--webmcp")
    tl.add([bank, ...drawn('[data-mode="webmcp"].pbj-w-feed')], {opacity: [0, 1], duration: l * 0.16, ease: EASE_OUT}, c4.start + l * 0.04)
    bankCounts.webmcp?.count(tl, c4.start + l * 0.08, l * 0.28)
    const toCube = sendComet(tl, cometOf(pic, "feed-webmcp"), c4.start + l * 0.22, l * 0.2, l * 0.08)
    const atPrism = sendComet(tl, cometOf(pic, "call"), toCube - l * 0.02, l * 0.16, l * 0.06)
    tl.add(one('.pbj-tier[data-mode="webmcp"]'), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, atPrism)
    showScreen(4, c4.start + l * 0.2, c4)
  }

  // 5. Peer fixes: 402 Blind cartridge lifts off the Regent cube, 200 Verified slots cleanly in,
  // Prism lights emerald, vulnerable cells heal, gauges flip 402 -> 200 and Known Fixes rolls up.
  {
    const c5 = chapter(5)
    const l = c5.length
    tl.add(blindCart, {y: [0, -14], opacity: [1, 0], duration: l * 0.12, ease: EASE_IN_OUT}, c5.start + l * 0.01)
    tl.add(okCart, {y: [-14, 0], opacity: [0, 1], duration: l * 0.14, ease: EASE_OUT}, c5.start + l * 0.11)
    runRim(tl, okCart, c5.start + l * 0.22, l * 0.14)

    const atGate = sendComet(tl, cometOf(pic, "call"), c5.start + l * 0.12, l * 0.12, l * 0.05)
    runRim(tl, gate, atGate, l * 0.14)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, atGate)

    tl.add(drawn(".pbj-w-fixed"), {opacity: [0, 1], duration: l * 0.08}, atGate)
    const outTop = sendComet(tl, cometOf(pic, "fixed-top"), atGate + l * 0.01, l * 0.1, l * 0.05)
    sendComet(tl, cometOf(pic, "fixed-bot"), atGate + l * 0.03, l * 0.1, l * 0.05)

    // Heal vulnerable CVE tiles cleanly in one crisp transition.
    tl.add(all(pic, ".pbj-tile__healed"), {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, outTop)

    // Non-overlapping 402 -> 200 figure + crimson-to-emerald meter swap before mid-chapter rest.
    tl.add(one(".pbj-gauge__figure--blind"), {opacity: [1, 0], duration: l * 0.04, ease: EASE_IN_OUT}, outTop - l * 0.04)
    tl.add(one(".pbj-gauge__figure--ok"), {opacity: [0, 1], duration: l * 0.06, ease: EASE_OUT}, outTop)
    tl.add(one(".pbj-meter__fill--blind"), {opacity: [1, 0], duration: l * 0.05, ease: EASE_IN_OUT}, outTop - l * 0.03)
    tl.add(one(".pbj-meter__fill--ok"), {opacity: [0, 1], scaleX: [0.28, 1], duration: l * 0.16, ease: EASE_OUT}, outTop)

    tl.add(one(".pbj-gauge--fixes"), {opacity: [0, 1], duration: l * 0.08, ease: EASE_OUT}, outTop)
    fixesGaugeCount?.count(tl, outTop, l * 0.14)
    tl.add(one(".pbj-meter__fill--fixes"), {scaleX: [0, 0.86], duration: l * 0.16, ease: EASE_OUT}, outTop)

    const verdict = one(".pbj-verdict")
    tl.add(verdict, {opacity: [0, 1], duration: l * 0.08}, outTop + l * 0.08)
    runRim(tl, verdict, outTop + l * 0.1, l * 0.14)
    tl.add(verdict.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.08}, outTop + l * 0.12)
    showScreen(5, c5.start + l * 0.18, c5)
  }

  // 6. Agent offers: Upper bench quiets cleanly to 0.25 (exact Techtree Ch 6 elegance);
  // Thread + optional Paid offer pack and Sandbox keycap rise cleanly in front.
  {
    const c6 = chapter(6)
    const l = c6.length
    const dimTargets: Element[] = [
      one(".pbj-tray"),
      one(".pbj-cube"),
      okCart,
      one(".pbj-agent"),
      gate,
      one(".pbj-gate-name"),
      ...drawn(".journey-wire"),
    ]
    if (pic.clientWidth < 520) {
      dimTargets.push(one(".pbj-gauge--status"), one(".pbj-gauge--fixes"), one(".pbj-verdict"))
    }
    tl.add(dimTargets, {opacity: [1, 0.25], duration: l * 0.16, ease: EASE_IN_OUT}, c6.start + l * 0.04)
    tl.add(pack, {opacity: [0, 1], y: [10, 0], duration: l * 0.2, ease: EASE_OUT}, c6.start + l * 0.14)
    tl.add(key, {opacity: [0, 1], y: [8, 0], duration: l * 0.18, ease: EASE_OUT}, c6.start + l * 0.22)
    runRim(tl, pack, c6.start + l * 0.34, l * 0.2)
    tl.add(pack.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c6.start + l * 0.38)
    showScreen(6, c6.start + l * 0.16, c6)
  }

  return () => {
    gpu.destroy()
    for (const figure of figures) figure.restore()
  }
}

export const PatchbayJourney = journeyHook(story)

type DemoHook = {el: HTMLElement; scope?: Scope; mode?: string}

export const PatchbayDemo = {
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
        const mode = root.dataset.mode ?? FEEDS[0]
        const rail = root.querySelector<SVGPathElement>(`[data-wire="rail-${mode}"]`)
        if (!rail) return
        const rows = all(root, ".pbj-demo__row")
        const nodes = all<SVGCircleElement>(root, ".pbj-demo__node")
        const length = rail.getTotalLength()
        const end = rail.getPointAtLength(length).y
        // Sub-300ms UI budget per /review-animations STANDARDS.md.
        const run = 240
        const passes = (y: number) => Math.min(90, (run * ((1 - (end - y) / length) * 100 + 4)) / 128)

        flight = createTimeline({onComplete: self => self.revert()})
        sendComet(flight, cometOf(root, `rail-${mode}`), 0, run, 140)
        rows.forEach((row, i) => {
          const at = passes(Number(nodes[i]?.getAttribute("cy") ?? end))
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
      const screen = root.querySelector<HTMLElement>(".pbj-demo__screen")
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
