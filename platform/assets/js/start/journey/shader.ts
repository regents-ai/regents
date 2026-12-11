/**
 * The /start steps journey's backdrop (`vgpu 0.6.0`), behind RegentsWeb.Account.StartJourney.
 *
 * One quiet light per chapter, from the journey's palette only:
 * - 01 Connector: the corridor between the agent and Regents warms
 * - 02 Identity: a ring settles round the agent's own key
 * - 03 Pairing: the one-time code's ring sweeps like a ten-minute timer
 * - 04 First read: the corridor carries light back toward the agent
 * - 05 Check-in: two beats ring out from Regents
 * - a still dot field, the Regent crown in relief and the scroll's progress hairline
 *
 * Positions follow the picture: 768x576 wide, 360x360 on a phone (aspect 1).
 */
export const startJourneyWgsl = /* wgsl */ `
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

  // 1 on the wide picture, 0 on a phone's square one.
  let wide = step(1.15, aspect);

  let w0 = chW(ch, 0.0);
  let w1 = chW(ch, 1.0);
  let w2 = chW(ch, 2.0);
  let w3 = chW(ch, 3.0);
  let w4 = chW(ch, 4.0);

  let cAgent = u.accent.rgb;
  let cRegents = u.c1.rgb;
  let cPerson = u.c2.rgb;
  let cGood = u.c3.rgb;
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  // Where each part of the picture stands.
  let agentPos = mix(vec2f(-0.25, -0.12), vec2f(-0.403, -0.132), wide);
  let regentsPos = mix(vec2f(0.25, -0.12), vec2f(0.403, -0.132), wide);
  let codePos = mix(vec2f(0.0, 0.239), vec2f(0.0, 0.181), wide);
  let corridorPos = mix(vec2f(0.0, -0.155), vec2f(0.0, -0.146), wide);
  let corridorHalf = mix(vec2f(0.09, 0.075), vec2f(0.24, 0.07), wide);

  let focusPos =
    mix(corridorPos, regentsPos, 0.45) * w0 +
    agentPos * w1 +
    codePos * w2 +
    mix(corridorPos, agentPos, 0.45) * w3 +
    regentsPos * w4;

  let activeCol = normalize(
    cRegents * (w0 * 1.25 + w3 * 0.6) +
    cAgent * (w1 * 1.25 + w3 * 0.65) +
    cPerson * (w2 * 1.25) +
    cGood * (w4 * 1.25) +
    vec3f(0.001)
  );

  let spotD = length((p - focusPos) * vec2f(0.92, 1.12));
  let spotGlow = exp(-spotD * spotD * 4.0);
  col = layer(col, activeCol, spotGlow * (mix(0.13, 0.055, light) + pulse * 0.024), light);

  // 01 and 04: the corridor between the agent and Regents.
  let corridorD = sdBox(p - corridorPos, corridorHalf, 0.03);
  let corridorEdge = exp(-abs(corridorD) * 34.0);
  let corridorTint = mix(cRegents, cAgent, w3);
  col = layer(col, corridorTint, corridorEdge * (w0 + w3 * 0.85) * mix(0.11, 0.045, light), light);

  // 02: a ring settles round the agent's own key.
  let keyR = length(p - agentPos);
  let keyRadius = mix(0.13, 0.17, wide);
  let keyRing = exp(-pow((keyR - keyRadius) * 22.0, 2.0)) * (w1 + w3 * 0.3);
  col = layer(col, cAgent, keyRing * mix(0.14, 0.06, light), light);

  // 03: the code's ring, its arc sweeping round as the chapter goes by.
  let codeD = p - codePos;
  let codeR = length(codeD);
  let codeRadius = mix(0.1, 0.12, wide);
  let codeRing = exp(-pow((codeR - codeRadius) * 26.0, 2.0));
  let turn = fract(atan2(codeD.x, -codeD.y) / 6.2831853 + 1.0);
  let swept = 1.0 - smoothstep(0.0, 0.02, turn - sat(ch - 1.5));
  col = layer(col, cPerson, codeRing * w2 * (0.35 + 0.65 * swept) * mix(0.15, 0.065, light), light);

  // 05: two beats ring out from Regents.
  let beatR = length((p - regentsPos) * vec2f(1.0, 1.1));
  let beat1 = exp(-pow((beatR - (mix(0.12, 0.16, wide) + pulse * 0.02)) * 24.0, 2.0));
  let beat2 = exp(-pow((beatR - (mix(0.17, 0.23, wide) + pulse * 0.03)) * 20.0, 2.0));
  col = layer(col, cGood, (beat1 + beat2 * 0.6) * w4 * mix(0.13, 0.055, light), light);

  // A still dot field.
  let pitch = 0.092;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let dotM = 1.0 - smoothstep(px * 0.8, px * 1.7, length(cell));
  let edgeFade = smoothstep(0.78, 0.22, length(p * vec2f(0.72, 1.0)));
  col = layer(col, ink, dotM * mix(0.065, 0.075, light) * edgeFade, light);

  // The Regent crown in relief, in the open top right.
  let crown = crownMask(p - vec2f(aspect * 0.37, -0.415), 0.020);
  col = layer(col, mix(ink, cRegents, w0 + w4), crown * mix(0.024, 0.036, light), light);

  // The scroll's progress as a hairline along the lower rim.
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
