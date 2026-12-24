import type {Hook} from "../hook_composition"

type OsKey = "mac" | "windows" | "linux" | "desktop"

interface OsTarget {
  os: OsKey
  label: string
  href: string
  external: boolean
  icon: string | null
  facts: string
}

interface NavigatorWithUAData extends Navigator {
  userAgentData?: {
    platform?: string
  }
}

export function detectBrowserOs(): OsKey | null {
  const nav = navigator as NavigatorWithUAData
  const hint = (nav.userAgentData?.platform ?? "").toLowerCase()
  const ua = (navigator.userAgent ?? "").toLowerCase()
  const platform = (navigator.platform ?? "").toLowerCase()

  if (hint === "windows") return "windows"
  if (hint === "android" || hint === "ios" || hint === "ipados") return "desktop"
  if (hint === "linux" || hint === "chrome os" || hint === "chromeos") return "linux"

  // iPadOS 13+ reports Macintosh + touch points
  const isTouchMac =
    (platform === "macintel" || (!platform && ua.includes("macintosh"))) &&
    (navigator.maxTouchPoints ?? 0) > 1
  if (isTouchMac || ua.includes("iphone") || ua.includes("ipad") || ua.includes("ipod")) {
    return "desktop"
  }
  if (hint === "macos") return "mac"
  if (ua.includes("android")) return "desktop"
  if (ua.includes("windows") || platform.includes("win")) return "windows"
  if (ua.includes("linux") || ua.includes("x11") || ua.includes("cros") || platform.includes("linux")) {
    return "linux"
  }
  if (ua.includes("macintosh") || ua.includes("mac os") || platform.includes("mac")) return "mac"
  return null
}

type CloakOsDownloadHook = Hook & {
  el: HTMLElement
  selectedOs?: OsKey
  cleanup?: () => void
}

const boundOsDownloads = new WeakMap<HTMLElement, {cleanup: () => void; getSelected: () => OsKey}>()

