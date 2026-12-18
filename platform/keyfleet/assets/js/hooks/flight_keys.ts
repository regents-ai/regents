import type {Hook} from "../../../../assets/js/hook_composition"

interface FlightKeysHook {
  el: HTMLElement
  pushEvent(event: string, payload: Record<string, unknown>): void
  focusedDecisionIndex: number
  onKeyDown?: (event: KeyboardEvent) => void
  onClick?: (event: MouseEvent) => void
}

function isEditableTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false
  const tag = target.tagName
  return (
    tag === "INPUT" ||
    tag === "TEXTAREA" ||
    tag === "SELECT" ||
    target.isContentEditable
  )
}

// Keyboard-first triage and copy controls for Developer Mode Flight Control:
// j/k navigate open Decision Cards, 1-4 answer the focused card, g switches
// between Radar and Causal DAG, e toggles ephemeral quick runs, / focuses
// search, n focuses quick spawn, Escape closes the unit inspector.
export const KeyfleetFlightKeys: Hook = {
  mounted(this: FlightKeysHook) {
    this.focusedDecisionIndex = 0

    const syncDecisionFocus = () => {
      const cards = Array.from(
        this.el.querySelectorAll<HTMLElement>("[data-decision-card]")
      )
      if (cards.length === 0) {
        this.focusedDecisionIndex = 0
        return cards
      }
      if (this.focusedDecisionIndex >= cards.length) {
        this.focusedDecisionIndex = cards.length - 1
      }
      if (this.focusedDecisionIndex < 0) {
        this.focusedDecisionIndex = 0
      }
      cards.forEach((card, idx) => {
        if (idx === this.focusedDecisionIndex) {
          card.dataset.focused = "true"
        } else {
          delete card.dataset.focused
        }
      })
      return cards
    }

    syncDecisionFocus()

    this.onKeyDown = (event: KeyboardEvent) => {
      if (this.el.dataset.uiMode !== "developer") return
      if (event.metaKey || event.ctrlKey || event.altKey) return

      if (event.key === "Escape") {
        if (this.el.querySelector("#kf-unit-inspector")) {
          event.preventDefault()
          this.pushEvent("flight_select_unit", {id: ""})
        }
        return
      }

      if (isEditableTarget(event.target)) return

      const cards = syncDecisionFocus()

      if (event.key === "j" && cards.length > 0) {
        event.preventDefault()
        this.focusedDecisionIndex = (this.focusedDecisionIndex + 1) % cards.length
        const updated = syncDecisionFocus()
        updated[this.focusedDecisionIndex]?.scrollIntoView({block: "nearest"})
        return
      }

      if (event.key === "k" && cards.length > 0) {
        event.preventDefault()
        this.focusedDecisionIndex =
          this.focusedDecisionIndex === 0 ? cards.length - 1 : this.focusedDecisionIndex - 1
        const updated = syncDecisionFocus()
        updated[this.focusedDecisionIndex]?.scrollIntoView({block: "nearest"})
        return
      }

      if (/^[1-4]$/.test(event.key) && cards.length > 0) {
        const card = cards[this.focusedDecisionIndex]
        const btn = card?.querySelector<HTMLButtonElement>(
          `button[data-option-index="${event.key}"]`
        )
        if (btn) {
          event.preventDefault()
          btn.click()
        }
        return
      }

      if (event.key === "e") {
        event.preventDefault()
        this.el.querySelector<HTMLButtonElement>("#flight-toggle-ephemeral")?.click()
        return
      }

      if (event.key === "g") {
        event.preventDefault()
        const dagBtn = this.el.querySelector<HTMLButtonElement>("#flight-view-dag")
        const radarBtn = this.el.querySelector<HTMLButtonElement>("#flight-view-radar")
        if (dagBtn?.getAttribute("aria-pressed") === "true") {
          radarBtn?.click()
        } else {
          dagBtn?.click()
        }
        return
      }

      if (event.key === "/") {
        const search = this.el.querySelector<HTMLInputElement>("#flight-search-input")
        if (search) {
          event.preventDefault()
          search.focus()
          search.select()
        }
        return
      }

      if (event.key === "n") {
        const spawn = this.el.querySelector<HTMLInputElement>("#kf-flight-spawn-title")
        if (spawn) {
          event.preventDefault()
          spawn.focus()
        }
      }
    }

    this.onClick = (event: MouseEvent) => {
      const target = event.target as HTMLElement | null
      const copyBtn = target?.closest<HTMLButtonElement>("[data-copy-text]")
      if (copyBtn && navigator.clipboard) {
        const text = copyBtn.dataset.copyText ?? ""
        navigator.clipboard.writeText(text).then(
          () => {
            const label = copyBtn.querySelector<HTMLElement>("[data-copy-label]") ?? copyBtn
            const prev = label.textContent
            label.textContent = "Copied PR bundle"
            window.setTimeout(() => {
              if (prev) label.textContent = prev
            }, 1800)
          },
          () => {}
        )
        return
      }

      const card = target?.closest<HTMLElement>("[data-decision-card]")
      if (card) {
        const cards = Array.from(
          this.el.querySelectorAll<HTMLElement>("[data-decision-card]")
        )
        const idx = cards.indexOf(card)
        if (idx >= 0) {
          this.focusedDecisionIndex = idx
          syncDecisionFocus()
        }
      }
    }

    window.addEventListener("keydown", this.onKeyDown)
    this.el.addEventListener("click", this.onClick)
  },

  updated(this: FlightKeysHook) {
    const cards = Array.from(
      this.el.querySelectorAll<HTMLElement>("[data-decision-card]")
    )
    if (cards.length > 0) {
      this.focusedDecisionIndex = Math.min(this.focusedDecisionIndex, cards.length - 1)
      cards.forEach((card, idx) => {
        if (idx === this.focusedDecisionIndex) {
          card.dataset.focused = "true"
        } else {
          delete card.dataset.focused
        }
      })
    }
  },

  destroyed(this: FlightKeysHook) {
    if (this.onKeyDown) window.removeEventListener("keydown", this.onKeyDown)
    if (this.onClick) this.el.removeEventListener("click", this.onClick)
  },
}
