/**
 * Lazy-loaded vgpu 0.6.0 renderer for `SiwaHalo` console cards.
 *
 * Uses the page's single shared WebGPU device (`pageDevice`), pre-warms its
 * pipeline against the surface before the first frame, and draws strictly on
 * demand: eases pointer position, hover presence, and one-shot server-action
 * confirmation pulses, then stops completely when settled (zero idle GPU cost).
 */
import {prepareShader} from "@vgpu/wgsl/prepare"
import {effect, frame, surface} from "vgpu"

import type {IslandRenderer} from "../../canvas_island"
import {pageDevice} from "../../value_cards/page_device"
import type {SiwaGpuPalette} from "../palette"
import {siwaHaloWgsl} from "./shader"

export type HaloTone = "default" | "success" | "warning"

export type SiwaHaloRenderer = IslandRenderer & {
  aim(x: number, y: number, hover: number): void
  setState(tone: HaloTone, energy: number, radiusPx: number): void
  pulse(tone?: HaloTone): void
  paint(palette: SiwaGpuPalette): void
}

const EASE_PTR = 0.24
const EASE_HOVER = 0.18
const PULSE_DECAY = 0.055
const EPSILON = 0.002

function toneCode(tone: HaloTone): number {
  if (tone === "success") return 1
  if (tone === "warning") return 2
  return 0
}

export async function createSiwaHaloRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  initialPalette: SiwaGpuPalette,
  initialTone: HaloTone,
  initialEnergy: number,
  initialRadiusPx: number,
): Promise<SiwaHaloRenderer> {
  let disposed = false
  const onLost = () => {
    if (!disposed) onDeviceLost()
  }

  const shared = await pageDevice.join(onLost)
  const {gpu} = shared
  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined

  try {
    stage = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "premultiplied",
      clearColor: [0, 0, 0, 0],
      label: "siwa-halo",
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    let palette = initialPalette
    let radiusPx = initialRadiusPx
    let baseTone: HaloTone = initialTone
    let activeTone: HaloTone = initialTone
    let energy = initialEnergy
    let targetEnergy = initialEnergy

    let px = 0.5
    let py = 0.25
    let targetPx = 0.5
    let targetPy = 0.25
    let hover = 0
    let targetHover = 0
    let pulseAmt = 0
    let pulsePhase = 0.15
    let dirty = true

    const dpr = () => {
      const cssW = canvas.clientWidth
      return cssW > 0 ? width / cssW : 1
    }

    const uniforms = () => ({
      u: {
        bounds: [width, height, radiusPx, dpr()],
        pointer: [px, py, hover, toneCode(activeTone)],
        state: [pulseAmt, pulsePhase, energy, palette.light],
        accent: palette.accent,
        secondary: palette.secondary,
        success: palette.success,
        warning: palette.warning,
      },
    })

    const shader = effect(gpu, prepareShader(siwaHaloWgsl, "siwa_halo.wgsl"), {
      label: "siwa-halo.pass",
      set: uniforms(),
    })
    pass = shader
    await shader.compile(output)

    return {
      aim(x, y, nextHover) {
        targetPx = Math.min(1, Math.max(0, x))
        targetPy = Math.min(1, Math.max(0, y))
        targetHover = Math.min(1, Math.max(0, nextHover))
        dirty = true
      },
      setState(nextTone, nextEnergy, nextRadiusPx) {
        baseTone = nextTone
        if (pulseAmt < 0.02) activeTone = nextTone
        targetEnergy = Math.min(1, Math.max(0, nextEnergy))
        radiusPx = Math.max(0, nextRadiusPx)
        dirty = true
      },
      pulse(overrideTone) {
        activeTone = overrideTone ?? baseTone
        pulseAmt = 1
        pulsePhase = 0.08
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
          px = targetPx
          py = targetPy
          hover = targetHover
          energy = targetEnergy
          pulseAmt = 0
          activeTone = baseTone
          const wasDirty = dirty
          dirty = false
          return wasDirty
        }

        let moved = dirty
        dirty = false

        const dx = targetPx - px
        const dy = targetPy - py
        const dh = targetHover - hover
        const de = targetEnergy - energy

        if (Math.abs(dx) > EPSILON) {
          px += dx * EASE_PTR
          moved = true
        } else if (px !== targetPx) {
          px = targetPx
          moved = true
        }

        if (Math.abs(dy) > EPSILON) {
          py += dy * EASE_PTR
          moved = true
        } else if (py !== targetPy) {
          py = targetPy
          moved = true
        }

        if (Math.abs(dh) > EPSILON) {
          hover += dh * EASE_HOVER
          moved = true
        } else if (hover !== targetHover) {
          hover = targetHover
          moved = true
        }

        if (Math.abs(de) > EPSILON) {
          energy += de * EASE_HOVER
          moved = true
        } else if (energy !== targetEnergy) {
          energy = targetEnergy
          moved = true
        }

        if (pulseAmt > EPSILON) {
          pulseAmt = Math.max(0, pulseAmt - PULSE_DECAY)
          pulsePhase = (pulsePhase + 0.042) % 1
          if (pulseAmt <= EPSILON) {
            pulseAmt = 0
            activeTone = baseTone
          }
          moved = true
        }

        return moved
      },
      present() {
        shader.set(uniforms())
        frame(gpu, current => current.pass(output, shader))
      },
      settled: () => gpu.settled(),
      dispose() {
        if (disposed) return
        disposed = true
        pass?.dispose()
        stage?.dispose()
        pageDevice.leave(shared, onLost)
      },
    }
  } catch (error) {
    disposed = true
    pass?.dispose()
    stage?.dispose()
    pageDevice.leave(shared, onLost)
    throw error
  }
}
