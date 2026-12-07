/**
 * Long, sweeping cubic-Bezier connector arrows linking a Tour step's prior
 * button or highlighted state to the current step's spotlight ring.
 *
 * Inspired by editorial in-app walkthrough arrows: every hop gets a generous,
 * organic curve that routes cleanly around the Tour tooltip card and stays
 * inside the viewport, with an exact tangent-aligned arrowhead and origin dot.
 */
import {EDGE, grow, overlaps, type Box, type Size, type Spot} from "./place"

export type Connector = {
  /** Cubic Bezier path string from prior button to current spotlight edge. */
  d: string
  /** Crisp arrowhead chevron path aligned to the curve's exact arrival tangent. */
  head: string
  /** Start anchor point resting on the prior button's edge. */
  origin: Spot
  /** Prior button frame (for a quiet dashed origin halo). */
  prior: Box
}

type Side = "top" | "bottom" | "left" | "right"
type Curve = {sx: number; sy: number; c1x: number; c1y: number; c2x: number; c2y: number; ex: number; ey: number}

const VIEW_PAD = 18
const EXIT_GAP = 4
const ENTRY_GAP = EDGE + 7
const ARROW_LEN = 11
const ARROW_SPREAD = 0.46 // ~26.4 deg half-angle

const clamp = (v: number, lo: number, hi: number) => Math.min(Math.max(v, lo), Math.max(lo, hi))

function anchor(box: Box, side: Side, gap: number, bias = 0.5): Spot {
  const t = clamp(bias, 0.22, 0.78)
  switch (side) {
    case "top":
      return {x: box.x + box.w * t, y: box.y - gap}
    case "bottom":
      return {x: box.x + box.w * t, y: box.y + box.h + gap}
    case "left":
      return {x: box.x - gap, y: box.y + box.h * t}
    case "right":
      return {x: box.x + box.w + gap, y: box.y + box.h * t}
  }
}

function normal(side: Side): Spot {
  switch (side) {
    case "top":
      return {x: 0, y: -1}
    case "bottom":
      return {x: 0, y: 1}
    case "left":
      return {x: -1, y: 0}
    case "right":
      return {x: 1, y: 0}
  }
}

function evalCubic(c: Curve, t: number): Spot {
  const u = 1 - t
  const u2 = u * u
  const t2 = t * t
  return {
    x: u2 * u * c.sx + 3 * u2 * t * c.c1x + 3 * u * t2 * c.c2x + t2 * t * c.ex,
    y: u2 * u * c.sy + 3 * u2 * t * c.c1y + 3 * u * t2 * c.c2y + t2 * t * c.ey,
  }
}

function inside(p: Spot, box: Box): boolean {
  return p.x >= box.x && p.x <= box.x + box.w && p.y >= box.y && p.y <= box.y + box.h
}

function buildCurve(
  from: Box,
  to: Box,
  fromSide: Side,
  toSide: Side,
  sweep: number,
  perpendicularBias = 0,
  fromBias = 0.5,
  toBias = 0.5,
): Curve {
  const s = anchor(from, fromSide, EXIT_GAP, fromBias)
  const e = anchor(to, toSide, ENTRY_GAP, toBias)
  const n1 = normal(fromSide)
  const n2 = normal(toSide)
  const dx = e.x - s.x
  const dy = e.y - s.y
  const dist = Math.hypot(dx, dy) || 1
  const px = -dy / dist
  const py = dx / dist

  return {
    sx: s.x,
    sy: s.y,
    c1x: s.x + n1.x * sweep + px * perpendicularBias,
    c1y: s.y + n1.y * sweep + py * perpendicularBias,
    c2x: e.x + n2.x * sweep + px * perpendicularBias,
    c2y: e.y + n2.y * sweep + py * perpendicularBias,
    ex: e.x,
    ey: e.y,
  }
}

