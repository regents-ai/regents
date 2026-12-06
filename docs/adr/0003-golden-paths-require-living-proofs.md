---
status: accepted
---

# ADR-0003: Golden Paths Change Only With Living Proofs

Every golden path in `golden-paths.json` owns a machine-checked TLA+ specification (`formal/<path>/models/*.tla`) verified by `everystate`, at least one broken mutant `.cfg` asserted to fail on its target safety invariant, a real-write conformance test checking recorded DB/ETS/Endpoint transitions against the spec, a seeded-DB end-to-end test, and an input-boundary fuzz suite covering prompt, query, and logic injection alongside valid-input assertions.

## Consequences

- `formal/drift-lock.json` maps every TLA+ spec to the exact source files it models; CI rejects any change to a modeled file that does not also update its spec or conformance trace in the same diff.
- Broken mutant configs prove non-vacuity on every CI run: if a spec stops catching its target failure mode, CI fails immediately.
- Enforcement: `formal/check.sh`, `formal/drift-lock.json`, `scripts/check-formal-drift.py`, `scripts/run-affected-tests.py`, and `.github/workflows/ci.yml`.
