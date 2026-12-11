/**
 * The Account picture's WGSL, in two parts drawn back to front: the ground (the
 * light pool under the middle cube and the rings) and the cubes.
 *
 * Everything is shaded by the still picture's rules
 * (`RegentsWeb.Account.AccountPicture.Still`), mixing in sRGB as the SVG does,
 * so the two pictures meet when one fades over the other. A face is lit by how
 * squarely it meets the light, times its cube's exposure, then shaded along
 * itself: a side from its top edge down, a top from its back edge forward. The
 * ground is drawn over the page's own, so where there is no pool and no ring
 * the page shows through.
 */

const view = /* wgsl */ `
struct View {
  // The camera, without perspective: which way is right, up and back toward
  // it, with half the stage's width and height in scene units and device
  // pixels to a CSS pixel; and the point at the stage's middle.
  right: vec4f,
  up: vec4f,
  back: vec4f,
  middle: vec4f,
  // The canvas in device pixels, and one over each.
  size: vec4f,
  // Which way the light comes from.
  light: vec4f,
  // The theme's colours: the rings', and the middle cube's, which its light pool takes.
  ring: vec4f,
  core: vec4f,
  // The agents' ring and the wallets' ring: each one's radius and how much it shows.
  rings: vec4f,
  // The light pool: its radius and how strong it is at the middle.
  pool: vec4f,
}

@group(0) @binding(0) var<uniform> view: View;

const AMBIENT = 0.46;
const DIFFUSE = 0.54;
// How far in front of and behind the stage's middle the depth test reaches, in scene units.
const DEPTH = 10.0;

fn toClip(p: vec3f) -> vec4f {
  let d = p - view.middle.xyz;
  let near = dot(d, view.back.xyz);
  return vec4f(dot(d, view.right.xyz) / view.right.w, dot(d, view.up.xyz) / view.up.w, 0.5 - near / (2.0 * DEPTH), 1.0);
}

// Darker below one, toward white above it, as the still picture mixes.
fn shade(base: vec3f, k: f32) -> vec3f {
  if (k <= 1.0) {
    return base * k;
  }
  return mix(base, vec3f(1.0), min(k, 2.0) - 1.0);
}

// Breaks up the steps between neighbouring 8-bit colours.
fn grain(p: vec2f) -> f32 {
  return (fract(sin(dot(p, vec2f(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
}
`

/**
 * The ground, one ray a pixel along the view down to it: the light pool, fading
 * as the square of the way to its edge, then each ring as a line a CSS pixel
 * wide over it, in premultiplied colour.
 */
const ground = /* wgsl */ `
${view}

@vertex fn vs_main(@builtin(vertex_index) vertex: u32) -> @builtin(position) vec4f {
  let x = f32((vertex << 1u) & 2u);
  let y = f32(vertex & 2u);
  return vec4f(x * 2.0 - 1.0, y * 2.0 - 1.0, 1.0, 1.0);
}

// How much of a ring of this radius covers the pixel at this distance from the middle.
fn line(r: f32, pixel: f32, radius: f32, shown: f32) -> f32 {
  return clamp(view.back.w * 0.5 + 0.5 - abs(r - radius) / pixel, 0.0, 1.0) * shown;
}

@fragment fn fs_main(@builtin(position) position: vec4f) -> @location(0) vec4f {
  let ndc = vec2f(position.x * view.size.z * 2.0 - 1.0, 1.0 - position.y * view.size.w * 2.0);
  let s = view.middle.xyz + view.right.xyz * ndc.x * view.right.w + view.up.xyz * ndc.y * view.up.w;
  let p = s - view.back.xyz * (s.y / view.back.y);
  let r = length(p.xz);
  // Derivatives are taken here, where every pixel takes them together.
  let pixel = max(fwidth(r), 1e-5);

  let fall = max(1.0 - r / view.pool.x, 0.0);
  let glow = view.pool.y * fall * fall;
  var colour = view.core.rgb * glow;
  var alpha = glow;

  let agents = line(r, pixel, view.rings.x, view.rings.y);
  colour = view.ring.rgb * agents + colour * (1.0 - agents);
  alpha = agents + alpha * (1.0 - agents);
  let wallets = line(r, pixel, view.rings.z, view.rings.w);
  colour = view.ring.rgb * wallets + colour * (1.0 - wallets);
  alpha = wallets + alpha * (1.0 - wallets);

  return vec4f(colour, alpha);
}
`

