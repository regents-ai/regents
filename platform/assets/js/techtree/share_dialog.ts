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

const mediaCache = new Map<string, MediaState>()

const isTouchPhone = () => window.matchMedia("(pointer: coarse)").matches

const genericError = "Your animated card couldn't be rendered just now. Try again in a moment."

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

  const notify = () => entry.watchers.forEach((fn) => fn())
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

const syncDialog = (root: HTMLElement) => {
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

  if (previewVideo && poster && mp4State?.state === "ready" && mp4Url) {
    if (previewVideo.getAttribute("src") !== mp4Url) {
      previewVideo.setAttribute("src", mp4Url)
      previewVideo.load()
    }
    poster.hidden = true
    previewVideo.hidden = false
    previewVideo.play().catch(() => {})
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
  const mp4Btn = root.querySelector<HTMLButtonElement>("[data-tt-share-mp4]")
  const gifBtn = root.querySelector<HTMLButtonElement>("[data-tt-share-gif]")
  const update = () => syncDialog(root)

  if (mp4Btn?.dataset.ttShareMp4) {
    const s = fetchAsyncMedia(
      mp4Btn.dataset.ttShareMp4,
      mp4Btn.dataset.ttShareMp4Name || "techtree-card.mp4",
      "video/mp4",
    )
    s.watchers.add(update)
  }

  if (gifBtn?.dataset.ttShareGif) {
    const s = fetchAsyncMedia(
      gifBtn.dataset.ttShareGif,
      gifBtn.dataset.ttShareGifName || "techtree-card.gif",
      "image/gif",
    )
    s.watchers.add(update)
  }

  update()
}

let installed = false

export function installTechtreeShareDialogs() {
  if (installed) return
  installed = true

  document.addEventListener("click", (event) => {
    const target = event.target as HTMLElement | null
    if (!target) return

    const openBtn = target.closest<HTMLElement>("[data-tt-share-open]")
    if (openBtn) {
      const root = openBtn.closest<HTMLElement>("[data-techtree-share]")
      const dialog = root?.querySelector<HTMLDialogElement>("dialog")
      if (root && dialog) {
        if (!dialog.open) dialog.showModal()
        warmDialogMedia(root)
      }
      return
    }

    const closeBtn = target.closest<HTMLElement>("[data-tt-share-close]")
    if (closeBtn) {
      closeBtn.closest<HTMLDialogElement>("dialog")?.close()
      return
    }

    const postLink = target.closest<HTMLElement>("[data-tt-share-post]")
    if (postLink) {
      postLink.closest<HTMLDialogElement>("dialog")?.close()
      return
    }

    const copyBtn = target.closest<HTMLButtonElement>("[data-tt-share-copy]")
    if (copyBtn) {
      const root = copyBtn.closest<HTMLElement>("[data-techtree-share]")
      const input = root?.querySelector<HTMLInputElement>("[data-tt-share-link]")
      const label = copyBtn.querySelector<HTMLElement>("[data-tt-share-copy-label]")
      if (input) {
        input.select()
        navigator.clipboard?.writeText(input.value).catch(() => {})
        if (label) {
          const prev = label.textContent || "Copy link"
          label.textContent = "Copied!"
          setTimeout(() => {
            label.textContent = prev
          }, 1800)
        }
      }
      return
    }

    const mp4Btn = target.closest<HTMLButtonElement>("[data-tt-share-mp4]")
    if (mp4Btn?.dataset.ttShareMp4) {
      const root = mp4Btn.closest<HTMLElement>("[data-techtree-share]")
      const entry = mediaCache.get(mp4Btn.dataset.ttShareMp4)
      const msg = root?.querySelector<HTMLTextAreaElement>("[data-tt-share-message]")?.value || ""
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
      const msg = root?.querySelector<HTMLTextAreaElement>("[data-tt-share-message]")?.value || ""
      if (entry?.state === "ready" && entry.file) {
        saveOrShareFile(entry.file, msg)
      } else if (root) {
        warmDialogMedia(root)
      }
      return
    }

    if (target instanceof HTMLDialogElement && target.classList.contains("tt-share__dialog")) {
      target.close()
    }
  })

  document.addEventListener("input", (event) => {
    const target = event.target as HTMLElement | null
    if (!target || !target.matches("[data-tt-share-message]")) return
    const root = target.closest<HTMLElement>("[data-techtree-share]")
    const textarea = target as HTMLTextAreaElement
    const post = root?.querySelector<HTMLAnchorElement>("[data-tt-share-post]")
    if (post) {
      post.href = "https://x.com/intent/post?" + new URLSearchParams({text: textarea.value})
    }
  })
}
