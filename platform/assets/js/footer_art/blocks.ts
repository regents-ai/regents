import {blocksVertex, blocksFragment} from "./shaders"
import {program} from "./program"

export function setupCubes(gl: WebGL2RenderingContext, canvas: HTMLCanvasElement) {
  const cubes = program(gl, blocksVertex, blocksFragment, ["nextLaunch", "nextKick"])
  const clock = gl.getUniformLocation(cubes.handle, "elapsed")
  const stroke = gl.getUniformLocation(cubes.handle, "stroke")
  const force = gl.getUniformLocation(cubes.handle, "force")
  const mesh: number[] = [],
    targets: number[][][] = [[], [], [], [], []],
    N = 832
  // All three surfaces of a cut crystal, with real side, edge and corner faces.
  const cut = 0.844
  function polygon(points: number[][], n: number[]) {
    let len = Math.hypot(...n)
    let normal = n.map((k) => k / len)
    for (let j = 1; j < points.length - 1; j++)
      for (const p of [points[0], points[j], points[j + 1]]) mesh.push(...p, ...normal)
  }
  for (let dim = 0; dim < 3; dim++) {
    const b = (dim + 1) % 3,
      c = (dim + 2) % 3
    function pt(x: number, y: number, z: number) {
      const q: number[] = []
      q[dim] = x
      q[b] = y
      q[c] = z
      return q
    }
    for (const x of [-1, 1]) {
      polygon([pt(x, cut, cut), pt(x, cut, -cut), pt(x, -cut, -cut), pt(x, -cut, cut)], pt(x, 0, 0))
      for (const y of [-1, 1]) {
        polygon(
          [pt(x, y * cut, cut), pt(x, y * cut, -cut), pt(x * cut, y, -cut), pt(x * cut, y, cut)],
          pt(x, y, 0),
        )
        if (!dim)
          for (const z of [-1, 1])
            polygon(
              [pt(x, y * cut, z * cut), pt(x * cut, y, z * cut), pt(x * cut, y * cut, z)],
              pt(x, y, z),
            )
      }
    }
  }
  const {sin, cos, PI} = Math,
    T = 2 * PI
  // Eight by eight smaller prisms form each of the 13 crown tiles.
  for (let k = 0; k < 13; k++) {
    let cx = k < 3 ? 2 * k - 2 : ((k - 3) % 5) - 2,
      cy = k < 3 ? 1 : k < 8 ? 0 : -1
    for (let y = -3.5; y <= 3.5; y++)
      for (let x = -3.5; x <= 3.5; x++)
        targets[0].push([0.21 * cx + 0.0248 * x, 0.21 * cy + 0.0248 * y, 0, 0.0229])
  }
  // A 24 x 24 die surrounded by 32 contact pads.
  for (let y = -11.5; y <= 11.5; y++)
    for (let x = -11.5; x <= 11.5; x++) targets[1].push([x * 0.023, y * 0.023, 0.023, 0.0214])
  for (let k = 0; k < 4; k++)
    for (let row = 0; row < 8; row++)
      for (let y = 0; y < 4; y++)
        for (let x = 0; x < 2; x++) {
          const r = (k * PI) / 2,
            u = (row - 3.5) * 0.067 + (x - 0.5) * 0.023,
            v = 0.304 + y * 0.024
          targets[1].push([u * cos(r) - v * sin(r), v * cos(r) + u * sin(r), -0.014, 0.0215])
        }
  // Raised relief of a cloud. Sort a regular lattice by distance to the lobes.
  const surface: number[][] = []
  for (let x = -23; x <= 23; x++)
    for (let y = -17; y <= 17; y++) {
      const u = x * 0.0225,
        v = y * 0.0225
      let d = 1,
        z = 0
      for (const [cx, cy, r] of [
        [-0.305, -0.085, 0.162],
        [-0.18, 0.033, 0.18],
        [0.028, 0.094, 0.226],
        [0.267, -0.05, 0.184],
        [-0.014, -0.094, 0.207],
      ]) {
        const rr = (u - cx) ** 2 + (v - cy) ** 2
        d = Math.min(d, Math.sqrt(rr) - r)
        z = Math.max(z, Math.sqrt(Math.max(0, r * r - rr)))
      }
      d = Math.max(d, -0.223 - v)
      surface.push([u, v - 0.025, z - 0.09, 0.0216, d])
    }
  surface.sort((a, b) => a[4] - b[4])
  targets[2] = surface.slice(0, N).map((p) => p.slice(0, 4))
  // Two chains with interlocking, perpendicular cross sections.
  for (const side of [-1, 1])
    for (let i = 0; i < 52; i++)
      for (let j = 0; j < 8; j++) {
        const a = (T * i) / 52,
          b = (T * j) / 8,
          R = 0.227 + 0.052 * cos(b),
          r = side * 0.7
        let x = side * 0.173 + R * cos(a),
          y = R * sin(a),
          z = 0.052 * sin(b)
        targets[3].push([x, y * cos(r) - z * sin(r), y * sin(r) + z * cos(r), 0.0336])
      }
  // A moving, cylindrical shackle and a solid 24 by 18 block body.
  for (let y = -8.5; y <= 8.5; y++)
    for (let x = -11.5; x <= 11.5; x++)
      targets[4].push([x * 0.024, y * 0.024 - 0.165, 0.036, 0.0229])
  for (let k = -19.5; k <= 19.5; k++)
    for (let j = 0; j < 10; j++) {
      const a = Math.max(-0.5, Math.min(0.5, k / 25)) * PI,
        b = (j * T) / 10,
        R = 0.158 + 0.036 * cos(b)
      targets[4].push([
        R * sin(a),
        0.188 + R * cos(a) - 0.021 * Math.max(0, Math.abs(k) - 12.5),
        0.036 * sin(b),
        0.0215,
      ])
    }
  // Register corresponding regions so entire parts can roll into one another.
  function assign(list: number[][], axis = 0): number[][] {
    if (list.length < 2) return list
    list.sort((a, b) => a[axis] - b[axis])
    let mid = list.length >> 1
    return [...assign(list.slice(0, mid), 1 - axis), ...assign(list.slice(mid), 1 - axis)]
  }
  const vao = gl.createVertexArray()
  gl.bindVertexArray(vao)
  function attrib(i: number, count: number, stride: number, offset: number, div: number) {
    gl.enableVertexAttribArray(i)
    gl.vertexAttribPointer(i, count, gl.FLOAT, false, stride, offset)
    gl.vertexAttribDivisor(i, div)
  }
  const buffers: WebGLBuffer[] = []
  function put(data: number[]) {
    const buf = gl.createBuffer()
    buffers.push(buf)
    gl.bindBuffer(gl.ARRAY_BUFFER, buf)
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(data), gl.STATIC_DRAW)
  }
  put(mesh)
  attrib(0, 3, 24, 0, 0)
  attrib(1, 3, 24, 12, 0)
  targets.forEach((list, i) => {
    put(assign(list).flat())
    attrib(i + 2, 4, 16, 0, 1)
  })
  // A pointer stroke updates one launch point and impulse per block on the GPU.
  // Keep the previous buffer readable while writing the next one.
  const impacts = [0, 1].map(() => {
    const buffer = gl.createBuffer()
    buffers.push(buffer)
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer)
    gl.bufferData(gl.ARRAY_BUFFER, N * 32, gl.DYNAMIC_COPY)
    return buffer
  })
  function readImpacts(buffer: WebGLBuffer) {
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer)
    attrib(7, 4, 32, 0, 1)
    attrib(8, 4, 32, 16, 1)
  }
  let current = 0
  readImpacts(impacts[current])

  const path = new Float32Array(4)
  let lastMove = 0
  let strength = 0
  function knock(event: PointerEvent) {
    if (
      event.pointerType === "touch" ||
      event.button > 0 ||
      canvas.parentElement!.hasAttribute("data-paused")
    )
      return
    const click = event.type === "pointerdown"
    if (!click && strength < 0) return
    const {clientWidth, clientHeight} = canvas
    const x = event.offsetX / clientWidth
    const y = 1 - event.offsetY / clientHeight
    const dt = event.timeStamp - lastMove
    if (!strength || click) {
      const connect = !click && lastMove > 0 && dt < 100
      path[0] = connect ? path[2] : x
      path[1] = connect ? path[3] : y
    }
    path[2] = x
    path[3] = y
    const distance = Math.hypot((x - path[0]) * clientWidth, (y - path[1]) * clientHeight)
    // Negative means a radial burst. Swipes scale with speed in pixels per millisecond.
    strength = click ? -1 : Math.min(1, 0.18 + distance / Math.max(12, dt))
    lastMove = event.timeStamp
  }
  const leave = () => {
    lastMove = 0
  }
  canvas.addEventListener("pointermove", knock)
  canvas.addEventListener("pointerdown", knock)
  canvas.addEventListener("pointerleave", leave)

  return {
    draw(time: number, small: boolean, elapsed: number) {
      cubes.use(time, small)
      gl.bindVertexArray(vao)
      gl.uniform1f(clock, elapsed)
      if (strength) {
        gl.uniform4fv(stroke, path)
        gl.uniform1f(force, strength)
        current = 1 - current
        gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, impacts[current])
        gl.enable(gl.RASTERIZER_DISCARD)
        gl.beginTransformFeedback(gl.POINTS)
        gl.drawArraysInstanced(gl.POINTS, 0, 1, N)
        gl.endTransformFeedback()
        gl.disable(gl.RASTERIZER_DISCARD)
        gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null)
        readImpacts(impacts[current])
        strength = 0
        gl.uniform1f(force, 0)
      }
      gl.clear(gl.DEPTH_BUFFER_BIT)
      gl.enable(gl.DEPTH_TEST)
      gl.drawArraysInstanced(gl.TRIANGLES, 0, mesh.length / 6, N)
    },
    dispose() {
      canvas.removeEventListener("pointermove", knock)
      canvas.removeEventListener("pointerdown", knock)
      canvas.removeEventListener("pointerleave", leave)
      gl.deleteVertexArray(vao)
      buffers.forEach((buffer) => gl.deleteBuffer(buffer))
      cubes.dispose()
    },
  }
}
