/**
 * Lazy-loaded vgpu 0.6.0 WebGPU renderers for the Regents iOS splash page
 * (`IosHeroShader` and `IosMatrixShader`).
 *
 * Conforms strictly to `IslandRenderer` from `../canvas_island`:
 * - Owns zero `requestAnimationFrame` loops, zero `IntersectionObserver`s, and
 *   zero reduced-motion listeners (`createCanvasIsland` owns all lifecycle).
 * - Prepares each WGSL shader once outside frames (`prepareIosHeroField`,
 *   `prepareIosMatrixGlow`) and pre-warms pipelines with `await shader.compile(stage)`.
 * - Smoothly damps pointer, chapter color vector, active accordion row, and
 *   theme transitions inside `step(snap)`.
 */
import {effect, frame, init, surface} from "vgpu"

import type {IslandRenderer} from "../canvas_island"
import {prepareIosHeroField} from "./hero_field.wgsl"
import {prepareIosMatrixGlow} from "./matrix_glow.wgsl"

export type IosChapter = "lilac" | "lime" | "coral"
export type IosHeroVariant = "companion" | "phone"
export type IosMatrixVariant = "matrix" | "sheen"

export type IosHeroRendererOptions = {
  variant: IosHeroVariant
  chapter: IosChapter
  themeLight: boolean
  paused: boolean
}

export type IosMatrixRendererOptions = {
  variant: IosMatrixVariant
  activeRow: number
  rowCount: number
  themeLight: boolean
  paused: boolean
}

export type IosHeroRenderer = IslandRenderer & {
  point(at: readonly [number, number] | null): void
  setChapter(chapter: IosChapter): void
  setThemeLight(light: boolean): void
  setPaused(paused: boolean): void
}

export type IosMatrixRenderer = IslandRenderer & {
  point(at: readonly [number, number] | null): void
  setActiveRow(index: number, count?: number): void
  setThemeLight(light: boolean): void
  setPaused(paused: boolean): void
}

const POINTER_EASE = 0.14
const CHAPTER_EASE = 0.11
const ROW_EASE = 0.15
const THEME_EASE = 0.18
const EPSILON = 0.0015
const MAX_DT_SECONDS = 0.05

function chapterVector(chapter: IosChapter): readonly [number, number, number] {
  if (chapter === "lime") return [0, 1, 0]
  if (chapter === "coral") return [0, 0, 1]
  return [1, 0, 0]
}

function normalizedRow(index: number, count: number): number {
  const safeCount = Math.max(1, count)
  const clamped = Math.min(safeCount - 1, Math.max(0, index))
  return (clamped + 0.5) / safeCount
}

function dampValue(current: number, target: number, rate: number, snap: boolean): {value: number; moved: boolean} {
  const gap = target - current
  if (gap === 0) return {value: current, moved: false}
  if (snap || Math.abs(gap) < EPSILON) return {value: target, moved: true}
  return {value: current + gap * rate, moved: true}
}