function scoreCurve(
  c: Curve,
  from: Box,
  to: Box,
  card: Box | undefined,
  view: Size,
  topClear: number,
): number {
  let penalty = 0
  const minY = Math.max(VIEW_PAD, topClear)
  const cardPad = card ? grow(card, 10) : undefined
  const fromInner = grow(from, -2)
  const toInner = grow(to, -2)

  // Check endpoints (0, 12) and interior samples for viewport, sticky-bar, card, and box clearance.
  for (let i = 0; i <= 12; i++) {
    const p = evalCubic(c, i / 12)
    if (p.x < VIEW_PAD) penalty += (VIEW_PAD - p.x) * 45 + 600
    if (p.x > view.w - VIEW_PAD) penalty += (p.x - (view.w - VIEW_PAD)) * 45 + 600
    if (p.y < minY) penalty += (minY - p.y) * 45 + 600
    if (p.y > view.h - VIEW_PAD) penalty += (p.y - (view.h - VIEW_PAD)) * 45 + 600
    if (i >= 1 && i <= 11) {
      if (cardPad && inside(p, cardPad)) penalty += 520
      if (inside(p, fromInner)) penalty += 320
      if (inside(p, toInner)) penalty += 320
    }
  }

  // Reward generous, graceful curvature while rejecting sharp kinks or self-intersecting loops.
  const chord = Math.hypot(c.ex - c.sx, c.ey - c.sy)
  let arcLen = 0
  let prev: Spot = {x: c.sx, y: c.sy}
  let prevVx = 0
  let prevVy = 0
  for (let i = 1; i <= 12; i++) {
    const p = evalCubic(c, i / 12)
    const vx = p.x - prev.x
    const vy = p.y - prev.y
    const seg = Math.hypot(vx, vy)
    arcLen += seg
    if (i > 1 && seg > 0.5) {
      const prevLen = Math.hypot(prevVx, prevVy)
      if (prevLen > 0.5) {
        const cos = (vx * prevVx + vy * prevVy) / (seg * prevLen)
        if (cos < 0.25) penalty += (0.25 - cos) * 1100
      }
    }
    prevVx = vx
    prevVy = vy
    prev = p
  }
  const ratio = arcLen / Math.max(chord, 1)
  if (ratio < 1.05) penalty += 140
  if (ratio > 2.5) penalty += (ratio - 2.5) * 260

  return penalty + arcLen * 0.04
}

function arrowHead(c: Curve): string {
  let tx = c.ex - c.c2x
  let ty = c.ey - c.c2y
  if (Math.hypot(tx, ty) < 0.5) {
    tx = c.ex - c.c1x
    ty = c.ey - c.c1y
  }
  if (Math.hypot(tx, ty) < 0.5) {
    tx = c.ex - c.sx
    ty = c.ey - c.sy
  }
  const angle = Math.atan2(ty, tx)
  const w1x = c.ex - ARROW_LEN * Math.cos(angle - ARROW_SPREAD)
  const w1y = c.ey - ARROW_LEN * Math.sin(angle - ARROW_SPREAD)
  const w2x = c.ex - ARROW_LEN * Math.cos(angle + ARROW_SPREAD)
  const w2y = c.ey - ARROW_LEN * Math.sin(angle + ARROW_SPREAD)
  return `M ${r1(w1x)} ${r1(w1y)} L ${r1(c.ex)} ${r1(c.ey)} L ${r1(w2x)} ${r1(w2y)}`
}

const r1 = (n: number) => Math.round(n * 10) / 10

/**
 * Computes a long, sweeping curved connector arrow from `from` (prior step or
 * Tour start button) to `to` (current spotlight hole), routing around `card`
 * and keeping below any sticky top bar (`topClear`).
 */
