/**
 * WebGPU fragment shader for Techtree's Uplift Process canvas (`vgpu 0.6.0`).
 *
 * Draws an architectural micro-dot blueprint grid and a soft state-driven optical
 * focus aura behind the floating Uplift Map, Findings/Chain, and Deliverables views:
 * - Tab 0 (Map): emerald scan focus tracking the active column/branch.
 * - Tab 1 (Findings): violet chain aura emphasizing the left bracket column.
 * - Tab 2 (Deliverables): calm emerald confirmation wash along the right stamps.
 *
 * Rendered on demand via `createCanvasIsland` (`continuous: false`), so idle CPU/GPU
 * usage drops to zero once transitions settle.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"

export const upliftFieldWgsl = /* wgsl */ `
struct UpliftFieldParams {
  viewport: vec4f,
  focus: vec4f,
  ground: vec4f,
  accent: vec4f,
  violet: vec4f,
  ink: vec4f,
  flags: vec4f,
}
@group(0) @binding(0) var<uniform> params: UpliftFieldParams;

fn sat(v: f32) -> f32 {
  return clamp(v, 0.0, 1.0);
}

fn toSrgb(c: vec3f) -> vec3f {
  let clamped = max(c, vec3f(0.0));
  return select(
    1.055 * pow(clamped, vec3f(1.0 / 2.4)) - vec3f(0.055),
    clamped * 12.92,
    clamped <= vec3f(0.0031308)
  );
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = max(params.viewport.xy, vec2f(1.0));
  let scale = max(params.viewport.z, 1.0);
  let t = params.viewport.w;
  let aspect = vec2f(res.x / max(1.0, res.y), 1.0);

  let focusPos = params.focus.xy;
  let pulse = sat(params.focus.z);
  let mode = clamp(params.focus.w, 0.0, 2.0);
  let isLight = sat(params.flags.x);
  let ptrPresence = sat(params.flags.y);
  let ptrPos = params.flags.zw;

  // CSS-pixel architectural micro-dot grid (18px pitch).
  let cssPx = uv * res / scale;
  let pitch = 18.0;
  let cellLocal = fract(cssPx / pitch) - vec2f(0.5);
  let distPx = length(cellLocal * pitch);
  let edge = 0.65 / scale;
  let dotMask = 1.0 - smoothstep(0.85 - edge, 0.85 + edge, distPx);

  // Soft stage-tracked focus field.
  let dFocus = length((uv - focusPos) * aspect);
  let focusAura = exp(-dFocus * dFocus * 4.4);
  let ringDist = abs(dFocus - (0.08 + (1.0 - pulse) * 0.42));
  let pulseRing = exp(-ringDist * ringDist * 140.0) * pulse * 0.65;

  // Gentle pointer luminance on desktop hover.
  let dPtr = length((uv - ptrPos) * aspect);
  let ptrAura = exp(-dPtr * dPtr * 11.0) * ptrPresence;

  // Smooth tint cross-fade: Map (emerald) -> Findings/Chain (violet) -> Deliverables (emerald).
  let toFindings = smoothstep(0.0, 1.0, mode) * (1.0 - smoothstep(1.0, 2.0, mode));
  let toDeliverables = smoothstep(1.0, 2.0, mode);
  let stageTint = mix(params.accent.rgb, params.violet.rgb, toFindings);

  // Subtle horizontal directional sweep during active pulse.
  let sweepCenter = fract(focusPos.x + t * 0.06);
  let sweepBand = exp(-pow((uv.x - sweepCenter) * 3.8, 2.0)) * pulse * 0.32;

  // Keep light theme airy and crisp (UImodel.mp4 white/off-white aesthetic); give dark theme rich canopy depth.
  let baseDotAlpha = mix(0.11, 0.075, isLight);
  let auraStrength = mix(0.16, 0.065, isLight);
  let dotBoost = (focusAura * 0.24 + ptrAura * 0.22 + pulseRing * 0.35) * mix(1.0, 0.72, isLight);

  let dotColor = mix(params.ink.rgb, stageTint, sat(focusAura * 0.7 + ptrAura * 0.5 + pulseRing));
  let groundGlow = stageTint * (focusAura * auraStrength + ptrAura * auraStrength * 0.65 + sweepBand * auraStrength + toDeliverables * 0.025 * auraStrength);
  let ringGlow = stageTint * pulseRing * mix(0.18, 0.075, isLight);

  var color = params.ground.rgb + groundGlow + ringGlow;
  color = mix(color, dotColor, dotMask * sat(baseDotAlpha + dotBoost));

  return vec4f(toSrgb(clamp(color, vec3f(0.0), vec3f(1.0))), 1.0);
}
`

let cachedArtifact: ReturnType<typeof prepareShader> | undefined

export function prepareUpliftFieldShader() {
  cachedArtifact ??= prepareShader(upliftFieldWgsl, "uplift_field.wgsl")
  return cachedArtifact
}
