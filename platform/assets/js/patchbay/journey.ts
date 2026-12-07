/**
 * Patchbay's landing journey (#signals) and closing terminal demo (#terminal).
 *
 * Combines a demand-rendered vgpu 0.6.0 WebGPU optical switchboard backdrop
 * (`patchbay/journey/shader.ts`) with one scroll-scrubbed Anime.js 5 timeline
 * (`journey/story.ts`) and CSS-measured physical layout morphing (`data-measure`):
 *   1. Blind call: Agent probes Target API and bounces back HTTP 402 with fault rim.
 *   2. Price terms (x402): x402 bay lifts from docked tray, live endpoints stagger in,
 *      odometer rolls, and comets route through the central Prism.
 *   3. Stack audit (CVEs): CVE bay deploys, 12-cell lockfile matrix runs a staggered
 *      vulnerability sweep, and advisories route to the Prism.
 *   4. Site tools (WebMCP): WebMCP bay deploys, typed tool chips snap in, and sites
 *      route into the Prism.
 *   5. Peer fixes: All three bays converge tight around the Prism, synchronized comets
 *      heal the agent from 402 Blind -> 200 Verified, and Known Fixes counts up.
 *   6. Agent offers: Readout transforms to the bilateral free-thread + labeled Paid
 *      offer strip while an amber comet seals the offer rail.
 */
import {createScope, createTimeline, stagger, svg, type Scope, type Timeline} from "animejs"
import {LENGTH, journeyHook, type Chapter, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"
import {EASE_IN_OUT, EASE_OUT, lastInputByPointer, still} from "../hooks/motion/shared"
import {onFirstSight} from "../hooks/motion/reveals"

const FEEDS = ["x402", "cves", "webmcp"] as const

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]

type Box = {x: number; y: number; w: number; h: number}

