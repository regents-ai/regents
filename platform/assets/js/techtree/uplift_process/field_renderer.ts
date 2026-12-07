/**
 * Lazy-loaded vgpu 0.6.0 renderer for Techtree's Uplift Process canvas.
 *
 * Conforms strictly to `IslandRenderer` (`canvas_island.ts`):
 * - Uses the shared `pageDevice` so multiple workbenches never open extra WebGPU devices.
 * - Pre-warms pipeline against the real surface via `await pass.compile(stage)`.
 * - Runs on demand (`continuous: false`): smoothly eases focus, mode, pulse, pointer,
 *   and theme colors in `step(snap)`, then stops requesting frames once settled.
 */
import {effect, frame, surface} from "vgpu"

import type {IslandRenderer} from "../../canvas_island"
import {pageDevice} from "../../value_cards/page_device"
import {prepareUpliftFieldShader} from "./field_shader.wgsl"

export type LinearRgba = readonly [number, number, number, number]

export type UpliftPalette = {
  ground: LinearRgba
  accent: LinearRgba
  violet: LinearRgba
  ink: LinearRgba
  themeLight: boolean
}

export type UpliftFieldRenderer = IslandRenderer & {
  setFocus(x: number, y: number, pulse?: number): void
  setMode(mode: number): void
  setPointer(at: readonly [number, number] | null): void
  setPalette(palette: UpliftPalette): void
}

const EASE = 0.16
const PULSE_DECAY = 0.88
const EPSILON = 0.0018

function damp(current: number, target: number, snap: boolean): {value: number; moved: boolean} {
  const diff = target - current
  if (Math.abs(diff) < EPSILON) {
    return diff === 0 ? {value: current, moved: false} : {value: target, moved: true}
  }
  if (snap) return {value: target, moved: true}
  return {value: current + diff * EASE, moved: true}
}

export async function createUpliftFieldRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  initial: {palette: UpliftPalette; mode: number; focusX: number; focusY: number},
): Promise<UpliftFieldRenderer> {
  const shared = await pageDevice.join(onDeviceLost)
  const {gpu} = shared
  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined

  try {
    stage = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "opaque",
      label: "techtree-uplift-field",
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    let disposed = false
    let palette = initial.palette
    let time = 0

    let focusX = initial.focusX
    let focusY = initial.focusY
    let targetFocusX = initial.focusX
    let targetFocusY = initial.focusY
    let pulse = 0

    let mode = initial.mode
    let targetMode = initial.mode

    let ptrX = 0.5
    let ptrY = 0.5
    let ptrPresence = 0
    let targetPtrX = 0.5
    let targetPtrY = 0.5
    let targetPtrPresence = 0

    let themeLight = initial.palette.themeLight ? 1 : 0
    let targetThemeLight = themeLight

    const uniformPayload = () => ({
      params: {
        viewport: [width, height, width / Math.max(1, canvas.clientWidth), time],
        focus: [focusX, focusY, pulse, mode],
        ground: [...palette.ground],
        accent: [...palette.accent],
        violet: [...palette.violet],
        ink: [...palette.ink],
        flags: [themeLight, ptrPresence, ptrX, ptrY],
      },
    })

    const shader = effect(gpu, prepareUpliftFieldShader(), {
      label: "techtree-uplift-field.pass",
      set: uniformPayload(),
    })
    pass = shader
    await shader.compile(output)

    return {
      setFocus(x, y, nextPulse = 0.72) {
        targetFocusX = Math.min(1, Math.max(0, x))
        targetFocusY = Math.min(1, Math.max(0, y))
        pulse = Math.max(pulse, Math.min(1, Math.max(0, nextPulse)))
      },
      setMode(nextMode) {
        targetMode = Math.min(2, Math.max(0, nextMode))
      },
      setPointer(at) {
        if (!at) {
          targetPtrPresence = 0
          return
        }
        if (ptrPresence < 0.01) {
          ptrX = at[0]
          ptrY = at[1]
        }
        targetPtrX = at[0]
        targetPtrY = at[1]
        targetPtrPresence = 1
      },
      setPalette(next) {
        palette = next
        targetThemeLight = next.themeLight ? 1 : 0
      },
      resize(nextWidth, nextHeight) {
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
      },
      step(snap) {
        let moved = false
        const fx = damp(focusX, targetFocusX, snap)
        focusX = fx.value
        moved ||= fx.moved

        const fy = damp(focusY, targetFocusY, snap)
        focusY = fy.value
        moved ||= fy.moved

        const md = damp(mode, targetMode, snap)
        mode = md.value
        moved ||= md.moved

        const px = damp(ptrX, targetPtrX, snap)
        ptrX = px.value
        moved ||= px.moved

        const py = damp(ptrY, targetPtrY, snap)
        ptrY = py.value
        moved ||= py.moved

        const pp = damp(ptrPresence, targetPtrPresence, snap)
        ptrPresence = pp.value
        moved ||= pp.moved

        const tl = damp(themeLight, targetThemeLight, snap)
        themeLight = tl.value
        moved ||= tl.moved

        if (pulse > EPSILON) {
          pulse = snap ? 0 : pulse * PULSE_DECAY
          if (pulse < EPSILON) pulse = 0
          time += 0.016
          moved = true
        }

        return moved
      },
      present() {
        shader.set(uniformPayload())
        frame(gpu, current => current.pass(output, shader))
      },
      settled() {
        return gpu.settled()
      },
      dispose() {
        if (disposed) return
        disposed = true
        shader.dispose()
        output.dispose()
        pageDevice.leave(shared, onDeviceLost)
      },
    }
  } catch (error) {
    pass?.dispose()
    stage?.dispose()
    pageDevice.leave(shared, onDeviceLost)
    throw error
  }
}
