/**
 * Patchbay scroll-journey studio bench WGSL shader (`vgpu 0.6.0`).
 *
 * Restraint-first studio lighting that never fights foreground labels:
 * - Soft overhead bench spotlight pool tracking the active chapter's physical station
 * - Ultra-subtle engraved isometric Regent block facets in open negative space
 * - Warm volumetric floor halo beneath the hero Regent Agent Cube & Patchbay Gate
 * - Crisp 1px scroll-progress hairline tucked along the bottom stage edge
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

// 13-block Regent Crown SDF watermark (5x3 unit block matrix: 3 peaks + 2 solid rows).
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
  let w4 = chW(ch, 4.0);
  let w5 = chW(ch, 5.0);

  let cAccent = u.accent.rgb;
  let cX402 = u.c1.rgb;
  let cCve = u.c2.rgb;
  let cWeb = u.c3.rgb;
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  // Chapter-tracking studio overhead spotlight centered on the active station.
  let focusPos =
    vec2f(-0.05, -0.10) * w0 +
    vec2f(-0.34, -0.22) * w1 +
    vec2f(-0.34, -0.06) * w2 +
    vec2f(-0.34,  0.08) * w3 +
    vec2f( 0.08, -0.10) * w4 +
    vec2f(-0.02,  0.27) * w5;

  let activeCol = normalize(
    cCve * (w0 * 0.85 + w2 * 1.15) +
    cX402 * (w1 * 1.15 + w5 * 1.1) +
    cWeb * (w3 * 1.15 + w4 * 1.25) +
    cAccent * 0.22 +
    vec3f(0.001)
  );

  let spotD = length((p - focusPos) * vec2f(0.95, 1.15));
  let spotGlow = exp(-spotD * spotD * 4.2);
  col = layer(col, activeCol, spotGlow * (mix(0.11, 0.048, light) + pulse * 0.02), light);

  // Subtle ambient ground pool beneath the hero Regent Agent Cube (center-left).
  let cubePos = vec2f(-0.05, -0.11);
  let cubeGlow = exp(-dot(p - cubePos, p - cubePos) * 18.0) * (1.0 - 0.72 * w5);
  col = layer(col, mix(cAccent, cWeb, w4), cubeGlow * mix(0.10, 0.04, light), light);

  // Ultra-subtle engraved Regent block dot field (calm studio bench, zero text collision).
  let pitch = 0.092;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let dotM = 1.0 - smoothstep(px * 0.8, px * 1.7, length(cell));
  let edgeFade = smoothstep(0.76, 0.22, length(p * vec2f(0.72, 1.0)));
  col = layer(col, ink, dotM * mix(0.065, 0.075, light) * edgeFade, light);

  // Whisper-quiet 13-block Regent Crown relief watermark tucked in open upper-right space.
  let crown = crownMask(p - vec2f(0.45, -0.34), 0.024);
  col = layer(col, ink, crown * mix(0.022, 0.032, light), light);

  // Subtle bottom scroll-progress hairline tucked neatly along the lower stage rim.
  let gaugeHalf = aspect * 0.43;
  let gaugeY = 0.468;
  let gaugeEnd = mix(-gaugeHalf, gaugeHalf, sat(prog));
  let track = aaLine(sdSeg(p, vec2f(-gaugeHalf, gaugeY), vec2f(gaugeHalf, gaugeY)), px * 0.45, px);
  let fill = aaLine(sdSeg(p, vec2f(-gaugeHalf, gaugeY), vec2f(gaugeEnd, gaugeY)), px * 0.9, px);
  col = layer(col, ink, track * mix(0.08, 0.10, light), light);
  col = layer(col, activeCol, fill * (0.48 + pulse * 0.18), light);

  return vec4f(toSrgb(clamp(col, vec3f(0.0), vec3f(1.0))), 1.0);
}
`