function story({root, stage, picture, fit, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".pbj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)

  // Mount demand-rendered vgpu 0.6.0 WebGPU backdrop driven by Anime.js 5 timeline.
  const gpu = mountJourneyGpu(root, stage, "patchbay", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  // Measure physical layout targets once from CSS stills (exact Techtree technique).
  const origin = picture.getBoundingClientRect()
  const box = (el: Element): Box => {
    const r = el.getBoundingClientRect()
    return {
      x: (r.left - origin.left) / fit,
      y: (r.top - origin.top) / fit,
      w: r.width / fit,
      h: r.height / fit,
    }
  }
  const bays = FEEDS.map(id => one(`.pbj-bay--${id}`))
  const restBays = bays.map(box)
  pic.dataset.measure = "deployed"
  const deployedBays = bays.map(box)
  pic.dataset.measure = "converged"
  const convergedBays = bays.map(box)
  delete pic.dataset.measure

  const core = one(".pbj-core")
  const target = one(".pbj-target")
  const prism = one(".pbj-prism")
  const readout = one(".pbj-readout")
  const screens = all(pic, ".pbj-screen")
  const figures: ReturnType<typeof odometer>[] = []

  // Drawable structural conduits via Anime.js 5 svg.createDrawable.
  const drawables = new Map<string, ReturnType<typeof svg.createDrawable>>()
  for (const id of [...FEEDS, "offer"]) {
    const paths = all<SVGPathElement>(pic, `[data-wire="${id}"]`).filter(
      el => el.getClientRects().length > 0,
    )
    if (paths.length) drawables.set(id, svg.createDrawable(paths, 0, 0))
  }

  const bayCounts = bays.map(bay => {
    const el = bay.querySelector<HTMLElement>("[data-count]")
    if (!el) return undefined
    const odo = odometer(el)
    figures.push(odo)
    return odo
  })

  const showScreen = (n: number, at: number, {length}: Chapter) => {
    if (n > 1) tl.add(screens[n - 2]!, {opacity: [1, 0], y: [0, -6], duration: length * 0.08, ease: EASE_IN_OUT}, at)
    tl.add(screens[n - 1]!, {opacity: [0, 1], y: [8, 0], duration: length * 0.12, ease: EASE_OUT}, at + length * 0.02)
    runRim(tl, readout, at, length * 0.16)
    const count = screens[n - 1]?.querySelector<HTMLElement>("[data-count]")
    if (!count) return
    const figure = odometer(count)
    figure.count(tl, at + length * 0.02, length * 0.16)
    figures.push(figure)
  }

  // 1. Blind call: Agent fires a probe to External Endpoint; 402 bounces back and lights fault rim.
  {
    const c1 = chapter(1)
    const l = c1.length
    tl.add(one(".pbj-core__failed"), {opacity: [1, 0.25], duration: l * 0.08}, c1.start + l * 0.04)
    const hit = sendComet(tl, cometOf(pic, "call"), c1.start + l * 0.12, l * 0.26, l * 0.08)
    runRim(tl, target, hit, l * 0.14)
    const back = sendComet(tl, cometOf(pic, "failed"), hit + l * 0.04, l * 0.26, l * 0.08)
    tl.add(one(".pbj-core__failed"), {opacity: [0.25, 1], duration: l * 0.08}, back)
    tl.add(core, {x: [0, -5, 4, -2, 0], duration: l * 0.14, ease: EASE_OUT}, back)
    runRim(tl, core, back, l * 0.16)
  }

  // 2-4. x402, CVEs, WebMCP: each bay physically lifts from docked -> deployed, draws its
  // conduit with Anime.js 5 createDrawable, animates its bespoke internal telemetry, and
  // streams comets into the central Patchbay Prism.
  FEEDS.forEach((id, i) => {
    const c = chapter(i + 2)
    const l = c.length
    const bay = bays[i]!
    const from = restBays[i]!
    const to = deployedBays[i]!
    const dy = to.y - from.y
    const dx = to.x - from.x

    if (i === 0) {
      tl.add(one(".pbj-core__failed"), {opacity: [1, 0.35], duration: l * 0.1}, c.start)
    }

    tl.add(
      bay,
      {x: [0, dx], y: [0, dy], opacity: [0.34, 1], duration: l * 0.22, ease: EASE_OUT},
      c.start + l * 0.04,
    )
    tl.add(bay.querySelector(".pbj-bay__lit")!, {opacity: [0, 1], duration: l * 0.14}, c.start + l * 0.16)
    runRim(tl, bay, c.start + l * 0.16, l * 0.18)

    bayCounts[i]?.count(tl, c.start + l * 0.08, l * 0.22)

    // Bespoke internal choreography per bay.
    if (id === "x402") {
      tl.add(
        all(bay, ".pbj-bay__row"),
        {opacity: [0.2, 1], x: [-8, 0], duration: l * 0.18, delay: stagger(l * 0.07), ease: EASE_OUT},
        c.start + l * 0.18,
      )
    } else if (id === "cves") {
      const flashes = all(bay, ".pbj-dep-cell__flash")
      tl.add(
        flashes,
        {opacity: [0, 1, 0.15], scale: [0.6, 1, 0.9], duration: l * 0.14, delay: stagger(l * 0.025), ease: EASE_OUT},
        c.start + l * 0.16,
      )
      const vulns = all(bay, ".pbj-dep-cell[data-vuln]")
      tl.add(vulns, {scale: [1, 1.15, 1], duration: l * 0.18, ease: EASE_OUT}, c.start + l * 0.42)
    } else if (id === "webmcp") {
      tl.add(
        all(bay, ".pbj-tool-chip"),
        {opacity: [0.25, 1], y: [6, 0], duration: l * 0.16, delay: stagger(l * 0.06), ease: EASE_OUT},
        c.start + l * 0.18,
      )
    }

    const line = drawables.get(id)
    if (line) {
      tl.add(line, {draw: ["0 0", "0 1"], duration: l * 0.22, ease: EASE_IN_OUT}, c.start + l * 0.22)
    }

    const arrived = sendComet(tl, cometOf(pic, id), c.start + l * 0.24, l * 0.18, l * 0.07)
    tl.add(one(`.pbj-pip[data-mode="${id}"]`), {opacity: [0.32, 1], scale: [0.92, 1], duration: l * 0.1, ease: EASE_OUT}, arrived)
    runRim(tl, prism, arrived, l * 0.14)
    showScreen(i + 2, c.start + l * 0.22, c)
  })

  // 5. Peer fixes: All three bays pull tight into converged geometry, synchronized comets
  // fire through the Prism, the target call returns 200 Verified, vulnerable lockfile
  // cells heal to emerald, and the Agent Core flips cleanly without pill overlap.
  {
    const c5 = chapter(5)
    const l = c5.length

    bays.forEach((bay, i) => {
      const from = restBays[i]!
      const dep = deployedBays[i]!
      const conv = convergedBays[i]!
      tl.add(
        bay,
        {
          x: [dep.x - from.x, conv.x - from.x],
          y: [dep.y - from.y, conv.y - from.y],
          duration: l * 0.18,
          ease: EASE_IN_OUT,
        },
        c5.start + l * 0.02 + i * l * 0.015,
      )
    })

    for (const id of FEEDS) {
      sendComet(tl, cometOf(pic, id), c5.start + l * 0.04, l * 0.1, l * 0.04)
    }
    const prismHit = c5.start + l * 0.11
    tl.add(one(".pbj-prism__lit"), {opacity: [0, 1], duration: l * 0.08}, prismHit)
    runRim(tl, prism, prismHit, l * 0.12)

    const out = sendComet(tl, cometOf(pic, "prism-out"), prismHit + l * 0.01, l * 0.09, l * 0.04)
    const retryHit = sendComet(tl, cometOf(pic, "call"), out - l * 0.02, l * 0.09, l * 0.04)
    const healed = sendComet(tl, cometOf(pic, "fixed"), retryHit - l * 0.02, l * 0.09, l * 0.04)

    tl.add(one(".pbj-core__failed"), {opacity: [0.35, 0], duration: l * 0.04}, healed - l * 0.02)
    tl.add(one(".pbj-core__fixed"), {opacity: [0, 1], duration: l * 0.08}, healed)
    tl.add(one(".pbj-pill--bad"), {opacity: [1, 0], y: [0, -4], duration: l * 0.04, ease: EASE_IN_OUT}, healed - l * 0.02)
    tl.add(one(".pbj-pill--good"), {opacity: [0, 1], y: [4, 0], duration: l * 0.06, ease: EASE_OUT}, healed + l * 0.02)
    tl.add(one(".pbj-target__fault"), {opacity: [1, 0], y: [0, -4], duration: l * 0.04, ease: EASE_IN_OUT}, retryHit - l * 0.02)
    tl.add(one(".pbj-target__ok"), {opacity: [0, 1], y: [4, 0], duration: l * 0.06, ease: EASE_OUT}, retryHit + l * 0.02)
    tl.add(
      all(pic, ".pbj-dep-cell__healed"),
      {opacity: [0, 1], duration: l * 0.1, delay: stagger(l * 0.04), ease: EASE_OUT},
      healed,
    )
    runRim(tl, core, healed, l * 0.14)
    showScreen(5, c5.start + l * 0.18, c5)
  }

  // 6. Agent offers: Bays and their colored feed conduits quiet down to calm context;
  // one clean offer rail illuminates the free-thread + labeled Paid offer bar.
  {
    const c6 = chapter(6)
    const l = c6.length
    tl.add(bays, {opacity: [1, 0.42], duration: l * 0.16, ease: EASE_IN_OUT}, c6.start + l * 0.03)
    tl.add(all(pic, ".pbj-wire-bay"), {opacity: [1, 0.22], duration: l * 0.16, ease: EASE_IN_OUT}, c6.start + l * 0.03)
    const offerLine = drawables.get("offer")
    if (offerLine) {
      tl.add(offerLine, {draw: ["0 0", "0 1"], duration: l * 0.18, ease: EASE_OUT}, c6.start + l * 0.06)
    }
    const offerArrived = sendComet(tl, cometOf(pic, "offer"), c6.start + l * 0.14, l * 0.18, l * 0.08)
    showScreen(6, c6.start + l * 0.18, c6)
    const paidChip = screens[5]?.querySelector<HTMLElement>(".pbj-chip")
    if (paidChip) runRim(tl, paidChip, offerArrived, l * 0.16)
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
