/**
 * Keyfleet value card panels: Keys, Rooms, Workspace, Agents, Votes, Treasury,
 * Daily share, Shards, Review, Code, and Notebooks.
 */
import {ballot} from "./ballot"
import {board} from "./board"
import {commits} from "./commits"
import {ledger} from "./ledger"
import {link} from "./link"
import {notebook} from "./notebook"
import {rooms} from "./rooms"
import {seats} from "./seats"
import {shard} from "./shard"
import {spokes} from "./spokes"
import {weave} from "./weave"
import type {ValuePanel} from "../../panel"

export const panels: Record<string, ValuePanel> = {
  rooms,
  board,
  link,
  ballot,
  ledger,
  seats,
  spokes,
  shard,
  weave,
  commits,
  notebook,
}
