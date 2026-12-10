/**
 * Techtree value card panels: services, Wallet Bench, Climbs, Signed bundles,
 * Offline verification, Publish Results, Environments, Agent pairing,
 * Task collections, Actions, Verifier, and RL training.
 */
import {actions} from "./actions"
import {assemble} from "./assemble"
import {check} from "./check"
import {climb} from "./climb"
import {compare} from "./compare"
import {freeze} from "./freeze"
import {learn} from "./learn"
import {link} from "./link"
import {repo} from "./repo"
import {ripple} from "./ripple"
import {scan} from "./scan"
import {score} from "./score"
import {seal} from "./seal"
import {train} from "./train"
import {wallet} from "./wallet"
import {watch} from "./watch"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  compare,
  wallet,
  train,
  check,
  repo,
  watch,
  climb,
  seal,
  scan,
  ripple,
  assemble,
  link,
  freeze,
  actions,
  score,
  learn,
}
