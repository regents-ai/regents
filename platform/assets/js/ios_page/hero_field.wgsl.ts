/**
 * Bespoke WebGPU fragment shader for the Regents iOS hero cards (`vgpu 0.6.0`).
 *
 * Variant 0 (`companion`): cool cobalt-lilac-mint atmospheric noise mesh with
 * subtle Bonjour LAN discovery ripples behind the Cloak Mac + iPhone card.
 * Variant 1 (`phone`): chromatic chapter aurora morphing smoothly across
 * Regents' three chapters — Lilac (#968EF1), Lime (#C9F56C), and Coral (#EB7D81)
 * — with fine pixel-locked film grain and dark/light theme adaptation.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"

export const iosHeroFieldWgsl = /* wgsl */ `
struct HeroFieldParams {
  viewport: vec2f,
  time: f32,
  presence: f32,
  pointer: vec2f,
  variant: f32,
  themeLight: f32,
  chapterMix: vec3f,
}
@group(0) @binding(0) var<uniform> params: HeroFieldParams;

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

fn hash21(p: vec2f) -> f32 {
  var q = fract(p * vec2f(123.34, 456.21));
  q += dot(q, q + 45.32);
  return fract(q.x * q.y);
}

fn valueNoise(p: vec2f) -> f32 {
  let i = floor(p);
  let f = fract(p);
  let u = f * f * (3.0 - 2.0 * f);
  let a = hash21(i);
  let b = hash21(i + vec2f(1.0, 0.0));
  let c = hash21(i + vec2f(0.0, 1.0));
  let d = hash21(i + vec2f(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn fbm(p: vec2f) -> f32 {
  var pos = p;
  var total = 0.0;
  var amp = 0.52;
  let rot = mat2x2<f32>(0.80, -0.60, 0.60, 0.80);
  for (var i: i32 = 0; i < 4; i = i + 1) {
    total += amp * valueNoise(pos);
    pos = rot * pos * 2.04 + vec2f(13.7, 7.3);
    amp *= 0.5;
  }
  return total;
}

fn filmGrain(pixel: vec2f, t: f32) -> f32 {
  let phase = fract(t * 0.13) * 17.0;
  let p = pixel + vec2f(phase, phase * 0.61);
  return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715)))) - 0.5;
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = max(params.viewport, vec2f(1.0));
  let aspect = res.x / res.y;
  let t = params.time;
  let light = sat(params.themeLight);
  let isPhone = step(0.5, params.variant);

  // Aspect-normalized coordinates centered at (0, 0).
  let p = (uv - vec2f(0.5)) * vec2f(aspect, 1.0);
  let ptr = (params.pointer - vec2f(0.5)) * vec2f(aspect, 1.0);
  let ptrDist = length(p - ptr);
  let ptrHalo = exp(-ptrDist * ptrDist * 5.2) * sat(params.presence);

  // Domain-warped organic mesh folds (Rex NoiseGradient-inspired fluid silk).
  let drift = vec2f(t * 0.075, -t * 0.055);
  let baseCoord = p * mix(2.15, 1.85, isPhone) + drift;
  let warpA = vec2f(
    fbm(baseCoord + vec2f(1.4, 3.2)),
    fbm(baseCoord + vec2f(5.7, 1.9) - drift * 0.7)
  );
  let warpB = fbm(baseCoord * 1.18 + (warpA - vec2f(0.5)) * 1.95 + vec2f(sin(t * 0.24) * 0.18, cos(t * 0.19) * 0.14));
  let ridge = 1.0 - abs(warpB * 2.0 - 1.0);
  let ribbon = pow(sat(ridge), 2.15);

  // Regents palette in linear light.
  let cLilac = toLinear(vec3f(0.588, 0.557, 0.945));   // #968EF1
  let cLime  = toLinear(vec3f(0.788, 0.961, 0.424));   // #C9F56C
  let cCoral = toLinear(vec3f(0.922, 0.490, 0.506));   // #EB7D81
  let cBlue  = toLinear(vec3f(0.329, 0.486, 0.969));   // #547CF7
  let cMint  = toLinear(vec3f(0.369, 0.918, 0.831));   // #5EEAD4

  // All four shader cards remain obsidian dark showcase surfaces in both dark
  // and light page themes so white foreground copy preserves >= 10:1 WCAG AA
  // contrast and WebGPU matches the dark .ios-shader-still--* fallbacks.
  let darkGround  = toLinear(vec3f(0.063, 0.063, 0.078)); // #101014
  let lightGround = toLinear(vec3f(0.078, 0.078, 0.110)); // #14141C
  let ground = mix(darkGround, lightGround, light);

  // Normalize chapter weights safely so zero vectors still default to lilac.
  let mixSum = max(params.chapterMix.x + params.chapterMix.y + params.chapterMix.z, 0.001);
  let w = params.chapterMix / mixSum;

  // --- Variant 0: Companion card (cool blue-lilac-mint mesh + LAN discovery rings) ---
  let compSweep = sat(0.5 + 0.5 * sin(p.x * 2.4 - p.y * 1.9 + warpA.x * 3.1 + t * 0.28));
  let compPrimary = mix(cBlue, cLilac, compSweep);
  let compAccent = mix(cMint, cLilac, warpA.y);
  let compAurora = mix(compPrimary, compAccent, smoothstep(0.28, 0.78, warpB));

  // Subtle concentric Bonjour LAN signal rings radiating near upper center.
  let lanCenter = vec2f(0.0, -0.14);
  let lanR = length(p - lanCenter);
  let lanWave = pow(sat(0.5 + 0.5 * cos(lanR * 24.0 - t * 1.4)), 6.0);
  let lanFade = exp(-lanR * lanR * 3.4) * smoothstep(0.04, 0.16, lanR);

  let compEnergy = (0.28 + 0.56 * ribbon) * exp(-dot(p - vec2f(0.0, -0.06), p - vec2f(0.0, -0.06)) * 1.15);
  var compCol = mix(ground, compAurora, sat(compEnergy * mix(0.60, 0.54, light)));
  compCol = mix(compCol, compAccent, sat(lanWave * lanFade * mix(0.28, 0.25, light)));
  compCol = mix(compCol, mix(cMint, cLilac, 0.5), sat(ptrHalo * mix(0.26, 0.22, light)));

  // --- Variant 1: Phone card (rich Lilac / Lime / Coral chapter aurora) ---
  let chapterPrimary = cLilac * w.x + cLime * w.y + cCoral * w.z;
  let chapterSecondary = cBlue * w.x + cMint * w.y + cLilac * w.z;
  let chapterWarm = cCoral * w.x + cLilac * w.y + cLime * w.z;

  let arcA = exp(-dot(p - vec2f(-0.22, -0.22), p - vec2f(-0.22, -0.22)) * 1.75);
  let arcB = exp(-dot(p - vec2f(0.24, 0.18), p - vec2f(0.24, 0.18)) * 1.55);
  let phoneSilhouetteRim = exp(-pow(length(p * vec2f(1.25, 0.85)) - 0.34, 2.0) * 14.0);

  let auroraTint = mix(
    mix(chapterPrimary, chapterSecondary, smoothstep(0.2, 0.82, warpA.x)),
    chapterWarm,
    smoothstep(0.45, 0.92, warpB) * 0.42
  );
  let phoneEnergy = (0.34 + 0.64 * ribbon) * (0.48 + 0.68 * max(arcA, arcB));
  var phoneCol = mix(ground, auroraTint, sat(phoneEnergy * mix(0.68, 0.60, light)));
  phoneCol = mix(phoneCol, chapterPrimary, sat(phoneSilhouetteRim * mix(0.32, 0.28, light)));
  phoneCol = mix(phoneCol, mix(chapterPrimary, vec3f(1.0), 0.22), sat(ptrHalo * mix(0.30, 0.24, light)));

  var col = mix(compCol, phoneCol, isPhone);

  // Soft edge vignette keeps the obsidian showcase card grounded in both themes.
  let edgeDist = length(p * vec2f(0.82, 0.95));
  let vignette = smoothstep(0.25, 0.92, edgeDist);
  col = mix(col, ground * mix(0.72, 0.78, light), vignette * mix(0.48, 0.42, light));

  // Fine pixel-locked film grain prevents gradient banding.
  let grain = filmGrain(uv * res, t) * mix(0.024, 0.020, light);
  let outSrgb = clamp(toSrgb(col) + vec3f(grain), vec3f(0.0), vec3f(1.0));
  return vec4f(outSrgb, 1.0);
}
`

let preparedCache: ReturnType<typeof prepareShader> | undefined

export function prepareIosHeroField(): ReturnType<typeof prepareShader> {
  preparedCache ??= prepareShader(iosHeroFieldWgsl, "ios_hero_field.wgsl")
  return preparedCache
}
