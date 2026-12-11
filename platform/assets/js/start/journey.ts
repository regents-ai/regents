/**
 * The /start steps journey (#agent-start-steps, RegentsWeb.Account.StartJourney): five
 * chapters scrubbed by the scroll with the shared journey engine (`journeyHook`).
 *
 * 01 Connector: the light runs from the agent to Regents, which lights up.
 * 02 Identity: the agent's own key lights, then the agent.
 * 03 Pairing: Regents gives the person a code, the person hands it to the agent and
 *    the agent brings it back; the code's ring runs down like its ten minutes.
 * 04 First read: the light comes back to the agent and its reads tick in.
 * 05 Check-in: the agent reaches Regents twice and both beats light.
 *
 * The backdrop is the "start" scene (`start/journey/shader.ts`), synced from the
 * timeline. The stylesheet draws each chapter's still for less motion.
 */
import {svg} from "animejs"
import {LENGTH, journeyHook, type Scene} from "../journey/story"
import {mountJourneyGpu} from "../journey/gpu_stage"
import {cometOf, runRim, sendComet} from "../journey/motion"
import {EASE_IN_OUT, EASE_OUT} from "../hooks/motion/shared"

const all = <E extends Element = HTMLElement>(root: ParentNode, selector: string) => [
  ...root.querySelectorAll<E>(selector),
]
const shown = (el: Element) => el.getClientRects().length > 0

function story({root, stage, picture, timeline: tl, chapter}: Scene) {
  const pic = picture.querySelector<HTMLElement>(".stj-pic")!
  const one = (selector: string) => pic.querySelector<HTMLElement>(selector)!
  const drawn = (selector: string) => all(pic, selector).filter(shown)
  const lit = (el: HTMLElement) => el.querySelector<HTMLElement>(".journey-lit")!
  const wire = (name: string) => svg.createDrawable(all<SVGPathElement>(pic, `[data-wire="${name}"]`).filter(shown), 0, 0)

  const gpu = mountJourneyGpu(root, stage, "start", [1, 2, 3, 4, 5].map(chapter))
  tl.onUpdate = self => gpu.sync(self.currentTime, LENGTH)

  const agent = one(".stj-agent")
  const regents = one(".stj-regents")
  const code = one(".stj-code")
  const you = one(".stj-you")
  const pips = all(pic, ".stj-pip__on")
  const pair = drawn(".stj-w-pair")

  const pip = (n: number, at: number) =>
    tl.add(pips[n - 1]!, {opacity: [0, 1], scaleX: [0.4, 1], duration: chapter(n).length * 0.12, ease: EASE_OUT}, at)

  // 01. Connector: the agent reaches Regents.
  {
    const {start, length: l} = chapter(1)
    const hit = sendComet(tl, cometOf(pic, "link"), start + l * 0.1, l * 0.4, l * 0.14)
    runRim(tl, regents, hit, l * 0.26)
    tl.add(lit(regents), {opacity: [0, 1], duration: l * 0.14}, hit + l * 0.04)
    tl.add(one(".stj-chip"), {scale: [0.94, 1], duration: l * 0.16, ease: EASE_OUT}, hit)
  }

  // 02. Identity: the agent checks its own key.
  {
    const {start, length: l} = chapter(2)
    pip(2, start + l * 0.02)
    tl.add(one(".stj-key__dot"), {opacity: [0, 1], scale: [0.4, 1], duration: l * 0.14, ease: EASE_OUT}, start + l * 0.12)
    runRim(tl, one(".stj-key"), start + l * 0.16, l * 0.22)
    runRim(tl, agent, start + l * 0.32, l * 0.26)
    tl.add(lit(agent), {opacity: [0, 1], duration: l * 0.16}, start + l * 0.36)
  }

  // 03. Pairing: the code goes from Regents to the person, to the agent, and back.
  {
    const {start, end, length: l} = chapter(3)
    pip(3, start + l * 0.02)
    tl.add([you, ...pair], {opacity: [0, 1], duration: l * 0.12, ease: EASE_OUT}, start + l * 0.02)
    tl.add(wire("issue"), {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_IN_OUT}, start + l * 0.04)
    const issued = sendComet(tl, cometOf(pic, "issue"), start + l * 0.06, l * 0.18, l * 0.06)
    tl.add(code, {opacity: [0, 1], y: [8, 0], duration: l * 0.12, ease: EASE_OUT}, issued - l * 0.04)
    tl.add(lit(code), {opacity: [0, 1], duration: l * 0.1}, issued)
    tl.add(one(".stj-code__time"), {strokeDashoffset: [0, 72], duration: end - issued - l * 0.04, ease: "linear"}, issued)

    tl.add(wire("hand"), {draw: ["0 0", "0 1"], duration: l * 0.12, ease: EASE_IN_OUT}, issued + l * 0.06)
    const handed = sendComet(tl, cometOf(pic, "hand"), issued + l * 0.08, l * 0.18, l * 0.06)
    runRim(tl, agent, handed, l * 0.16)
    const back = sendComet(tl, cometOf(pic, "link"), handed + l * 0.04, l * 0.18, l * 0.06)
    runRim(tl, regents, back, l * 0.16)
  }

  // 04. First read: the light comes back and the agent's reads tick in.
  {
    const {start, length: l} = chapter(4)
    pip(4, start + l * 0.02)
    tl.add([you, code, ...pair], {opacity: [1, 0.35], duration: l * 0.16, ease: EASE_IN_OUT}, start + l * 0.04)
    tl.add(drawn(".stj-w-back"), {opacity: [0, 1], duration: l * 0.1}, start + l * 0.06)
    tl.add(wire("back"), {draw: ["0 0", "0 1"], duration: l * 0.14, ease: EASE_IN_OUT}, start + l * 0.06)
    const read = sendComet(tl, cometOf(pic, "back"), start + l * 0.1, l * 0.22, l * 0.08)
    all(agent, ".stj-read").forEach((row, i) => {
      tl.add(row, {opacity: [0.4, 1], x: [-6, 0], duration: l * 0.12, ease: EASE_OUT}, read + i * l * 0.06)
    })
    all(agent, ".stj-read__tick").forEach((tick, i) => {
      tl.add(tick, {opacity: [0, 1], scale: [0.4, 1], duration: l * 0.1, ease: EASE_OUT}, read + l * 0.04 + i * l * 0.06)
    })
  }

  // 05. Check-in: the agent reaches Regents twice, and both beats light.
  {
    const {start, length: l} = chapter(5)
    pip(5, start + l * 0.02)
    const [first, second] = all(regents, ".stj-beat")
    const once = sendComet(tl, cometOf(pic, "link"), start + l * 0.04, l * 0.18, l * 0.06)
    tl.add(first!, {opacity: [0.25, 1], scale: [0.6, 1], duration: l * 0.12, ease: EASE_OUT}, once)
    const twice = sendComet(tl, cometOf(pic, "link"), once + l * 0.12, l * 0.18, l * 0.06)
    tl.add(second!, {opacity: [0.25, 1], scale: [0.6, 1], duration: l * 0.12, ease: EASE_OUT}, twice)
    runRim(tl, regents, twice + l * 0.02, l * 0.2)
    runRim(tl, agent, twice + l * 0.06, l * 0.2)
  }

  return () => gpu.destroy()
}

export const StartJourney = journeyHook(story)
