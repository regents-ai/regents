import type {Hook} from "../hook_composition"

type ArchGroup = {
  id: string
  name: string
  count: number
  lines: number
  files: number
}

type ArchModule = {
  id: string
  label: string
  group: string
  repo: string
  files: number
  lines: number
  summary: string
  sampleFiles: string[]
  x: number
  y: number
  w: number
  h: number
  usesCommon: boolean
  hero: boolean
}

type ArchClientHost = {
  id: string
  label: string
  sub: string
  x: number
  y: number
  w: number
  h: number
  targets: string[]
}

type ArchEdge = {
  from: string
  to: string
  note: string
  refFiles: number
  scannedHits: number
  implied: boolean
  impliedBy: string[] | null
  isClient?: boolean
}

type ArchCommon = {
  id: string
  label: string
  lines: number
  files: number
  referencedByCount: number
  totalOtherProjects: number
  referencedBy: string[]
  summary: string
  sampleFiles: string[]
}

type ArchSnapshot = {
  summary: {
    maxModuleLines: number
    longestChain: string[]
  }
  common: ArchCommon
  groups: ArchGroup[]
  modules: ArchModule[]
  clientHosts: ArchClientHost[]
  edges: ArchEdge[]
}

type EdgeItem = {
  edge: ArchEdge
  g: SVGGElement
  visPath: SVGPathElement
}

type NodeBadge = {
  badgeG: SVGGElement
  badgeText: SVGTextElement
}

type ArchHookState = Hook & {
  el: HTMLElement
  pushEvent(event: string, payload: Record<string, unknown>): void
  syncView?: () => void
  disposeArch?: () => void
}

const SVG_NS = "http://www.w3.org/2000/svg"

const GROUP_BOXES = [
  {id: "surfaces", label: "SURFACES & ENTRYPOINTS", x: 14, y: 16, w: 1148, h: 186},
  {id: "skill_env", label: "SKILL & ENV UPLIFT", x: 22, y: 310, w: 388, h: 294},
  {id: "model_rl", label: "MODEL & RL TRAINING", x: 418, y: 310, w: 378, h: 294},
  {id: "epistemic", label: "EPISTEMIC & YUKON", x: 804, y: 310, w: 358, h: 294},
  {id: "foundations", label: "FOUNDATIONS & COMPUTE", x: 22, y: 622, w: 1140, h: 154},
  {id: "diagnostics", label: "VERIFICATION & SAFETY", x: 1184, y: 16, w: 204, h: 394},
] as const

function fmtLoc(n: number): string {
  if (n >= 1000) {
    const k = n / 1000
    return `${k >= 10 ? Math.round(k) : k.toFixed(1).replace(/\.0$/, "")}k`
  }
  return String(n)
}

function svgEl<K extends keyof SVGElementTagNameMap>(
  tag: K,
  attrs: Record<string, string | number> = {},
  text?: string,
): SVGElementTagNameMap[K] {
  const node = document.createElementNS(SVG_NS, tag)
  for (const [k, v] of Object.entries(attrs)) {
    node.setAttribute(k, String(v))
  }
  if (text !== undefined) node.textContent = text
  return node
}

function roundedOrthoPath(pts: Array<[number, number]>, radius = 6): string {
  if (pts.length < 2) return ""
  const clean: Array<[number, number]> = [pts[0]]
  for (let i = 1; i < pts.length; i++) {
    const prev = clean[clean.length - 1]
    if (Math.hypot(pts[i][0] - prev[0], pts[i][1] - prev[1]) > 0.5) {
      clean.push(pts[i])
    }
  }
  if (clean.length === 2) {
    return `M ${clean[0][0].toFixed(1)} ${clean[0][1].toFixed(1)} L ${clean[1][0].toFixed(1)} ${clean[1][1].toFixed(1)}`
  }
  let d = `M ${clean[0][0].toFixed(1)} ${clean[0][1].toFixed(1)}`
  for (let i = 1; i < clean.length - 1; i++) {
    const [x0, y0] = clean[i - 1]
    const [x1, y1] = clean[i]
    const [x2, y2] = clean[i + 1]
    const d1 = Math.hypot(x1 - x0, y1 - y0)
    const d2 = Math.hypot(x2 - x1, y2 - y1)
    const r = Math.min(radius, d1 * 0.45, d2 * 0.45)
    const ax = x1 - ((x1 - x0) / d1) * r
    const ay = y1 - ((y1 - y0) / d1) * r
    const bx = x1 + ((x2 - x1) / d2) * r
    const by = y1 + ((y2 - y1) / d2) * r
    d += ` L ${ax.toFixed(1)} ${ay.toFixed(1)} Q ${x1.toFixed(1)} ${y1.toFixed(1)} ${bx.toFixed(1)} ${by.toFixed(1)}`
  }
  const last = clean[clean.length - 1]
  d += ` L ${last[0].toFixed(1)} ${last[1].toFixed(1)}`
  return d
}

