import {common} from "./shaders"

export function program(
  gl: WebGL2RenderingContext,
  vertex: string,
  fragment: string,
  feedback?: string[],
) {
  const handle = gl.createProgram()
  const attach = (kind: number, source: string) => {
    const shader = gl.createShader(kind)!
    gl.shaderSource(shader, "#version 300 es\n" + common + source)
    gl.compileShader(shader)
    gl.attachShader(handle, shader)
    gl.deleteShader(shader)
  }
  attach(gl.VERTEX_SHADER, vertex)
  attach(gl.FRAGMENT_SHADER, fragment)
  if (feedback) gl.transformFeedbackVaryings(handle, feedback, gl.INTERLEAVED_ATTRIBS)
  gl.linkProgram(handle)
  if (!gl.getProgramParameter(handle, gl.LINK_STATUS)) {
    const message = gl.getProgramInfoLog(handle)
    gl.deleteProgram(handle)
    throw new Error(message || "Could not load the footer artwork")
  }
  const stamp = gl.getUniformLocation(handle, "t")
  const dims = gl.getUniformLocation(handle, "size")
  const light = gl.getUniformLocation(handle, "light")
  const narrow = gl.getUniformLocation(handle, "mobile")
  return {
    handle,
    use(time: number, small: boolean, lightMode = false) {
      gl.useProgram(handle)
      gl.uniform1f(stamp, time)
      gl.uniform2f(dims, gl.drawingBufferWidth, gl.drawingBufferHeight)
      gl.uniform1i(narrow, Number(small))
      if (light) gl.uniform1i(light, Number(lightMode))
    },
    dispose() {
      gl.deleteProgram(handle)
    },
  }
}
