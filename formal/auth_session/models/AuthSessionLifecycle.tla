---- MODULE AuthSessionLifecycle ----
(***************************************************************************)
(* Regents browser session authority & ETS lease cache state machine.      *)
(*                                                                         *)
(* Models `Regents.Account.Accounts.SessionAuthority`, `VerifiedSession`,  *)
(* `:regents_session_lease_cache` (with Dekker `:cache_epoch` fence), and  *)
(* `transact_exact/2` profile writes under concurrent HTTP/LiveView races: *)
(*   - stale inflight lease reader racing `revoke/1` or wallet drop        *)
(*   - cross-account sign-in attempting to reuse an existing lineage       *)
(*   - 30-day lapsed sign-in racing `advance` or profile write             *)
(*   - unfenced profile write committing after revocation or gen bump      *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce each bug class:    *)
(*   EnforceEpochFence     = FALSE -> violates NoStaleLeaseAfterRevoke     *)
(*   RequireRevokeOnSwitch = FALSE -> violates NoCrossAccountLineageReuse  *)
(*   CheckLapse            = FALSE -> violates NoLapsedAdvanceOrWrite      *)
(*   EnforceExactWrite     = FALSE -> violates NoPostRevocationWrite       *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  EnforceEpochFence,
  RequireRevokeOnSwitch,
  CheckLapse,
  EnforceExactWrite

MAX_GEN == 3
MAX_EPOCH == 4
Accounts == {"A", "B"}
RowStates == {"absent", "unbound", "bound", "revoked"}

VARIABLES
  rowState,                \* durable SessionAuthority row state
  gen,                     \* monotonic session generation (0..MAX_GEN)
  account,                 \* bound human account ("none" | "A" | "B")
  firstBoundAccount,       \* ghost: first account ever bound to this lineage
  lapsed,                  \* TRUE once 30d elapsed since signed_in_at
  walletPresent,           \* TRUE while verified wallet evidence holds
  cacheEpoch,              \* Dekker fence counter in :regents_session_lease_cache
  cachedLease,             \* account currently cached in ETS ("none" | "A" | "B")
  readerState,             \* inflight leased_account reader ("idle" | "loaded")
  readerAccount,           \* account loaded by inflight reader before fence check
  readerEpoch,             \* cache_epoch read before DB lookup
  writerPending,           \* inflight profile writer holding a claim snapshot
  writerSnapGen,           \* generation captured by inflight profile writer
  crossAccountReused,      \* ghost: TRUE if bound lineage switched without revoke
  lapsedActionOccurred,    \* ghost: TRUE if advance/write succeeded while lapsed
  postRevokeWriteOccurred  \* ghost: TRUE if write succeeded after revoke/stale gen

vars == <<
  rowState, gen, account, firstBoundAccount, lapsed, walletPresent,
  cacheEpoch, cachedLease, readerState, readerAccount, readerEpoch,
  writerPending, writerSnapGen, crossAccountReused,
  lapsedActionOccurred, postRevokeWriteOccurred
>>

TypeOK ==
  /\ rowState \in RowStates
  /\ gen \in 0..MAX_GEN
  /\ account \in ({"none"} \cup Accounts)
  /\ firstBoundAccount \in ({"none"} \cup Accounts)
  /\ lapsed \in BOOLEAN
  /\ walletPresent \in BOOLEAN
  /\ cacheEpoch \in 0..MAX_EPOCH
  /\ cachedLease \in ({"none"} \cup Accounts)
  /\ readerState \in {"idle", "loaded"}
  /\ readerAccount \in ({"none"} \cup Accounts)
  /\ readerEpoch \in 0..MAX_EPOCH
  /\ writerPending \in BOOLEAN
  /\ writerSnapGen \in 0..MAX_GEN
  /\ crossAccountReused \in BOOLEAN
  /\ lapsedActionOccurred \in BOOLEAN
  /\ postRevokeWriteOccurred \in BOOLEAN

Init ==
  /\ rowState = "absent"
  /\ gen = 0
  /\ account = "none"
  /\ firstBoundAccount = "none"
  /\ lapsed = FALSE
  /\ walletPresent = TRUE
  /\ cacheEpoch = 0
  /\ cachedLease = "none"
  /\ readerState = "idle"
  /\ readerAccount = "none"
  /\ readerEpoch = 0
  /\ writerPending = FALSE
  /\ writerSnapGen = 0
  /\ crossAccountReused = FALSE
  /\ lapsedActionOccurred = FALSE
  /\ postRevokeWriteOccurred = FALSE

\* /auth/csrf commits an unbound generation-0 row.
Bootstrap ==
  /\ rowState = "absent"
  /\ rowState' = "unbound"
  /\ gen' = 0
  /\ UNCHANGED <<account, firstBoundAccount, lapsed, walletPresent,
                 cacheEpoch, cachedLease, readerState, readerAccount, readerEpoch,
                 writerPending, writerSnapGen, crossAccountReused,
                 lapsedActionOccurred, postRevokeWriteOccurred>>

\* Verified sign-in binds generation-0 lineage to acc and advances gen -> 1.
Bind(acc) ==
  /\ rowState = "unbound"
  /\ gen = 0
  /\ walletPresent
  /\ rowState' = "bound"
  /\ gen' = 1
  /\ account' = acc
  /\ firstBoundAccount' = acc
  /\ lapsed' = FALSE
  /\ UNCHANGED <<walletPresent, cacheEpoch, cachedLease, readerState,
                 readerAccount, readerEpoch, writerPending, writerSnapGen,
                 crossAccountReused, lapsedActionOccurred, postRevokeWriteOccurred>>

\* Same-account refresh advances generation once and evicts stale ETS lease.
Refresh(acc) ==
  /\ rowState = "bound"
  /\ account = acc
  /\ gen < MAX_GEN
  /\ cacheEpoch < MAX_EPOCH
  /\ (CheckLapse => ~lapsed)
  /\ gen' = gen + 1
  /\ cachedLease' = "none"
  /\ cacheEpoch' = cacheEpoch + 1
  /\ lapsedActionOccurred' = (lapsedActionOccurred \/ lapsed)
  /\ UNCHANGED <<rowState, account, firstBoundAccount, lapsed, walletPresent,
                 readerState, readerAccount, readerEpoch, writerPending,
                 writerSnapGen, crossAccountReused, postRevokeWriteOccurred>>

\* Reaching MAX_GEN terminates the lineage cleanly instead of wrapping.
ExhaustGen ==
  /\ rowState = "bound"
  /\ gen = MAX_GEN
  /\ cacheEpoch < MAX_EPOCH
  /\ rowState' = "revoked"
  /\ cachedLease' = "none"
  /\ cacheEpoch' = cacheEpoch + 1
  /\ UNCHANGED <<gen, account, firstBoundAccount, lapsed, walletPresent,
                 readerState, readerAccount, readerEpoch, writerPending,
                 writerSnapGen, crossAccountReused, lapsedActionOccurred,
                 postRevokeWriteOccurred>>

\* Sign-in for a different account must revoke this lineage (two-step cutover).
SwitchAccount(acc) ==
  /\ rowState = "bound"
  /\ acc /= account
  /\ cacheEpoch < MAX_EPOCH
  /\ cachedLease' = "none"
  /\ cacheEpoch' = cacheEpoch + 1
  /\ IF RequireRevokeOnSwitch
     THEN /\ rowState' = "revoked"
          /\ UNCHANGED <<gen, account, crossAccountReused>>
     ELSE /\ rowState' = "bound"
          /\ account' = acc
          /\ gen' = IF gen < MAX_GEN THEN gen + 1 ELSE gen
          /\ crossAccountReused' = TRUE
  /\ UNCHANGED <<firstBoundAccount, lapsed, walletPresent, readerState,
                 readerAccount, readerEpoch, writerPending, writerSnapGen,
                 lapsedActionOccurred, postRevokeWriteOccurred>>

\* 30-day sign-in window elapses; cached lease TTL expires at the same boundary.
ClockLapse ==
  /\ rowState = "bound"
  /\ ~lapsed
  /\ lapsed' = TRUE
  /\ cachedLease' = "none"
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, walletPresent,
                 cacheEpoch, readerState, readerAccount, readerEpoch,
                 writerPending, writerSnapGen, crossAccountReused,
                 lapsedActionOccurred, postRevokeWriteOccurred>>

\* Verified wallet evidence disappears; invalidate_account/1 bumps epoch & evicts.
InvalidateWallet ==
  /\ walletPresent
  /\ cacheEpoch < MAX_EPOCH
  /\ walletPresent' = FALSE
  /\ cachedLease' = "none"
  /\ cacheEpoch' = cacheEpoch + 1
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, lapsed,
                 readerState, readerAccount, readerEpoch, writerPending,
                 writerSnapGen, crossAccountReused, lapsedActionOccurred,
                 postRevokeWriteOccurred>>

\* Terminal logout revocation; invalidate_lineage/1 bumps epoch & evicts ETS.
Revoke ==
  /\ rowState \in {"unbound", "bound"}
  /\ cacheEpoch < MAX_EPOCH
  /\ rowState' = "revoked"
  /\ cachedLease' = "none"
  /\ cacheEpoch' = cacheEpoch + 1
  /\ UNCHANGED <<gen, account, firstBoundAccount, lapsed, walletPresent,
                 readerState, readerAccount, readerEpoch, writerPending,
                 writerSnapGen, crossAccountReused, lapsedActionOccurred,
                 postRevokeWriteOccurred>>

\* Mounted LiveView misses ETS cache, snapshots cacheEpoch, and reads live DB row.
StartLeaseRead ==
  /\ rowState = "bound"
  /\ ~lapsed
  /\ walletPresent
  /\ readerState = "idle"
  /\ readerState' = "loaded"
  /\ readerAccount' = account
  /\ readerEpoch' = cacheEpoch
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, lapsed, walletPresent,
                 cacheEpoch, cachedLease, writerPending, writerSnapGen,
                 crossAccountReused, lapsedActionOccurred, postRevokeWriteOccurred>>

\* Inflight reader finishes and attempts write_fenced_lease/5 into ETS.
FinishLeaseRead ==
  /\ readerState = "loaded"
  /\ readerState' = "idle"
  /\ readerAccount' = "none"
  /\ IF (~EnforceEpochFence) \/ (cacheEpoch = readerEpoch /\ ~lapsed)
     THEN cachedLease' = readerAccount
     ELSE UNCHANGED cachedLease
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, lapsed, walletPresent,
                 cacheEpoch, readerEpoch, writerPending, writerSnapGen,
                 crossAccountReused, lapsedActionOccurred, postRevokeWriteOccurred>>

\* Caller snapshots an active claim generation before issuing a profile write.
StartProfileWrite ==
  /\ rowState = "bound"
  /\ ~writerPending
  /\ writerPending' = TRUE
  /\ writerSnapGen' = gen
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, lapsed, walletPresent,
                 cacheEpoch, cachedLease, readerState, readerAccount, readerEpoch,
                 crossAccountReused, lapsedActionOccurred, postRevokeWriteOccurred>>

\* transact_exact/2 locks the row FOR UPDATE and re-validates exact live state.
CommitProfileWrite ==
  /\ writerPending
  /\ writerPending' = FALSE
  /\ LET exactLive == (rowState = "bound") /\ (gen = writerSnapGen) /\ walletPresent
         exactOk == (~EnforceExactWrite) \/ exactLive
         lapseOk == (~CheckLapse) \/ (~lapsed)
     IN IF exactOk /\ lapseOk
        THEN /\ postRevokeWriteOccurred' = (postRevokeWriteOccurred \/ ~exactLive)
             /\ lapsedActionOccurred' = (lapsedActionOccurred \/ lapsed)
        ELSE UNCHANGED <<postRevokeWriteOccurred, lapsedActionOccurred>>
  /\ UNCHANGED <<rowState, gen, account, firstBoundAccount, lapsed, walletPresent,
                 cacheEpoch, cachedLease, readerState, readerAccount, readerEpoch,
                 writerSnapGen, crossAccountReused>>

\* Refused invalid request (401/403/stale_authority) leaves state untouched.
RejectNoOp ==
  UNCHANGED vars

\* The gateway reads the committed revocation on a database notice. Closing the
\* idle connection does not change the authoritative session or its lease.
GatewayObservesRevocation ==
  /\ rowState = "revoked"
  /\ UNCHANGED vars

Next ==
  \/ Bootstrap
  \/ \E acc \in Accounts : Bind(acc)
  \/ \E acc \in Accounts : Refresh(acc)
  \/ ExhaustGen
  \/ \E acc \in Accounts : SwitchAccount(acc)
  \/ ClockLapse
  \/ InvalidateWallet
  \/ Revoke
  \/ GatewayObservesRevocation
  \/ StartLeaseRead
  \/ FinishLeaseRead
  \/ StartProfileWrite
  \/ CommitProfileWrite
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

NoStaleLeaseAfterRevoke ==
  (rowState = "revoked" \/ ~walletPresent) => cachedLease = "none"

NoCrossAccountLineageReuse ==
  /\ ~crossAccountReused
  /\ (firstBoundAccount /= "none" => account = firstBoundAccount)

NoLapsedAdvanceOrWrite ==
  ~lapsedActionOccurred

NoPostRevocationWrite ==
  ~postRevokeWriteOccurred
====
