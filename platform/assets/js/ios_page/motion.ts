/**
 * Interactive motion choreography for https://regents.sh/ios powered by
 * Anime.js 5.0.0 (`createScope`, `animate`, `createAnimatable`, `cubicBezier`,
 * `spring`, `stagger`).
 *
 * Design principles (`emil-design-eng` + Regent motion kit):
 * - Single `createScope({root})` reverted cleanly in `destroy()`.
 * - Imported easing functions only (`cubicBezier`, `spring`) — never argumented
 *   ease strings which play linear in Anime.js 5.
 * - Snappy 180-220ms `cubicBezier(0.23, 1, 0.32, 1)` transitions with subtle
 *   `blur(2px)` bridge on pointer-triggered swaps; instant on keyboard actions.
 * - Pointer-captured Slide-to-Sign drag with velocity check (`> 0.11 px/ms`),
 *   multi-touch guard, spring snap-back, and mint confirmation shimmer.
 * - Spring `createAnimatable` 3D tilt gated behind `(hover: hover) and (pointer: fine)`.
 * - Motion Pause/Resume toggle synchronized with `prefers-reduced-motion`.
 */
import {
  animate,
  createAnimatable,
  createScope,
  cubicBezier,
  spring,
  stagger,
  type AnimatableObject,
  type Scope,
} from "animejs"

import {byPointer, play, still} from "../hooks/motion/shared"
import type {IosChapter} from "./renderer"

export type IosSplashMotionController = {
  mount(): void
  destroy(): void
}

const SWAP_DURATION = 180
const STAGE_DURATION = 220
const SNAP_EASE = cubicBezier(0.23, 1, 0.32, 1)
const SPRING_SNAP_BACK = spring({bounce: 0.22, duration: 360})
const SPRING_TILT = spring({bounce: 0.14, duration: 420})
const SLIDE_VELOCITY_THRESHOLD = 0.11
const SLIDE_PROGRESS_THRESHOLD = 0.72
const SLIDE_RESET_MS = 2400

const TAB_CHAPTER_FALLBACK: Record<string, IosChapter> = {
  wallet: "lime",
  chat: "lilac",
  agents: "coral",
  requests: "lilac",
}

function parseChapter(raw: string | undefined, tabName: string): IosChapter {
  if (raw === "lilac" || raw === "lime" || raw === "coral") return raw
  return TAB_CHAPTER_FALLBACK[tabName] ?? "lilac"
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value))
}

function applyBoundaryDamping(raw: number, min: number, max: number): number {
  if (raw < min) return min - Math.sqrt(min - raw) * 1.4
  if (raw > max) return max + Math.sqrt(raw - max) * 1.4
  return raw
}

