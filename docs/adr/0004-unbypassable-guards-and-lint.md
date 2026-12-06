---
status: accepted
---

# ADR-0004: Unbypassable Guards and Lint Enforcement

Static analysis, security checks, formal drift locks, and CI gates must be unskippable by both humans and coding agents. Disable comments (`credo:disable`, `eslint-disable`, `oxlint-disable`, `@ts-ignore`, `@ts-nocheck`, `@ts-expect-error`), skipped tests (`@tag :skip`, `test.skip`, `describe.skip`), new `sobelow_skip` annotations above the audited allowlist, and bypass flags (`--no-verify`, `SKIP_CHECKS`, `SKIP_CI`) fail CI immediately, and all guard/lint/CI files are protected paths whose weakening is rejected automatically.

## Consequences

- Every guard failure prints its ADR ID, exact file and line, and the concrete command or code change required to fix it.
- Editing protected guard files (`golden-paths.json`, `formal/drift-lock.json`, `platform/.credo.exs`, `platform/credo_checks/*`, `guards/*`, `scripts/check-*.py`, `scripts/run-affected-tests.py`, `docs/adr/*`, `.github/workflows/ci.yml`) automatically triggers the full verification suite across all 8 golden paths and rejects check deletions or ceiling regressions.
- Enforcement: `scripts/check-guards.py`, `guards/ast-grep/sgconfig.yml`, `platform/credo_checks/`, `mix precommit`, and `.github/workflows/ci.yml`.
