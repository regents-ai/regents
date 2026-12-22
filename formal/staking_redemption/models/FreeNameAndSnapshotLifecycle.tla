---- MODULE FreeNameAndSnapshotLifecycle ----
(***************************************************************************)
(* Regents free-name claim & staking ProtocolReading snapshot state machine.*)
(*                                                                         *)
(* Models:                                                                 *)
(*   1. `Regents.Account.Names.Changes.ClaimFree` + `Allowance`            *)
(*      (`pg_advisory_xact_lock` per label, atomic `free_mints_used <      *)
(*       snapshot_total`, and `RegentAgents.RequirePairing` active check). *)
(*   2. `Regents.Stake.ProtocolReading` + `SnapshotRefresh`                *)
(*      (monotonic block head check, `optimistic_lock(:revision)`, and     *)
(*       900s stale-price eviction via `Facts.fresh_price?/2` on quote     *)
(*       fallback without altering block/revision monotonicity).           *)
(*                                                                         *)
(* Toggle the three boolean guard constants to reproduce each bug class:   *)
(*   UseAdvisoryLock       = FALSE -> violates UniqueLabelClaim            *)
(*   AtomicAllowanceSpend  = FALSE -> violates NoAllowanceOverspend        *)
(*   EnforceMonotonicBlock = FALSE -> violates MonotonicBlockHead          *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  UseAdvisoryLock,
  AtomicAllowanceSpend,
  EnforceMonotonicBlock

ALLOWANCE_TOTAL == 2
MAX_BLOCK == 2
MAX_REV == 3
Labels == {"alpha", "beta", "gamma"}
Claimers == {"C1", "C2"}
Refreshers == {"R1", "R2"}

VARIABLES
  allowanceUsed,        \* Allowance.free_mints_used (must stay <= ALLOWANCE_TOTAL)
  pairingActive,        \* active pairing check for agent claimers
  labelClaims,          \* count of claims persisted per label (must stay <= 1)
  labelLock,            \* per-label Postgres advisory xact lock holder
  claimerState,         \* per-claimer phase ("idle" | "checked")
  claimerLabel,         \* label being claimed by each claimer
  blockHead,            \* persisted ProtocolReading block_number
  readingRev,           \* ProtocolReading optimistic lock revision
  refreshSnapRev,       \* revision snapshotted by concurrent SnapshotRefresh workers
  refreshObservedBlock, \* block_number returned by RPC (may lag behind blockHead)
  blockRegressed        \* ghost: TRUE if ProtocolReading ever rolled back blockHead

vars == <<
  allowanceUsed, pairingActive, labelClaims, labelLock,
  claimerState, claimerLabel, blockHead, readingRev,
  refreshSnapRev, refreshObservedBlock, blockRegressed
>>

TypeOK ==
  /\ allowanceUsed \in 0..3
  /\ pairingActive \in BOOLEAN
  /\ labelClaims \in [Labels -> 0..2]
  /\ labelLock \in [Labels -> ({"none"} \cup Claimers)]
  /\ claimerState \in [Claimers -> {"idle", "checked"}]
  /\ claimerLabel \in [Claimers -> ({"none"} \cup Labels)]
  /\ blockHead \in 0..MAX_BLOCK
  /\ readingRev \in 1..MAX_REV
  /\ refreshSnapRev \in [Refreshers -> 0..MAX_REV]
  /\ refreshObservedBlock \in [Refreshers -> 0..MAX_BLOCK]
  /\ blockRegressed \in BOOLEAN

Init ==
  /\ allowanceUsed = 0
  /\ pairingActive = TRUE
  /\ labelClaims = [l \in Labels |-> 0]
  /\ labelLock = [l \in Labels |-> "none"]
  /\ claimerState = [c \in Claimers |-> "idle"]
  /\ claimerLabel = [c \in Claimers |-> "none"]
  /\ blockHead = 0
  /\ readingRev = 1
  /\ refreshSnapRev = [r \in Refreshers |-> 0]
  /\ refreshObservedBlock = [r \in Refreshers |-> 0]
  /\ blockRegressed = FALSE

\* Agent pairing is revoked; subsequent commits must refuse to spend allowance.
RevokePairing ==
  /\ pairingActive
  /\ pairingActive' = FALSE
  /\ UNCHANGED <<allowanceUsed, labelClaims, labelLock, claimerState,
                 claimerLabel, blockHead, readingRev, refreshSnapRev,
                 refreshObservedBlock, blockRegressed>>

\* Claimer checks label availability and allowance; acquires per-label advisory lock if enabled.
StartClaim(c, lbl) ==
  /\ claimerState[c] = "idle"
  /\ pairingActive
  /\ labelClaims[lbl] = 0
  /\ allowanceUsed < ALLOWANCE_TOTAL
  /\ (UseAdvisoryLock => labelLock[lbl] = "none")
  /\ claimerState' = [claimerState EXCEPT ![c] = "checked"]
  /\ claimerLabel' = [claimerLabel EXCEPT ![c] = lbl]
  /\ labelLock' =
       IF UseAdvisoryLock
       THEN [labelLock EXCEPT ![lbl] = c]
       ELSE labelLock
  /\ UNCHANGED <<allowanceUsed, pairingActive, labelClaims, blockHead,
                 readingRev, refreshSnapRev, refreshObservedBlock, blockRegressed>>

\* Claimer commits label claim + atomic Allowance.use_free_claim update, releasing lock.
CommitClaim(c) ==
  /\ claimerState[c] = "checked"
  /\ LET lbl == claimerLabel[c]
         allowanceOk == (~AtomicAllowanceSpend) \/ (allowanceUsed < ALLOWANCE_TOTAL)
         canPersist == pairingActive /\ allowanceOk /\ allowanceUsed < 3 /\ labelClaims[lbl] < 2
     IN /\ claimerState' = [claimerState EXCEPT ![c] = "idle"]
        /\ claimerLabel' = [claimerLabel EXCEPT ![c] = "none"]
        /\ labelLock' =
             IF labelLock[lbl] = c
             THEN [labelLock EXCEPT ![lbl] = "none"]
             ELSE labelLock
        /\ IF canPersist
           THEN /\ allowanceUsed' = allowanceUsed + 1
                /\ labelClaims' = [labelClaims EXCEPT ![lbl] = @ + 1]
           ELSE UNCHANGED <<allowanceUsed, labelClaims>>
  /\ UNCHANGED <<pairingActive, blockHead, readingRev, refreshSnapRev,
                 refreshObservedBlock, blockRegressed>>

\* SnapshotRefresh reads current ProtocolReading revision and fetches RPC block `blk`.
StartRefresh(r, blk) ==
  /\ refreshSnapRev[r] = 0
  /\ readingRev < MAX_REV
  /\ refreshSnapRev' = [refreshSnapRev EXCEPT ![r] = readingRev]
  /\ refreshObservedBlock' = [refreshObservedBlock EXCEPT ![r] = blk]
  /\ UNCHANGED <<allowanceUsed, pairingActive, labelClaims, labelLock,
                 claimerState, claimerLabel, blockHead, readingRev, blockRegressed>>

\* SnapshotRefresh commits via forward/2 monotonic guard + optimistic_lock(:revision).
CommitRefresh(r) ==
  /\ refreshSnapRev[r] > 0
  /\ LET blk == refreshObservedBlock[r]
         revOk == (refreshSnapRev[r] = readingRev) /\ (readingRev < MAX_REV)
         blockOk == (~EnforceMonotonicBlock) \/ (blk >= blockHead)
     IN /\ refreshSnapRev' = [refreshSnapRev EXCEPT ![r] = 0]
        /\ refreshObservedBlock' = [refreshObservedBlock EXCEPT ![r] = 0]
        /\ IF revOk /\ blockOk
           THEN /\ blockHead' = blk
                /\ readingRev' = readingRev + 1
                /\ blockRegressed' = (blockRegressed \/ (blk < blockHead))
           ELSE UNCHANGED <<blockHead, readingRev, blockRegressed>>
  /\ UNCHANGED <<allowanceUsed, pairingActive, labelClaims, labelLock,
                 claimerState, claimerLabel>>

\* Refused claim or stale optimistic-lock refresh leaves state unchanged.
RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ RevokePairing
  \/ \E c \in Claimers, lbl \in Labels : StartClaim(c, lbl)
  \/ \E c \in Claimers : CommitClaim(c)
  \/ \E r \in Refreshers, blk \in 1..MAX_BLOCK : StartRefresh(r, blk)
  \/ \E r \in Refreshers : CommitRefresh(r)
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

UniqueLabelClaim ==
  \A l \in Labels : labelClaims[l] <= 1

NoAllowanceOverspend ==
  allowanceUsed <= ALLOWANCE_TOTAL

MonotonicBlockHead ==
  ~blockRegressed
====
