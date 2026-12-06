---
status: accepted
---

# ADR-0001: One Canonical Golden Path

Every critical user flow in `regents` is registered once in `golden-paths.json` with a single canonical entry pipeline, owner file set, formal specification, seeded-DB end-to-end test, and input-boundary fuzz suite. Parallel shadow endpoints, duplicate controller vs. MCP implementations, and unguarded bypass routes are forbidden on golden paths because behavioral drift between HTTP, LiveView, MCP, and A2A surfaces silently breaks security and state invariants.

## Consequences

- Every product surface (HTML/LiveView, HTTP JSON, MCP, WebMCP, A2A) delegates business logic to the same canonical domain module named in `golden-paths.json`.
- Changes touching files outside all golden paths and core files run only fast guard checks; changes touching a golden path automatically trigger that path's formal, E2E, and fuzz proofs.
- Enforcement: `golden-paths.json`, `scripts/check-formal-drift.py`, `scripts/run-affected-tests.py`, and `.github/workflows/ci.yml`.