export function createIosSplashMotion(root: HTMLElement): IosSplashMotionController {
  let scope: Scope | undefined
  let slideResetTimer: number | undefined

  const clearSlideTimer = () => {
    if (slideResetTimer !== undefined) {
      window.clearTimeout(slideResetTimer)
      slideResetTimer = undefined
    }
  }

  return {
    mount() {
      if (scope) return

      const nextScope = createScope({
        root,
        mediaQueries: {
          reduced: "(prefers-reduced-motion: reduce)",
          fineHover: "(hover: hover) and (pointer: fine)",
        },
      })

      scope = nextScope.add(() => {
        const events = new AbortController()
        const listen = {signal: events.signal}

        // =====================================================================
        // 1. Motion Pause / Resume Toggle (synced with prefers-reduced-motion)
        // =====================================================================
        const motionToggles = [...root.querySelectorAll<HTMLButtonElement>("[data-ios-motion-toggle]")]
        const defaultPaused = Boolean(nextScope.matches.reduced) || root.dataset.motion === "reduced"
        let motionPaused = defaultPaused

        const syncMotionState = (paused: boolean, emit: boolean) => {
          motionPaused = paused
          if (paused) {
            root.dataset.motion = "reduced"
            root.dataset.iosMotionPaused = "true"
          } else {
            delete root.dataset.motion
            root.dataset.iosMotionPaused = "false"
          }

          for (const btn of motionToggles) {
            btn.setAttribute("aria-pressed", String(paused))
            const labelEl = btn.querySelector<HTMLElement>("[data-ios-motion-label]")
            const pauseCopy = btn.dataset.labelPause ?? "Pause motion"
            const resumeCopy = btn.dataset.labelResume ?? "Resume motion"
            if (labelEl) {
              labelEl.textContent = paused ? resumeCopy : pauseCopy
            }
          }

          if (emit) {
            window.dispatchEvent(new CustomEvent("ios:motion-toggle", {detail: {paused}}))
          }
        }

        syncMotionState(defaultPaused, false)

        for (const btn of motionToggles) {
          btn.addEventListener(
            "click",
            () => {
              syncMotionState(!motionPaused, true)
            },
            listen,
          )
        }

        const isReduced = () => motionPaused || still(root)

        // =====================================================================
        // 2. Live Interactive iPhone Twin Tabs + Shader Chapter Morph
        // =====================================================================
        const phoneTabs = [...root.querySelectorAll<HTMLButtonElement>("[data-ios-phone-tab]")]
        const phonePanels = [...root.querySelectorAll<HTMLElement>("[data-ios-phone-panel]")]

        nextScope.add("switchPhonePanel", (panel: HTMLElement, animated: boolean) => {
          if (!animated || isReduced()) return
          play(panel, {
            opacity: {from: 0.6},
            scale: {from: 0.97},
            filter: ["blur(2px)", "blur(0px)"],
            duration: SWAP_DURATION,
            ease: SNAP_EASE,
          })
          const rows = [...panel.querySelectorAll<HTMLElement>("[data-ios-phone-row]")]
          if (rows.length > 0) {
            play(rows, {
              opacity: {from: 0.4},
              y: {from: 6},
              delay: stagger(32),
              duration: SWAP_DURATION,
              ease: SNAP_EASE,
            })
          }
        })

        const activatePhoneTab = (targetTab: HTMLButtonElement, animated: boolean) => {
          const tabName = targetTab.dataset.iosPhoneTab ?? ""
          if (!tabName) return
          const chapter = parseChapter(targetTab.dataset.iosChapter, tabName)

          for (const tab of phoneTabs) {
            const active = tab === targetTab
            tab.setAttribute("aria-selected", String(active))
            tab.dataset.active = String(active)
            tab.tabIndex = active ? 0 : -1
          }

          let shownPanel: HTMLElement | undefined
          for (const panel of phonePanels) {
            const active = panel.dataset.iosPhonePanel === tabName
            panel.dataset.active = String(active)
            panel.hidden = !active
            if (active) shownPanel = panel
          }

          if (shownPanel) nextScope.methods.switchPhonePanel(shownPanel, animated)

          const phoneShaderHost = root.querySelector<HTMLElement>("#ios-hero-phone-shader")
          if (phoneShaderHost) phoneShaderHost.dataset.iosChapter = chapter
          window.dispatchEvent(new CustomEvent("ios:chapter-change", {detail: {chapter, tab: tabName}}))
        }

        for (const tab of phoneTabs) {
          tab.addEventListener(
            "click",
            event => {
              activatePhoneTab(tab, byPointer(event))
            },
            listen,
          )
          tab.addEventListener(
            "keydown",
            event => {
              if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return
              event.preventDefault()
              const idx = phoneTabs.indexOf(tab)
              const delta = event.key === "ArrowRight" ? 1 : -1
              const next = phoneTabs[(idx + delta + phoneTabs.length) % phoneTabs.length]
              if (!next) return
              next.focus()
              activatePhoneTab(next, false)
            },
            listen,
          )
        }

        // =====================================================================
        // 3. Interactive Slide-to-Sign Demo (Pointer-Captured + Velocity Check)
        // =====================================================================
        const slideDemos = [...root.querySelectorAll<HTMLElement>("[data-ios-slide-demo]")]

        for (const demo of slideDemos) {
          const track = demo.querySelector<HTMLElement>("[data-ios-slide-track]") ?? demo
          const thumb = demo.querySelector<HTMLElement>("[data-ios-slide-thumb]")
          const fill = demo.querySelector<HTMLElement>("[data-ios-slide-fill]")
          const label = demo.querySelector<HTMLElement>("[data-ios-slide-label]")
          const status = demo.querySelector<HTMLElement>("[data-ios-slide-status]")
          if (!thumb) continue

          const initialLabel = label?.textContent?.trim() || "Slide to sign with Face ID"
          const signedLabel = demo.dataset.signedLabel ?? "Signed with Face ID"
          const initialStatus = status?.textContent?.trim() ?? ""

          const state = {x: 0, progress: 0}
          let signed = demo.dataset.signed === "true"
          let activePointerId: number | undefined
          let startClientX = 0
          let startX = 0
          let dragStartMs = 0
          let maxTravel = 1

          const measureTravel = () => {
            const trackWidth = track.clientWidth
            const thumbWidth = thumb.offsetWidth || 44
            const padding = 8
            maxTravel = Math.max(1, trackWidth - thumbWidth - padding)
          }

          const renderSlide = (x: number) => {
            const clampedProgress = clamp(x / maxTravel, 0, 1)
            state.x = x
            state.progress = clampedProgress
            thumb.style.transform = `translate3d(${x.toFixed(2)}px, 0, 0)`
            if (fill) {
              fill.style.transform = `scaleX(${clampedProgress.toFixed(4)})`
            }
            if (label && !signed) {
              label.style.opacity = String(clamp(1 - clampedProgress * 1.35, 0.12, 1))
            }
          }

          const resetSlide = (animated: boolean) => {
            clearSlideTimer()
            signed = false
            demo.dataset.signed = "false"
            if (label) {
              label.textContent = initialLabel
              label.style.opacity = "1"
            }
            if (status) status.textContent = initialStatus
            if (animated && !isReduced()) {
              nextScope.execute(() => {
                animate(state, {
                  x: 0,
                  duration: 320,
                  ease: SPRING_SNAP_BACK,
                  onUpdate: () => renderSlide(state.x),
                })
              })
            } else {
              renderSlide(0)
            }
          }

          const completeSlide = (animated: boolean) => {
            clearSlideTimer()
            measureTravel()
            signed = true
            demo.dataset.signed = "true"
            if (label) {
              label.textContent = signedLabel
              label.style.opacity = "1"
            }
            if (status) status.textContent = "Base USDC authorized · 0.3s"

            if (animated && !isReduced()) {
              nextScope.execute(() => {
                animate(state, {
                  x: maxTravel,
                  duration: SWAP_DURATION,
                  ease: SNAP_EASE,
                  onUpdate: () => renderSlide(state.x),
                })
                play(demo, {
                  scale: [1, 1.018, 1],
                  duration: 260,
                  ease: SNAP_EASE,
                })
              })
            } else {
              renderSlide(maxTravel)
            }

            slideResetTimer = window.setTimeout(() => {
              resetSlide(true)
            }, SLIDE_RESET_MS)
          }

          thumb.addEventListener(
            "pointerdown",
            event => {
              if (!event.isPrimary || event.button !== 0 || activePointerId !== undefined) return
              if (signed) {
                resetSlide(true)
                return
              }
              measureTravel()
              activePointerId = event.pointerId
              startClientX = event.clientX
              startX = state.x
              dragStartMs = performance.now()
              demo.dataset.dragging = "true"
              try {
                thumb.setPointerCapture(event.pointerId)
              } catch {
                // Pointer already released before capture.
              }
            },
            listen,
          )

          thumb.addEventListener(
            "pointermove",
            event => {
              if (activePointerId !== event.pointerId) return
              const rawX = startX + (event.clientX - startClientX)
              const dampedX = applyBoundaryDamping(rawX, 0, maxTravel)
              renderSlide(dampedX)
            },
            listen,
          )

          const endDrag = (event: PointerEvent, cancelled: boolean) => {
            if (activePointerId !== event.pointerId) return
            activePointerId = undefined
            delete demo.dataset.dragging
            if (cancelled) {
              resetSlide(true)
              return
            }
            const elapsed = Math.max(1, performance.now() - dragStartMs)
            const dragDistance = Math.max(0, state.x - startX)
            const velocity = dragDistance / elapsed
            const progress = state.x / maxTravel

            if (progress >= SLIDE_PROGRESS_THRESHOLD || (dragDistance > 24 && velocity > SLIDE_VELOCITY_THRESHOLD)) {
              completeSlide(true)
            } else {
              resetSlide(true)
            }
          }

          thumb.addEventListener("pointerup", event => endDrag(event, false), listen)
          thumb.addEventListener("pointercancel", event => endDrag(event, true), listen)

          // Keyboard & tap accessibility on the thumb button.
          thumb.addEventListener(
            "keydown",
            event => {
              if (event.key !== "Enter" && event.key !== " ") return
              event.preventDefault()
              if (signed) resetSlide(false)
              else completeSlide(false)
            },
            listen,
          )

          demo.addEventListener(
            "click",
            event => {
              if (!signed) return
              if (event.target === thumb) return
              resetSlide(byPointer(event))
            },
            listen,
          )
        }

        // =====================================================================
        // 4. 6-Row Interactive Accordion + Live Twin Stage + Matrix Beam Sync
        // =====================================================================
        const accItems = [...root.querySelectorAll<HTMLElement>("[data-ios-accordion-item]")]
        const accStages = [...root.querySelectorAll<HTMLElement>("[data-ios-accordion-stage]")]

        nextScope.add("revealAccordionStage", (stage: HTMLElement, animated: boolean) => {
          if (!animated || isReduced()) return
          play(stage, {
            opacity: {from: 0.45},
            y: {from: 6},
            clipPath: ["inset(0 0 12% 0)", "inset(0 0 0% 0)"],
            duration: STAGE_DURATION,
            ease: SNAP_EASE,
          })
        })

        const activateAccordion = (index: number, animated: boolean) => {
          const count = Math.max(1, accItems.length)
          const safeIndex = clamp(index, 0, count - 1)

          for (const item of accItems) {
            const itemIndex = Number(item.dataset.iosAccordionItem ?? -1)
            const active = itemIndex === safeIndex
            item.dataset.active = String(active)
            const trigger =
              item.matches("button")
                ? item
                : item.querySelector<HTMLButtonElement>("[data-ios-accordion-trigger]")
            trigger?.setAttribute("aria-expanded", String(active))

            const body = root.querySelector<HTMLElement>(`[data-ios-accordion-body="${itemIndex}"]`)
            if (body) {
              body.dataset.active = String(active)
              body.hidden = !active
            }
          }

          let activeStage: HTMLElement | undefined
          for (const stage of accStages) {
            const stageIndex = Number(stage.dataset.iosAccordionStage ?? -1)
            const active = stageIndex === safeIndex
            stage.dataset.active = String(active)
            stage.hidden = !active
            if (active) activeStage = stage
          }

          if (activeStage) nextScope.methods.revealAccordionStage(activeStage, animated)

          const matrixHost = root.querySelector<HTMLElement>("#ios-accordion-matrix-shader")
          if (matrixHost) matrixHost.dataset.iosActiveRow = String(safeIndex)
          window.dispatchEvent(new CustomEvent("ios:accordion-change", {detail: {index: safeIndex, count}}))
        }

        for (const item of accItems) {
          const index = Number(item.dataset.iosAccordionItem ?? 0)
          const trigger =
            item.matches("button")
              ? item
              : item.querySelector<HTMLButtonElement>("[data-ios-accordion-trigger]") ?? item

          trigger.addEventListener(
            "click",
            event => {
              activateAccordion(index, byPointer(event))
            },
            listen,
          )
        }

        // =====================================================================
        // 5. Surface Switcher Tabs (iPhone / Dynamic Island / Widgets / Cloak Mac)
        // =====================================================================
        const surfaceTabs = [...root.querySelectorAll<HTMLButtonElement>("[data-ios-surface-tab]")]
        const surfacePanels = [...root.querySelectorAll<HTMLElement>("[data-ios-surface-panel]")]

        nextScope.add("switchSurfacePanel", (panel: HTMLElement, animated: boolean) => {
          if (!animated || isReduced()) return
          play(panel, {
            opacity: {from: 0.65},
            scale: {from: 0.97},
            filter: ["blur(2px)", "blur(0px)"],
            duration: SWAP_DURATION,
            ease: SNAP_EASE,
          })
        })

        const activateSurface = (targetTab: HTMLButtonElement, animated: boolean) => {
          const name = targetTab.dataset.iosSurfaceTab ?? ""
          if (!name) return

          for (const tab of surfaceTabs) {
            const active = tab === targetTab
            tab.setAttribute("aria-selected", String(active))
            tab.dataset.active = String(active)
            tab.tabIndex = active ? 0 : -1
          }

          let activePanel: HTMLElement | undefined
          for (const panel of surfacePanels) {
            const active = panel.dataset.iosSurfacePanel === name
            panel.dataset.active = String(active)
            panel.hidden = !active
            if (active) activePanel = panel
          }

          if (activePanel) nextScope.methods.switchSurfacePanel(activePanel, animated)
        }

        for (const tab of surfaceTabs) {
          tab.addEventListener(
            "click",
            event => {
              activateSurface(tab, byPointer(event))
            },
            listen,
          )
          tab.addEventListener(
            "keydown",
            event => {
              if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return
              event.preventDefault()
              const idx = surfaceTabs.indexOf(tab)
              const delta = event.key === "ArrowRight" ? 1 : -1
              const next = surfaceTabs[(idx + delta + surfaceTabs.length) % surfaceTabs.length]
              if (!next) return
              next.focus()
              activateSurface(next, false)
            },
            listen,
          )
        }

        // =====================================================================
        // 6. 3D Stacked Security Layers (Spring Mouse Tilt on Desktop Hover)
        // =====================================================================
        const stackStage = root.querySelector<HTMLElement>("[data-ios-stack-stage]")
        const stackLayers = [...root.querySelectorAll<HTMLElement>("[data-ios-stack-layer]")]

        if (stackStage && nextScope.matches.fineHover) {
          const stageTilt: AnimatableObject = createAnimatable(stackStage, {
            rotateX: 420,
            rotateY: 420,
            ease: SPRING_TILT,
          })

          const layerAnims = stackLayers.map((layer, index) => ({
            depth: (index - 1.5) * 4.5,
            anim: createAnimatable(layer, {
              x: 420,
              y: 420,
              ease: SPRING_TILT,
            }),
          }))

          const resetTilt = () => {
            stageTilt.rotateX(0, 420, SPRING_TILT)
            stageTilt.rotateY(0, 420, SPRING_TILT)
            for (const entry of layerAnims) {
              entry.anim.x(0, 420, SPRING_TILT)
              entry.anim.y(0, 420, SPRING_TILT)
            }
          }

          stackStage.addEventListener(
            "pointermove",
            event => {
              if (event.pointerType !== "mouse" || isReduced()) return
              const rect = stackStage.getBoundingClientRect()
              if (rect.width <= 0 || rect.height <= 0) return
              const nx = clamp((event.clientX - rect.left) / rect.width - 0.5, -0.5, 0.5)
              const ny = clamp((event.clientY - rect.top) / rect.height - 0.5, -0.5, 0.5)

              stageTilt.rotateX(-ny * 12, 420, SPRING_TILT)
              stageTilt.rotateY(nx * 14, 420, SPRING_TILT)
              for (const entry of layerAnims) {
                entry.anim.x(nx * entry.depth, 420, SPRING_TILT)
                entry.anim.y(ny * entry.depth, 420, SPRING_TILT)
              }
            },
            {passive: true, signal: events.signal},
          )

          stackStage.addEventListener("pointerleave", resetTilt, {passive: true, signal: events.signal})

          window.addEventListener(
            "ios:motion-toggle",
            event => {
              const detail = (event as CustomEvent<{paused?: boolean}>).detail
              if (detail?.paused) resetTilt()
            },
            listen,
          )
        }

        return () => {
          clearSlideTimer()
          events.abort()
        }
      })
    },

    destroy() {
      clearSlideTimer()
      scope?.revert()
      scope = undefined
    },
  }
}
