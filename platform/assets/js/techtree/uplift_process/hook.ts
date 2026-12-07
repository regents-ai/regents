/**
 * Interactive Anime.js 5.0.0 choreography & vgpu 0.6.0 canvas bridge for
 * Techtree's Uplift Process UI (`RegentsWeb.Techtree.Components.UpliftProcess`).
 *
 * Implements the UImodel.mp4 workflow choreography while obeying every Regent
 * LiveView motion rule:
 * - Single `createScope({root: this.el, mediaQueries: ...})` reverted in `destroyed()`.
 * - Imported easing functions only (`cubicBezier`, `spring`), never argumented ease strings.
 * - Server-rendered HTML is complete and readable before JS runs; never hides content on load.
 * - Pointer-triggered tab switches, chain toggles, and explicit Replay animate smoothly;
 *   keyboard navigation and `prefers-reduced-motion: reduce` swap cleanly without spatial travel.
 * - `UpliftProcessField` wraps `createCanvasIsland` (`continuous: false`, demand-rendered)
 *   and dynamically imports `./field_renderer` so `vgpu` stays out of initial `app.js`.
 */
import {
  animate,
  createLayout,
  createScope,
  createTimeline,
  cubicBezier,
  spring,
  stagger,
  svg,
  utils,
  type AutoLayout,
  type Scope,
  type Timeline,
} from "animejs"

import {createCanvasIsland, type CanvasIslandController} from "../../canvas_island"
import type {Hook} from "../../hook_composition"
import {byPointer, still} from "../../hooks/motion/shared"
import {showingTheme, watchTheme} from "../../theme"
import type {LinearRgba, UpliftFieldRenderer, UpliftPalette} from "./field_renderer"

const EASE_OUT = cubicBezier(0.23, 1, 0.32, 1)
const EASE_IN_OUT = cubicBezier(0.77, 0, 0.175, 1)
const SPRING_BADGE = spring({bounce: 0.16, duration: 280})
const SVG_NS = "http://www.w3.org/2000/svg"

type TabName = "map" | "findings" | "deliverables"
const TAB_INDEX: Record<TabName, number> = {map: 0, findings: 1, deliverables: 2}
const TAB_FOCUS: Record<TabName, readonly [number, number]> = {
  map: [0.46, 0.52],
  findings: [0.22, 0.44],
  deliverables: [0.78, 0.5],
}

type SignalDetail = {
  tab?: TabName
  focusX?: number
  focusY?: number
  pulse?: number
}

// Resolve any CSS Color 4 expression (oklch, color-mix, light-dark, hex) via a 1x1 canvas.
let sampleCtx: CanvasRenderingContext2D | null | undefined

function srgbByteToLinear(byte: number): number {
  const c = byte / 255
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
}

function resolveColorLinear(el: HTMLElement, tokenName: string, fallback: LinearRgba): LinearRgba {
  const raw = getComputedStyle(el).getPropertyValue(tokenName).trim()
  if (!raw) return fallback

  if (sampleCtx === undefined) {
    try {
      const c = document.createElement("canvas")
      c.width = 1
      c.height = 1
      sampleCtx = c.getContext("2d", {willReadFrequently: true})
    } catch {
      sampleCtx = null
    }
  }
  if (!sampleCtx) return fallback

  try {
    sampleCtx.clearRect(0, 0, 1, 1)
    sampleCtx.fillStyle = raw
    sampleCtx.fillRect(0, 0, 1, 1)
    const [r, g, b] = sampleCtx.getImageData(0, 0, 1, 1).data
    return [srgbByteToLinear(r), srgbByteToLinear(g), srgbByteToLinear(b), 1]
  } catch {
    return fallback
  }
}

function readPalette(root: HTMLElement): UpliftPalette {
  const themeLight = showingTheme() === "light"
  return {
    ground: resolveColorLinear(
      root,
      "--color-surface",
      themeLight ? [0.96, 0.965, 0.955, 1] : [0.008, 0.015, 0.01, 1],
    ),
    accent: resolveColorLinear(root, "--color-accent-secondary", [0.03, 0.39, 0.13, 1]),
    violet: resolveColorLinear(root, "--color-category-5", [0.24, 0.18, 0.88, 1]),
    ink: resolveColorLinear(
      root,
      "--color-fg",
      themeLight ? [0.005, 0.01, 0.007, 1] : [0.78, 0.86, 0.8, 1],
    ),
    themeLight,
  }
}

