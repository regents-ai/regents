export type CookieConsentDecision = "accepted" | "rejected"

export const COOKIE_CONSENT_COOKIE = "regent_cookie_consent"
export const COOKIE_CONSENT_EVENT = "regent:cookie-consent-changed"
const COOKIE_MAX_AGE = 60 * 60 * 24 * 365

function readCookie(name: string): string | undefined {
  if (typeof document === "undefined") return undefined
  const prefix = `${name}=`
  return document.cookie
    .split("; ")
    .find(entry => entry.startsWith(prefix))
    ?.slice(prefix.length)
}

function cookieSecuritySuffix(): string {
  return typeof window !== "undefined" && window.location.protocol === "https:" ? "; Secure" : ""
}

export function writeCookie(name: string, value: string, maxAge = COOKIE_MAX_AGE): void {
  if (typeof document === "undefined") return
  document.cookie = `${name}=${value}; Path=/; Max-Age=${maxAge}; SameSite=Lax${cookieSecuritySuffix()}`
}

export function clearCookie(name: string): void {
  if (typeof document === "undefined") return
  document.cookie = `${name}=; Path=/; Max-Age=0; SameSite=Lax${cookieSecuritySuffix()}`
}

/** Current saved cookie consent choice, or null if the visitor has not decided yet. */
export function readCookieConsent(): CookieConsentDecision | null {
  const value = readCookie(COOKIE_CONSENT_COOKIE)
  if (value === "accepted" || value === "rejected") return value
  return null
}

/** Optional UI preference cookies (sidebar, theme) are allowed unless explicitly rejected. */
export function optionalCookiesAllowed(): boolean {
  return readCookieConsent() !== "rejected"
}

export function writeOptionalCookie(name: string, value: string): boolean {
  if (!optionalCookiesAllowed()) return false
  writeCookie(name, value)
  return true
}

function clearOptionalClientStorage(): void {
  clearCookie("regent_sidebar")
  clearCookie("regent_theme")
  try {
    window.localStorage.removeItem("regents:sidebar-collapsed")
    window.localStorage.removeItem("regent_theme")
  } catch {
    // Storage may be unavailable in restricted contexts.
  }
}

function notifyServer(decision: CookieConsentDecision): void {
  const csrf = document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content ?? ""
  if (!csrf) return

  fetch("/cookie-consent", {
    method: "POST",
    keepalive: true,
    credentials: "same-origin",
    headers: {"content-type": "application/json", "x-csrf-token": csrf},
    body: JSON.stringify({decision}),
  }).catch(() => undefined)
}

export function applyCookieConsent(decision: CookieConsentDecision): void {
  writeCookie(COOKIE_CONSENT_COOKIE, decision)
  if (decision === "rejected") {
    clearOptionalClientStorage()
  }

  const modal = document.querySelector<HTMLElement>("[data-cookie-consent-modal]")
  if (modal) {
    modal.dataset.cookieConsentState = decision
    modal.hidden = true
  }

  notifyServer(decision)
  window.dispatchEvent(new CustomEvent(COOKIE_CONSENT_EVENT, {detail: {decision}}))
}

export function openCookieConsentModal(): void {
  const modal = document.querySelector<HTMLElement>("[data-cookie-consent-modal]")
  if (!modal) return
  modal.hidden = false
  modal.querySelector<HTMLButtonElement>("[data-cookie-consent-action='accepted']")?.focus()
}

export function installCookieConsent(): void {
  const syncVisibility = () => {
    const modal = document.querySelector<HTMLElement>("[data-cookie-consent-modal]")
    if (!modal) return
    const saved = readCookieConsent()
    if (saved) {
      modal.dataset.cookieConsentState = saved
      modal.hidden = true
    }
  }

  document.addEventListener("click", event => {
    if (!(event.target instanceof Element)) return

    const actionButton = event.target.closest<HTMLElement>("[data-cookie-consent-action]")
    if (actionButton) {
      const decision = actionButton.dataset.cookieConsentAction
      if (decision === "accepted" || decision === "rejected") {
        event.preventDefault()
        applyCookieConsent(decision)
      }
      return
    }

    const openTrigger = event.target.closest<HTMLElement>("[data-cookie-consent-open]")
    if (openTrigger) {
      event.preventDefault()
      openCookieConsentModal()
    }
  })

  syncVisibility()
  window.addEventListener("phx:page-loading-stop", syncVisibility)
  window.addEventListener("pageshow", syncVisibility)
}
