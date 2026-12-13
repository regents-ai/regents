/**
 * Answers to a press. The control still does its job the instant it is
 * pressed, wallet buttons included; the motion only plays alongside it. Both
 * end where they began, then hand the element back to its stylesheet, so a
 * hover style that moves it still can. One pressed again mid-move starts over
 * from rest.
 */
import {EASE_OUT, play, still} from "./shared.ts"

export const squish = (el: Element) =>
  play(el, {
    scale: [
      {to: 0.97, duration: 75, ease: EASE_OUT},
      {to: 1, duration: 135, ease: EASE_OUT},
    ],
  })

export const nope = (el: Element) =>
  play(el, {x: [0, -7, 6, -4, 2, 0], duration: 380, ease: "inOut(2)"})

// Something was refused. Unlike a press, the shake plays however the refused
// thing was asked for, because it is the answer, not decoration.
export function deny(el: Element) {
  if (!still(el)) nope(el)
}