function curvedImpliedPath(src: ArchModule, dst: ArchModule, idx: number): string {
  const sx = src.x + src.w / 2
  const sy = src.y + src.h / 2
  const dx = dst.x + dst.w / 2
  const dy = dst.y + dst.h / 2
  const goingDown = dy >= sy
  const x1 = sx + ((idx % 5) - 2) * 8
  const y1 = goingDown ? src.y + src.h : src.y
  const x2 = dx + (((idx + 2) % 5) - 2) * 8
  const y2 = goingDown ? dst.y : dst.y + dst.h
  const mx = (x1 + x2) / 2
  const my = (y1 + y2) / 2
  const bend = (idx % 2 === 0 ? 1 : -1) * Math.min(68, 22 + Math.abs(x2 - x1) * 0.11)
  return `M ${x1.toFixed(1)} ${y1.toFixed(1)} Q ${(mx + bend).toFixed(1)} ${my.toFixed(1)} ${x2.toFixed(1)} ${y2.toFixed(1)}`
}

function routeDirectEdge(src: ArchModule, dst: ArchModule, edgeIdx: number): string {
  const jitter = ((edgeIdx % 7) - 3) * 3.2
  const sxC = src.x + src.w / 2
  const syC = src.y + src.h / 2
  const dxC = dst.x + dst.w / 2
  const dyC = dst.y + dst.h / 2

  if (Math.abs(syC - dyC) < 18) {
    const y = syC + ((edgeIdx % 3) - 1) * 4
    return dxC > sxC
      ? roundedOrthoPath([[src.x + src.w, y], [dst.x, y]])
      : roundedOrthoPath([[src.x, y], [dst.x + dst.w, y]])
  }

  if (dst.x >= 1180 && src.x + src.w < 1180) {
    const gutterX = 1172 + ((edgeIdx % 5) - 2) * 2.4
    const startY = src.y + src.h / 2 + ((edgeIdx % 3) - 1) * 4
    const endY = dst.y + dst.h / 2 + ((edgeIdx % 3) - 1) * 4
    if (src.y < 210) {
      const topBusY = 212 + (edgeIdx % 3) * 3
      return roundedOrthoPath([
        [sxC + jitter, src.y + src.h],
        [sxC + jitter, topBusY],
        [gutterX, topBusY],
        [gutterX, endY],
        [dst.x, endY],
      ])
    }
    if (src.y > 410) {
      const rowGapY = src.y - 16 - (edgeIdx % 3) * 3
      const gx = src.x < 410 ? 414 : src.x < 790 ? 799 : 1170
      const midBusY = 301 + ((edgeIdx % 4) - 1.5) * 2.6
      return roundedOrthoPath([
        [sxC + jitter, src.y],
        [sxC + jitter, rowGapY],
        [gx, rowGapY],
        [gx, midBusY],
        [gutterX, midBusY],
        [gutterX, endY],
        [dst.x, endY],
      ])
    }
    if (src.y > 300) {
      const midBusY = 301 + ((edgeIdx % 4) - 1.5) * 2.6
      return roundedOrthoPath([
        [sxC + jitter, src.y],
        [sxC + jitter, midBusY],
        [gutterX, midBusY],
        [gutterX, endY],
        [dst.x, endY],
      ])
    }
    return roundedOrthoPath([
      [src.x + src.w, startY],
      [gutterX, startY],
      [gutterX, endY],
      [dst.x, endY],
    ])
  }

  if (src.x >= 1180 && dst.x + dst.w < 1180) {
    const gutterX = 1170 + ((edgeIdx % 3) - 1) * 3
    const startY = src.y + src.h / 2
    const laneY = dst.y >= 620 ? 613 + (edgeIdx % 3) * 3 : 299 + (edgeIdx % 3) * 3
    return roundedOrthoPath([
      [src.x, startY],
      [gutterX, startY],
      [gutterX, laneY],
      [dxC + jitter, laneY],
      [dxC + jitter, dst.y],
    ])
  }

  if (src.y < 290 && dst.y >= 620) {
    const topY =
      src.y < 200 ? 212 + ((edgeIdx % 5) - 2) * 2.6 : 298 + ((edgeIdx % 4) - 1.5) * 2.6
    const botY = 612 + ((edgeIdx % 5) - 2) * 2.6
    const gutters = [11, 414, 799, 1168]
    let bestG = gutters[0]
    let bestCost = Number.POSITIVE_INFINITY
    for (const gx of gutters) {
      const cost = Math.abs(sxC - gx) + Math.abs(dxC - gx)
      if (cost < bestCost) {
        bestCost = cost
        bestG = gx
      }
    }
    const gx = bestG + ((edgeIdx % 3) - 1) * 2.4
    return roundedOrthoPath([
      [sxC + jitter, src.y + src.h],
      [sxC + jitter, topY],
      [gx, topY],
      [gx, botY],
      [dxC + jitter * 0.7, botY],
      [dxC + jitter * 0.7, dst.y],
    ])
  }

  if (dst.y > src.y + src.h - 4) {
    const x1 = sxC + jitter
    const x2 = dxC + jitter * 0.7
    if (dst.y >= 640 && src.y < 480) {
      const botY = 612 + ((edgeIdx % 5) - 2) * 2.6
      const gutters = [11, 414, 799, 1168]
      let bestG = gutters[0]
      let bestCost = Number.POSITIVE_INFINITY
      for (const gx of gutters) {
        const cost = Math.abs(sxC - gx) + Math.abs(dxC - gx) * 0.6
        if (cost < bestCost) {
          bestCost = cost
          bestG = gx
        }
      }
      const gx = bestG + ((edgeIdx % 3) - 1) * 2.4
      const outY = src.y + src.h + 12 + (edgeIdx % 3) * 3
      return roundedOrthoPath([
        [x1, src.y + src.h],
        [x1, outY],
        [gx, outY],
        [gx, botY],
        [x2, botY],
        [x2, dst.y],
      ])
    }
    let midY: number
    if (src.y < 200 && dst.y >= 220 && dst.y < 300) {
      midY = 213 + ((edgeIdx % 5) - 2) * 2.8
    } else if (src.y < 290 && dst.y >= 320 && dst.y < 600) {
      midY = 298 + ((edgeIdx % 5) - 2) * 2.8
    } else if (dst.y >= 640) {
      midY = 612 + ((edgeIdx % 5) - 2) * 2.8
    } else {
      midY = (src.y + src.h + dst.y) / 2 + ((edgeIdx % 3) - 1) * 4
    }
    if (Math.abs(x1 - x2) < 6) {
      return roundedOrthoPath([[x1, src.y + src.h], [x1, dst.y]])
    }
    return roundedOrthoPath([
      [x1, src.y + src.h],
      [x1, midY],
      [x2, midY],
      [x2, dst.y],
    ])
  }

  const x1 = sxC + jitter
  const x2 = dxC + jitter
  if (Math.abs(x1 - x2) < 12 && src.y - (dst.y + dst.h) < 120) {
    return roundedOrthoPath([[x1, src.y], [x1, dst.y + dst.h]])
  }
  if (src.y > 410 && dst.y < 410) {
    const gx = src.x > dst.x ? (dst.x < 410 ? 414 : 799) : src.x < 410 ? 414 : 799
    const exitY = src.y + src.h / 2
    const gapY = dst.y + dst.h + 18 + (edgeIdx % 3) * 3
    const startX = gx < sxC ? src.x : src.x + src.w
    return roundedOrthoPath([
      [startX, exitY],
      [gx, exitY],
      [gx, gapY],
      [x2, gapY],
      [x2, dst.y + dst.h],
    ])
  }
  const midY = (dst.y + dst.h + src.y) / 2 + ((edgeIdx % 3) - 1) * 4
  return roundedOrthoPath([
    [x1, src.y],
    [x1, midY],
    [x2, midY],
    [x2, dst.y + dst.h],
  ])
}

