/**
 * TelemetryDeck: Yukon-inspired first-sight entrance choreography for card
 * grids across Techtree, Keyfleet, and Autolaunch.
 *
 * - Non-uniform staggered card arrival (up to 12 cards, compositor transform +
 *   opacity only, never blocks interaction or hides SSR markup).
 * - Inline SVG sparkline draw-in (`[data-telemetry-line]` with pathLength="1"),
 *   area wash fade, and leading endpoint dot settle.
 * - GPU `scaleX` sweep for horizontal comparison/progress tracks
 *   (`[data-telemetry-bar]`).
 * - Smooth `tabular-nums` count-up on real numeric figures
 *   (`[data-telemetry-count]`), restoring the exact server string on finish,
 *   LiveView `beforeUpdate`, or `destroyed`.
 * - Strictly respects `prefers-reduced-motion: reduce` / `[data-motion="reduced"]`.
 */
import type {Hook} from "../../hook_composition"
import {BASE, SLOW, still} from "./shared"

const MAX_CARDS = 12
const EASE_OUT_CSS = "cubic-bezier(0.23, 1, 0.32, 1)"

// Non-uniform easing-down stagger rhythm (ms) so rows feel crisp, never mechanical
const staggerDelay = (index: number): number => Math.round(index * 42 - Math.min(index, 6) * 2.5)

type CountSpec = {
  el: HTMLElement
  exact: string
  prefix: string
  target: number
  decimals: number
  grouped: boolean
  suffix: string
}

// Parse a single leading/embedded numeric value while keeping exact prefix/suffix
// (e.g. "70.5%", "+523.05%", "40 of 64", "16,126", "4.28% APY · Aave V3").
function parseCount(el: HTMLElement): CountSpec | null {
  if (el.children.length > 0) return null
  const exact = el.textContent ?? ""
  const match = exact.match(/^([^\d\-+]*)([-+]?\d[\d,]*(?:\.\d+)?)(.*)$/)
  if (!match) return null

  const [, prefix, rawNum, suffix] = match
  const cleaned = rawNum.replace(/,/g, "")
  const target = Number(cleaned)
  if (!Number.isFinite(target) || target === 0) return null

  const dotIdx = cleaned.indexOf(".")
  const decimals = dotIdx >= 0 ? cleaned.length - dotIdx - 1 : 0
  const grouped = rawNum.includes(",")

  return {el, exact, prefix, target, decimals, grouped, suffix}
}

function formatValue(val: number, spec: CountSpec): string {
  const fixed = spec.decimals > 0 ? val.toFixed(spec.decimals) : String(Math.round(val))
  let body = fixed
  if (spec.grouped) {
    const [intPart, decPart] = fixed.split(".")
    const withCommas = intPart.replace(/\B(?=(\d{3})+(?!\d))/g, ",")
    body = decPart !== undefined ? `${withCommas}.${decPart}` : withCommas
  }
  if (spec.target > 0 && spec.exact.slice(spec.prefix.length).startsWith("+") && !body.startsWith("+")) {
    body = `+${body}`
  }
  return `${spec.prefix}${body}${spec.suffix}`
}

type DeckController = {
  cleanup: () => void
  restoreCounts: () => void
}