function isOsKey(value: string | undefined): value is OsKey {
  return value === "mac" || value === "windows" || value === "linux" || value === "desktop"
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

  const serverFallback: OsKey = isOsKey(el.dataset.osInitial) ? el.dataset.osInitial : "mac"
  let selectedOs: OsKey =
    initialSelected ??
    (isOsKey(el.dataset.osSelected) ? el.dataset.osSelected : (detectBrowserOs() ?? serverFallback))
  if (!targets[selectedOs]) selectedOs = targets[serverFallback] ? serverFallback : "mac"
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

      // An iPad in desktop mode can look like a Mac to the server. Keep the menu in sync.
      const menuCta = document.querySelector<HTMLAnchorElement>("#marketing-cloak .sheet__top .btn--brand")
      if (menuCta) {
        menuCta.href = target.href
        menuCta.replaceChildren(target.label, ...menuCta.children)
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
    // The first LiveView render can replace the choice detected before it connected.
    const initial = boundOsDownloads.get(this.el)
    initial?.cleanup()
    const binding = mountOsDownload(this.el, initial?.getSelected())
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
  bar: HTMLElement | null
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
      bar: tab.querySelector<HTMLElement>(".cloak-showcase__tab-bar"),
      card: root.querySelector<HTMLButtonElement>(`[data-stage-card="${id}"]`),
    }
  })

  if (!video || chapters.length === 0) return () => {}

  const motionMedia = window.matchMedia("(prefers-reduced-motion: reduce)")
  let reducedMotion = motionMedia.matches
  let activeId = chapters[0].id
  let lastActiveId: string | null = null
  let userPaused = reducedMotion
  let inView = false
  let hasEnteredView = false
  let rafId: number | null = null

  const setStageState = (playing: boolean) => {
    root.dataset.stageStarted = hasEnteredView ? "true" : "false"
    root.dataset.stagePlaying = playing ? "true" : "false"
  }

  const stopRaf = () => {
    if (rafId !== null) {
      cancelAnimationFrame(rafId)
      rafId = null
    }
  }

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
    const chapterChanged = id !== lastActiveId
    activeId = id
    lastActiveId = id
    const clamped = Math.min(1, Math.max(0, progress))
    const scaleValue = `scaleX(${clamped.toFixed(4)})`
    for (const ch of chapters) {
      const isCurrent = ch.id === id
      if (chapterChanged) {
        ch.tab.setAttribute("aria-selected", String(isCurrent))
        ch.tab.tabIndex = isCurrent ? 0 : -1
        ch.tab.dataset.active = isCurrent ? "true" : "false"
        if (ch.card) {
          ch.card.dataset.active = isCurrent ? "true" : "false"
        }
        if (ch.bar) {
          ch.bar.style.transform = isCurrent ? scaleValue : "scaleX(0)"
        }
      } else if (isCurrent && ch.bar) {
        ch.bar.style.transform = scaleValue
      }
    }
  }

  const syncFromVideo = () => {
    if (video.hidden || !hasEnteredView) return
    const t = video.currentTime
    const current =
      chapters.find((ch) => t >= ch.start && t < ch.finish) ?? chapters[chapters.length - 1]
    const span = Math.max(0.1, current.finish - current.start)
    const pct = Math.min(1, Math.max(0, (t - current.start) / span))
    setActive(current.id, pct)
  }

  const startRaf = () => {
    if (rafId !== null || reducedMotion || video.paused || video.hidden || !inView) return
    const tick = () => {
      rafId = null
      if (video.paused || video.hidden || !inView || document.hidden) return
      syncFromVideo()
      rafId = requestAnimationFrame(tick)
    }
    rafId = requestAnimationFrame(tick)
  }

  const playActiveChapter = (resetToStart: boolean) => {
    if (reducedMotion || userPaused) return
    const targetChapter = resetToStart
      ? chapters[0]
      : (chapters.find((ch) => ch.id === activeId) ?? chapters[0])
    showStillFor(targetChapter, false)
    if (resetToStart) {
      try {
        video.currentTime = chapters[0].start
      } catch {
        // Metadata may not be loaded yet; loadedmetadata enforces start offset.
      }
      setActive(chapters[0].id, 0)
    }
    void video.play().catch(() => {
      userPaused = true
      setToggleVisual(true)
      setStageState(false)
      showStillFor(targetChapter, true)
    })
  }

  const jumpTo = (chapter: Chapter) => {
    hasEnteredView = true
    setActive(chapter.id, userPaused ? 1 : 0)
    if (reducedMotion || userPaused) {
      video.pause()
      stopRaf()
      setStageState(false)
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
    hasEnteredView = true
    userPaused = !userPaused
    setToggleVisual(userPaused)
    const current = chapters.find((ch) => ch.id === activeId) ?? chapters[0]
    if (userPaused) {
      video.pause()
      stopRaf()
      setStageState(false)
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
        setStageState(false)
        showStillFor(current, true)
      })
    }
  }

  const listeners: Array<() => void> = []
  chapters.forEach((ch, idx) => {
    const handleSelect = () => jumpTo(ch)
    const handleKeydown = (event: KeyboardEvent) => {
      let nextIdx: number | null = null
      if (event.key === "ArrowRight") nextIdx = (idx + 1) % chapters.length
      else if (event.key === "ArrowLeft") nextIdx = (idx - 1 + chapters.length) % chapters.length
      else if (event.key === "Home") nextIdx = 0
      else if (event.key === "End") nextIdx = chapters.length - 1
      if (nextIdx === null) return
      event.preventDefault()
      const target = chapters[nextIdx]
      if (!target) return
      jumpTo(target)
      target.tab.focus()
    }
    ch.tab.addEventListener("click", handleSelect)
    ch.tab.addEventListener("keydown", handleKeydown)
    listeners.push(() => {
      ch.tab.removeEventListener("click", handleSelect)
      ch.tab.removeEventListener("keydown", handleKeydown)
    })
    if (ch.card) {
      ch.card.addEventListener("click", handleSelect)
      listeners.push(() => ch.card?.removeEventListener("click", handleSelect))
    }
  })

  if (toggleBtn) {
    toggleBtn.addEventListener("click", onToggle)
    listeners.push(() => toggleBtn.removeEventListener("click", onToggle))
  }

  video.addEventListener("timeupdate", syncFromVideo)
  listeners.push(() => video.removeEventListener("timeupdate", syncFromVideo))

  const onLoadedMetadata = () => {
    if (!hasEnteredView && !reducedMotion) {
      video.pause()
      try {
        video.currentTime = chapters[0].start
      } catch {
        // Ignore seek errors before ready.
      }
      setActive(chapters[0].id, 0)
    }
  }
  video.addEventListener("loadedmetadata", onLoadedMetadata)
  listeners.push(() => video.removeEventListener("loadedmetadata", onLoadedMetadata))

  const onPlay = () => {
    if (!userPaused) setToggleVisual(false)
    setStageState(true)
    startRaf()
  }
  const onPause = () => {
    stopRaf()
    setStageState(false)
    if (userPaused) setToggleVisual(true)
  }
  video.addEventListener("play", onPlay)
  video.addEventListener("pause", onPause)
  listeners.push(() => {
    video.removeEventListener("play", onPlay)
    video.removeEventListener("pause", onPause)
  })

  const onVisibilityChange = () => {
    if (document.hidden) {
      if (!video.paused) {
        if (reducedMotion) {
          userPaused = true
          setToggleVisual(true)
        }
        video.pause()
      }
    } else if (!reducedMotion && inView && hasEnteredView && !userPaused) {
      playActiveChapter(false)
    }
  }
  document.addEventListener("visibilitychange", onVisibilityChange)
  listeners.push(() => document.removeEventListener("visibilitychange", onVisibilityChange))

  let observer: IntersectionObserver | null = null

  const attachObserver = () => {
    if (observer) return
    if (typeof IntersectionObserver !== "undefined") {
      observer = new IntersectionObserver(
        (entries) => {
          const entry = entries[entries.length - 1]
          if (!entry) return
          const rect = entry.boundingClientRect
          const entersView =
            entry.isIntersecting &&
            (entry.intersectionRatio >= 0.2 ||
              (rect.top < window.innerHeight * 0.82 && rect.bottom > 80))

          if (entersView) {
            const firstStart = !hasEnteredView
            inView = true
            if (firstStart) hasEnteredView = true
            if (!document.hidden && !userPaused && !reducedMotion) {
              playActiveChapter(firstStart)
            }
          } else if (!entry.isIntersecting) {
            inView = false
            if (!video.paused) {
              if (reducedMotion) {
                userPaused = true
                setToggleVisual(true)
              }
              video.pause()
            }
          }
        },
        {threshold: [0, 0.2, 0.4]},
      )
      observer.observe(root)
    } else {
      inView = true
      hasEnteredView = true
      if (!reducedMotion) {
        playActiveChapter(true)
      }
    }
  }

  const onMotionChange = (event: MediaQueryListEvent) => {
    reducedMotion = event.matches
    const current = chapters.find((ch) => ch.id === activeId) ?? chapters[0]
    if (reducedMotion) {
      userPaused = true
      video.pause()
      stopRaf()
      setToggleVisual(true)
      setStageState(false)
      showStillFor(current, true)
      setActive(current.id, 1)
    } else {
      attachObserver()
    }
  }
  motionMedia.addEventListener("change", onMotionChange)
  listeners.push(() => motionMedia.removeEventListener("change", onMotionChange))

  if (reducedMotion) {
    video.pause()
    setToggleVisual(true)
    showStillFor(chapters[0], true)
    setActive(chapters[0].id, 1)
    setStageState(false)
  } else {
    video.pause()
    try {
      video.currentTime = chapters[0].start
    } catch {
      // Metadata not yet loaded; loadedmetadata enforces start offset.
    }
    setToggleVisual(false)
    showStillFor(chapters[0], false)
    setActive(chapters[0].id, 0)
    setStageState(false)
  }
  attachObserver()

  const cleanup = () => {
    observer?.disconnect()
    observer = null
    stopRaf()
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
 * viewport visibility gating (starts only when scrolled into view),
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

type CloakIntegrationsHook = Hook & {
  el: HTMLElement
  cleanup?: () => void
}

const boundIntegrations = new WeakMap<HTMLElement, () => void>()

function mountIntegrations(root: HTMLElement): () => void {
  const existing = boundIntegrations.get(root)
  if (existing) return existing

  const groupBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-ig-group]"))
  const tagBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-ig-tag]"))
  const clearBtn = root.querySelector<HTMLButtonElement>("[data-ig-clear]")
  const resetEmptyBtn = root.querySelector<HTMLButtonElement>("[data-ig-reset]")
  const countEl = root.querySelector<HTMLElement>("[data-ig-count]")
  const emptyEl = root.querySelector<HTMLElement>("[data-ig-empty]")
  const gridEl = root.querySelector<HTMLElement>("[data-ig-grid]")
  const cards = Array.from(root.querySelectorAll<HTMLElement>("[data-ig-card]"))

  if (cards.length === 0) return () => {}

  let activeGroup = "all"
  const activeTags = new Set<string>()
  const totalCount = cards.length

  const applyFilter = () => {
    let shown = 0

    for (const btn of groupBtns) {
      const group = btn.dataset.igGroup ?? "all"
      const isActive = group === activeGroup
      btn.dataset.active = isActive ? "true" : "false"
      btn.setAttribute("aria-pressed", String(isActive))
    }

    for (const btn of tagBtns) {
      const tag = btn.dataset.igTag ?? ""
      const isActive = activeTags.has(tag)
      btn.dataset.active = isActive ? "true" : "false"
      btn.setAttribute("aria-pressed", String(isActive))
    }

    const hasTagFilter = activeTags.size > 0
    const isFiltered = activeGroup !== "all" || hasTagFilter

    if (clearBtn) clearBtn.hidden = !isFiltered

    for (const card of cards) {
      const cardGroup = card.dataset.igCardGroup ?? ""
      const cardTags = (card.dataset.igCardTags ?? "").split(",").filter(Boolean)
      const groupMatch = activeGroup === "all" || cardGroup.split(",").includes(activeGroup)
      const tagMatch =
        !hasTagFilter || Array.from(activeTags).every((tag) => cardTags.includes(tag))
      const visible = groupMatch && tagMatch
      card.hidden = !visible

      if (visible) {
        shown += 1
        card.querySelectorAll<HTMLElement>("[data-ig-pip]").forEach((pip) => {
          const pipTag = pip.dataset.igPip ?? ""
          pip.dataset.dim = hasTagFilter && !activeTags.has(pipTag) ? "true" : "false"
        })
      }
    }

    if (countEl) {
      countEl.textContent = isFiltered ? `${shown} of ${totalCount}` : String(totalCount)
    }
    if (emptyEl) emptyEl.hidden = shown > 0
    if (gridEl) gridEl.hidden = shown === 0
  }

  const cleanups: Array<() => void> = []
  const listen = (el: HTMLElement, handler: () => void) => {
    el.addEventListener("click", handler)
    cleanups.push(() => el.removeEventListener("click", handler))
  }

  for (const btn of groupBtns) {
    listen(btn, () => {
      activeGroup = btn.dataset.igGroup ?? "all"
      applyFilter()
    })
  }

  for (const btn of tagBtns) {
    listen(btn, () => {
      const tag = btn.dataset.igTag ?? ""
      if (!tag) return
      if (activeTags.has(tag)) activeTags.delete(tag)
      else activeTags.add(tag)
      applyFilter()
    })
  }

  const resetAll = () => {
    activeGroup = "all"
    activeTags.clear()
    applyFilter()
  }

  if (clearBtn) listen(clearBtn, resetAll)
  if (resetEmptyBtn) listen(resetEmptyBtn, resetAll)

  applyFilter()

  const cleanup = () => {
    cleanups.forEach((off) => off())
    boundIntegrations.delete(root)
  }
  boundIntegrations.set(root, cleanup)
  return cleanup
}

