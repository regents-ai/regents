// Product tools register once per document. A guide can mount after registration
// or inside a LiveView patch, so it reads the last result and listens for updates.
const eventName = "regents:product-tools"
const tagName = "regents-webmcp-readiness"

export type WebMcpModelContext = {
  registerTool: (tool: unknown, options: {signal: AbortSignal}) => Promise<void> | void
}

export function resolveModelContext(doc: Document): WebMcpModelContext | undefined {
  const docContext = (doc as Document & {modelContext?: {registerTool?: unknown}}).modelContext
  if (typeof docContext?.registerTool === "function") return docContext as WebMcpModelContext

  const viewNav = (
    doc.defaultView as (Window & {navigator?: {modelContext?: {registerTool?: unknown}}}) | null
  )?.navigator?.modelContext
  if (typeof viewNav?.registerTool === "function") return viewNav as WebMcpModelContext

  if (
    typeof document !== "undefined" &&
    doc === document &&
    typeof navigator !== "undefined"
  ) {
    const navContext = (navigator as Navigator & {modelContext?: {registerTool?: unknown}})
      .modelContext
    if (typeof navContext?.registerTool === "function") return navContext as WebMcpModelContext
  }

  return undefined
}

export function supportsWebMcp(doc: Document): boolean {
  return resolveModelContext(doc) !== undefined
}

export function reportRegistration(doc: Document, message: string): void {
  doc.documentElement.dataset.webmcpRegistration = message
  if (typeof doc.dispatchEvent === "function") doc.dispatchEvent(new Event(eventName))
}

async function describeCatalog(product: string, signal: AbortSignal): Promise<string> {
  try {
    const response = await fetch(`/api/v1/${encodeURIComponent(product)}/capabilities`, {
      signal, credentials: "omit", headers: {Accept: "application/json"},
    })
    if (response.ok) {
      const manifest = await response.json()
      if (Array.isArray(manifest?.tools)) {
        const total = manifest.tools.length
        const webmcp = manifest.tools.filter(
          (tool: {availability?: string | null; interfaces?: {webmcp?: unknown}}) =>
            typeof tool?.interfaces?.webmcp === "string" &&
            (tool.availability == null || tool.availability === "available")
        ).length
        return webmcp > 0 && webmcp !== total
          ? `${total} MCP/CLI tools in the catalog (${webmcp} in WebMCP).`
          : `${total} MCP/CLI tools in the catalog.`
      }
    }
  } catch {
    // A failed catalog request does not change browser support.
  }
  return "Tool catalog unavailable."
}

// A custom element mounts and cleans up on both controller pages and LiveViews.
export function installWebMcpReadiness(): void {
  if (customElements.get(tagName)) return

  customElements.define(tagName, class extends HTMLElement {
    private controller?: AbortController

    connectedCallback() {
      const doc = this.ownerDocument
      const product = this.dataset.product
      if (!product || product !== doc.documentElement.dataset.product) return

      this.controller = new AbortController()
      const {signal} = this.controller
      if (supportsWebMcp(doc)) {
        const update = () => {
          this.textContent = doc.documentElement.dataset.webmcpRegistration ?? "Checking browser tools…"
        }
        doc.addEventListener(eventName, update, {signal})
        update()
      } else {
        const status = "WebMCP isn’t built into this browser yet — use Hosted MCP or CLI above."
        this.textContent = status
        void describeCatalog(product, signal).then(summary => {
          if (!signal.aborted) this.textContent = `${status} ${summary}`
        })
      }
    }

    disconnectedCallback() {
      this.controller?.abort()
    }
  })
}
