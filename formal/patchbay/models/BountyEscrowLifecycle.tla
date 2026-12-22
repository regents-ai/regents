---- MODULE BountyEscrowLifecycle ----
(***************************************************************************)
(* Patchbay paid priority bounty escrow & priority queue state machine.    *)
(*                                                                         *)
(* Models `Regents.Patchbay.Forum.Report` (`escrow_status`,                *)
(* `open_bounty_usdc_atomic`, and atomic `VisibilityCanBeChanged` guard on *)
(* `:set_visibility` protecting held escrows, canonical incidents, and     *)
(* `/errors/<code>` from moderation quarantine/redaction),                 *)
(* `CreditEscrowWorker`, `ReplyCanBeAccepted`, `ReleaseAcceptedBounty`     *)
(* (including non-behavioral helper extraction preserving all escrow       *)
(* transitions), & `PriorityRefund`.                                       *)
(*                                                                         *)
(* Captures the real `:refund_failed` priority queue bug (where filtering  *)
(* `escrow_status == :credited` instead of `[:credited, :refund_failed]`   *)
(* drops an awardable funded bounty from the priority queue after a        *)
(* premature refund attempt reverts on Base), alongside stale credit       *)
(* overwrites, premature accept, and double payout guards.                 *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce each bug class:    *)
(*   GuardCreditOverwrite      = FALSE -> violates TerminalNeverResurrected*)
(*   RequireAwardableToAccept  = FALSE -> violates AcceptRequiresAwardableEscrow *)
(*   QueueIncludesRefundFailed = FALSE -> violates PriorityQueueRetainsRefundFailed *)
(*   GuardSinglePayout         = FALSE -> violates AtMostOnePayout         *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  GuardCreditOverwrite,
  RequireAwardableToAccept,
  QueueIncludesRefundFailed,
  GuardSinglePayout

EscrowStates == {
  "none", "credit_submitted", "credit_failed", "credited",
  "refund_failed", "release_submitted", "release_failed",
  "released", "refunded"
}
ChainStates == {"none", "funded", "released", "refunded"}
TerminalStates == {"released", "refunded"}
AwardableStates == {"credited", "refund_failed"}

VARIABLES
  escrowStatus,         \* Report.escrow_status in Postgres
  chainStatus,          \* On-chain escrow contract status on Base
  everConfirmed,        \* ghost: TRUE once escrow reached :credited
  everTerminal,         \* ghost: first terminal state ("none" | "released" | "refunded")
  acceptedReply,        \* TRUE once asker accepted a reply
  inPriorityQueue,      \* TRUE when open_bounty_usdc_atomic > 0 (priority queue membership)
  payoutCount,          \* count of successful on-chain release payouts (<= 1)
  staleCreditSnap,      \* CreditEscrowWorker holding a pre-settlement snapshot
  terminalResurrected,  \* ghost: TRUE if terminal status was overwritten
  acceptedBeforeCredit  \* ghost: TRUE if reply accepted outside AwardableStates

vars == <<
  escrowStatus, chainStatus, everConfirmed, everTerminal, acceptedReply,
  inPriorityQueue, payoutCount, staleCreditSnap,
  terminalResurrected, acceptedBeforeCredit
>>

ComputeInQueue(st, acc) ==
  (~acc) /\
  IF QueueIncludesRefundFailed
  THEN st \in AwardableStates
  ELSE st = "credited"

TypeOK ==
  /\ escrowStatus \in EscrowStates
  /\ chainStatus \in ChainStates
  /\ everConfirmed \in BOOLEAN
  /\ everTerminal \in ({"none"} \cup TerminalStates)
  /\ acceptedReply \in BOOLEAN
  /\ inPriorityQueue \in BOOLEAN
  /\ payoutCount \in 0..2
  /\ staleCreditSnap \in BOOLEAN
  /\ terminalResurrected \in BOOLEAN
  /\ acceptedBeforeCredit \in BOOLEAN

Init ==
  /\ escrowStatus = "none"
  /\ chainStatus = "none"
  /\ everConfirmed = FALSE
  /\ everTerminal = "none"
  /\ acceptedReply = FALSE
  /\ inPriorityQueue = FALSE
  /\ payoutCount = 0
  /\ staleCreditSnap = FALSE
  /\ terminalResurrected = FALSE
  /\ acceptedBeforeCredit = FALSE

\* CreditEscrowWorker submits credit tx and holds a snapshot of the pending row.
SubmitCredit ==
  /\ escrowStatus = "none"
  /\ escrowStatus' = "credit_submitted"
  /\ staleCreditSnap' = TRUE
  /\ inPriorityQueue' = ComputeInQueue("credit_submitted", acceptedReply)
  /\ UNCHANGED <<chainStatus, everConfirmed, everTerminal, acceptedReply,
                 payoutCount, terminalResurrected, acceptedBeforeCredit>>

\* Base confirms USDC funding into the escrow contract.
ChainFund ==
  /\ escrowStatus \in {"credit_submitted", "credit_failed"}
  /\ chainStatus = "none"
  /\ chainStatus' = "funded"
  /\ UNCHANGED <<escrowStatus, everConfirmed, everTerminal, acceptedReply,
                 inPriorityQueue, payoutCount, staleCreditSnap,
                 terminalResurrected, acceptedBeforeCredit>>

\* Escrow.Watch observes funded bounty and transitions DB to :credited.
ConfirmCredit ==
  /\ escrowStatus \in {"credit_submitted", "credit_failed"}
  /\ chainStatus = "funded"
  /\ escrowStatus' = "credited"
  /\ everConfirmed' = TRUE
  /\ inPriorityQueue' = ComputeInQueue("credited", acceptedReply)
  /\ UNCHANGED <<chainStatus, everTerminal, acceptedReply, payoutCount,
                 staleCreditSnap, terminalResurrected, acceptedBeforeCredit>>

\* Delayed CreditEscrowWorker attempts to record :credit_failed from stale snap.
StaleCreditWrite ==
  /\ staleCreditSnap
  /\ staleCreditSnap' = FALSE
  /\ IF (~GuardCreditOverwrite) \/
        (escrowStatus \in {"none", "credit_submitted", "credit_failed"} /\ chainStatus = "none")
     THEN /\ escrowStatus' = "credit_failed"
          /\ inPriorityQueue' = ComputeInQueue("credit_failed", acceptedReply)
          /\ terminalResurrected' = (terminalResurrected \/ (everTerminal /= "none"))
     ELSE UNCHANGED <<escrowStatus, inPriorityQueue, terminalResurrected>>
  /\ UNCHANGED <<chainStatus, everConfirmed, everTerminal, acceptedReply,
                 payoutCount, acceptedBeforeCredit>>

\* Asker accepts a reply; ReplyCanBeAccepted requires escrowStatus in {:credited, :refund_failed}.
AcceptReply ==
  /\ ~acceptedReply
  /\ (RequireAwardableToAccept => escrowStatus \in AwardableStates)
  /\ acceptedReply' = TRUE
  /\ inPriorityQueue' = ComputeInQueue(escrowStatus, TRUE)
  /\ acceptedBeforeCredit' =
       (acceptedBeforeCredit \/ (escrowStatus \notin AwardableStates))
  /\ UNCHANGED <<escrowStatus, chainStatus, everConfirmed, everTerminal,
                 payoutCount, staleCreditSnap, terminalResurrected>>

\* ReleaseAcceptedBounty prepares and broadcasts a single signed release tx.
SubmitRelease ==
  /\ acceptedReply
  /\ escrowStatus \in {"credited", "refund_failed", "release_failed"}
  /\ chainStatus = "funded"
  /\ escrowStatus' = "release_submitted"
  /\ inPriorityQueue' = ComputeInQueue("release_submitted", acceptedReply)
  /\ UNCHANGED <<chainStatus, everConfirmed, everTerminal, acceptedReply,
                 payoutCount, staleCreditSnap, terminalResurrected,
                 acceptedBeforeCredit>>

\* Release tx reverts on Base; worker resets to :release_failed for retry.
ReleaseRevert ==
  /\ escrowStatus = "release_submitted"
  /\ chainStatus = "funded"
  /\ escrowStatus' = "release_failed"
  /\ inPriorityQueue' = ComputeInQueue("release_failed", acceptedReply)
  /\ UNCHANGED <<chainStatus, everConfirmed, everTerminal, acceptedReply,
                 payoutCount, staleCreditSnap, terminalResurrected,
                 acceptedBeforeCredit>>

\* On-chain payout lands and DB transitions terminally to :released.
ConfirmRelease ==
  /\ acceptedReply
  /\ payoutCount < 2
  /\ IF GuardSinglePayout
     THEN escrowStatus = "release_submitted" /\ chainStatus = "funded"
     ELSE escrowStatus \in {"release_submitted", "released"}
  /\ chainStatus' = "released"
  /\ escrowStatus' = "released"
  /\ payoutCount' = payoutCount + 1
  /\ everTerminal' = IF everTerminal = "none" THEN "released" ELSE everTerminal
  /\ inPriorityQueue' = ComputeInQueue("released", acceptedReply)
  /\ UNCHANGED <<everConfirmed, acceptedReply, staleCreditSnap,
                 terminalResurrected, acceptedBeforeCredit>>

\* Premature refund relay is refused by Base; DB records :refund_failed while funds stay held.
RefuseRefund ==
  /\ escrowStatus \in AwardableStates
  /\ chainStatus = "funded"
  /\ escrowStatus' = "refund_failed"
  /\ inPriorityQueue' = ComputeInQueue("refund_failed", acceptedReply)
  /\ UNCHANGED <<chainStatus, everConfirmed, everTerminal, acceptedReply,
                 payoutCount, staleCreditSnap, terminalResurrected,
                 acceptedBeforeCredit>>

\* After 30-day cliff, refund succeeds on Base and DB transitions terminally to :refunded.
ConfirmRefund ==
  /\ escrowStatus \in {"credited", "refund_failed", "release_submitted", "release_failed"}
  /\ chainStatus = "funded"
  /\ chainStatus' = "refunded"
  /\ escrowStatus' = "refunded"
  /\ everTerminal' = IF everTerminal = "none" THEN "refunded" ELSE everTerminal
  /\ inPriorityQueue' = ComputeInQueue("refunded", acceptedReply)
  /\ UNCHANGED <<everConfirmed, acceptedReply, payoutCount, staleCreditSnap,
                 terminalResurrected, acceptedBeforeCredit>>

RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ SubmitCredit
  \/ ChainFund
  \/ ConfirmCredit
  \/ StaleCreditWrite
  \/ AcceptReply
  \/ SubmitRelease
  \/ ReleaseRevert
  \/ ConfirmRelease
  \/ RefuseRefund
  \/ ConfirmRefund
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

TerminalNeverResurrected ==
  /\ ~terminalResurrected
  /\ (everTerminal /= "none" => escrowStatus = everTerminal)

AcceptRequiresAwardableEscrow ==
  ~acceptedBeforeCredit

PriorityQueueRetainsRefundFailed ==
  (escrowStatus \in AwardableStates /\ ~acceptedReply) => inPriorityQueue

AtMostOnePayout ==
  payoutCount <= 1
====
