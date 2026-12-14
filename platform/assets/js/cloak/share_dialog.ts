// Cloak UTM-free ShareDialog controller (`RegentsWeb.Cloak.Components.ShareDialog`).
// Document-level event delegation works on first paint and survives LiveView
// push_patch transitions cleanly when switching hardware profiles or stack chips.

const installedDocs = new WeakSet<Document>()
const resetTimers = new WeakMap<HTMLElement, ReturnType<typeof setTimeout>>()
const defaultLabels = new WeakMap<HTMLElement, string>()

const buildIntentUrl = (text: string): string =>
  "https://x.com/intent/post?" + new URLSearchParams({text}).toString()

const flashLabel = (label: HTMLElement | null, temporary: string, durationMs = 1800) => {
  if (!label) return
  const base = defaultLabels.get(label) ?? (label.textContent || "")
  defaultLabels.set(label, base)
  const existing = resetTimers.get(label)
  if (existing !== undefined) clearTimeout(existing)
  label.textContent = temporary
  const timer = setTimeout(() => {
    label.textContent = base
    resetTimers.delete(label)
  }, durationMs)
  resetTimers.set(label, timer)
}

const showStatus = (root: HTMLElement | null, message: string) => {
  const status = root?.querySelector<HTMLElement>("[data-cloak-share-status]")
  if (!status) return
  status.textContent = message
  status.hidden = !message
}

const syncDialogMessage = (root: HTMLElement) => {
  const defaultMsg = root.dataset.cloakShareDefaultMessage
  const textarea = root.querySelector<HTMLTextAreaElement>("[data-cloak-share-message]")
  const post = root.querySelector<HTMLAnchorElement>("[data-cloak-share-post]")
  if (textarea && typeof defaultMsg === "string") {
    textarea.value = defaultMsg
  }
  if (post && textarea) {
    post.href = buildIntentUrl(textarea.value)
  }
  showStatus(root, "")
}

const copyCleanLink = async (root: HTMLElement, btn: HTMLButtonElement) => {
  const input = root.querySelector<HTMLInputElement>("[data-cloak-share-link]")
  const label = btn.querySelector<HTMLElement>("[data-cloak-share-copy-link-label]")
  if (!input) return

  input.focus()
  input.select()
  input.setSelectionRange?.(0, input.value.length)

  if (typeof navigator !== "undefined" && typeof navigator.clipboard?.writeText === "function") {
    try {
      await navigator.clipboard.writeText(input.value)
      flashLabel(label, "Copied")
      showStatus(root, "Clean link copied.")
      return
    } catch {
      // Fall through to manual prompt
    }
  }
  flashLabel(label, "Press ⌘C / Ctrl+C", 2800)
  showStatus(root, "Link selected — press ⌘C or Ctrl+C to copy.")
}

const copyCardImage = async (root: HTMLElement, btn: HTMLButtonElement) => {
  const imageUrl = btn.dataset.cloakShareCopyImage
  const label = btn.querySelector<HTMLElement>("[data-cloak-share-copy-image-label]")
  if (!imageUrl) return

  if (
    typeof navigator === "undefined" ||
    typeof navigator.clipboard?.write !== "function" ||
    typeof ClipboardItem === "undefined"
  ) {
    flashLabel(label, "Use Download PNG", 2600)
    showStatus(root, "Your browser does not allow image clipboard writes — use Download PNG.")
    return
  }

  btn.disabled = true
  try {
    const response = await fetch(imageUrl, {credentials: "same-origin"})
    if (!response.ok) throw new Error("fetch_failed")
    const blob = await response.blob()
    const pngBlob = blob.type === "image/png" ? blob : new Blob([blob], {type: "image/png"})
    await navigator.clipboard.write([new ClipboardItem({"image/png": pngBlob})])
    flashLabel(label, "Image copied")
    showStatus(root, "1200×630 PNG copied to clipboard — paste straight into X.")
  } catch {
    flashLabel(label, "Use Download PNG", 2600)
    showStatus(root, "Unable to write image to clipboard here — use Download PNG instead.")
  } finally {
    btn.disabled = false
  }
}

export function installCloakShareDialogs(doc: Document = document): () => void {
  if (installedDocs.has(doc)) return () => {}
  installedDocs.add(doc)

  const controller = new AbortController()
  const {signal} = controller

  doc.addEventListener(
    "click",
    (event) => {
      const target = event.target as HTMLElement | null
      if (!target) return

      const openBtn = target.closest<HTMLElement>("[data-cloak-share-open]")
      if (openBtn) {
        const root = openBtn.closest<HTMLElement>("[data-cloak-share]")
        const dialog = root?.querySelector<HTMLDialogElement>("dialog")
        if (root && dialog) {
          syncDialogMessage(root)
          if (!dialog.open) dialog.showModal()
        }
        return
      }

      const closeBtn = target.closest<HTMLElement>("[data-cloak-share-close]")
      if (closeBtn) {
        const dialog = closeBtn.closest<HTMLDialogElement>("dialog")
        if (dialog?.open) dialog.close()
        return
      }

      const postLink = target.closest<HTMLElement>("[data-cloak-share-post]")
      if (postLink) {
        const dialog = postLink.closest<HTMLDialogElement>("dialog")
        if (dialog?.open) dialog.close()
        return
      }

      const copyLinkBtn = target.closest<HTMLButtonElement>("[data-cloak-share-copy-link]")
      if (copyLinkBtn) {
        const root = copyLinkBtn.closest<HTMLElement>("[data-cloak-share]")
        if (root) void copyCleanLink(root, copyLinkBtn)
        return
      }

      const copyImageBtn = target.closest<HTMLButtonElement>("[data-cloak-share-copy-image]")
      if (copyImageBtn) {
        const root = copyImageBtn.closest<HTMLElement>("[data-cloak-share]")
        if (root) void copyCardImage(root, copyImageBtn)
        return
      }

      if (
        target.tagName?.toLowerCase() === "dialog" &&
        target.classList.contains("ck-share__dialog")
      ) {
        const dialog = target as HTMLDialogElement
        if (dialog.open) dialog.close()
      }
    },
    {signal},
  )

  doc.addEventListener(
    "input",
    (event) => {
      const target = event.target as HTMLElement | null
      if (!target || !target.matches("[data-cloak-share-message]")) return
      const root = target.closest<HTMLElement>("[data-cloak-share]")
      const textarea = target as HTMLTextAreaElement
      const post = root?.querySelector<HTMLAnchorElement>("[data-cloak-share-post]")
      if (post) {
        post.href = buildIntentUrl(textarea.value)
      }
    },
    {signal},
  )

  return () => {
    controller.abort()
    installedDocs.delete(doc)
  }
}
