// Techtree animated share card modal controller (`RegentsWeb.Techtree.Components.ShareDialog`).
// Works immediately on first paint (via document-level event delegation) and survives
// LiveView patches without losing already-rendered MP4/GIF blobs.

type MediaState = {
  state: "waiting" | "ready" | "failed"
  statusText: string
  errorText: string
  file: File | null
  watchers: Set<() => void>
}

type DialogSession = {
  root: HTMLElement
  onMediaUpdate: () => void
  subscriptions: Set<MediaState>
  autoplayedSrc: string | null
  userPaused: boolean
  suppressPause: boolean
  boundVideo: HTMLVideoElement | null
  onVideoPause: () => void
  onVideoPlay: () => void
  boundDialog: HTMLDialogElement | null
  onDialogClose: () => void
  onDialogCancel: (event: Event) => void
}

const mediaCache = new Map<string, MediaState>()
const dialogSessions = new WeakMap<HTMLElement, DialogSession>()
const copyDefaultLabels = new WeakMap<HTMLElement, string>()
const copyResetTimers = new WeakMap<HTMLElement, ReturnType<typeof setTimeout>>()

const isTouchPhone = () =>
  typeof window !== "undefined" &&
  typeof window.matchMedia === "function" &&
  window.matchMedia("(pointer: coarse)").matches

const genericError = "Your animated card couldn't be rendered just now. Try again in a moment."
const COPY_SUCCESS_LABEL = "Copied!"
const COPY_MANUAL_LABEL = "Select & press ⌘C / Ctrl+C"
const COPY_FAILED_LABEL = "Copy failed — press ⌘C / Ctrl+C"

export function getShareMediaWatcherCount(url: string): number {
  return mediaCache.get(url)?.watchers.size ?? 0
}

const fetchAsyncMedia = (url: string, filename: string, mime: string): MediaState => {
  const existing = mediaCache.get(url)
  if (existing && existing.state !== "failed") return existing

  const entry: MediaState = {
    state: "waiting",
    statusText: "Rendering your animated card…",
    errorText: "",
    file: null,
    watchers: new Set(),
  }
  mediaCache.set(url, entry)

  const notify = () => {
    for (const fn of Array.from(entry.watchers)) fn()
  }
  const deadline = Date.now() + 3 * 60 * 1000
  const asyncUrl = url + (url.includes("?") ? "&async=1" : "?async=1")

  const poll = (): Promise<Blob> =>
    fetch(asyncUrl, {credentials: "same-origin"}).then(async (res) => {
      if (res.status === 200) return res.blob()
      if (res.status === 202 && Date.now() < deadline) {
        const body = await res.json().catch(() => ({ahead: 0}))
        const ahead = typeof body.ahead === "number" ? body.ahead : 0
        entry.statusText =
          ahead > 0
            ? `${ahead} ${ahead === 1 ? "card" : "cards"} ahead of yours…`
            : "Rendering your animated card…"
        notify()
        await new Promise((r) => setTimeout(r, 1500))
        return poll()
      }
      const errBody = await res.json().catch(() => ({}))
      throw new Error(errBody.message || genericError)
    })

  poll()
    .then((blob) => {
      entry.file = new File([blob], filename, {type: mime})
      entry.state = "ready"
      entry.statusText = ""
      entry.errorText = ""
    })
    .catch((err) => {
      entry.state = "failed"
      entry.statusText = ""
      entry.errorText = err instanceof Error ? err.message : genericError
    })
    .finally(notify)

  return entry
}

const saveOrShareFile = (file: File, messageText: string) => {
  if (isTouchPhone() && navigator.canShare && navigator.canShare({files: [file]})) {
    navigator.share({files: [file], text: messageText}).catch(() => {})
    return
  }
  const url = URL.createObjectURL(file)
  const link = document.createElement("a")
  link.href = url
  link.download = file.name
  document.body.appendChild(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1500)
}

const unsubscribeSession = (session: DialogSession) => {
  for (const entry of session.subscriptions) {
    entry.watchers.delete(session.onMediaUpdate)
  }
  session.subscriptions.clear()
}

const pausePreviewVideo = (session: DialogSession, video: HTMLVideoElement | null) => {
  if (!video || typeof video.pause !== "function") return
  session.suppressPause = true
  try {
    video.pause()
  } finally {
    session.suppressPause = false
  }
}

