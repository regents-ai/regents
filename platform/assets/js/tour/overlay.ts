/**
 * Drives the guided tour's single seamless SVG overlay:
 * - evenodd rounded-rectangle dimming scrim (zero corner seams)
 * - site-colored spotlight ring + soft luminous outer halo
 * - subtle dashed origin frame around the prior button
 * - long, sweeping curved connector arrow from prior button -> current step
 */
import {connectorBetween} from "./connector"
import {cutoutPath, stickyTopClearance, type Box, type Size} from "./place"

export type PriorFrame = {box: Box; radius: number}

export type TourOverlay = {
  sync(
    hole: Box,
    radius: number,
    view: Size,
    prior: PriorFrame | undefined,
    card: Box | undefined,
    arrowProgress: number,
  ): void
  reset(): void
  ringElement(): Element
  accentElement(): Element
  fadeTargets(): Element[]
}

const r1 = (n: number) => Math.round(n * 10) / 10

export function createTourOverlay(stage: HTMLElement): TourOverlay {
  const find = <T extends Element = SVGElement>(selector: string) => stage.querySelector<T>(selector)!
  const svg = find<SVGSVGElement>("[data-tour-svg]")
  const shade = find<SVGPathElement>("[data-tour-shade]")
  const priorGhost = find<SVGRectElement>("[data-tour-prior]")
  const ringHalo = find<SVGRectElement>("[data-tour-halo]")
  const ringStroke = find<SVGRectElement>("[data-tour-ring]")
  const arrowGroup = find<SVGGElement>("[data-tour-arrow]")
  const arrowCasing = find<SVGPathElement>("[data-tour-arrow-casing]")
  const arrowLine = find<SVGPathElement>("[data-tour-arrow-line]")
  const arrowHeadCasing = find<SVGPathElement>("[data-tour-arrow-head-casing]")
  const arrowHead = find<SVGPathElement>("[data-tour-arrow-head]")
  const arrowOrigin = find<SVGCircleElement>("[data-tour-arrow-origin]")

  let lastView = ""
  let lastPathD = ""
  let cachedLength = 0

  const measureLength = (d: string): number => {
    if (d === lastPathD && cachedLength > 0) return cachedLength
    lastPathD = d
    try {
      cachedLength = arrowLine.getTotalLength()
    } catch {
      cachedLength = 240
    }
    return cachedLength
  }

  const hidePriorAndArrow = () => {
    priorGhost.style.opacity = "0"
    arrowGroup.style.display = "none"
    arrowGroup.setAttribute("hidden", "")
  }

  return {
    sync(hole, radius, view, prior, card, arrowProgress) {
      const vw = Math.max(1, Math.round(view.w))
      const vh = Math.max(1, Math.round(view.h))
      const viewKey = `${vw}x${vh}`
      if (viewKey !== lastView) {
        lastView = viewKey
        svg.setAttribute("viewBox", `0 0 ${vw} ${vh}`)
      }

      shade.setAttribute("d", cutoutPath(hole, view, radius))

      const hasHole = hole.w >= 2 && hole.h >= 2
      if (hasHole) {
        const rx = r1(hole.x - 1)
        const ry = r1(hole.y - 1)
        const rw = r1(hole.w + 2)
        const rh = r1(hole.h + 2)
        const rr = r1(Math.min(radius + 1, rw / 2, rh / 2))
        for (const rect of [ringHalo, ringStroke]) {
          rect.setAttribute("x", String(rx))
          rect.setAttribute("y", String(ry))
          rect.setAttribute("width", String(rw))
          rect.setAttribute("height", String(rh))
          rect.setAttribute("rx", String(rr))
          rect.setAttribute("ry", String(rr))
          rect.style.opacity = ""
        }
      } else {
        ringHalo.style.opacity = "0"
        ringStroke.style.opacity = "0"
      }

      const topClear = Math.max(18, stickyTopClearance(view) + 10)
      const connector = hasHole && prior ? connectorBetween(prior.box, hole, card, view, topClear) : null
      if (!connector) {
        hidePriorAndArrow()
        return
      }

      const pb = connector.prior
      const pr = r1(Math.min(prior!.radius, pb.w / 2, pb.h / 2))
      priorGhost.setAttribute("x", String(r1(pb.x)))
      priorGhost.setAttribute("y", String(r1(pb.y)))
      priorGhost.setAttribute("width", String(r1(pb.w)))
      priorGhost.setAttribute("height", String(r1(pb.h)))
      priorGhost.setAttribute("rx", String(pr))
      priorGhost.setAttribute("ry", String(pr))

      arrowGroup.style.display = ""
      arrowGroup.removeAttribute("hidden")
      arrowCasing.setAttribute("d", connector.d)
      arrowLine.setAttribute("d", connector.d)
      arrowHeadCasing.setAttribute("d", connector.head)
      arrowHead.setAttribute("d", connector.head)
      arrowOrigin.setAttribute("cx", String(connector.origin.x))
      arrowOrigin.setAttribute("cy", String(connector.origin.y))

      const p = Math.min(1, Math.max(0, arrowProgress))
      priorGhost.style.opacity = String(r1(Math.min(1, p * 2.5)))

      const len = measureLength(connector.d)
      const dash = `${r1(len)} ${r1(len + 4)}`
      const offset = r1(len * (1 - p))
      arrowCasing.style.strokeDasharray = dash
      arrowCasing.style.strokeDashoffset = String(offset)
      arrowLine.style.strokeDasharray = dash
      arrowLine.style.strokeDashoffset = String(offset)

      arrowOrigin.style.opacity = String(r1(Math.min(1, p * 4)))
      const headOpacity = p >= 0.72 ? r1((p - 0.72) / 0.28) : 0
      arrowHeadCasing.style.opacity = String(headOpacity)
      arrowHead.style.opacity = String(headOpacity)
    },

    reset() {
      lastPathD = ""
      cachedLength = 0
      hidePriorAndArrow()
    },

    ringElement() {
      return ringStroke
    },

    accentElement() {
      return arrowLine
    },

    fadeTargets() {
      return [svg]
    },
  }
}
