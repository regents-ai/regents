import type {Hook} from "../hook_composition"

type OsKey = "mac" | "windows" | "linux" | "ios" | "android"

interface OsTarget {
  os: OsKey
  label: string
  href: string
  external: boolean
  icon: string
  facts: string
}

interface NavigatorWithUAData extends Navigator {
  userAgentData?: {
    platform?: string
  }
}

function detectBrowserOs(): OsKey {
  const nav = navigator as NavigatorWithUAData
  const hint = (nav.userAgentData?.platform ?? "").toLowerCase()
  const ua = (navigator.userAgent ?? "").toLowerCase()
  const platform = (navigator.platform ?? "").toLowerCase()

  if (hint === "windows") return "windows"
  if (hint === "android") return "android"
  if (hint === "ios" || hint === "ipados") return "ios"
  if (hint === "linux" || hint === "chrome os" || hint === "chromeos") return "linux"
  if (hint === "macos") return "mac"

  // iPadOS 13+ reports Macintosh + touch points
  const isTouchMac = platform === "macintel" && navigator.maxTouchPoints > 1
  if (isTouchMac || ua.includes("iphone") || ua.includes("ipad") || ua.includes("ipod")) return "ios"
  if (ua.includes("android")) return "android"
  if (ua.includes("windows") || platform.includes("win")) return "windows"
  if (ua.includes("linux") || ua.includes("x11") || ua.includes("cros") || platform.includes("linux")) {
    return "linux"
  }
  return "mac"
}

type CloakOsDownloadHook = Hook & {
  el: HTMLElement
  selectedOs?: OsKey
  cleanup?: () => void
}

const boundOsDownloads = new WeakMap<HTMLElement, {cleanup: () => void; getSelected: () => OsKey}>()

function isOsKey(value: string | undefined): value is OsKey {
  return (
    value === "mac" ||
    value === "windows" ||
    value === "linux" ||
    value === "ios" ||
    value === "android"
  )
}

function mountOsDownload(el: HTMLElement, initialSelected?: OsKey): {
  cleanup: () => void
  getSelected: () => OsKey
} {
  const existing = boundOsDownloads.get(el)
  if (existing) return existing

  const raw = el.dataset.osTargets
  if (!raw) return {cleanup: () => {}, getSelected: () => "mac"}
  let targets: Record<string, OsTarget>
  try {
    targets = JSON.parse(raw) as Record<string, OsTarget>
  } catch {
    return {cleanup: () => {}, getSelected: () => "mac"}
  }

  let selectedOs: OsKey =
    initialSelected ?? (isOsKey(el.dataset.osSelected) ? el.dataset.osSelected : detectBrowserOs())
  if (!targets[selectedOs]) selectedOs = "mac"
  el.dataset.osSelected = selectedOs

  const platformsEl = document.getElementById("cloak-hero-platforms")
  const badges = platformsEl
    ? Array.from(platformsEl.querySelectorAll<HTMLElement>("[data-os-badge]"))
    : []

  const applyView = (os: OsKey, updateCta: boolean) => {
    const target = targets[os] ?? targets.mac
    if (!target) return

    if (updateCta) {
      const cta = el.querySelector<HTMLAnchorElement>("[data-os-cta]")
      const labelEl = el.querySelector<HTMLElement>("[data-os-label]")
      if (cta && labelEl) {
        cta.href = target.href
        if (target.external) {
          cta.rel = "noopener noreferrer"
        } else {
          cta.removeAttribute("rel")
        }
        labelEl.textContent = target.label

        el.querySelectorAll<HTMLElement>("[data-os-icon]").forEach((iconEl) => {
          iconEl.hidden = iconEl.dataset.osIcon !== target.icon
        })
      }
    }

    const factsEl = document.getElementById("cloak-hero-facts")
    if (factsEl && target.facts) {
      factsEl.textContent = target.facts
    }

    for (const badgeEl of badges) {
      const badgeOs = badgeEl.dataset.osBadge
      badgeEl.dataset.active = badgeOs === target.os ? "true" : "false"
      badgeEl.setAttribute("aria-pressed", badgeOs === selectedOs ? "true" : "false")
    }
  }

  applyView(selectedOs, true)

  const cleanups: Array<() => void> = []
  const listen = <T extends EventTarget>(
    target: T,
    type: string,
    handler: EventListenerOrEventListenerObject,
  ) => {
    target.addEventListener(type, handler)
    cleanups.push(() => target.removeEventListener(type, handler))
  }

  for (const badgeEl of badges) {
    const badgeOs = badgeEl.dataset.osBadge
    if (!isOsKey(badgeOs)) continue

    listen(badgeEl, "mouseenter", () => {
      applyView(badgeOs, false)
    })

    listen(badgeEl, "focus", () => {
      applyView(badgeOs, false)
    })

    listen(badgeEl, "click", (event) => {
      event.preventDefault()
      selectedOs = badgeOs
      el.dataset.osSelected = selectedOs
      applyView(selectedOs, true)
    })
  }

  if (platformsEl) {
    listen(platformsEl, "mouseleave", () => {
      applyView(selectedOs, false)
    })

    listen(platformsEl, "focusout", (event) => {
      const next = (event as FocusEvent).relatedTarget as Node | null
      if (!next || !platformsEl.contains(next)) {
        applyView(selectedOs, false)
      }
    })
  }

  const binding = {
    getSelected: () => selectedOs,
    cleanup: () => {
      for (const dispose of cleanups) dispose()
      boundOsDownloads.delete(el)
    },
  }

  boundOsDownloads.set(el, binding)
  return binding
}

