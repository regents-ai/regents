// The six lights follow the physical stations of the two bench layouts.
// Broad changes of light under the projected mesh follow the climb.
export const techtreeJourneyWgsl = /* wgsl */ `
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

fn srgb(c: vec3f) -> vec3f {
  return select(1.055 * pow(c, vec3f(1.0 / 2.4)) - vec3f(0.055), c * 12.92, c <= vec3f(0.0031308));
}

@fragment fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let aspect = u.state.z;
  let narrow = aspect < 1.15;
  let size = select(vec2f(768, 576), vec2f(360, 356), narrow);
  let step = u.viewport.w;
  let progress = u.viewport.z;
  let pulse = u.state.y;
  let ground = srgb(u.ground.rgb);
  let accent = srgb(u.accent.rgb);
  let wide = array<vec2f, 6>(
    vec2f(146, 196), vec2f(528, 223), vec2f(680, 179),
    vec2f(360, 223), vec2f(680, 259), vec2f(376, 454)
  );
  let phone = array<vec2f, 6>(
    vec2f(84, 121), vec2f(216, 148), vec2f(216, 226),
    vec2f(216, 72), vec2f(306, 226), vec2f(92, 284)
  );
  let a = u32(floor(step));
  let b = min(5u, a + 1u);
  let focus = mix(select(wide[a], phone[a], narrow), select(wide[b], phone[b], narrow), fract(step));
  let delta = (uv * size - focus) / size.y;
  let pool = exp(-dot(delta, delta) * 14.0);
  let pitch = select(18.0, 12.0, narrow);
  let grid = length((fract(uv * size / pitch) - 0.5) * pitch);
  let px = size.y / max(u.viewport.y, 1.0);
  let dots = 1.0 - smoothstep(0.5, 0.5 + px, grid);

  // Light travels from the basin to the summit over the first three chapters.
  let climb = smoothstep(0.0, 0.46, progress);
  let point = mix(vec2f(0.52, 0.91), vec2f(0.77, 0.64), climb);
  let d = (uv - point) * vec2f(aspect, 1.0);
  let glow = exp(-dot(d,d) * 32.0) * (1.0 - smoothstep(2.5, 3.0, step));
  let light = pool * (0.13 + 0.04 * pulse) + dots * (0.09 + pool * 0.14);
  return vec4f(mix(ground, accent, (glow * 0.16 + light) * mix(0.83, 1.0, u.state.x)), 1.0);
}
`
