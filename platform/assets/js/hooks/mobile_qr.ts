import QRCode from "qrcode"

import {browserCsrfToken, csrfToken, signInOpensLater} from "../auth_lazy"
import type {Hook} from "../hook_composition"

type ChallengeResponse = {
  challenge?: {
    challengeId?: string
    expiresAt?: string
    status?: string
    deviceName?: string | null
  }
  claimToken?: string
  qrUrl?: string
  mode?: "web_sign_in" | "device_link"
  error?: {code?: string; message?: string; hint?: string}
}

type CompleteResponse = {
  ok?: boolean
  mode?: "web_sign_in" | "device_link"
  signedIn?: boolean
  linked?: boolean
  redirectTo?: string
  error?: {code?: string; message?: string; hint?: string}
}

type ActiveSession = {
  challengeId: string
  claimToken: string
  qrUrl: string
  expiresAtMs: number
  mode: "web_sign_in" | "device_link"
}

const SVG_NS = "http://www.w3.org/2000/svg"
const POLL_INTERVAL_MS = 2_000
const COUNTDOWN_INTERVAL_MS = 1_000
const boundRoots = new WeakMap<HTMLElement, {openAndStart: () => void; destroy: () => void}>()
let globalTriggerInstalled = false

function renderQrSvg(text: string): SVGSVGElement {
  const qr = QRCode.create(text, {errorCorrectionLevel: "M"})
  const count = qr.modules.size
  const quiet = 4
  const total = count + quiet * 2

  const svg = document.createElementNS(SVG_NS, "svg")
  svg.setAttribute("viewBox", `0 0 ${total} ${total}`)
  svg.setAttribute("role", "img")
  svg.setAttribute("aria-label", "Regents Mobile sign-in QR code")
  svg.setAttribute("shape-rendering", "crispEdges")
  svg.classList.add("mobile-qr__svg")

  const bg = document.createElementNS(SVG_NS, "rect")
  bg.setAttribute("width", String(total))
  bg.setAttribute("height", String(total))
  bg.classList.add("mobile-qr__svg-bg")
  svg.append(bg)

  const segments: string[] = []
  for (let row = 0; row < count; row += 1) {
    let col = 0
    while (col < count) {
      if (!qr.modules.get(row, col)) {
        col += 1
        continue
      }
      const start = col
      while (col < count && qr.modules.get(row, col)) {
        col += 1
      }
      const width = col - start
      segments.push(`M${start + quiet} ${row + quiet}h${width}v1h-${width}z`)
    }
  }

  const path = document.createElementNS(SVG_NS, "path")
  path.setAttribute("d", segments.join(""))
  path.classList.add("mobile-qr__svg-modules")
  svg.append(path)

  return svg
}

function formatRemaining(ms: number): string {
  const totalSeconds = Math.max(0, Math.floor(ms / 1000))
  if (totalSeconds <= 0) return "Expired"
  const mins = Math.floor(totalSeconds / 60)
  const secs = totalSeconds % 60
  return mins > 0
    ? `Expires in ${mins}m ${String(secs).padStart(2, "0")}s`
    : `Expires in ${secs}s`
}

async function postJsonWithCsrf<T>(url: string, payload: Record<string, unknown>, signal: AbortSignal): Promise<{ok: boolean; status: number; body: T}> {
  const attempt = async (token: string) =>
    fetch(url, {
      method: "POST",
      credentials: "same-origin",
      signal,
      headers: {
        "content-type": "application/json",
        accept: "application/json",
        "x-csrf-token": token,
      },
      body: JSON.stringify(payload),
    })

  let response = await attempt(browserCsrfToken())
  if (response.status === 403) {
    const freshToken = await csrfToken(fetch, signal)
    response = await attempt(freshToken)
  }

  let body = {} as T
  try {
    body = (await response.json()) as T
  } catch {
    // Fall back to empty body on unexpected non-JSON responses.
  }

  return {ok: response.ok, status: response.status, body}
}

