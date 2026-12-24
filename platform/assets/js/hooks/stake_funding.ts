import type {Hook} from "../hook_composition"
import {formInputs} from "./onchain_steps"
import {activeEthereumWallet} from "../wallet_actions/connected_wallet"
import type {FundingReview} from "../stake/order"

type FundingHook = {
  el: HTMLElement
  close?: () => void
  check?: () => void
  listeners?: AbortController
  pushEventTo(target: HTMLElement, name: string, payload: unknown): Promise<PromiseSettledResult<unknown>[]>
}

// Keep the SDK and its separate Spicenet login out of the local wallet path.
export const StakeFunding: Hook = {
  mounted(this: FundingHook) {
    const form = this.el.closest("form")!
    const modes = form.closest("#staking-modes")!
    const open = this.el.querySelector("button")!
    const panel = this.el.querySelector<HTMLElement>("#staking-funding-review")!
    const controller = this.listeners = new AbortController()
    const {signal} = controller
    let session: AbortController | undefined
    let unmount: (() => void) | undefined
    let busy = false
    const lock = (active: boolean) => {
      busy = active
      open.disabled = active
      const rows = ".stake-switch, .stake-submit-row, .stake-amount, .stake-for-other"
      for (const row of modes.querySelectorAll<HTMLElement>(rows)) {
        row.inert = active
      }
    }
    this.close = () => {
      session?.abort()
      session = undefined
      unmount?.()
      unmount = undefined
      lock(false)
      panel.replaceChildren()
      open.setAttribute("aria-expanded", "false")
    }
    let current = () => true
    this.check = () => {
      if (!current()) this.close?.()
      else if (busy) lock(true)
    }
    form.addEventListener("input", this.check, {signal})
    window.addEventListener("ash:wallet-state", this.check, {signal})
    open.addEventListener("click", async () => {
      if (busy) return
      if (session) return this.close?.()
      const raw = this.el.dataset.review!
      const review: FundingReview = JSON.parse(raw)
      const wallet = activeEthereumWallet()
      const scope = session = new AbortController()
      current = () => {
        const inputs = formInputs(form)
        const selected = activeEthereumWallet()
        return !scope.signal.aborted && this.el.isConnected && this.el.dataset.review === raw &&
          !this.el.closest(".phx-disconnected") && selected?.provider === wallet?.provider &&
          selected?.address.toLowerCase() === review.signer.toLowerCase() &&
          Object.keys({...review.inputs, ...inputs}).every(key => review.inputs[key] === inputs[key])
      }
      open.setAttribute("aria-expanded", "true")
      if (!current()) {
        panel.textContent = "Wait for the staking wallet and form to match, then reopen funding."
        return
      }
      panel.textContent = "Loading funding options…"
      try {
        const {mountFunding} = await import("../stake/funding")
        if (!current()) return
        unmount = mountFunding(panel, review, current, lock, async transaction_hash => {
          const [result] = await this.pushEventTo(this.el, "step_sent", {
            review_id: review.id, step: "stake", transaction_hash,
          })
          if (result?.status !== "fulfilled") throw new Error("The stake receipt could not be refreshed.")
        })
      } catch {
        if (current()) panel.textContent = "Funding could not load. Close and reopen it to try again."
      }
    }, {signal})
  },
  updated(this: FundingHook) { this.check?.() },
  disconnected(this: FundingHook) { this.close?.() },
  destroyed(this: FundingHook) {
    this.listeners?.abort()
    this.close?.()
  },
}
