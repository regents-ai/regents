/**
 * WebMCP value card panels: Browser tools, Tool calls, and Page scope.
 */
import {call} from "./call"
import {scope} from "./scope"
import {tools} from "./tools"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  tools,
  call,
  scope,
}
