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
}

function applyOsDownload(el: HTMLElement) {
  const raw = el.dataset.osTargets
  if (!raw) return
  let targets: Record<string, OsTarget>
  try {
    targets = JSON.parse(raw) as Record<string, OsTarget>
  } catch {
    return
  }

  const detected = detectBrowserOs()
  const target = targets[detected] ?? targets.mac
  if (!target) return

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

  const factsEl = document.getElementById("cloak-hero-facts")
  if (factsEl && target.facts) {
    factsEl.textContent = target.facts
  }

  document.querySelectorAll<HTMLElement>("[data-os-badge]").forEach((badgeEl) => {
    badgeEl.dataset.active = badgeEl.dataset.osBadge === target.os ? "true" : "false"
  })
}

/**
 * Matches the `/cloak` primary Download button, platform badge highlight,
 * and build facts line to the visitor's browser OS profile while keeping
 * macOS as the SSR fallback.
 */
export const CloakOsDownload: Hook = {
  mounted(this: CloakOsDownloadHook) {
    applyOsDownload(this.el)
  },
  updated(this: CloakOsDownloadHook) {
    applyOsDownload(this.el)
  },
}

export function installCloakOsDownload() {
  const run = () => {
    const el = document.getElementById("cloak-hero-actions")
    if (el) applyOsDownload(el)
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
