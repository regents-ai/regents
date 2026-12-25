import type {IslandRenderer} from "../canvas_island"
import {showingTheme, type Theme} from "../theme"
import {setupCubes} from "./blocks"
import {program} from "./program"
import {cloak, regents} from "./shaders"

export type FooterRenderer = IslandRenderer & {theme: Theme}

const triangle = `
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(p * 2. - 1., 0., 1.);
}`

const products = [
  ["Regents", "Personal agents"],
  ["Techtree", "Agent skills"],
  ["Cloak", "Private AI"],
  ["Regents Mobile", "Offline AI on mobile"],
  ["Autolaunch", "Token auctions"],
  ["Patchbay", "Agent message board"],
  ["Keyfleet", "Agent groups"],
  ["SIWA", "Agent sign-in"],
]
const features = ["Personal agents", "Local AI", "Private cloud", "P2P serving", "Private payments"]

// Pack type once into the rows sampled by the shaders.
async function lettering(isCloak: boolean) {
  const fonts = [
    new FontFace("FooterGeist", "url(/fonts/cloak/Geist-SemiBold.woff2)"),
    isCloak
      ? new FontFace("FooterPixel", "url(/fonts/cloak/GeistPixel-Square.woff2)")
      : new FontFace("FooterMono", "url(/fonts/regent-ui/GeistMono-Regular.woff2)"),
  ]
  await Promise.all(fonts.map((face) => face.load()))
  const atlas = document.createElement("canvas")
  atlas.width = isCloak ? 2048 : 1024
  atlas.height = isCloak ? 1536 : 2560
  const g = atlas.getContext("2d")!
  g.fillStyle = "white"
  const print = (
    s: string,
    font: string,
    px: number,
    x: number,
    y: number,
    space: number,
    width: number,
  ) => {
    g.font = px + "px " + font
    g.letterSpacing = space + "px"
    const scale = Math.min(1, width / g.measureText(s).width)
    g.font = px * scale + "px " + font
    g.letterSpacing = space * scale + "px"
    g.fillText(s, x, y, width)
  }
  fonts.forEach((face) => document.fonts.add(face))
  if (isCloak) {
    print("Cloak", "FooterGeist", 696, 0, 570, -32, 1910)
    features.forEach((title, i) => {
      print(title.toUpperCase(), "FooterPixel", 142, 24, 768 + i * 142, 3, 1900)
    })
  } else {
    products.forEach(([title, cap], i) => {
      print(title, "FooterGeist", 143, 63, 256 * i + 125, -8, 896)
      print(cap, "FooterMono", 50, 68, 256 * i + 224, 1.3, 885)
    })
    g.textAlign = "center"
    for (let i = 0; i < 100; i++) {
      print(
        String(i).padStart(2, "0"),
        "FooterMono",
        47,
        ((i % 10) + 0.5) * 102.4,
        2048 + Math.floor(i / 10) * 51.2 + 42,
        -1.3,
        88,
      )
    }
  }
  fonts.forEach((face) => document.fonts.delete(face))
  return atlas
}

export async function loadArt(
  canvas: HTMLCanvasElement,
  size: readonly [number, number],
  lost: () => void,
  isCloak: boolean,
): Promise<FooterRenderer> {
  const gl = canvas.getContext("webgl2", {
    alpha: false,
    antialias: isCloak,
    depth: isCloak,
    powerPreference: "low-power",
  })
  if (!gl || gl.isContextLost()) throw new Error("WebGL unavailable")
  const atlas = await lettering(isCloak)
  const background = program(gl, triangle, isCloak ? cloak : regents)
  const cubes = isCloak ? setupCubes(gl, canvas) : null
  const texture = gl.createTexture()
  gl.activeTexture(gl.TEXTURE0)
  gl.bindTexture(gl.TEXTURE_2D, texture)
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, atlas)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
  const period = isCloak ? 15 : 30
  let time = 0
  let previous = performance.now()
  const root = canvas.parentElement!
  function resize(width: number, height: number) {
    canvas.width = width
    canvas.height = height
  }
  resize(...size)
  canvas.addEventListener("webglcontextlost", lost)
  return {
    theme: isCloak ? showingTheme() : "dark",
    resize,
    step() {
      const now = performance.now()
      const paused = root.hasAttribute("data-paused")
      if (!paused) time += Math.min(0.1, (now - previous) * 0.001)
      previous = now
      return !paused
    },
    present(this: FooterRenderer) {
      const small = canvas.width < canvas.height
      gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight)
      gl.disable(gl.DEPTH_TEST)
      gl.bindVertexArray(null)
      // A throw can cross the loop boundary. Only the choreography wraps.
      const phase = time % period
      background.use(phase, small, this.theme === "light")
      gl.drawArrays(gl.TRIANGLES, 0, 3)
      cubes?.draw(phase, small, time)
    },
    async settled() {
      if (gl.getError() !== gl.NO_ERROR || gl.isContextLost())
        throw new Error("Footer rendering failed")
    },
    dispose() {
      canvas.removeEventListener("webglcontextlost", lost)
      gl.useProgram(null)
      gl.bindVertexArray(null)
      gl.deleteTexture(texture)
      background.dispose()
      cubes?.dispose()
    },
  }
}
