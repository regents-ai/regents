import type {Hook} from "../../../../assets/js/hook_composition"

interface RosterKeysHook {
  el: HTMLElement
  onKeyDown?: (event: KeyboardEvent) => void
}

function isEditable(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false
  const tag = target.tagName
  return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || target.isContentEditable
}

// Keyboard shortcuts for the adaptive Personal Fleet Roster (1-2 / ~10 / 50+ agents):
// `/` focuses search when present; `Escape` closes the slide-over agent inspector.
export const KeyfleetRosterKeys: Hook = {
  mounted(this: RosterKeysHook) {
    this.onKeyDown = (event: KeyboardEvent) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return

      if (event.key === "Escape") {
        const closeBtn = this.el.querySelector<HTMLButtonElement>("[data-roster-close]")
        if (closeBtn) {
          event.preventDefault()
          closeBtn.click()
        }
        return
      }

      if (isEditable(event.target)) return

      if (event.key === "/") {
        const search = this.el.querySelector<HTMLInputElement>("#fleet-roster-search")
        if (search) {
          event.preventDefault()
          search.focus()
          search.select()
        }
      }
    }

    window.addEventListener("keydown", this.onKeyDown)
  },

  destroyed(this: RosterKeysHook) {
    if (this.onKeyDown) window.removeEventListener("keydown", this.onKeyDown)
  },
}