const detachVideoListeners = (session: DialogSession) => {
  if (!session.boundVideo) return
  session.boundVideo.removeEventListener("pause", session.onVideoPause)
  session.boundVideo.removeEventListener("play", session.onVideoPlay)
  session.boundVideo = null
}

const detachDialogListeners = (session: DialogSession) => {
  if (!session.boundDialog) return
  session.boundDialog.removeEventListener("close", session.onDialogClose)
  session.boundDialog.removeEventListener("cancel", session.onDialogCancel)
  session.boundDialog = null
}

export const teardownShareDialog = (root: HTMLElement, detachListeners = false) => {
  const session = dialogSessions.get(root)
  if (!session) return
  unsubscribeSession(session)
  const video =
    session.boundVideo ?? root.querySelector<HTMLVideoElement>("[data-tt-share-preview-video]")
  pausePreviewVideo(session, video)
  session.autoplayedSrc = null
  session.userPaused = false
  if (detachListeners) {
    detachVideoListeners(session)
    detachDialogListeners(session)
    dialogSessions.delete(root)
  }
}

const getSession = (root: HTMLElement): DialogSession => {
  const existing = dialogSessions.get(root)
  if (existing) return existing

  const session: DialogSession = {
    root,
    onMediaUpdate: () => {
      if (root.isConnected === false) {
        teardownShareDialog(root, true)
        return
      }
      const dialog = root.querySelector<HTMLDialogElement>("dialog")
      if (dialog && !dialog.open) {
        teardownShareDialog(root)
        return
      }
      syncDialog(root)
    },
    subscriptions: new Set(),
    autoplayedSrc: null,
    userPaused: false,
    suppressPause: false,
    boundVideo: null,
    onVideoPause: () => {
      if (session.suppressPause) return
      const dialog = root.querySelector<HTMLDialogElement>("dialog")
      if (!dialog?.open) return
      if (session.boundVideo?.ended) return
      session.userPaused = true
    },
    onVideoPlay: () => {
      session.userPaused = false
    },
    boundDialog: null,
    onDialogClose: () => {
      teardownShareDialog(root)
    },
    onDialogCancel: (event: Event) => {
      if (!event.defaultPrevented) {
        teardownShareDialog(root)
      }
    },
  }

  dialogSessions.set(root, session)
  return session
}

const bindDialog = (session: DialogSession, dialog: HTMLDialogElement | null) => {
  if (session.boundDialog === dialog) return
  detachDialogListeners(session)
  if (!dialog) return
  dialog.addEventListener("close", session.onDialogClose)
  dialog.addEventListener("cancel", session.onDialogCancel)
  session.boundDialog = dialog
}

const bindVideo = (session: DialogSession, video: HTMLVideoElement | null) => {
  if (session.boundVideo === video) return
  detachVideoListeners(session)
  if (!video) return
  video.autoplay = false
  video.addEventListener("pause", session.onVideoPause)
  video.addEventListener("play", session.onVideoPlay)
  session.boundVideo = video
}

const closeDialog = (root: HTMLElement | null, dialog: HTMLDialogElement | null) => {
  if (root) teardownShareDialog(root)
  if (dialog && dialog.open) dialog.close()
}

const setCopyFeedback = (label: HTMLElement | null, text: string, durationMs: number) => {
  if (!label) return
  const defaultLabel = copyDefaultLabels.get(label) ?? (label.textContent || "Copy link")
  copyDefaultLabels.set(label, defaultLabel)
  const priorTimer = copyResetTimers.get(label)
  if (priorTimer !== undefined) clearTimeout(priorTimer)
  label.textContent = text
  const timer = setTimeout(() => {
    label.textContent = defaultLabel
    copyResetTimers.delete(label)
  }, durationMs)
  copyResetTimers.set(label, timer)
}

const selectLinkInput = (input: HTMLInputElement) => {
  input.focus?.()
  input.select()
  input.setSelectionRange?.(0, input.value.length)
}

const copyShareLink = (input: HTMLInputElement, label: HTMLElement | null) => {
  selectLinkInput(input)
  const writeText =
    typeof navigator !== "undefined" && typeof navigator.clipboard?.writeText === "function"
      ? navigator.clipboard.writeText.bind(navigator.clipboard)
      : null

  if (!writeText) {
    setCopyFeedback(label, COPY_MANUAL_LABEL, 3200)
    return
  }

  void writeText(input.value).then(
    () => {
      setCopyFeedback(label, COPY_SUCCESS_LABEL, 1800)
    },
    () => {
      selectLinkInput(input)
      setCopyFeedback(label, COPY_FAILED_LABEL, 3200)
    },
  )
}

