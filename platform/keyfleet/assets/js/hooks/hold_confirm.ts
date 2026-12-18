import type {Hook} from "../../../../assets/js/hook_composition"
import {still} from "../../../../assets/js/hooks/motion/shared"

interface HoldConfirmHook {
  el: HTMLButtonElement
  pushEvent(event: string, payload: Record<string, unknown>): void
  holdTimer?: number
  armTimer?: number
  pointerId?: number
  holding?: boolean
  suppressNextClick?: boolean
  armed?: boolean
  idleLabel?: string
  onPointerDown?: (event: PointerEvent) => void
  onPointerEnd?: (event: PointerEvent) => void
  onClick?: (event: MouseEvent) => void
  onBlur?: () => void
  onKeyDown?: (event: KeyboardEvent) => void
}

const DEFAULT_HOLD_MS = 1600
const ARM_TIMEOUT_MS = 4000

// Destructive hold-to-confirm button: pointer press sweeps a clip-path fill
// linearly over `data-hold-ms`, springing back on early release. Keyboard users
// and prefers-reduced-motion sessions get an instant two-step confirmation with
// zero animation so destructive actions remain safe and accessible.
export const KeyfleetHoldConfirm: Hook = {
  mounted(this: HoldConfirmHook) {
    const labelEl = () => this.el.querySelector<HTMLElement>("[data-hold-label]")
    this.idleLabel = labelEl()?.textContent?.trim() ?? "Archive"

    const holdMs = Number(this.el.dataset.holdMs) || DEFAULT_HOLD_MS
    this.el.style.setProperty("--kf-hold-ms", `${holdMs}ms`)

    const disarm = () => {
      if (this.armTimer !== undefined) {
        window.clearTimeout(this.armTimer)
        this.armTimer = undefined
      }
      this.armed = false
      delete this.el.dataset.armed
      const node = labelEl()
      if (node && this.idleLabel) node.textContent = this.idleLabel
    }

    const arm = () => {
      this.armed = true
      this.el.dataset.armed = ""
      const node = labelEl()
      if (node) node.textContent = this.el.dataset.armedLabel ?? "Confirm archive"
      if (this.armTimer !== undefined) window.clearTimeout(this.armTimer)
      this.armTimer = window.setTimeout(disarm, ARM_TIMEOUT_MS)
    }

    const cancelHold = () => {
      if (this.holdTimer !== undefined) {
        window.clearTimeout(this.holdTimer)
        this.holdTimer = undefined
      }
      if (this.pointerId !== undefined && this.el.hasPointerCapture(this.pointerId)) {
        this.el.releasePointerCapture(this.pointerId)
      }
      this.pointerId = undefined
      this.holding = false
      delete this.el.dataset.holding
    }

    this.onPointerDown = (event: PointerEvent) => {
      if (event.button !== 0 || this.el.disabled || still(this.el)) return
      disarm()
      this.holding = true
      this.suppressNextClick = true
      this.pointerId = event.pointerId
      this.el.setPointerCapture(event.pointerId)
      this.el.dataset.holding = ""

      this.holdTimer = window.setTimeout(() => {
        this.holdTimer = undefined
        const eventName = this.el.dataset.confirmEvent
        const id = this.el.dataset.confirmId
        cancelHold()
        if (eventName) {
          this.pushEvent(eventName, id ? {id} : {})
        }
      }, holdMs)
    }

    this.onPointerEnd = (event: PointerEvent) => {
      if (this.pointerId !== undefined && event.pointerId !== this.pointerId) return
      if (!this.holding) return
      cancelHold()
      window.setTimeout(() => {
        this.suppressNextClick = false
      }, 0)
    }

    this.onClick = (event: MouseEvent) => {
      // A pointer press/release already owned the hold flow; prevent accidental single-click.
      if (this.suppressNextClick) {
        this.suppressNextClick = false
        event.preventDefault()
        event.stopImmediatePropagation()
        return
      }

      // Keyboard activation or reduced-motion click uses instant two-step confirmation.
      if (!this.armed) {
        event.preventDefault()
        event.stopImmediatePropagation()
        arm()
        return
      }

      disarm()
    }

    this.onBlur = () => {
      cancelHold()
      disarm()
    }

    this.onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape" && this.armed) {
        event.preventDefault()
        disarm()
      }
    }

    this.el.addEventListener("pointerdown", this.onPointerDown)
    this.el.addEventListener("pointerup", this.onPointerEnd)
    this.el.addEventListener("pointercancel", this.onPointerEnd)
    this.el.addEventListener("lostpointercapture", this.onPointerEnd)
    this.el.addEventListener("click", this.onClick, true)
    this.el.addEventListener("blur", this.onBlur)
    this.el.addEventListener("keydown", this.onKeyDown)
  },

  destroyed(this: HoldConfirmHook) {
    if (this.holdTimer !== undefined) window.clearTimeout(this.holdTimer)
    if (this.armTimer !== undefined) window.clearTimeout(this.armTimer)
    if (this.onPointerDown) this.el.removeEventListener("pointerdown", this.onPointerDown)
    if (this.onPointerEnd) {
      this.el.removeEventListener("pointerup", this.onPointerEnd)
      this.el.removeEventListener("pointercancel", this.onPointerEnd)
      this.el.removeEventListener("lostpointercapture", this.onPointerEnd)
    }
    if (this.onClick) this.el.removeEventListener("click", this.onClick, true)
    if (this.onBlur) this.el.removeEventListener("blur", this.onBlur)
    if (this.onKeyDown) this.el.removeEventListener("keydown", this.onKeyDown)
  },
}
