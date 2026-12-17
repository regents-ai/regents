import type {Hook} from "../../../../assets/js/hook_composition"
import {lastInputByPointer, still} from "../../../../assets/js/hooks/motion/shared"

interface ToastHook {
  el: HTMLElement
  pushEvent(event: string, payload: Record<string, unknown>): void
  dismissing?: boolean
  timer?: number
  onClick?: (event: MouseEvent) => void
}

const EXIT_FALLBACK_MS = 190

// Animates a Keyfleet toast cleanly off the bottom edge on pointer dismiss
// before telling LiveView to clear the flash. Keyboard presses, reduced-motion
// sessions, and swipe-to-dismiss gestures bypass the delay and clear immediately.
export const KeyfleetToast: Hook = {
  mounted(this: ToastHook) {
    this.dismissing = false

    this.onClick = (event: MouseEvent) => {
      const target = event.target as Element | null
      const dismiss = target?.closest("[data-dismiss]")
      if (!dismiss) return

      if (this.dismissing) {
        event.preventDefault()
        event.stopImmediatePropagation()
        return
      }

      // Keyboard dismiss, reduced motion, or an in-flight swipe gesture closes immediately.
      if (!event.isTrusted || !lastInputByPointer() || still(this.el) || this.el.style.transform !== "") {
        return
      }

      const key = this.el.dataset.flashKey
      if (!key) return

      event.preventDefault()
      event.stopImmediatePropagation()
      this.dismissing = true
      this.el.dataset.leaving = ""

      const finish = () => {
        if (this.timer !== undefined) {
          window.clearTimeout(this.timer)
          this.timer = undefined
        }
        this.pushEvent("lv:clear-flash", {key})
      }

      const onEnd = (e: TransitionEvent) => {
        if (e.target !== this.el || e.propertyName !== "transform") return
        this.el.removeEventListener("transitionend", onEnd)
        finish()
      }

      this.el.addEventListener("transitionend", onEnd)
      this.timer = window.setTimeout(() => {
        this.el.removeEventListener("transitionend", onEnd)
        finish()
      }, EXIT_FALLBACK_MS)
    }

    this.el.addEventListener("click", this.onClick, true)
  },

  destroyed(this: ToastHook) {
    if (this.onClick) this.el.removeEventListener("click", this.onClick, true)
    if (this.timer !== undefined) window.clearTimeout(this.timer)
  },
}
