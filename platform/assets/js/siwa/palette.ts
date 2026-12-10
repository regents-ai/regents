/**
 * Shared CSS-token color resolver for SIWA dashboard vgpu 0.6.0 islands.
 *
 * Evaluates canonical design-system tokens (`--color-surface`, `--color-fg`,
 * `--color-button`, `--color-success`, `--color-warning`, `--color-error`,
 * `--palette-powder-blue`, `--palette-tangerine-tango`) against the active
 * `data-theme` and `color-scheme` so shaders stay 100% theme-aware in both
 * dark and light modes with zero hardcoded colors in stylesheets.
 */

export type Rgba = [number, number, number, number]

export type SiwaGpuPalette = {
  surface: Rgba
  ink: Rgba
  accent: Rgba
  secondary: Rgba
  success: Rgba
  warning: Rgba
  error: Rgba
  light: number
}

let probeCtx: CanvasRenderingContext2D | null | undefined

function toLinear(u8: number): number {
  const v = u8 / 255
  return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4
}

function resolveTokenLinear(probe: HTMLElement, varName: string, fallback: Rgba): Rgba {
  probe.style.color = ""
  probe.style.color = `var(${varName})`
  const computed = getComputedStyle(probe).color.trim()
  if (!computed) return fallback

  const rgbMatch = computed.match(/^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i)
  if (rgbMatch) {
    return [
      toLinear(Number(rgbMatch[1])),
      toLinear(Number(rgbMatch[2])),
      toLinear(Number(rgbMatch[3])),
      1,
    ]
  }

  if (probeCtx === undefined) {
    const canvas = document.createElement("canvas")
    canvas.width = 1
    canvas.height = 1
    probeCtx = canvas.getContext("2d", {willReadFrequently: true})
  }
  if (!probeCtx) return fallback

  probeCtx.clearRect(0, 0, 1, 1)
  probeCtx.fillStyle = "rgb(0, 0, 0)"
  probeCtx.fillStyle = computed
  probeCtx.fillRect(0, 0, 1, 1)
  const data = probeCtx.getImageData(0, 0, 1, 1).data
  return [toLinear(data[0]), toLinear(data[1]), toLinear(data[2]), 1]
}

export function readSiwaGpuPalette(root: HTMLElement): SiwaGpuPalette {
  const probe = document.createElement("span")
  probe.setAttribute("aria-hidden", "true")
  probe.style.position = "absolute"
  probe.style.visibility = "hidden"
  probe.style.pointerEvents = "none"
  root.append(probe)

  try {
    const surface = resolveTokenLinear(probe, "--color-surface", [0.015, 0.015, 0.018, 1])
    const ink = resolveTokenLinear(probe, "--color-fg", [0.85, 0.85, 0.88, 1])
    const lum = 0.2126 * surface[0] + 0.7152 * surface[1] + 0.0722 * surface[2]
    const light = lum > 0.25 ? 1 : 0
    const accent = resolveTokenLinear(
      probe,
      light > 0.5 ? "--ash-action" : "--palette-powder-blue",
      [0.42, 0.6, 0.62, 1],
    )
    const secondary = resolveTokenLinear(probe, "--palette-tangerine-tango", [0.95, 0.11, 0.01, 1])
    const success = resolveTokenLinear(probe, "--color-success", [0.21, 0.68, 0.39, 1])
    const warning = resolveTokenLinear(probe, "--color-warning", [0.91, 0.54, 0.14, 1])
    const error = resolveTokenLinear(probe, "--color-error", [0.96, 0.32, 0.27, 1])
    return {surface, ink, accent, secondary, success, warning, error, light}
  } finally {
    probe.remove()
  }
}