export const syncDialog = (root: HTMLElement) => {
  const session = getSession(root)
  const dialog = root.querySelector<HTMLDialogElement>("dialog")
  bindDialog(session, dialog)

  const mp4Btn = root.querySelector<HTMLButtonElement>("[data-tt-share-mp4]")
  const gifBtn = root.querySelector<HTMLButtonElement>("[data-tt-share-gif]")
  const mp4Label = root.querySelector<HTMLElement>("[data-tt-share-mp4-label]")
  const gifLabel = root.querySelector<HTMLElement>("[data-tt-share-gif-label]")
  const statusEl = root.querySelector<HTMLElement>("[data-tt-share-status]")
  const errEl = root.querySelector<HTMLElement>("[data-tt-share-error]")
  const poster = root.querySelector<HTMLImageElement>("[data-tt-share-poster]")
  const previewVideo = root.querySelector<HTMLVideoElement>("[data-tt-share-preview-video]")

  const mp4Url = mp4Btn?.dataset.ttShareMp4
  const gifUrl = gifBtn?.dataset.ttShareGif
  const mp4State = mp4Url ? mediaCache.get(mp4Url) : undefined
  const gifState = gifUrl ? mediaCache.get(gifUrl) : undefined

  if (mp4Btn && mp4Label && mp4State) {
    mp4Btn.disabled = mp4State.state === "waiting"
    mp4Label.textContent =
      mp4State.state === "ready"
        ? isTouchPhone()
          ? "Share video"
          : "Download MP4"
        : mp4State.state === "failed"
          ? "Retry MP4"
          : "Preparing MP4…"
  }

  if (gifBtn && gifLabel && gifState) {
    gifBtn.disabled = gifState.state === "waiting"
    gifLabel.textContent =
      gifState.state === "ready"
        ? "Download GIF"
        : gifState.state === "failed"
          ? "Retry GIF"
          : "Preparing GIF…"
  }

  const isOpen = Boolean(dialog?.open)
  if (previewVideo && poster && mp4State?.state === "ready" && mp4Url && isOpen) {
    bindVideo(session, previewVideo)
    if (previewVideo.getAttribute("src") !== mp4Url) {
      session.suppressPause = true
      try {
        previewVideo.setAttribute("src", mp4Url)
        previewVideo.load()
      } finally {
        session.suppressPause = false
      }
      session.autoplayedSrc = null
      session.userPaused = false
    }
    poster.hidden = true
    previewVideo.hidden = false
    if (!session.userPaused && session.autoplayedSrc !== mp4Url) {
      session.autoplayedSrc = mp4Url
      previewVideo.play().catch(() => {})
    }
  } else if (!isOpen && previewVideo && !previewVideo.paused) {
    pausePreviewVideo(session, previewVideo)
  }

  if (statusEl) {
    const text = mp4State?.statusText || gifState?.statusText || ""
    statusEl.textContent = text
    statusEl.hidden = !text
  }

  if (errEl) {
    const err = mp4State?.errorText || gifState?.errorText || ""
    errEl.textContent = err
    errEl.hidden = !err
  }
}

const warmDialogMedia = (root: HTMLElement) => {
  const session = getSession(root)
  const dialog = root.querySelector<HTMLDialogElement>("dialog")
  bindDialog(session, dialog)

  const mp4Btn = root.querySelector<HTMLButtonElement>("[data-tt-share-mp4]")
  const gifBtn = root.querySelector<HTMLButtonElement>("[data-tt-share-gif]")
  const desired = new Set<MediaState>()

  if (mp4Btn?.dataset.ttShareMp4) {
    desired.add(
      fetchAsyncMedia(
        mp4Btn.dataset.ttShareMp4,
        mp4Btn.dataset.ttShareMp4Name || "techtree-card.mp4",
        "video/mp4",
      ),
    )
  }

  if (gifBtn?.dataset.ttShareGif) {
    desired.add(
      fetchAsyncMedia(
        gifBtn.dataset.ttShareGif,
        gifBtn.dataset.ttShareGifName || "techtree-card.gif",
        "image/gif",
      ),
    )
  }

  for (const prev of Array.from(session.subscriptions)) {
    if (!desired.has(prev)) {
      prev.watchers.delete(session.onMediaUpdate)
      session.subscriptions.delete(prev)
    }
  }

  for (const entry of desired) {
    entry.watchers.add(session.onMediaUpdate)
    session.subscriptions.add(entry)
  }

  syncDialog(root)
}

