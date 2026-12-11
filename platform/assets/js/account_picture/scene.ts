/**
 * The Account picture's scene as the server sends it
 * (`RegentsWeb.Account.AccountPicture.Scene.to_json/1`), and the sums that
 * place it. The camera has no perspective, so the still picture and the GPU
 * picture place every point by the same few sums and agree to the pixel.
 */

export type Vec3 = readonly [number, number, number]

export type Kind = "core" | "agent" | "wallet"

/** One cube: its place on a ring (kept from one count to the next), its size and how brightly it is drawn. */
export type Block = {
  readonly key: string
  readonly kind: Kind
  readonly ring: number
  /** Round its ring from x toward z, in radians. */
  readonly angle: number
  /** How far up a pile it sits. */
  readonly level: number
  readonly half: number
  readonly exposure: number
}

export type CameraJson = {
  /** Degrees round the scene's y axis, and up from the ground. */
  readonly azimuth: number
  readonly elevation: number
  /** The stage's width over its height, and half its height in scene units. */
  readonly aspect: number
  readonly halfHeight: number
  readonly target: Vec3
}

export type Scene = {
  readonly camera: CameraJson
  readonly light: Vec3
  /** Each ring's radius, or null while its count is unknown. */
  readonly rings: {readonly agent: number | null; readonly wallet: number | null}
  /** The light pool under the middle: its radius and how strong it is at the middle. */
  readonly pool: readonly [number, number]
  readonly blocks: readonly Block[]
}

const radians = (degrees: number) => (degrees * Math.PI) / 180

/** The camera's directions in the scene: to the stage's right, up it, and back toward the camera. */
export function basis(azimuth: number, elevation: number): {right: Vec3; up: Vec3; back: Vec3} {
  const [sa, ca] = [Math.sin(radians(azimuth)), Math.cos(radians(azimuth))]
  const [se, ce] = [Math.sin(radians(elevation)), Math.cos(radians(elevation))]
  return {right: [ca, 0, -sa], up: [-sa * se, ce, -ca * se], back: [sa * ce, se, ca * ce]}
}

/**
 * A cube's middle in the scene. `presence` below one sinks it into the ground,
 * with the cubes piled on it, until at none its top is level with the ground.
 */
export function center(block: Pick<Block, "ring" | "angle" | "level" | "half">, presence: number): Vec3 {
  const {ring, angle, level, half} = block
  const height = half * (2 * level + 1) - (1 - presence) * half * (2 * level + 2)
  return [ring * Math.cos(angle), height, ring * Math.sin(angle)]
}
