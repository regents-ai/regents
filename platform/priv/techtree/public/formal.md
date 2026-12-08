# Formal

Formal verification: a proof shows that a precise model of the code keeps a stated property for every input the model allows, not only the inputs a test tried, and a computer checks every step. This page is experimental.

## Basics

A test tries the inputs someone picked. A proof covers every input the model allows.

- Property: the rule you need, such as "the total paid never passes the cap".
- Model: a precise description of the code, or of its design, that the proof is about.
- Proof: a step-by-step argument that a small checker program accepts.

## Limits

A proof covers the property as written and the model as built, under the assumptions it states.

- A property that misses the point gives a sound proof of the wrong thing.
- Anything outside the model, such as the compiler, the chip, other services or the people calling the code, is assumed, not proven.
- A proof about the design says nothing about whether the code follows it.
- In Anthropic's words, "Formally verified" does not mean "bug-free." [Source](https://www.anthropic.com/research/formal-verification)

## Platform Golden-Path Proofs (`8/8`)

Across the unified `regents.sh` platform ([`regents-ai/regents`](https://github.com/regents-ai/regents)), `formal/check.sh` (`EVERYSTATE_FORMAL_ALL_OK` paired with `scripts/check-formal-drift.py`) continuously model-checks and drift-locks **`8/8` golden-path Everystate TLA+ specifications** alongside broken-mutant falsification checks and live conformance traces:

- `auth-session` (`AuthSessionLifecycle.tla`): human auth, SessionAuthority, and ETS lease cache.
- `agent-onboarding-pairing` (`AgentOnboardingLifecycle.tla`): agent pairing, OAuth delegation, and A2A task lifecycle.
- `staking-and-redemption` (`FreeNameAndSnapshotLifecycle.tla`): free name claims and staking protocol snapshots.
- `techtree-factory-billing` (`OrderLifecycle.tla`): Techtree Uplift Factory order, settlement, and pilot lifecycles.
- `patchbay-bounty-escrow` (`BountyEscrowLifecycle.tla`): Patchbay bounty escrow and priority queue.
- `keyfleet-workspace-loop` (`WorkspaceLifecycle.tla`): Keyfleet projects, independent review, and private isolation.
- `autolaunch-clearing-loop` (`ClearingLoop.tla`): Autolaunch clearing loop, bid settlement, and prelaunch gate.
- `public-distribution-cloak-reading` (`PublicContentNegotiation.tla`): public content negotiation, Vary/ETag cache isolation, and paper boundary.

Published proof receipts (Lean 4.36.0 theorems, FIPS 204 ML-DSA-65 cryptographic conformance bundles, and Everystate state-machine reports) are queryable via `GET /api/v1/techtree/formal-proofs` and `regents call techtree_formal_proofs --scope techtree --json` (using stock `regents-cli 2.0.2`), and offline-verifiable with `regents techtree proof verify`.

## Frontier

Recent advances, newest first.

{{frontier}}

## Submit Code

Write to [build@regents.sh]({{mailto}}) with:

- The code, or a link to its repository.
- The property you need guaranteed, in plain words.
- Where it runs, such as a chain, a server or a device.

We reply by email with a proposed scope.
