function findFallbackTarget(img: HTMLImageElement): Element | null {
  const next = img.nextElementSibling
  if (next && next.hasAttribute("data-img-fallback-target")) return next
  const box = img.closest<HTMLElement>("[data-img-fallback-box]")
  return box?.querySelector("[data-img-fallback-target]") ?? null
}

function applyFallback(img: HTMLImageElement): void {
  const insideBlog = Boolean(img.closest("#blog-content"))
  const optedIn = img.hasAttribute("data-img-fallback") || insideBlog
  if (!optedIn) return

  img.hidden = true
  img.setAttribute("hidden", "")
  img.dataset.imgFallbackFailed = img.getAttribute("src") ?? "1"

  const target = findFallbackTarget(img)
  if (target) {
    target.removeAttribute("hidden")
    target.setAttribute("data-img-fallback-revealed", "true")
  }

  if (insideBlog) {
    const hero = img.closest("figure.rg-blog__hero") as HTMLElement | null
    if (hero) hero.hidden = true
  }
}

function clearFallback(img: HTMLImageElement): void {
  if (!img.hasAttribute("data-img-fallback") || !img.dataset.imgFallbackFailed) return
  delete img.dataset.imgFallbackFailed
  img.hidden = false
  img.removeAttribute("hidden")
  const target = findFallbackTarget(img)
  if (target && target.getAttribute("data-img-fallback-revealed") === "true") {
    target.setAttribute("hidden", "")
    target.removeAttribute("data-img-fallback-revealed")
  }
}

export function preserveImageFallbackState(fromEl: Element, toEl: Element): void {
  if (fromEl instanceof HTMLImageElement && toEl instanceof HTMLImageElement) {
    const failed = fromEl.dataset.imgFallbackFailed
    if (failed && (toEl.getAttribute("src") ?? "1") === failed) {
      toEl.hidden = true
      toEl.setAttribute("hidden", "")
      toEl.dataset.imgFallbackFailed = failed
    }
  } else if (
    fromEl.getAttribute("data-img-fallback-revealed") === "true" &&
    toEl.hasAttribute("data-img-fallback-target")
  ) {
    toEl.removeAttribute("hidden")
    toEl.setAttribute("data-img-fallback-revealed", "true")
  }
}

export function sweepBrokenImages(root: ParentNode = document): void {
  root.querySelectorAll<HTMLImageElement>("img[data-img-fallback], #blog-content img").forEach((img) => {
    const src = img.getAttribute("src")?.trim() ?? ""
    if (!src || (img.complete && img.naturalWidth === 0)) applyFallback(img)
  })
}

export function installImageFallbacks(): void {
  document.addEventListener(
    "error",
    (event) => {
      if (event.target instanceof HTMLImageElement) applyFallback(event.target)
    },
    true,
  )

  document.addEventListener(
    "load",
    (event) => {
      if (event.target instanceof HTMLImageElement && event.target.naturalWidth > 0) {
        clearFallback(event.target)
      }
    },
    true,
  )

  sweepBrokenImages()
  window.addEventListener("load", () => sweepBrokenImages())
  window.addEventListener("phx:page-loading-stop", () => sweepBrokenImages())
  window.addEventListener("phx:update", () => sweepBrokenImages())
}
