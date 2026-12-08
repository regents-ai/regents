import {AutolaunchSwapDialog} from "./hooks/autolaunch_swap_dialog"
import {Countdown as AutolaunchCountdown} from "./hooks/countdown"
import {HomeCells} from "./hooks/home_cells"
import {ImageGradient} from "./hooks/image_gradient"
import {LocalTime as AutolaunchLocalTime} from "./hooks/local_time"
import {PriceChart} from "./hooks/price_chart"
import {PriceLine} from "./hooks/price_line"
import {SearchDialog} from "./hooks/search_dialog"
import {SiteButtons, SiteLight} from "./hooks/site_buttons"
import {Toast} from "./hooks/toast"
import {TradeViews} from "./hooks/trade_views"

// Quick-fill buttons (25%/50%/75%/Max/balance) dispatch `autolaunch:fill` onto
// their target input via LiveView `JS.dispatch/3`, and BidComponent pushes
// `autolaunch:focus` to focus the bid amount field.
if (typeof window !== "undefined") {
  window.addEventListener("autolaunch:fill", event => {
    const target = event.target
    if (!(target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement)) return
    const value = (event as CustomEvent<{value?: string | number}>).detail?.value
    if (value === undefined || value === null) return
    target.value = String(value)
    target.dispatchEvent(new Event("input", {bubbles: true}))
    target.dispatchEvent(new Event("change", {bubbles: true}))
  })

  window.addEventListener("phx:autolaunch:focus", event => {
    const to = (event as CustomEvent<{to?: string}>).detail?.to
    if (!to) return
    const el = document.getElementById(to) ?? document.querySelector<HTMLElement>(to)
    el?.focus()
  })
}

export const autolaunchHooks = {
  AutolaunchCountdown,
  AutolaunchLocalTime,
  AutolaunchSwapDialog,
  HomeCells,
  ImageGradient,
  PriceChart,
  PriceLine,
  SearchDialog,
  SiteButtons,
  SiteLight,
  Toast,
  TradeViews,
}
