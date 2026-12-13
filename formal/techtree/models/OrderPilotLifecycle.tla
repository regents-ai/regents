---- MODULE OrderPilotLifecycle ----
(***************************************************************************)
(* Techtree Uplift Factory managed pilot & skills-promo order lifecycle.   *)
(*                                                                         *)
(* Complements the signed `OrderLifecycle.tla` (kept byte-identical for    *)
(* its hybrid Ed25519+ML-DSA-65 proof bundle in `priv/techtree/`).         *)
(* Models `Regents.Techtree.Factory.Order` pilot intake, dual-approval     *)
(* start gate (`approve_pilot_payment` + `approve_pilot_materials`, reset  *)
(* on `save_pilot_materials`), founder review handoff (`stage_pilot` ->    *)
(* `release_pilot`), closed-state refund guards (`record_pilot_refund` /    *)
(* `record_skills_promo_refund`), and founder-initiated manual promo        *)
(* refunds (`issue_manual_refund`, atomic cancel + single-refund guard),   *)
(* and atomic `always_atomic?: true` x402 order completion/cancel guards   *)
(* (`complete_x402_skills_order`, `cancel_unsettled_x402_order`).          *)
(*                                                                         *)
(* Toggle the two boolean guard constants to reproduce each bug class:     *)
(*   EnforceRefundClosedState = FALSE -> violates RefundOnlyWhenClosedAndPaid *)
(*   EnforceStartApproval     = FALSE -> violates StartRequiresApprovals   *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  EnforceRefundClosedState,
  EnforceStartApproval

States == {
  "intake", "awaiting_payment", "paid", "running",
  "review", "delivered", "failed", "cancelled", "expired"
}
ClosedStates == {"delivered", "failed", "cancelled", "expired"}

VARIABLES
  orderState,                \* current AshStateMachine state of the pilot order
  paid,                      \* TRUE once payment receipt is recorded
  paymentApproved,           \* TRUE once founder approved verified payment
  materialsApproved,         \* TRUE once founder approved current material_sha256
  started,                   \* TRUE once start_pilot froze runbook & set started_at
  refundDue,                 \* TRUE when failure/cancellation/diagnostic refund owed
  refundCount,               \* count of recorded refunds (<= 1)
  deliveredCount,            \* count of delivered projects (<= 1)
  disputed,                  \* TRUE once a Stripe dispute/chargeback is open
  autoReleasedWhileDisputed, \* ghost: TRUE if SelfServeAutoRelease fired while disputed
  refundedWhileActiveOrUnpaid, \* ghost: TRUE if refund recorded on open or unpaid order
  startedUnapproved          \* ghost: TRUE if start_pilot ran without both approvals

vars == <<
  orderState, paid, paymentApproved, materialsApproved, started,
  refundDue, refundCount, deliveredCount, disputed, autoReleasedWhileDisputed,
  refundedWhileActiveOrUnpaid, startedUnapproved
>>

TypeOK ==
  /\ orderState \in States
  /\ paid \in BOOLEAN
  /\ paymentApproved \in BOOLEAN
  /\ materialsApproved \in BOOLEAN
  /\ started \in BOOLEAN
  /\ refundDue \in BOOLEAN
  /\ refundCount \in 0..2
  /\ deliveredCount \in 0..2
  /\ disputed \in BOOLEAN
  /\ autoReleasedWhileDisputed \in BOOLEAN
  /\ refundedWhileActiveOrUnpaid \in BOOLEAN
  /\ startedUnapproved \in BOOLEAN

Init ==
  /\ orderState = "intake"
  /\ paid = FALSE
  /\ paymentApproved = FALSE
  /\ materialsApproved = FALSE
  /\ started = FALSE
  /\ refundDue = FALSE
  /\ refundCount = 0
  /\ deliveredCount = 0
  /\ disputed = FALSE
  /\ autoReleasedWhileDisputed = FALSE
  /\ refundedWhileActiveOrUnpaid = FALSE
  /\ startedUnapproved = FALSE

SendInvoice ==
  /\ orderState = "intake"
  /\ orderState' = "awaiting_payment"
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

RecordPayment ==
  /\ orderState = "awaiting_payment"
  /\ ~paid
  /\ paid' = TRUE
  /\ UNCHANGED <<orderState, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

CancelUnpaid ==
  /\ orderState \in {"intake", "awaiting_payment"}
  /\ ~paid
  /\ orderState' = "cancelled"
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

ExpireSelfServeReservation ==
  /\ orderState = "awaiting_payment"
  /\ ~paid
  /\ orderState' = "expired"
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

RecordCancelledPayment ==
  /\ orderState \in {"cancelled", "expired"}
  /\ ~paid
  /\ paid' = TRUE
  /\ refundDue' = TRUE
  /\ UNCHANGED <<orderState, paymentApproved, materialsApproved, started,
                 refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

DisputeOrder ==
  /\ paid
  /\ ~disputed
  /\ disputed' = TRUE
  /\ UNCHANGED <<orderState, paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

ApprovePayment ==
  /\ orderState \in {"awaiting_payment", "paid"}
  /\ ~started
  /\ paid
  /\ ~paymentApproved
  /\ paymentApproved' = TRUE
  /\ UNCHANGED <<orderState, paid, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

ApproveMaterials ==
  /\ orderState \in {"awaiting_payment", "paid"}
  /\ ~started
  /\ ~materialsApproved
  /\ materialsApproved' = TRUE
  /\ UNCHANGED <<orderState, paid, paymentApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

\* Uploading replacement materials clears prior materials_approved_at atomically.
ReplaceMaterials ==
  /\ orderState \in {"awaiting_payment", "paid"}
  /\ ~started
  /\ materialsApproved
  /\ materialsApproved' = FALSE
  /\ UNCHANGED <<orderState, paid, paymentApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

\* Founder starts pilot work; requires both payment and current materials approvals.
StartPilot ==
  /\ orderState \in {"awaiting_payment", "paid"}
  /\ ~started
  /\ paid
  /\ (EnforceStartApproval => (paymentApproved /\ materialsApproved))
  /\ orderState' = "paid"
  /\ started' = TRUE
  /\ startedUnapproved' = (startedUnapproved \/ ~(paymentApproved /\ materialsApproved))
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, refundDue,
                 refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid>>

EndPrepaidPilot ==
  /\ orderState \in {"awaiting_payment", "paid"}
  /\ ~started
  /\ paid
  /\ orderState' = "cancelled"
  /\ refundDue' = TRUE
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

Claim ==
  /\ orderState = "paid"
  /\ started
  /\ orderState' = "running"
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

StagePilot ==
  /\ orderState = "running"
  /\ orderState' = "review"
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

FailOrder ==
  /\ orderState \in {"paid", "running"}
  /\ started
  /\ orderState' = "failed"
  /\ refundDue' = TRUE
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundCount, deliveredCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

ReleasePilot ==
  /\ orderState = "review"
  /\ deliveredCount = 0
  /\ orderState' = "delivered"
  /\ deliveredCount' = 1
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, disputed,
                 autoReleasedWhileDisputed, refundedWhileActiveOrUnpaid, startedUnapproved>>

AutoReleaseSelfServe ==
  /\ orderState = "review"
  /\ deliveredCount = 0
  /\ ~disputed
  /\ orderState' = "delivered"
  /\ deliveredCount' = 1
  /\ autoReleasedWhileDisputed' = (autoReleasedWhileDisputed \/ disputed)
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundDue, refundCount, disputed,
                 refundedWhileActiveOrUnpaid, startedUnapproved>>

ReleasePilotWithRefund ==
  /\ orderState = "review"
  /\ deliveredCount = 0
  /\ orderState' = "delivered"
  /\ deliveredCount' = 1
  /\ refundDue' = TRUE
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 refundCount, disputed, autoReleasedWhileDisputed,
                 refundedWhileActiveOrUnpaid, startedUnapproved>>

\* Refund may only be recorded once, on a paid order in a closed state.
RecordRefund ==
  /\ refundCount = 0
  /\ paid
  /\ (EnforceRefundClosedState => (orderState \in ClosedStates /\ refundDue))
  /\ refundCount' = 1
  /\ refundedWhileActiveOrUnpaid' =
       (refundedWhileActiveOrUnpaid \/ (orderState \notin ClosedStates) \/ ~paid)
  /\ UNCHANGED <<orderState, paid, paymentApproved, materialsApproved, started,
                 refundDue, deliveredCount, disputed,
                 autoReleasedWhileDisputed, startedUnapproved>>

\* Founder-initiated manual promo refund (`issue_manual_refund` with `cancel_job: true`):
\* Atomically closes an open paid order into `"cancelled"` and records the single refund
\* (`refundCount: 0 -> 1`), preserving `RefundOnlyWhenClosedAndPaid` and blocking double-refund.
FounderManualRefundAndCancel ==
  /\ refundCount = 0
  /\ paid
  /\ orderState \in {"awaiting_payment", "paid", "running", "review"}
  /\ orderState' = "cancelled"
  /\ refundDue' = TRUE
  /\ refundCount' = 1
  /\ UNCHANGED <<paid, paymentApproved, materialsApproved, started,
                 deliveredCount, disputed, autoReleasedWhileDisputed,
                 refundedWhileActiveOrUnpaid, startedUnapproved>>

RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ SendInvoice
  \/ RecordPayment
  \/ CancelUnpaid
  \/ ExpireSelfServeReservation
  \/ RecordCancelledPayment
  \/ DisputeOrder
  \/ ApprovePayment
  \/ ApproveMaterials
  \/ ReplaceMaterials
  \/ StartPilot
  \/ EndPrepaidPilot
  \/ Claim
  \/ StagePilot
  \/ FailOrder
  \/ ReleasePilot
  \/ AutoReleaseSelfServe
  \/ ReleasePilotWithRefund
  \/ RecordRefund
  \/ FounderManualRefundAndCancel
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

RefundOnlyWhenClosedAndPaid ==
  /\ ~refundedWhileActiveOrUnpaid
  /\ refundCount <= 1

StartRequiresApprovals ==
  ~startedUnapproved

SingleDelivery ==
  deliveredCount <= 1

NoAutoReleaseWhileDisputed ==
  ~autoReleasedWhileDisputed
====
