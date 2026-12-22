/**
 * Interactive Anime.js 5 choreography for the Docs homepage (`/docs`):
 * - Staggered hero editorial reveal (skipped when reduced motion is active).
 * - Interactive spectrum focus pills syncing with the `DocsHeroShader` WebGPU
 *   island and smoothly filtering/highlighting the page.
 * - Motion pause/resume toggle synced with `prefers-reduced-motion`.
 * - Snappy filter & search transitions for the 41-company Docs Ecosystem
 *   Gallery (pointer-animated via `cubicBezier(0.23, 1, 0.32, 1)`, instant on
 *   keyboard input, zero inline-style residue).
 */
import {
  animate,
  createScope,
  cubicBezier,
  stagger,
  utils,
  type Scope,
} from "animejs"

import {byPointer, still} from "../hooks/motion/shared"

const REVEAL_EASE = cubicBezier(0.23, 1, 0.32, 1)

export type DocsMotionController = {
  mount(): void
  destroy(): void
}

export function createDocsHeroMotion(root: HTMLElement): DocsMotionController {
  let scope: Scope | undefined
  let userPaused = false

  return {
    mount() {
      if (scope) return

      const nextScope = createScope({
        root,
        mediaQueries: {
          reduced: "(prefers-reduced-motion: reduce)",
        },
      })

      scope = nextScope.add(() => {
        const events = new AbortController()
        const listen = {signal: events.signal}

        const motionToggles = [...root.querySelectorAll<HTMLButtonElement>("[data-docs-motion-toggle]")]
        const modeButtons = [...root.querySelectorAll<HTMLButtonElement>("[data-docs-hero-mode]")]

        const defaultPaused = userPaused || Boolean(nextScope.matches.reduced) || still(root.parentElement ?? root)
        let motionPaused = defaultPaused

        const syncMotionState = (paused: boolean) => {
          motionPaused = paused
          if (paused) {
            root.dataset.motion = "reduced"
            root.dataset.docsMotionPaused = "true"
          } else {
            delete root.dataset.motion
            root.dataset.docsMotionPaused = "false"
          }

          for (const btn of motionToggles) {
            btn.setAttribute("aria-pressed", String(paused))
            const label = btn.querySelector<HTMLElement>("[data-docs-motion-label]")
            if (label) {
              label.textContent = paused
                ? (btn.dataset.labelResume ?? "Play motion")
                : (btn.dataset.labelPause ?? "Pause motion")
            }
          }

          window.dispatchEvent(new CustomEvent("docs:motion-toggle", {detail: {paused}}))
        }

        syncMotionState(defaultPaused)

        for (const btn of motionToggles) {
          btn.addEventListener(
            "click",
            () => {
              userPaused = !motionPaused
              syncMotionState(userPaused)
            },
            listen,
          )
        }

        // Spectrum focus buttons steer the vGPU prism harmonics smoothly.
        for (const btn of modeButtons) {
          btn.addEventListener(
            "click",
            event => {
              const mode = btn.dataset.docsHeroMode ?? "all"
              for (const other of modeButtons) {
                const active = other === btn
                other.dataset.active = String(active)
                other.setAttribute("aria-pressed", String(active))
              }
              root.dataset.docsHeroMode = mode
              window.dispatchEvent(new CustomEvent("docs:hero-mode", {detail: {mode}}))

              if (!motionPaused && byPointer(event as MouseEvent)) {
                animate(btn, {
                  scale: [0.96, 1],
                  duration: 180,
                  ease: REVEAL_EASE,
                  onComplete: anim => utils.cleanInlineStyles(anim),
                })
              }
            },
            listen,
          )
        }

        // Choreographed first-paint editorial stagger (disabled under reduced motion).
        if (!motionPaused) {
          const items = [...root.querySelectorAll<HTMLElement>("[data-docs-hero-reveal]")]
          if (items.length > 0) {
            animate(items, {
              opacity: [0, 1],
              translateY: [6, 0],
              duration: 240,
              delay: stagger(28),
              ease: REVEAL_EASE,
              onComplete: anim => utils.cleanInlineStyles(anim),
            })
          }
        }

        return () => {
          events.abort()
        }
      })
    },

    destroy() {
      scope?.revert()
      scope = undefined
    },
  }
}

