// Move across the visible hexagons, including gaps left by filters.
function navigate(event: KeyboardEvent) {
  const from = event.target
  const grid = event.currentTarget
  if (!(from instanceof HTMLButtonElement) || !(grid instanceof HTMLElement)) return
  if (event.metaKey || event.altKey || event.ctrlKey) return

  const {key} = event
  if (!["ArrowRight", "ArrowLeft", "ArrowUp", "ArrowDown", "Home", "End"].includes(key)) return
  event.preventDefault()
  const cells = Array.from(grid.querySelectorAll<HTMLButtonElement>(".semantic-grid__cell:enabled"))
  let next: HTMLButtonElement | undefined
  if (key === "Home" || key === "End") {
    next = key === "Home" ? cells[0] : cells.at(-1)
  } else {
    const horizontal = key === "ArrowLeft" || key === "ArrowRight"
    const sign = key === "ArrowLeft" || key === "ArrowUp" ? -1 : 1
    let best = Infinity
    for (const cell of cells) {
      const dx = cell.offsetLeft - from.offsetLeft
      const dy = cell.offsetTop - from.offsetTop
      const forward = sign * (horizontal ? dx : dy)
      if (forward <= 0) continue
      const distance = forward ** 2 + 2 * (horizontal ? dy : dx) ** 2
      if (distance < best) {
        next = cell
        best = distance
      }
    }
  }
  next?.focus()
  next?.click()
}

export const SemanticGrid = {
  mounted(this: {el: HTMLElement}) { this.el.addEventListener("keydown", navigate) },
  destroyed(this: {el: HTMLElement}) { this.el.removeEventListener("keydown", navigate) },
}