function bindRoot(root: HTMLElement): {openAndStart: () => void; destroy: () => void} {
  const existing = boundRoots.get(root)
  if (existing) return existing

  const bodyEl = root.querySelector<HTMLElement>("[data-mobile-qr-body]")
  const plateEl = root.querySelector<HTMLElement>("[data-mobile-qr-plate]")
  const statusEl = root.querySelector<HTMLElement>("[data-mobile-qr-status]")
  const timerEl = root.querySelector<HTMLElement>("[data-mobile-qr-timer]")
  const generateBtn = root.querySelector<HTMLButtonElement>("[data-mobile-qr-generate]")
  const closeBtn = root.querySelector<HTMLButtonElement>("[data-mobile-qr-close]")
  const refreshBtn = root.querySelector<HTMLButtonElement>("[data-mobile-qr-refresh]")
  const copyBtn = root.querySelector<HTMLButtonElement>("[data-mobile-qr-copy]")
  const copyLabelEl = root.querySelector<HTMLElement>("[data-mobile-qr-copy-label]")

  const listeners = new AbortController()
  const signal = listeners.signal
  let requestAbort: AbortController | null = null
  let pollTimer: number | undefined
  let countdownTimer: number | undefined
  let copyResetTimer: number | undefined
  let session: ActiveSession | null = null
  let completing = false

  const clearTimers = () => {
    window.clearInterval(pollTimer)
    window.clearInterval(countdownTimer)
    pollTimer = undefined
    countdownTimer = undefined
  }

  const abortInflight = () => {
    requestAbort?.abort()
    requestAbort = null
  }

  const setState = (state: string, message: string) => {
    root.dataset.state = state
    if (statusEl) statusEl.textContent = message
  }

  const setPlatePlaceholder = (text: string) => {
    if (!plateEl) return
    const placeholder = document.createElement("div")
    placeholder.className = "mobile-qr__placeholder"
    placeholder.textContent = text
    plateEl.replaceChildren(placeholder)
  }

  const showPanel = () => {
    if (bodyEl) bodyEl.hidden = false
    if (generateBtn) generateBtn.hidden = true
    if (closeBtn) closeBtn.hidden = false
  }

  const hidePanel = () => {
    clearTimers()
    abortInflight()
    session = null
    completing = false
    root.dataset.state = "idle"
    if (bodyEl) bodyEl.hidden = true
    if (generateBtn) generateBtn.hidden = false
    if (closeBtn) closeBtn.hidden = true
    if (timerEl) timerEl.hidden = true
  }

  const completeApprovedSession = async (active: ActiveSession) => {
    if (completing) return
    completing = true
    clearTimers()
    setState(
      "completing",
      active.mode === "web_sign_in"
        ? "Approved on your phone — signing you in…"
        : "Approved on your phone — linking this browser…",
    )

    const ctrl = new AbortController()
    requestAbort = ctrl

    try {
      const {ok, body} = await postJsonWithCsrf<CompleteResponse>(
        "/auth/mobile-qr/complete",
        {challengeId: active.challengeId, claimToken: active.claimToken},
        ctrl.signal,
      )

      if (!ok || !body.ok) {
        completing = false
        setState("error", body.error?.message ?? "Could not finish mobile sign-in. Refresh the QR code and try again.")
        return
      }

      if (body.mode === "web_sign_in" && body.signedIn) {
        setState("approved", "Signed in via Regents Mobile. Loading your account…")
        window.location.assign(body.redirectTo || "/account")
        return
      }

      setState("approved", "Browser linked with your Regents Mobile app.")
      if (timerEl) timerEl.hidden = true
    } catch (error) {
      if (ctrl.signal.aborted) return
      completing = false
      setState("error", "Could not reach regents.sh to finish sign-in. Refresh the QR code and try again.")
      console.warn("Mobile QR completion failed", error)
    }
  }

  const pollStatus = async () => {
    const active = session
    if (!active || completing) return

    if (Date.now() >= active.expiresAtMs) {
      clearTimers()
      setState("expired", "This QR code expired. Refresh to generate a new one.")
      if (timerEl) {
        timerEl.textContent = "Expired"
        timerEl.hidden = false
      }
      return
    }

    try {
      const response = await fetch(`/auth/mobile-qr/challenges/${encodeURIComponent(active.challengeId)}`, {
        method: "GET",
        credentials: "same-origin",
        headers: {
          accept: "application/json",
          "x-mobile-qr-claim": active.claimToken,
        },
        signal: requestAbort?.signal,
      })

      if (!response.ok) {
        if (response.status === 404 || response.status === 410) {
          clearTimers()
          setState("expired", "This QR code expired. Refresh to generate a new one.")
        }
        return
      }

      const body = (await response.json()) as ChallengeResponse
      const status = body.challenge?.status
      if (status === "approved") {
        await completeApprovedSession(active)
      } else if (status === "denied") {
        clearTimers()
        setState("denied", "Sign-in request was denied on your phone. Generate a new QR code to try again.")
        if (timerEl) timerEl.hidden = true
      } else if (status === "expired") {
        clearTimers()
        setState("expired", "This QR code expired. Refresh to generate a new one.")
        if (timerEl) {
          timerEl.textContent = "Expired"
          timerEl.hidden = false
        }
      }
    } catch {
      // Transient network errors retry cleanly on the next poll tick.
    }
  }

  const startChallenge = async () => {
    showPanel()
    clearTimers()
    abortInflight()
    session = null
    completing = false

    if (signInOpensLater()) {
      setPlatePlaceholder("Sign-in opens later.")
      setState("error", "Sign-in is currently paused on this site.")
      if (timerEl) timerEl.hidden = true
      return
    }

    setPlatePlaceholder("Generating QR code…")
    setState("loading", "Creating a one-time sign-in challenge…")
    if (timerEl) timerEl.hidden = true

    const ctrl = new AbortController()
    requestAbort = ctrl

    try {
      const {ok, body} = await postJsonWithCsrf<ChallengeResponse>("/auth/mobile-qr/challenges", {}, ctrl.signal)
      if (!ok || !body.challenge?.challengeId || !body.claimToken || !body.qrUrl) {
        setPlatePlaceholder("QR unavailable")
        setState("error", body.error?.message ?? "Could not create a Mobile QR code right now.")
        return
      }

      const expiresAtMs = body.challenge.expiresAt
        ? Date.parse(body.challenge.expiresAt)
        : Date.now() + 5 * 60 * 1000

      session = {
        challengeId: body.challenge.challengeId,
        claimToken: body.claimToken,
        qrUrl: body.qrUrl,
        expiresAtMs: Number.isFinite(expiresAtMs) ? expiresAtMs : Date.now() + 5 * 60 * 1000,
        mode: body.mode === "device_link" ? "device_link" : "web_sign_in",
      }

      if (plateEl) {
        plateEl.replaceChildren(renderQrSvg(session.qrUrl))
      }

      setState(
        "pending",
        session.mode === "device_link"
          ? "Scan in Regents Mobile to confirm and link this browser."
          : "Scan in Regents Mobile and approve with Face ID or biometrics.",
      )

      if (timerEl) {
        timerEl.textContent = formatRemaining(session.expiresAtMs - Date.now())
        timerEl.hidden = false
      }

      countdownTimer = window.setInterval(() => {
        if (!session || !timerEl) return
        const remaining = session.expiresAtMs - Date.now()
        timerEl.textContent = formatRemaining(remaining)
        if (remaining <= 0) {
          clearTimers()
          setState("expired", "This QR code expired. Refresh to generate a new one.")
        }
      }, COUNTDOWN_INTERVAL_MS)

      pollTimer = window.setInterval(() => {
        void pollStatus()
      }, POLL_INTERVAL_MS)
    } catch (error) {
      if (ctrl.signal.aborted) return
      setPlatePlaceholder("QR unavailable")
      setState("error", "Could not create a Mobile QR code right now. Try refreshing.")
      console.warn("Mobile QR creation failed", error)
    }
  }

  const openAndStart = () => {
    const isAlreadyActive =
      bodyEl && !bodyEl.hidden && session && Date.now() < session.expiresAtMs && root.dataset.state === "pending"
    root.scrollIntoView({behavior: "smooth", block: "nearest"})
    if (!isAlreadyActive) {
      void startChallenge()
    }
  }

  generateBtn?.addEventListener("click", () => void startChallenge(), {signal})
  refreshBtn?.addEventListener("click", () => void startChallenge(), {signal})
  closeBtn?.addEventListener("click", hidePanel, {signal})

  copyBtn?.addEventListener("click", async () => {
    if (!session?.qrUrl || !navigator.clipboard) return
    try {
      await navigator.clipboard.writeText(session.qrUrl)
      if (copyLabelEl) copyLabelEl.textContent = "Copied"
      window.clearTimeout(copyResetTimer)
      copyResetTimer = window.setTimeout(() => {
        if (copyLabelEl) copyLabelEl.textContent = "Copy link"
      }, 2000)
    } catch {
      // Clipboard may be unavailable in restricted contexts.
    }
  }, {signal})

  const shouldAutoOpen = () => {
    const params = new URLSearchParams(window.location.search)
    return params.get("qr") === "1" || window.location.hash === "#mobile-qr"
  }

  if (shouldAutoOpen()) {
    void startChallenge()
  }

  const handle = {
    openAndStart,
    destroy: () => {
      clearTimers()
      window.clearTimeout(copyResetTimer)
      abortInflight()
      listeners.abort()
      boundRoots.delete(root)
    },
  }

  boundRoots.set(root, handle)
  return handle
}

export function installMobileQr(): void {
  const bindVisible = () => {
    document.querySelectorAll<HTMLElement>("[data-mobile-qr-root]").forEach(root => {
      bindRoot(root)
    })
  }

  if (!globalTriggerInstalled) {
    globalTriggerInstalled = true
    document.addEventListener("click", event => {
      if (!(event.target instanceof Element)) return
      const trigger = event.target.closest<HTMLElement>("[data-mobile-qr-open]")
      if (!trigger) return
      event.preventDefault()
      const root = document.querySelector<HTMLElement>("[data-mobile-qr-root]")
      if (!root) return
      bindRoot(root).openAndStart()
    })
  }

  bindVisible()
  window.addEventListener("phx:page-loading-stop", bindVisible)
}

export const MobileQrSignIn: Hook = {
  mounted(this: {el: HTMLElement}) {
    bindRoot(this.el)
  },
  destroyed(this: {el: HTMLElement}) {
    boundRoots.get(this.el)?.destroy()
  },
}
