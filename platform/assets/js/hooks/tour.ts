/**
 * A guided tour of a page (`RegentsWeb.Components.Tour`).
 *
 * The server draws the tour's steps and its layer into templates; this hook
 * copies the layer to the end of the document's body, outside the live page,
 * so nothing the page redraws or moves carries it off. The layer covers the
 * screen and takes no presses; only its card does, and the card stays inside
 * the main content column and keeps off protected controls first, then off the
 * highlighted part.
 *
 * One seamless SVG overlay (`tour/overlay.ts`) renders the dimming cutout,
 * site-colored ring, quiet prior-button dashed halo, and a single long,
 * sweeping curved connector arrow from the prior button/step (or the Tour
 * trigger on Step 1) to the current step. Optional WebGPU light runs on top of
 * the cutout when available.
 */
import {animate, createScope, type JSAnimation, type Scope} from "animejs"

import {createCanvasIsland} from "../canvas_island"
import {watchTheme} from "../theme"
import {createTourOverlay, type PriorFrame} from "../tour/overlay"
import {
  cardSpot,
  contentBounds,
  EDGE,
  elementBox,
  grow,
  holeAround,
  holeRadius,
  mixBox,
  mixSpot,
  noHole,
  ROOM,
  stickyTopClearance,
  underFoot,
  type Box,
  type Spot,
} from "../tour/place"
import type {TourPicture, TourRenderer} from "../tour/renderer"
import {
  BASE,
  EASE_IN_OUT,
  EASE_OUT,
  FAST,
  SLOW,
  byPointer,
  lastInputByKey,
  lastInputByPointer,
  play,
  rest,
  still,
} from "./motion/shared"
import {colourReader} from "./theme_switch"

type Step = {target?: string; title: string; text: string}
type Run = {steps: Step[]; at: number; opener: Element | null}
type Frame = {hole: Box; card: Spot}

// A phone docks the card along the foot of the screen (components/tour.css).
const PHONE = "(max-width: 47.99rem)"

// Protected controls the card keeps clear of whenever possible.
const KEEP_CLEAR = "[data-onchain-step], [data-tour-clear], [data-toast], #flash-region > *"

// How far beyond its part a ring starts as a tour opens, before it closes in.
const OPENING = 20

/** The part a step points at, if it is on the page and drawn. */
function partFor(step: Step | undefined) {
  const part = step?.target ? document.querySelector(step.target) : null
  return part && part.getClientRects().length > 0 ? part : null
}

/** Scrolls a part into view with room round it for its ring, arrow, and sticky top bar. */
function bringIntoView(part: Element, block: ScrollLogicalPosition) {
  const styled = part as HTMLElement | SVGElement
  const style = styled.getAttribute("style")
  const topPad = stickyTopClearance({w: window.innerWidth, h: window.innerHeight}) + ROOM + EDGE + 24
  const sidePad = ROOM + EDGE + 20
  styled.style.scrollMarginTop = `${topPad}px`
  styled.style.scrollMarginBottom = `${sidePad}px`
  styled.style.scrollMarginLeft = `${sidePad}px`
  styled.style.scrollMarginRight = `${sidePad}px`
  styled.scrollIntoView({block, inline: "nearest"})
  if (style === null) styled.removeAttribute("style")
  else styled.setAttribute("style", style)
}

const windowOpen = () => document.querySelector("dialog[open]") !== null

function stepsOf(root: HTMLElement): Step[] {
  const list = root.querySelector<HTMLTemplateElement>("template[data-tour-steps]")!
  return [...list.content.querySelectorAll<HTMLElement>("[data-step]")].map(({dataset}) => ({
    target: dataset.target,
    title: dataset.title!,
    text: dataset.text!,
  }))
}

export type TourController = {destroy(): void}

