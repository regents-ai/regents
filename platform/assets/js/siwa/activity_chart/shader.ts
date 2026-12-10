/**
 * SIWA Site Daily Activity telemetry chart WGSL shader (`vgpu 0.6.0`).
 *
 * Inspired by the crisp telemetry bar chart in `infobuttons.mp4` paired with
 * the restrained luminous active highlight of `halo.mp4`:
 * - Storage buffer holds up to 96 daily bars: `vec4f(verifiedNorm, refusedNorm, activeWeight, 0)`.
 * - Draws quiet horizontal telemetry gridlines, soft vertical-gradient verified
 *   bars, stacked amber refused caps, a dashed/luminous active-day column frame,
 *   and a subtle top-cap halo glint on the hovered or latest active day.
 * - Premultiplied alpha overlay (`alphaMode: "premultiplied"`) so dark & light
 *   `.siwa-chart` sunken backgrounds shine seamlessly underneath.
 */
export const siwaActivityChartWgsl = /* wgsl */ `
struct ChartUniforms {
  // xy: pixel size, z: count (1..96), w: dpr
  bounds: vec4f,
  // x: hovered index (-1 if none), y: hover presence (0..1), z: light mode (0|1), w: latest active index
  state: vec4f,
  ink: vec4f,
  verified: vec4f,
  refused: vec4f,
  glow: vec4f,
}
@group(0) @binding(0) var<uniform> u: ChartUniforms;
@group(0) @binding(1) var<storage, read> bars: array<vec4f>;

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
  let countF = max(1.0, u.bounds.z);
  let countU = u32(clamp(u.bounds.z, 1.0, 96.0));
  let dpr = max(u.bounds.w, 1.0);
  let hoverIdx = u.state.x;
  let hoverMix = sat(u.state.y);
  let light = u.state.z;
  let latestIdx = u.state.w;

  let padX = 2.0 * dpr;
  let padTop = 6.0 * dpr;
  let padBot = 2.0 * dpr;
  let plotSize = max(size - vec2f(padX * 2.0, padTop + padBot), vec2f(1.0));
  let p = uv * size - vec2f(padX, padTop);

  // Coordinate inside plot area: x in 0..plotSize.x, yFromBot in 0..plotSize.y
  let inPlot = step(0.0, p.x) * step(p.x, plotSize.x) * step(0.0, p.y) * step(p.y, plotSize.y);
  let yFromBot = plotSize.y - p.y;
  let yNorm = yFromBot / plotSize.y;

  var col = vec3f(0.0);
  var alpha = 0.0;

  // Quiet horizontal telemetry reference rules at 33%, 66%, 100% + baseline.
  let gridAlpha = mix(0.085, 0.11, light);
  for (var g: i32 = 0; g < 3; g = g + 1) {
    let gy = f32(g) * (plotSize.y / 3.0);
    let lineDist = abs(p.y - gy);
    let lineMask = (1.0 - smoothstep(0.0, 1.0 * dpr, lineDist)) * inPlot;
    // Dotted horizontal cadence
    let dash = step(0.35, fract(p.x / (6.0 * dpr)));
    let a = lineMask * dash * gridAlpha;
    col = mix(col, u.ink.rgb, a);
    alpha = sat(alpha + a * (1.0 - alpha));
  }

  // Baseline hairline
  let baseMask = (1.0 - smoothstep(0.0, 1.0 * dpr, abs(yFromBot - 0.5 * dpr))) * inPlot;
  let baseA = baseMask * mix(0.16, 0.2, light);
  col = mix(col, u.ink.rgb, baseA);
  alpha = sat(alpha + baseA * (1.0 - alpha));

  // Locate the column under this pixel.
  let colW = plotSize.x / countF;
  let rawIdx = floor(p.x / colW);
  if (inPlot > 0.5 && rawIdx >= 0.0 && rawIdx < countF) {
    let idx = min(u32(rawIdx), countU - 1u);
    let data = bars[idx];
    let verNorm = sat(data.x);
    let refNorm = sat(data.y);
    let totNorm = sat(verNorm + refNorm);

    let localX = p.x - (rawIdx + 0.5) * colW;
    let gapPx = clamp(colW * 0.2, 1.0 * dpr, 3.0 * dpr);
    let halfBarW = max(1.0 * dpr, (colW - gapPx) * 0.5);
    let cornerR = min(halfBarW * 0.45, 2.5 * dpr);

    // Distance from hover focus (smooth proximity highlight across neighbors).
    let isHovered = select(0.0, exp(-pow((rawIdx - hoverIdx) * 1.15, 2.0)) * hoverMix, hoverIdx >= 0.0);
    let isExactHover = select(0.0, 1.0 - smoothstep(0.0, 0.6, abs(rawIdx - hoverIdx)), hoverIdx >= 0.0) * hoverMix;
    let isLatest = select(0.0, 1.0 - smoothstep(0.0, 0.5, abs(rawIdx - latestIdx)), latestIdx >= 0.0);

    // Subtle column well tint (matching recessed bar track + brighter on active column).
    let trackBox = sdRoundedBox(
      vec2f(localX, yFromBot - plotSize.y * 0.5),
      vec2f(halfBarW, plotSize.y * 0.5),
      cornerR
    );
    let trackMask = 1.0 - smoothstep(-0.5 * dpr, 0.75 * dpr, trackBox);
    let trackBaseA = mix(0.05, 0.06, light) + isExactHover * mix(0.10, 0.08, light);
    let trackCol = mix(u.ink.rgb, u.verified.rgb, isExactHover * 0.55);
    col = mix(col, trackCol, trackMask * trackBaseA);
    alpha = sat(alpha + trackMask * trackBaseA * (1.0 - alpha));

    // Dashed vertical halo guide on the hovered column (or subtle marker on latest day).
    let guideStrength = max(isExactHover, isLatest * (1.0 - hoverMix) * 0.45);
    if (guideStrength > 0.02) {
      let edgeDist = abs(abs(localX) - halfBarW);
      let edgeLine = 1.0 - smoothstep(0.0, 1.0 * dpr, edgeDist);
      let vDash = step(0.42, fract(yFromBot / (5.5 * dpr)));
      let guideA = edgeLine * vDash * guideStrength * mix(0.32, 0.24, light);
      col = mix(col, u.verified.rgb, guideA);
      alpha = sat(alpha + guideA * (1.0 - alpha));
    }

    // Verified bar segment (bottom-aligned).
    let verH = verNorm * plotSize.y;
    if (verH > 0.5) {
      let boxD = sdRoundedBox(
        vec2f(localX, yFromBot - verH * 0.5),
        vec2f(halfBarW, verH * 0.5),
        cornerR
      );
      let mask = 1.0 - smoothstep(-0.5 * dpr, 0.75 * dpr, boxD);
      let gradT = sat(yFromBot / max(verH, 1.0));
      let bodyBase = mix(u.verified.rgb * 0.68, u.verified.rgb, 0.35 + gradT * 0.65);
      // Slight luminous lift at the top crest and on hovered bar.
      let capGlow = smoothstep(0.78, 1.0, gradT) * (0.14 + isHovered * 0.28 + isLatest * 0.14);
      let barCol = mix(bodyBase, mix(u.verified.rgb, vec3f(1.0), 0.55), capGlow);
      let dimOthers = mix(1.0, 0.62 + isHovered * 0.38, hoverMix * 0.45);
      let barA = mask * (0.86 + isExactHover * 0.14) * dimOthers;
      col = mix(col, barCol, barA);
      alpha = sat(alpha + barA * (1.0 - alpha));
    }

    // Refused bar segment (stacked cleanly directly above verified).
    let refH = refNorm * plotSize.y;
    if (refH > 0.5) {
      let refMid = verH + refH * 0.5;
      let boxD = sdRoundedBox(
        vec2f(localX, yFromBot - refMid),
        vec2f(halfBarW, refH * 0.5),
        cornerR
      );
      let mask = 1.0 - smoothstep(-0.5 * dpr, 0.75 * dpr, boxD);
      let gradT = sat((yFromBot - verH) / max(refH, 1.0));
      let refCol = mix(u.refused.rgb * 0.78, u.refused.rgb, 0.4 + gradT * 0.6);
      let refA = mask * (0.9 + isExactHover * 0.1);
      col = mix(col, refCol, refA);
      alpha = sat(alpha + refA * (1.0 - alpha));
    }

    // Whisper-soft halo glint just above the active bar's crest (Halo "One Light").
    if (totNorm > 0.01 && (isExactHover > 0.05 || isLatest > 0.5)) {
      let topY = totNorm * plotSize.y;
      let glintDist = length(vec2f(localX / max(halfBarW * 2.2, 1.0), (yFromBot - topY) / (10.0 * dpr)));
      let glintW = max(isExactHover * 0.42, isLatest * (1.0 - hoverMix) * 0.18);
      let glintA = exp(-glintDist * glintDist * 2.4) * glintW * mix(1.0, 0.55, light);
      let glintCol = select(u.verified.rgb, u.glow.rgb, refNorm > verNorm);
      col = mix(col, mix(glintCol, vec3f(1.0), 0.35), glintA);
      alpha = sat(alpha + glintA * (1.0 - alpha));
    }
  }

  let outAlpha = sat(alpha);
  if (outAlpha < 0.001) {
    return vec4f(0.0, 0.0, 0.0, 0.0);
  }
  let srgb = toSrgb(clamp(col, vec3f(0.0), vec3f(1.0)));
  return vec4f(srgb * outAlpha, outAlpha);
}
`
