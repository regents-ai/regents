/**
 * Cloak value card panels: Rewriting, Tor circuits, Cover traffic, and Sandbox.
 */
import {circuit} from "./circuit"
import {cover} from "./cover"
import {rewrite} from "./rewrite"
import {sandbox} from "./sandbox"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  rewrite,
  circuit,
  cover,
  sandbox,
}
