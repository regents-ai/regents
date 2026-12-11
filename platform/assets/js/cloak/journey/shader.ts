/**
 * Cloak 4-mode scroll-journey studio bench WGSL shader (`vgpu 0.6.0`).
 *
 * Restraint-first studio lighting tracking Cloak's four modes without ever colliding
 * with foreground labels:
 * - Mode 01 (Local AI): violet airgap containment halo around the local enclave chamber
 * - Mode 02 (Private Cloud): cool sapphire overhead pool across Cloak Incognito & TEE enclave
 * - Mode 03 (P2P Work to Earn): emerald dispatch halo beneath the idle-compute peer mesh
 * - Mode 04 (Private Payments): warm shielded-pool concentric glow beneath the vault pack
 * - Subtle studio coordinate dot field, quiet 13-block Regent Crown relief watermark in
 *   open upper-right space, and crisp 1px scroll-progress hairline along the lower rim.
 */
export const cloakJourneyWgsl = /* wgsl */ `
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

  let cLocal = u.accent.rgb;
  let cCloud = u.c1.rgb;
  let cEarn = u.c2.rgb;
  let cPay = u.c3.rgb;
  let ink = u.ink.rgb;

  var col = u.ground.rgb;

  // Overhead studio spotlight gliding smoothly across Cloak's four mode stations.
  let focusPos =
    vec2f(-0.44, -0.14) * w0 +
    vec2f( 0.14, -0.19) * w1 +
    vec2f( 0.16,  0.08) * w2 +
    vec2f(-0.26,  0.33) * w3;

  let activeCol = normalize(
    cLocal * (w0 * 1.25 + w3 * 0.28) +
    cCloud * (w1 * 1.25) +
    cEarn * (w2 * 1.25) +
    cPay * (w3 * 1.25) +
    vec3f(0.001)
  );

  let spotD = length((p - focusPos) * vec2f(0.92, 1.12));
  let spotGlow = exp(-spotD * spotD * 4.0);
  col = layer(col, activeCol, spotGlow * (mix(0.13, 0.055, light) + pulse * 0.024), light);

  // Mode 01: Local AI circular airgap containment halo beneath the local machine chamber.
  let localCenter = vec2f(-0.44, -0.14);
  let localR = length(p - localCenter);
  let airgapRing = exp(-pow((localR - 0.145) * 22.0, 2.0)) * (w0 + w1 * 0.35 + w2 * 0.25);
  col = layer(col, cLocal, airgapRing * mix(0.14, 0.06, light), light);

  // Mode 02: Subtle enclave field bar behind Cloak Incognito -> Private Cloud TEE corridor.
  let cloudD = sdBox(p - vec2f(0.14, -0.19), vec2f(0.32, 0.11), 0.04);
  let cloudEdge = exp(-abs(cloudD) * 34.0) * w1;
  col = layer(col, cCloud, cloudEdge * mix(0.11, 0.045, light), light);

  // Mode 03: Concentric peer-dispatch ripple beneath Darkbloom / Antseed / Taskmarket mesh.
  let earnCenter = vec2f(0.16, 0.08);
  let earnR = length(p - earnCenter);
  let earnRing = exp(-pow((earnR - (0.11 + pulse * 0.03)) * 24.0, 2.0)) * w2;
  col = layer(col, cEarn, earnRing * mix(0.12, 0.05, light), light);

  // Mode 04: Shielded-pool twin containment arcs strictly under the Private Payments vault bay.
  let vaultCenter = vec2f(-0.26, 0.33);
  let vaultR = length((p - vaultCenter) * vec2f(0.75, 1.0));
  let vaultArc1 = exp(-pow((vaultR - 0.11) * 26.0, 2.0)) * w3;
  let vaultArc2 = exp(-pow((vaultR - 0.165) * 22.0, 2.0)) * w3;
  col = layer(col, cPay, (vaultArc1 + vaultArc2 * 0.65) * mix(0.13, 0.055, light), light);

  // Ultra-subtle studio coordinate dot field.
  let pitch = 0.092;
  let cell = (fract(p / pitch + 0.5) - 0.5) * pitch;
  let dotM = 1.0 - smoothstep(px * 0.8, px * 1.7, length(cell));
  let edgeFade = smoothstep(0.78, 0.22, length(p * vec2f(0.72, 1.0)));
  col = layer(col, ink, dotM * mix(0.065, 0.075, light) * edgeFade, light);

  // Whisper-quiet 13-block Regent Crown relief watermark tucked in open upper-right space.
  let crown = crownMask(p - vec2f(aspect * 0.37, -0.415), 0.020);
  col = layer(col, mix(ink, cLocal, w0), crown * mix(0.024, 0.036, light), light);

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
