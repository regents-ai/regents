/**
 * The standard motion on every page: a squish when something is pressed, a
 * shake when the answer is no, panels that slide or pop open, and on pages the
 * server draws once, the headline rising in word by word and the cards
 * settling into place the first time they scroll into view. The version of
 * each is named in `RegentsWeb.Motion`, and every version that was tried is
 * kept in the motion lab at /animations.
 *
 * A live page draws its own parts again whenever it changes, so only what the
 * server drew once moves as the page opens; live parts move from their hooks.
 *
 * Nothing here waits for, stops or repeats a press: a wallet button reaches
 * the wallet the moment it is pressed, and the motion plays alongside.
 */
import {mountGestures} from "./hooks/motion/gestures"
import {splitText} from "animejs"
import {deny, nope, squish} from "./hooks/motion/press"
import {CASCADE, GRIDS, HEADLINES, onFirstSight} from "./hooks/motion/reveals"
import {CLIPPED_WORD, byPointer, lastInputByPointer, still, watchInput} from "./hooks/motion/shared"
import {backdrop, drawer, list, menu, settle, sheet, unlist} from "./hooks/motion/slides"
import {attachTelemetryDeck} from "./hooks/motion/telemetry_deck"

// Shared `.rg-button` CTAs handle hover/active press in pure compositor-only CSS
// (`regent_ui/primitives.css`), so JS press squish skips them.
const CTA = ".rg-button"

// A menu's summary is its button; other summaries open disclosures in the
// page's own flow and stay still. The theme switch turns its own cube, and the
// lab's presses, named with `data-press`, answer for themselves. The footer's
// Agent guide reads as one of the links beside it, which never move, so it keeps
// still too.
const PRESSABLE =
  ":is(button, .rg-button, [role='button'], summary:has(~ [data-panel='menu'])):not([role='switch'], .regent-footer__guide, [data-press])"

const live = (el: Element) => el.closest("[data-phx-session]") !== null

export function mountMotion(doc: Document) {
  watchInput(doc)
  mountGestures(doc)
  doc.addEventListener("click", press)
  doc.addEventListener("toggle", toggle, true)
  for (const details of doc.querySelectorAll<HTMLDetailsElement>("details")) {
    syncDetailsExpanded(details)
  }

  const main = doc.querySelector("main")
  if (main === null || live(main) || still(main)) return

  // Routine product/docs headings appear immediately; only explicit marketing
  // heroes carrying `data-hero-reveal` animate word-by-word.
  const headline = main.querySelector<HTMLElement>("h1[data-hero-reveal]")
  if (headline !== null) rise(headline)

  for (const list of main.querySelectorAll<HTMLElement>("[data-cascade]"))
    onFirstSight(list, () => GRIDS.cascade([...list.children].slice(0, CASCADE)))

  for (const deck of main.querySelectorAll<HTMLElement>("[data-telemetry-deck]"))
    attachTelemetryDeck(deck)

  // A form the server sent back refused says why, and the reason shakes once.
  for (const reason of main.querySelectorAll("[role='alert']")) deny(reason)
}

// By the time a press reaches the document, the page has already acted on
// it, so a control that opens a drawer says it is open. A button that says it
// cannot be used yet shakes its head instead of squishing. A wallet button
// squishes only its `data-press-label`, so the button itself never shrinks
// and a quick second press near its edge still lands on it.
export function press(event: MouseEvent) {
  if (!(event.target instanceof Element) || !byPointer(event)) return
  const control = event.target.closest(PRESSABLE)
  if (control === null || still(control)) return

  if (control.getAttribute("aria-disabled") === "true") {
    if (control.matches(".rg-button")) return
    nope(control)
    return
  }

  // Shared CTAs already answered on pointer-down, with a stationary hit area.
  if (!control.matches(CTA))
    squish(control.querySelector("[data-press-label]") ?? control)

  if (control.getAttribute("aria-expanded") !== "true") return
  const panel = event.target.ownerDocument.getElementById(control.getAttribute("aria-controls") ?? "")
  if (panel?.dataset.panel !== "drawer") return

  drawer(panel)
  const shade = panel.parentElement?.querySelector(":scope > [data-backdrop]")
  if (shade) backdrop(shade)
}

// A dialog rises as a sheet, a header menu pops open and a dropdown's list drops
// in, and leaves again when it closes. A page that redraws
// an open one closes and reopens it within one moment, which reports it as
// having been open all along, so it does not move again. Once it rests where it
// opens, moved or not, it carries `data-settled`, so whatever measures it knows
// when.
function syncDetailsExpanded(target: HTMLElement) {
  if (!(target instanceof HTMLDetailsElement)) return
  const summary = target.querySelector<HTMLElement>(":scope > summary")
  if (summary) summary.setAttribute("aria-expanded", String(target.open))
}

function toggle(event: Event) {
  if (!(event instanceof ToggleEvent) || !(event.target instanceof HTMLElement)) return
  const {target} = event
  syncDetailsExpanded(target)
  const moves = lastInputByPointer() && !still(target)
  if (event.newState === "closed") {
    target.removeAttribute("data-settled")
    if (moves) close(target)
    return
  }
  if (event.oldState !== "closed") return

  Promise.resolve(moves ? open(target) : openStill(target)).then(() => {
    if (target.matches("[open], :popover-open")) target.dataset.settled = ""
  })
}

function open(target: HTMLElement) {
  if (target instanceof HTMLDialogElement) {
    if (
      target.dataset.motion === "css" ||
      document.documentElement.matches("[data-product='keyfleet']:not([data-marketing])")
    ) {
      delete target.dataset.instant
      return
    }
    return sheet(target)
  }
  const panel = detailsPanel(target)
  if (panel?.dataset.panel === "menu") return menu(panel)
  if (panel?.dataset.panel === "list") return list(panel)
}

function openStill(target: HTMLElement) {
  if (
    target instanceof HTMLDialogElement &&
    (target.dataset.motion === "css" ||
      document.documentElement.matches("[data-product='keyfleet']:not([data-marketing])"))
  ) {
    target.dataset.instant = ""
    return
  }
  const panel = detailsPanel(target)
  if (panel?.dataset.panel === "list") settle(panel)
}

function close(target: HTMLElement) {
  const panel = detailsPanel(target)
  if (panel?.dataset.panel === "list") unlist(panel)
}

const detailsPanel = (target: HTMLElement) =>
  target instanceof HTMLDetailsElement ? target.querySelector<HTMLElement>(":scope > [data-panel]") : null

// The words are joined back into plain text once they have risen.
function rise(headline: HTMLElement) {
  const split = splitText(headline, {words: CLIPPED_WORD})
  HEADLINES.rise(split).then(() => split.revert())
}