/**
 * Matches the `/cloak` primary Download button, platform icon highlight,
 * and build facts line to the visitor's browser OS profile (with macOS SSR
 * fallback), and lets visitors hover or click any OS icon to preview or
 * select its build facts without navigating away.
 */
export const CloakOsDownload: Hook = {
  mounted(this: CloakOsDownloadHook) {
    const binding = mountOsDownload(this.el)
    this.selectedOs = binding.getSelected()
    this.cleanup = () => {
      this.selectedOs = binding.getSelected()
      binding.cleanup()
    }
  },
  updated(this: CloakOsDownloadHook) {
    this.cleanup?.()
    const binding = mountOsDownload(this.el, this.selectedOs)
    this.selectedOs = binding.getSelected()
    this.cleanup = () => {
      this.selectedOs = binding.getSelected()
      binding.cleanup()
    }
  },
  destroyed(this: CloakOsDownloadHook) {
    this.cleanup?.()
    this.cleanup = undefined
    this.selectedOs = undefined
  },
}

export function installCloakOsDownload() {
  const run = () => {
    const el = document.getElementById("cloak-hero-actions")
    if (el) mountOsDownload(el)
  }
  run()
  window.addEventListener("phx:page-loading-stop", run)
}

interface Chapter {
  id: string
  start: number
  finish: number
  still: string
  alt: string
  tab: HTMLButtonElement
  card: HTMLButtonElement | null
}

type CloakStageHook = Hook & {
  el: HTMLElement
  cleanup?: () => void
}

const boundStages = new WeakMap<HTMLElement, () => void>()