export function createTour(root: HTMLElement): TourController {
  const template = root.querySelector<HTMLTemplateElement>("template[data-tour-layer]")!
  const layer = template.content.firstElementChild!.cloneNode(true) as HTMLElement
  document.body.append(layer)

  const find = <T extends Element = HTMLElement>(selector: string) => layer.querySelector<T>(selector)!
  const stage = find("[data-tour-stage]")
  const overlay = createTourOverlay(stage)
  const spot = find(".tour__spot")
  const card = find(".tour__card")
  const canvas = find<HTMLCanvasElement>("[data-tour-canvas]")
  const dots = find(".tour__dots")
  const words = find(".tour__words")
  const title = find("[data-tour-title]")
  const text = find("[data-tour-text]")
  const say = find("[data-tour-say]")
  const back = find<HTMLButtonElement>("[data-tour-back]")
  const next = find<HTMLButtonElement>("[data-tour-next]")
  const skip = find<HTMLButtonElement>("[data-tour-skip]")
  const nextLabel = next.querySelector(".rg-button__label")!

  const steps = stepsOf(root)
  const key = root.dataset.tourKey!
  const autoStart = root.dataset.tourAuto === "true"
  const phone = window.matchMedia(PHONE)
  const forced = window.matchMedia("(forced-colors: active)")
  const readColour = colourReader()

  let run: Run | undefined
  let shown: Frame | undefined
  let from: Frame | undefined
  const move = {t: 1}
  const arrow = {t: 1}
  let moving: JSAnimation | undefined
  let drawingArrow: JSAnimation | undefined
  let radius = 0
  let colours: TourPicture["colours"] | undefined
  let draw = () => {}
  let windows: MutationObserver | undefined

  const seen = () => {
    try {
      return localStorage.getItem(key) === "seen"
    } catch {
      return false
    }
  }

  const markSeen = () => {
    try {
      localStorage.setItem(key, "seen")
    } catch {
      // A browser that keeps nothing plays the tour again on its next visit.
    }
  }

  const tell = (what: "opened" | "closed") => root.dispatchEvent(new CustomEvent(`tour:${what}`, {bubbles: true}))

  const view = () => ({
    w: Math.min(layer.clientWidth || window.innerWidth, window.visualViewport?.width ?? window.innerWidth),
    h: Math.min(layer.clientHeight || window.innerHeight, window.visualViewport?.height ?? window.innerHeight),
  })
  const cardSize = () => ({w: spot.offsetWidth, h: spot.offsetHeight})

  /** The prior element the curved connector arrow originates from for the current step. */
  const priorElement = (): Element | null => {
    if (!run) return null
    const currentPart = partFor(run.steps[run.at])
    if (!currentPart) return null

    if (run.at === 0) {
      const startBtn = document.getElementById(`${root.id}-start`)
      const trigger =
        startBtn && startBtn.getClientRects().length > 0
          ? startBtn
          : run.opener && run.opener instanceof HTMLElement && run.opener !== document.body && run.opener.getClientRects().length > 0
            ? run.opener
            : null
      return trigger && trigger !== currentPart ? trigger : null
    }

    for (let i = run.at - 1; i >= 0; i--) {
      const candidate = partFor(run.steps[i])
      if (candidate && candidate !== currentPart) return candidate
    }
    return null
  }

  const priorFrame = (size: {w: number; h: number}): PriorFrame | undefined => {
    const el = priorElement()
    if (!el) return undefined
    const raw = elementBox(el)
    const topClear = stickyTopClearance(size)
    // Never draw a prior dashed halo peeking behind a sticky header or clipped outside the viewport.
    if (raw.y < topClear + 2 || raw.y + raw.h > size.h - 4 || raw.x < 0 || raw.x + raw.w > size.w) {
      return undefined
    }
    const box = holeAround(raw, size)
    return {box, radius: holeRadius(el, box)}
  }

  // Where the hole and the card belong for the step on show, as the page stands now.
  const aim = (): Frame => {
    const size = view()
    const currentPart = partFor(run!.steps[run!.at])
    const hole = currentPart ? holeAround(elementBox(currentPart), size) : noHole(size)
    const clear = [...document.querySelectorAll(KEEP_CLEAR)]
      .filter(control => control.getClientRects().length > 0 && (!currentPart || !currentPart.contains(control)))
      .map(elementBox)
    const bounds = contentBounds(size)
    return {hole, card: cardSpot(currentPart ? hole : undefined, cardSize(), size, phone.matches, clear, bounds)}
  }

  const render = () => {
    if (!run) return
    const size = view()
    const to = aim()
    shown =
      from && move.t < 1 ? {hole: mixBox(from.hole, to.hole, move.t), card: mixSpot(from.card, to.card, move.t)} : to
    const cSize = cardSize()
    const cardBox: Box = {x: shown.card.x, y: shown.card.y, w: cSize.w, h: cSize.h}
    overlay.sync(shown.hole, radius, size, priorFrame(size), cardBox, arrow.t)
    spot.style.transform = `translate(${Math.round(shown.card.x)}px, ${Math.round(shown.card.y)}px)`
    draw()
  }

  const readColours = (): TourPicture["colours"] => {
    let page: TourPicture["colours"]["page"] | undefined
    for (let el: Element | null = root; el && !page; el = el.parentElement) {
      const found = readColour(getComputedStyle(el).backgroundColor)
      if (found?.opaque) page = found.rgb
    }
    const ring = readColour(getComputedStyle(overlay.ringElement()).stroke)?.rgb ?? [255, 108, 36]
    return {page: page ?? [12, 12, 12], ring}
  }

  const picture = (): TourPicture => {
    colours ??= readColours()
    const hole = shown && shown.hole.w > 0 ? shown.hole : undefined
    return {width: canvas.clientWidth, height: canvas.clientHeight, hole, radius, run: move.t, colours}
  }

  const island = createCanvasIsland<TourRenderer>(layer, {}, {
    canvasSelector: "[data-tour-canvas]",
    readyFlag: "tourReady",
    motionSensitive: true,
    continuous: false,
    browserLoad: async (surface, size, lost) => {
      const {createTourRenderer} = await import("../tour/renderer")
      return createTourRenderer(surface, size, lost)
    },
    interact: ({renderer, nudge, onReady}) => {
      draw = () => {
        const current = renderer()
        if (!current) return
        current.show(picture())
        nudge()
      }
      onReady(() => renderer()?.show(picture()))
      return () => {
        draw = () => {}
      }
    },
  })

  const scope: Scope = createScope({root: layer})
  scope.add(() => {
    scope.add("glide", (opening: boolean) => {
      moving?.cancel()
      drawingArrow?.cancel()
      moving = animate(move, {
        t: [0, 1],
        duration: SLOW,
        ease: opening ? EASE_OUT : EASE_IN_OUT,
        onUpdate: render,
      })
      drawingArrow = animate(arrow, {
        t: [0, 1],
        duration: 340,
        delay: opening ? 60 : 90,
        ease: EASE_OUT,
        onUpdate: render,
      })
      if (opening) {
        play(overlay.fadeTargets(), {opacity: {from: 0}, duration: BASE, ease: EASE_OUT})
        play(card, {y: {from: -6}, opacity: {from: 0}, duration: BASE, ease: EASE_OUT})
      } else {
        play(words, {opacity: {from: 0}, duration: FAST, ease: EASE_OUT})
      }
    })

    scope.add("leave", () => {
      stage.dataset.leaving = ""
      play([...overlay.fadeTargets(), card], {opacity: {to: 0}, duration: FAST, ease: EASE_OUT}).then(() => {
        if (!run) hide()
      })
    })
  })

  const hide = () => {
    delete stage.dataset.leaving
    stage.hidden = true
    overlay.reset()
    rest([...overlay.fadeTargets(), card])
  }

  const resized = new ResizeObserver(render)

  const onKey = (event: KeyboardEvent) => {
    if (!run || event.key !== "Escape" || windowOpen()) return
    event.preventDefault()
    finish(false)
  }

  const watch = () => {
    window.addEventListener("resize", render)
    document.addEventListener("scroll", render, {capture: true, passive: true})
    document.addEventListener("keydown", onKey)
  }

  const unwatch = () => {
    window.removeEventListener("resize", render)
    document.removeEventListener("scroll", render, {capture: true})
    document.removeEventListener("keydown", onKey)
    resized.disconnect()
  }

  const observe = (part: Element | null) => {
    resized.disconnect()
    resized.observe(spot)
    if (root.parentElement) resized.observe(root.parentElement)
    if (part) resized.observe(part)
  }

  const go = (at: number, moves: boolean, opening = false) => {
    const current = run!
    current.at = at
    const step = current.steps[at]
    title.textContent = step.title
    text.textContent = step.text
    if (at === 0 && document.activeElement === back) {
      next.focus({preventScroll: true, focusVisible: lastInputByKey()})
    }
    back.hidden = at === 0
    nextLabel.textContent = at === current.steps.length - 1 ? "Done" : "Next"
    ;[...dots.children].forEach((dot, i) => dot.toggleAttribute("data-current", i === at))
    if (!opening) say.textContent = `${step.title}. ${step.text} Step ${at + 1} of ${current.steps.length}.`

    const part = partFor(step)
    if (part) bringIntoView(part, "nearest")
    if (part && phone.matches && underFoot(holeAround(elementBox(part), view()), cardSize(), view())) {
      bringIntoView(part, "center")
    }
    observe(part)
    if (part) radius = holeRadius(part, holeAround(elementBox(part), view()))

    moving?.cancel()
    drawingArrow?.cancel()
    move.t = 1
    arrow.t = 1
    if (moves && (opening || shown)) {
      const to = aim()
      from = opening ? {hole: part ? grow(to.hole, OPENING) : to.hole, card: to.card} : shown
      move.t = 0
      arrow.t = 0
      scope.methods.glide(opening)
    }
    render()
  }

  const start = (moves: boolean) => {
    stopWaiting()
    const opener = run ? run.opener : document.activeElement
    const liveSteps = steps.filter(step => !step.target || partFor(step))
    if (liveSteps.length === 0) return
    run = {steps: liveSteps, at: 0, opener}
    tell("opened")
    rest([...overlay.fadeTargets(), card])
    hide()
    stage.hidden = false
    dots.replaceChildren(...run.steps.map(() => document.createElement("li")))
    unwatch()
    watch()
    if (!still(layer) && !forced.matches) island.mount()
    go(0, moves, true)
    next.focus({preventScroll: true, focusVisible: lastInputByKey()})
  }

  const finish = (moves: boolean) => {
    if (!run) return
    markSeen()
    const {opener} = run
    run = undefined
    unwatch()
    island.destroy()
    moving?.cancel()
    drawingArrow?.cancel()
    if (layer.contains(document.activeElement)) {
      const home = opener instanceof HTMLElement && opener.isConnected && opener !== document.body ? opener : null
      ;(home ?? document.getElementById(`${root.id}-start`))?.focus({focusVisible: lastInputByKey()})
    }
    if (moves) scope.methods.leave()
    else hide()
    tell("closed")
  }

  const stopWaiting = () => {
    windows?.disconnect()
    windows = undefined
  }

  const consider = () => {
    if (!autoStart || run || seen()) return
    if (!windowOpen()) return start(!still(layer))
    if (windows) return
    windows = new MutationObserver(() => {
      if (windowOpen()) return
      stopWaiting()
      consider()
    })
    windows.observe(document.body, {subtree: true, childList: true, attributes: true, attributeFilter: ["open"]})
  }

  const events = new AbortController()
  const listen = {signal: events.signal}
  next.addEventListener(
    "click",
    event => {
      if (!run) return
      if (run.at === run.steps.length - 1) finish(byPointer(event) && !still(layer))
      else go(run.at + 1, byPointer(event) && !still(layer))
    },
    listen,
  )
  back.addEventListener("click", event => run && go(run.at - 1, byPointer(event) && !still(layer)), listen)
  skip.addEventListener("click", event => finish(byPointer(event) && !still(layer)), listen)
  root.addEventListener("tour:play", () => start(lastInputByPointer() && !still(layer)), listen)
  const follow = watchTheme(() => {
    colours = undefined
    draw()
  })

  consider()

  return {
    destroy() {
      stopWaiting()
      unwatch()
      events.abort()
      follow()
      island.destroy()
      scope.revert()
      layer.remove()
    },
  }
}

type TourHook = {el: HTMLElement; tour?: TourController}

export const Tour = {
  mounted(this: TourHook) {
    this.tour = createTour(this.el)
  },
  destroyed(this: TourHook) {
    this.tour?.destroy()
    this.tour = undefined
  },
}