/**
 * Interactive category + privacy-property filter for the `/cloak`
 * all-integrations gallery (`#integrations`).
 */
export const CloakIntegrations: Hook = {
  mounted(this: CloakIntegrationsHook) {
    this.cleanup = mountIntegrations(this.el)
  },

  destroyed(this: CloakIntegrationsHook) {
    this.cleanup?.()
  },
}

export function installCloakIntegrations() {
  const run = () => {
    const roots = new Set<HTMLElement>()
    const primary =
      document.getElementById("integrations") ??
      document.getElementById("cloak-integrations")
    if (primary) roots.add(primary)
    document
      .querySelectorAll<HTMLElement>("[data-cloak-filter-root]")
      .forEach((el) => roots.add(el))
    roots.forEach((el) => mountIntegrations(el))
  }
  run()
  window.addEventListener("phx:page-loading-stop", run)
}

interface HubReleaseTarget {
  id: OsKey
  name: string
  short: string
  channel: string
  version: string
  tag: string
  min_os: string
  package_label: string
  signing: string
  primary_label: string
  primary_href: string
  primary_external: boolean
  icon: string
}

interface LinuxArchConfig {
  id: "x64" | "arm64"
  primary_label: string
  primary_href: string
  primary_size: string
}

type CloakDownloadHubHook = Hook & {
  el: HTMLElement
  selectedOs?: OsKey
  userSelectedOs?: OsKey
  selectedLinuxArch?: "x64" | "arm64"
  cleanup?: () => void
}

