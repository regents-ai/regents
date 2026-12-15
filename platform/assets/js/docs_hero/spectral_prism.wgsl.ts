/**
 * Bespoke WebGPU fragment shader (`vgpu 0.6.0`) for the Regents Labs Docs
 * homepage central hero (`/docs`).
 *
 * Visual language:
 * - Obsidian precision console framed by crisp 1px slate hairline rules.
 * - Left instrument rail: upper modular patch-matrix micro-LED array and
 *   lower chromatic spectral equalizer heatmap (cobalt -> gold -> crimson ->
 *   emerald -> telemetry bands).
 * - Upper-right main stage: exponential/hyperbolic luminous spectral prism
 *   wave rising cleanly from the glowing horizon seam with a fine serrated
 *   leading edge, sweeping through burnt crimson -> tangerine -> warm gold ->
 *   pearl white core -> electric violet, dissolving rightward into drifting
 *   crystalline diamond/square bokeh particles over pure obsidian space.
 * - Lower-right bay: subtle scrolling syntax-highlighted protocol telemetry
 *   lines beneath the iridescent horizon seam.
 */
import {prepareShader} from "@vgpu/wgsl/prepare"

export const docsSpectralPrismWgsl = /* wgsl */ `
struct DocsHeroParams {
  viewport: vec2f,
  time: f32,
  presence: f32,
  pointer: vec2f,
  mode: f32,
  compact: f32,
}
@group(0) @binding(0) var<uniform> params: DocsHeroParams;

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

fn hash11(p: f32) -> f32 {
  var x = fract(p * 0.1031);
  x *= x + 33.33;
  x *= x + x;
  return fract(x);
}

fn hash21(p: vec2f) -> f32 {
  var q = fract(p * vec2f(123.34, 456.21));
  q += dot(q, q + 45.32);
  return fract(q.x * q.y);
}

fn hash22(p: vec2f) -> vec2f {
  let n = sin(vec2f(dot(p, vec2f(127.1, 311.7)), dot(p, vec2f(269.5, 183.3))));
  return fract(n * 43758.5453);
}

fn valueNoise(p: vec2f) -> f32 {
  let i = floor(p);
  let f = fract(p);
  let u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2f(1.0, 0.0)), u.x),
    mix(hash21(i + vec2f(0.0, 1.0)), hash21(i + vec2f(1.0, 1.0)), u.x),
    u.y
  );
}

fn fbm(p: vec2f) -> f32 {
  var pos = p;
  var acc = 0.0;
  var amp = 0.5;
  let rot = mat2x2<f32>(0.80, -0.60, 0.60, 0.80);
  for (var i: i32 = 0; i < 4; i = i + 1) {
    acc += amp * valueNoise(pos);
    pos = rot * pos * 2.02 + vec2f(11.3, 5.9);
    amp *= 0.5;
  }
  return acc;
}

fn filmGrain(pixel: vec2f, t: f32) -> f32 {
  let phase = fract(t * 0.17) * 19.0;
  let p = pixel + vec2f(phase, phase * 0.53);
  return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715)))) - 0.5;
}

// Multi-layer crystalline diamond/square bokeh particles dissolving out of the wave.
fn crystalLayer(
  uv: vec2f,
  aspect: f32,
  scale: f32,
  drift: vec2f,
  density: f32,
  seedOffset: f32
) -> vec3f {
  let p = vec2f(uv.x * aspect, uv.y) * scale + drift;
  let cell = floor(p);
  let local = fract(p) - vec2f(0.5);

  var energy = 0.0;
  var tintMix = 0.0;
  var brightGlint = 0.0;

  for (var oy: i32 = -1; oy <= 1; oy = oy + 1) {
    for (var ox: i32 = -1; ox <= 1; ox = ox + 1) {
      let nb = cell + vec2f(f32(ox), f32(oy));
      let rnd = hash22(nb + vec2f(seedOffset, seedOffset * 1.7));
      let gate = hash21(nb + vec2f(seedOffset * 3.1, 7.4));
      if (gate < density) {
        let jitter = (rnd - vec2f(0.5)) * 0.72;
        let delta = local - (vec2f(f32(ox), f32(oy)) + jitter);
        // Faceted rotated square / crystalline flake metric.
        let angle = rnd.x * 1.5707;
        let c = cos(angle);
        let s = sin(angle);
        let rDelta = vec2f(c * delta.x - s * delta.y, s * delta.x + c * delta.y);
        let boxDist = max(abs(rDelta.x), abs(rDelta.y));
        let diamDist = (abs(delta.x) + abs(delta.y)) * 0.78;
        let shape = mix(boxDist, diamDist, step(0.45, rnd.y));
        let radius = mix(0.08, 0.27, pow(rnd.x, 1.4));
        let flake = smoothstep(radius + 0.05, radius * 0.35, shape);
        let twinkle = 0.62 + 0.38 * sin(params.time * (1.8 + rnd.y * 3.2) + rnd.x * 24.0);
        let contrib = flake * twinkle;
        if (contrib > energy) {
          energy = contrib;
          tintMix = rnd.y;
          brightGlint = smoothstep(0.76, 0.99, rnd.x) * flake;
        }
      }
    }
  }
  return vec3f(energy, tintMix, brightGlint);
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = max(params.viewport, vec2f(1.0));
  let aspect = res.x / res.y;
  let px = uv * res;
  let t = params.time;
  let compact = sat(params.compact);
  let mode = params.mode;

  // Architectural layout coordinates (matching reference video console proportions,
  // adapting gracefully on narrow mobile viewports).
  let railX = mix(0.19, 0.0, compact);
  let horizonY = mix(0.66, 0.70, compact);
  let inRail = step(uv.x, railX) * (1.0 - compact);
  let inUpper = step(uv.y, horizonY);

  // Obsidian ground and crisp 1px metallic slate hairline rules.
  let obsidian = toLinear(vec3f(0.012, 0.013, 0.022));
  let panelTint = toLinear(vec3f(0.022, 0.025, 0.040));
  let hairlineCol = toLinear(vec3f(0.32, 0.37, 0.49));

  // Mode-reactive secondary accent shift (0: Regents spectral, 1: Cloak violet,
  // 2: Techtree emerald-gold, 3: Protocol cyan-cobalt).
  let cCrimson = toLinear(vec3f(0.84, 0.21, 0.14));
  let cOrange  = toLinear(vec3f(0.98, 0.44, 0.14));
  let cGold    = toLinear(vec3f(0.99, 0.79, 0.24));
  let cPearl   = toLinear(vec3f(0.96, 0.96, 1.00));
  let cViolet  = toLinear(vec3f(0.64, 0.48, 0.96));
  let cCobalt  = toLinear(vec3f(0.31, 0.47, 0.98));
  let cEmerald = toLinear(vec3f(0.22, 0.80, 0.50));
  let cCyan    = toLinear(vec3f(0.30, 0.84, 0.92));

  let isCloak = smoothstep(0.5, 1.0, mode) * (1.0 - smoothstep(1.5, 2.0, mode));
  let isTechtree = smoothstep(1.5, 2.0, mode) * (1.0 - smoothstep(2.5, 3.0, mode));
  let isProtocols = smoothstep(2.5, 3.0, mode);

  let tailViolet = mix(
    mix(mix(cViolet, toLinear(vec3f(0.71, 0.53, 0.99)), isCloak), mix(cEmerald, cCyan, 0.35), isTechtree),
    mix(cCobalt, cCyan, 0.45),
    isProtocols
  );
  let leadWarm = mix(
    mix(cCrimson, toLinear(vec3f(0.78, 0.24, 0.46)), isCloak * 0.45),
    toLinear(vec3f(0.18, 0.68, 0.38)),
    isTechtree * 0.35
  );

  var col = obsidian;

  // Pointer coordinates and smooth halo.
  let ptrDelta = (uv - params.pointer) * vec2f(aspect, 1.0);
  let ptrDist = length(ptrDelta);
  let ptrInfluence = exp(-ptrDist * ptrDist * 7.5) * sat(params.presence);

  // =========================================================================
  // 1. UPPER-RIGHT MAIN STAGE: SWEEPING SPECTRAL PRISM PARTICLE WAVE
  // =========================================================================
  if (inRail < 0.5 && inUpper > 0.5) {
    let stageU = (uv.x - railX) / max(1.0 - railX, 0.001);
    let h = sat((horizonY - uv.y) / max(horizonY, 0.001));

    // Exponential/hyperbolic curve sweeping cleanly from the horizon up skyward,
    // shifted cleanly right so dark negative space frames the editorial typography.
    let sway = sin(h * 5.2 - t * 0.85) * 0.008 + cos(h * 2.7 + t * 0.42) * 0.005;
    let ptrPush = (params.pointer.x - 0.62) * 0.042 * ptrInfluence * (0.25 + 0.75 * h);
    let curveBase = mix(0.54, 0.42, compact);
    let curveSpan = mix(0.24, 0.28, compact);
    // Exponential knee right above the horizon seam (matching reference video's steep arc).
    let edgeX = curveBase - 0.34 * exp(-h * 7.8) + curveSpan * pow(h, 0.56) * 0.46 + sway + ptrPush;

    // Fine serrated oscilloscope teeth along the sharp leading edge.
    let scanRow = floor(px.y * 0.55);
    let toothNoise = hash11(scanRow + floor(t * 9.0) * 0.07) * 0.6 +
      0.4 * sin(px.y * 0.42 - t * 3.4);
    let toothAmp = (0.009 + 0.011 * toothNoise) * smoothstep(0.02, 0.14, h);
    let serratedEdge = edgeX - toothAmp;

    let d = stageU - serratedEdge;
    let bandScale = mix(0.95, 1.12, h);
    let dn = d / bandScale;

    // Fine horizontal ribbed texture running through the prism strata.
    let rib = 0.86 + 0.14 * sin(px.y * 1.15 + d * 85.0 - t * 2.2);
    let fineFbm = fbm(vec2f(stageU * 14.0 - t * 0.35, h * 18.0 + t * 0.25));

    // Sharp leading edge mask & core body opacity.
    let leadMask = smoothstep(-0.004, 0.007, dn);

    // Chromatic spectrum progression: crimson -> orange -> warm gold -> pearl -> violet.
    var prismCol = mix(leadWarm, cOrange, smoothstep(0.0, 0.045, dn));
    prismCol = mix(prismCol, cGold, smoothstep(0.038, 0.105, dn));
    prismCol = mix(prismCol, cPearl, smoothstep(0.105, 0.165, dn));
    prismCol = mix(prismCol, tailViolet, smoothstep(0.160, 0.255, dn));
    prismCol *= mix(0.88, 1.16, fineFbm) * rib;

    // Solid spectral body decays smoothly rightward as it shatters into crystals.
    let shatterNoise = fbm(vec2f(stageU * 20.0 - t * 0.45, uv.y * 24.0 + t * 0.30));
    let bodyFade = 1.0 - smoothstep(0.15 + shatterNoise * 0.08, 0.30 + shatterNoise * 0.11, dn);
    let bodyAlpha = sat(leadMask * bodyFade);

    // Warm micro-glow just ahead of the leading edge.
    let frontGlow = exp(-max(-dn, 0.0) * 65.0) * step(dn, 0.0) * smoothstep(0.01, 0.12, h);
    col += mix(cOrange, cGold, 0.35) * frontGlow * 0.24;

    // Composite the luminous prism core.
    col = mix(col, prismCol * 1.18, bodyAlpha);

    // Multi-scale crystalline bokeh dispersion dissolving into deep black right side.
    let disperseEnvelope =
      smoothstep(0.10, 0.18, dn) *
      (1.0 - smoothstep(0.24, 0.47, dn)) *
      smoothstep(-0.02, 0.08, h);

    if (disperseEnvelope > 0.005) {
      let cLarge = crystalLayer(
        uv,
        aspect,
        24.0,
        vec2f(-t * 0.24, t * 0.36),
        0.58 * disperseEnvelope + 0.14 * ptrInfluence,
        1.7
      );
      let cMed = crystalLayer(
        uv,
        aspect,
        46.0,
        vec2f(-t * 0.38, t * 0.54),
        0.72 * disperseEnvelope + 0.18 * ptrInfluence,
        5.3
      );
      let cFine = crystalLayer(
        uv,
        aspect,
        88.0,
        vec2f(-t * 0.55, t * 0.72),
        0.78 * disperseEnvelope,
        11.9
      );

      let flakeTintA = mix(tailViolet, cPearl, smoothstep(0.25, 0.85, cLarge.y));
      let flakeTintB = mix(cGold, tailViolet, smoothstep(0.15, 0.78, cMed.y));
      let flakeTintC = mix(cPearl, tailViolet, cFine.y);

      let farSparkle = smoothstep(0.26, 0.45, dn);
      let crystalCol =
        flakeTintA * cLarge.x * (0.95 + 0.45 * cLarge.z) +
        flakeTintB * cMed.x * 0.75 +
        flakeTintC * cFine.x * 0.55 +
        cPearl * (cLarge.z * 0.85 + cMed.z * 0.55) * (0.65 + 0.55 * farSparkle);

      col += crystalCol * sat(disperseEnvelope * 1.35);
    }

    // Horizon specular reflection sheen right along y = horizonY.
    let horizonBand = exp(-pow(h * 26.0, 2.0));
    let horizonSpan = smoothstep(0.02, 0.36, stageU) * (1.0 - smoothstep(0.76, 0.99, stageU));
    let horizonCol = mix(tailViolet, cPearl, smoothstep(0.22, 0.58, stageU));
    col += horizonCol * horizonBand * horizonSpan * 0.88;

    // Interactive cursor prism highlight.
    col += mix(cGold, tailViolet, 0.55) * ptrInfluence * 0.16;
  }

  // =========================================================================
  // 2. LOWER-RIGHT BAY: SCROLLING SYNTAX-HIGHLIGHTED TELEMETRY STREAM
  // =========================================================================
  if (inRail < 0.5 && inUpper < 0.5) {
    let stageU = (uv.x - railX) / max(1.0 - railX, 0.001);
    let bayV = (uv.y - horizonY) / max(1.0 - horizonY, 0.001);

    // Subtle cool obsidian reflection immediately below the glowing horizon.
    let seamBounce = exp(-bayV * 14.0) * smoothstep(0.05, 0.45, stageU) * (1.0 - smoothstep(0.78, 1.0, stageU));
    col += mix(tailViolet, cCobalt, 0.4) * seamBounce * 0.24;

    // Procedural scrolling syntax-highlighted protocol lines (micro-glyph blocks).
    let rowStep = 7.5;
    let scrolledY = (uv.y - horizonY) * res.y + t * 14.0;
    let rowId = floor(scrolledY / rowStep);
    let rowLocal = fract(scrolledY / rowStep);
    let glyphBand = smoothstep(0.18, 0.34, rowLocal) * (1.0 - smoothstep(0.56, 0.72, rowLocal));

    // Variable code indentation + line length per row.
    let indentBucket = floor(hash11(rowId * 1.37) * 5.0);
    let lineStart = 0.03 + indentBucket * 0.042 + 0.02 * sin(rowId * 0.31);
    let lineLen = 0.18 + hash11(rowId * 2.91 + 4.1) * 0.56;
    let inLine = step(lineStart, stageU) * step(stageU, lineStart + lineLen);

    // Discrete token segments along each code line.
    let charCell = floor((stageU - lineStart) * 95.0);
    let wordCell = floor((stageU - lineStart) * 16.0);
    let charOn = step(0.24, hash21(vec2f(charCell, rowId)));
    let spaceGap = step(0.16, hash21(vec2f(wordCell, rowId * 1.9 + 3.0)));
    let tokHash = hash21(vec2f(wordCell * 1.3, rowId * 0.73));

    var tokCol = toLinear(vec3f(0.45, 0.49, 0.56));
    if (tokHash < 0.20) {
      tokCol = cCrimson;
    } else if (tokHash < 0.36) {
      tokCol = cGold;
    } else if (tokHash < 0.48) {
      tokCol = cEmerald;
    } else if (tokHash < 0.58) {
      tokCol = cCyan;
    } else if (tokHash < 0.66) {
      tokCol = tailViolet;
    }

    let lineFade = (1.0 - smoothstep(0.75, 1.0, bayV)) * smoothstep(0.0, 0.06, bayV);
    let streamMask = glyphBand * inLine * charOn * spaceGap * lineFade;
    col += tokCol * streamMask * 0.62;
  }

  // =========================================================================
  // 3. LEFT PRECISION INSTRUMENT RAIL (PATCH MATRIX + SPECTRAL EQUALIZER)
  // =========================================================================
  if (inRail > 0.5) {
    let rx = uv.x / max(railX, 0.001);
    col = mix(obsidian, panelTint, 0.45);

    if (inUpper > 0.5) {
      // Upper patch-matrix micro-LED array & recessed fader rails.
      let ry = uv.y / max(horizonY, 0.001);
      let inFrame = step(0.08, rx) * step(rx, 0.92) * step(0.10, ry) * step(ry, 0.92);
      let gridP = vec2f((rx - 0.08) / 0.84 * 6.0, (ry - 0.10) / 0.82 * 12.0);
      let cell = floor(gridP);
      let fl = fract(gridP);

      // Subtle slot hairline outline.
      let slotBox = step(0.12, fl.x) * step(fl.x, 0.88) * step(0.22, fl.y) * step(fl.y, 0.78);
      let tickBar = step(0.16, fl.x) * step(fl.x, 0.48 + 0.34 * hash21(cell + vec2f(1.0, 2.0))) *
        step(0.42, fl.y) * step(fl.y, 0.58);

      let cellSeed = hash21(cell * 1.7 + vec2f(3.1, 7.2));
      let blink = step(0.68, fract(cellSeed + t * (0.14 + 0.18 * cellSeed)));
      let isActiveAccent = step(0.86, hash21(cell + vec2f(9.2, 4.4)));

      var ledCol = toLinear(vec3f(0.68, 0.74, 0.86));
      if (isActiveAccent > 0.5) {
        ledCol = mix(cOrange, cGold, step(0.5, cellSeed)) * 1.25;
      } else if (cellSeed > 0.74) {
        ledCol = mix(cEmerald, cCyan, 0.4) * 1.15;
      }

      col += panelTint * slotBox * inFrame * 0.95;
      col += ledCol * tickBar * inFrame * (0.34 + 0.66 * blink);

      // Crisp top console badge bar echoing the reference hardware rail.
      let badgeBar = step(0.36, rx) * step(rx, 0.86) * step(0.035, ry) * step(ry, 0.062);
      col = mix(col, toLinear(vec3f(0.84, 0.88, 0.96)), badgeBar * 0.82);

      // Bottom orange-red active master switch bar (echoing the reference console).
      let masterBar = step(0.42, rx) * step(rx, 0.78) * step(0.855, ry) * step(ry, 0.90);
      col = mix(col, cOrange * 1.25, masterBar * (0.85 + 0.15 * sin(t * 2.1)));
    } else {
      // Lower-left chromatic spectral equalizer block heatmap.
      let ey = (uv.y - horizonY) / max(1.0 - horizonY, 0.001);
      let inEq = step(0.14, rx) * step(rx, 0.92) * step(0.08, ey) * step(ey, 0.94);
      let ex = (rx - 0.14) / 0.78;

      let bandCount = 14.0;
      let bandIdx = floor(ey * bandCount);
      let bandLocal = fract(ey * bandCount);
      let barGap = step(0.10, bandLocal) * step(bandLocal, 0.90);

      // Animated equalizer bar lengths.
      let seed = hash11(bandIdx * 3.17 + 1.9);
      let wave = 0.5 + 0.5 * sin(t * (1.1 + seed * 1.6) + bandIdx * 0.95);
      let barLen = clamp(0.32 + 0.54 * seed + 0.16 * wave, 0.16, 0.98);
      // Segmented step-blocks across each horizontal band.
      let segX = floor(ex * 5.0) / 5.0;
      let segIntensity = 0.78 + 0.24 * hash21(vec2f(segX * 9.0, bandIdx));
      let inBar = step(ex, barLen) * barGap * inEq;

      // Chromatic gradient from top to bottom: cobalt -> saffron gold -> crimson -> emerald -> violet.
      let bn = bandIdx / bandCount;
      var eqCol = cCobalt;
      if (bn < 0.22) {
        eqCol = mix(cCobalt, toLinear(vec3f(0.52, 0.65, 1.00)), bn / 0.22);
      } else if (bn < 0.44) {
        eqCol = mix(cGold, toLinear(vec3f(0.96, 0.88, 0.34)), (bn - 0.22) / 0.22);
      } else if (bn < 0.64) {
        eqCol = mix(cCrimson, cOrange, (bn - 0.44) / 0.20);
      } else if (bn < 0.84) {
        eqCol = mix(cEmerald, toLinear(vec3f(0.18, 0.62, 0.42)), (bn - 0.64) / 0.20);
      } else {
        eqCol = mix(cOrange, tailViolet, (bn - 0.84) / 0.16);
      }

      col = mix(col, eqCol * segIntensity * 1.15, inBar);
    }
  }

  // =========================================================================
  // 4. CRISP 1PX ARCHITECTURAL HAIRLINE GRID DIVIDERS
  // =========================================================================
  let vRule = (1.0 - compact) * smoothstep(1.4, 0.2, abs(px.x - railX * res.x));
  let hRule = smoothstep(1.4, 0.2, abs(px.y - horizonY * res.y));
  let ruleEnergy = max(vRule * 0.55, hRule * 0.68);
  col = mix(col, hairlineCol, sat(ruleEnergy));

  // Soft outer frame vignette keeps typography effortlessly legible.
  let leftVignette = smoothstep(0.54, 0.18, uv.x) * (1.0 - inRail) * inUpper;
  col = mix(col, obsidian, leftVignette * 0.34);

  // Subtle pixel-locked film grain eliminates banding.
  let grain = filmGrain(px, t) * 0.018;
  let outSrgb = clamp(toSrgb(col) + vec3f(grain), vec3f(0.0), vec3f(1.0));
  return vec4f(outSrgb, 1.0);
}
`

let preparedCache: ReturnType<typeof prepareShader> | undefined

export function prepareDocsSpectralPrism(): ReturnType<typeof prepareShader> {
  preparedCache ??= prepareShader(docsSpectralPrismWgsl, "docs_spectral_prism.wgsl")
  return preparedCache
}
