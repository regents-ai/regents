/**
 * A note that arrives to confirm something happened, such as a swap going
 * through. Drops gently from its top-right corner with no bounce, and falls
 * back to a brief opacity fade under reduced motion.
 */
import {createScope, type AnimationParams, type Scope} from "animejs"
import {BASE, EASE_OUT, FAST, play, still} from "../../../../assets/js/hooks/motion/shared"

const TOASTS: Record<string, AnimationParams> = {
  pop: {y: {from: -8}, scale: {from: 0.96}, opacity: {from: 0}, duration: BASE, ease: EASE_OUT},
}

const REDUCED_TOAST: AnimationParams = {
  opacity: {from: 0},
  duration: FAST,
  ease: EASE_OUT,
}

function popIn(el: HTMLElement): void {
  const variant = el.dataset.variant
  if (!variant || !TOASTS[variant]) return
  play(el, still(el) ? REDUCED_TOAST : TOASTS[variant])
}

type ToastHook = {el: HTMLElement; scope?: Scope}

// A note the server adds to a live page pops in as it arrives.
export const Toast = {
  mounted(this: ToastHook) {
    this.scope = createScope({root: this.el}).add(() => popIn(this.el))
  },
  destroyed(this: ToastHook) {
    this.scope?.revert()
  },
}
