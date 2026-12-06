/**
 * Keyfleet's landing journey (#fleet-loop) and closing fleet board demo (#fleet-demo).
 */
import {panelJourneyHook, railDemoHook} from "../journey/panel"

const MODES = ["rooms", "work", "treasury"] as const

export const KeyfleetJourney = panelJourneyHook({
  prefix: "kfj",
  modes: MODES,
  callWire: "pair",
  firstAnswerWire: "linked",
  secondAnswerWire: "verified",
  actorSelector: ".kfj-agent",
  topSelector: ".kfj-key",
  firstGlowSelector: ".kfj-agent__paired",
  secondGlowSelector: ".kfj-agent__verified",
})

export const KeyfleetDemo = railDemoHook({
  prefix: "kfj",
  modes: MODES,
})
