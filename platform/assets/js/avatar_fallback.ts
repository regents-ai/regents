/**
 * CSP-safe avatar fallback: hides any `[data-avatar-img]` that fails to load
 * and reveals the sibling `.rg-avatar__fallback` monogram rendered by
 * `RegentsWeb.Components.Avatar`. State is stored on `[data-avatar-box]` via
 * `data-avatar-failed=<src>` and preserved across LiveView morphdom patches
 * by `preserveAvatarFallbackState` whenever the image `src` has not changed.
 */
function revealFallback(img: HTMLImageElement): void {
  const box = img.closest<HTMLElement>("[data-avatar-box]")
  if (!box) return
  box.setAttribute("data-avatar-failed", img.getAttribute("src") ?? "1")
  img.hidden = true
  const fallback = box.querySelector<HTMLElement>(".rg-avatar__fallback")
  if (fallback) fallback.hidden = false
}

function clearFallback(img: HTMLImageElement): void {
  const box = img.closest<HTMLElement>("[data-avatar-box]")
  if (!box) return
  box.removeAttribute("data-avatar-failed")
  img.hidden = false
  const fallback = box.querySelector<HTMLElement>(".rg-avatar__fallback")
  if (fallback) fallback.hidden = true
}

export function preserveAvatarFallbackState(fromEl: Element, toEl: Element): void {
  const failedSrc = fromEl.getAttribute("data-avatar-failed")
  if (!failedSrc) return
  const nextSrc = toEl.querySelector<HTMLImageElement>("img[data-avatar-img]")?.getAttribute("src")
  if (nextSrc && nextSrc === failedSrc) {
    toEl.setAttribute("data-avatar-failed", failedSrc)
  }
}

function sweepBrokenAvatars(root: ParentNode = document): void {
  root.querySelectorAll<HTMLImageElement>("img[data-avatar-img]").forEach(img => {
    if (img.complete && img.naturalWidth === 0) {
      revealFallback(img)
    }
  })
}

export function installAvatarFallback(): void {
  document.addEventListener(
    "error",
    event => {
      const target = event.target
      if (target instanceof HTMLImageElement && target.hasAttribute("data-avatar-img")) {
        revealFallback(target)
      }
    },
    true,
  )

  document.addEventListener(
    "load",
    event => {
      const target = event.target
      if (target instanceof HTMLImageElement && target.hasAttribute("data-avatar-img") && target.naturalWidth > 0) {
        clearFallback(target)
      }
    },
    true,
  )

  window.addEventListener("load", () => sweepBrokenAvatars())
  window.addEventListener("phx:page-loading-stop", () => sweepBrokenAvatars())
  window.addEventListener("phx:update", () => sweepBrokenAvatars())
  sweepBrokenAvatars()
}
