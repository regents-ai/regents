/**
 * Draws the Account picture (`RegentsWeb.Account.AccountPicture`) with WebGPU
 * through vgpu, on the page's one device (`value_cards/page_device.ts`): the
 * ground with its light pool and rings, then the cubes, depth-tested and
 * antialiased.
 *
 * The hook says which scene to show and how far along the move to it is.
 * Moving from one scene to the next, a cube on both glides round its ring, a
 * new one rises from the ground, a gone one sinks into it, and the rings and
 * the light fade to their new strength. Nothing in it moves by itself, so it
 * asks for no frames of its own.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"
import {draw, frame, geometry, surface, uniforms} from "vgpu"

import type {IslandRenderer} from "../canvas_island"
import {pageDevice as device} from "../value_cards/page_device"
import {basis, center, type Block, type Kind, type Scene, type Vec3} from "./scene"
import {shaders} from "./shaders"

/** The theme's colour for each kind of cube, and the rings'. */
export type Palette = Readonly<Record<Kind | "ring", Vec3>>

export type AccountPictureRenderer = IslandRenderer & {
  /** Shows this scene at once. */
  show(scene: Scene): void
  /** Starts a move from the picture as it stands to this scene, at the move's start. */
  aim(scene: Scene): void
  /** How far along the move the picture is (0 to 1), and how far the mouse has turned the view, in degrees. */
  at(progress: number, yaw: number, pitch: number): void
  paint(palette: Palette): void
}

/** A cube as it stands part way through a move: how far out of the ground it is. */
type Standing = Block & {readonly presence: number}
/** A ring as it stands: its radius, and how much it shows. */
type Ring = readonly [number, number]
type Picture = {
  readonly blocks: readonly Standing[]
  readonly rings: {readonly agent: Ring; readonly wallet: Ring}
  readonly pool: readonly [number, number]
}

/**
 * Every cube a move can hold at once: the middle one, and on each ring twelve
 * places with a pile of three on the last, whatever two counts it moves between.
 */
const CAPACITY = 1 + 2 * (12 + 2)
const CUBE_FLOATS = 8

const fours = (names: readonly string[]) =>
  Object.fromEntries(names.map((name, index) => [name, {format: "float32x4" as const, offset: index * 16, location: index}]))

const lerp = (a: number, b: number, t: number) => a + (b - a) * t

/** The way round from one angle to another that is shortest, part of the way along. */
const turn = (a: number, b: number, t: number) => {
  const way = b - a
  return a + (way - 2 * Math.PI * Math.round(way / (2 * Math.PI))) * t
}

/** A scene as a picture at rest. Each ring keeps its radius while unknown, so it can fade. */
const atRest = (scene: Scene, rings?: Picture["rings"]): Picture => ({
  blocks: scene.blocks.map(block => ({...block, presence: 1})),
  rings: {
    agent: scene.rings.agent === null ? [rings?.agent[0] ?? 0, 0] : [scene.rings.agent, 1],
    wallet: scene.rings.wallet === null ? [rings?.wallet[0] ?? 0, 0] : [scene.rings.wallet, 1],
  },
  pool: scene.pool,
})

/** The picture part way from one to another. */
function between(from: Picture, to: Picture, t: number): Picture {
  const before = new Map(from.blocks.map(block => [block.key, block]))
  const after = new Set(to.blocks.map(block => block.key))
  const blocks = [
    ...to.blocks.map(block => {
      const was = before.get(block.key)
      if (!was) return {...block, presence: block.presence * t}
      return {
        ...block,
        angle: turn(was.angle, block.angle, t),
        exposure: lerp(was.exposure, block.exposure, t),
        presence: lerp(was.presence, block.presence, t),
      }
    }),
    ...from.blocks.filter(block => !after.has(block.key)).map(block => ({...block, presence: block.presence * (1 - t)})),
  ]
  const ring = (a: Ring, b: Ring): Ring => [b[1] > 0 ? b[0] : a[0], lerp(a[1], b[1], t)]
  return {
    blocks,
    rings: {agent: ring(from.rings.agent, to.rings.agent), wallet: ring(from.rings.wallet, to.rings.wallet)},
    pool: [to.pool[0], lerp(from.pool[1], to.pool[1], t)],
  }
}

