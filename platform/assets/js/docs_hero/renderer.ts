/**
 * Lazy-loaded `vgpu 0.6.0` WebGPU renderer for the Docs homepage central hero,
 * with a deterministic Canvas 2D fallback when WebGPU is unavailable.
 *
 * Conforms strictly to `IslandRenderer` from `../canvas_island`:
 * - Zero private `requestAnimationFrame` loops, zero `IntersectionObserver`s,
 *   and zero reduced-motion listeners (`createCanvasIsland` owns lifecycle).
 * - Compiles the WGSL pipeline once with `await shader.compile(stage)`.
 */
import type {IslandRenderer} from "../canvas_island"

export type DocsHeroMode = "all" | "cloak" | "techtree" | "protocols"

export type DocsHeroRendererOptions = {
  mode: DocsHeroMode
  paused: boolean
}

export type DocsHeroRenderer = IslandRenderer & {
  point(at: readonly [number, number] | null): void
  setMode(mode: DocsHeroMode): void
  setPaused(paused: boolean): void
}

const POINTER_EASE = 0.14
const MODE_EASE = 0.12
const EPSILON = 0.0015
const MAX_DT_SECONDS = 0.05

function modeScalar(mode: DocsHeroMode): number {
  if (mode === "cloak") return 1
  if (mode === "techtree") return 2
  if (mode === "protocols") return 3
  return 0
}

function dampValue(
  current: number,
  target: number,
  rate: number,
  snap: boolean,
): {value: number; moved: boolean} {
  const gap = target - current
  if (gap === 0) return {value: current, moved: false}
  if (snap || Math.abs(gap) < EPSILON) return {value: target, moved: true}
  return {value: current + gap * rate, moved: true}
}

async function createWebGpuRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  options: DocsHeroRendererOptions,
): Promise<DocsHeroRenderer> {
  const [{effect, frame, init, surface}, {prepareDocsSpectralPrism}] = await Promise.all([
    import("vgpu"),
    import("./spectral_prism.wgsl"),
  ])

  const gpu = await init()
  let disposed = false
  void gpu.lost.then(() => {
    if (!disposed) onDeviceLost()
  })

  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined

  try {
    stage = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "opaque",
      label: "docs-spectral-prism",
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    let time = 1.8
    let lastTickMs: number | undefined
    let paused = options.paused
    let dirty = true

    const pointerNow = {x: 0.62, y: 0.42, presence: 0}
    const pointerTarget = {x: 0.62, y: 0.42, presence: 0}

    let modeNow = modeScalar(options.mode)
    let modeTarget = modeNow

    const buildUniforms = () => ({
      params: {
        viewport: [width, height],
        time,
        presence: pointerNow.presence,
        pointer: [pointerNow.x, pointerNow.y],
        mode: modeNow,
        compact: width < 720 ? 1 : 0,
      },
    })

    const shader = effect(gpu, prepareDocsSpectralPrism(), {
      label: "docs-spectral-prism.pass",
      set: buildUniforms(),
    })
    pass = shader
    await shader.compile(output)

    return {
      resize(nextWidth, nextHeight) {
        if (disposed || (nextWidth === width && nextHeight === height)) return
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
        dirty = true
      },

      point(at) {
        if (at) {
          pointerTarget.x = at[0]
          pointerTarget.y = at[1]
          pointerTarget.presence = 1
        } else {
          pointerTarget.presence = 0
        }
        dirty = true
      },

      setMode(nextMode) {
        const next = modeScalar(nextMode)
        if (next === modeTarget) return
        modeTarget = next
        dirty = true
      },

      setPaused(nextPaused) {
        if (paused === nextPaused) return
        paused = nextPaused
        lastTickMs = undefined
        dirty = true
      },

      step(snap) {
        let moved = dirty
        dirty = false

        const px = dampValue(pointerNow.x, pointerTarget.x, POINTER_EASE, snap)
        pointerNow.x = px.value
        const py = dampValue(pointerNow.y, pointerTarget.y, POINTER_EASE, snap)
        pointerNow.y = py.value
        const pp = dampValue(pointerNow.presence, pointerTarget.presence, POINTER_EASE, snap)
        pointerNow.presence = pp.value
        if (px.moved || py.moved || pp.moved) moved = true

        const dm = dampValue(modeNow, modeTarget, MODE_EASE, snap)
        modeNow = dm.value
        if (dm.moved) moved = true

        if (!paused && !snap) {
          const now = performance.now()
          if (lastTickMs !== undefined) {
            const dt = Math.min(MAX_DT_SECONDS, Math.max(0, (now - lastTickMs) / 1000))
            time += dt
          }
          lastTickMs = now
          moved = true
        } else {
          lastTickMs = undefined
        }

        return moved
      },

      present() {
        if (disposed) return
        shader.set(buildUniforms())
        frame(gpu, current => current.pass(output, shader))
      },

      settled() {
        return disposed ? Promise.resolve() : gpu.settled()
      },

      dispose() {
        if (disposed) return
        disposed = true
        pass?.dispose()
        output.dispose()
        gpu.dispose()
      },
    }
  } catch (error) {
    disposed = true
    pass?.dispose()
    stage?.dispose()
    gpu.dispose()
    throw error
  }
}

