/**
 * Where the guided tour's pieces go on the screen (hooks/tour.ts): the hole in
 * the dimming round the part a step points at, the SVG cutout & ring at the
 * hole's edge, and the card beside it. Everything is in CSS pixels from the
 * screen's top left.
 */

export type Box = {x: number; y: number; w: number; h: number}
export type Size = {w: number; h: number}
export type Spot = {x: number; y: number}

/** Default room left between a large panel and its ring. */
export const ROOM = 6
/** Tighter room for compact buttons/tabs so neighboring controls are never overlapped. */
export const ROOM_COMPACT = 4
/** How thick the ring is (--tour-edge in components/tour.css). */
export const EDGE = 2
/** How round a part with square corners (headings, list items) is taken to be. */
const ROUND = 8
/** The least space between the card and the screen's edge. */
const MARGIN = 16
/** The space between the ring and the card. */
const GAP = 14

/** A box made `by` larger on every side. */
export const grow = (box: Box, by: number): Box => ({
  x: box.x - by,
  y: box.y - by,
  w: box.w + 2 * by,
  h: box.h + 2 * by,
})

/** Adaptive breathing room: compact buttons/tabs stay crisp without clipping siblings. */
export const padFor = (box: Box): number => (box.h <= 48 || box.w <= 150 ? ROOM_COMPACT : ROOM)

/** The hole round a part, padded cleanly and inset from viewport edges so the ring never clips. */
export function holeAround(part: Box, view?: Size): Box {
  const pad = padFor(part)
  const raw = grow(part, pad)
  if (!view) return raw
  const inset = EDGE + 2
  const x = clamp(raw.x, inset, Math.max(inset, view.w - inset))
  const y = clamp(raw.y, inset, Math.max(inset, view.h - inset))
  const right = clamp(raw.x + raw.w, x, Math.max(x, view.w - inset))
  const bottom = clamp(raw.y + raw.h, y, Math.max(y, view.h - inset))
  return {x, y, w: right - x, h: bottom - y}
}

/** No hole at all: a point in the middle of the screen, so the dimming covers it whole. */
export const noHole = (view: Size): Box => ({x: view.w / 2, y: view.h / 2, w: 0, h: 0})

/** Part of the way from one box to another; `t` runs from 0 to 1. */
export const mixBox = (from: Box, to: Box, t: number): Box => ({
  x: from.x + (to.x - from.x) * t,
  y: from.y + (to.y - from.y) * t,
  w: from.w + (to.w - from.w) * t,
  h: from.h + (to.h - from.h) * t,
})

export const mixSpot = (from: Spot, to: Spot, t: number): Spot => ({
  x: from.x + (to.x - from.x) * t,
  y: from.y + (to.y - from.y) * t,
})

/**
 * A part's visual bounding box in viewport CSS pixels:
 * - Headings ring their rendered text range (with small breathing room for serif overhangs).
 * - Outside-marker list items (`<li>` inside `<ol>`/`<ul>`) expand inline-start so "1.", "4.",
 *   etc. sit cleanly inside the spotlight instead of being sliced by the ring's left edge.
 */
export function elementBox(part: Element): Box {
  let rect = part.getBoundingClientRect()
  if (/^H[1-6]$/.test(part.tagName)) {
    const words = document.createRange()
    words.selectNodeContents(part)
    const textRect = words.getBoundingClientRect()
    if (textRect.width > 0 && textRect.height > 0) {
      return {x: textRect.left - 2, y: textRect.top, w: textRect.width + 4, h: textRect.height}
    }
  }
  if (part.tagName === "LI") {
    const style = getComputedStyle(part)
    if (style.listStyleType !== "none" && style.listStylePosition === "outside") {
      const parentPad = part.parentElement ? parseFloat(getComputedStyle(part.parentElement).paddingLeft) || 0 : 0
      const marker = clamp(Math.round(parentPad || 22), 18, 28)
      return {x: rect.left - marker, y: rect.top, w: rect.width + marker, h: rect.height}
    }
  }
  return {x: rect.left, y: rect.top, w: rect.width, h: rect.height}
}

/**
 * How round the hole's corners are, in whole pixels, concentric with `part`:
 * outerRadius = innerRadius + pad, never exceeding half the hole's shorter side.
 */
export function holeRadius(part: Element, hole: Box): number {
  const pad = padFor({x: hole.x, y: hole.y, w: Math.max(0, hole.w - 2 * ROOM_COMPACT), h: Math.max(0, hole.h - 2 * ROOM_COMPACT)})
  const [across] = getComputedStyle(part).borderTopLeftRadius.split(" ")
  const corner = across.endsWith("%") ? (parseFloat(across) / 100) * part.getBoundingClientRect().width : parseFloat(across)
  const base = Number.isFinite(corner) && corner > 0 ? Math.round(corner) : ROUND
  return Math.max(0, Math.min(base + pad, Math.floor(Math.min(hole.w, hole.h) / 2)))
}

