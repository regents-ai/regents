/**
 * Techtree's landing journey (#process) and the demo that closes it (#demonstrations).
 *
 * The journey's picture is one test bench (RegentsWeb.Techtree.Journey) that
 * the story builds up, chapter by chapter: the cases stream into the tray, the scorer's
 * gate arrives and lights, the tray parts and the working cases run, the Skill's
 * cartridge is swapped and the choosing cases pick the revision, the held-back cases
 * run through both versions, and everything gathers into the handover.
 *
 * Where a chapter moves something, it ends where the stylesheet draws that chapter's
 * still. The places the tray's tiles, the tray and the cartridge move to are read from
 * the stylesheet itself: the bench is measured once as each still draws it.
 */
import {stagger} from "animejs"
import {climb} from "./ascent"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {journeyHook, LENGTH, type Scene} from "../journey/story"
import {cometOf, odometer, runRim, sendComet} from "../journey/motion"

export {TechtreeDemo} from "./journey/demo"

type Box = {x: number; y: number; w: number; h: number}

export const TechtreeJourney = journeyHook(({root, stage, picture, fit, timeline: tl, chapter}: Scene) => {
  const chapters = [1, 2, 3, 4, 5, 6].map(chapter)
  const gpu = mountJourneyGpu(root, stage, "techtree", chapters)
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)
  const bench = picture.querySelector<HTMLElement>(".ttj")!
  const all = (selector: string) => [...bench.querySelectorAll<HTMLElement>(selector)]
  const one = (selector: string) => bench.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(selector).filter(el => el.getClientRects().length > 0)
  const comet = (name: string) => cometOf(bench, name)

  // Boxes in picture pixels, from the picture's own corner.
  const origin = picture.getBoundingClientRect()
  const box = (el: Element): Box => {
    const r = el.getBoundingClientRect()
    return {x: (r.left - origin.left) / fit, y: (r.top - origin.top) / fit, w: r.width / fit, h: r.height / fit}
  }
  const move = (from: Box, to: Box) => ({
    x: to.x + to.w / 2 - (from.x + from.w / 2),
    y: to.y + to.h / 2 - (from.y + from.h / 2),
    scale: to.w / from.w,
  })

  // The route climbs while the cases are prepared. Clear the surface before
  // the comparison bars occupy this part of the bench.
  const land = picture.querySelector<SVGSVGElement>(".tt-land")!
  const start = chapter(1).start
  climb(land, tl, start, (chapter(3).end - start) * 0.8)
  tl.add(land, {opacity: [1, 0], duration: chapter(4).length * 0.24}, chapter(4).start)

  const tiles = all(".ttj-tile")
  const tray = one(".ttj-tray")
  const revised = one(".ttj-cartridge--revised")
  const atRest = {tiles: tiles.map(box), tray: box(tray), revised: box(revised)}
  bench.dataset.measure = "grouped"
  const grouped = tiles.map(box)
  bench.dataset.measure = "packed"
  const packed = {tray: box(tray), revised: box(revised)}
  delete bench.dataset.measure

  const group = (name: string) => tiles.filter(tile => tile.dataset.group === name)
  const [working, choosing, held] = [group("working"), group("choosing"), group("final")]
  const flash = (el: HTMLElement) => el.querySelector(".ttj-tile__flash")!
  const counts = all("[data-count]").map(odometer)
  const figure = (selector: string) => odometer(one(`${selector} strong`))
  const figures = {
    start: figure(".ttj-gauge--original .ttj-gauge__figure--start"),
    original: figure(".ttj-gauge--original .ttj-gauge__figure--final"),
    revised: figure(".ttj-gauge--revised .ttj-gauge__figure--final"),
  }
  const share = (el: HTMLElement, name: string) => Number(el.style.getPropertyValue(name))

  // A run of the cases through the bench: the feed, the agent to the gate, then out to
  // the named gauges. Returns when the light reaches them.
  const run = (at: number, length: number, outs: string[]) => {
    const scored = sendComet(tl, comet("feed"), at, length * 0.4, length * 0.15)
    const judged = sendComet(tl, comet("judge"), scored, length * 0.3, length * 0.15)
    return Math.max(judged, ...outs.map(out => sendComet(tl, comet(out), judged, length * 0.3, length * 0.15)))
  }
  // The tiles of a group light one after another over `length`.
  const light = (group: HTMLElement[], at: number, length: number) => {
    group.forEach((tile, i) => {
      tl.add(flash(tile), {opacity: [0, 1, 0], duration: length * 0.3}, at + (i * length * 0.7) / group.length)
    })
  }

  all(".ttj-progress i").forEach((segment, i) => {
    const {start, length} = chapters[i]!
    tl.add(segment, {scaleX: [0, 1], duration: length * 0.82}, start)
  })

  // 1. Intake: the cases stream in from the left edge and settle into the tray.
  {
    const {start: c, length: l} = chapter(1)
    tiles.forEach((tile, i) => {
      const off = -(atRest.tiles[i]!.x + atRest.tiles[i]!.w + 12)
      tl.add(tile, {opacity: [1, 0], duration: l * 0.05}, c)
      tl.add(tile, {x: [0, off], duration: 1}, c + l * 0.05)
      tl.add(tile, {x: [off, 0], opacity: [0, 1], duration: l * 0.3, ease: EASE_OUT}, c + l * 0.08 + ((11 - (i % 12)) * 7 + Math.floor(i / 12) * 3) * l * 0.0045)
    })
    counts[0]?.count(tl, c + l * 0.08, l * 0.62)
  }

  // 2. Success: the scorer's gate arrives, its repeats light, the light runs round it.
  {
    const {start: c, length: l} = chapter(2)
    const gate = one(".ttj-gate")
    tl.add([gate, one(".ttj-gate-name")], {opacity: [0, 1], y: [16, 0], duration: l * 0.25, ease: EASE_OUT}, c + l * 0.05)
    tl.add(drawn("[data-wire='judge']"), {opacity: [0, 1], duration: l * 0.15}, c + l * 0.2)
    tl.add(all(".ttj-pip__on"), {opacity: [0, 1], scale: [0.4, 1], duration: l * 0.1, delay: stagger(l * 0.08), ease: EASE_OUT}, c + l * 0.35)
    runRim(tl, gate, c + l * 0.62, l * 0.25)
    tl.add(gate.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.15}, c + l * 0.7)
  }

  // 3. Baseline: the tray parts into its groups and the final test goes under cover;
  // the working cases run, and the Original gauge counts to their share.
  {
    const {start: c, length: l} = chapter(3)
    tiles.forEach((tile, i) => {
      const from = atRest.tiles[i]!
      const to = grouped[i]!
      tl.add(tile, {x: [0, to.x - from.x], y: [0, to.y - from.y], duration: l * 0.25, ease: EASE_IN_OUT}, c + l * 0.02 + Number(tile.style.getPropertyValue("--g")) * l * 0.03)
    })
    tl.add(all(".ttj-group"), {opacity: [0, 1], duration: l * 0.12}, c + l * 0.2)
    tl.add(one(".ttj-cover"), {opacity: [0, 1], y: [-8, 0], duration: l * 0.12, ease: EASE_OUT}, c + l * 0.28)
    const gauge = one(".ttj-gauge--original")
    tl.add([gauge, ...drawn("[data-wire='original']")], {opacity: [0, 1], duration: l * 0.1}, c + l * 0.34)
    const fill = gauge.querySelector<HTMLElement>(".ttj-meter__fill")!
    const runs = [0, 1, 2].map(k => c + l * (0.42 + k * 0.17))
    runs.forEach(at => run(at, l * 0.13, ["original"]))
    light(working, c + l * 0.42, l * 0.5)
    figures.start.count(tl, c + l * 0.48, l * 0.42)
    tl.add(fill, {scaleX: [0, share(fill, "--start")], duration: l * 0.42, ease: EASE_OUT}, c + l * 0.48)
  }

  // 4. Improve: the cartridge lifts out and the revision slots in; the choosing cases
  // run and the three versions' bars rise, the chosen one marked.
  {
    const {start: c, length: l} = chapter(4)
    tl.add(one(".ttj-cube .journey-cube__face--right"), {"--ttj-stamp": [0, 1], duration: l * 0.14}, c + l * 0.22)
    tl.add(one(".journey-cube__box"), {
      rotateX: [-24, -24], rotateY: [-38, -128], duration: l * 0.32, ease: EASE_IN_OUT,
    }, c + l * 0.08)
    tl.add(one(".ttj-cartridge--original"), {y: [0, -28], opacity: [1, 0], duration: l * 0.18, ease: EASE_IN_OUT}, c + l * 0.04)
    tl.add(revised, {y: [-28, 0], opacity: [0, 1], duration: l * 0.18, ease: EASE_OUT}, c + l * 0.22)
    runRim(tl, revised, c + l * 0.38, l * 0.18)
    const bars = one(".ttj-bars")
    tl.add(bars, {opacity: [0, 1], duration: l * 0.1}, c + l * 0.36)
    ;[0, 1].forEach(k => run(c + l * (0.44 + k * 0.18), l * 0.13, []))
    light(choosing, c + l * 0.44, l * 0.36)
    const fills = all(".ttj-bar")
    fills.forEach((bar, i) => {
      tl.add(bar.querySelector(".ttj-bar__fill")!, {scaleY: [0, share(bar, "--share")], duration: l * 0.24, ease: EASE_OUT}, c + l * (0.5 + i * 0.06))
    })
    const chosen = fills.find(bar => bar.dataset.chosen !== undefined)
    const lit = chosen?.querySelector(".journey-lit")
    if (chosen && lit) {
      runRim(tl, chosen.querySelector(".ttj-bar__fill")!, c + l * 0.82, l * 0.14)
      tl.add(lit, {opacity: [0, 1], duration: l * 0.1}, c + l * 0.84)
    }
  }

  // 5. Final test: the cover lifts, each held-back case lights by its change, the cases
  // run through both versions, the gauges count to the final figures and the verdict lights.
  {
    const {start: c, length: l} = chapter(5)
    tl.add(one(".ttj-cover"), {opacity: [1, 0], y: [0, -8], duration: l * 0.12, ease: EASE_IN_OUT}, c + l * 0.02)
    tl.add(one(".ttj-bars"), {opacity: [1, 0.4], duration: l * 0.1}, c + l * 0.02)
    tl.add([one(".ttj-gauge--revised"), ...drawn("[data-wire='revised']")], {opacity: [0, 1], duration: l * 0.1}, c + l * 0.1)
    held.forEach((tile, i) => {
      const at = c + l * 0.16 + (i * l * 0.4) / held.length
      tl.add(flash(tile), {opacity: [0, 1, 0], duration: l * 0.12}, at)
      tl.add(tile.querySelector(".ttj-tile__mark")!, {opacity: [0, 1], duration: l * 0.06}, at + l * 0.04)
    })
    ;[0, 1, 2].forEach(k => run(c + l * (0.16 + k * 0.16), l * 0.13, ["original", "revised"]))
    const start = one(".ttj-gauge--original .ttj-gauge__figure--start")
    const final = one(".ttj-gauge--original .ttj-gauge__figure--final")
    tl.add(start, {opacity: [1, 0], duration: l * 0.06}, c + l * 0.2)
    tl.add(final, {opacity: [0, 1], duration: l * 0.06}, c + l * 0.24)
    figures.original.count(tl, c + l * 0.26, l * 0.4)
    figures.revised.count(tl, c + l * 0.26, l * 0.4)
    const [originalFill, revisedFill] = all(".ttj-meter__fill")
    tl.add(originalFill!, {scaleX: [share(originalFill!, "--start"), share(originalFill!, "--final")], duration: l * 0.4, ease: EASE_OUT}, c + l * 0.26)
    tl.add(revisedFill!, {scaleX: [0, share(revisedFill!, "--final")], duration: l * 0.4, ease: EASE_OUT}, c + l * 0.26)
    const verdict = one(".ttj-verdict")
    tl.add(verdict, {opacity: [0, 1], duration: l * 0.08}, c + l * 0.7)
    runRim(tl, verdict, c + l * 0.74, l * 0.16)
    tl.add(verdict.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.1}, c + l * 0.76)
  }

  // 6. Handover: the tray, the revised cartridge and the report gather into one pack
  // beside the Rerun key; the light runs round the pack and everything rests.
  {
    const {start: c, length: l} = chapter(6)
    tl.add(
      [one(".ttj-cube"), one(".ttj-agent"), one(".ttj-gate"), one(".ttj-gate-name"), one(".ttj-tray-head"), ...drawn(".journey-wire")],
      {opacity: [1, 0.25], duration: l * 0.15},
      c + l * 0.04,
    )
    tl.add(one(".ttj-bars"), {opacity: [0.4, 0], duration: l * 0.1}, c + l * 0.04)
    tl.add(all(".ttj-group"), {opacity: [1, 0], duration: l * 0.1}, c + l * 0.04)
    const pack = one(".ttj-pack")
    tl.add(pack, {opacity: [0, 1], duration: l * 0.12}, c + l * 0.12)
    const trayTo = move(atRest.tray, packed.tray)
    tl.add(tray, {x: [0, trayTo.x], y: [0, trayTo.y], scale: [1, trayTo.scale], duration: l * 0.28, ease: EASE_IN_OUT}, c + l * 0.14)
    const cartridgeTo = move(atRest.revised, packed.revised)
    tl.add(revised, {x: [0, cartridgeTo.x], y: [0, cartridgeTo.y], scale: [1, cartridgeTo.scale], duration: l * 0.26, ease: EASE_IN_OUT}, c + l * 0.22)
    tl.add(one(".ttj-sheet"), {opacity: [0, 1], y: [10, 0], duration: l * 0.14, ease: EASE_OUT}, c + l * 0.34)
    tl.add(one(".ttj-key"), {opacity: [0, 1], y: [8, 0], duration: l * 0.14, ease: EASE_OUT}, c + l * 0.42)
    tl.add(one(".ttj-seal"), {
      opacity: [0, 1], scale: [1.6, 1], rotate: [-14, 0], duration: l * 0.14, ease: EASE_OUT,
    }, c + l * 0.62)
    runRim(tl, pack, c + l * 0.56, l * 0.2)
    tl.add(pack.querySelector(".journey-lit")!, {opacity: [0, 1], duration: l * 0.12}, c + l * 0.6)
  }

  return () => {
    gpu.destroy()
    for (const odo of [...counts, figures.start, figures.original, figures.revised]) odo.restore()
  }
})