export async function createAccountPictureRenderer(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  onDeviceLost: () => void,
  scene: Scene,
  palette: Palette,
): Promise<AccountPictureRenderer> {
  const shared = await device.join(onDeviceLost)
  const {gpu} = shared
  // Everything made on the GPU, released in reverse if a later step throws.
  const releases: (() => void)[] = []
  try {
    const output = surface(gpu, canvas, {
      autoResize: false,
      alphaMode: "premultiplied",
      depth: true,
      msaa: true,
      label: "account-picture",
    })
    releases.push(() => output.dispose())
    output.resize([size[0], size[1]])

    const cubeGeometry = geometry(gpu, {
      buffers: [{
        data: new Float32Array(CAPACITY * CUBE_FLOATS),
        stride: CUBE_FLOATS * 4,
        stepMode: "instance",
        attributes: fours(["place", "colour"]),
      }],
      instanceCount: CAPACITY,
      label: "account-picture.cubes",
    })
    releases.push(() => cubeGeometry.destroy())

    const zero = [0, 0, 0, 0]
    const view = uniforms(gpu, {
      right: zero,
      up: zero,
      back: zero,
      middle: zero,
      size: [size[0], size[1], 1 / size[0], 1 / size[1]],
      light: zero,
      ring: zero,
      core: zero,
      rings: zero,
      pool: zero,
    })

    const part = (name: string, source: string) => prepareShader(source, `account_picture_${name}.wgsl`)
    const ground = draw(gpu, {shader: part("ground", shaders.ground), set: {view}, vertices: 3, depth: false, label: "account-picture.ground"})
    const cubes = draw(gpu, {shader: part("cubes", shaders.cubes), set: {view}, geometry: cubeGeometry, vertices: 36, label: "account-picture.cubes"})
    for (const each of [ground, cubes]) releases.push(() => each.dispose())
    await Promise.all([ground, cubes].map(each => each.compile(output)))

    let width = size[0]
    let height = size[1]
    let disposed = false
    let colours = palette
    let camera = scene.camera
    let light = scene.light
    let from = atRest(scene)
    let to = from
    let progress = 1
    let yaw = 0
    let pitch = 0

    const cubeData = new Float32Array(CAPACITY * CUBE_FLOATS)

    return {
      show(next) {
        camera = next.camera
        light = next.light
        from = atRest(next, between(from, to, progress).rings)
        to = from
        progress = 1
      },
      aim(next) {
        const standing = between(from, to, progress)
        from = {...standing, blocks: standing.blocks.filter(block => block.presence > 0)}
        to = atRest(next, from.rings)
        camera = next.camera
        light = next.light
        progress = 0
      },
      at(nextProgress, nextYaw, nextPitch) {
        progress = Math.min(1, Math.max(0, nextProgress))
        yaw = nextYaw
        pitch = nextPitch
      },
      paint(next) {
        colours = next
      },
      resize(nextWidth, nextHeight) {
        width = nextWidth
        height = nextHeight
        output.resize([width, height])
      },
      step() {
        return false
      },
      present() {
        const picture = between(from, to, progress)
        const shown = picture.blocks.filter(block => block.presence > 0)
        shown.forEach((block, index) => {
          cubeData.set([...center(block, block.presence), block.half, ...colours[block.kind], block.exposure], index * CUBE_FLOATS)
        })
        cubeGeometry.buffers[0]!.write(cubeData)

        const {right, up, back} = basis(camera.azimuth + yaw, camera.elevation + pitch)
        const {agent, wallet} = picture.rings
        view.set({
          right: [...right, camera.halfHeight * camera.aspect],
          up: [...up, camera.halfHeight],
          back: [...back, width / Math.max(1, canvas.clientWidth)],
          middle: [...camera.target, 0],
          size: [width, height, 1 / width, 1 / height],
          light: [...light, 0],
          ring: [...colours.ring, 0],
          core: [...colours.core, 0],
          rings: [agent[0], agent[1], wallet[0], wallet[1]],
          pool: [picture.pool[0], picture.pool[1], 0, 0],
        })
        frame(gpu, current => {
          current.pass({target: output, clear: [0, 0, 0, 0]}, pass => {
            pass.draw(ground)
            pass.draw(cubes, {instances: shown.length})
          })
        })
      },
      settled() {
        return gpu.settled()
      },
      dispose() {
        if (disposed) return
        disposed = true
        for (const release of [...releases].reverse()) release()
        device.leave(shared, onDeviceLost)
      },
    }
  } catch (error) {
    for (const release of [...releases].reverse()) release()
    device.leave(shared, onDeviceLost)
    throw error
  }
}
