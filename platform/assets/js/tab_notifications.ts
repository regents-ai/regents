// Dynamic browser-tab unread notification prefix (`(1) Keyfleet · App`).
// Preserves the active product favicon and survives Phoenix LiveView
// `<.live_title>` patches via a guarded MutationObserver on `<title>`.

const BADGE_PREFIX = /^\(\d+\+?\)\s+/

export type TabBadgeApi = {
  setCount: (count: number) => void
  notify: (delta?: number, options?: {force?: boolean}) => void
  clear: () => void
  getCount: () => number
}

declare global {
  interface Window {
    RegentTabBadge?: TabBadgeApi
  }
}

function clampNonNegativeInt(value: unknown, fallback = 0): number {
  const num = typeof value === "number" ? value : Number(value)
  if (!Number.isFinite(num) || num <= 0) return fallback
  return Math.floor(num)
}

function stripBadgePrefix(title: string): string {
  return title.replace(BADGE_PREFIX, "")
}

function formatBadgePrefix(count: number): string {
  if (count <= 0) return ""
  return count > 99 ? "(99+) " : `(${count}) `
}

export function installTabNotifications(
  doc: Document = document,
  win: Window = window,
): () => void {
  let persistentCount = 0
  let transientCount = 0
  let baseTitle = stripBadgePrefix(doc.title)
  let applying = false

  const totalCount = (): number => persistentCount + transientCount

  const applyTitle = (): void => {
    const currentBase = stripBadgePrefix(doc.title)
    if (currentBase) baseTitle = currentBase
    const desired = `${formatBadgePrefix(totalCount())}${baseTitle}`
    if (doc.title === desired) return
    applying = true
    try {
      doc.title = desired
    } finally {
      applying = false
    }
  }

  const readDomUnread = (): void => {
    const nodes = doc.querySelectorAll<HTMLElement>("[data-tab-unread]")
    if (nodes.length === 0) return
    let maxUnread = 0
    nodes.forEach(node => {
      const value = clampNonNegativeInt(node.dataset.tabUnread, 0)
      if (value > maxUnread) maxUnread = value
    })
    if (maxUnread !== persistentCount) {
      persistentCount = maxUnread
      applyTitle()
    }
  }

  const setCount = (count: number): void => {
    persistentCount = clampNonNegativeInt(count, 0)
    if (persistentCount === 0) transientCount = 0
    applyTitle()
  }

  const notify = (delta = 1, options?: {force?: boolean}): void => {
    const step = clampNonNegativeInt(delta, 1)
    if (step <= 0) return
    if (options?.force || doc.hidden) {
      transientCount += step
      applyTitle()
    }
  }

  const clear = (): void => {
    persistentCount = 0
    transientCount = 0
    applyTitle()
  }

  const onTabUnreadEvent = (event: Event): void => {
    const detail = (event as CustomEvent<Record<string, unknown> | undefined>).detail
    if (!detail || typeof detail !== "object") return
    if ("count" in detail) {
      setCount(clampNonNegativeInt(detail.count, 0))
    } else if ("delta" in detail) {
      notify(clampNonNegativeInt(detail.delta, 1), {force: detail.force === true})
    }
  }

  const onTabNotifyEvent = (event: Event): void => {
    const detail = (event as CustomEvent<Record<string, unknown> | undefined>).detail
    const delta = detail && typeof detail === "object" ? clampNonNegativeInt(detail.delta, 1) : 1
    const force = Boolean(detail && typeof detail === "object" && detail.force === true)
    notify(delta, {force})
  }

  const onVisibilityOrFocus = (): void => {
    if (!doc.hidden && transientCount > 0) {
      transientCount = 0
      applyTitle()
    }
  }

  const titleObserver =
    typeof MutationObserver !== "undefined" && doc.head
      ? new MutationObserver(() => {
          if (applying) return
          const observedBase = stripBadgePrefix(doc.title)
          if (observedBase) baseTitle = observedBase
          if (totalCount() > 0) applyTitle()
        })
      : null

  if (titleObserver && doc.head) {
    titleObserver.observe(doc.head, {childList: true, characterData: true, subtree: true})
  }

  const domObserver =
    typeof MutationObserver !== "undefined" && doc.body
      ? new MutationObserver(() => {
          readDomUnread()
        })
      : null

  if (domObserver && doc.body) {
    domObserver.observe(doc.body, {
      attributes: true,
      attributeFilter: ["data-tab-unread"],
      childList: true,
      subtree: true,
    })
  }

  win.addEventListener("phx:tab_unread", onTabUnreadEvent)
  win.addEventListener("phx:tab_notify", onTabNotifyEvent)
  win.addEventListener("regent:tab-unread", onTabUnreadEvent)
  win.addEventListener("regent:tab-notify", onTabNotifyEvent)
  win.addEventListener("phx:page-loading-stop", readDomUnread)
  win.addEventListener("focus", onVisibilityOrFocus)
  doc.addEventListener("visibilitychange", onVisibilityOrFocus)

  win.RegentTabBadge = {
    setCount,
    notify,
    clear,
    getCount: totalCount,
  }

  readDomUnread()
  applyTitle()

  return () => {
    titleObserver?.disconnect()
    domObserver?.disconnect()
    win.removeEventListener("phx:tab_unread", onTabUnreadEvent)
    win.removeEventListener("phx:tab_notify", onTabNotifyEvent)
    win.removeEventListener("regent:tab-unread", onTabUnreadEvent)
    win.removeEventListener("regent:tab-notify", onTabNotifyEvent)
    win.removeEventListener("phx:page-loading-stop", readDomUnread)
    win.removeEventListener("focus", onVisibilityOrFocus)
    doc.removeEventListener("visibilitychange", onVisibilityOrFocus)
  }
}
