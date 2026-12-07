/**
 * Patchbay scroll-journey constrained-geometry WGSL shader (`vgpu 0.6.0`).
 *
 * Visual language: Optical Prism & Tri-Plane Diagnostic Switchboard.
 * Precision drafting crosshairs, anti-aliased SDF reticles, stepped diffraction
 * planes for x402 (amber), CVEs (crimson), and WebMCP (emerald), converging into
 * a healed emerald prism and twin bilateral escrow brackets.
 */
export const patchbayJourneyWgsl = /* wgsl */ `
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

fn sdHex(p: vec2f, r: f32) -> f32 {
  let k = vec3f(-0.8660254, 0.5, 0.57735027);
  var q = abs(p);
  q -= 2.0 * min(dot(k.xy, q), 0.0) * k.xy;
  q -= vec2f(clamp(q.x, -k.z * r, k.z * r), r);
  return length(q) * sign(q.y);
}

fn sdSeg(p: vec2f, a: vec2f, b: vec2f) -> f32 {
  let pa = p - a;
  let ba = b - a;
  let h = sat(dot(pa, ba) / max(dot(ba, ba), 0.00001));
  return length(pa - ba * h);
}

// Smooth bell weight centered on integer chapter index k in [0..5].
fn chW(ch: f32, k: f32) -> f32 {
  let d = abs(ch - k);
  return 1.0 - smoothstep(0.0, 0.95, d);
}

// Blend linear colour cleanly on both dark and light grounds without whiteout.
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

  // Aspect-correct centered coordinates, y down to match DOM/SVG layout.
  let p = (uv - vec2f(0.5)) * vec2f(aspect, 1.0);

  let w0 = chW(ch, 0.0);
  let w1 = chW(ch, 1.0);
  let w2 = chW(ch, 2.0);
  let w3 = chW(ch, 3.0);
  let w4 = chW(ch, 4.0);
  let w5 = chW(ch, 5.0);

  let accentCol = u.accent.rgb;
  let cX402 = u.c1.rgb;
  let cCve = u.c2.rgb;
  let cWeb = u.c3.rgb;
  let ink = u.ink.rgb;

  // Base drafting ground with subtle corner vignette and architectural axis hairlines.
  var col = u.ground.rgb;
  let radialFade = exp(-dot(p, p) * 2.1);
  let activeHue = normalize(
    accentCol * (0.28 + w0 * 0.4 + w5 * 0.35) +
    cX402 * (w1 * 1.1 + w5 * 0.65) +
    cCve * (w0 * 0.85 + w2 * 1.15) +
    cWeb * (w3 * 1.15 + w4 * 1.25) +
    vec3f(0.001)
  );
  let washStrength = mix(0.11, 0.055, light);
  col = layer(col, activeHue, radialFade * (washStrength + pulse * 0.03), light);

  // Constrained architectural coordinate lattice (subtle ruled grid + intersection ticks).
  let cellPitch = 0.085;
  let gp = p - vec2f(0.0, -0.02);
  let cell = fract(gp / cellPitch + 0.5) - 0.5;
  let distCrossH = max(abs(cell.y) * cellPitch, abs(cell.x) * cellPitch - 0.0055);
  let distCrossV = max(abs(cell.x) * cellPitch, abs(cell.y) * cellPitch - 0.0055);
  let crossMark = 1.0 - smoothstep(px * 0.5, px * 1.6, min(distCrossH, distCrossV));
  let gridLine = max(
    aaLine(abs(cell.x) * cellPitch, px * 0.25, px),
    aaLine(abs(cell.y) * cellPitch, px * 0.25, px)
  );
  let outerMask = smoothstep(0.68, 0.12, length(p * vec2f(0.75, 1.0)));
  col = layer(col, ink, gridLine * mix(0.04, 0.045, light) * outerMask, light);
  col = layer(col, ink, crossMark * mix(0.12, 0.14, light) * outerMask, light);

  // Central optical reticle anchor aligned to the upper-center prism hub.
  let hub = vec2f(0.0, -0.11);
  let q = p - hub;
  let qr = length(q);
  let qa = atan2(q.y, q.x);

  // Subtle concentric precision rings shared across all chapters (morphing radii).
  let rInner = mix(0.155, 0.185, w4 + w5 * 0.5);
  let rOuter = mix(0.31, 0.355, w1 * 0.4 + w2 * 0.6 + w3 * 0.8 + w4);
  let ring1 = aaLine(qr - rInner, px * 0.7, px);
  let ring2 = aaLine(qr - rOuter, px * 0.55, px);
  // Crisp radial degree ticks around the outer ring (36 ticks).
  let tickPhase = abs(fract((qa + PI) / TAU * 36.0 + 0.5) - 0.5);
  let ticks = (1.0 - smoothstep(0.08, 0.16, tickPhase)) *
    smoothstep(rOuter - 0.014, rOuter - 0.011, qr) *
    (1.0 - smoothstep(rOuter + 0.011, rOuter + 0.014, qr));
  col = layer(col, accentCol, ring1 * mix(0.24, 0.22, light), light);
  col = layer(col, ink, (ring2 * 0.12 + ticks * 0.18), light);

  // --- CHAPTER 1 (w0): Blind Call — fractured 402 fault arc + crimson probe sweep ---
  if (w0 > 0.005) {
    let sweepAng = -PI * 0.65 + prog * 14.0;
    let dAng = fract((qa - sweepAng) / TAU + 1.0);
    let radar = smoothstep(0.28, 0.0, dAng) * smoothstep(0.34, 0.06, qr) * w0;
    let faultArc = aaLine(qr - 0.23, px * 1.1, px) * step(0.18, fract((qa + PI) / TAU * 6.0));
    let probeBeam = aaLine(sdSeg(p, vec2f(-0.26, -0.14), vec2f(0.26, -0.14)), px * 0.8, px);
    col = layer(col, cCve, (radar * 0.14 + faultArc * 0.42 + probeBeam * 0.22) * w0, light);
  }

  // --- CHAPTER 2 (w1): x402 Price Terms — isometric 45-deg stepped tariff lattice ---
  if (w1 > 0.005) {
    let rp = rot2(0.785398) * (p - vec2f(-0.18, 0.04));
    let isoCell = abs(fract(rp / 0.072 + 0.5) - 0.5) * 0.072;
    let isoGrid = max(aaLine(isoCell.x, px * 0.45, px), aaLine(isoCell.y, px * 0.45, px));
    let isoMask = 1.0 - smoothstep(0.16, 0.42, sdBox(p - vec2f(-0.14, 0.04), vec2f(0.34, 0.22), 0.04));
    let priceRuler = aaLine(p.y - 0.19, px * 0.7, px) * smoothstep(0.55, 0.1, abs(p.x));
    let barSweep = exp(-pow((p.x - mix(-0.42, 0.42, fract(ch))) * 5.0, 2.0));
    col = layer(col, cX402, (isoGrid * isoMask * 0.26 + priceRuler * 0.22 + barSweep * isoMask * 0.09) * w1, light);
  }

  // --- CHAPTER 3 (w2): Stack Audit / CVEs — concentric shield arcs + vertical lockfile scan ---
  if (w2 > 0.005) {
    let scanX = mix(-0.46, 0.46, smoothstep(1.3, 2.7, ch));
    let scanBeam = aaLine(p.x - scanX, px * 1.0, px) * smoothstep(0.42, 0.08, abs(p.y));
    let scanTrail = exp(-max(0.0, scanX - p.x) * 8.5) * step(p.x, scanX) * smoothstep(0.42, 0.08, abs(p.y));
    let hex1 = aaLine(sdHex(q, 0.21), px * 0.9, px);
    let hex2 = aaLine(sdHex(q, 0.285), px * 0.65, px);
    col = layer(col, cCve, (scanBeam * 0.45 + scanTrail * 0.11 + hex1 * 0.34 + hex2 * 0.18) * w2, light);
  }

  // --- CHAPTER 4 (w3): WebMCP Site Tools — orthogonal structured manifest node matrix ---
  if (w3 > 0.005) {
    let mPitch = vec2f(0.13, 0.105);
    let mp = p - vec2f(0.0, 0.05);
    let mc = (fract(mp / mPitch + 0.5) - 0.5) * mPitch;
    let nodeBox = aaLine(sdBox(mc, vec2f(0.036, 0.022), 0.005), px * 0.65, px);
    let nodeMask = 1.0 - smoothstep(0.02, 0.14, sdBox(mp, vec2f(0.44, 0.25), 0.02));
    let busLine = aaLine(sdSeg(p, vec2f(-0.42, 0.05), vec2f(0.42, 0.05)), px * 0.8, px);
    col = layer(col, cWeb, (nodeBox * nodeMask * 0.28 + busLine * 0.22) * w3, light);
  }

  // --- CHAPTER 5 (w4): Peer Fixes — tri-plane convergence rays + healed emerald prism ---
  if (w4 > 0.005) {
    let ray1 = aaLine(sdSeg(p, vec2f(-0.42, 0.22), hub), px * 0.95, px);
    let ray2 = aaLine(sdSeg(p, vec2f(0.0, 0.28), hub), px * 0.95, px);
    let ray3 = aaLine(sdSeg(p, vec2f(0.42, 0.22), hub), px * 0.95, px);
    let prism = aaLine(sdHex(rot2(prog * 1.4) * q, 0.185), px * 1.25, px);
    let healGlow = exp(-qr * qr * 16.0);
    col = layer(col, cX402, ray1 * 0.32 * w4, light);
    col = layer(col, cCve, ray2 * 0.28 * w4, light);
    col = layer(col, cWeb, (ray3 * 0.34 + prism * 0.48 + healGlow * 0.18) * w4, light);
  }

  // --- CHAPTER 6 (w5): Agent Offers — symmetrical bilateral escrow brackets & balance ---
  if (w5 > 0.005) {
    let offerY = 0.17;
    let leftBracket = aaLine(sdBox(p - vec2f(-0.27, offerY), vec2f(0.18, 0.095), 0.016), px * 1.0, px);
    let rightBracket = aaLine(sdBox(p - vec2f(0.27, offerY), vec2f(0.18, 0.095), 0.016), px * 1.0, px);
    let bridge = aaLine(sdSeg(p, vec2f(-0.09, offerY), vec2f(0.09, offerY)), px * 1.1, px);
    let diamond = aaLine(sdBox(rot2(0.785398) * (p - vec2f(0.0, offerY)), vec2f(0.048), 0.006), px * 1.15, px);
    let sealRing = aaLine(length(p - vec2f(0.0, offerY)) - 0.11, px * 0.75, px);
    col = layer(col, accentCol, (leftBracket + rightBracket) * 0.30 * w5, light);
    col = layer(col, cX402, (bridge * 0.42 + diamond * 0.55 + sealRing * 0.26) * w5, light);
  }

  // Subtle corner frame alignment ticks + precision scroll-progress gauge rail.
  let frameHalf = vec2f(aspect * 0.475, 0.465);
  let frameD = sdBox(p, frameHalf, 0.012);
  let frameLine = aaLine(frameD, px * 0.45, px);
  let ap = abs(p);
  let cornerMask = step(frameHalf.x - 0.045, ap.x) * step(frameHalf.y - 0.045, ap.y);
  let cornerTick = aaLine(frameD, px * 1.05, px) * cornerMask;
  let gaugeHalfW = frameHalf.x - 0.06;
  let gaugeEnd = mix(-gaugeHalfW, gaugeHalfW, sat(prog));
  let gaugeTrack = aaLine(sdSeg(p, vec2f(-gaugeHalfW, frameHalf.y), vec2f(gaugeHalfW, frameHalf.y)), px * 0.55, px);
  let gaugeFill = aaLine(sdSeg(p, vec2f(-gaugeHalfW, frameHalf.y), vec2f(gaugeEnd, frameHalf.y)), px * 1.15, px);
  col = layer(col, ink, (frameLine * mix(0.10, 0.12, light) + cornerTick * mix(0.26, 0.30, light) + gaugeTrack * 0.08), light);
  col = layer(col, activeHue, gaugeFill * (0.48 + pulse * 0.24), light);

  return vec4f(toSrgb(clamp(col, vec3f(0.0), vec3f(1.0))), 1.0);
}
`