export function connectorBetween(
  from: Box,
  to: Box,
  card: Box | undefined,
  view: Size,
  topClear = VIEW_PAD,
): Connector | null {
  if (from.w < 2 || from.h < 2 || to.w < 2 || to.h < 2) return null

  // Hide if the prior element is outside the visible viewport or behind a sticky top bar.
  const screen: Box = {x: -24, y: Math.max(0, topClear - 14), w: view.w + 48, h: view.h + 24}
  if (!overlaps(from, screen) || !overlaps(to, screen)) return null
  if (from.y < topClear - 14) return null

  const fx = from.x + from.w / 2
  const fy = from.y + from.h / 2
  const tx = to.x + to.w / 2
  const ty = to.y + to.h / 2
  const dx = tx - fx
  const dy = ty - fy
  const dist = Math.hypot(dx, dy)
  if (dist < 18) return null

  const sameRow = Math.abs(dy) < Math.max(from.h, to.h) * 0.85
  const sameCol = Math.abs(dx) < Math.max(from.w, to.w) * 0.6
  const candidates: Curve[] = []

  if (sameRow) {
    // Adjacent horizontal controls (tabs, command cards, toolbar buttons):
    // draw a crisp, sweeping rainbow arch above or below instead of a stubby gap line.
    const arch = clamp(dist * 0.44, 58, 145)
    candidates.push(
      buildCurve(from, to, "top", "top", arch),
      buildCurve(from, to, "bottom", "bottom", arch),
    )
    if (dist > 190) {
      const sideFrom: Side = dx >= 0 ? "right" : "left"
      const sideTo: Side = dx >= 0 ? "left" : "right"
      const sweep = clamp(dist * 0.3, 56, 130)
      candidates.push(
        buildCurve(from, to, sideFrom, sideTo, sweep, -arch * 0.65),
        buildCurve(from, to, sideFrom, sideTo, sweep, arch * 0.65),
      )
    }
  } else if (sameCol) {
    // Vertically stacked items: prefer a generous sweeping C-arc along the open side.
    // Only route vertically between inner edges when there is ample gap (never kink a tight gap),
    // and offer staggered horizontal S-sweeps for full-width stacked bars.
    const vertGap = dy >= 0 ? to.y - (from.y + from.h) : from.y - (to.y + to.h)
    const vertFrom: Side = dy >= 0 ? "bottom" : "top"
    const vertTo: Side = dy >= 0 ? "top" : "bottom"
    const bow = clamp(dist * 0.38, 64, 155)
    candidates.push(
      buildCurve(from, to, "right", "right", bow),
      buildCurve(from, to, "left", "left", bow),
    )
    if (vertGap >= 88) {
      const vSweep = clamp(vertGap * 0.42, 36, 120)
      const vBow = clamp(dist * 0.22, 34, 90)
      candidates.push(
        buildCurve(from, to, vertFrom, vertTo, vSweep, vBow),
        buildCurve(from, to, vertFrom, vertTo, vSweep, -vBow),
      )
    } else if (vertGap >= 14) {
      // Staggered-anchor S-sweep across tight full-width vertical gaps (zero self-looping).
      const vSweep = clamp(vertGap * 0.45, 10, 32)
      candidates.push(
        buildCurve(from, to, vertFrom, vertTo, vSweep, 0, 0.28, 0.54),
        buildCurve(from, to, vertFrom, vertTo, vSweep, 0, 0.72, 0.46),
        buildCurve(from, to, vertFrom, vertTo, vSweep, 0, 0.22, 0.38),
      )
    }
  } else {
    // Diagonal / cross-screen leaps (Tour button -> Step 1, Tabs -> Sign in -> Buy Key, etc.):
    // generate sweeping editorial arcs combining natural exit/entry sides with generous bow.
    const sweep = clamp(dist * 0.32, 64, 175)
    const bow = clamp(dist * 0.16, 28, 95)
    const horizFrom: Side = dx >= 0 ? "right" : "left"
    const horizTo: Side = dx >= 0 ? "left" : "right"
    const vertFrom: Side = dy >= 0 ? "bottom" : "top"
    const vertTo: Side = dy >= 0 ? "top" : "bottom"

    candidates.push(
      buildCurve(from, to, vertFrom, horizTo, sweep),
      buildCurve(from, to, horizFrom, vertTo, sweep),
      buildCurve(from, to, vertFrom, vertTo, sweep, bow),
      buildCurve(from, to, vertFrom, vertTo, sweep, -bow),
      buildCurve(from, to, horizFrom, horizTo, sweep, bow),
      buildCurve(from, to, horizFrom, horizTo, sweep, -bow),
      buildCurve(from, to, "top", "top", clamp(dist * 0.34, 68, 155)),
      buildCurve(from, to, "bottom", "bottom", clamp(dist * 0.34, 68, 155)),
    )
  }

  let best = candidates[0]
  if (!best) return null
  let bestScore = Infinity
  for (const candidate of candidates) {
    const score = scoreCurve(candidate, from, to, card, view, topClear)
    if (score < bestScore) {
      bestScore = score
      best = candidate
    }
  }

  return {
    d: `M ${r1(best.sx)} ${r1(best.sy)} C ${r1(best.c1x)} ${r1(best.c1y)}, ${r1(best.c2x)} ${r1(best.c2y)}, ${r1(best.ex)} ${r1(best.ey)}`,
    head: arrowHead(best),
    origin: {x: r1(best.sx), y: r1(best.sy)},
    prior: from,
  }
}