type DownloadHubState = {
  os: OsKey
  userSelectedOs?: OsKey
  linuxArch: "x64" | "arm64"
}

const boundDownloadHubs = new WeakMap<
  HTMLElement,
  {cleanup: () => void; getState: () => DownloadHubState}
>()

function mountDownloadHub(
  root: HTMLElement,
  initialUserOs?: OsKey,
  initialLinuxArch?: "x64" | "arm64",
): {cleanup: () => void; getState: () => DownloadHubState} {
  const existing = boundDownloadHubs.get(root)
  if (existing) return existing

  const raw = root.dataset.hubReleases
  if (!raw) {
    return {cleanup: () => {}, getState: () => ({os: "mac", linuxArch: "x64"})}
  }

  let releases: Record<string, HubReleaseTarget>
  try {
    releases = JSON.parse(raw) as Record<string, HubReleaseTarget>
  } catch {
    return {cleanup: () => {}, getState: () => ({os: "mac", linuxArch: "x64"})}
  }

  const serverFallback: OsKey = isOsKey(root.dataset.hubOs) ? root.dataset.hubOs : "mac"
  const storedUserOs = isOsKey(root.dataset.hubOsSelected)
    ? root.dataset.hubOsSelected
    : undefined
  let userSelectedOs: OsKey | undefined = initialUserOs ?? storedUserOs
  let selectedOs: OsKey = userSelectedOs ?? detectBrowserOs() ?? serverFallback
  if (!releases[selectedOs]) {
    selectedOs = releases[serverFallback] ? serverFallback : "mac"
    if (userSelectedOs && !releases[userSelectedOs]) userSelectedOs = undefined
  }

  let selectedLinuxArch: "x64" | "arm64" = initialLinuxArch ?? "x64"

  const ctaEl = root.querySelector<HTMLAnchorElement>("[data-hub-cta]")
  const ctaLabelEl = root.querySelector<HTMLElement>("[data-hub-cta-label]")
  const osBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-hub-os-btn]"))
  const metaOsEl = root.querySelector<HTMLElement>("[data-hub-meta-os]")
  const metaChannelEl = root.querySelector<HTMLElement>("[data-hub-meta-channel]")
  const metaVersionEl = root.querySelector<HTMLElement>("[data-hub-meta-version]")
  const metaReqsEl = root.querySelector<HTMLElement>("[data-hub-meta-reqs]")
  const metaPkgEl = root.querySelector<HTMLElement>("[data-hub-meta-pkg]")
  const metaSigningEl = root.querySelector<HTMLElement>("[data-hub-meta-signing]")
  const platformCards = Array.from(root.querySelectorAll<HTMLElement>("[data-platform-card]"))

  const applyOs = (os: OsKey, fromUser = false) => {
    const target = releases[os] ?? releases.mac
    if (!target) return
    selectedOs = target.id
    root.dataset.hubOs = selectedOs
    if (fromUser) {
      userSelectedOs = selectedOs
      root.dataset.hubOsSelected = selectedOs
    }

    if (ctaEl && ctaLabelEl) {
      ctaEl.href = target.primary_href
      if (target.primary_external) {
        ctaEl.rel = "noopener noreferrer"
      } else {
        ctaEl.removeAttribute("rel")
      }
      ctaLabelEl.textContent = target.primary_label
      ctaEl.querySelectorAll<HTMLElement>("[data-hub-cta-icon]").forEach((iconEl) => {
        iconEl.hidden = iconEl.dataset.hubCtaIcon !== target.icon
      })
    }

    if (metaOsEl) metaOsEl.textContent = target.name
    if (metaChannelEl) metaChannelEl.textContent = target.channel
    if (metaVersionEl) metaVersionEl.textContent = target.version
    if (metaReqsEl) metaReqsEl.textContent = target.min_os
    if (metaPkgEl) metaPkgEl.textContent = target.package_label
    if (metaSigningEl) metaSigningEl.textContent = target.signing

    for (const btn of osBtns) {
      const isCurrent = btn.dataset.hubOsBtn === selectedOs
      btn.setAttribute("aria-pressed", String(isCurrent))
      btn.dataset.active = isCurrent ? "true" : "false"
    }

    for (const card of platformCards) {
      card.dataset.recommended = card.dataset.platformCard === selectedOs ? "true" : "false"
    }
  }

  const linuxArchBtns = Array.from(root.querySelectorAll<HTMLButtonElement>("[data-linux-arch-btn]"))
  const linuxPrimaryBtn = root.querySelector<HTMLAnchorElement>("#cloak-hub-download-linux")
  const linuxPrimaryLabel = root.querySelector<HTMLElement>("[data-linux-primary-label]")
  const linuxPkgMeta = root.querySelector<HTMLElement>("[data-linux-pkg-meta]")
  const linuxLinkGroups = Array.from(root.querySelectorAll<HTMLElement>("[data-linux-links]"))
  const rawLinuxArches = root.dataset.linuxArches
  let linuxArches: Record<string, LinuxArchConfig> = {}
  if (rawLinuxArches) {
    try {
      linuxArches = JSON.parse(rawLinuxArches) as Record<string, LinuxArchConfig>
    } catch {
      linuxArches = {}
    }
  }

  const applyLinuxArch = (arch: "x64" | "arm64") => {
    const cfg = linuxArches[arch] ?? linuxArches.x64
    if (!cfg) return
    selectedLinuxArch = cfg.id

    if (linuxPrimaryBtn) {
      linuxPrimaryBtn.href = cfg.primary_href
    }
    if (linuxPrimaryLabel) {
      linuxPrimaryLabel.textContent = cfg.primary_label
    }
    if (linuxPkgMeta) {
      linuxPkgMeta.textContent = `${cfg.primary_size} .deb (${cfg.id === "arm64" ? "ARM64" : "x64"})`
    }

    for (const btn of linuxArchBtns) {
      const isCurrent = btn.dataset.linuxArchBtn === selectedLinuxArch
      btn.setAttribute("aria-pressed", String(isCurrent))
      btn.dataset.active = isCurrent ? "true" : "false"
    }

    for (const group of linuxLinkGroups) {
      group.hidden = group.dataset.linuxLinks !== selectedLinuxArch
    }
  }

  const cleanups: Array<() => void> = []
  const listen = (el: HTMLElement, handler: () => void) => {
    el.addEventListener("click", handler)
    cleanups.push(() => el.removeEventListener("click", handler))
  }

  for (const btn of osBtns) {
    const os = btn.dataset.hubOsBtn
    if (!isOsKey(os)) continue
    listen(btn, () => applyOs(os, true))
  }

  for (const btn of linuxArchBtns) {
    const arch = btn.dataset.linuxArchBtn
    if (arch !== "x64" && arch !== "arm64") continue
    listen(btn, () => applyLinuxArch(arch))
  }

  applyOs(selectedOs, userSelectedOs !== undefined)
  applyLinuxArch(selectedLinuxArch)

  const binding = {
    getState: () => ({os: selectedOs, userSelectedOs, linuxArch: selectedLinuxArch}),
    cleanup: () => {
      cleanups.forEach((off) => off())
      boundDownloadHubs.delete(root)
    },
  }
  boundDownloadHubs.set(root, binding)
  return binding
}

