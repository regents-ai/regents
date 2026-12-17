/**
 * The guided tour of a fleet's page (`RegentsWeb.Keyfleet.Components.Tour`).
 *
 * Uses the shared seamless SVG overlay (`tour/overlay.ts`) and curved connector
 * arrow engine (`tour/connector.ts`) so Keyfleet's spotlight cutout, ring,
 * card placement, and sweeping arrows match every other Regents surface, while
 * preserving Keyfleet's visitor/holder step lists and skill-prompt copy button.
 */
import {animate, createScope, type JSAnimation, type Scope} from "animejs"

import {createCanvasIsland} from "../../../../assets/js/canvas_island"
import {watchTheme} from "../../../../assets/js/theme"
import {createTourOverlay, type PriorFrame} from "../../../../assets/js/tour/overlay"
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
} from "../../../../assets/js/tour/place"
import type {TourPicture, TourRenderer} from "../../../../assets/js/tour/renderer"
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
} from "../../../../assets/js/hooks/motion/shared"
import {colourReader} from "../../../../assets/js/hooks/theme_switch"

type Kind = "visitor" | "holder"
type Step = {target?: string; title: string; text: string; copy?: string}
type Run = {kind: Kind; steps: Step[]; at: number; opener: Element | null}
type Frame = {hole: Box; card: Spot}

const PHONE = "(max-width: 47.99rem)"
const KEEP_CLEAR = "#fleet-get-key, #shell-get-key, [data-onchain-step], [data-toast], .toast"
const OPENING = 20

function partFor(step: Step | undefined) {
  const part = step?.target ? document.querySelector(step.target) : null
  return part && part.getClientRects().length > 0 ? part : null
}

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

function stepsOf(root: HTMLElement, kind: Kind): Step[] {
  const list = root.querySelector<HTMLTemplateElement>(`template[data-tour-steps="${kind}"]`)!
  return [...list.content.querySelectorAll<HTMLElement>("[data-step]")].map(({dataset}) => ({
    target: dataset.target,
    title: dataset.title!,
    text: dataset.text!,
    copy: dataset.copy,
  }))
}

