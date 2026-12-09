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
  }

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
  return {cleanup: () => listeners.abort(), sync}
}
