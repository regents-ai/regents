import {
  COOKIE_CONSENT_EVENT,
  clearCookie,
  optionalCookiesAllowed,
  writeOptionalCookie,
  type CookieConsentDecision,
} from "./cookie_consent"

const SIDEBAR_COOKIE = "regent_sidebar"
const legacyStorageKey = "regents:sidebar-collapsed"
const phoneQuery = "(max-width: 47.99rem)"

function readSidebarCookie(): "collapsed" | "expanded" | undefined {
  if (typeof document === "undefined") return undefined
  const prefix = `${SIDEBAR_COOKIE}=`
  const value = document.cookie
    .split("; ")
    .find(entry => entry.startsWith(prefix))
    ?.slice(prefix.length)
  if (value === "collapsed" || value === "expanded") return value
  return undefined
}

function clearLegacySidebarStorage(): void {
  try {
    window.localStorage.removeItem(legacyStorageKey)
  } catch {
    // Storage may be unavailable in restricted contexts.
  }
}

export function installAppSidebar() {
  let current: HTMLElement | null = null
  let mounted: {cleanup: () => void; sync: () => void} | undefined

  const mount = () => {
    const bar = document.getElementById("workspace-bar")
    document.body.classList.toggle("workspace-page", Boolean(bar))
    if (!bar) document.body.classList.remove("workspace-collapsed")
    if (bar === current) {
      // LiveView patches can keep the same element while resetting attributes;
      // always re-apply the synchronized state.
      mounted?.sync()
      return
    }
    mounted?.cleanup()
    current = bar
    mounted = bar ? mountSidebar(bar) : undefined
  }

  mount()
  window.addEventListener("phx:page-loading-stop", mount)
  window.addEventListener("pageshow", mount)
}

