import type {Hook} from "../hook_composition"

type HookInstance = {
  pushEvent(event: string, payload: Record<string, unknown>): void
}

/**
 * Extracts `#token=<status_token>` from the URL fragment on `/techtree/track/:id`
 * and sends it over the LiveView socket so the signed token never appears in
 * HTTP query strings, server access logs, or Referer headers.
 */
export const OrderTrackToken: Hook = {
  mounted(this: HookInstance) {
    const hash = window.location.hash || ""
    const match = hash.match(/(?:^#|&)token=([^&]+)/)

    if (match && match[1]) {
      const token = decodeURIComponent(match[1])

      if (window.history && typeof window.history.replaceState === "function") {
        window.history.replaceState(null, "", window.location.pathname + window.location.search)
      }

      this.pushEvent("authenticate_token", {token})
    }
  },
}
