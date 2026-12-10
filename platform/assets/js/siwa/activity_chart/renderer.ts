/**
 * Lazy-loaded vgpu 0.6.0 renderer for `SiwaActivityChart`.
 *
 * Uses the page's single shared WebGPU device (`pageDevice`) and an immutable
 * 96-slot storage buffer (`vec4f` per day: `[verifiedNorm, refusedNorm, 0, 0]`).
 * Draws strictly on demand: smoothly eases bar heights when switching between
 * 30d and 90d series or moving the hover crosshair, then stops once settled.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"
import {effect, frame, initFromDevice, storage, surface, type Gpu} from "vgpu"

import type {IslandRenderer} from "../../canvas_island"
import {pageDevice} from "../../value_cards/page_device"
import type {SiwaGpuPalette} from "../palette"
import {siwaActivityChartWgsl} from "./shader"

export type ActivityBarDatum = {
  day: string
  verified: number
  refused: number
  agents: number
  verifiedNorm: number
  refusedNorm: number
}

export type SiwaActivityChartRenderer = IslandRenderer & {
  setSeries(items: readonly ActivityBarDatum[], jump?: boolean): void
  setHover(index: number | null): void
  paint(palette: SiwaGpuPalette): void
}

const MAX_BARS = 96
const EASE_BARS = 0.24
const EASE_HOVER = 0.28
const EPSILON = 0.0015

export async function createSiwaActivityChartRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  initialPalette: SiwaGpuPalette,
  initialSeries: readonly ActivityBarDatum[],
): Promise<SiwaActivityChartRenderer> {
  let disposed = false
  const onLost = () => {
    if (!disposed) onDeviceLost()
  }

  const shared = await pageDevice.join(onLost)
  let gpu: Gpu | undefined
  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined
  let barBuf: ReturnType<typeof storage> | undefined

  try {
    // Borrow the page's single WebGPU device via `initFromDevice` so `gpu.dispose()`
    // deterministically frees this chart's storage buffer, effect, and surface without
    // destroying the shared page device.
    gpu = await initFromDevice(shared.gpu.gpu)
    const chartGpu = gpu
    stage = surface(chartGpu, canvas, {
      autoResize: false,
      alphaMode: "premultiplied",
      clearColor: [0, 0, 0, 0],
      label: "siwa-activity-chart",
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    let palette = initialPalette

    const current = new Float32Array(MAX_BARS * 4)
    const target = new Float32Array(MAX_BARS * 4)
    let count = Math.max(1, Math.min(MAX_BARS, initialSeries.length))
    let latestIdx = -1

    const loadTarget = (items: readonly ActivityBarDatum[], jump: boolean) => {
      count = Math.max(1, Math.min(MAX_BARS, items.length))
      latestIdx = -1
      target.fill(0)
      for (let i = 0; i < count; i++) {
        const item = items[i]
        const ver = item ? Math.max(0, Math.min(1, item.verifiedNorm)) : 0
        const ref = item ? Math.max(0, Math.min(1, item.refusedNorm)) : 0
        target[i * 4] = ver
        target[i * 4 + 1] = ref
        if (ver > 0 || ref > 0) latestIdx = i
      }
      if (jump) current.set(target)
    }

    loadTarget(initialSeries, true)

    let hoverIdx = -1
    let targetHoverIdx = -1
    let hoverMix = 0
    let targetHoverMix = 0
    let dirty = true

    const dpr = () => {
      const cssW = canvas.clientWidth
      return cssW > 0 ? width / cssW : 1
    }

    barBuf = storage(chartGpu, MAX_BARS * 16, "read")
    barBuf.write(current)

    const uniformPayload = () => ({
      u: {
        bounds: [width, height, count, dpr()],
        state: [hoverIdx, hoverMix, palette.light, latestIdx],
        ink: palette.ink,
        verified: palette.accent,
        refused: palette.warning,
        glow: palette.secondary,
      },
    })

    const shader = effect(chartGpu, prepareShader(siwaActivityChartWgsl, "siwa_activity_chart.wgsl"), {
      label: "siwa-activity-chart.pass",
      set: {...uniformPayload(), bars: barBuf},
    })
    pass = shader
    await shader.compile(output)

    return {
      setSeries(items, jump = false) {
        loadTarget(items, jump)
        dirty = true
      },
      setHover(index) {
        if (index === null || index < 0 || index >= count) {
          targetHoverMix = 0
        } else {
          if (hoverMix < 0.05 || hoverIdx < 0) hoverIdx = index
          targetHoverIdx = index
          targetHoverMix = 1
        }
        dirty = true
      },
      paint(nextPalette) {
        palette = nextPalette
        dirty = true
      },
      resize(nextWidth, nextHeight) {
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
        dirty = true
      },
      step(snap) {
        if (snap) {
          current.set(target)
          hoverIdx = targetHoverIdx
          hoverMix = targetHoverMix
          const wasDirty = dirty
          dirty = false
          return wasDirty
        }

        let moved = dirty
        dirty = false

        for (let i = 0; i < count * 4; i++) {
          const d = target[i]! - current[i]!
          if (Math.abs(d) > EPSILON) {
            current[i] = current[i]! + d * EASE_BARS
            moved = true
          } else if (current[i] !== target[i]) {
            current[i] = target[i]!
            moved = true
          }
        }

        if (targetHoverMix > 0 && targetHoverIdx >= 0) {
          const di = targetHoverIdx - hoverIdx
          if (Math.abs(di) > 0.01) {
            hoverIdx += di * EASE_HOVER
            moved = true
          } else if (hoverIdx !== targetHoverIdx) {
            hoverIdx = targetHoverIdx
            moved = true
          }
        }

        const dm = targetHoverMix - hoverMix
        if (Math.abs(dm) > EPSILON) {
          hoverMix += dm * EASE_HOVER
          moved = true
        } else if (hoverMix !== targetHoverMix) {
          hoverMix = targetHoverMix
          moved = true
        }

        return moved
      },
      present() {
        barBuf?.write(current)
        shader.set(uniformPayload())
        frame(chartGpu, currentFrame => currentFrame.pass(output, shader))
      },
      settled: () => chartGpu.settled(),
      dispose() {
        if (disposed) return
        disposed = true
        chartGpu.dispose()
        pageDevice.leave(shared, onLost)
      },
    }
  } catch (error) {
    disposed = true
    gpu?.dispose()
    pageDevice.leave(shared, onLost)
    throw error
  }
}
