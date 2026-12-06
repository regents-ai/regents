/**
 * Autolaunch's landing journey (#clearing) and closing live catalog demo (#markets-demo).
 */
import {panelJourneyHook, railDemoHook} from "../journey/panel"

const MODES = ["base", "robinhood", "auction"] as const

export const AutolaunchJourney = panelJourneyHook({
  prefix: "alj",
  modes: MODES,
  callWire: "order",
  firstAnswerWire: "pending",
  secondAnswerWire: "settled",
  actorSelector: ".alj-wallet",
  topSelector: ".alj-intent",
  firstGlowSelector: ".alj-wallet__signing",
  secondGlowSelector: ".alj-wallet__locked",
})

export const AutolaunchDemo = railDemoHook({
  prefix: "alj",
  modes: MODES,
})
