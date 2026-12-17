/**
 * Lazy-loaded vgpu 0.6.0 WebGPU renderer shared by the product scroll journeys.
 * Runs on the page's single shared WebGPU device (`pageDevice`),
 * pre-warms its pipeline against the surface before the first
 * frame, and draws strictly on demand whenever scroll progress or theme changes.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"
import {effect, frame, surface} from "vgpu"

import type {IslandRenderer} from "../canvas_island"
import {pageDevice} from "../value_cards/shared_device"
import {autolaunchJourneyWgsl} from "../../../autolaunch/assets/js/journey/shader"
import {cloakJourneyWgsl} from "../cloak/journey/shader"
import {keyfleetJourneyWgsl} from "../../../keyfleet/assets/js/journey/shader"
import {patchbayJourneyWgsl} from "../patchbay/journey/shader"
import {siwaJourneyWgsl} from "../siwa/journey/shader"
import {techtreeJourneyWgsl} from "../techtree/journey/shader"

export type JourneyGpuScene = "techtree" | "patchbay" | "autolaunch" | "keyfleet" | "cloak" | "siwa"

export type JourneyGpuPalette = {
  ground: [number, number, number, number]
  ink: [number, number, number, number]
  accent: [number, number, number, number]
  c1: [number, number, number, number]
  c2: [number, number, number, number]
  c3: [number, number, number, number]
  light: number
}

export type JourneyGpuRenderer = IslandRenderer & {
  setTimeline(progress: number, chapter: number): void
  paint(palette: JourneyGpuPalette): void
}

const SHADERS: Record<JourneyGpuScene, {source: string; name: string}> = {
  techtree: {source: techtreeJourneyWgsl, name: "techtree_journey.wgsl"},
  patchbay: {source: patchbayJourneyWgsl, name: "patchbay_journey.wgsl"},
  autolaunch: {source: autolaunchJourneyWgsl, name: "autolaunch_journey.wgsl"},
  keyfleet: {source: keyfleetJourneyWgsl, name: "keyfleet_journey.wgsl"},
  cloak: {source: cloakJourneyWgsl, name: "cloak_journey.wgsl"},
  siwa: {source: siwaJourneyWgsl, name: "siwa_journey.wgsl"},
}

const EASE = 0.24
const EPSILON = 0.0004

export async function createJourneyGpuRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  scene: JourneyGpuScene,
  initialPalette: JourneyGpuPalette,
): Promise<JourneyGpuRenderer> {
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
      alphaMode: "opaque",
      label: `journey-${scene}`,
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    let palette = initialPalette

    let progress = 0
    let targetProgress = 0
    let chapter = 0
    let targetChapter = 0
    let pulse = 0
    let dirty = true

    const buildUniforms = () => ({
      u: {
        viewport: [width, height, progress, chapter],
        state: [palette.light, pulse, width / Math.max(1, height), 0],
        ground: palette.ground,
        ink: palette.ink,
        accent: palette.accent,
        c1: palette.c1,
        c2: palette.c2,
        c3: palette.c3,
      },
    })

    const spec = SHADERS[scene]
    const shader = effect(gpu, prepareShader(spec.source, spec.name), {
      label: `journey-${scene}.pass`,
      set: buildUniforms(),
    })
    pass = shader
    await shader.compile(output)

    return {
      setTimeline(nextProgress, nextChapter) {
        const delta = Math.abs(nextProgress - targetProgress) + Math.abs(nextChapter - targetChapter) * 0.2
        targetProgress = nextProgress
        targetChapter = nextChapter
        pulse = Math.min(1, pulse + delta * 3.2)
        dirty = true
      },
      paint(nextPalette) {
        palette = nextPalette
        dirty = true
      },
      resize(nextWidth, nextHeight) {
        if (disposed) return
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
        dirty = true
      },
      step(snap) {
        if (disposed) return false
        if (snap) {
          progress = targetProgress
          chapter = targetChapter
          pulse = 0
          const wasDirty = dirty
          dirty = false
          return wasDirty
        }
        let moved = dirty
        dirty = false

        const dp = targetProgress - progress
        if (Math.abs(dp) > EPSILON) {
          progress += dp * EASE
          moved = true
        } else if (progress !== targetProgress) {
          progress = targetProgress
          moved = true
        }

        const dc = targetChapter - chapter
        if (Math.abs(dc) > EPSILON) {
          chapter += dc * EASE
          moved = true
        } else if (chapter !== targetChapter) {
          chapter = targetChapter
          moved = true
        }

        if (pulse > 0.004) {
          pulse *= 0.86
          moved = true
        } else if (pulse !== 0) {
          pulse = 0
          moved = true
        }

        return moved
      },
      present() {
        if (disposed) return
        shader.set(buildUniforms())
        frame(gpu, f => f.pass(output, shader))
      },
      settled() {
        return gpu.settled()
      },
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
