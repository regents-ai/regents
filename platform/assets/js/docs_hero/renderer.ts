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
const MODE_EASE = 0.2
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
    let compact = canvas.clientWidth <= 740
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
        compact: compact ? 1 : 0,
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
        compact = canvas.clientWidth <= 740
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

        const px = dampValue(pointerNow.x, pointerTarget.x, POINTER_EASE, snap || paused)
        pointerNow.x = px.value
        const py = dampValue(pointerNow.y, pointerTarget.y, POINTER_EASE, snap || paused)
        pointerNow.y = py.value
        const pp = dampValue(pointerNow.presence, pointerTarget.presence, POINTER_EASE, snap || paused)
        pointerNow.presence = pp.value
        if (px.moved || py.moved || pp.moved) moved = true

        const dm = dampValue(modeNow, modeTarget, MODE_EASE, snap || paused)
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

// Keep the same console visible on older browsers. Only the moving grains
// and channel lights need to be painted over the server-rendered still.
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

  let compact = canvas.clientWidth <= 740
  const particles = Array.from({length: 1200}, (_, i) => {
    const seed = Math.sin(i * 127.1) * 43758.5453
    const depth = seed - Math.floor(seed)
    return {
      depth,
      phase: (i * 0.618034) % 1,
      speed: 0.46 + 0.28 * depth,
      offset: 0.34 + 0.78 * ((i * 0.414214) % 1),
    }
  })

  const draw = () => {
    if (!ctx || disposed) return
    const rail = compact ? 0.247 : 0.145
    const horizon = height * (compact ? 0.57 : 0.715)
    const top = compact ? 0.58 : 0.69
    const tail = mode === "techtree" ? "#84F6CA" : mode === "protocols" ? "#74CFFF" : "#D0BBFF"
    ctx.clearRect(0, 0, width, height)
    for (const {depth, phase, speed, offset} of particles) {
      const y = (phase + time * speed) % 1
      const rise = Math.sqrt(1 - y)
      const edge = top - (top - rail - 0.014) * Math.exp(-4.8 * rise) - 0.036 * y * y
      const x = edge + offset * ((compact ? 0.36 : 0.295) + 0.1 * y * y)
      const focus = pointerPresence * Math.max(0, 1 - Math.abs(x - pointerX) * 6)
      const size = Math.max(1, (0.8 + 2.4 * depth) * width / 910)
      ctx.fillStyle = depth > 0.55 ? "#FFFFFF" : tail
      ctx.globalAlpha = Math.min(1, (0.2 + depth * 0.53 + focus * 0.3) * rise * 1.4)
      ctx.fillRect(x * width, y * horizon, size, size)
    }
    ctx.fillStyle = "#FF5C24"
    for (let channel = 0; channel < 6; channel++) {
      const row = Math.floor(time * 5 + channel * 7) % 16
      ctx.globalAlpha = 0.4 + 0.4 * Math.sin(time * 6 + channel)
      ctx.fillRect(rail * width * (0.07 + channel * 0.145), horizon * (0.24 + row * 0.04), rail * width * 0.07, 2)
    }
    ctx.globalAlpha = 1
  }

  return {
    resize(nextWidth, nextHeight) {
      if (disposed || (nextWidth === width && nextHeight === height)) return
      width = nextWidth
      height = nextHeight
      compact = canvas.clientWidth <= 740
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
