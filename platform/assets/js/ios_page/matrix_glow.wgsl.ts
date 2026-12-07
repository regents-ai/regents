/**
 * Bespoke WebGPU fragment shader for the Regents iOS interactive accordion stage
 * and 3D hardware-security layers card (`vgpu 0.6.0`).
 *
 * Variant 0 (`matrix`): precision phosphor dot-matrix + soft traveling inspection
 * beam that glides vertically to match the active accordion row (`activeRow`).
 * Variant 1 (`sheen`): iridescent diagonal glass-foil refraction sheen reacting
 * smoothly to pointer position behind the 3D security stack card.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"

export const iosMatrixGlowWgsl = /* wgsl */ `
struct MatrixGlowParams {
  viewport: vec2f,
  time: f32,
  presence: f32,
  pointer: vec2f,
  activeRow: f32,
  variant: f32,
  themeLight: f32,
  pulse: f32,
}
@group(0) @binding(0) var<uniform> params: MatrixGlowParams;

fn sat(v: f32) -> f32 {
  return clamp(v, 0.0, 1.0);
}

fn toLinear(c: vec3f) -> vec3f {
  return select(
    pow((c + vec3f(0.055)) / 1.055, vec3f(2.4)),
    c / 12.92,
    c <= vec3f(0.04045)
  );
}

fn toSrgb(c: vec3f) -> vec3f {
  let clamped = max(c, vec3f(0.0));
  return select(
    1.055 * pow(clamped, vec3f(1.0 / 2.4)) - vec3f(0.055),
    clamped * 12.92,
    clamped <= vec3f(0.0031308)
  );
}

fn filmGrain(pixel: vec2f, t: f32) -> f32 {
  let phase = fract(t * 0.11) * 19.0;
  let p = pixel + vec2f(phase, phase * 0.73);
  return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715)))) - 0.5;
}

fn hash21(p: vec2f) -> f32 {
  var q = fract(p * vec2f(234.34, 435.345));
  q += dot(q, q + 34.23);
  return fract(q.x * q.y);
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = max(params.viewport, vec2f(1.0));
  let aspect = res.x / res.y;
  let t = params.time;
  let light = sat(params.themeLight);
  let isSheen = step(0.5, params.variant);
  let presence = sat(params.presence);
  let pulse = sat(params.pulse);

  let p = (uv - vec2f(0.5)) * vec2f(aspect, 1.0);
  let ptr = (params.pointer - vec2f(0.5)) * vec2f(aspect, 1.0);

  let cLilac = toLinear(vec3f(0.588, 0.557, 0.945)); // #968EF1
  let cLime  = toLinear(vec3f(0.788, 0.961, 0.424)); // #C9F56C
  let cCoral = toLinear(vec3f(0.922, 0.490, 0.506)); // #EB7D81
  let cCyan  = toLinear(vec3f(0.455, 0.855, 0.965)); // #74DAFA

  // Keep obsidian dark showcase ground in both dark and light themes so white
  // typography over the matrix and 3D security stack preserves >= 10:1 WCAG AA
  // contrast and transitions seamlessly from the dark .ios-shader-still--* stills.
  let darkGround  = toLinear(vec3f(0.059, 0.059, 0.075)); // #0F0F13
  let lightGround = toLinear(vec3f(0.075, 0.075, 0.106)); // #13131B
  let ground = mix(darkGround, lightGround, light);

  // =========================================================================
  // Variant 0: Phosphor dot-matrix + vertical row-tracked inspection beam
  // =========================================================================
  let pitch = max(14.0, min(res.x, res.y) * 0.028);
  let cellId = floor((uv * res) / pitch);
  let cellUv = fract((uv * res) / pitch) - vec2f(0.5);
  let cellDist = length(cellUv);
  let dotShape = 1.0 - smoothstep(0.09, 0.17, cellDist);
  let cellJitter = hash21(cellId);

  // Horizontal inspection beam aligned vertically to activeRow (0..1).
  let rowY = clamp(params.activeRow, 0.06, 0.94);
  let dy = uv.y - rowY;
  let beamCore = exp(-dy * dy * 48.0);
  let beamWide = exp(-dy * dy * 9.5);

  // Soft traveling horizontal probe wave sweeping across the active row.
  let sweepX = fract(t * 0.14 + rowY * 0.35);
  let sweepDelta = abs(uv.x - sweepX);
  let sweepWrap = min(sweepDelta, 1.0 - sweepDelta);
  let sweepGlow = exp(-sweepWrap * sweepWrap * 16.0) * beamCore;

  // Pointer spot over the matrix stage.
  let ptrDelta = p - ptr;
  let ptrSpot = exp(-dot(ptrDelta, ptrDelta) * 8.5) * presence;

  // Phosphor tint shifts subtly across the 6 rows between lilac, mint-lime, and coral.
  let rowTint = mix(
    mix(cLilac, cLime, smoothstep(0.12, 0.62, rowY)),
    cCoral,
    smoothstep(0.68, 0.96, rowY) * 0.55
  );
  let dotBaseColor = mix(toLinear(vec3f(0.32, 0.34, 0.42)), toLinear(vec3f(0.38, 0.40, 0.50)), light);
  let dotIntensity = mix(0.14, 0.16, light)
    + beamWide * mix(0.34, 0.30, light)
    + beamCore * (0.48 + 0.18 * sin(t * 2.2 + cellJitter * 6.2831))
    + sweepGlow * 0.45
    + ptrSpot * 0.36
    + pulse * beamCore * 0.35;

  var matrixCol = ground;
  matrixCol = mix(matrixCol, rowTint, sat(beamWide * mix(0.15, 0.14, light) + pulse * beamCore * mix(0.12, 0.11, light)));
  matrixCol = mix(matrixCol, mix(rowTint, cLime, 0.35), sat(sweepGlow * mix(0.14, 0.13, light)));
  matrixCol = mix(matrixCol, mix(dotBaseColor, rowTint, sat(beamWide * 0.85 + ptrSpot * 0.7)), sat(dotShape * dotIntensity));
  // Subtle hairline inspection rail right along activeRow.
  let railLine = 1.0 - smoothstep(0.0, 1.5 / res.y, abs(dy));
  matrixCol = mix(matrixCol, rowTint, sat(railLine * (0.14 + sweepGlow * 0.22 + pulse * 0.18) * mix(1.0, 0.92, light)));

  // =========================================================================
  // Variant 1: Iridescent diagonal glass-foil refraction sheen (3D Stack)
  // =========================================================================
  let ptrShift = (params.pointer - vec2f(0.5)) * mix(0.15, 0.85, presence);
  let diag = (p.x - ptrShift.x * 0.9) * 0.78 + (p.y - ptrShift.y * 0.7) * 0.62;
  let bandPhase = diag * 3.8 + sin(t * 0.42 + p.y * 2.4) * 0.32;

  // Spectral glass dispersion bands (lilac -> cyan -> lime -> coral).
  let s0 = 0.5 + 0.5 * cos(bandPhase * 3.14159);
  let s1 = 0.5 + 0.5 * cos(bandPhase * 3.14159 - 2.094);
  let s2 = 0.5 + 0.5 * cos(bandPhase * 3.14159 - 4.188);
  let foilSpectrum = normalize(cLilac * (0.4 + s0) + cCyan * (0.3 + s1) + cLime * (0.22 + s2) + cCoral * (0.18 + s0 * s2) + vec3f(0.001));

  // Primary diagonal glass specular blade reacting to pointer.
  let bladeCenter = (ptrShift.x * 0.65 + ptrShift.y * 0.45) + sin(t * 0.34) * 0.14;
  let blade = exp(-pow((diag - bladeCenter) * 4.4, 2.0));
  let secondaryBlade = exp(-pow((diag - bladeCenter + 0.24) * 7.2, 2.0));

  // Micro-brushed anisotropic glass lines.
  let microLines = 0.5 + 0.5 * sin((p.x * 0.72 + p.y * 0.69) * min(res.x, res.y) * 0.42);
  let anisotropy = mix(0.92, 1.08, microLines);

  // Subtle concentric architectural shield ring behind the stacked layers.
  let ringR = length(p);
  let shieldRing = exp(-pow((ringR - 0.34) * 28.0, 2.0)) * 0.42 + exp(-pow((ringR - 0.44) * 34.0, 2.0)) * 0.24;

  var sheenCol = ground;
  let foilEnergy = (blade * 0.55 + secondaryBlade * 0.34 + ptrSpot * 0.42) * anisotropy;
  sheenCol = mix(sheenCol, foilSpectrum, sat(foilEnergy * mix(0.54, 0.48, light)));
  sheenCol = mix(sheenCol, mix(cLilac, cCyan, 0.5), sat(shieldRing * mix(0.28, 0.24, light)));
  sheenCol = mix(sheenCol, vec3f(1.0), sat(blade * ptrSpot * mix(0.22, 0.18, light)));

  var col = mix(matrixCol, sheenCol, isSheen);

  // Soft perimeter grounding + film grain.
  let vignette = smoothstep(0.32, 0.96, length(p * vec2f(0.84, 0.94)));
  col = mix(col, ground * mix(0.76, 0.80, light), vignette * mix(0.45, 0.40, light));
  let grain = filmGrain(uv * res, t) * mix(0.02, 0.018, light);
  let outSrgb = clamp(toSrgb(col) + vec3f(grain), vec3f(0.0), vec3f(1.0));
  return vec4f(outSrgb, 1.0);
}
`

let preparedCache: ReturnType<typeof prepareShader> | undefined

export function prepareIosMatrixGlow(): ReturnType<typeof prepareShader> {
  preparedCache ??= prepareShader(iosMatrixGlowWgsl, "ios_matrix_glow.wgsl")
  return preparedCache
}