/** One cube per instance, its six faces from the vertex index; nothing of it below the ground. */
const cubes = /* wgsl */ `
${view}

struct CubeIn {
  @builtin(vertex_index) vertex: u32,
  // Its middle, and half its size.
  @location(0) place: vec4f,
  // Its colour, and its exposure.
  @location(1) colour: vec4f,
}

struct CubeOut {
  @builtin(position) position: vec4f,
  // The face's two shades, from its first edge to its second.
  @location(0) @interpolate(flat) first: vec3f,
  @location(1) @interpolate(flat) second: vec3f,
  @location(2) grade: f32,
  // Where on the face, from -1 to 1 each way, and whether it is a top.
  @location(3) face: vec2f,
  @location(4) @interpolate(flat) top: f32,
  // How high above the ground.
  @location(5) height: f32,
}

struct Face {
  normal: vec3f,
  up: vec3f,
  across: vec3f,
  kind: u32,
}

fn faceOf(index: u32) -> Face {
  let x = vec3f(1.0, 0.0, 0.0);
  let y = vec3f(0.0, 1.0, 0.0);
  let z = vec3f(0.0, 0.0, 1.0);
  switch index {
    case 0u: { return Face(x, y, z, 0u); }
    case 1u: { return Face(-x, y, z, 0u); }
    case 2u: { return Face(z, y, x, 0u); }
    case 3u: { return Face(-z, y, x, 0u); }
    case 4u: { return Face(y, z, x, 1u); }
    default: { return Face(-y, z, x, 2u); }
  }
}

@vertex fn vs_main(in: CubeIn) -> CubeOut {
  var corners = array<vec2f, 4>(vec2f(1.0, 1.0), vec2f(1.0, -1.0), vec2f(-1.0, -1.0), vec2f(-1.0, 1.0));
  var order = array<u32, 6>(0u, 1u, 2u, 0u, 2u, 3u);
  // How much lighter each kind of face's first edge is than its second: a side, a top, a bottom.
  var grades = array<vec2f, 3>(vec2f(1.08, 0.84), vec2f(1.16, 0.98), vec2f(0.6, 0.6));
  let face = faceOf(in.vertex / 6u);
  let corner = corners[order[in.vertex % 6u]];
  let h = in.place.w;
  let p = in.place.xyz + (face.normal + face.up * corner.x + face.across * corner.y) * h;

  let k = in.colour.w * (AMBIENT + DIFFUSE * max(dot(face.normal, view.light.xyz), 0.0));
  let g = grades[face.kind];

  var out: CubeOut;
  out.position = toClip(p);
  out.first = shade(in.colour.rgb, k * g.x);
  out.second = shade(in.colour.rgb, k * g.y);
  // A side runs from its top edge down; a top from its back edge forward.
  out.grade = select((1.0 - corner.x) * 0.5, (1.0 + corner.x) * 0.5, face.kind == 1u);
  out.face = corner;
  out.top = select(0.0, 1.0, face.kind == 1u);
  out.height = p.y;
  return out;
}

@fragment fn fs_main(in: CubeOut) -> @location(0) vec4f {
  // A clean light edge round each top, a device pixel wide. Derivatives are
  // taken first, where every pixel takes them together.
  let edge = 1.0 - max(abs(in.face.x), abs(in.face.y));
  let rim = in.top * (1.0 - smoothstep(0.0, fwidth(edge) * 1.5, edge));
  // A cube rising or sinking shows only above the ground.
  if (in.height < -1e-4) {
    discard;
  }
  var colour = mix(in.first, in.second, in.grade);
  colour = mix(colour, min(colour * 1.15 + 0.04, vec3f(1.0)), rim * 0.7);
  return vec4f(colour + grain(in.position.xy), 1.0);
}
`

export const shaders = {ground, cubes}
