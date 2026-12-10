/**
 * Restrained Anime.js 5.0.0 motion hooks for the SIWA Console:
 *
 * - `SiwaSegment`: gliding pill indicator behind segmented choices
 *   (`30 days | 90 days`, `Start free on localhost | Production https:// site`),
 *   inspired by Halo's `08 Glow Segment`. Pointer clicks spring cleanly;
 *   keyboard and reduced-motion users get an immediate snap.
 * - `SiwaRefreshList`: subtle arrival wave for newly fetched rows in the Live
 *   Request Inspector and Site Agent Roster after Refresh. Never hides SSR rows
 *   on initial load, caps stagger at 8 rows (≤ 160ms total), and cleans inline
 *   styles cleanly via the motion kit's `play()`.
 * - `SiwaReveal`: crisp 150ms reveal for dynamically expanded panels
 *   (`roster_detail`, one-time key reveal) when mounted after initial load.
 */
import {animate, createScope, spring, utils, type Scope} from "animejs"
import type {Hook} from "../hook_composition"
import {BASE, EASE_OUT, FAST, lastInputByPointer, play, still, watched} from "./motion/shared"

const SEGMENT_SPRING = spring({bounce: 0.14, duration: 260})
const MAX_REFRESH_ANIMATE = 8

type SegmentHook = {
  el: HTMLElement
  js(): {ignoreAttributes(el: HTMLElement, attrs: string[]): void}
  scope?: Scope
  activeKey?: string
}

export const SiwaSegment: Hook = {
  mounted(this: SegmentHook) {
    const root = this.el
    const indicator = root.querySelector<HTMLElement>("[data-segment-indicator]")
    if (!indicator) return

    this.js().ignoreAttributes(indicator, ["style"])
    this.js().ignoreAttributes(root, ["data-segment-ready"])
    this.activeKey = root.dataset.active

    const scope = createScope({root})
    this.scope = scope.add(() => {
      const activeItem = () =>
        root.querySelector<HTMLElement>('[data-segment-item][data-active="true"]')

      const measure = () => {
        const target = activeItem()
        if (!target) return null
        const baseW = Math.max(1, indicator.offsetWidth)
        const baseH = Math.max(1, indicator.offsetHeight)
        return {
          x: target.offsetLeft - indicator.offsetLeft,
          y: target.offsetTop - indicator.offsetTop,
          scaleX: target.offsetWidth / baseW,
          scaleY: target.offsetHeight / baseH,
        }
      }

      const snap = () => {
        const box = measure()
        if (!box) return
        utils.set(indicator, {
          x: box.x,
          y: box.y,
          scaleX: box.scaleX,
          scaleY: box.scaleY,
          opacity: 1,
        })
        root.dataset.segmentReady = "true"
      }

      const glide = () => {
        const box = measure()
        if (!box) return
        if (!lastInputByPointer() || still(root) || root.dataset.segmentReady !== "true") {
          snap()
          return
        }
        animate(indicator, {
          x: box.x,
          y: box.y,
          scaleX: box.scaleX,
          scaleY: box.scaleY,
          opacity: 1,
          ease: SEGMENT_SPRING,
        })
      }

      scope.add("snap", snap)
      scope.add("glide", glide)

      snap()
      const resize = new ResizeObserver(() => snap())
      resize.observe(root)
      return () => resize.disconnect()
    })
  },

  updated(this: SegmentHook) {
    const next = this.el.dataset.active
    if (next !== this.activeKey) {
      this.activeKey = next
      this.scope?.methods.glide()
    } else {
      this.scope?.methods.snap()
    }
  },

  destroyed(this: SegmentHook) {
    this.scope?.revert()
  },
}

type RefreshListHook = {
  el: HTMLElement
  scope?: Scope
  knownIds?: Set<string>
}

function childIds(root: HTMLElement): Set<string> {
  const ids = new Set<string>()
  for (const child of root.children) {
    if (child instanceof HTMLElement && child.id) ids.add(child.id)
  }
  return ids
}

export const SiwaRefreshList: Hook = {
  mounted(this: RefreshListHook) {
    this.knownIds = childIds(this.el)
    const scope = createScope({root: this.el})
    this.scope = scope.add(() => {
      scope.add("arrive", (rows: HTMLElement[]) => {
        rows.slice(0, MAX_REFRESH_ANIMATE).forEach((row, index) => {
          // Non-uniform shrinking stagger (0, 26, 48, 66, 80, 92, 102, 110ms)
          const delay = Math.round(index * 28 - Math.min(index, 6) * index * 1.4)
          play(row, {
            opacity: {from: 0},
            y: {from: 5},
            duration: BASE,
            delay: Math.max(0, delay),
            ease: EASE_OUT,
          })
        })
      })
    })
  },

  beforeUpdate(this: RefreshListHook) {
    this.knownIds = childIds(this.el)
  },

  updated(this: RefreshListHook) {
    const before = this.knownIds ?? new Set<string>()
    const arrivals: HTMLElement[] = []
    for (const child of this.el.children) {
      if (child instanceof HTMLElement && child.id && !before.has(child.id)) {
        arrivals.push(child)
      }
    }
    this.knownIds = childIds(this.el)
    if (arrivals.length > 0 && watched(this.el) && !still(this.el)) {
      this.scope?.methods.arrive(arrivals)
    }
  },

  destroyed(this: RefreshListHook) {
    this.scope?.revert()
  },
}

type RevealHook = {
  el: HTMLElement
  scope?: Scope
}

export const SiwaReveal: Hook = {
  mounted(this: RevealHook) {
    const scope = createScope({root: this.el})
    this.scope = scope.add(() => {
      if (watched(this.el) && !still(this.el)) {
        play(this.el, {
          opacity: {from: 0},
          y: {from: -4},
          duration: FAST + 30,
          ease: EASE_OUT,
        })
      }
    })
  },

  destroyed(this: RevealHook) {
    this.scope?.revert()
  },
}