function mountStage(root: HTMLElement): () => void {
  const existing = boundStages.get(root)
  if (existing) return existing

  const video = root.querySelector<HTMLVideoElement>("[data-stage-video]")
  const still = root.querySelector<HTMLImageElement>("[data-stage-still]")
  const toggleBtn = root.querySelector<HTMLButtonElement>("[data-stage-toggle]")
  const pauseIcon = toggleBtn?.querySelector<SVGElement>("[data-icon-pause]") ?? null
  const playIcon = toggleBtn?.querySelector<SVGElement>("[data-icon-play]") ?? null
  const toggleLabel = toggleBtn?.querySelector<HTMLElement>("[data-toggle-label]") ?? null

  const tabs = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-stage-tab]"))
  const chapters: Chapter[] = tabs.map((tab) => {
    const id = tab.dataset.stageTab ?? "local"
    return {
      id,
      start: Number(tab.dataset.start ?? "0"),
      finish: Number(tab.dataset.finish ?? "6"),
      still: tab.dataset.still ?? "",
      alt: tab.dataset.alt ?? "",
      tab,
      card: root.querySelector<HTMLButtonElement>(`[data-stage-card="${id}"]`),
    }
  })

  if (!video || chapters.length === 0) return () => {}

  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
  let activeId = chapters[0].id
  let userPaused = reducedMotion

  const setToggleVisual = (paused: boolean) => {
    if (!toggleBtn) return
    toggleBtn.setAttribute("aria-pressed", String(paused))
    toggleBtn.setAttribute("aria-label", paused ? "Play app tour" : "Pause app tour")
    if (pauseIcon) pauseIcon.toggleAttribute("hidden", paused)
    if (playIcon) playIcon.toggleAttribute("hidden", !paused)
    if (toggleLabel) toggleLabel.textContent = paused ? "Play" : "Pause"
  }

  const showStillFor = (chapter: Chapter, visible: boolean) => {
    if (!still) return
    if (visible) {
      if (chapter.still && still.getAttribute("src") !== chapter.still) {
        still.setAttribute("src", chapter.still)
      }
      if (chapter.alt) still.alt = chapter.alt
      still.hidden = false
      video.hidden = true
    } else {
      still.hidden = true
      video.hidden = false
    }
  }

  const setActive = (id: string, progress = 0) => {
    activeId = id
    for (const ch of chapters) {
      const isCurrent = ch.id === id
      ch.tab.setAttribute("aria-selected", String(isCurrent))
      ch.tab.dataset.active = isCurrent ? "true" : "false"
      ch.tab.style.setProperty("--cloak-tab-progress", isCurrent ? `${Math.round(progress * 100)}%` : "0%")
      if (ch.card) {
        ch.card.dataset.active = isCurrent ? "true" : "false"
      }
    }
  }

  const syncFromVideo = () => {
    if (video.hidden) return
    const t = video.currentTime
    const current =
      chapters.find((ch) => t >= ch.start && t < ch.finish) ?? chapters[chapters.length - 1]
    const span = Math.max(0.1, current.finish - current.start)
    const pct = Math.min(1, Math.max(0, (t - current.start) / span))
    setActive(current.id, pct)
  }

  const jumpTo = (chapter: Chapter) => {
    setActive(chapter.id, userPaused ? 1 : 0)
    if (reducedMotion || userPaused) {
      video.pause()
      showStillFor(chapter, true)
      try {
        video.currentTime = chapter.start + 0.05
      } catch {
        // Video metadata may not be loaded yet; still image is already shown.
      }
      return
    }
    showStillFor(chapter, false)
    try {
      video.currentTime = chapter.start + 0.05
    } catch {
      // Ignore seek errors before metadata loads.
    }
    void video.play().catch(() => {
      showStillFor(chapter, true)
    })
  }

  const onToggle = () => {
    userPaused = !userPaused
    setToggleVisual(userPaused)
    const current = chapters.find((ch) => ch.id === activeId) ?? chapters[0]
    if (userPaused) {
      video.pause()
      if (reducedMotion) showStillFor(current, true)
    } else {
      showStillFor(current, false)
      try {
        if (video.currentTime < current.start || video.currentTime >= current.finish) {
          video.currentTime = current.start + 0.05
        }
      } catch {
        // Ignore seek errors before metadata loads.
      }
      void video.play().catch(() => {
        userPaused = true
        setToggleVisual(true)
        showStillFor(current, true)
      })
    }
  }

  const listeners: Array<() => void> = []
  for (const ch of chapters) {
    const handleSelect = () => jumpTo(ch)
    ch.tab.addEventListener("click", handleSelect)
    listeners.push(() => ch.tab.removeEventListener("click", handleSelect))
    if (ch.card) {
      ch.card.addEventListener("click", handleSelect)
      listeners.push(() => ch.card?.removeEventListener("click", handleSelect))
    }
  }

  if (toggleBtn) {
    toggleBtn.addEventListener("click", onToggle)
    listeners.push(() => toggleBtn.removeEventListener("click", onToggle))
  }

  video.addEventListener("timeupdate", syncFromVideo)
  listeners.push(() => video.removeEventListener("timeupdate", syncFromVideo))

  const onPlay = () => {
    if (!userPaused) setToggleVisual(false)
  }
  const onPause = () => {
    setToggleVisual(true)
  }
  video.addEventListener("play", onPlay)
  video.addEventListener("pause", onPause)
  listeners.push(() => {
    video.removeEventListener("play", onPlay)
    video.removeEventListener("pause", onPause)
  })

  if (reducedMotion) {
    video.pause()
    setToggleVisual(true)
    showStillFor(chapters[0], true)
    setActive(chapters[0].id, 1)
  } else {
    setToggleVisual(false)
    showStillFor(chapters[0], false)
    void video.play().catch(() => {
      userPaused = true
      setToggleVisual(true)
      showStillFor(chapters[0], true)
    })
  }

  const cleanup = () => {
    listeners.forEach((off) => off())
    video.pause()
    boundStages.delete(root)
  }
  boundStages.set(root, cleanup)
  return cleanup
}

/**
 * Synchronizes the `/cloak` real-app tour video with the interactive
 * Local / Cloud / Work chapter tabs, area cards, play/pause toggle,
 * and `prefers-reduced-motion` static still fallback.
 */
export const CloakStage: Hook = {
  mounted(this: CloakStageHook) {
    this.cleanup = mountStage(this.el)
  },

  destroyed(this: CloakStageHook) {
    this.cleanup?.()
  },
}

export function installCloakStage() {
  const run = () => {
    const el = document.getElementById("cloak-app-stage")
    if (el) mountStage(el)
  }
  run()
  window.addEventListener("phx:page-loading-stop", run)
}