/**
 * Seamless SVG `evenodd` path for the dimming scrim: covers the entire viewport
 * minus a mathematically exact rounded-rectangle cutout at `hole`.
 */
export function cutoutPath(hole: Box, view: Size, radius: number): string {
  const vw = Math.max(0, Math.round(view.w))
  const vh = Math.max(0, Math.round(view.h))
  const outer = `M 0 0 H ${vw} V ${vh} H 0 Z`
  if (hole.w < 1 || hole.h < 1) return outer

  const x = Math.round(hole.x * 2) / 2
  const y = Math.round(hole.y * 2) / 2
  const w = Math.max(0, Math.round(hole.w * 2) / 2)
  const h = Math.max(0, Math.round(hole.h * 2) / 2)
  const r = Math.max(0, Math.min(radius, w / 2, h / 2))

  if (r < 0.5) {
    return `${outer} M ${x} ${y} H ${x + w} V ${y + h} H ${x} Z`
  }

  return [
    outer,
    `M ${x + r} ${y}`,
    `H ${x + w - r}`,
    `A ${r} ${r} 0 0 1 ${x + w} ${y + r}`,
    `V ${y + h - r}`,
    `A ${r} ${r} 0 0 1 ${x + w - r} ${y + h}`,
    `H ${x + r}`,
    `A ${r} ${r} 0 0 1 ${x} ${y + h - r}`,
    `V ${y + r}`,
    `A ${r} ${r} 0 0 1 ${x + r} ${y}`,
    "Z",
  ].join(" ")
}

/**
 * Bottom edge (in viewport px) of any sticky/fixed top navigation bar, or 0
 * when nothing pins over the top of the viewport.
 */
export function stickyTopClearance(view: Size): number {
  const candidates = document.querySelectorAll<HTMLElement>(
    "#app-shell header, .site-bar, .app-topbar, header.site-nav, header.top-bar, header",
  )
  let clearance = 0
  for (const el of candidates) {
    const r = el.getBoundingClientRect()
    if (r.height <= 24 || r.height >= 120 || r.top > 6 || r.width < view.w * 0.5) continue
    const pos = getComputedStyle(el).position
    if (pos === "sticky" || pos === "fixed" || el.matches("#app-shell header, .site-bar, .app-topbar")) {
      clearance = Math.max(clearance, Math.round(r.bottom))
    }
  }
  return clearance
}

/**
 * Desktop safe content bounds so tour cards stay inside the main content column
 * rather than being pushed over the left navigation sidebar or sticky header.
 */
export function contentBounds(view: Size): Box {
  const full: Box = {x: MARGIN, y: MARGIN, w: Math.max(0, view.w - 2 * MARGIN), h: Math.max(0, view.h - 2 * MARGIN)}
  if (view.w < 960) return full

  let left = MARGIN
  const main = document.querySelector<HTMLElement>("#app-shell main, main")
  if (main) {
    const r = main.getBoundingClientRect()
    if (r.width >= 360 && r.left > MARGIN && r.left < view.w * 0.4) {
      left = Math.max(MARGIN, Math.round(r.left) + 8)
    }
  }
  const topClear = stickyTopClearance(view)
  const top = topClear > 0 ? Math.max(MARGIN, topClear + 8) : MARGIN
  return {
    x: left,
    y: top,
    w: Math.max(280, view.w - left - MARGIN),
    h: Math.max(200, view.h - top - MARGIN),
  }
}

export const overlaps = (a: Box, b: Box) =>
  a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h

const insideBox = (spot: Spot, card: Size, bounds: Box) =>
  spot.x >= bounds.x &&
  spot.y >= bounds.y &&
  spot.x + card.w <= bounds.x + bounds.w &&
  spot.y + card.h <= bounds.y + bounds.h

const clamp = (value: number, low: number, high: number) => Math.min(Math.max(value, low), Math.max(low, high))

/**
 * Where the card goes: beside the hole inside the content bounds on desktop
 * (keeping clear of the ring, sidebar, and important controls), or docked along
 * the screen's foot/head on a phone (`docked`).
 */
