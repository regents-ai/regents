import {prepareShader} from "@vgpu/wgsl/prepare"
import {effect, frame, surface} from "vgpu"
import type {IslandRenderer} from "../canvas_island"
import {pageDevice} from "../value_cards/page_device"
import {linear} from "../value_cards/panel"

const shader = prepareShader(/* wgsl */ `
struct Wash {
  mint: vec4f,
  lime: vec4f,
  sky: vec4f,
  time: f32,
}
@group(0) @binding(0) var<uniform> wash: Wash;

fn pool(p: vec2f, center: vec2f) -> f32 {
  let d = (p - center) * vec2f(3.8, 2.3);
  return exp(-dot(d, d));
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let t = wash.time;
  let left = pool(uv, vec2f(0.04 + 0.07 * sin(t), 0.45 + 0.31 * cos(t)));
  let right = pool(uv, vec2f(0.93 + 0.08 * cos(t), 0.46 - 0.3 * sin(t)));
  let foot = pool(uv, vec2f(0.5 + 0.38 * sin(t), 1.03));
  let cool = mix(wash.mint.rgb, wash.sky.rgb, 0.42 + 0.37 * sin(t + 1.1));
  let warm = mix(wash.mint.rgb, wash.lime.rgb, 0.36 + 0.32 * cos(t));
  let weight = left + right + foot;
  let tint = (cool * left + warm * right + wash.mint.rgb * foot) / max(weight, 0.001);
  let alpha = min(0.30, weight * 0.27);
  let srgb = 1.055 * pow(tint, vec3f(1.0 / 2.4)) - vec3f(0.055);
  return vec4f(srgb * alpha, alpha);
}
`, "techtree_glow.wgsl")

export type GlowRenderer = IslandRenderer & {hold(held: boolean): void}

export async function createGlow(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  lost: () => void,
): Promise<GlowRenderer> {
  let disposed = false
  const onLost = () => {
    if (!disposed) lost()
  }
  const shared = await pageDevice.join(onLost)
  const {gpu} = shared
  let stage: ReturnType<typeof surface> | undefined
  let pass: ReturnType<typeof effect> | undefined
  const dispose = () => {
    if (disposed) return
    disposed = true
    pass?.dispose()
    stage?.dispose()
    pageDevice.leave(shared, onLost)
  }
  try {
    const output = surface(gpu, canvas, {autoResize: false, alphaMode: "premultiplied", label: "techtree-glow"})
    stage = output
    output.resize([size[0], size[1]])
    const style = getComputedStyle(canvas)
    const color = (name: string) => linear(style.getPropertyValue("--palette-" + name).trim())
    const wash = {mint: color("canopy-emerald"), lime: color("canopy-lime"), sky: color("powder-blue"), time: 0}
    const glow = effect(gpu, shader, {label: "techtree-glow.pass", set: {wash}})
    pass = glow
    await glow.compile(output)

    let held = false
    let last = 0
    let resized = true
    return {
      hold(value) {
        held = value
      },
      resize(width, height) {
        if (disposed) return
        output.resize([width, height])
        resized = true
      },
      step: () => !disposed && !held,
      present() {
        if (disposed) return
        // 20 paints per second for a 24-second cycle. Resume where the tab paused.
        const now = performance.now()
        if (!resized && now - last < 50) return
        if (last) wash.time += Math.min(100, now - last) * Math.PI / 12_000
        last = now
        resized = false
        glow.set({wash})
        frame(gpu, f => f.pass(output, glow))
      },
      settled: () => gpu.settled(),
      dispose,
    }
  } catch (error) {
    dispose()
    throw error
  }
}
