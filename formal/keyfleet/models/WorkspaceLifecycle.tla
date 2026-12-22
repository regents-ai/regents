---- MODULE WorkspaceLifecycle ----
(***************************************************************************)
(* Keyfleet fleet visibility, project ownership, takeover/delete authority,*)
(* independent task review, and private-fleet anti-oracle state machine.   *)
(*                                                                         *)
(* Models `Regents.Keyfleet.Projects.Project` (including `NotGeneral` lock *)
(* on `:delete`, `:take_over`, and `:show` keeping canonical `general`     *)
(* public and protected), `Projects.Hold`, `Regents.Keyfleet.Fleets.Fleet`,*)
(* `Fleets.Checks.FleetVisibility`, `Regents.Keyfleet.Graph.Workspace`,    *)
(* and `IndependentReviewer`.                                              *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce each bug class:    *)
(*   EnforceOneActiveProject  = FALSE -> violates AtMostOneActiveProjectPerKey *)
(*   EnforceCreatorDelete     = FALSE -> violates OnlyCreatorDeletesProject    *)
(*   EnforceIndependentReview = FALSE -> violates NoSelfReview                 *)
(*   UniformNotFoundForPrivate= FALSE -> violates NoPrivateFleetOracle         *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  EnforceOneActiveProject,
  EnforceCreatorDelete,
  EnforceIndependentReview,
  UniformNotFoundForPrivate

Keys == {"K1", "K2"}
Projects == {"P1", "P2"}
Visibilities == {"public", "private", "influencer"}
ProjectStates == {"none", "active", "archived", "deleted"}
MAX_ARCHIVED == 5

VARIABLES
  visibility,          \* fleet visibility ("public" | "private" | "influencer")
  projState,           \* [Projects -> ProjectStates]
  projCreator,         \* [Projects -> {"none"} \cup Keys] (created_by_key)
  projHolder,          \* [Projects -> {"none"} \cup Keys] (current holder / takeover_key)
  archivedCount,       \* [Keys -> 0..MAX_ARCHIVED]
  taskSubmitter,       \* Key that submitted the workspace task ("none" | "K1" | "K2")
  taskReviewer,        \* Key that reviewed the submitted task ("none" | "K1" | "K2")
  nonCreatorDeleted,   \* ghost: TRUE if a non-creator Key deleted an archived project
  selfReviewOccurred,  \* ghost: TRUE if taskSubmitter reviewed its own submission
  privateOracleLeaked  \* ghost: TRUE if outsider observed non-404 oracle on private pf_*

vars == <<
  visibility, projState, projCreator, projHolder, archivedCount,
  taskSubmitter, taskReviewer, nonCreatorDeleted,
  selfReviewOccurred, privateOracleLeaked
>>

ActiveCount(k) ==
  (IF projState["P1"] = "active" /\ projHolder["P1"] = k THEN 1 ELSE 0) +
  (IF projState["P2"] = "active" /\ projHolder["P2"] = k THEN 1 ELSE 0)

TypeOK ==
  /\ visibility \in Visibilities
  /\ projState \in [Projects -> ProjectStates]
  /\ projCreator \in [Projects -> ({"none"} \cup Keys)]
  /\ projHolder \in [Projects -> ({"none"} \cup Keys)]
  /\ archivedCount \in [Keys -> 0..MAX_ARCHIVED]
  /\ taskSubmitter \in ({"none"} \cup Keys)
  /\ taskReviewer \in ({"none"} \cup Keys)
  /\ nonCreatorDeleted \in BOOLEAN
  /\ selfReviewOccurred \in BOOLEAN
  /\ privateOracleLeaked \in BOOLEAN

Init ==
  /\ visibility \in Visibilities
  /\ projState = [p \in Projects |-> "none"]
  /\ projCreator = [p \in Projects |-> "none"]
  /\ projHolder = [p \in Projects |-> "none"]
  /\ archivedCount = [k \in Keys |-> 0]
  /\ taskSubmitter = "none"
  /\ taskReviewer = "none"
  /\ nonCreatorDeleted = FALSE
  /\ selfReviewOccurred = FALSE
  /\ privateOracleLeaked = FALSE

\* Key k starts project p; partial unique index enforces <= 1 active project per Key.
StartProject(k, p) ==
  /\ projState[p] = "none"
  /\ (EnforceOneActiveProject => ActiveCount(k) = 0)
  /\ projState' = [projState EXCEPT ![p] = "active"]
  /\ projCreator' = [projCreator EXCEPT ![p] = k]
  /\ projHolder' = [projHolder EXCEPT ![p] = k]
  /\ UNCHANGED <<visibility, archivedCount, taskSubmitter, taskReviewer,
                 nonCreatorDeleted, selfReviewOccurred, privateOracleLeaked>>

\* Key k archives its active project p (bounded by archived_most = 5).
ArchiveProject(k, p) ==
  /\ projState[p] = "active"
  /\ projHolder[p] = k
  /\ archivedCount[k] < MAX_ARCHIVED
  /\ projState' = [projState EXCEPT ![p] = "archived"]
  /\ archivedCount' = [archivedCount EXCEPT ![k] = @ + 1]
  /\ UNCHANGED <<visibility, projCreator, projHolder, taskSubmitter, taskReviewer,
                 nonCreatorDeleted, selfReviewOccurred, privateOracleLeaked>>

\* Key k takes over archived project p; creator stays unchanged, holder becomes k.
TakeOverProject(k, p) ==
  /\ projState[p] = "archived"
  /\ (EnforceOneActiveProject => ActiveCount(k) = 0)
  /\ LET prev == projHolder[p]
     IN /\ projState' = [projState EXCEPT ![p] = "active"]
        /\ projHolder' = [projHolder EXCEPT ![p] = k]
        /\ archivedCount' =
             IF prev \in Keys /\ archivedCount[prev] > 0
             THEN [archivedCount EXCEPT ![prev] = @ - 1]
             ELSE archivedCount
  /\ UNCHANGED <<visibility, projCreator, taskSubmitter, taskReviewer,
                 nonCreatorDeleted, selfReviewOccurred, privateOracleLeaked>>

\* Deleting an archived project requires created_by_key = k (takeover never grants delete).
DeleteProject(k, p) ==
  /\ projState[p] = "archived"
  /\ IF EnforceCreatorDelete
     THEN projCreator[p] = k
     ELSE (projCreator[p] = k \/ projHolder[p] = k)
  /\ LET holder == projHolder[p]
     IN /\ projState' = [projState EXCEPT ![p] = "deleted"]
        /\ archivedCount' =
             IF holder \in Keys /\ archivedCount[holder] > 0
             THEN [archivedCount EXCEPT ![holder] = @ - 1]
             ELSE archivedCount
        /\ nonCreatorDeleted' = (nonCreatorDeleted \/ (projCreator[p] /= k))
  /\ UNCHANGED <<visibility, projCreator, projHolder, taskSubmitter, taskReviewer,
                 selfReviewOccurred, privateOracleLeaked>>

\* Key k submits a task inside an active project.
SubmitTask(k) ==
  /\ taskSubmitter = "none"
  /\ \E p \in Projects : projState[p] = "active"
  /\ taskSubmitter' = k
  /\ UNCHANGED <<visibility, projState, projCreator, projHolder, archivedCount,
                 taskReviewer, nonCreatorDeleted, selfReviewOccurred,
                 privateOracleLeaked>>

\* Key k reviews the submitted task; independent review forbids k = taskSubmitter.
ReviewTask(k) ==
  /\ taskSubmitter /= "none"
  /\ taskReviewer = "none"
  /\ (EnforceIndependentReview => k /= taskSubmitter)
  /\ taskReviewer' = k
  /\ selfReviewOccurred' = (selfReviewOccurred \/ (k = taskSubmitter))
  /\ UNCHANGED <<visibility, projState, projCreator, projHolder, archivedCount,
                 taskSubmitter, nonCreatorDeleted, privateOracleLeaked>>

\* Outsider probes a private pf_* fleet; must receive identical 404 as unknown fleet.
OutsiderProbePrivate ==
  /\ visibility = "private"
  /\ ~privateOracleLeaked
  /\ IF UniformNotFoundForPrivate
     THEN UNCHANGED privateOracleLeaked
     ELSE privateOracleLeaked' = TRUE
  /\ UNCHANGED <<visibility, projState, projCreator, projHolder, archivedCount,
                 taskSubmitter, taskReviewer, nonCreatorDeleted, selfReviewOccurred>>

RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ \E k \in Keys, p \in Projects : StartProject(k, p)
  \/ \E k \in Keys, p \in Projects : ArchiveProject(k, p)
  \/ \E k \in Keys, p \in Projects : TakeOverProject(k, p)
  \/ \E k \in Keys, p \in Projects : DeleteProject(k, p)
  \/ \E k \in Keys : SubmitTask(k)
  \/ \E k \in Keys : ReviewTask(k)
  \/ OutsiderProbePrivate
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

AtMostOneActiveProjectPerKey ==
  \A k \in Keys : ActiveCount(k) <= 1

ArchivedQuotaBounded ==
  \A k \in Keys : archivedCount[k] <= MAX_ARCHIVED

OnlyCreatorDeletesProject ==
  ~nonCreatorDeleted

NoSelfReview ==
  ~selfReviewOccurred

NoPrivateFleetOracle ==
  ~privateOracleLeaked
====
