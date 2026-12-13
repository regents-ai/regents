---- MODULE AgentOnboardingLifecycle ----
(***************************************************************************)
(* Regents agent pairing, OAuth delegation, recheck_before_response, and   *)
(* A2A v1.0 TaskLock state machine.                                        *)
(*                                                                         *)
(* Models `RegentAgents.PairingCode`, `RegentAgents.PairedAgent`,          *)
(* `RegentAgents.RequirePairing`, `RegentsWeb.Account.PairedAgent`         *)
(* (`recheck_before_response`), `Regents.OAuth`, `RegentsWeb.Plugs.McpAgent`*)
(* (incl. non-JSON/Unfetched body-params guards on pairing rate limits),   *)
(* and `Regents.A2A.Task` + `Regents.A2A.TaskLock`.                        *)
(*                                                                         *)
(* Toggle the four boolean guard constants to reproduce each bug class:    *)
(*   EnforceSingleUseCode = FALSE -> violates SingleUsePairingCode         *)
(*   RequireActivePairing = FALSE -> violates UnpairedAgentNeverWrites     *)
(*   LockA2ATransition    = FALSE -> violates A2ATerminalImmutable         *)
(*   CheckOAuthActive     = FALSE -> violates RevokedOAuthNeverActs        *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  EnforceSingleUseCode,
  RequireActivePairing,
  LockA2ATransition,
  CheckOAuthActive

CodeStates == {"unused", "consumed", "expired"}
AgentStates == {"unpaired", "paired", "revoked"}
OAuthStates == {"active", "revoked"}
TaskStates == {"none", "submitted", "working", "completed", "failed", "canceled"}
TerminalStates == {"completed", "failed", "canceled"}

VARIABLES
  codeState,             \* PairingCode lifecycle state
  codeUses,              \* count of successful pairings from this code (<= 1)
  agentState,            \* PairedAgent lifecycle state
  oauthState,            \* OAuthToken lifecycle state
  taskState,             \* A2A Task current ETS state
  everTerminal,          \* ghost: first terminal A2A state reached
  taskLockHeld,          \* TaskLock serialization marker
  workerSnap,            \* stale A2A worker snapshot racing CancelTask
  reqInflight,           \* inflight paired agent request awaiting recheck_before_response
  unpairedWriteOccurred, \* ghost: TRUE if write committed after unpair/while unpaired
  terminalResurrected,   \* ghost: TRUE if terminal A2A task changed state
  revokedOAuthActed      \* ghost: TRUE if revoked OAuth token executed an action

vars == <<
  codeState, codeUses, agentState, oauthState, taskState, everTerminal,
  taskLockHeld, workerSnap, reqInflight, unpairedWriteOccurred,
  terminalResurrected, revokedOAuthActed
>>

TypeOK ==
  /\ codeState \in CodeStates
  /\ codeUses \in 0..2
  /\ agentState \in AgentStates
  /\ oauthState \in OAuthStates
  /\ taskState \in TaskStates
  /\ everTerminal \in ({"none"} \cup TerminalStates)
  /\ taskLockHeld \in BOOLEAN
  /\ workerSnap \in {"none", "submitted", "working"}
  /\ reqInflight \in BOOLEAN
  /\ unpairedWriteOccurred \in BOOLEAN
  /\ terminalResurrected \in BOOLEAN
  /\ revokedOAuthActed \in BOOLEAN

Init ==
  /\ codeState = "unused"
  /\ codeUses = 0
  /\ agentState = "unpaired"
  /\ oauthState = "active"
  /\ taskState = "none"
  /\ everTerminal = "none"
  /\ taskLockHeld = FALSE
  /\ workerSnap = "none"
  /\ reqInflight = FALSE
  /\ unpairedWriteOccurred = FALSE
  /\ terminalResurrected = FALSE
  /\ revokedOAuthActed = FALSE

\* Short-lived 10-minute pairing code expires before redemption.
ExpireCode ==
  /\ codeState = "unused"
  /\ codeState' = "expired"
  /\ UNCHANGED <<codeUses, agentState, oauthState, taskState, everTerminal,
                 taskLockHeld, workerSnap, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Agent redeems PairingCode under person lock; single-use when guarded.
RedeemCode ==
  /\ codeUses < 2
  /\ IF EnforceSingleUseCode
     THEN codeState = "unused"
     ELSE codeState \in {"unused", "consumed"}
  /\ codeState' = "consumed"
  /\ codeUses' = codeUses + 1
  /\ agentState' = "paired"
  /\ UNCHANGED <<oauthState, taskState, everTerminal, taskLockHeld,
                 workerSnap, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Person unpairs the agent terminally.
UnpairAgent ==
  /\ agentState = "paired"
  /\ agentState' = "revoked"
  /\ UNCHANGED <<codeState, codeUses, oauthState, taskState, everTerminal,
                 taskLockHeld, workerSnap, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Person revokes connected-app OAuth consent / token.
RevokeOAuth ==
  /\ oauthState = "active"
  /\ oauthState' = "revoked"
  /\ UNCHANGED <<codeState, codeUses, agentState, taskState, everTerminal,
                 taskLockHeld, workerSnap, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Request enters PairedAgent plug while agent is currently paired.
AdmitAgentRequest ==
  /\ agentState = "paired"
  /\ ~reqInflight
  /\ reqInflight' = TRUE
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskState,
                 everTerminal, taskLockHeld, workerSnap, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Mutation commits & runs RequirePairing / recheck_before_response.
CommitAgentWrite ==
  /\ reqInflight
  /\ reqInflight' = FALSE
  /\ IF (~RequireActivePairing) \/ (agentState = "paired")
     THEN unpairedWriteOccurred' = (unpairedWriteOccurred \/ (agentState /= "paired"))
     ELSE UNCHANGED unpairedWriteOccurred
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskState,
                 everTerminal, taskLockHeld, workerSnap,
                 terminalResurrected, revokedOAuthActed>>

\* Connected-app MCP call presenting OAuth token.
OAuthAct ==
  /\ agentState = "paired"
  /\ ~revokedOAuthActed
  /\ (CheckOAuthActive => oauthState = "active")
  /\ revokedOAuthActed' = (revokedOAuthActed \/ (oauthState = "revoked"))
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskState,
                 everTerminal, taskLockHeld, workerSnap, reqInflight,
                 unpairedWriteOccurred, terminalResurrected>>

\* Paired agent creates an A2A v1.0 task in :submitted state.
CreateA2ATask ==
  /\ agentState = "paired"
  /\ taskState = "none"
  /\ taskState' = "submitted"
  /\ workerSnap' = "submitted"
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, everTerminal,
                 taskLockHeld, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Executor transitions :submitted -> :working under TaskLock.synchronize/1.
WorkerStartTask ==
  /\ workerSnap = "submitted"
  /\ workerSnap' = "working"
  /\ IF (~LockA2ATransition) \/ (taskState = "submitted")
     THEN /\ taskState' = "working"
          /\ taskLockHeld' = FALSE
          /\ terminalResurrected' = (terminalResurrected \/ (everTerminal /= "none"))
     ELSE UNCHANGED <<taskState, taskLockHeld, terminalResurrected>>
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, everTerminal,
                 reqInflight, unpairedWriteOccurred, revokedOAuthActed>>

\* Owner cancels a non-terminal A2A task.
CancelA2ATask ==
  /\ taskState \in {"submitted", "working"}
  /\ taskState' = "canceled"
  /\ everTerminal' = IF everTerminal = "none" THEN "canceled" ELSE everTerminal
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskLockHeld,
                 workerSnap, reqInflight, unpairedWriteOccurred,
                 terminalResurrected, revokedOAuthActed>>

\* Worker finishes :working -> :completed from its snapshot; TaskLock rechecks live state.
WorkerCompleteTask ==
  /\ workerSnap = "working"
  /\ workerSnap' = "none"
  /\ IF (~LockA2ATransition) \/ (taskState = "working")
     THEN /\ taskState' = "completed"
          /\ everTerminal' = IF everTerminal = "none" THEN "completed" ELSE everTerminal
          /\ terminalResurrected' =
               (terminalResurrected \/ (everTerminal /= "none" /\ everTerminal /= "completed"))
     ELSE UNCHANGED <<taskState, everTerminal, terminalResurrected>>
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskLockHeld,
                 reqInflight, unpairedWriteOccurred, revokedOAuthActed>>

\* Worker fails :working -> :failed from its snapshot; TaskLock rechecks live state.
WorkerFailTask ==
  /\ workerSnap = "working"
  /\ workerSnap' = "none"
  /\ IF (~LockA2ATransition) \/ (taskState = "working")
     THEN /\ taskState' = "failed"
          /\ everTerminal' = IF everTerminal = "none" THEN "failed" ELSE everTerminal
          /\ terminalResurrected' =
               (terminalResurrected \/ (everTerminal /= "none" /\ everTerminal /= "failed"))
     ELSE UNCHANGED <<taskState, everTerminal, terminalResurrected>>
  /\ UNCHANGED <<codeState, codeUses, agentState, oauthState, taskLockHeld,
                 reqInflight, unpairedWriteOccurred, revokedOAuthActed>>

\* Refused invalid request leaves state untouched.
RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ ExpireCode
  \/ RedeemCode
  \/ UnpairAgent
  \/ RevokeOAuth
  \/ AdmitAgentRequest
  \/ CommitAgentWrite
  \/ OAuthAct
  \/ CreateA2ATask
  \/ WorkerStartTask
  \/ CancelA2ATask
  \/ WorkerCompleteTask
  \/ WorkerFailTask
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

SingleUsePairingCode ==
  codeUses <= 1

UnpairedAgentNeverWrites ==
  ~unpairedWriteOccurred

A2ATerminalImmutable ==
  /\ ~terminalResurrected
  /\ (everTerminal /= "none" => taskState = everTerminal)

RevokedOAuthNeverActs ==
  ~revokedOAuthActed
====