export function createDocsGalleryMotion(root: HTMLElement): DocsMotionController {
  let scope: Scope | undefined

  return {
    mount() {
      if (scope) return

      const nextScope = createScope({
        root,
        mediaQueries: {
          reduced: "(prefers-reduced-motion: reduce)",
        },
      })

      scope = nextScope.add(() => {
        const events = new AbortController()
        const listen = {signal: events.signal}

        const groupButtons = [...root.querySelectorAll<HTMLButtonElement>("[data-docs-gallery-group]")]
        const searchInput = root.querySelector<HTMLInputElement>("[data-docs-gallery-search]")
        const clearBtn = root.querySelector<HTMLButtonElement>("[data-docs-gallery-clear]")
        const resetBtn = root.querySelector<HTMLButtonElement>("[data-docs-gallery-reset]")
        const countEl = root.querySelector<HTMLElement>("[data-docs-gallery-count]")
        const emptyEl = root.querySelector<HTMLElement>("[data-docs-gallery-empty]")
        const gridEl = root.querySelector<HTMLElement>("[data-docs-gallery-grid]")
        const cards = [...root.querySelectorAll<HTMLElement>("[data-docs-gallery-card]")]

        if (cards.length === 0) return () => events.abort()

        let activeGroup = "all"
        let query = ""
        const total = cards.length

        const applyFilter = (shouldAnimate: boolean) => {
          const normalizedQuery = query.trim().toLowerCase()
          const visibleCards: HTMLElement[] = []

          for (const btn of groupButtons) {
            const active = (btn.dataset.docsGalleryGroup ?? "all") === activeGroup
            btn.dataset.active = String(active)
            btn.setAttribute("aria-pressed", String(active))
          }

          for (const card of cards) {
            const cardGroup = card.dataset.docsGalleryCardGroup ?? ""
            const hay = card.dataset.docsGalleryCardHay ?? ""
            const groupOk = activeGroup === "all" || cardGroup.split(",").includes(activeGroup)
            const queryOk = normalizedQuery === "" || hay.includes(normalizedQuery)
            const visible = groupOk && queryOk
            card.hidden = !visible
            if (visible) visibleCards.push(card)
          }

          const isFiltered = activeGroup !== "all" || normalizedQuery !== ""
          if (clearBtn) clearBtn.hidden = !isFiltered
          if (countEl) {
            countEl.textContent = isFiltered ? `${visibleCards.length} of ${total}` : String(total)
          }
          if (emptyEl) emptyEl.hidden = visibleCards.length > 0
          if (gridEl) gridEl.hidden = visibleCards.length === 0

          if (shouldAnimate && !still(root) && !nextScope.matches.reduced && visibleCards.length > 0) {
            const batch = visibleCards.slice(0, 16)
            animate(batch, {
              opacity: [0.35, 1],
              translateY: [6, 0],
              duration: 200,
              delay: stagger(16),
              ease: REVEAL_EASE,
              onComplete: anim => utils.cleanInlineStyles(anim),
            })
          }
        }

        for (const btn of groupButtons) {
          btn.addEventListener(
            "click",
            event => {
              const nextGroup = btn.dataset.docsGalleryGroup ?? "all"
              if (nextGroup === activeGroup) return
              activeGroup = nextGroup
              applyFilter(byPointer(event as MouseEvent))
            },
            listen,
          )
        }

        if (searchInput) {
          searchInput.addEventListener(
            "input",
            () => {
              query = searchInput.value
              applyFilter(false)
            },
            listen,
          )
        }

        const reset = () => {
          activeGroup = "all"
          query = ""
          if (searchInput) searchInput.value = ""
          applyFilter(false)
        }

        if (clearBtn) clearBtn.addEventListener("click", reset, listen)
        if (resetBtn) resetBtn.addEventListener("click", reset, listen)

        applyFilter(false)

        return () => {
          events.abort()
        }
      })
    },

    destroy() {
      scope?.revert()
      scope = undefined
    },
  }
}
