/**
 * The docs console. All positions are relative to the stage, except for the
 * crystal sizes, readout glyphs and hairlines which use backing-store pixels.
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

const black = vec3f(0.008, 0.012, 0.017);
const white = vec3f(0.995, 0.982, 1.0);
const slate = vec3f(0.66, 0.71, 0.80);
const amber = vec3f(1.0, 0.78, 0.27);
const ember = vec3f(1.0, 0.29, 0.10);
const iris = vec3f(0.66, 0.54, 0.96);

fn hash(p: vec2f) -> f32 {
  var q = fract(p * vec2f(123.34, 456.21));
  q += dot(q, q + 45.32);
  return fract(q.x * q.y);
}

fn inside(x: f32, start: f32, end: f32) -> f32 {
  return step(start, x) - step(end, x);
}

// A falling layer of faceted grains. Jitter plus radius fits within one cell,
// so each layer costs one lookup, including in the dense core of the stream.
fn grains(position: vec2f, pitch: f32, speed: f32, spread: f32) -> vec2f {
  let t = params.time;
  let p = (position - vec2f(0.0, speed * t)) / pitch;
  let cell = floor(p);
  let a = hash(cell);
  let b = hash(cell.yx + vec2f(17.1, 9.2));
  let r = 0.09 + a * a * 0.31;
  let d = abs(fract(p) - 0.5 - (vec2f(a, b) - 0.5) * (0.90 - 2.0 * r));
  let facet = max(max(d.x, d.y), (d.x + d.y) * (0.62 + b * 0.31));
  let aa = 0.54 / pitch;
  let cover = 1.0 - smoothstep(r - aa, r + aa, facet);
  let intensity = 0.70 + 0.30 * sin(b * 68.0 + t * (5.0 + a * 7.0));
  return vec2f(cover * intensity * step(spread, b), a);
}

fn spectrum(uv: vec2f, px: vec2f, rail: f32, horizon: f32, unit: f32) -> vec3f {
  let compact = params.compact;
  let t = params.time;
  let h = clamp((horizon - uv.y) / horizon, 0.0, 1.0);
  let rise = sqrt(h);
  let pointer = (uv - params.pointer) * vec2f(params.viewport.x / params.viewport.y, 1.0);
  let focus = params.presence * exp(-dot(pointer, pointer) * 19.0);

  // A nearly vertical curtain, tangent to the baseline at the foot. Keep the
  // leading edge clear of the heading until it turns under the actions.
  let foot = rail + 0.014;
  let top = mix(0.69, 0.58, compact);
  let arc = 1.0 - exp(-4.8 * rise);
  let bend = (1.0 - h) * (1.0 - h);
  let edge = mix(foot, top, arc) - 0.036 * bend +
    rise * (0.004 * sin(7.5 * h + t * 2.5) + 0.021 * focus * (params.pointer.x - 0.58));
  let span = mix(0.295, 0.36, compact) + 0.10 * bend;
  let width = span * params.viewport.x;
  let x = (uv.x - edge) / span;
  let line = 1.0 - smoothstep(0.0, 2.8 * unit, h * horizon * params.viewport.y);
  let seam = line * (1.0 - smoothstep(0.30, 0.86, uv.x));
  if (x < -0.06 || x > 1.32) {
    return black + iris * seam;
  }

  // The fine horizontal teeth share the velocity of the amber threads.
  let falling = px.y - t * horizon * params.viewport.y * 0.52;
  let stripe = falling / (2.4 * unit);
  let row = floor(stripe);
  let rib = sin(6.283185 * fract(stripe));
  let tooth = (0.008 * rib + 0.015 * hash(vec2f(row, 2.3))) * smoothstep(0.0, 0.12, h);
  let dist = x + tooth;
  let cloak = max(0.0, 1.0 - abs(params.mode - 1.0));
  let tree = max(0.0, 1.0 - abs(params.mode - 2.0));
  let protocol = max(0.0, params.mode - 2.0);
  let copper = mix(vec3f(0.86, 0.24, 0.09), vec3f(1.0, 0.25, 0.48), cloak);
  let gold = mix(amber, vec3f(0.60, 0.96, 0.39), tree);
  let tint = mix(mix(iris, vec3f(0.21, 0.86, 0.63), tree), vec3f(0.18, 0.68, 1.0), protocol);

  // Vary the strand boundaries as the material falls. Only the central
  // filaments reach paper white, leaving room for individual bright grains.
  let strand = vec2f(px.x - edge * params.viewport.x, falling) / unit;
  let fine = hash(floor(strand * vec2f(0.58, 0.85)));
  let fleck = hash(floor(strand * vec2f(0.35, 0.54)));
  let band = x + (fleck - 0.5) * 0.048 + (fine - 0.5) * 0.035;
  var body = mix(vec3f(0.72, 0.47, 0.20), copper, smoothstep(0.015, 0.09, band));
  body = mix(body, gold, smoothstep(0.10, 0.33, band));
  body = mix(body, vec3f(0.99, 0.82, 0.32), smoothstep(0.30, 0.48, band));
  body = mix(body, white, smoothstep(0.39, 0.54, band));
  body = mix(body, tint, smoothstep(0.51, 0.77, band));
  let fray = smoothstep(0.36, 0.83, x);
  let fade = 1.0 - smoothstep(0.60, 1.0, band + (fine - 0.5) * 0.13);
  let teeth = smoothstep(-0.004, 0.004, dist);
  let grain = mix(0.83 + 0.082 * rib, 0.69, fray) +
    (fine - 0.36) * (0.28 + 0.36 * fray) + (fleck - 0.5) * 0.19;
  var color = mix(black, body * grain, teeth * fade);

  if (x > 0.22) {
    // Different fall speeds give the loose grains real parallax. The fringe
    // continues downward after leaving the curved gold and lavender bands.
    let velocity = horizon * params.viewport.y;
    let domain = vec2f(px.x - 0.13 * width * bend, px.y);
    let sparse = smoothstep(0.66, 1.13, x);
    let dust = grains(domain, 2.6 * unit, velocity * 0.46, sparse);
    let chips = grains(domain + 31.0, 5.1 * unit, velocity * 0.59, sparse);
    let sparks = grains(domain - 57.0, 8.8 * unit, velocity * 0.74, 0.44 + sparse * 0.54);
    let core = smoothstep(0.22, 0.51, band);
    let sparkle = dust.x * 0.68 + chips.x * 0.89 + sparks.x;
    let glints = mix(tint, white, 0.40 + 0.6 * max(chips.y, sparks.y));
    color = mix(color, glints, min(1.0, sparkle * core * (0.95 + focus * 0.38)));
    color += white * (0.23 * dust.x + 0.18 * sparks.x) * core;
  }
  return mix(color, mix(iris, white, 0.68), 0.9 * seam);
}

// Four-bit columns of tiny segmented readouts, shared by the rack and log.
fn glyph(p: vec2f, seed: f32) -> f32 {
  let bit = floor(p.x * 4.0) + 4.0 * floor(p.y * 6.0);
  let mask = u32(1048575.0 * seed) | 0x00202u;
  return f32((mask >> u32(bit)) & 1u) * step(p.x, 0.74) * step(p.y, 0.83);
}

fn logStream(px: vec2f, size: vec2f, unit: f32) -> vec3f {
  // Scroll in whole device pixels. Row identity, indentation and token
  // colours all travel with the same line, even when the stage resizes.
  let scale = max(1.0, floor(unit * 0.85));
  let p = (px + vec2f(0.0, floor(params.time * 54.0 * unit))) / (scale * vec2f(4.0, 7.0));
  let column = floor(p.x);
  let line = floor(p.y);
  let block = floor(line / 6.0);
  let inset = floor(hash(vec2f(block, 1.0)) * 6.0) * 3.0;
  let start = 8.0 + inset * min(1.0, size.x / 470.0) + floor(hash(vec2f(line, 3.0)) * 3.0) * 2.0;
  let end = size.x * (0.31 + 0.67 * hash(vec2f(line, 4.0)));
  let token = floor((column - start) / 7.0);
  let key = hash(vec2f(token, line));
  let letter = hash(vec2f(column, line));
  var ink = slate;
  if (column < 6.0) {
    ink *= inside(column, 2.0, 5.0) * 0.72;
  } else {
    if (key < 0.27 || token < 2.0) { ink = vec3f(0.97, 0.31, 0.30); }
    else if (key < 0.53) { ink = vec3f(1.0, 0.78, 0.43); }
    else if (key < 0.70) { ink = vec3f(0.49, 0.88, 0.69); }
    else if (key < 0.81) { ink = vec3f(0.60, 0.58, 1.0); }
    ink *= step(floor(start), column) * step(px.x, end) * step(0.09, letter) * step(0.06, key);
  }
  let rule = inside(px.x, 24.0 * scale, 24.0 * scale + 1.0);
  let strength = 0.50 * smoothstep(0.0, 0.06, px.y / size.y) * (1.0 - smoothstep(0.64, 1.0, px.y / size.y));
  return black + (ink * glyph(fract(p), letter) + slate * rule * 0.42) * strength;
}

// Six instrument channels over a blocky, five-column spectrum analyser.
fn consoleRail(uv: vec2f, px: vec2f, horizon: f32, unit: f32) -> vec3f {
  let t = params.time;
  let x = uv.x;
  let screen = px / max(1.0, floor(unit * 0.85));
  let font = screen / vec2f(4.0, 7.0);
  let readout = glyph(fract(font), hash(floor(font)));
  let ink = vec3f(0.66, 0.71, 0.80);
  var col = black;
  if (uv.y < horizon) {
    let y = uv.y / horizon;
    let grid = vec2f((x - 0.065) * 6.0 / 0.87, (y - 0.23) * 16.0 / 0.64);
    let cell = floor(grid);
    let local = fract(grid);
    let seed = hash(cell + 17.0);
    let blink = smoothstep(0.80, 1.0, sin(t * (3.1 + seed * 2.8) + 32.0 * seed));
    if (y < 0.10) {
      let badge = inside(x, 0.50, 0.92);
      col += ink * badge * (inside(y, 0.046, 0.071) * step(0.33, hash(vec2f(floor(screen.x), 1.0))) + inside(y, 0.079, 0.087));
    } else if (y > 0.17 && y < 0.22) {
      col += ink * inside(x, 0.065, 0.92) * (readout * 0.5 * step(0.34, local.x) + inside(y, 0.216, 0.22) * 0.48);
    } else if (x > 0.065 && x < 0.935 && y >= 0.23 && y < 0.87) {
      let channel = inside(local.x, 0.0, 0.94);
      let levels = inside(local.x, 0.05, 0.15 + 0.64 * seed);
      col += slate * (channel * inside(local.y, 0.0, 0.058) + step(0.96, local.x)) * 0.17;
      col += ink * inside(local.y, 0.22, 0.81) * levels * readout * (0.34 + 0.42 * seed);
      col += mix(slate, ember, blink) * levels * inside(local.y, 0.18, 0.35) * (0.16 + blink * 0.83);
      col += amber * inside(local.x, 0.76, 0.88) * inside(local.y, 0.64, 0.81) * blink;
    } else if (x > 0.065 && x < 0.935) {
      col += ink * inside(y, 0.89, 0.914) * step(0.10, local.x) * (0.13 + 0.15 * seed);
      col = mix(col, ember, inside(y, 0.89, 0.914) * inside(x, 0.39, 0.63));
      col += slate * readout * inside(y, 0.937, 0.967) * 0.63;
    }
  } else {
    let y = (uv.y - horizon) / (1.0 - horizon);
    let row = floor((y - 0.16) * 26.0);
    let column = floor((x - 0.18) / 0.13);
    let shift = floor(t * 3.0);
    let seed = hash(vec2f(column, row + shift));
    let band = row + floor(1.8 * sin(shift * 0.38));
    if (y < 0.058) {
      col += vec3f(0.09, 0.11, 0.22) + readout * step(0.4, x) * ink * 0.74;
    } else if (y < 0.13) {
      col += ink * inside(x, 0.065, 0.92) * readout * 0.43;
    } else if (row >= 0.0 && row < 20.0) {
      if (x > 0.05 && x < 0.135) { col += ink * readout * 0.68; }
      if (column >= 0.0 && column < 5.0) {
        var heat = vec3f(0.34, 0.44, 0.94);
        if (band == 4.0) { heat = white; }
        else if (band > 4.0 && band < 10.0) { heat = mix(amber, ember, seed * 0.48); }
        else if (band >= 10.0 && band < 14.0) { heat = vec3f(0.96, 0.18, 0.11); }
        else if (band >= 14.0) { heat = mix(vec3f(0.11, 0.62, 0.38), amber, seed); }
        let length = 4.0 + floor(hash(vec2f(floor(row / 3.0), shift)) * 2.0);
        let falloff = 1.0 - smoothstep(13.0, 20.0, band + column * 0.68);
        col += heat * step(column, length - 1.0) * falloff * (0.70 + seed * 0.30);
      }
    }
  }
  return col;
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let res = params.viewport;
  let px = uv * res;
  let unit = max(0.72, res.x / 910.0);
  let rail = round(res.x * mix(0.145, 0.247, params.compact));
  let horizon = round(res.y * mix(0.715, 0.57, params.compact));
  var color: vec3f;
  if (px.x < rail) {
    color = consoleRail(vec2f(px.x / rail, uv.y), px, horizon / res.y, unit);
  } else if (px.y < horizon) {
    color = spectrum(uv, px, rail / res.x, horizon / res.y, unit);
  } else {
    let start = vec2f(rail, horizon);
    color = logStream(px - start, res - start, unit);
  }
  let border = max(inside(px.x, rail, rail + 1.0), inside(px.y, horizon, horizon + 1.0));
  return vec4f(mix(color, max(color, slate * 0.60), border), 1.0);
}
`

let preparedCache: ReturnType<typeof prepareShader> | undefined

export function prepareDocsSpectralPrism(): ReturnType<typeof prepareShader> {
  preparedCache ??= prepareShader(docsSpectralPrismWgsl, "docs_spectral_prism.wgsl")
  return preparedCache
}