export async function createIosHeroRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  options: IosHeroRendererOptions,
): Promise<IosHeroRenderer> {
  const gpu = await init()
  let disposed = false
  void gpu.lost.then(() => {
    if (!disposed) onDeviceLost()
  })

  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined

  try {
    const label = `ios-hero-${options.variant}`
    stage = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "opaque",
      label,
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    const variantValue = options.variant === "phone" ? 1 : 0

    let time = options.variant === "phone" ? 2.4 : 0.6
    let lastTickMs: number | undefined
    let paused = options.paused
    let dirty = true

    const initialMix = chapterVector(options.chapter)
    const chapterNow: [number, number, number] = [initialMix[0], initialMix[1], initialMix[2]]
    const chapterTarget: [number, number, number] = [initialMix[0], initialMix[1], initialMix[2]]

    const pointerNow = {x: 0.5, y: 0.45, presence: 0}
    const pointerTarget = {x: 0.5, y: 0.45, presence: 0}

    let themeLight = options.themeLight ? 1 : 0
    let targetThemeLight = themeLight

    const buildUniforms = () => ({
      params: {
        viewport: [width, height],
        time,
        presence: pointerNow.presence,
        pointer: [pointerNow.x, pointerNow.y],
        variant: variantValue,
        themeLight,
        chapterMix: [chapterNow[0], chapterNow[1], chapterNow[2]],
      },
    })

    const shader = effect(gpu, prepareIosHeroField(), {
      label: `${label}.pass`,
      set: buildUniforms(),
    })
    pass = shader
    await shader.compile(output)

    return {
      point(at) {
        if (!at) {
          pointerTarget.presence = 0
          dirty = true
          return
        }
        if (pointerNow.presence < 0.01) {
          pointerNow.x = at[0]
          pointerNow.y = at[1]
        }
        pointerTarget.x = at[0]
        pointerTarget.y = at[1]
        pointerTarget.presence = 1
        dirty = true
      },
      setChapter(chapter) {
        const next = chapterVector(chapter)
        chapterTarget[0] = next[0]
        chapterTarget[1] = next[1]
        chapterTarget[2] = next[2]
        dirty = true
      },
      setThemeLight(light) {
        targetThemeLight = light ? 1 : 0
        dirty = true
      },
      setPaused(nextPaused) {
        paused = nextPaused
        if (paused) lastTickMs = undefined
        dirty = true
      },
      resize(nextWidth, nextHeight) {
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
        dirty = true
      },
      step(snap) {
        let moved = dirty
        dirty = false

        const px = dampValue(pointerNow.x, pointerTarget.x, POINTER_EASE, snap)
        pointerNow.x = px.value
        if (px.moved) moved = true

        const py = dampValue(pointerNow.y, pointerTarget.y, POINTER_EASE, snap)
        pointerNow.y = py.value
        if (py.moved) moved = true

        const pp = dampValue(pointerNow.presence, pointerTarget.presence, POINTER_EASE, snap)
        pointerNow.presence = pp.value
        if (pp.moved) moved = true

        for (let i = 0; i < 3; i += 1) {
          const ch = dampValue(chapterNow[i]!, chapterTarget[i]!, CHAPTER_EASE, snap)
          chapterNow[i] = ch.value
          if (ch.moved) moved = true
        }

        const tl = dampValue(themeLight, targetThemeLight, THEME_EASE, snap)
        themeLight = tl.value
        if (tl.moved) moved = true

        if (!paused && !snap) {
          const nowMs = performance.now()
          if (lastTickMs !== undefined) {
            const dt = Math.min(MAX_DT_SECONDS, Math.max(0, (nowMs - lastTickMs) / 1000))
            time += dt
          }
          lastTickMs = nowMs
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
        return gpu.settled()
      },
      dispose() {
        if (disposed) return
        disposed = true
        pass?.dispose()
        stage?.dispose()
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

export async function createIosMatrixRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  options: IosMatrixRendererOptions,
): Promise<IosMatrixRenderer> {
  const gpu = await init()
  let disposed = false
  void gpu.lost.then(() => {
    if (!disposed) onDeviceLost()
  })

  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined

  try {
    const label = `ios-matrix-${options.variant}`
    stage = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "opaque",
      label,
    })
    stage.resize([size[0], size[1]])

    const output = stage
    let width = size[0]
    let height = size[1]
    const variantValue = options.variant === "sheen" ? 1 : 0

    let time = 0.8
    let lastTickMs: number | undefined
    let paused = options.paused
    let dirty = true

    let rowCount = Math.max(1, options.rowCount)
    let activeRow = normalizedRow(options.activeRow, rowCount)
    let targetRow = activeRow
    let pulse = 0

    const pointerNow = {x: 0.5, y: 0.45, presence: 0}
    const pointerTarget = {x: 0.5, y: 0.45, presence: 0}

    let themeLight = options.themeLight ? 1 : 0
    let targetThemeLight = themeLight

    const buildUniforms = () => ({
      params: {
        viewport: [width, height],
        time,
        presence: pointerNow.presence,
        pointer: [pointerNow.x, pointerNow.y],
        activeRow,
        variant: variantValue,
        themeLight,
        pulse,
      },
    })

    const shader = effect(gpu, prepareIosMatrixGlow(), {
      label: `${label}.pass`,
      set: buildUniforms(),
    })
    pass = shader
    await shader.compile(output)

    return {
      point(at) {
        if (!at) {
          pointerTarget.presence = 0
          dirty = true
          return
        }
        if (pointerNow.presence < 0.01) {
          pointerNow.x = at[0]
          pointerNow.y = at[1]
        }
        pointerTarget.x = at[0]
        pointerTarget.y = at[1]
        pointerTarget.presence = 1
        dirty = true
      },
      setActiveRow(index, count) {
        if (count !== undefined && count > 0) rowCount = count
        const nextRow = normalizedRow(index, rowCount)
        if (Math.abs(nextRow - targetRow) > EPSILON) {
          pulse = 1
        }
        targetRow = nextRow
        dirty = true
      },
      setThemeLight(light) {
        targetThemeLight = light ? 1 : 0
        dirty = true
      },
      setPaused(nextPaused) {
        paused = nextPaused
        if (paused) lastTickMs = undefined
        dirty = true
      },
      resize(nextWidth, nextHeight) {
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
        dirty = true
      },
      step(snap) {
        let moved = dirty
        dirty = false

        const px = dampValue(pointerNow.x, pointerTarget.x, POINTER_EASE, snap)
        pointerNow.x = px.value
        if (px.moved) moved = true

        const py = dampValue(pointerNow.y, pointerTarget.y, POINTER_EASE, snap)
        pointerNow.y = py.value
        if (py.moved) moved = true

        const pp = dampValue(pointerNow.presence, pointerTarget.presence, POINTER_EASE, snap)
        pointerNow.presence = pp.value
        if (pp.moved) moved = true

        const row = dampValue(activeRow, targetRow, ROW_EASE, snap)
        activeRow = row.value
        if (row.moved) moved = true

        const tl = dampValue(themeLight, targetThemeLight, THEME_EASE, snap)
        themeLight = tl.value
        if (tl.moved) moved = true

        if (pulse > 0.004) {
          pulse = snap ? 0 : pulse * 0.88
          moved = true
        } else if (pulse !== 0) {
          pulse = 0
          moved = true
        }

        if (!paused && !snap) {
          const nowMs = performance.now()
          if (lastTickMs !== undefined) {
            const dt = Math.min(MAX_DT_SECONDS, Math.max(0, (nowMs - lastTickMs) / 1000))
            time += dt
          }
          lastTickMs = nowMs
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
        return gpu.settled()
      },
      dispose() {
        if (disposed) return
        disposed = true
        pass?.dispose()
        stage?.dispose()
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
