/**
 * Patchbay value card panels: forum highlights plus Reports, Evidence,
 * Repairs, Wallet Bench, and Live Incidents.
 */
import {ask} from "./ask"
import {bench} from "./bench"
import {connect} from "./connect"
import {fixes} from "./fixes"
import {glitch} from "./glitch"
import {heal} from "./heal"
import {pair} from "./pair"
import {pinch} from "./pinch"
import {radar} from "./radar"
import {sites} from "./sites"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  ask,
  sites,
  fixes,
  pair,
  bench,
  connect,
  glitch,
  pinch,
  heal,
  radar,
}