export type TourController = {
  update(): void
  destroy(): void
}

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
  const copy = find<HTMLButtonElement>("[data-tour-copy]")
  const say = find("[data-tour-say]")
  const back = find<HTMLButtonElement>("[data-tour-back]")
  const next = find<HTMLButtonElement>("[data-tour-next]")
  const skip = find<HTMLButtonElement>("[data-tour-skip]")
  const nextLabel = next.querySelector(".rg-button__label")!

  const tours: Record<Kind, Step[]> = {visitor: stepsOf(root, "visitor"), holder: stepsOf(root, "holder")}
  const phone = window.matchMedia(PHONE)
  const forced = window.matchMedia("(forced-colors: active)")
  const readColour = colourReader()

  let run: Run | undefined
  // What is on the screen now, where the move set off from, and the cached
  // layout snapshot so each frame of `glide` and `drawingArrow` updates
  // transforms/SVG without forced synchronous layout reads.
  let shown: Frame | undefined
  let from: Frame | undefined
  let targetFrame: Frame | undefined
  let layerSize = {w: 0, h: 0}
  let canvasSize = {w: 0, h: 0}
  let cardDims = {w: 0, h: 0}
  let cachedPrior: PriorFrame | undefined
  const move = {t: 1}
  const arrow = {t: 1}
  let moving: JSAnimation | undefined
  let drawingArrow: JSAnimation | undefined
  let radius = 0
  let colours: TourPicture["colours"] | undefined
  let draw = () => {}

  const view = () => ({
    w: Math.min(layer.clientWidth || window.innerWidth, window.visualViewport?.width ?? window.innerWidth),
    h: Math.min(layer.clientHeight || window.innerHeight, window.visualViewport?.height ?? window.innerHeight),
  })
  const cardSize = () => ({w: spot.offsetWidth, h: spot.offsetHeight})

  const priorElement = (): Element | null => {
    if (!run) return null
    const currentPart = partFor(run.steps[run.at])
    if (!currentPart) return null

    if (run.at === 0) {
      const startBtn = document.getElementById("fleet-tour-start")
      return startBtn && startBtn !== currentPart && startBtn.getClientRects().length > 0 ? startBtn : null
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
    if (raw.y < topClear + 2 || raw.y + raw.h > size.h - 4 || raw.x < 0 || raw.x + raw.w > size.w) {
      return undefined
    }
    const box = holeAround(raw, size)
    return {box, radius: holeRadius(el, box)}
  }

  const aim = (): Frame => {
    layerSize = view()
    canvasSize = {w: canvas.clientWidth, h: canvas.clientHeight}
    cardDims = cardSize()
    cachedPrior = priorFrame(layerSize)
    const currentPart = partFor(run!.steps[run!.at])
    const hole = currentPart ? holeAround(elementBox(currentPart), layerSize) : noHole(layerSize)
    const clear = [...document.querySelectorAll(KEEP_CLEAR)]
      .filter(control => control.getClientRects().length > 0 && (!currentPart || !currentPart.contains(control)))
      .map(elementBox)
    const bounds = contentBounds(layerSize)
    return {hole, card: cardSpot(currentPart ? hole : undefined, cardDims, layerSize, phone.matches, clear, bounds)}
  }

  // Pure transform + SVG + GPU write using the cached layout snapshot (zero DOM reads).
  const paint = () => {
    if (!run || !targetFrame) return
    shown =
      from && move.t < 1
        ? {hole: mixBox(from.hole, targetFrame.hole, move.t), card: mixSpot(from.card, targetFrame.card, move.t)}
        : targetFrame
    const cardBox: Box = {x: shown.card.x, y: shown.card.y, w: cardDims.w, h: cardDims.h}
    overlay.sync(shown.hole, radius, layerSize, cachedPrior, cardBox, arrow.t)
    spot.style.transform = `translate(${Math.round(shown.card.x)}px, ${Math.round(shown.card.y)}px)`
    draw()
  }

  const render = () => {
    if (!run) return
    targetFrame = aim()
    paint()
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
    return {width: canvasSize.w, height: canvasSize.h, hole, radius, run: move.t, colours}
  }

  const island = createCanvasIsland<TourRenderer>(layer, {}, {
    canvasSelector: "[data-tour-canvas]",
    readyFlag: "tourReady",
    motionSensitive: true,
    continuous: false,
    browserLoad: async (surface, size, lost) => {
      const {createTourRenderer} = await import("../../../../assets/js/tour/renderer")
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
        onUpdate: paint,
      })
      drawingArrow = animate(arrow, {
        t: [0, 1],
        duration: 340,
        delay: opening ? 60 : 90,
        ease: EASE_OUT,
        onUpdate: paint,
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
    shown = undefined
    from = undefined
    targetFrame = undefined
    cachedPrior = undefined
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
    copy.hidden = !step.copy
    copy.dataset.copyText = step.copy ?? ""
    back.hidden = at === 0
    if (back.hidden && document.activeElement === back) next.focus({preventScroll: true, focusVisible: lastInputByKey()})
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
    targetFrame = aim()
    if (moves && (opening || shown)) {
      from = opening ? {hole: part ? grow(targetFrame.hole, OPENING) : targetFrame.hole, card: targetFrame.card} : shown
      move.t = 0
      arrow.t = 0
      scope.methods.glide(opening)
    }
    paint()
  }

  const start = (kind: Kind, moves: boolean) => {
    const opener = run ? run.opener : document.activeElement
    const liveSteps = tours[kind].filter(step => !step.target || partFor(step))
    if (liveSteps.length === 0) return
    run = {kind, steps: liveSteps, at: 0, opener}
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
    const {opener} = run
    run = undefined
    unwatch()
    island.destroy()
    moving?.cancel()
    drawingArrow?.cancel()
    if (layer.contains(document.activeElement)) {
      const home = opener instanceof HTMLElement && opener.isConnected && opener !== document.body ? opener : null
      ;(home ?? document.getElementById("fleet-tour-start"))?.focus({focusVisible: lastInputByKey()})
    }
    if (moves) scope.methods.leave()
    else hide()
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
  root.addEventListener(
    "keyfleet:tour",
    () => start(root.dataset.tour as Kind, lastInputByPointer() && !still(layer)),
    listen,
  )
  const follow = watchTheme(() => {
    colours = undefined
    draw()
  })

  return {
    update() {
      if (run?.kind === "visitor" && root.dataset.tour === "holder") finish(false)
      render()
    },
    destroy() {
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
  updated(this: TourHook) {
    this.tour?.update()
  },
  destroyed(this: TourHook) {
    this.tour?.destroy()
    this.tour = undefined
  },
}