/**
 * Crisp Canvas 2D fallback renderer for browsers without WebGPU hardware
 * adapters, preserving the exact obsidian console + sweeping crimson-gold-
 * white-violet spectral prism + crystalline shatter aesthetic.
 */
function createCanvas2dFallbackRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  options: DocsHeroRendererOptions,
): DocsHeroRenderer {
  const ctx = canvas.getContext("2d")
  let width = size[0]
  let height = size[1]
  canvas.width = width
  canvas.height = height

  let time = 1.8
  let lastTickMs: number | undefined
  let paused = options.paused
  let mode: DocsHeroMode = options.mode
  let pointerX = 0.62
  let pointerPresence = 0
  let dirty = true
  let disposed = false

  const draw = () => {
    if (!ctx || disposed || width <= 0 || height <= 0) return
    const compact = width < 720
    const railX = compact ? 0 : Math.round(width * 0.19)
    const horizonY = Math.round(height * (compact ? 0.7 : 0.66))

    // 1. Deep obsidian backdrop.
    ctx.fillStyle = "#040509"
    ctx.fillRect(0, 0, width, height)

    // 2. Left precision instrument rail.
    if (!compact && railX > 24) {
      ctx.fillStyle = "#080A12"
      ctx.fillRect(0, 0, railX, height)

      // Upper patch matrix ticks.
      const padX = Math.round(railX * 0.1)
      const cols = 4
      const rows = 9
      const cellW = (railX - padX * 2) / cols
      const cellH = (horizonY - 36) / rows
      for (let r = 0; r < rows; r += 1) {
        for (let c = 0; c < cols; c += 1) {
          const seed = Math.sin(r * 12.9898 + c * 78.233) * 43758.5453
          const frac = seed - Math.floor(seed)
          const pulse = 0.35 + 0.65 * Math.sin(time * (1.2 + frac) + r + c)
          ctx.fillStyle =
            frac > 0.85
              ? `rgba(249, 115, 22, ${0.4 + 0.5 * pulse})`
              : frac > 0.68
                ? `rgba(82, 229, 216, ${0.28 + 0.35 * pulse})`
                : `rgba(180, 192, 215, ${0.14 + 0.22 * pulse})`
          ctx.fillRect(
            padX + c * cellW + 3,
            18 + r * cellH + cellH * 0.4,
            Math.max(4, (cellW - 8) * (0.4 + 0.55 * frac)),
            3,
          )
        }
      }
      // Master accent bar at foot of upper rail.
      ctx.fillStyle = "rgba(249, 115, 22, 0.9)"
      ctx.fillRect(railX * 0.44, horizonY - 22, railX * 0.3, 6)

      // Lower chromatic spectral equalizer heatmap.
      const eqColors = [
        "#4B6BFF",
        "#6E88FF",
        "#F8CE46",
        "#E6D84A",
        "#EF4444",
        "#F97316",
        "#22C55E",
        "#15803D",
        "#A97BF0",
      ]
      const eqTop = horizonY + 14
      const eqH = height - eqTop - 14
      const rowH = eqH / eqColors.length
      eqColors.forEach((color, idx) => {
        const w =
          (railX - padX * 2) *
          (0.36 + 0.54 * (0.5 + 0.5 * Math.sin(time * (1.1 + idx * 0.19) + idx * 1.3)))
        ctx.fillStyle = color
        ctx.globalAlpha = 0.85
        ctx.fillRect(padX + 6, eqTop + idx * rowH + 2, w, Math.max(4, rowH - 4))
      })
      ctx.globalAlpha = 1
    }

    // 3. Sweeping spectral prism wave (upper right).
    const stageW = width - railX
    const slices = Math.max(48, Math.min(180, Math.round(horizonY / 3)))
    const violetHex =
      mode === "techtree" ? "#4ADE80" : mode === "protocols" ? "#60A5FA" : "#A97BF0"

    for (let i = 0; i < slices; i += 1) {
      const h = i / slices
      const y = horizonY - h * horizonY
      const sliceH = horizonY / slices + 1.2
      const sway = Math.sin(h * 5.2 - time * 0.85) * 0.009
      const ptrShift = (pointerX - 0.55) * 0.04 * pointerPresence * h
      const base = compact ? 0.42 : 0.54
      const span = compact ? 0.28 : 0.24
      const edgeU = base - 0.34 * Math.exp(-h * 7.8) + span * Math.pow(h, 0.56) * 0.46 + sway + ptrShift
      const tooth = (Math.sin(i * 1.9 + time * 4.5) * 0.5 + 0.5) * 8 * Math.min(1, h * 7)
      const xStart = railX + edgeU * stageW - tooth
      const bandW = stageW * (0.28 + 0.05 * h)

      const grad = ctx.createLinearGradient(xStart, y, xStart + bandW, y)
      grad.addColorStop(0, "rgba(185, 43, 28, 0.0)")
      grad.addColorStop(0.05, "#D9381E")
      grad.addColorStop(0.18, "#F97316")
      grad.addColorStop(0.36, "#FBBF24")
      grad.addColorStop(0.55, "#F8FAFC")
      grad.addColorStop(0.76, violetHex)
      grad.addColorStop(1, "rgba(124, 93, 242, 0.0)")

      ctx.fillStyle = grad
      ctx.fillRect(xStart, y - sliceH, bandW, sliceH)
    }

    // 4. Drifting crystalline diamond/square bokeh particles.
    const count = compact ? 90 : 180
    for (let i = 0; i < count; i += 1) {
      const s1 = Math.sin(i * 127.1) * 43758.5453
      const r1 = s1 - Math.floor(s1)
      const s2 = Math.sin(i * 269.5 + 11.3) * 43758.5453
      const r2 = s2 - Math.floor(s2)
      const h = (r2 + time * 0.03 * (0.4 + r1)) % 1
      const y = horizonY - h * horizonY
      const base = compact ? 0.42 : 0.54
      const span = compact ? 0.28 : 0.24
      const edgeU = base - 0.34 * Math.exp(-h * 7.8) + span * Math.pow(h, 0.56) * 0.46
      const spread = 0.15 + Math.pow(r1, 0.72) * 0.34
      const x = railX + (edgeU + spread) * stageW
      const sz = 2 + (1 - r1) * 5.5
      const alpha = (1 - r1 * 0.75) * (0.45 + 0.55 * Math.sin(time * 2.4 + i))

      ctx.save()
      ctx.translate(x, y)
      ctx.rotate(r1 * Math.PI * 0.5)
      ctx.fillStyle =
        r1 < 0.28
          ? `rgba(248, 250, 252, ${alpha})`
          : r1 < 0.72
            ? `rgba(176, 155, 255, ${alpha})`
            : `rgba(251, 191, 36, ${alpha * 0.8})`
      ctx.fillRect(-sz * 0.5, -sz * 0.5, sz, sz)
      ctx.restore()
    }

    // 5. Lower-right scrolling syntax-highlighted telemetry lines.
    const linePalette = ["#D84A4A", "#E8A845", "#48C988", "#5BC8EC", "#7F8CA3"]
    const lineCount = Math.max(8, Math.floor((height - horizonY - 12) / 8))
    const scrollOffset = (time * 12) % 8
    for (let row = 0; row < lineCount; row += 1) {
      const y = horizonY + 8 + row * 8 - scrollOffset
      if (y <= horizonY + 2 || y >= height - 4) continue
      const indent = ((row * 3) % 5) * 18 + 16
      let cursor = railX + indent
      const segs = 3 + (row % 5)
      for (let s = 0; s < segs; s += 1) {
        const segW = 14 + (((row + 1) * (s + 3) * 17) % 54)
        if (cursor + segW > width - 16) break
        ctx.fillStyle = linePalette[(row + s * 2) % linePalette.length]
        ctx.globalAlpha = 0.42 * (1 - (y - horizonY) / (height - horizonY))
        ctx.fillRect(cursor, y, segW, 2.5)
        cursor += segW + 8
      }
    }
    ctx.globalAlpha = 1

    // 6. Iridescent horizon seam + crisp 1px architectural hairline dividers.
    const seamGrad = ctx.createLinearGradient(railX, horizonY, width, horizonY)
    seamGrad.addColorStop(0, "rgba(169, 123, 240, 0.15)")
    seamGrad.addColorStop(0.45, "rgba(248, 250, 252, 0.85)")
    seamGrad.addColorStop(0.75, "rgba(169, 123, 240, 0.55)")
    seamGrad.addColorStop(1, "rgba(169, 123, 240, 0.0)")
    ctx.fillStyle = seamGrad
    ctx.fillRect(railX, horizonY - 1, width - railX, 2)

    ctx.fillStyle = "rgba(148, 163, 198, 0.32)"
    if (!compact) ctx.fillRect(railX, 0, 1, height)
    ctx.fillRect(0, horizonY, width, 1)
  }

  return {
    resize(nextWidth, nextHeight) {
      if (disposed || (nextWidth === width && nextHeight === height)) return
      width = nextWidth
      height = nextHeight
      canvas.width = width
      canvas.height = height
      dirty = true
    },
    point(at) {
      if (at) {
        pointerX = at[0]
        pointerPresence = 1
      } else {
        pointerPresence = 0
      }
      dirty = true
    },
    setMode(nextMode) {
      if (mode === nextMode) return
      mode = nextMode
      dirty = true
    },
    setPaused(nextPaused) {
      if (paused === nextPaused) return
      paused = nextPaused
      lastTickMs = undefined
      dirty = true
    },
    step(snap) {
      let moved = dirty
      dirty = false
      if (!paused && !snap) {
        const now = performance.now()
        if (lastTickMs !== undefined) {
          time += Math.min(MAX_DT_SECONDS, Math.max(0, (now - lastTickMs) / 1000))
        }
        lastTickMs = now
        moved = true
      } else {
        lastTickMs = undefined
      }
      return moved
    },
    present: draw,
    settled: () => Promise.resolve(),
    dispose() {
      disposed = true
    },
  }
}

export async function createDocsHeroRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  options: DocsHeroRendererOptions,
): Promise<DocsHeroRenderer> {
  if (typeof navigator !== "undefined" && Boolean(navigator.gpu)) {
    try {
      return await createWebGpuRenderer(canvas, size, onDeviceLost, options)
    } catch {
      // Fall back smoothly when a WebGPU adapter cannot be created (e.g. headless or software).
    }
  }
  return createCanvas2dFallbackRenderer(canvas, size, options)
}
