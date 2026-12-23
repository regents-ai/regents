---- MODULE PublicContentNegotiation ----
(***************************************************************************)
(* Public content negotiation, Vary/ETag cache isolation, LaunchGate, and  *)
(* Paper Pro Daily UTC publication boundary state machine.                 *)
(*                                                                         *)
(* Models `RegentAgentAccess`, `RegentAgentAccess.Plug`,                   *)
(* `RegentsWeb.Plugs.MarkdownTwin`, `RegentsWeb.Plugs.LaunchGate`          *)
(* (including the Cloak release article and map at `/cloak/releases`,      *)
(* public Cloak docs/agent guides `/cloak/llms.txt`,                       *)
(* `/cloak/agents.md`, `/cloak/capabilities.json`, `/cloak/vs*`, and       *)
(* `/cloak/benchmarks*` + benchmark API under `public_doc`),               *)
(* `RegentsWeb.PublicResponse`, and                                        *)
(* `Regents.PaperProDaily.Paper` + `Regents.PaperProDaily.Publication`.    *)
(*                                                                         *)
(* Toggle the three boolean guard constants to reproduce each bug class:   *)
(*   PreserveVaryAccept     = FALSE -> violates NegotiatedResponseIncludesVaryAccept *)
(*   PrefixEtagByVariant    = FALSE -> violates NoCrossVariant304          *)
(*   EnforcePublicationDate = FALSE -> violates FuturePaperNeverVisible    *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
  PreserveVaryAccept,
  PrefixEtagByVariant,
  EnforcePublicationDate

Variants == {"html", "md"}
Surfaces == {"none", "public_doc", "paper", "gated_app"}
Statuses == {0, 200, 304, 404, 503}
EtagKinds == {"none", "html", "md", "shared"}
PAPER_PUB_DAY == 2

VARIABLES
  launchGateOpen,          \* LaunchGate.app_surfaces_enabled?
  utcDay,                  \* current UTC calendar day (1 = before pub, 2 = pub day)
  reqSurface,              \* last requested surface
  reqAccept,               \* negotiated Accept variant ("none" | "html" | "md")
  reqIfNoneMatchVariant,   \* ETag variant carried in If-None-Match
  respStatus,              \* HTTP status sent (0 = none yet)
  respVariant,             \* Content-Type variant served
  respVaryHasAccept,       \* TRUE when response Vary set contains "accept"
  respEtagVariant,         \* ETag prefix variant ("html" | "md" | "shared" | "none")
  crossVariant304,         \* ghost: TRUE if 304 served for mismatched If-None-Match variant
  futurePaperVisible,      \* ghost: TRUE if paper served while utcDay < PAPER_PUB_DAY
  gatedAppServedWhileClosed \* ghost: TRUE if gated app served 200 while gate closed

vars == <<
  launchGateOpen, utcDay, reqSurface, reqAccept, reqIfNoneMatchVariant,
  respStatus, respVariant, respVaryHasAccept, respEtagVariant,
  crossVariant304, futurePaperVisible, gatedAppServedWhileClosed
>>

TypeOK ==
  /\ launchGateOpen \in BOOLEAN
  /\ utcDay \in 1..2
  /\ reqSurface \in Surfaces
  /\ reqAccept \in ({"none"} \cup Variants)
  /\ reqIfNoneMatchVariant \in ({"none"} \cup Variants)
  /\ respStatus \in Statuses
  /\ respVariant \in ({"none"} \cup Variants)
  /\ respVaryHasAccept \in BOOLEAN
  /\ respEtagVariant \in EtagKinds
  /\ crossVariant304 \in BOOLEAN
  /\ futurePaperVisible \in BOOLEAN
  /\ gatedAppServedWhileClosed \in BOOLEAN

Init ==
  /\ launchGateOpen = FALSE
  /\ utcDay = 1
  /\ reqSurface = "none"
  /\ reqAccept = "none"
  /\ reqIfNoneMatchVariant = "none"
  /\ respStatus = 0
  /\ respVariant = "none"
  /\ respVaryHasAccept = FALSE
  /\ respEtagVariant = "none"
  /\ crossVariant304 = FALSE
  /\ futurePaperVisible = FALSE
  /\ gatedAppServedWhileClosed = FALSE

\* Deploy toggles LaunchGate between closed and open without rebuild.
ToggleLaunchGate ==
  /\ launchGateOpen' = ~launchGateOpen
  /\ UNCHANGED <<utcDay, reqSurface, reqAccept, reqIfNoneMatchVariant,
                 respStatus, respVariant, respVaryHasAccept, respEtagVariant,
                 crossVariant304, futurePaperVisible, gatedAppServedWhileClosed>>

\* UTC midnight crosses PAPER_PUB_DAY boundary.
AdvanceUtcMidnight ==
  /\ utcDay = 1
  /\ utcDay' = 2
  /\ UNCHANGED <<launchGateOpen, reqSurface, reqAccept, reqIfNoneMatchVariant,
                 respStatus, respVariant, respVaryHasAccept, respEtagVariant,
                 crossVariant304, futurePaperVisible, gatedAppServedWhileClosed>>

\* Serve a public document negotiated between text/html and text/markdown with ETag/If-None-Match.
ServePublicDoc(acc, inm) ==
  /\ acc \in Variants
  /\ inm \in ({"none"} \cup Variants)
  /\ LET etagMatch ==
           (inm /= "none") /\
           IF PrefixEtagByVariant THEN (inm = acc) ELSE TRUE
     IN /\ reqSurface' = "public_doc"
        /\ reqAccept' = acc
        /\ reqIfNoneMatchVariant' = inm
        /\ respStatus' = IF etagMatch THEN 304 ELSE 200
        /\ respVariant' = acc
        /\ respVaryHasAccept' = PreserveVaryAccept
        /\ respEtagVariant' = IF PrefixEtagByVariant THEN acc ELSE "shared"
        /\ crossVariant304' = (crossVariant304 \/ (etagMatch /\ inm /= acc))
  /\ UNCHANGED <<launchGateOpen, utcDay, futurePaperVisible, gatedAppServedWhileClosed>>

\* Serve a Paper Pro Daily resource; Publication preparation enforces date <= Date.utc_today().
ServePaper(acc) ==
  /\ acc \in Variants
  /\ LET visible == (~EnforcePublicationDate) \/ (utcDay >= PAPER_PUB_DAY)
     IN /\ reqSurface' = "paper"
        /\ reqAccept' = acc
        /\ reqIfNoneMatchVariant' = "none"
        /\ respStatus' = IF visible THEN 200 ELSE 404
        /\ respVariant' = IF visible THEN acc ELSE "none"
        /\ respVaryHasAccept' = PreserveVaryAccept
        /\ respEtagVariant' =
             IF visible
             THEN (IF PrefixEtagByVariant THEN acc ELSE "shared")
             ELSE "none"
        /\ futurePaperVisible' = (futurePaperVisible \/ (visible /\ utcDay < PAPER_PUB_DAY))
  /\ UNCHANGED <<launchGateOpen, utcDay, crossVariant304, gatedAppServedWhileClosed>>

\* Serve a LaunchGate-protected product surface (503 while closed, 200 once open).
ServeGatedApp(acc) ==
  /\ acc \in Variants
  /\ reqSurface' = "gated_app"
  /\ reqAccept' = acc
  /\ reqIfNoneMatchVariant' = "none"
  /\ respStatus' = IF launchGateOpen THEN 200 ELSE 503
  /\ respVariant' = acc
  /\ respVaryHasAccept' = PreserveVaryAccept
  /\ respEtagVariant' =
       IF launchGateOpen
       THEN (IF PrefixEtagByVariant THEN acc ELSE "shared")
       ELSE "none"
  /\ gatedAppServedWhileClosed' =
       (gatedAppServedWhileClosed \/ (~launchGateOpen /\ respStatus' = 200))
  /\ UNCHANGED <<launchGateOpen, utcDay, crossVariant304, futurePaperVisible>>

RejectNoOp ==
  UNCHANGED vars

Next ==
  \/ ToggleLaunchGate
  \/ AdvanceUtcMidnight
  \/ \E acc \in Variants, inm \in ({"none"} \cup Variants) : ServePublicDoc(acc, inm)
  \/ \E acc \in Variants : ServePaper(acc)
  \/ \E acc \in Variants : ServeGatedApp(acc)
  \/ RejectNoOp

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---

NegotiatedResponseIncludesVaryAccept ==
  respStatus \in {200, 304, 404, 503} => respVaryHasAccept

NoCrossVariant304 ==
  ~crossVariant304

FuturePaperNeverVisible ==
  ~futurePaperVisible

ClosedGateNeverServesApp ==
  ~gatedAppServedWhileClosed
====
