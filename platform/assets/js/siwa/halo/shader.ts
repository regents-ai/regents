/**
 * SIWA Console "One Light" perimeter halo WGSL shader (`vgpu 0.6.0`).
 *
 * Inspired by subtle optical hairline-rim lighting:
 * - Premultiplied alpha overlay (`alphaMode: "premultiplied"`) so the host
 *   `.account-panel`'s real semantic surface stays intact underneath in both
 *   dark and light themes.
 * - Whisper-quiet spectral 1px rim accent that concentrates where the pointer
 *   approaches (pointer-hover on fine pointers only), plus a single crisp
 *   perimeter sweep (`pulse` 1 -> 0) after a confirmed server action.
 * - Tone-responsive tint (default Powder Blue / subtle Tangerine rim warmth;
 *   Success emerald when policies/proofs confirm; Warning amber when capped or
 *   past due).
 */
export const siwaHaloWgsl = /* wgsl */ `
struct HaloUniforms {
  // xy: pixel size, z: corner radius in px, w: dpr
  bounds: vec4f,
  // xy: pointer uv (0..1), z: hover presence (0..1), w: tone (-1=default, 0=info, 1=success, 2=warning)
  pointer: vec4f,
  // x: pulse strength (0..1), y: pulse phase (0..1), z: active policy/health weight (0..1), w: light mode (0|1)
  state: vec4f,
  accent: vec4f,
  secondary: vec4f,
  success: vec4f,
  warning: vec4f,
}
@group(0) @binding(0) var<uniform> u: HaloUniforms;

fn sat(v: f32) -> f32 { return clamp(v, 0.0, 1.0); }

fn toSrgb(c: vec3f) -> vec3f {
  return select(1.055 * pow(max(c, vec3f(0.0)), vec3f(1.0 / 2.4)) - vec3f(0.055), c * 12.92, c <= vec3f(0.0031308));
}

fn sdRoundedBox(p: vec2f, b: vec2f, r: f32) -> f32 {
  let q = abs(p) - b + vec2f(r);
  return length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let size = max(u.bounds.xy, vec2f(1.0));
  let dpr = max(u.bounds.w, 1.0);
  let radius = min(u.bounds.z * dpr, min(size.x, size.y) * 0.45);
  let hover = sat(u.pointer.z);
  let pulse = sat(u.state.x);
  let phase = u.state.y;
  let energy = sat(u.state.z);
  let light = u.state.w;

  // Pixel coordinate centered in the card box.
  let posPx = (uv - vec2f(0.5)) * size;
  let halfBox = size * 0.5 - vec2f(0.75 * dpr);
  let dist = sdRoundedBox(posPx, halfBox, radius);

  // Inside card mask + razor-crisp 1.1px perimeter hairline + soft inner 12px bleed.
  let inside = 1.0 - smoothstep(-0.25 * dpr, 0.75 * dpr, dist);
  let rimLine = exp(-pow(abs(dist) / (1.05 * dpr), 2.0)) * inside;
  let innerHalo = exp(-max(0.0, -dist) / (14.0 * dpr)) * inside;

  // Angular coordinate around the perimeter (0..1) for the subtle spectral "One Light".
  let angle = atan2(posPx.y, posPx.x);
  let normAngle = fract(angle / 6.2831853 + 0.5);

  // Pointer distance in pixel-aspect-corrected space.
  let ptrPx = (u.pointer.xy - vec2f(0.5)) * size;
  let minDim = max(min(size.x, size.y), 1.0);
  let ptrDist = length(posPx - ptrPx) / max(minDim * 0.78, 120.0 * dpr);
  let ptrSpot = exp(-ptrDist * ptrDist * 2.1) * hover;
  let ptrRim = exp(-ptrDist * ptrDist * 1.45) * hover;

  // Travelling confirmation comet along the perimeter when a server write lands.
  let wrapDelta = abs(fract(normAngle - phase + 0.5) - 0.5);
  let pulseArc = exp(-wrapDelta * wrapDelta * 26.0) * pulse;
  let pulseWash = pulse * 0.16;

  // Subtle resting specular highlight along the top-left corner when active.
  let restCorner = smoothstep(0.65, -0.35, (uv.x + uv.y) * 0.5) * (0.14 + energy * 0.24);

  // Build the restrained spectral color ("One Light"): Powder Blue lead + whisper warm edge.
  let tone = u.pointer.w;
  let spectrumMix = 0.5 + 0.5 * sin(angle * 1.0 - phase * 6.2831853 + (u.pointer.x - 0.5) * 2.2);
  var leadCol = mix(u.accent.rgb, mix(u.accent.rgb, u.secondary.rgb, 0.42), spectrumMix * 0.48);
  if (tone > 1.5) {
    leadCol = mix(u.warning.rgb, u.secondary.rgb, spectrumMix * 0.28);
  } else if (tone > 0.5) {
    leadCol = mix(u.success.rgb, u.accent.rgb, spectrumMix * 0.35);
  }

  // Keep light mode even subtler so the flat paper surface stays crisp.
  let modeScale = mix(1.0, 0.62, light);
  let rimAlpha = (restCorner * 0.28 + ptrRim * 0.68 + pulseArc * 0.96 + pulseWash * 0.38) * rimLine * modeScale;
  let bleedAlpha = (ptrSpot * 0.06 + pulseArc * 0.1 + restCorner * 0.018) * innerHalo * modeScale;
  let totalAlpha = sat(rimAlpha + bleedAlpha);

  if (totalAlpha < 0.001) {
    return vec4f(0.0, 0.0, 0.0, 0.0);
  }

  // Slight white-hot core on the narrowest rim crest (signature "One Light" crispness).
  let coreBoost = sat((ptrRim * 0.4 + pulseArc * 0.65) * rimLine) * mix(0.24, 0.12, light);
  let finalLinear = mix(leadCol, vec3f(1.0), coreBoost);
  let srgb = toSrgb(sat_vec3(finalLinear));
  return vec4f(srgb * totalAlpha, totalAlpha);
}

fn sat_vec3(v: vec3f) -> vec3f { return clamp(v, vec3f(0.0), vec3f(1.0)); }
`