function mountSidebar(bar: HTMLElement): {cleanup: () => void; sync: () => void} | undefined {
  const toggle = bar.querySelector<HTMLButtonElement>("[data-workspace-toggle]")
  const nav = bar.querySelector<HTMLElement>(".workspace-sidebar")
  if (!toggle || !nav) return

  clearLegacySidebarStorage()

  const phone = window.matchMedia(phoneQuery)
  const listeners = new AbortController()
  const options = {signal: listeners.signal}
  // Default to expanded unless the visitor explicitly saved "collapsed" in a cookie
  // and optional cookies are allowed.
  let collapsed = optionalCookiesAllowed() && readSidebarCookie() === "collapsed"
  let mobileOpen = false
  let userToggled = false

  let activeFlyout: HTMLElement | null = null
  let activeFlyoutSource: "hover" | "click" | null = null
  let closeTimer: number | undefined

  const clearCloseTimer = () => {
    if (closeTimer !== undefined) {
      window.clearTimeout(closeTimer)
      closeTimer = undefined
    }
  }

  const isRtl = () => getComputedStyle(document.documentElement).direction === "rtl"

  const positionFlyout = (item: HTMLElement) => {
    const panel = item.querySelector<HTMLElement>("[data-flyout-panel]")
    if (!panel || phone.matches) return
    const itemRect = item.getBoundingClientRect()
    const navRect = nav.getBoundingClientRect()
    const viewportWidth = window.innerWidth || document.documentElement.clientWidth
    const viewportHeight = window.innerHeight || document.documentElement.clientHeight
    const rtl = isRtl()
    const inlineStart = rtl
      ? Math.max(4, Math.round(viewportWidth - navRect.left + 4))
      : Math.max(4, Math.round(navRect.right + 4))

    panel.style.setProperty("--flyout-inline-start", `${inlineStart}px`)
    panel.style.setProperty("--flyout-top", `${Math.max(8, Math.round(itemRect.top - 6))}px`)

    // Clamp bottom edge and opposite inline edge inside viewport once laid out.
    const panelRect = panel.getBoundingClientRect()
    if (panelRect.width > 0) {
      const maxInlineStart = Math.max(8, Math.round(viewportWidth - panelRect.width - 8))
      if (inlineStart > maxInlineStart) {
        panel.style.setProperty("--flyout-inline-start", `${maxInlineStart}px`)
      }
    }
    if (panelRect.height > 0 && panelRect.bottom > viewportHeight - 8) {
      const clampedTop = Math.max(8, Math.round(viewportHeight - panelRect.height - 8))
      panel.style.setProperty("--flyout-top", `${clampedTop}px`)
    }
  }

  const closeFlyout = (item?: HTMLElement | null) => {
    const target = item ?? activeFlyout
    if (!target) return
    target.dataset.flyoutOpen = "false"
    target.querySelector<HTMLButtonElement>("[data-flyout-toggle]")?.setAttribute("aria-expanded", "false")
    if (target === activeFlyout) {
      activeFlyout = null
      activeFlyoutSource = null
    }
  }

  const openFlyout = (item: HTMLElement, source: "hover" | "click" = "hover") => {
    if (!phone.matches && collapsed) return
    clearCloseTimer()
    if (activeFlyout && activeFlyout !== item) closeFlyout(activeFlyout)
    item.dataset.flyoutOpen = "true"
    item.querySelector<HTMLButtonElement>("[data-flyout-toggle]")?.setAttribute("aria-expanded", "true")
    activeFlyout = item
    activeFlyoutSource = source
    positionFlyout(item)
  }

  const scheduleCloseFlyout = (item: HTMLElement) => {
    clearCloseTimer()
    closeTimer = window.setTimeout(() => {
      if (activeFlyout === item) closeFlyout(item)
    }, 120)
  }

  const syncMobileActiveFlyouts = () => {
    nav.querySelectorAll<HTMLElement>("[data-flyout-item]").forEach((item) => {
      if (phone.matches) {
        const shouldOpen = item.hasAttribute("data-flyout-active")
        item.dataset.flyoutOpen = String(shouldOpen)
        item.querySelector<HTMLButtonElement>("[data-flyout-toggle]")?.setAttribute("aria-expanded", String(shouldOpen))
      } else {
        item.dataset.flyoutOpen = "false"
        item.querySelector<HTMLButtonElement>("[data-flyout-toggle]")?.setAttribute("aria-expanded", "false")
      }
    })
    activeFlyout = null
  }

  const finePointer = () => window.matchMedia("(hover: hover) and (pointer: fine)").matches

  const flyoutItemFor = (node: EventTarget | null): HTMLElement | null =>
    node instanceof Element ? node.closest<HTMLElement>("[data-flyout-item]") : null

  nav.addEventListener("pointerover", (event) => {
    if (phone.matches || collapsed || !finePointer()) return
    const item = flyoutItemFor(event.target)
    if (item) {
      openFlyout(item)
    } else if (activeFlyout) {
      scheduleCloseFlyout(activeFlyout)
    }
  }, options)

  nav.addEventListener("pointerout", (event) => {
    if (phone.matches || !finePointer()) return
    const fromItem = flyoutItemFor(event.target)
    if (!fromItem) return
    const toItem = flyoutItemFor(event.relatedTarget)
    if (toItem !== fromItem) {
      scheduleCloseFlyout(fromItem)
    }
  }, options)

  nav.addEventListener("click", (event) => {
    if (!(event.target instanceof Element)) return
    const toggleBtn = event.target.closest<HTMLButtonElement>("[data-flyout-toggle]")
    if (!toggleBtn) return
    const item = flyoutItemFor(toggleBtn)
    if (!item) return

    event.preventDefault()
    event.stopPropagation()
    const isOpen = item.dataset.flyoutOpen === "true"
    if (phone.matches) {
      item.dataset.flyoutOpen = String(!isOpen)
      toggleBtn.setAttribute("aria-expanded", String(!isOpen))
    } else if (isOpen && activeFlyoutSource === "click") {
      closeFlyout(item)
    } else {
      openFlyout(item, "click")
      item.querySelector<HTMLAnchorElement>("[data-flyout-panel] a")?.focus()
    }
  }, options)

  nav.addEventListener("keydown", (event) => {
    if (phone.matches || collapsed) return
    const item = flyoutItemFor(event.target)
    if (!item) return
    const parentLink = item.querySelector<HTMLAnchorElement>(".workspace-nav-link")

    const rtl = isRtl()
    const openKey = rtl ? "ArrowLeft" : "ArrowRight"
    const closeKey = rtl ? "ArrowRight" : "ArrowLeft"

    if (event.key === openKey && event.target === parentLink) {
      event.preventDefault()
      openFlyout(item)
      item.querySelector<HTMLAnchorElement>("[data-flyout-panel] a")?.focus()
    } else if ((event.key === "Escape" || event.key === closeKey) && item.dataset.flyoutOpen === "true") {
      event.preventDefault()
      closeFlyout(item)
      parentLink?.focus()
    }
  }, options)

  nav.addEventListener("focusout", (event) => {
    if (phone.matches) return
    const item = flyoutItemFor(event.target)
    if (!item || item.dataset.flyoutOpen !== "true") return
    const next = event.relatedTarget
    if (!(next instanceof Node) || !item.contains(next)) {
      closeFlyout(item)
    }
  }, options)

  nav.addEventListener("scroll", () => {
    if (!phone.matches && activeFlyout) positionFlyout(activeFlyout)
  }, {...options, passive: true})

  window.addEventListener("resize", () => {
    if (!phone.matches && activeFlyout) positionFlyout(activeFlyout)
  }, {...options, passive: true})

  document.addEventListener("pointerdown", (event) => {
    if (!phone.matches && activeFlyout && event.target instanceof Node && !activeFlyout.contains(event.target)) {
      closeFlyout()
    }
  }, options)

  const sync = () => {
    const expanded = phone.matches ? mobileOpen : !collapsed
    const label = phone.matches
      ? (expanded ? "Close products" : "Open products")
      : (expanded ? "Collapse sidebar" : "Expand sidebar")

    bar.dataset.collapsed = String(collapsed)
    bar.dataset.mobileOpen = String(mobileOpen)
    document.body.classList.toggle("workspace-collapsed", !phone.matches && collapsed)
    toggle.setAttribute("aria-expanded", String(expanded))
    toggle.setAttribute("aria-label", label)
    if (!phone.matches && collapsed) closeFlyout()
    if (phone.matches) syncMobileActiveFlyouts()
  }

  syncMobileActiveFlyouts()

  const persist = () => {
    writeOptionalCookie(SIDEBAR_COOKIE, collapsed ? "collapsed" : "expanded")
  }

  const setCollapsed = (value: boolean) => {
    collapsed = value
    userToggled = true
    persist()
    sync()
  }

  const closeMobile = () => {
    mobileOpen = false
    sync()
    toggle.focus()
  }

  toggle.addEventListener("click", () => {
    if (!phone.matches) {
      setCollapsed(!collapsed)
    } else if (mobileOpen) {
      closeMobile()
    } else {
      mobileOpen = true
      sync()
      nav.querySelector<HTMLElement>("summary")?.focus()
    }
  }, options)

  nav.addEventListener("click", (event) => {
    if (phone.matches || !collapsed || !(event.target instanceof Element)) return
    const summary = event.target.closest("summary")
    if (!(summary?.parentElement instanceof HTMLDetailsElement)) return

    event.preventDefault()
    summary.parentElement.open = true
    setCollapsed(false)
  }, options)

  bar.querySelector("[data-workspace-scrim]")?.addEventListener("click", closeMobile, options)
  bar.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && mobileOpen) {
      event.preventDefault()
      closeMobile()
    }
  }, options)
  document.addEventListener("focusin", (event) => {
    if (mobileOpen && event.target instanceof Node && !bar.contains(event.target)) {
      mobileOpen = false
      sync()
    }
  }, options)
  phone.addEventListener("change", () => {
    mobileOpen = false
    syncMobileActiveFlyouts()
    sync()
  }, options)
  window.addEventListener(COOKIE_CONSENT_EVENT, (event) => {
    const decision = (event as CustomEvent<{decision?: CookieConsentDecision}>).detail?.decision
    if (decision === "rejected") {
      clearCookie(SIDEBAR_COOKIE)
    } else if (decision === "accepted" && userToggled) {
      persist()
    }
  }, options)

  sync()
  return {
    cleanup: () => {
      clearCloseTimer()
      listeners.abort()
    },
    sync,
  }
}