export function attachTelemetryDeck(root: HTMLElement): DeckController {
  const animations: Animation[] = []
  const activeCounts: CountSpec[] = []
  let rafId = 0
  let played = false
  let observer: IntersectionObserver | null = null

  const restoreCounts = () => {
    if (rafId) {
      cancelAnimationFrame(rafId)
      rafId = 0
    }
    for (const spec of activeCounts) {
      if (spec.el.isConnected && spec.el.dataset.telemetryCounting === "true") {
        spec.el.textContent = spec.exact
        delete spec.el.dataset.telemetryCounting
      }
    }
    activeCounts.length = 0
  }

  const cancelAll = () => {
    restoreCounts()
    for (const anim of animations) {
      try {
        anim.cancel()
      } catch {
        // Ignore already finished WAAPI handles
      }
    }
    animations.length = 0
  }

  const run = () => {
    if (played || still(root)) return
    played = true

    const explicitCards = [...root.querySelectorAll<HTMLElement>("[data-tcard]")]
    const cards = (explicitCards.length > 0 ? explicitCards : [...root.children].filter((c): c is HTMLElement => c instanceof HTMLElement)).slice(
      0,
      MAX_CARDS,
    )

    cards.forEach((card, index) => {
      const delay = staggerDelay(index)
      if (typeof card.animate === "function") {
        const anim = card.animate(
          [
            {opacity: 0.01, transform: "translateY(10px) scale(0.988)"},
            {opacity: 1, transform: "translateY(0) scale(1)"},
          ],
          {duration: SLOW, delay, easing: EASE_OUT_CSS, fill: "backwards"},
        )
        animations.push(anim)
      }
    })

    // Draw SVG sparklines left-to-right
    const lines = [...root.querySelectorAll<SVGGeometryElement>("[data-telemetry-line]")]
    lines.forEach((line, index) => {
      const delay = staggerDelay(Math.min(index, MAX_CARDS - 1)) + 80
      line.style.strokeDasharray = "1"
      if (typeof line.animate === "function") {
        const anim = line.animate(
          [{strokeDashoffset: 1}, {strokeDashoffset: 0}],
          {duration: 620, delay, easing: EASE_OUT_CSS, fill: "backwards"},
        )
        anim.onfinish = () => {
          line.style.removeProperty("stroke-dasharray")
        }
        animations.push(anim)
      }
    })

    // Softly reveal sparkline area wash and leading dot
    root.querySelectorAll<SVGElement>("[data-telemetry-area]").forEach((area, index) => {
      if (typeof area.animate !== "function") return
      const delay = staggerDelay(Math.min(index, MAX_CARDS - 1)) + 160
      animations.push(
        area.animate([{opacity: 0}, {opacity: 1}], {
          duration: 460,
          delay,
          easing: EASE_OUT_CSS,
          fill: "backwards",
        }),
      )
    })

    root.querySelectorAll<SVGElement>("[data-telemetry-dot]").forEach((dot, index) => {
      if (typeof dot.animate !== "function") return
      const delay = staggerDelay(Math.min(index, MAX_CARDS - 1)) + 520
      animations.push(
        dot.animate(
          [
            {opacity: 0, transform: "scale(0.55)"},
            {opacity: 1, transform: "scale(1)"},
          ],
          {duration: BASE, delay, easing: EASE_OUT_CSS, fill: "backwards"},
        ),
      )
    })

    // Sweep horizontal comparison / progress bars with GPU scaleX
    root.querySelectorAll<HTMLElement>("[data-telemetry-bar]").forEach((bar, index) => {
      if (typeof bar.animate !== "function") return
      const delay = staggerDelay(Math.min(Math.floor(index / 2), MAX_CARDS - 1)) + (index % 3) * 45 + 60
      animations.push(
        bar.animate([{transform: "scaleX(0)"}, {transform: "scaleX(1)"}], {
          duration: 540,
          delay,
          easing: EASE_OUT_CSS,
          fill: "backwards",
        }),
      )
    })

    // Roll tabular-nums figures cleanly from baseline to server truth
    const countEls = [...root.querySelectorAll<HTMLElement>("[data-telemetry-count]")]
    for (const el of countEls) {
      const spec = parseCount(el)
      if (spec) {
        el.dataset.telemetryCounting = "true"
        activeCounts.push(spec)
      }
    }

    if (activeCounts.length > 0) {
      const start = performance.now() + 60
      const duration = 580

      const step = (now: number) => {
        const elapsed = now - start
        if (elapsed < 0) {
          rafId = requestAnimationFrame(step)
          return
        }
        const t = Math.min(1, elapsed / duration)
        // Smooth easeOutQuart curve matching cubic-bezier(0.23, 1, 0.32, 1)
        const eased = 1 - Math.pow(1 - t, 4)

        for (const spec of activeCounts) {
          if (!spec.el.isConnected) continue
          if (t >= 1) {
            spec.el.textContent = spec.exact
            delete spec.el.dataset.telemetryCounting
          } else {
            // Start around 22% of target so large counts feel alive without starting at sterile 0
            const current = spec.target * (0.22 + 0.78 * eased)
            spec.el.textContent = formatValue(current, spec)
          }
        }

        if (t < 1) {
          rafId = requestAnimationFrame(step)
        } else {
          rafId = 0
          activeCounts.length = 0
        }
      }

      rafId = requestAnimationFrame(step)
    }
  }

  const onFocusIn = () => {
    observer?.disconnect()
    observer = null
  }

  root.addEventListener("focusin", onFocusIn, {once: true})

  if (typeof IntersectionObserver !== "undefined") {
    observer = new IntersectionObserver(
      entries => {
        if (entries.some(entry => entry.isIntersecting)) {
          observer?.disconnect()
          observer = null
          run()
        }
      },
      {threshold: 0.08, rootMargin: "0px 0px -24px 0px"},
    )
    observer.observe(root)
  } else {
    run()
  }

  return {
    restoreCounts,
    cleanup: () => {
      observer?.disconnect()
      observer = null
      root.removeEventListener("focusin", onFocusIn)
      cancelAll()
    },
  }
}

type TelemetryDeckHook = {
  el: HTMLElement
  deck?: DeckController
}

export const TelemetryDeck: Hook = {
  mounted(this: TelemetryDeckHook) {
    this.deck = attachTelemetryDeck(this.el)
  },

  beforeUpdate(this: TelemetryDeckHook) {
    // Always restore exact server strings before LiveView diffs the DOM
    this.deck?.restoreCounts()
  },

  destroyed(this: TelemetryDeckHook) {
    this.deck?.cleanup()
  },
}
