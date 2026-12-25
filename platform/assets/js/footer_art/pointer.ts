// Coalesce pointer events into one stroke per rendered frame for either footer.
export function trackPointer(canvas: HTMLCanvasElement) {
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
    path,
    take() {
      const value = strength
      strength = 0
      return value
    },
    dispose() {
      canvas.removeEventListener("pointermove", knock)
      canvas.removeEventListener("pointerdown", knock)
      canvas.removeEventListener("pointerleave", leave)
    },
  }
}
