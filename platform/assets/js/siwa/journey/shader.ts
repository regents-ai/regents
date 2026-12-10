/**
 * SIWA 4-chapter scroll-journey studio bench WGSL shader (`vgpu 0.6.0`).
 *
 * Restraint-first studio lighting tracking SIWA's four verification stages:
 * - Stage 01 (Agent Key): crisp keygen halo around the local agent key chamber
 * - Stage 02 (Signed Request + PQ Hybrid): dual-signature corridor glow (RFC 9421 + ML-DSA-65)
 * - Stage 03 (Verified Signals): warm signal-ring halo behind Hello Cards, ERC-8004, and AgentBook
 * - Stage 04 (5-Minute Site SDK): clean emerald verify-bay illumination under `checkAgent(request)`
 * - Subtle studio coordinate dot field, quiet 13-block Regent Crown relief watermark,
 *   and crisp 1px scroll-progress hairline along the lower rim.
 */
export const siwaJourneyWgsl = /* wgsl */ `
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

fn sat(v: f32) -> f32 { return clamp(v, 0.0, 1.0); }

fn toSrgb(c: vec3f) -> vec3f {
  return select(1.055 * pow(c, vec3f(1.0 / 2.4)) - vec3f(0.055), c * 12.92, c <= vec3f(0.0031308));
}

fn aaLine(d: f32, halfW: f32, px: f32) -> f32 {
  return 1.0 - smoothstep(halfW, halfW + px * 1.5, abs(d));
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
  return 1.0 - smoothstep(0.0, 0.92, abs(ch - k));
}

fn layer(base: vec3f, tint: vec3f, alpha: f32, light: f32) -> vec3f {
  let a = sat(alpha);
  let lifted = mix(tint, tint * 0.72, light);
  return mix(base, lifted, a);
}

fn crownMask(p: vec2f, cellSize: f32) -> f32 {
  let gp = p / cellSize;
  let id = floor(gp + 0.5);
  let f = (gp - id) * cellSize;
  let inLower = step(-2.1, id.x) * step(id.x, 2.1) * step(-0.1, id.y) * step(id.y, 1.1);
  let isPeakX = step(abs(abs(id.x) - 2.0), 0.1) + step(abs(id.x), 0.1);
  let inPeaks = sat(isPeakX) * step(-1.1, id.y) * step(id.y, -0.9);
  let isLit = sat(inLower + inPeaks);
  let d = sdBox(f, vec2f(cellSize * 0.41), cellSize * 0.06);
  return isLit * (1.0 - smoothstep(-0.001, 0.002, d));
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

  let cKey = u.accent.rgb;
  let cWire = u.c1.rgb;
  let cSig = u.c2.rgb;
  let cSite = u.c3.rgb;
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  let focusPos =
    vec2f(-0.44, -0.14) * w0 +
    vec2f( 0.14, -0.19) * w1 +
    vec2f( 0.16,  0.08) * w2 +
    vec2f(-0.08,  0.33) * w3;

  let activeCol = normalize(
    cKey * (w0 * 1.25 + w3 * 0.25) +
    cWire * (w1 * 1.25) +
    cSig * (w2 * 1.25) +
    cSite * (w3 * 1.25) +
    vec3f(0.001)
  );

  let spotD = length((p - focusPos) * vec2f(0.92, 1.12));
  let spotGlow = exp(-spotD * spotD * 4.0);
  col = layer(col, activeCol, spotGlow * (mix(0.13, 0.055, light) + pulse * 0.024), light);

  // Stage 01: Agent key chamber containment ring.
  let keyCenter = vec2f(-0.44, -0.14);
  let keyR = length(p - keyCenter);
  let keyRing = exp(-pow((keyR - 0.145) * 22.0, 2.0)) * (w0 + w1 * 0.35 + w2 * 0.25);
  col = layer(col, cKey, keyRing * mix(0.14, 0.06, light), light);

  // Stage 02: Dual-signature verification corridor glow.
  let wireD = sdBox(p - vec2f(0.14, -0.19), vec2f(0.32, 0.11), 0.04);
  let wireEdge = exp(-abs(wireD) * 34.0) * w1;
  col = layer(col, cWire, wireEdge * mix(0.11, 0.045, light), light);

  // Stage 03: Trust-signal ripple behind Hello Card / ERC-8004 / AgentBook nodes.
  let sigCenter = vec2f(0.16, 0.08);
  let sigR = length(p - sigCenter);
  let sigRing = exp(-pow((sigR - (0.11 + pulse * 0.03)) * 24.0, 2.0)) * w2;
  col = layer(col, cSig, sigRing * mix(0.12, 0.05, light), light);

  // Stage 04: Twin arcs beneath the site-integration & free-tier bay.
  let siteCenter = vec2f(-0.08, 0.33);
  let siteR = length((p - siteCenter) * vec2f(0.55, 1.0));
  let siteArc1 = exp(-pow((siteR - 0.11) * 26.0, 2.0)) * w3;
  let siteArc2 = exp(-pow((siteR - 0.165) * 22.0, 2.0)) * w3;
  col = layer(col, cSite, (siteArc1 + siteArc2 * 0.65) * mix(0.13, 0.055, light), light);

  // Subtle studio coordinate dot field.
  let pitch = 0.092;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let dotM = 1.0 - smoothstep(px * 0.8, px * 1.7, length(cell));
  let edgeFade = smoothstep(0.78, 0.22, length(p * vec2f(0.72, 1.0)));
  col = layer(col, ink, dotM * mix(0.065, 0.075, light) * edgeFade, light);

  // Whisper-quiet 13-block Regent Crown relief watermark tucked in open upper-right space.
  let crown = crownMask(p - vec2f(aspect * 0.37, -0.415), 0.020);
  col = layer(col, mix(ink, cKey, w0), crown * mix(0.024, 0.036, light), light);

  // Crisp bottom scroll-progress hairline tucked along the lower rim.
  let gaugeHalf = aspect * 0.43;
  let gaugeY = 0.468;
  let gaugeEnd = mix(-gaugeHalf, gaugeHalf, sat(prog));
  let track = aaLine(sdSeg(p, vec2f(-gaugeHalf, gaugeY), vec2f(gaugeHalf, gaugeY)), px * 0.45, px);
  let fill = aaLine(sdSeg(p, vec2f(-gaugeHalf, gaugeY), vec2f(gaugeEnd, gaugeY)), px * 0.9, px);
  col = layer(col, ink, track * mix(0.08, 0.10, light), light);
  col = layer(col, activeCol, fill * (0.52 + pulse * 0.18), light);

  return vec4f(toSrgb(clamp(col, vec3f(0.0), vec3f(1.0))), 1.0);
}
`