/**
 * Progressive OS detection, hero release preview switcher, and explicit
 * Linux x64 / ARM64 architecture toggle for `/cloak/download`.
 */
export const CloakDownloadHub: Hook = {
  mounted(this: CloakDownloadHubHook) {
    const binding = mountDownloadHub(this.el)
    const state = binding.getState()
    this.selectedOs = state.os
    this.userSelectedOs = state.userSelectedOs
    this.selectedLinuxArch = state.linuxArch
    this.cleanup = () => {
      const next = binding.getState()
      this.selectedOs = next.os
      this.userSelectedOs = next.userSelectedOs
      this.selectedLinuxArch = next.linuxArch
      binding.cleanup()
    }
  },
  updated(this: CloakDownloadHubHook) {
    this.cleanup?.()
    const binding = mountDownloadHub(this.el, this.userSelectedOs, this.selectedLinuxArch)
    const state = binding.getState()
    this.selectedOs = state.os
    this.userSelectedOs = state.userSelectedOs
    this.selectedLinuxArch = state.linuxArch
    this.cleanup = () => {
      const next = binding.getState()
      this.selectedOs = next.os
      this.userSelectedOs = next.userSelectedOs
      this.selectedLinuxArch = next.linuxArch
      binding.cleanup()
    }
  },
  destroyed(this: CloakDownloadHubHook) {
    this.cleanup?.()
    this.cleanup = undefined
    this.selectedOs = undefined
    this.userSelectedOs = undefined
    this.selectedLinuxArch = undefined
  },
}

export function installCloakDownloadHub() {
  const run = () => {
    const el = document.getElementById("cloak-download-hub")
    if (el) mountDownloadHub(el)
  }
  run()
  window.addEventListener("phx:page-loading-stop", run)
}