function parseList(raw: string | undefined): string[] {
  if (!raw) return []
  return raw
    .split(",")
    .map((s) => s.trim())
    .filter((s) => s.length > 0)
}

export const TechtreeArchitectureMap: Hook = {
  mounted(this: ArchHookState) {
    const root = this.el
    const snapshotEl = root.querySelector<HTMLElement>("#techtree-arch-snapshot")
    const svg = root.querySelector<SVGSVGElement>("#arch-svg")
    const matrixHost = root.querySelector<HTMLElement>("#arch-matrix-host")
    const tooltipEl = root.querySelector<HTMLElement>("#arch-edge-tooltip")
    const ttTitle = root.querySelector<HTMLElement>("#arch-tt-title")
    const ttBadge = root.querySelector<HTMLElement>("#arch-tt-badge")
    const ttNote = root.querySelector<HTMLElement>("#arch-tt-note")
    const ttPath = root.querySelector<HTMLElement>("#arch-tt-path")
    const ttFoot = root.querySelector<HTMLElement>("#arch-tt-foot")

    if (
      !snapshotEl?.dataset.snapshot ||
      !svg ||
      !matrixHost ||
      !tooltipEl ||
      !ttTitle ||
      !ttBadge ||
      !ttNote ||
      !ttPath ||
      !ttFoot
    ) {
      return
    }

    const data = JSON.parse(snapshotEl.dataset.snapshot) as ArchSnapshot
    const modById = new Map<string, ArchModule>(data.modules.map((m) => [m.id, m]))
    const edgeLookup = new Map<string, ArchEdge>(data.edges.map((e) => [`${e.from}->${e.to}`, e]))

    const nodeEls = new Map<string, SVGGElement>()
    const nodeBadges = new Map<string, NodeBadge>()
    const edgeEls: EdgeItem[] = []
    const clientHostEls: Array<{ch: ArchClientHost; g: SVGGElement}> = []
    let commonBarEl: SVGGElement | null = null

    let hoveredNode: string | null = null
    let hoveredGroup: string | null = null
    let playTimer: number | undefined
    let renderedMatrixKey = ""

    const listeners = new AbortController()
    const opts = {signal: listeners.signal}

    const positionTooltip = (clientX: number, clientY: number) => {
      if (tooltipEl.hidden) return
      const pad = 14
      const rect = tooltipEl.getBoundingClientRect()
      let left = clientX + 14
      let top = clientY + 14
      if (left + rect.width > window.innerWidth - pad) {
        left = Math.max(pad, clientX - rect.width - 14)
      }
      if (top + rect.height > window.innerHeight - pad) {
        top = Math.max(pad, clientY - rect.height - 14)
      }
      tooltipEl.style.left = `${left}px`
      tooltipEl.style.top = `${top}px`
    }

    const showEdgeTooltip = (edge: ArchEdge, clientX: number, clientY: number) => {
      ttTitle.textContent = `${edge.from} → ${edge.to}`
      ttBadge.hidden = !edge.implied
      ttNote.textContent = edge.note
      if (edge.implied && edge.impliedBy && edge.impliedBy.length > 0) {
        ttPath.textContent = `Also implied by: ${edge.impliedBy.join(" → ")}`
        ttPath.hidden = false
      } else {
        ttPath.hidden = true
      }
      const fLabel = edge.refFiles === 1 ? "1 file" : `${edge.refFiles} files`
      ttFoot.textContent =
        edge.scannedHits > 0 ? `${fLabel} referencing` : `${fLabel} (contract / RPC boundary)`
      tooltipEl.hidden = false
      positionTooltip(clientX, clientY)
    }

    const hideEdgeTooltip = () => {
      tooltipEl.hidden = true
    }

    const applyVisualState = () => {
      const showImplied = root.dataset.showImplied === "true"
      const pinnedNode = root.dataset.pinnedModule || null
      const pinnedGroup = root.dataset.pinnedGroup || null
      const showChain = root.dataset.showChain === "true"
      const activeTour = root.dataset.tour || null
      const activeStepNum = root.dataset.step || ""
      const stepModules = parseList(root.dataset.stepModules)
      const prevModules = parseList(root.dataset.prevModules)

      const focusNode = hoveredNode || pinnedNode
      const focusGroup = !focusNode ? hoveredGroup || pinnedGroup : null
      const focusTour = !focusNode && !focusGroup && activeTour && stepModules.length > 0
      const focusChain = !focusNode && !focusGroup && !focusTour && showChain

      const isFocused = Boolean(focusNode || focusGroup || focusTour || focusChain)
      svg.classList.toggle("is-focused", isFocused)

      for (const [id, g] of nodeEls.entries()) {
        g.classList.remove("is-active", "is-in", "is-out", "is-prev")
        const badge = nodeBadges.get(id)
        if (badge) badge.badgeG.style.display = "none"
      }
      for (const {g} of clientHostEls) {
        g.classList.remove("is-in")
      }
      if (commonBarEl) {
        commonBarEl.classList.remove("is-active", "is-out")
      }
      for (const item of edgeEls) {
        item.g.classList.remove("is-in", "is-out", "is-trace")
        const visible = !item.edge.implied || showImplied
        item.g.style.display = visible ? "" : "none"
        item.visPath.setAttribute("marker-end", "url(#arch-arr-muted)")
      }

      if (focusNode) {
        if (focusNode === data.common.id) {
          commonBarEl?.classList.add("is-active")
          for (const uid of data.common.referencedBy) {
            nodeEls.get(uid)?.classList.add("is-in")
          }
        } else {
          nodeEls.get(focusNode)?.classList.add("is-active")
          const mod = modById.get(focusNode)
          if (mod?.usesCommon) commonBarEl?.classList.add("is-out")
          for (const item of edgeEls) {
            const {edge, g, visPath} = item
            if (edge.from === focusNode) {
              g.style.display = ""
              g.classList.add("is-out")
              visPath.setAttribute("marker-end", "url(#arch-arr-out)")
              nodeEls.get(edge.to)?.classList.add("is-out")
            } else if (edge.to === focusNode) {
              g.style.display = ""
              g.classList.add("is-in")
              visPath.setAttribute("marker-end", "url(#arch-arr-in)")
              if (edge.isClient) {
                const ch = clientHostEls.find((c) => c.ch.id === edge.from)
                ch?.g.classList.add("is-in")
              } else {
                nodeEls.get(edge.from)?.classList.add("is-in")
              }
            }
          }
        }
      } else if (focusGroup) {
        for (const m of data.modules) {
          if (m.group === focusGroup) nodeEls.get(m.id)?.classList.add("is-active")
        }
        if (focusGroup === "foundations") commonBarEl?.classList.add("is-active")
        for (const item of edgeEls) {
          const s = modById.get(item.edge.from)
          const t = modById.get(item.edge.to)
          if (s && t && (s.group === focusGroup || t.group === focusGroup)) {
            if (!item.edge.implied || showImplied) {
              const out = s.group === focusGroup
              item.g.classList.add(out ? "is-out" : "is-in")
              item.visPath.setAttribute("marker-end", out ? "url(#arch-arr-out)" : "url(#arch-arr-in)")
            }
          }
        }
      } else if (focusTour) {
        const activeSet = new Set(stepModules)
        const prevSet = new Set(prevModules.filter((id) => !activeSet.has(id)))
        for (const mid of activeSet) {
          nodeEls.get(mid)?.classList.add("is-active")
          const badge = nodeBadges.get(mid)
          if (badge && activeStepNum) {
            badge.badgeText.textContent = `S${activeStepNum}`
            badge.badgeG.style.display = ""
          }
        }
        for (const mid of prevSet) {
          nodeEls.get(mid)?.classList.add("is-prev")
        }
        for (const item of edgeEls) {
          const {edge, g, visPath} = item
          const intraStep = activeSet.has(edge.from) && activeSet.has(edge.to)
          const handoff = prevSet.has(edge.from) && activeSet.has(edge.to)
          const reverseHandoff = activeSet.has(edge.from) && prevSet.has(edge.to)
          if (intraStep || handoff) {
            g.style.display = ""
            g.classList.add("is-trace")
            visPath.setAttribute("marker-end", "url(#arch-arr-tour)")
          } else if (reverseHandoff || (activeSet.has(edge.from) && !edge.implied)) {
            g.style.display = ""
            g.classList.add("is-out")
            visPath.setAttribute("marker-end", "url(#arch-arr-out)")
            const tgt = nodeEls.get(edge.to)
            if (tgt && !activeSet.has(edge.to) && !prevSet.has(edge.to)) {
              tgt.classList.add("is-out")
            }
          }
        }
      } else if (focusChain) {
        const chain = data.summary.longestChain
        for (const mid of chain) {
          nodeEls.get(mid)?.classList.add("is-active")
        }
        for (let i = 0; i < chain.length - 1; i++) {
          const u = chain[i]
          const v = chain[i + 1]
          for (const item of edgeEls) {
            if (item.edge.from === u && item.edge.to === v) {
              item.g.style.display = ""
              item.g.classList.add("is-trace")
              item.visPath.setAttribute("marker-end", "url(#arch-arr-tour)")
            }
          }
        }
      }
    }

    const renderSvg = () => {
      svg.replaceChildren()
      nodeEls.clear()
      nodeBadges.clear()
      edgeEls.length = 0
      clientHostEls.length = 0

      const defs = svgEl("defs")
      const markerSpecs: Array<[string, string]> = [
        ["arch-arr-muted", "arch-marker--muted"],
        ["arch-arr-out", "arch-marker--out"],
        ["arch-arr-in", "arch-marker--in"],
        ["arch-arr-tour", "arch-marker--tour"],
      ]
      for (const [id, cls] of markerSpecs) {
        const marker = svgEl("marker", {
          id,
          class: cls,
          viewBox: "0 0 8 8",
          refX: 7,
          refY: 4,
          markerWidth: 5.5,
          markerHeight: 5.5,
          orient: "auto",
        })
        marker.appendChild(svgEl("path", {d: "M 0 1 L 7.5 4 L 0 7 Z"}))
        defs.appendChild(marker)
      }
      svg.appendChild(defs)

      // Layer 1: Group containers
      const groupsLayer = svgEl("g", {class: "arch-layer-groups"})
      for (const box of GROUP_BOXES) {
        const g = svgEl("g", {class: "arch-group-box", "data-group": box.id})
        g.appendChild(
          svgEl("rect", {
            class: "arch-group-box__rect",
            x: box.x,
            y: box.y,
            width: box.w,
            height: box.h,
            rx: 10,
          }),
        )
        g.appendChild(
          svgEl(
            "text",
            {class: "arch-group-box__label", x: box.x + 12, y: box.y + 19},
            box.label,
          ),
        )
        groupsLayer.appendChild(g)
      }
      svg.appendChild(groupsLayer)

      // Layer 2: Edges
      const edgesLayer = svgEl("g", {class: "arch-layer-edges"})
      data.edges.forEach((edge, idx) => {
        const src = modById.get(edge.from)
        const dst = modById.get(edge.to)
        if (!src || !dst) return

        const g = svgEl("g", {
          class: `arch-edge ${edge.implied ? "arch-edge--implied" : "arch-edge--direct"}`,
          "data-from": edge.from,
          "data-to": edge.to,
        })
        const d = edge.implied ? curvedImpliedPath(src, dst, idx) : routeDirectEdge(src, dst, idx)
        const visPath = svgEl("path", {
          class: "arch-edge__path",
          d,
          "marker-end": "url(#arch-arr-muted)",
        })
        const hitPath = svgEl("path", {class: "arch-edge__hit", d})
        g.appendChild(visPath)
        g.appendChild(hitPath)

        hitPath.addEventListener(
          "mouseenter",
          (ev) => {
            g.classList.add("is-hovered")
            visPath.setAttribute("marker-end", "url(#arch-arr-out)")
            showEdgeTooltip(edge, ev.clientX, ev.clientY)
          },
          opts,
        )
        hitPath.addEventListener("mousemove", (ev) => positionTooltip(ev.clientX, ev.clientY), opts)
        hitPath.addEventListener(
          "mouseleave",
          () => {
            g.classList.remove("is-hovered")
            applyVisualState()
            hideEdgeTooltip()
          },
          opts,
        )

        edgesLayer.appendChild(g)
        edgeEls.push({edge, g, visPath})
      })

      for (const ch of data.clientHosts) {
        for (const targetId of ch.targets) {
          const dst = modById.get(targetId)
          if (!dst) continue
          const g = svgEl("g", {
            class: "arch-edge arch-edge--client",
            "data-from": ch.id,
            "data-to": targetId,
          })
          const d = roundedOrthoPath(
            [
              [ch.x + ch.w / 2, ch.y],
              [ch.x + ch.w / 2, ch.y - 10],
              [dst.x + dst.w / 2, ch.y - 10],
              [dst.x + dst.w / 2, dst.y + dst.h],
            ],
            5,
          )
          const visPath = svgEl("path", {
            class: "arch-edge__path",
            d,
            "marker-end": "url(#arch-arr-muted)",
          })
          g.appendChild(visPath)
          edgesLayer.appendChild(g)
          edgeEls.push({
            edge: {
              from: ch.id,
              to: targetId,
              note: ch.sub,
              refFiles: 1,
              scannedHits: 0,
              implied: false,
              impliedBy: null,
              isClient: true,
            },
            g,
            visPath,
          })
        }
      }
      svg.appendChild(edgesLayer)

      // Layer 3: External Client Hosts
      const hostsLayer = svgEl("g", {class: "arch-layer-hosts"})
      for (const ch of data.clientHosts) {
        const g = svgEl("g", {class: "arch-client-host", "data-id": ch.id})
        g.appendChild(
          svgEl("rect", {
            class: "arch-client-host__rect",
            x: ch.x,
            y: ch.y,
            width: ch.w,
            height: ch.h,
            rx: 7,
          }),
        )
        g.appendChild(
          svgEl("text", {class: "arch-client-host__title", x: ch.x + 11, y: ch.y + 21}, ch.label),
        )
        g.appendChild(
          svgEl("text", {class: "arch-client-host__sub", x: ch.x + 11, y: ch.y + 39}, ch.sub),
        )
        hostsLayer.appendChild(g)
        clientHostEls.push({ch, g})
      }
      svg.appendChild(hostsLayer)

      // Layer 4: 34 Module Cards
      const nodesLayer = svgEl("g", {class: "arch-layer-nodes"})
      const maxModLines = Math.max(1, data.summary.maxModuleLines)
      for (const m of data.modules) {
        const g = svgEl("g", {
          class: `arch-node${m.hero ? " arch-node--hero" : ""}`,
          "data-id": m.id,
          "data-group": m.group,
          tabindex: "0",
          role: "button",
          "aria-label": `${m.label}, ${fmtLoc(m.lines)} lines`,
        })

        g.appendChild(
          svgEl("rect", {
            class: "arch-node__rect",
            x: m.x,
            y: m.y,
            width: m.w,
            height: m.h,
            rx: 7,
          }),
        )

        if (!m.hero) {
          g.appendChild(
            svgEl("rect", {
              class: "arch-node__stripe",
              x: m.x + 1,
              y: m.y + 6,
              width: 3.5,
              height: m.h - 12,
              rx: 1.75,
            }),
          )
        }

        g.appendChild(
          svgEl("text", {class: "arch-node__title", x: m.x + 13, y: m.y + 22}, m.label),
        )

        const trackX = m.x + 13
        const trackY = m.y + 35
        const trackW = Math.max(46, m.w - 76)
        const ratio = Math.max(0.06, Math.sqrt(m.lines / maxModLines))

        g.appendChild(
          svgEl("rect", {
            class: "arch-node__bar-track",
            x: trackX,
            y: trackY,
            width: trackW,
            height: 3.5,
            rx: 1.75,
          }),
        )
        g.appendChild(
          svgEl("rect", {
            class: "arch-node__bar-fill",
            x: trackX,
            y: trackY,
            width: Math.max(5, trackW * ratio),
            height: 3.5,
            rx: 1.75,
          }),
        )
        g.appendChild(
          svgEl("text", {class: "arch-node__loc", x: trackX + trackW + 7, y: m.y + 40}, fmtLoc(m.lines)),
        )

        if (m.usesCommon) {
          g.appendChild(
            svgEl("circle", {
              class: "arch-node__common-dot",
              cx: m.x + m.w - 11,
              cy: m.y + 37,
              r: 2.5,
            }),
          )
        }

        // Hidden-by-default step pill badge (shown during guided tour)
        const badgeG = svgEl("g", {class: "arch-node__badge"})
        badgeG.style.display = "none"
        badgeG.appendChild(
          svgEl("rect", {
            class: "arch-node__badge-bg",
            x: m.x + m.w - 28,
            y: m.y - 7,
            width: 24,
            height: 15,
            rx: 7.5,
          }),
        )
        const badgeText = svgEl(
          "text",
          {
            class: "arch-node__badge-text",
            x: m.x + m.w - 16,
            y: m.y + 4,
            "text-anchor": "middle",
          },
          "S1",
        )
        badgeG.appendChild(badgeText)
        g.appendChild(badgeG)
        nodeBadges.set(m.id, {badgeG, badgeText})

        g.addEventListener(
          "mouseenter",
          () => {
            hoveredNode = m.id
            applyVisualState()
          },
          opts,
        )
        g.addEventListener(
          "mouseleave",
          () => {
            if (hoveredNode === m.id) hoveredNode = null
            applyVisualState()
          },
          opts,
        )
        g.addEventListener(
          "click",
          (ev) => {
            ev.stopPropagation()
            this.pushEvent("pin_module", {module: m.id})
          },
          opts,
        )
        g.addEventListener(
          "keydown",
          (ev) => {
            if (ev.key === "Enter" || ev.key === " ") {
              ev.preventDefault()
              this.pushEvent("pin_module", {module: m.id})
            }
          },
          opts,
        )

        nodesLayer.appendChild(g)
        nodeEls.set(m.id, g)
      }
      svg.appendChild(nodesLayer)

      // Layer 5: Contracts & Shared Schemas bar
      const commonG = svgEl("g", {
        class: "arch-common-bar",
        tabindex: "0",
        role: "button",
        "aria-label": `${data.common.label}, ${fmtLoc(data.common.lines)} lines`,
      })
      commonG.appendChild(
        svgEl("rect", {
          class: "arch-common-bar__rect",
          x: 34,
          y: 732,
          width: 1116,
          height: 34,
          rx: 6,
        }),
      )
      commonG.appendChild(
        svgEl("text", {class: "arch-common-bar__title", x: 48, y: 753}, data.common.label),
      )
      commonG.appendChild(
        svgEl(
          "text",
          {class: "arch-common-bar__sub", x: 242, y: 753},
          `${fmtLoc(data.common.lines)} lines, referenced directly by ${data.common.referencedByCount} of ${data.common.totalOtherProjects} modules`,
        ),
      )
      commonG.addEventListener(
        "mouseenter",
        () => {
          hoveredNode = data.common.id
          applyVisualState()
        },
        opts,
      )
      commonG.addEventListener(
        "mouseleave",
        () => {
          if (hoveredNode === data.common.id) hoveredNode = null
          applyVisualState()
        },
        opts,
      )
      commonG.addEventListener(
        "click",
        (ev) => {
          ev.stopPropagation()
          this.pushEvent("pin_module", {module: data.common.id})
        },
        opts,
      )
      commonG.addEventListener(
        "keydown",
        (ev) => {
          if (ev.key === "Enter" || ev.key === " ") {
            ev.preventDefault()
            this.pushEvent("pin_module", {module: data.common.id})
          }
        },
        opts,
      )
      svg.appendChild(commonG)
      commonBarEl = commonG

      svg.addEventListener(
        "click",
        () => {
          if (
            root.dataset.pinnedModule ||
            root.dataset.pinnedGroup ||
            root.dataset.tour ||
            root.dataset.showChain === "true"
          ) {
            this.pushEvent("clear_focus", {})
          }
        },
        opts,
      )
    }

    const renderMatrix = () => {
      const groupFilter = root.dataset.matrixGroup || "all"
      const showImplied = root.dataset.matrixImplied !== "false"
      const key = `${groupFilter}:${showImplied}`
      if (renderedMatrixKey === key) return
      renderedMatrixKey = key

      const mods =
        groupFilter === "all"
          ? data.modules
          : data.modules.filter((m) => m.group === groupFilter)

      const table = document.createElement("table")
      table.className = "arch-matrix-table"
      const thead = document.createElement("thead")
      const headRow = document.createElement("tr")
      const corner = document.createElement("th")
      corner.textContent = "From \\ To"
      corner.className = "arch-matrix-row-head"
      headRow.appendChild(corner)

      mods.forEach((m, colIdx) => {
        const th = document.createElement("th")
        th.className = "arch-matrix-col"
        th.dataset.col = String(colIdx)
        th.title = `Inspect ${m.label} on map`
        const span = document.createElement("span")
        span.className = "arch-matrix-col__label"
        span.textContent = m.label
        th.appendChild(span)
        th.addEventListener("click", () => this.pushEvent("inspect_module", {module: m.id}))
        headRow.appendChild(th)
      })
      thead.appendChild(headRow)
      table.appendChild(thead)

      const tbody = document.createElement("tbody")
      const cellGrid: HTMLTableCellElement[][] = []

      const clearCrosshair = () => {
        for (const row of cellGrid) {
          for (const c of row) c.classList.remove("is-crosshair")
        }
      }

      mods.forEach((src, rowIdx) => {
        const tr = document.createElement("tr")
        const th = document.createElement("th")
        th.className = "arch-matrix-row-head"
        th.textContent = src.label
        th.title = `Inspect ${src.label} on map`
        th.addEventListener("click", () => this.pushEvent("inspect_module", {module: src.id}))
        tr.appendChild(th)

        const rowCells: HTMLTableCellElement[] = []
        mods.forEach((dst, colIdx) => {
          const td = document.createElement("td")
          td.className = "arch-matrix-cell"
          if (src.id === dst.id) {
            const diag = document.createElement("span")
            diag.className = "arch-matrix-diag"
            diag.textContent = "·"
            td.appendChild(diag)
          } else {
            const edge = edgeLookup.get(`${src.id}->${dst.id}`)
            if (edge && (!edge.implied || showImplied)) {
              td.classList.add("is-edge")
              const dot = document.createElement("span")
              dot.className = edge.implied
                ? "arch-matrix-dot arch-matrix-dot--implied"
                : "arch-matrix-dot"
              td.appendChild(dot)
              td.addEventListener("mouseenter", (ev) => {
                for (let c = 0; c < mods.length; c++) cellGrid[rowIdx][c].classList.add("is-crosshair")
                for (let r = 0; r < mods.length; r++) cellGrid[r][colIdx].classList.add("is-crosshair")
                showEdgeTooltip(edge, ev.clientX, ev.clientY)
              })
              td.addEventListener("mousemove", (ev) => positionTooltip(ev.clientX, ev.clientY))
              td.addEventListener("mouseleave", () => {
                clearCrosshair()
                hideEdgeTooltip()
              })
              td.addEventListener("click", () => this.pushEvent("inspect_module", {module: src.id}))
            }
          }
          rowCells.push(td)
          tr.appendChild(td)
        })
        cellGrid.push(rowCells)
        tbody.appendChild(tr)
      })
      table.appendChild(tbody)
      matrixHost.replaceChildren(table)
    }

    const syncAutoPlay = () => {
      const shouldPlay =
        root.dataset.playing === "true" &&
        Boolean(root.dataset.tour) &&
        root.dataset.view === "map"
      if (shouldPlay && playTimer === undefined) {
        playTimer = window.setInterval(() => {
          this.pushEvent("tour_next", {})
        }, 3200)
      } else if (!shouldPlay && playTimer !== undefined) {
        window.clearInterval(playTimer)
        playTimer = undefined
      }
    }

    // Delegated hover on server-rendered GROUPS rows
    root.addEventListener(
      "pointerover",
      (ev) => {
        const target = ev.target instanceof Element ? ev.target : null
        const row = target?.closest<HTMLElement>("[data-arch-group-hover]")
        const gid = row?.dataset.archGroupHover || null
        if (gid !== hoveredGroup) {
          hoveredGroup = gid
          applyVisualState()
        }
      },
      opts,
    )
    root.addEventListener(
      "pointerleave",
      () => {
        if (hoveredGroup !== null) {
          hoveredGroup = null
          applyVisualState()
        }
      },
      opts,
    )

    // Keyboard shortcuts: / for search, Esc to clear, Left/Right while touring
    window.addEventListener(
      "keydown",
      (ev) => {
        const active = document.activeElement
        const typing =
          active instanceof HTMLInputElement ||
          active instanceof HTMLTextAreaElement ||
          active instanceof HTMLSelectElement

        if (ev.key === "/" && !typing) {
          const input = root.querySelector<HTMLInputElement>("#arch-module-search")
          if (input) {
            ev.preventDefault()
            input.focus()
          }
          return
        }

        if (ev.key === "Escape") {
          if (
            root.dataset.pinnedModule ||
            root.dataset.pinnedGroup ||
            root.dataset.tour ||
            root.dataset.showChain === "true"
          ) {
            this.pushEvent("clear_focus", {})
          }
          return
        }

        if (!typing && root.dataset.tour && root.dataset.view === "map") {
          if (ev.key === "ArrowRight") {
            ev.preventDefault()
            this.pushEvent("tour_next", {})
          } else if (ev.key === "ArrowLeft") {
            ev.preventDefault()
            this.pushEvent("tour_prev", {})
          }
        }
      },
      opts,
    )

    renderSvg()

    this.syncView = () => {
      applyVisualState()
      if (root.dataset.view === "matrix") {
        renderMatrix()
      }
      syncAutoPlay()
    }

    this.disposeArch = () => {
      if (playTimer !== undefined) {
        window.clearInterval(playTimer)
        playTimer = undefined
      }
      hideEdgeTooltip()
      listeners.abort()
    }

    this.syncView()
  },

  updated(this: ArchHookState) {
    this.syncView?.()
  },

  destroyed(this: ArchHookState) {
    this.disposeArch?.()
  },
}
