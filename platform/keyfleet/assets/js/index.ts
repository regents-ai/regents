// Keyfleet's pages (`RegentsWeb.Keyfleet`): the hooks their markup names and
// what they watch on the whole document. Where the site has a hook of the same
// name that moves differently, Keyfleet's is named for Keyfleet (its list,
// its tick and its tour); the rest of the site's motion is shared.

import {AtlasBlocks} from "./hooks/atlas_blocks"
import {Countdown} from "./hooks/countdown"
import {FleetPreview} from "./hooks/fleet_preview"
import {KeyfleetFlightKeys} from "./hooks/flight_keys"
import {HarbourSea} from "./hooks/harbour_sea"
import {KeyfleetHoldConfirm} from "./hooks/hold_confirm"
import {InfluencerWallet} from "./hooks/influencer_wallet"
import {KeyCardTurn} from "./hooks/key_card"
import {KeyMap} from "./hooks/key_map"
import {LocalTime} from "./hooks/local_time"
import {ModalDialog, watchPresses} from "./hooks/modal_dialog"
import {KeyfleetMotionTick, MotionList, MotionStamp} from "../../../assets/js/hooks/motion/moments"
import {watchInput} from "../../../assets/js/hooks/motion/shared"
import {RoomPosts} from "./hooks/room_posts"
import {RoomThread} from "./hooks/room_thread"
import {KeyfleetRosterKeys} from "./hooks/roster_keys"
import {ScheduleCard} from "./hooks/schedule_card"
import {ScrollRow} from "./hooks/scroll_row"
import {KeyfleetToast} from "./hooks/toast"
import {Tour} from "./hooks/tour"
import {TreeCanvas} from "./hooks/tree_canvas"
import {WorkLineage} from "./hooks/work_lineage"
import {Worldline} from "./hooks/worldline"

export const keyfleetHooks = {
  AtlasBlocks,
  Countdown,
  FleetPreview,
  HarbourSea,
  InfluencerWallet,
  KeyCardTurn,
  KeyfleetFlightKeys,
  KeyfleetHoldConfirm,
  KeyfleetMotionList: MotionList,
  KeyfleetMotionTick,
  KeyfleetRosterKeys,
  KeyfleetToast,
  KeyfleetTour: Tour,
  KeyMap,
  LocalTime,
  ModalDialog,
  MotionStamp,
  RoomPosts,
  RoomThread,
  ScheduleCard,
  ScrollRow,
  TreeCanvas,
  WorkLineage,
  Worldline,
}

// A room opened from its fleet's hall takes the keyboard to its name, so a
// screen reader says which room it is. The name takes it where it stands:
// the room itself opens at its newest post (hooks/room_thread.ts). Any other
// step within the page leaves the keyboard where it is.
let shownRoom = new URLSearchParams(window.location.search).get("room")

function focusRoomName(event: Event) {
  const room = new URLSearchParams(window.location.search).get("room")
  const opened = room !== null && room !== shownRoom
  shownRoom = room
  if (!opened || (event as CustomEvent<{kind?: string}>).detail?.kind !== "patch") return
  document.getElementById("rooms-thread-title")?.focus({preventScroll: true})
}

export function installKeyfleet() {
  watchInput(document)
  watchPresses(document)
  window.addEventListener("phx:page-loading-stop", focusRoomName)
}
