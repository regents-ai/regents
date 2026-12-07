/**
 * Autolaunch scroll-journey constrained-geometry WGSL shader (`vgpu 0.6.0`).
 *
 * Visual language: Precision Financial Instrument, 24/7 Orbital Dial, Uniswap v4
 * Uniform Clearing Curve, and Immutable Locked LP Vault.
 */
export const autolaunchJourneyWgsl = /* wgsl */ `
struct Uniforms {
  viewport: vec4f,
  state: vec4f,
  ground: vec4f,
  ink: vec4f,
  accent: vec4f,
  c1: vec4f,
  c2: vec4f,
  c3: vec4f,
}
@group(0) @binding(0) var<uniform> u: Uniforms;

const PI: f32 = 3.14159265359;
const TAU: f32 = 6.28318530718;

fn sat(v: f32) -> f32 { return clamp(v, 0.0, 1.0); }

fn toSrgb(c: vec3f) -> vec3f {
  return select(1.055 * pow(c, vec3f(1.0 / 2.4)) - vec3f(0.055), c * 12.92, c <= vec3f(0.0031308));
}

fn rot2(a: f32) -> mat2x2<f32> {
  let c = cos(a);
  let s = sin(a);
  return mat2x2<f32>(c, -s, s, c);
}

fn aaLine(d: f32, halfW: f32, px: f32) -> f32 {
  return 1.0 - smoothstep(halfW, halfW + px * 1.45, abs(d));
}

fn sdBox(p: vec2f, b: vec2f, r: f32) -> f32 {
  let q = abs(p) - b + vec2f(r);
  return length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

fn sdSeg(p: vec2f, a: vec2f, b: vec2f) -> f32 {
  let pa = p - a;
  let ba = b - a;
  let h = sat(dot(pa, ba) / max(dot(ba, ba), 0.00001));
  return length(pa - ba * h);
}

fn chW(ch: f32, k: f32) -> f32 {
  return 1.0 - smoothstep(0.0, 0.95, abs(ch - k));
}

fn layer(base: vec3f, tint: vec3f, alpha: f32, light: f32) -> vec3f {
  let a = sat(alpha);
  let lifted = mix(tint, tint * 0.72, light);
  return mix(base, lifted, a);
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = max(u.viewport.xy, vec2f(1.0));
  let prog = u.viewport.z;
  let ch = u.viewport.w;
  let light = u.state.x;
  let pulse = u.state.y;
  let aspect = u.state.z;
  let px = 1.0 / min(res.x, res.y);

  let p = (uv - vec2f(0.5)) * vec2f(aspect, 1.0);

  let w0 = chW(ch, 0.0);
  let w1 = chW(ch, 1.0);
  let w2 = chW(ch, 2.0);
  let w3 = chW(ch, 3.0);
  let w4 = chW(ch, 4.0);
  let w5 = chW(ch, 5.0);

  let cTangerine = u.accent.rgb;
  let cBase = u.c1.rgb;
  let cRobinhood = u.c2.rgb;
  let cVault = u.c3.rgb;
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  // Ambient directional wash biased to active rail colour.
  let activeCol = normalize(
    cTangerine * (w0 * 0.9 + w3 * 1.2 + w5 * 0.9) +
    cBase * (w1 * 1.25 + w5 * 0.45) +
    cRobinhood * (w2 * 1.25 + w5 * 0.45) +
    cVault * (w4 * 1.3) +
    vec3f(0.001)
  );
  let wash = exp(-dot(p - vec2f(0.0, -0.04), p - vec2f(0.0, -0.04)) * 2.2);
  col = layer(col, activeCol, wash * (mix(0.11, 0.055, light) + pulse * 0.03), light);

  // Precision financial log-ruler & coordinate grid.
  let pitch = 0.08;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let gridH = aaLine(cell.y, px * 0.22, px);
  let gridV = aaLine(cell.x, px * 0.22, px);
  let dotNode = 1.0 - smoothstep(px * 1.1, px * 2.0, length(cell));
  let mask = smoothstep(0.75, 0.14, length(p * vec2f(0.7, 1.0)));
  col = layer(col, ink, max(gridH, gridV) * mix(0.038, 0.045, light) * mask, light);
  col = layer(col, ink, dotNode * mix(0.13, 0.15, light) * mask, light);

  // --- CHAPTER 1 (w0): Non-Custodial Keys — radial signing compass + precision crosshairs ---
  if (w0 > 0.005) {
    let c = vec2f(0.0, -0.06);
    let q = p - c;
    let r = length(q);
    let a = atan2(q.y, q.x);
    let ringA = aaLine(r - 0.18, px * 0.9, px);
    let ringB = aaLine(r - 0.29, px * 0.65, px);
    let crossH = aaLine(q.y, px * 0.5, px) * smoothstep(0.36, 0.20, abs(q.x)) * step(0.19, abs(q.x));
    let crossV = aaLine(q.x, px * 0.5, px) * smoothstep(0.36, 0.20, abs(q.y)) * step(0.19, abs(q.y));
    let ticks = (1.0 - smoothstep(0.07, 0.14, abs(fract((a + PI) / TAU * 24.0 + 0.5) - 0.5))) *
      smoothstep(0.275, 0.28, r) * (1.0 - smoothstep(0.30, 0.305, r));
    col = layer(col, cTangerine, (ringA * 0.42 + crossH * 0.35 + crossV * 0.35 + ticks * 0.26) * w0, light);
    col = layer(col, ink, ringB * 0.16 * w0, light);
  }

  // --- CHAPTER 2 (w1): Base Tokenized Stocks — stepped orderbook depth contours ---
  if (w1 > 0.005) {
    let bx = p.x + 0.08;
    let stepIdx = floor((bx + 0.55) / 0.075);
    let depthY = 0.24 - 0.14 * (0.35 + 0.65 * sat(sin(stepIdx * 1.15 + 0.6) * 0.5 + 0.5)) - 0.08 * sat(bx + 0.4);
    let stepEdge = aaLine(p.y - depthY, px * 0.95, px);
    let underFill = smoothstep(depthY - px * 2.0, depthY + 0.01, p.y) * (1.0 - smoothstep(0.24, 0.28, p.y));
    let colLines = aaLine((fract((bx + 0.55) / 0.075) - 0.5) * 0.075, px * 0.4, px) * underFill;
    let bounds = 1.0 - smoothstep(0.46, 0.52, abs(p.x));
    col = layer(col, cBase, (stepEdge * 0.46 + underFill * 0.09 + colLines * 0.16) * bounds * w1, light);
  }

  // --- CHAPTER 3 (w2): 24/7 Robinhood Chain — continuous 24-hour orbital dial (zero close gap) ---
  if (w2 > 0.005) {
    let c = vec2f(0.06, -0.02);
    let q = p - c;
    let r = length(q);
    let a = atan2(q.y, q.x);
    let dialOuter = aaLine(r - 0.33, px * 0.9, px);
    let dialInner = aaLine(r - 0.24, px * 0.65, px);
    // 24 crisp hour notches around the orbital ring.
    let hourPhase = abs(fract((a + PI) / TAU * 24.0 + 0.5) - 0.5);
    let hourTicks = (1.0 - smoothstep(0.06, 0.13, hourPhase)) *
      smoothstep(0.295, 0.30, r) * (1.0 - smoothstep(0.325, 0.33, r));
    // Sweeping live 24/7 hand tied to scroll progress.
    let handAng = -PI * 0.5 + prog * TAU * 2.0;
    let handDir = vec2f(cos(handAng), sin(handAng));
    let hand = aaLine(sdSeg(q, vec2f(0.0), handDir * 0.32), px * 0.9, px);
    let trail = smoothstep(0.30, 0.0, fract((handAng - a) / TAU + 1.0)) *
      smoothstep(0.24, 0.25, r) * (1.0 - smoothstep(0.325, 0.33, r));
    col = layer(col, cRobinhood, (dialOuter * 0.36 + hourTicks * 0.35 + hand * 0.42 + trail * 0.18) * w2, light);
    col = layer(col, cBase, dialInner * 0.22 * w2, light);
  }

  // --- CHAPTER 4 (w3): Fair Clearing (Uniswap v4 CCA) — hyperbolic curve + uniform clearing laser ---
  if (w3 > 0.005) {
    let xNorm = sat((p.x + 0.52) / 1.04);
    // Smooth monotonically decreasing clearing curve y(x) = -0.26 + 0.48 * x^0.75
    let curveY = -0.24 + 0.44 * pow(max(xNorm, 0.001), 0.72);
    let curve = aaLine(p.y - curveY, px * 1.15, px) * smoothstep(0.56, 0.48, abs(p.x));
    // Uniform clearing price plane settles from high to equilibrium as chapter 4 scrubs.
    let settleT = smoothstep(2.4, 3.35, ch);
    let clearY = mix(-0.14, 0.03, settleT);
    let laser = aaLine(p.y - clearY, px * 1.1, px) * smoothstep(0.56, 0.48, abs(p.x));
    let laserGlow = exp(-pow((p.y - clearY) * 26.0, 2.0)) * smoothstep(0.56, 0.44, abs(p.x));
    let clearZone = smoothstep(clearY + px * 2.0, clearY - 0.01, p.y) *
      smoothstep(curveY - px * 2.0, curveY + 0.01, p.y) *
      smoothstep(0.54, 0.48, abs(p.x));
    col = layer(col, cTangerine, (curve * 0.44 + laser * 0.58 + laserGlow * 0.16 + clearZone * 0.10) * w3, light);
  }

  // --- CHAPTER 5 (w4): Locked Liquidity & Staker Fees — counter-rotating vault rings ---
  if (w4 > 0.005) {
    let c = vec2f(0.0, -0.02);
    let q = p - c;
    let r = length(q);
    let r1 = rot2(ch * 0.65) * q;
    let r2 = rot2(-ch * 0.45) * q;
    let sq1 = aaLine(sdBox(r1, vec2f(0.175), 0.024), px * 1.05, px);
    let sq2 = aaLine(sdBox(r2, vec2f(0.245), 0.032), px * 0.85, px);
    let ringOut = aaLine(r - 0.34, px * 0.7, px);
    let feePulse = aaLine(fract(r * 5.0 - prog * 3.0) - 0.5, px * 0.6, px) *
      smoothstep(0.18, 0.24, r) * (1.0 - smoothstep(0.36, 0.44, r));
    col = layer(col, cVault, (sq1 * 0.46 + ringOut * 0.28 + feePulse * 0.22) * w4, light);
    col = layer(col, cTangerine, sq2 * 0.34 * w4, light);
  }

  // --- CHAPTER 6 (w5): Agent Desk — dual-chain Base <-> Robinhood spread rails ---
  if (w5 > 0.005) {
    let leftRail = aaLine(sdBox(p - vec2f(-0.30, -0.04), vec2f(0.19, 0.26), 0.018), px * 0.9, px);
    let rightRail = aaLine(sdBox(p - vec2f(0.30, -0.04), vec2f(0.19, 0.26), 0.018), px * 0.9, px);
    let bridge1 = aaLine(sdSeg(p, vec2f(-0.11, -0.14), vec2f(0.11, -0.14)), px * 0.95, px);
    let bridge2 = aaLine(sdSeg(p, vec2f(-0.11, -0.04), vec2f(0.11, -0.04)), px * 0.95, px);
    let bridge3 = aaLine(sdSeg(p, vec2f(-0.11, 0.06), vec2f(0.11, 0.06)), px * 0.95, px);
    col = layer(col, cBase, leftRail * 0.36 * w5, light);
    col = layer(col, cRobinhood, rightRail * 0.36 * w5, light);
    col = layer(col, cTangerine, (bridge1 + bridge2 + bridge3) * 0.38 * w5, light);
  }

  // Crisp outer precision instrument frame + corner brackets + scroll-progress gauge rail.
  let frameHalf = vec2f(aspect * 0.475, 0.465);
  let frameD = sdBox(p, frameHalf, 0.012);
  let frame = aaLine(frameD, px * 0.45, px);
  let ap = abs(p);
  let cornerMask = step(frameHalf.x - 0.045, ap.x) * step(frameHalf.y - 0.045, ap.y);
  let cornerTick = aaLine(frameD, px * 1.05, px) * cornerMask;
  let gaugeHalfW = frameHalf.x - 0.06;
  let gaugeEnd = mix(-gaugeHalfW, gaugeHalfW, sat(prog));
  let gaugeTrack = aaLine(sdSeg(p, vec2f(-gaugeHalfW, frameHalf.y), vec2f(gaugeHalfW, frameHalf.y)), px * 0.55, px);
  let gaugeFill = aaLine(sdSeg(p, vec2f(-gaugeHalfW, frameHalf.y), vec2f(gaugeEnd, frameHalf.y)), px * 1.15, px);
  col = layer(col, ink, (frame * mix(0.10, 0.12, light) + cornerTick * mix(0.26, 0.30, light) + gaugeTrack * 0.08), light);
  col = layer(col, activeCol, gaugeFill * (0.48 + pulse * 0.24), light);

  return vec4f(toSrgb(clamp(col, vec3f(0.0), vec3f(1.0))), 1.0);
}
`