export function cardSpot(
  hole: Box | undefined,
  card: Size,
  view: Size,
  docked: boolean,
  clear: Box[] = [],
  bounds?: Box,
): Spot {
  const ring = hole && {x: hole.x - EDGE, y: hole.y - EDGE, w: hole.w + 2 * EDGE, h: hole.h + 2 * EDGE}
  const full: Box = {x: MARGIN, y: MARGIN, w: Math.max(0, view.w - 2 * MARGIN), h: Math.max(0, view.h - 2 * MARGIN)}
  const safe = !docked && bounds ? bounds : full
  const foot = {x: MARGIN, y: view.h - card.h - MARGIN}
  const head = {x: MARGIN, y: MARGIN}
  const middle = safe.x + (safe.w - card.w) / 2

  if (docked) return choose(ring ? [foot, head] : [foot], card, full, full, ring, clear)
  if (!ring) {
    return choose(
      [
        {x: middle, y: safe.y + (safe.h - card.h) / 2},
        {x: middle, y: foot.y},
      ],
      card,
      safe,
      full,
      ring,
      clear,
    )
  }

  const maxX = safe.x + safe.w - card.w
  const maxY = safe.y + safe.h - card.h
  const alongXLeft = clamp(ring.x, safe.x, maxX)
  const alongXRight = clamp(ring.x + ring.w - card.w, safe.x, maxX)
  const alongXCenter = clamp(ring.x + (ring.w - card.w) / 2, safe.x, maxX)
  const alongYTop = clamp(ring.y, safe.y, maxY)
  const alongYCenter = clamp(ring.y + (ring.h - card.h) / 2, safe.y, maxY)
  const alongYBottom = clamp(ring.y + ring.h - card.h, safe.y, maxY)

  // Extra smart nudges when a protected control (e.g., Buy Key) sits just beside/below the ring.
  const rightX = ring.x + ring.w + GAP
  const nudgedRight: Spot[] = []
  const rightBox: Box = {x: rightX, y: alongYTop, w: card.w, h: card.h}
  for (const obstacle of clear) {
    if (overlaps(rightBox, obstacle)) {
      nudgedRight.push(
        {x: clamp(obstacle.x + obstacle.w + GAP, safe.x, maxX), y: alongYTop},
        {x: rightX, y: clamp(obstacle.y - GAP - card.h, safe.y, maxY)},
      )
    }
  }

  const belowY = ring.y + ring.h + GAP
  const aboveY = ring.y - GAP - card.h
  const leftX = ring.x - GAP - card.w

  const corner = (right: boolean, bottom: boolean): Spot => ({
    x: right ? maxX : safe.x,
    y: bottom ? maxY : safe.y,
  })

  const spots: Spot[] = [
    // Below the ring (left-aligned, centered, right-aligned)
    {x: alongXLeft, y: belowY},
    {x: alongXCenter, y: belowY},
    {x: alongXRight, y: belowY},
    // Right of the ring (top-aligned, centered, bottom-aligned, or nudged past obstacle)
    {x: rightX, y: alongYTop},
    {x: rightX, y: alongYCenter},
    ...nudgedRight,
    {x: rightX, y: alongYBottom},
    // Above the ring (left-aligned, centered, right-aligned)
    {x: alongXLeft, y: aboveY},
    {x: alongXCenter, y: aboveY},
    {x: alongXRight, y: aboveY},
    // Left of the ring (only chosen inside `safe` first, so it avoids the sidebar)
    {x: leftX, y: alongYTop},
    {x: leftX, y: alongYCenter},
    {x: leftX, y: alongYBottom},
    // Safe content corners
    corner(true, true),
    corner(true, false),
    corner(false, true),
    corner(false, false),
  ]

  return choose(spots, card, safe, full, ring, clear)
}

/** Whether a card docked along the screen's foot would lie over the hole's ring. */
export const underFoot = (hole: Box, card: Size, view: Size) => hole.y + hole.h + EDGE > view.h - card.h - MARGIN

function choose(
  spots: Spot[],
  card: Size,
  safe: Box,
  full: Box,
  ring: Box | undefined,
  clear: Box[],
): Spot {
  const box = (spot: Spot): Box => ({x: spot.x, y: spot.y, w: card.w, h: card.h})
  const clearOfRing = (spot: Spot) => !(ring && overlaps(box(spot), ring))
  const clearOfControls = (spot: Spot) => !clear.some(control => overlaps(box(spot), control))

  // Prefer staying inside `safe` (clear of sidebar & top bar) before falling back to full viewport.
  return (
    spots.find(spot => insideBox(spot, card, safe) && clearOfRing(spot) && clearOfControls(spot)) ??
    spots.find(spot => insideBox(spot, card, full) && clearOfRing(spot) && clearOfControls(spot)) ??
    spots.find(spot => insideBox(spot, card, safe) && clearOfControls(spot)) ??
    spots.find(spot => insideBox(spot, card, full) && clearOfControls(spot)) ??
    spots.find(spot => insideBox(spot, card, safe) && clearOfRing(spot)) ??
    spots.find(spot => insideBox(spot, card, full) && clearOfRing(spot)) ??
    spots[0]
  )
}
