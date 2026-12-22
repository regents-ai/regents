---- MODULE ClearingLoop ----
(***************************************************************************)
(* Autolaunch clearing-loop, LaunchOperation, Auction, Token projection,   *)
(* Bid settlement branch, and prelaunch_read_only state machine.           *)
(*                                                                         *)
(* Models `Regents.Autolaunch.Stocks.LaunchOperation`,                     *)
(* `Regents.Autolaunch.Auction` (including read-only `:home_market`        *)
(* sorting/filtering for `"opening"`, `exclude_failed`, and unexpired      *)
(* `"ending"` auctions, preserving all state transitions) +                *)
(* `Auction.MarketState`, `Regents.Autolaunch.Token`,                      *)
(* `Regents.Autolaunch.Bid`, `Regents.Autolaunch.BidSettlement`, and       *)
(* `RegentsWeb.Autolaunch.Prelaunch`.                                      *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce each bug class:    *)
(*   GuardBidBranch           = FALSE -> violates ReturnedBidNeverClaimed  *)
(*   EnforceAuctionMonotonic  = FALSE -> violates AuctionStateMonotonic    *)
(*   RequireGraduatedForToken = FALSE -> violates TokenRequiresGraduatedAuction *)
(*   EnforcePrelaunchReadOnly = FALSE -> violates NoWritesDuringPrelaunch  *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  GuardBidBranch,
  EnforceAuctionMonotonic,
  RequireGraduatedForToken,
  EnforcePrelaunchReadOnly

LaunchOpStates == {"none", "prepared", "chain_verified"}
AuctionStates == {"none", "created", "active", "ended", "graduated", "failed"}
BidStates == {"none", "active", "returnable", "returned", "awaiting_claim", "claimable", "claimed"}

VARIABLES
  prelaunchReadOnly,      \* TRUE while Autolaunch prelaunch read-only gate is active
  launchOpState,          \* LaunchOperation state ("none" | "prepared" | "chain_verified")
  auctionState,           \* Auction lifecycle state
  tokenProjected,         \* TRUE once Token projection row exists for this auction
  bidState,               \* Bid lifecycle state
  everReturned,           \* ghost: TRUE once bid reached terminal "returned"
  returnedThenClaimed,    \* ghost: TRUE if a returned bid entered claim branch
  auctionRegressed,       \* ghost: TRUE if auction rank moved backward or left terminal
  prelaunchWriteOccurred  \* ghost: TRUE if a write executed while prelaunchReadOnly

vars == <<
  prelaunchReadOnly, launchOpState, auctionState, tokenProjected,
  bidState, everReturned, returnedThenClaimed, auctionRegressed,
  prelaunchWriteOccurred
>>

AuctionRank(s) ==
  IF s = "none" THEN 0
  ELSE IF s = "created" THEN 1
  ELSE IF s = "active" THEN 2
  ELSE IF s = "ended" THEN 3
  ELSE 4

\* Buggy linear rank order where returned (3) < awaiting_claim (4) < claimable (5) < claimed (6).
NaiveBidRank(s) ==
  IF s = "none" THEN 0
  ELSE IF s = "active" THEN 1
  ELSE IF s = "returnable" THEN 2
  ELSE IF s = "returned" THEN 3
  ELSE IF s = "awaiting_claim" THEN 4
  ELSE IF s = "claimable" THEN 5
  ELSE 6

TypeOK ==
  /\ prelaunchReadOnly \in BOOLEAN
  /\ launchOpState \in LaunchOpStates
  /\ auctionState \in AuctionStates
  /\ tokenProjected \in BOOLEAN
  /\ bidState \in BidStates
  /\ everReturned \in BOOLEAN
  /\ returnedThenClaimed \in BOOLEAN
  /\ auctionRegressed \in BOOLEAN
  /\ prelaunchWriteOccurred \in BOOLEAN

Init ==
  /\ prelaunchReadOnly = TRUE
  /\ launchOpState = "none"
  /\ auctionState = "none"
  /\ tokenProjected = FALSE
  /\ bidState = "none"
  /\ everReturned = FALSE
  /\ returnedThenClaimed = FALSE
  /\ auctionRegressed = FALSE
  /\ prelaunchWriteOccurred = FALSE

\* Operator flips launches_open / disables prelaunch_read_only.
OpenLaunches ==
  /\ prelaunchReadOnly
  /\ prelaunchReadOnly' = FALSE
  /\ UNCHANGED <<launchOpState, auctionState, tokenProjected, bidState,
                 everReturned, returnedThenClaimed, auctionRegressed,
                 prelaunchWriteOccurred>>

\* Prepare a launch operation; refused with 503 while prelaunchReadOnly holds.
PrepareLaunch ==
  /\ launchOpState = "none"
  /\ (EnforcePrelaunchReadOnly => ~prelaunchReadOnly)
  /\ launchOpState' = "prepared"
  /\ prelaunchWriteOccurred' = (prelaunchWriteOccurred \/ prelaunchReadOnly)
  /\ UNCHANGED <<prelaunchReadOnly, auctionState, tokenProjected, bidState,
                 everReturned, returnedThenClaimed, auctionRegressed>>

\* Chain receipt verifies launch operation and records the Auction as :created.
VerifyLaunch ==
  /\ launchOpState = "prepared"
  /\ (EnforcePrelaunchReadOnly => ~prelaunchReadOnly)
  /\ launchOpState' = "chain_verified"
  /\ auctionState' = "created"
  /\ prelaunchWriteOccurred' = (prelaunchWriteOccurred \/ prelaunchReadOnly)
  /\ UNCHANGED <<prelaunchReadOnly, tokenProjected, bidState,
                 everReturned, returnedThenClaimed, auctionRegressed>>

\* MarketState.join advances Auction monotonically; graduated/failed are terminal.
AdvanceAuction(next) ==
  /\ auctionState /= "none"
  /\ next \in {"created", "active", "ended", "graduated", "failed"}
  /\ IF EnforceAuctionMonotonic
     THEN /\ auctionState \notin {"graduated", "failed"}
          /\ AuctionRank(next) > AuctionRank(auctionState)
     ELSE next /= auctionState
  /\ auctionRegressed' =
       (auctionRegressed \/
        (auctionState \in {"graduated", "failed"}) \/
        (AuctionRank(next) < AuctionRank(auctionState)))
  /\ auctionState' = next
  /\ UNCHANGED <<prelaunchReadOnly, launchOpState, tokenProjected, bidState,
                 everReturned, returnedThenClaimed, prelaunchWriteOccurred>>

\* Project Token record; legal iff the auction has reached :graduated.
ProjectToken ==
  /\ auctionState /= "none"
  /\ ~tokenProjected
  /\ (RequireGraduatedForToken => auctionState = "graduated")
  /\ tokenProjected' = TRUE
  /\ UNCHANGED <<prelaunchReadOnly, launchOpState, auctionState, bidState,
                 everReturned, returnedThenClaimed, auctionRegressed,
                 prelaunchWriteOccurred>>

\* User/agent places a bid while auction is :active.
PlaceBid ==
  /\ auctionState = "active"
  /\ bidState = "none"
  /\ (EnforcePrelaunchReadOnly => ~prelaunchReadOnly)
  /\ bidState' = "active"
  /\ prelaunchWriteOccurred' = (prelaunchWriteOccurred \/ prelaunchReadOnly)
  /\ UNCHANGED <<prelaunchReadOnly, launchOpState, auctionState, tokenProjected,
                 everReturned, returnedThenClaimed, auctionRegressed>>

\* Bid transitions across disjoint return vs claim settlement branches.
TransitionBid(next) ==
  /\ bidState /= "none"
  /\ next \in {"returnable", "returned", "awaiting_claim", "claimable", "claimed"}
  /\ LET legalBranch ==
           \/ (bidState = "active" /\ next \in {"returnable", "awaiting_claim"})
           \/ (bidState = "returnable" /\ next = "returned")
           \/ (bidState = "awaiting_claim" /\ next = "claimable" /\ auctionState = "graduated")
           \/ (bidState = "claimable" /\ next = "claimed" /\ auctionState = "graduated")
     IN IF GuardBidBranch
        THEN legalBranch
        ELSE NaiveBidRank(next) > NaiveBidRank(bidState)
  /\ bidState' = next
  /\ everReturned' = (everReturned \/ next = "returned")
  /\ returnedThenClaimed' =
       (returnedThenClaimed \/ (everReturned /\ next \in {"awaiting_claim", "claimable", "claimed"}))
  /\ UNCHANGED <<prelaunchReadOnly, launchOpState, auctionState, tokenProjected,
                 auctionRegressed, prelaunchWriteOccurred>>

\* Public read-only options preview (POST /api/v1/autolaunch/options/preview and
\* OptionsLive R1 read events); permitted while prelaunchReadOnly holds when
\* enabled and leaves launch, auction, token, bid, and prelaunch state unchanged.
PreviewOptionsReadOnly ==
  UNCHANGED vars

RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ OpenLaunches
  \/ PrepareLaunch
  \/ VerifyLaunch
  \/ \E s \in {"created", "active", "ended", "graduated", "failed"} : AdvanceAuction(s)
  \/ ProjectToken
  \/ PlaceBid
  \/ \E b \in {"returnable", "returned", "awaiting_claim", "claimable", "claimed"} : TransitionBid(b)
  \/ PreviewOptionsReadOnly
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

ReturnedBidNeverClaimed ==
  /\ ~returnedThenClaimed
  /\ (everReturned => bidState = "returned")

AuctionStateMonotonic ==
  ~auctionRegressed

TokenRequiresGraduatedAuction ==
  tokenProjected => auctionState = "graduated"

NoWritesDuringPrelaunch ==
  ~prelaunchWriteOccurred
====