const installedDocs = new WeakSet<Document>()

export function installTechtreeShareDialogs(doc: Document = document): () => void {
  if (installedDocs.has(doc)) return () => {}
  installedDocs.add(doc)

  const events = new AbortController()
  const {signal} = events

  doc.addEventListener(
    "click",
    (event) => {
      const target = event.target as HTMLElement | null
      if (!target) return

      const openBtn = target.closest<HTMLElement>("[data-tt-share-open]")
      if (openBtn) {
        const root = openBtn.closest<HTMLElement>("[data-techtree-share]")
        const dialog = root?.querySelector<HTMLDialogElement>("dialog")
        if (root && dialog) {
          const session = getSession(root)
          bindDialog(session, dialog)
          if (!dialog.open) {
            session.autoplayedSrc = null
            session.userPaused = false
            dialog.showModal()
          }
          warmDialogMedia(root)
        }
        return
      }

      const closeBtn = target.closest<HTMLElement>("[data-tt-share-close]")
      if (closeBtn) {
        closeDialog(
          closeBtn.closest<HTMLElement>("[data-techtree-share]"),
          closeBtn.closest<HTMLDialogElement>("dialog"),
        )
        return
      }

      const postLink = target.closest<HTMLElement>("[data-tt-share-post]")
      if (postLink) {
        closeDialog(
          postLink.closest<HTMLElement>("[data-techtree-share]"),
          postLink.closest<HTMLDialogElement>("dialog"),
        )
        return
      }

      const copyBtn = target.closest<HTMLButtonElement>("[data-tt-share-copy]")
      if (copyBtn) {
        const root = copyBtn.closest<HTMLElement>("[data-techtree-share]")
        const input = root?.querySelector<HTMLInputElement>("[data-tt-share-link]")
        const label = copyBtn.querySelector<HTMLElement>("[data-tt-share-copy-label]")
        if (input) {
          copyShareLink(input, label)
        }
        return
      }

      const mp4Btn = target.closest<HTMLButtonElement>("[data-tt-share-mp4]")
      if (mp4Btn?.dataset.ttShareMp4) {
        const root = mp4Btn.closest<HTMLElement>("[data-techtree-share]")
        const entry = mediaCache.get(mp4Btn.dataset.ttShareMp4)
        const msg =
          root?.querySelector<HTMLTextAreaElement>("[data-tt-share-message]")?.value || ""
        if (entry?.state === "ready" && entry.file) {
          saveOrShareFile(entry.file, msg)
        } else if (root) {
          warmDialogMedia(root)
        }
        return
      }

      const gifBtn = target.closest<HTMLButtonElement>("[data-tt-share-gif]")
      if (gifBtn?.dataset.ttShareGif) {
        const root = gifBtn.closest<HTMLElement>("[data-techtree-share]")
        const entry = mediaCache.get(gifBtn.dataset.ttShareGif)
        const msg =
          root?.querySelector<HTMLTextAreaElement>("[data-tt-share-message]")?.value || ""
        if (entry?.state === "ready" && entry.file) {
          saveOrShareFile(entry.file, msg)
        } else if (root) {
          warmDialogMedia(root)
        }
        return
      }

      if (
        target.tagName?.toLowerCase() === "dialog" &&
        target.classList.contains("tt-share__dialog")
      ) {
        closeDialog(
          target.closest<HTMLElement>("[data-techtree-share]"),
          target as HTMLDialogElement,
        )
      }
    },
    {signal},
  )

  doc.addEventListener(
    "input",
    (event) => {
      const target = event.target as HTMLElement | null
      if (!target || !target.matches("[data-tt-share-message]")) return
      const root = target.closest<HTMLElement>("[data-techtree-share]")
      const textarea = target as HTMLTextAreaElement
      const post = root?.querySelector<HTMLAnchorElement>("[data-tt-share-post]")
      if (post) {
        post.href = "https://x.com/intent/post?" + new URLSearchParams({text: textarea.value})
      }
    },
    {signal},
  )

  return () => {
    events.abort()
    installedDocs.delete(doc)
  }
}
