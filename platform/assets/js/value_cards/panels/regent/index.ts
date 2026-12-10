/**
 * $REGENT token & staking value card panels: Deposits and Token
 * (Staking uses the root `prorata` panel).
 */
import {coin} from "./coin"
import {streams} from "./streams"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  streams,
  coin,
}
