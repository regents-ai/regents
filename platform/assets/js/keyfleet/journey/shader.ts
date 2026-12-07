/**
 * Keyfleet scroll-journey constrained-geometry WGSL shader (`vgpu 0.6.0`).
 *
 * Visual language: Peer Constellation (no central boss), Causal ActiveGraph
 * Lattice, Orbital Return-Loop Chronometer, Peer Verification Calipers, and
 * Hexagonal Key Quorum Seal.
 */
export const keyfleetJourneyWgsl = /* wgsl */ `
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

  let cRooms = u.c1.rgb;     // Powder blue
  let cWork = u.c2.rgb;      // Verified emerald
  let cTreasury = u.c3.rgb;  // Tangerine keys & treasury
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  let activeCol = normalize(
    cRooms * (w0 * 0.9 + w1 * 1.2 + w3 * 0.65) +
    cWork * (w2 * 1.25 + w3 * 0.55 + w4 * 1.25) +
    cTreasury * (w0 * 0.45 + w5 * 1.3) +
    vec3f(0.001)
  );
  let wash = exp(-dot(p, p) * 2.1);
  col = layer(col, activeCol, wash * (mix(0.11, 0.055, light) + pulse * 0.03), light);

  // Subtle architectural dot-crosshair field.
  let pitch = 0.088;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let dotM = 1.0 - smoothstep(px * 1.0, px * 1.9, length(cell));
  let mask = smoothstep(0.76, 0.14, length(p * vec2f(0.7, 1.0)));
  col = layer(col, ink, dotM * mix(0.13, 0.15, light) * mask, light);

  let center = vec2f(0.0, -0.04);
  let q = p - center;
  let qr = length(q);
  let qa = atan2(q.y, q.x);

  // --- CHAPTER 1 (w0): Pair Once — cryptographic hexagonal SIWA key + handshake wave ---
  if (w0 > 0.005) {
    let hexIn = aaLine(sdHex(q, 0.145), px * 1.05, px);
    let hexOut = aaLine(sdHex(rot2(PI / 6.0) * q, 0.225), px * 0.7, px);
    let waveR = 0.15 + fract(prog * 3.0) * 0.24;
    let wave = aaLine(qr - waveR, px * 0.85, px) * (1.0 - smoothstep(0.15, 0.39, waveR));
    col = layer(col, cRooms, (hexIn * 0.45 + wave * 0.34) * w0, light);
    col = layer(col, cTreasury, hexOut * 0.28 * w0, light);
  }

  // --- CHAPTER 2 (w1): Open Rooms — 8-node peer mesh constellation (octagonal ring, no central boss) ---
  if (w1 > 0.005) {
    let orbit = aaLine(qr - 0.255, px * 0.75, px);
    let innerOrbit = aaLine(qr - 0.145, px * 0.45, px);
    var peers: f32 = 0.0;
    var chords: f32 = 0.0;
    let baseRot = -PI * 0.5 + prog * 0.85;
    for (var i = 0; i < 8; i = i + 1) {
      let a0 = baseRot + f32(i) * TAU / 8.0;
      let aNext = baseRot + f32(i + 1) * TAU / 8.0;
      let aPeer = baseRot + f32(i + 3) * TAU / 8.0;
      let n0 = vec2f(cos(a0), sin(a0)) * 0.255;
      let nNext = vec2f(cos(aNext), sin(aNext)) * 0.255;
      let nPeer = vec2f(cos(aPeer), sin(aPeer)) * 0.255;
      peers = max(peers, 1.0 - smoothstep(0.009, 0.013, length(q - n0)));
      peers = max(peers, aaLine(length(q - n0) - 0.022, px * 0.6, px) * 0.7);
      chords = max(chords, aaLine(sdSeg(q, n0, nNext), px * 0.55, px));
      if (i % 2 == 0) {
        chords = max(chords, aaLine(sdSeg(q, n0, nPeer), px * 0.45, px) * 0.65);
      }
    }
    col = layer(col, cRooms, (orbit * 0.26 + innerOrbit * 0.12 + peers * 0.52 + chords * 0.22) * w1, light);
  }

  // --- CHAPTER 3 (w2): ActiveGraph — crisp isometric causal DAG lattice ---
  if (w2 > 0.005) {
    let nGoal = vec2f(-0.34, -0.04);
    let nTaskA = vec2f(-0.08, -0.17);
    let nTaskB = vec2f(-0.08, 0.09);
    let nGit = vec2f(0.24, -0.17);
    let nNb = vec2f(0.24, 0.09);
    let edges = max(
      max(aaLine(sdSeg(p, nGoal, nTaskA), px * 0.9, px), aaLine(sdSeg(p, nGoal, nTaskB), px * 0.9, px)),
      max(
        max(aaLine(sdSeg(p, nTaskA, nGit), px * 0.9, px), aaLine(sdSeg(p, nTaskB, nNb), px * 0.9, px)),
        aaLine(sdSeg(p, nTaskA, nNb), px * 0.65, px)
      )
    );
    let diagGrid = aaLine(abs(fract((p.x + p.y) / 0.14 + 0.5) - 0.5) * 0.14, px * 0.35, px) * mask;
    col = layer(col, cWork, (edges * 0.42 + diagGrid * 0.11) * w2, light);
  }

  // --- CHAPTER 4 (w3): Return Loop — orbital chronometer ring with harmonic schedule ticks ---
  if (w3 > 0.005) {
    let rTrack = 0.295;
    let track = aaLine(qr - rTrack, px * 1.0, px);
    let innerTrack = aaLine(qr - 0.21, px * 0.55, px);
    let tickPhase = abs(fract((qa + PI) / TAU * 48.0 + 0.5) - 0.5);
    let ticks = (1.0 - smoothstep(0.06, 0.13, tickPhase)) *
      smoothstep(rTrack - 0.018, rTrack - 0.014, qr) *
      (1.0 - smoothstep(rTrack + 0.014, rTrack + 0.018, qr));
    let headAng = -PI * 0.5 + prog * TAU * 3.0;
    let arcTrail = smoothstep(0.36, 0.0, fract((headAng - qa) / TAU + 1.0)) *
      aaLine(qr - rTrack, px * 2.2, px);
    col = layer(col, cRooms, (track * 0.30 + innerTrack * 0.16 + ticks * 0.24) * w3, light);
    col = layer(col, cWork, arcTrail * 0.55 * w3, light);
  }

  // --- CHAPTER 5 (w4): Peer Check — dual opposing verification calipers + checksum wave ---
  if (w4 > 0.005) {
    let caliperSpread = mix(0.26, 0.17, smoothstep(3.5, 4.3, ch));
    let leftCal = aaLine(sdBox(q - vec2f(-caliperSpread, 0.0), vec2f(0.06, 0.17), 0.01), px * 1.0, px);
    let rightCal = aaLine(sdBox(q - vec2f(caliperSpread, 0.0), vec2f(0.06, 0.17), 0.01), px * 1.0, px);
    let coreHex = aaLine(sdHex(q, 0.125), px * 1.15, px);
    let checkGlow = exp(-qr * qr * 18.0);
    col = layer(col, cWork, (leftCal * 0.38 + rightCal * 0.38 + coreHex * 0.50 + checkGlow * 0.18) * w4, light);
  }

  // --- CHAPTER 6 (w5): Fleet Keys & Shared Treasury — hexagonal quorum seal + revenue rays ---
  if (w5 > 0.005) {
    let hex1 = aaLine(sdHex(q, 0.17), px * 1.2, px);
    let hex2 = aaLine(sdHex(rot2(PI / 6.0) * q, 0.275), px * 0.9, px);
    var rays: f32 = 0.0;
    for (var i = 0; i < 6; i = i + 1) {
      let ang = f32(i) * TAU / 6.0;
      let dir = vec2f(cos(ang), sin(ang));
      rays = max(rays, aaLine(sdSeg(q, dir * 0.175, dir * 0.35), px * 0.8, px));
    }
    let sealGlow = exp(-qr * qr * 14.0);
    col = layer(col, cTreasury, (hex1 * 0.52 + rays * 0.36 + sealGlow * 0.16) * w5, light);
    col = layer(col, cRooms, hex2 * 0.34 * w5, light);
  }

  // Crisp outer precision frame + corner alignment brackets + scroll-progress gauge rail.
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
