/**
 * Autolaunch value card panels: Principles (`AutolaunchWeb.HomeLive`) plus
 * mechanism cards (covered calls, memestock, revstake, staking, claim, agent launch).
 */
import {address} from "./address"
import {blocks} from "./blocks"
import {chevron} from "./chevron"
import {clearing} from "./clearing"
import {columns} from "./columns"
import {gather} from "./gather"
import {handoff} from "./handoff"
import {payoff} from "./payoff"
import {rain} from "./rain"
import {seam} from "./seam"
import {signature} from "./signature"
import {vault} from "./vault"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  clearing,
  vault,
  address,
  signature,
  handoff,
  blocks,
  payoff,
  seam,
  columns,
  rain,
  gather,
  chevron,
}