function makePath(d: string, className: string): SVGPathElement {
  const path = document.createElementNS(SVG_NS, "path")
  path.setAttribute("d", d)
  path.setAttribute("class", className)
  return path
}

/** Smooth horizontal cubic Bezier S-curve matching UImodel.mp4 tree connectors. */
function cubicConnector(x1: number, y1: number, x2: number, y2: number): string {
  const dx = Math.max(24, (x2 - x1) * 0.5)
  return `M ${x1.toFixed(1)} ${y1.toFixed(1)} C ${(x1 + dx).toFixed(1)} ${y1.toFixed(1)}, ${(x2 - dx).toFixed(1)} ${y2.toFixed(1)}, ${x2.toFixed(1)} ${y2.toFixed(1)}`
}

type UpliftProcessHook = Hook & {
  el: HTMLElement
  scope?: Scope
  activeTab: TabName
  replayTl?: Timeline
  findingsLayout?: AutoLayout
  syncWires?: () => void
  cancelReplay?: () => void
}

export const UpliftProcess: Hook = {
  mounted(this: UpliftProcessHook) {
    const root = this.el
    this.activeTab = (root.dataset.upTab as TabName) || "map"

    const scope = createScope({
      root,
      mediaQueries: {
        reduced: "(prefers-reduced-motion: reduce)",
      },
    })

    this.scope = scope.add(() => {
      const events = new AbortController()
      const signal = {signal: events.signal}

      const tablist = root.querySelector<HTMLElement>("[data-up-tablist]")
      const pill = root.querySelector<HTMLElement>("[data-up-tab-pill]")
      const tabs = () => [...root.querySelectorAll<HTMLButtonElement>("[data-up-tab-btn]")]
      const panels = () => [...root.querySelectorAll<HTMLElement>("[data-up-panel]")]
      const replayBtn = root.querySelector<HTMLButtonElement>("[data-up-replay]")
      const chainBtn = root.querySelector<HTMLButtonElement>("[data-up-chain-toggle]")

      const emitSignal = (detail: SignalDetail) => {
        root.dispatchEvent(new CustomEvent<SignalDetail>("up:signal", {detail, bubbles: false}))
      }

      const placePill = (tabName: TabName, animated: boolean) => {
        if (!pill || !tablist) return
        const btn = tabs().find(b => b.dataset.upTabBtn === tabName)
        if (!btn) return
        const x = btn.offsetLeft
        const width = btn.offsetWidth
        if (!animated || still(root)) {
          utils.set(pill, {x, width, opacity: 1})
          return
        }
        animate(pill, {x, width, opacity: 1, duration: 200, ease: EASE_IN_OUT})
      }

      // Measure & draw live cubic Bezier SVG connectors for the 3-column tree.
      const drawTreeWires = (animateDraw = false) => {
        const tree = root.querySelector<HTMLElement>("[data-up-tree]")
        const wireSvg = root.querySelector<SVGSVGElement>("[data-up-wires]")
        if (!tree || !wireSvg) return
        const rect = tree.getBoundingClientRect()
        if (rect.width < 10 || rect.height < 10) return

        const rootNode = tree.querySelector<HTMLElement>("[data-up-root-node]")
        const branches = [...tree.querySelectorAll<HTMLElement>("[data-up-branch]")]
        const paths: SVGPathElement[] = []

        // Read all layout boxes up front before mutating SVG DOM.
        const rootBox = rootNode?.getBoundingClientRect()
        const branchMetrics = branches.map(branch => {
          const groupCard = branch.querySelector<HTMLElement>("[data-up-group-card]")
          const leaves = [...branch.querySelectorAll<HTMLElement>("[data-up-leaf]")]
          return {
            groupBox: groupCard?.getBoundingClientRect(),
            leafBoxes: leaves.map(el => ({
              rect: el.getBoundingClientRect(),
              state: el.dataset.upState ?? "improved",
            })),
          }
        })

        if (rootBox) {
          const rx = rootBox.right - rect.left
          const ry = rootBox.top + rootBox.height / 2 - rect.top
          for (const bm of branchMetrics) {
            if (!bm.groupBox) continue
            const gx = bm.groupBox.left - rect.left
            const gy = bm.groupBox.top + bm.groupBox.height / 2 - rect.top
            if (gx > rx + 8) {
              paths.push(makePath(cubicConnector(rx, ry, gx, gy), "up-wire up-wire--trunk"))
            }
          }
        }

        for (const bm of branchMetrics) {
          if (!bm.groupBox) continue
          const gx = bm.groupBox.right - rect.left
          const gy = bm.groupBox.top + bm.groupBox.height / 2 - rect.top
          // Connect group card to the first-column leaf in every visual row, plus short
          // horizontal links between adjacent sibling cards in the same row (UImodel.mp4).
          let prevTop = -999
          let prevRight = -999
          for (const leaf of bm.leafBoxes) {
            const lx = leaf.rect.left - rect.left
            const ly = leaf.rect.top + leaf.rect.height / 2 - rect.top
            if (Math.abs(leaf.rect.top - prevTop) > 10) {
              prevTop = leaf.rect.top
              prevRight = leaf.rect.right - rect.left
              if (lx > gx + 8) {
                paths.push(makePath(cubicConnector(gx, gy, lx, ly), "up-wire up-wire--branch"))
              }
            } else {
              if (lx > prevRight + 2) {
                paths.push(
                  makePath(
                    `M ${prevRight.toFixed(1)} ${ly.toFixed(1)} H ${lx.toFixed(1)}`,
                    "up-wire up-wire--link",
                  ),
                )
              }
              prevRight = leaf.rect.right - rect.left
            }
          }
        }

        wireSvg.setAttribute("viewBox", `0 0 ${rect.width.toFixed(1)} ${rect.height.toFixed(1)}`)
        wireSvg.replaceChildren(...paths)

        if (animateDraw && paths.length > 0 && !still(root)) {
          const drawables = svg.createDrawable(paths, 0, 0)
          animate(drawables, {
            draw: ["0 0", "0 1"],
            duration: 320,
            delay: stagger(18),
            ease: EASE_OUT,
          })
        }
      }

      // Measure & draw the signature violet left chain bracket on Findings view.
      const drawChainBracket = (animateDraw = false) => {
        const list = root.querySelector<HTMLElement>("[data-up-findings-list]")
        const bracketSvg = root.querySelector<SVGSVGElement>("[data-up-chain-svg]")
        if (!list || !bracketSvg) return
        const listRect = list.getBoundingClientRect()
        if (listRect.width < 10 || listRect.height < 10) return

        const chainedRows = [...list.querySelectorAll<HTMLElement>("[data-up-chain-role]")]
        const first = chainedRows.find(el => el.dataset.upChainRole === "source-a")
        const mid = chainedRows.find(el => el.dataset.upChainRole === "chained")
        const last = chainedRows.find(el => el.dataset.upChainRole === "source-b")
        if (!first || !last) {
          bracketSvg.replaceChildren()
          return
        }

        const fRect = first.getBoundingClientRect()
        const lRect = last.getBoundingClientRect()
        const mRect = mid?.getBoundingClientRect()

        const y1 = fRect.top + fRect.height / 2 - listRect.top
        const y2 = lRect.top + lRect.height / 2 - listRect.top
        const yMid = mRect ? mRect.top + mRect.height / 2 - listRect.top : (y1 + y2) / 2
        const r = Math.min(10, Math.max(4, (y2 - y1) * 0.15))

        const dOuter = `M 24 ${y1.toFixed(1)} H ${(4 + r).toFixed(1)} Q 4 ${y1.toFixed(1)} 4 ${(y1 + r).toFixed(1)} V ${(y2 - r).toFixed(1)} Q 4 ${y2.toFixed(1)} ${(4 + r).toFixed(1)} ${y2.toFixed(1)} H 24`
        const dMid = `M 4 ${yMid.toFixed(1)} H 24`

        const outerPath = makePath(dOuter, "up-chain-bracket__path")
        const midPath = makePath(dMid, "up-chain-bracket__path")

        bracketSvg.setAttribute("viewBox", `0 0 28 ${listRect.height.toFixed(1)}`)
        bracketSvg.replaceChildren(outerPath, midPath)

        if (animateDraw && !still(root)) {
          const drawables = svg.createDrawable([outerPath, midPath], 0, 0)
          animate(drawables, {
            draw: ["0 0", "0 1"],
            duration: 380,
            delay: stagger(110),
            ease: EASE_OUT,
          })
        }
      }

      const resetReplayArtifacts = () => {
        delete root.dataset.upReplaying
        if (replayBtn) {
          replayBtn.setAttribute("aria-pressed", "false")
          const label = replayBtn.querySelector<HTMLElement>("[data-up-replay-label]")
          if (label) label.textContent = "Replay process"
        }
        for (const leaf of root.querySelectorAll<HTMLElement>("[data-up-leaf]")) {
          delete leaf.dataset.upSimState
        }
        for (const row of root.querySelectorAll<HTMLElement>("[data-up-finding]")) {
          delete row.dataset.upSimHidden
          delete row.dataset.upSimConfirmed
        }
        for (const stamp of root.querySelectorAll<HTMLElement>("[data-up-deliverable-stamp]")) {
          stamp.style.removeProperty("opacity")
          stamp.style.removeProperty("transform")
        }
        // Restore true server-rendered counts.
        for (const counter of root.querySelectorAll<HTMLElement>("[data-up-count-final]")) {
          counter.textContent = counter.dataset.upCountFinal ?? counter.textContent
        }
        const list = root.querySelector<HTMLElement>("[data-up-findings-list]")
        if (list) delete list.dataset.upSpotlight
        if (chainBtn) chainBtn.setAttribute("aria-pressed", "false")
      }

      const cancelReplay = () => {
        if (this.replayTl) {
          this.replayTl.cancel()
          this.replayTl = undefined
        }
        resetReplayArtifacts()
      }

      const switchTab = (next: TabName, animated: boolean) => {
        this.activeTab = next
        root.dataset.upTab = next

        for (const btn of tabs()) {
          const selected = btn.dataset.upTabBtn === next
          btn.setAttribute("aria-selected", String(selected))
          btn.tabIndex = selected ? 0 : -1
        }
        for (const panel of panels()) {
          const shown = panel.dataset.upPanel === next
          panel.hidden = !shown
          if (shown && animated && !still(root)) {
            animate(panel, {
              opacity: {from: 0},
              y: {from: 6},
              duration: 200,
              ease: EASE_OUT,
              onComplete: done => utils.cleanInlineStyles(done),
            })
          }
        }

        placePill(next, animated)
        const [fx, fy] = TAB_FOCUS[next]
        emitSignal({tab: next, focusX: fx, focusY: fy, pulse: 0.78})

        requestAnimationFrame(() => {
          if (next === "map") drawTreeWires(animated)
          if (next === "findings") drawChainBracket(animated)
          if (next === "deliverables" && animated && !still(root)) {
            const stamps = [...root.querySelectorAll<HTMLElement>("[data-up-deliverable-stamp]")]
            if (stamps.length > 0) {
              animate(stamps, {
                opacity: {from: 0},
                x: {from: 10},
                scale: {from: 0.94},
                delay: stagger(42),
                ease: SPRING_BADGE,
                onComplete: done => utils.cleanInlineStyles(done),
              })
            }
          }
        })
      }

      // Scope method: full UImodel.mp4-style interruptible Replay choreography.
      scope.add("replay", () => {
        cancelReplay()
        if (still(root)) {
          switchTab("map", false)
          return
        }

        root.dataset.upReplaying = "true"
        if (replayBtn) {
          replayBtn.setAttribute("aria-pressed", "true")
          const label = replayBtn.querySelector<HTMLElement>("[data-up-replay-label]")
          if (label) label.textContent = "Stop replay"
        }

        const leaves = [...root.querySelectorAll<HTMLElement>("[data-up-leaf]")]
        const queuedEl = root.querySelector<HTMLElement>("[data-up-legend='queued']")
        const improvedEl = root.querySelector<HTMLElement>("[data-up-legend='improved']")
        const flaggedEl = root.querySelector<HTMLElement>("[data-up-legend='flagged']")
        const findingsCountEl = root.querySelector<HTMLElement>("[data-up-tab-count='findings']")
        const deliverablesCountEl = root.querySelector<HTMLElement>("[data-up-tab-count='deliverables']")

        const totalLeaves = leaves.length
        let queued = totalLeaves
        let improved = 0
        let flagged = 0

        const updateLegend = () => {
          if (queuedEl) queuedEl.textContent = String(queued)
          if (improvedEl) improvedEl.textContent = String(improved)
          if (flaggedEl) flaggedEl.textContent = String(flagged)
        }

        // Start Beat 1 on Map with every leaf queued (amber dot).
        switchTab("map", false)
        for (const leaf of leaves) leaf.dataset.upSimState = "queued"
        updateLegend()
        if (findingsCountEl) findingsCountEl.textContent = "0"
        if (deliverablesCountEl) deliverablesCountEl.textContent = "0"

        const tl = createTimeline({
          autoplay: true,
          onComplete: () => {
            this.replayTl = undefined
            resetReplayArtifacts()
            drawChainBracket(false)
            drawTreeWires(false)
          },
        })
        this.replayTl = tl

        // Beat 1a: Root verified badge spring pop + tree bezier draw.
        const verifiedBadge = root.querySelector<HTMLElement>("[data-up-verified]")
        if (verifiedBadge) {
          tl.add(
            verifiedBadge,
            {
              scale: [0.82, 1],
              opacity: [0, 1],
              ease: SPRING_BADGE,
              onComplete: done => utils.cleanInlineStyles(done),
            },
            0,
          )
        }
        tl.call(() => {
          drawTreeWires(true)
          emitSignal({tab: "map", focusX: 0.25, focusY: 0.5, pulse: 0.9})
        }, 120)

        // Beat 1b: Sweep leaves queued -> active dark runner square -> resolved dot/ring.
        const stepMs = Math.max(42, Math.min(85, Math.floor(1700 / Math.max(1, totalLeaves))))
        leaves.forEach((leaf, idx) => {
          const startAt = 380 + idx * stepMs
          tl.call(() => {
            leaf.dataset.upSimState = "running"
            if (idx % 4 === 0) {
              emitSignal({
                tab: "map",
                focusX: 0.52 + (idx % 3) * 0.14,
                focusY: 0.22 + (idx / Math.max(1, totalLeaves)) * 0.58,
                pulse: 0.65,
              })
            }
          }, startAt)

          tl.call(() => {
            delete leaf.dataset.upSimState
            queued = Math.max(0, queued - 1)
            const finalState = leaf.dataset.upState
            if (finalState === "worse" || finalState === "flagged") {
              flagged += 1
            } else {
              improved += 1
            }
            updateLegend()
          }, startAt + 170)
        })

        const mapEnd = 380 + totalLeaves * stepMs + 420

        // Beat 2: Transition to Findings, stamp Confirmed pills, then spotlight violet Chain bracket.
        tl.call(() => {
          if (findingsCountEl) findingsCountEl.textContent = findingsCountEl.dataset.upCountFinal ?? ""
          switchTab("findings", true)
          const list = root.querySelector<HTMLElement>("[data-up-findings-list]")
          if (list) list.dataset.upSpotlight = "true"
        }, mapEnd)

        tl.call(() => {
          drawChainBracket(true)
          emitSignal({tab: "findings", focusX: 0.16, focusY: 0.42, pulse: 0.92})
          const chainBadge = root.querySelector<HTMLElement>("[data-up-chain-badge]")
          if (chainBadge) {
            animate(chainBadge, {
              scale: [0.84, 1],
              opacity: [0, 1],
              ease: SPRING_BADGE,
              onComplete: done => utils.cleanInlineStyles(done),
            })
          }
        }, mapEnd + 360)

        // Beat 3: Transition to Deliverables and stamp artifact/PR links in on the right.
        const deliverablesAt = mapEnd + 1650
        tl.call(() => {
          const list = root.querySelector<HTMLElement>("[data-up-findings-list]")
          if (list) delete list.dataset.upSpotlight
          if (deliverablesCountEl) {
            deliverablesCountEl.textContent = deliverablesCountEl.dataset.upCountFinal ?? ""
          }
          switchTab("deliverables", true)
        }, deliverablesAt)

        // Hold cleanly on Deliverables for a beat so completion restores state gracefully.
        tl.add({t: 0}, {t: 1, duration: 900}, deliverablesAt + 450)
      })

      // Click handlers: tabs, replay, chain spotlight, leaf selection.
      root.addEventListener(
        "click",
        event => {
          const target = event.target
          if (!(target instanceof Element)) return

          const tabBtn = target.closest<HTMLButtonElement>("[data-up-tab-btn]")
          if (tabBtn) {
            const next = tabBtn.dataset.upTabBtn as TabName | undefined
            if (next && next !== this.activeTab) {
              cancelReplay()
              switchTab(next, byPointer(event))
            }
            return
          }

          if (target.closest("[data-up-replay]")) {
            if (this.replayTl) {
              cancelReplay()
            } else {
              scope.methods.replay()
            }
            return
          }

          const chainToggle = target.closest<HTMLButtonElement>("[data-up-chain-toggle]")
          if (chainToggle) {
            cancelReplay()
            const list = root.querySelector<HTMLElement>("[data-up-findings-list]")
            if (!list) return
            const nextOn = list.dataset.upSpotlight !== "true"
            const pointer = byPointer(event)
            if (pointer && !still(root)) {
              const layout = createLayout(list, {
                children: "[data-up-finding]",
                duration: 240,
                ease: EASE_IN_OUT,
              })
              this.findingsLayout = layout
              layout.update(() => {
                if (nextOn) list.dataset.upSpotlight = "true"
                else delete list.dataset.upSpotlight
              })
            } else {
              if (nextOn) list.dataset.upSpotlight = "true"
              else delete list.dataset.upSpotlight
            }
            chainToggle.setAttribute("aria-pressed", String(nextOn))
            drawChainBracket(nextOn && pointer)
            emitSignal({tab: "findings", focusX: 0.16, focusY: 0.42, pulse: nextOn ? 0.85 : 0.45})
            return
          }

          // Clicking a leaf card highlights it and updates the inspector footer cleanly.
          const leafBtn = target.closest<HTMLButtonElement>("[data-up-leaf]")
          if (leafBtn) {
            if (this.replayTl) cancelReplay()
            for (const el of root.querySelectorAll<HTMLButtonElement>("[data-up-leaf]")) {
              el.setAttribute("aria-pressed", String(el === leafBtn))
            }
            const inspector = root.querySelector<HTMLElement>("[data-up-inspector]")
            if (inspector) {
              const idEl = inspector.querySelector<HTMLElement>("[data-up-insp-id]")
              const detailEl = inspector.querySelector<HTMLElement>("[data-up-insp-detail]")
              const badgeEl = inspector.querySelector<HTMLElement>("[data-up-insp-badge]")
              if (idEl) idEl.textContent = leafBtn.dataset.upLeafId ?? ""
              if (detailEl) detailEl.textContent = leafBtn.dataset.upLeafDetail ?? ""
              if (badgeEl) {
                badgeEl.textContent = leafBtn.dataset.upLeafBadge ?? ""
                badgeEl.dataset.upState = leafBtn.dataset.upState ?? "improved"
              }
            }
            const stageRect = root.getBoundingClientRect()
            const leafRect = leafBtn.getBoundingClientRect()
            if (stageRect.width > 0 && stageRect.height > 0) {
              emitSignal({
                tab: "map",
                focusX: (leafRect.left + leafRect.width / 2 - stageRect.left) / stageRect.width,
                focusY: (leafRect.top + leafRect.height / 2 - stageRect.top) / stageRect.height,
                pulse: 0.72,
              })
            }
          }
        },
        signal,
      )

      // Keyboard arrow navigation across the 3 floating stage tabs.
      tablist?.addEventListener(
        "keydown",
        event => {
          if (event.key !== "ArrowLeft" && event.key !== "ArrowRight" && event.key !== "Home" && event.key !== "End") {
            return
          }
          const list = tabs()
          const current = list.indexOf(document.activeElement as HTMLButtonElement)
          if (current === -1) return
          event.preventDefault()
          const nextIdx =
            event.key === "Home"
              ? 0
              : event.key === "End"
                ? list.length - 1
                : (current + (event.key === "ArrowRight" ? 1 : -1) + list.length) % list.length
          const nextBtn = list[nextIdx]
          const nextTab = nextBtn?.dataset.upTabBtn as TabName | undefined
          if (nextBtn && nextTab) {
            cancelReplay()
            nextBtn.focus()
            switchTab(nextTab, false)
          }
        },
        signal,
      )

      // Keep wires, pill indicator, and chain bracket synced across layout resizes.
      const ro = new ResizeObserver(() => {
        placePill(this.activeTab, false)
        if (this.activeTab === "map") drawTreeWires(false)
        if (this.activeTab === "findings") drawChainBracket(false)
      })
      ro.observe(root)

      this.syncWires = () => {
        placePill(this.activeTab, false)
        if (this.activeTab === "map") drawTreeWires(false)
        if (this.activeTab === "findings") drawChainBracket(false)
      }
      this.cancelReplay = cancelReplay

      // Initial layout pass on next paint (server DOM is already visible & readable).
      requestAnimationFrame(() => {
        placePill(this.activeTab, false)
        drawTreeWires(false)
        drawChainBracket(false)
      })

      return () => {
        cancelReplay()
        this.findingsLayout?.revert()
        events.abort()
        ro.disconnect()
      }
    })
  },

  updated(this: UpliftProcessHook) {
    // When LiveView switches the selected skill or lane, cancel any stale replay and redraw wires cleanly.
    this.cancelReplay?.()
    requestAnimationFrame(() => this.syncWires?.())
  },

  destroyed(this: UpliftProcessHook) {
    this.cancelReplay?.()
    this.scope?.revert()
  },
}

