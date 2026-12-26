# Techtree Uplift Factory Formal Verification (`OrderLifecycle.tla`)

Machine-checked TLA+ specification and live Postgres trace conformance suite for
`Regents.Techtree.Factory.Order`, `FactoryOrdersController` (`OrderBridge`), and
`Regents.Techtree.Projects.Project`, verified with [Everystate](https://github.com/mattzcarey/everystate) (`everystate@0.4.14`, MIT, native Rust, zero JVM).

## What is checked

| Configuration | Guard toggled off | Expected result |
| --- | --- | --- |
| `OrderLifecycle.cfg` | None (production hardened design) | `ok` (0 violations across all reachable states) |
| `OrderLifecycleUnsafeCancel.cfg` | `LockCancel = FALSE` (CE2a) | Violates `PaidOrderNeverCancelled` |
| `OrderLifecycleUnsafeQuoteExpiry.cfg` | `CheckQuoteExpiry = FALSE` (CE3) | Violates `PaidQuoteNotExpired` |
| `OrderLifecycleUnsafeDeliver.cfg` | `LockDeliver = FALSE` (CE2b) | Violates `SingleProjectPerOrder` |
| `OrderLifecycleUnsafeLane.cfg` | `EnforceLane = FALSE` (CE1) | Violates `ProjectMatchesOrderLane` |

## Trace conformance

- `conformance/order-valid.jsonl` verifies a valid hardened lifecycle (including a raced stale cancel that is rejected by row locking and an idempotent retry after delivery).
- `conformance/order-stale-cancel-bug.jsonl` verifies that `everystate conform` flags a stale cancel overwriting `:paid` (`exit 20` against `OrderLifecycle.cfg`, `exit 12` / `PaidOrderNeverCancelled` against `OrderLifecycleUnsafeCancel.cfg`).
- `scripts/techtree_chaos_drill.sh` emits real JSONL transition traces from live concurrent Postgres races and checks them directly with `check.py --traces-only --trace <file>`.
- Read-only insight projection note (R07): `Regents.Techtree.Factory.Order` (`get_order_artifacts_for_insight`) selects `:runbook` for read-only synthesis-mode insight readers without altering any modeled state transitions, preserving the hybrid-signed `OrderLifecycle.tla` proof digest (`regents-techtree-order-lifecycle-everystate-v1.proof.json`).

## Run

```sh
./formal/techtree/check.sh
```
