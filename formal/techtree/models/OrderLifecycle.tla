---- MODULE OrderLifecycle ----
(***************************************************************************)
(* Techtree Uplift Factory order-to-delivery state machine.                *)
(*                                                                         *)
(* Models `Regents.Techtree.Factory.Order`, `FactoryOrdersController`      *)
(* (`OrderBridge`), and `Regents.Techtree.Projects.Project` under          *)
(* concurrent HTTP/Ash operations:                                         *)
(*   - stale `:quoted` cancel racing `:mark_paid`                          *)
(*   - quote expiration racing `:mark_paid`                                *)
(*   - concurrent `POST /claim`                                            *)
(*   - concurrent `POST /deliver` with competing digests (`shaA` / `shaB`) *)
(*     plus idempotent retry on the winning digest                         *)
(*   - cross-lane delivery attempts (`evals` package to `models` order)    *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce the exact live     *)
(* counterexamples found and eliminated during Techtree's hardening pass:  *)
(*   CheckQuoteExpiry = FALSE -> CE3  (accepts payment on expired quote)   *)
(*   LockCancel       = FALSE -> CE2a (stale cancel overwrites :paid)      *)
(*   LockDeliver      = FALSE -> CE2b (double-deliver creates 2 projects)  *)
(*   EnforceLane      = FALSE -> CE1  (cross-lane package hijack)          *)
(*                                                                         *)
(* Read-only insight projection (`get_order_artifacts_for_insight` selects *)
(* `:runbook` for R07 synthesis-mode readers) does not alter transitions.  *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  CheckQuoteExpiry,
  LockCancel,
  LockDeliver,
  EnforceLane

Lanes == {"models", "evals"}
Digests == {"shaA", "shaB"}
Workers == {"A", "B"}
States == {
  "requested", "checking", "quoted", "paid", "running",
  "delivered", "failed", "refused", "expired", "cancelled"
}

VARIABLES
  orderState,       \* current AshStateMachine state of the order row
  orderLane,        \* ordered service lane ("models" or "evals")
  quoteExpired,     \* TRUE once wall-clock passed quote_expires_at
  everPaid,         \* ghost bit: TRUE if mark_paid ever succeeded
  paidWhileExpired, \* ghost bit: TRUE if mark_paid succeeded after expiry
  claimWins,        \* count of successful POST /claim transitions (<= 1)
  projects,         \* count of standing Project rows inserted for this order
  deliveredDigest,  \* winning package sha256 digest ("none" | "shaA" | "shaB")
  deliveredLane,    \* lane inside the persisted Project manifest
  snapCancel,       \* concurrent caller holding a stale :quoted snapshot
  snapDeliver       \* concurrent workers holding a stale :running snapshot

vars == <<
  orderState, orderLane, quoteExpired, everPaid, paidWhileExpired,
  claimWins, projects, deliveredDigest, deliveredLane, snapCancel, snapDeliver
>>

TypeOK ==
  /\ orderState \in States
  /\ orderLane \in Lanes
  /\ quoteExpired \in BOOLEAN
  /\ everPaid \in BOOLEAN
  /\ paidWhileExpired \in BOOLEAN
  /\ claimWins \in 0..2
  /\ projects \in 0..2
  /\ deliveredDigest \in ({"none"} \cup Digests)
  /\ deliveredLane \in ({"none"} \cup Lanes)
  /\ snapCancel \in {"none", "quoted"}
  /\ snapDeliver \in [Workers -> {"none", "running"}]

Init ==
  /\ orderState = "requested"
  /\ orderLane = "models"
  /\ quoteExpired = FALSE
  /\ everPaid = FALSE
  /\ paidWhileExpired = FALSE
  /\ claimWins = 0
  /\ projects = 0
  /\ deliveredDigest = "none"
  /\ deliveredLane = "none"
  /\ snapCancel = "none"
  /\ snapDeliver = [w \in Workers |-> "none"]

Check ==
  /\ orderState = "requested"
  /\ orderState' = "checking"
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane,
                 snapCancel, snapDeliver>>

Quote ==
  /\ orderState \in {"requested", "checking"}
  /\ orderState' = "quoted"
  /\ quoteExpired' = FALSE
  /\ UNCHANGED <<orderLane, everPaid, paidWhileExpired, claimWins, projects,
                 deliveredDigest, deliveredLane, snapCancel, snapDeliver>>

ClockExpire ==
  /\ orderState = "quoted"
  /\ ~quoteExpired
  /\ quoteExpired' = TRUE
  /\ UNCHANGED <<orderState, orderLane, everPaid, paidWhileExpired, claimWins,
                 projects, deliveredDigest, deliveredLane, snapCancel, snapDeliver>>

Expire ==
  /\ orderState = "quoted"
  /\ orderState' = "expired"
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane,
                 snapCancel, snapDeliver>>

Refuse ==
  /\ orderState \in {"requested", "checking"}
  /\ orderState' = "refused"
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane,
                 snapCancel, snapDeliver>>

MarkPaid ==
  /\ orderState = "quoted"
  /\ (CheckQuoteExpiry => ~quoteExpired)
  /\ orderState' = "paid"
  /\ everPaid' = TRUE
  /\ paidWhileExpired' = (paidWhileExpired \/ quoteExpired)
  /\ UNCHANGED <<orderLane, quoteExpired, claimWins, projects,
                 deliveredDigest, deliveredLane, snapCancel, snapDeliver>>

CancelDirect ==
  /\ orderState \in {"requested", "checking", "quoted"}
  /\ orderState' = "cancelled"
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane,
                 snapCancel, snapDeliver>>

\* Snapshot taken by a customer clicking Cancel while the order is :quoted.
TakeCancelSnapshot ==
  /\ orderState = "quoted"
  /\ snapCancel = "none"
  /\ snapCancel' = "quoted"
  /\ UNCHANGED <<orderState, orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane, snapDeliver>>

\* Stale cancel commits: with LockCancel = TRUE, FOR UPDATE re-checks live state.
CommitStaleCancel ==
  /\ snapCancel = "quoted"
  /\ snapCancel' = "none"
  /\ IF (~LockCancel) \/ (orderState \in {"requested", "checking", "quoted"})
     THEN orderState' = "cancelled"
     ELSE orderState' = orderState
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane, snapDeliver>>

Claim ==
  /\ orderState = "paid"
  /\ claimWins < 2
  /\ orderState' = "running"
  /\ claimWins' = claimWins + 1
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 projects, deliveredDigest, deliveredLane, snapCancel, snapDeliver>>

Fail ==
  /\ orderState \in {"paid", "running"}
  /\ orderState' = "failed"
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane,
                 snapCancel, snapDeliver>>

\* Worker w reads the order row while it is :running before delivering.
TakeDeliverSnapshot(w) ==
  /\ orderState = "running"
  /\ snapDeliver[w] = "none"
  /\ snapDeliver' = [snapDeliver EXCEPT ![w] = "running"]
  /\ UNCHANGED <<orderState, orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, projects, deliveredDigest, deliveredLane, snapCancel>>

WorkerDigest(w) == IF w = "A" THEN "shaA" ELSE "shaB"

\* Direct or concurrent delivery of a package for lane `pkgLane` and digest `digest`.
Deliver(w, pkgLane) ==
  /\ snapDeliver[w] = "running"
  /\ (EnforceLane => pkgLane = orderLane)
  /\ projects < 2
  /\ snapDeliver' = [snapDeliver EXCEPT ![w] = "none"]
  /\ IF (~LockDeliver) \/ (orderState \in {"paid", "running"})
     THEN /\ orderState' = "delivered"
          /\ projects' = projects + 1
          /\ deliveredDigest' = WorkerDigest(w)
          /\ deliveredLane' = pkgLane
     ELSE \* Already delivered: idempotent retry or 409 conflict leaves DB state untouched.
          UNCHANGED <<orderState, projects, deliveredDigest, deliveredLane>>
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, snapCancel>>

\* Direct non-raced delivery (used in live trace conformance when no stale snapshot raced).
DeliverDirect(digest, pkgLane) ==
  /\ orderState \in {"paid", "running"}
  /\ (EnforceLane => pkgLane = orderLane)
  /\ projects < 2
  /\ orderState' = "delivered"
  /\ projects' = projects + 1
  /\ deliveredDigest' = digest
  /\ deliveredLane' = pkgLane
  /\ UNCHANGED <<orderLane, quoteExpired, everPaid, paidWhileExpired,
                 claimWins, snapCancel, snapDeliver>>

\* Idempotent retry on an already-delivered order with the exact same digest.
DeliverIdempotent(digest) ==
  /\ orderState = "delivered"
  /\ digest = deliveredDigest
  /\ UNCHANGED vars

\* Rejected invalid action (e.g., 409 claim conflict, 409 deliver digest mismatch, 422 cross-lane).
RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ Check
  \/ Quote
  \/ ClockExpire
  \/ Expire
  \/ Refuse
  \/ MarkPaid
  \/ CancelDirect
  \/ TakeCancelSnapshot
  \/ CommitStaleCancel
  \/ Claim
  \/ Fail
  \/ \E w \in Workers : TakeDeliverSnapshot(w)
  \/ \E w \in Workers, l \in Lanes : Deliver(w, l)
  \/ \E d \in Digests, l \in Lanes : DeliverDirect(d, l)
  \/ \E d \in Digests : DeliverIdempotent(d)
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

PaidOrderNeverCancelled ==
  everPaid => orderState \notin {"cancelled", "expired", "refused"}

PaidQuoteNotExpired ==
  ~paidWhileExpired

AtMostOneClaim ==
  claimWins <= 1

SingleProjectPerOrder ==
  /\ projects <= 1
  /\ (orderState = "delivered" => projects = 1)

ProjectMatchesOrderLane ==
  projects > 0 => deliveredLane = orderLane
====
