function applyFallback(img: HTMLImageElement): void {
  const insideBlog = Boolean(img.closest("#blog-content"))
  const optedIn = img.hasAttribute("data-img-fallback") || insideBlog
  if (!optedIn) return

  img.hidden = true

  const next = img.nextElementSibling as HTMLElement | null
  if (next && next.hasAttribute("data-img-fallback-target")) {
    next.hidden = false
  }

  if (insideBlog) {
    const hero = img.closest("figure.rg-blog__hero") as HTMLElement | null
    if (hero) hero.hidden = true
  }
}

export function sweepBrokenImages(root: ParentNode = document): void {
  root.querySelectorAll<HTMLImageElement>("img[data-img-fallback], #blog-content img").forEach((img) => {
    if (img.complete && img.naturalWidth === 0) applyFallback(img)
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

  sweepBrokenImages()
  window.addEventListener("load", () => sweepBrokenImages())
  window.addEventListener("phx:page-loading-stop", () => sweepBrokenImages())
}
