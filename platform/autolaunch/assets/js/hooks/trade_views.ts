/**
 * The token page's trade widget (`AutolaunchWeb.Components.TokenTrade`):
 * switches views immediately without layout-thrashing height animation,
 * fading the incoming view gently on pointer switches only.
 */
import {EASE_OUT, FAST, lastInputByPointer, play, still} from "../../../../assets/js/hooks/motion/shared"

type ViewsHook = {el: HTMLElement; active?: string}

export const TradeViews = {
  mounted(this: ViewsHook) {
    this.active = this.el.dataset.active
  },

  updated(this: ViewsHook) {
    const changed = this.active !== this.el.dataset.active
    this.active = this.el.dataset.active
    if (!changed || still(this.el) || !lastInputByPointer()) return
    play(this.el, {opacity: {from: 0.88}, duration: FAST, ease: EASE_OUT})
  },
}