type FieldHook = Hook & {
  el: HTMLElement
  island?: CanvasIslandController
}

/**
 * Demand-rendered vgpu 0.6.0 WebGPU canvas backing `.up-stage`.
 * Listens for `up:signal` events from its parent `UpliftProcess` workbench and
 * pointer motion on desktop hover, settling to 0% GPU work at rest.
 */
export const UpliftProcessField: Hook = {
  mounted(this: FieldHook) {
    const root = this.el
    const host = root.closest<HTMLElement>("[data-up-root]") ?? root

    this.island = createCanvasIsland<UpliftFieldRenderer>(
      root,
      {},
      {
        canvasSelector: "[data-uplift-canvas]",
        readyFlag: "upliftGpuReady",
        motionSensitive: true,
        continuous: false,
        maxDevicePixelRatio: 1.5,
        browserLoad: async (canvas, size, onDeviceLost) => {
          const {createUpliftFieldRenderer} = await import("./field_renderer")
          const initialTab = (host.dataset.upTab as TabName) || "map"
          const [fx, fy] = TAB_FOCUS[initialTab] ?? TAB_FOCUS.map
          return createUpliftFieldRenderer(canvas, size, onDeviceLost, {
            palette: readPalette(root),
            mode: TAB_INDEX[initialTab] ?? 0,
            focusX: fx,
            focusY: fy,
          })
        },
        interact({canvas, renderer, nudge, onReady}) {
          const events = new AbortController()
          const passive = {passive: true, signal: events.signal}

          const syncPalette = () => {
            renderer()?.setPalette(readPalette(root))
            nudge()
          }

          onReady(syncPalette)

          host.addEventListener(
            "up:signal",
            (event: Event) => {
              const detail = (event as CustomEvent<SignalDetail>).detail ?? {}
              const current = renderer()
              if (!current) return
              if (detail.tab !== undefined) current.setMode(TAB_INDEX[detail.tab] ?? 0)
              if (detail.focusX !== undefined && detail.focusY !== undefined) {
                current.setFocus(detail.focusX, detail.focusY, detail.pulse ?? 0.72)
              }
              nudge()
            },
            {signal: events.signal},
          )

          host.addEventListener(
            "pointermove",
            (event: PointerEvent) => {
              if (event.pointerType !== "mouse") return
              const rect = canvas().getBoundingClientRect()
              if (rect.width <= 0 || rect.height <= 0) return
              const x = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))
              const y = Math.min(1, Math.max(0, (event.clientY - rect.top) / rect.height))
              renderer()?.setPointer([x, y])
              nudge()
            },
            passive,
          )

          host.addEventListener(
            "pointerleave",
            () => {
              renderer()?.setPointer(null)
              nudge()
            },
            passive,
          )

          const stopTheme = watchTheme(syncPalette)

          return () => {
            events.abort()
            stopTheme()
          }
        },
      },
    )
    this.island.mount()
  },
  disconnected(this: FieldHook) {
    this.island?.pause()
  },
  reconnected(this: FieldHook) {
    this.island?.resume()
  },
  destroyed(this: FieldHook) {
    this.island?.destroy()
  },
}
