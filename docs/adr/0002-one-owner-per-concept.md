---
status: accepted
---

# ADR-0002: One Owner Per Concept

Every domain concept on a golden path—session authority, Privy proof extraction, wallet address validation, Base USDC asset address, escrow transition tables, bid transition monotonicity, fleet visibility gates, and product catalogs—has exactly one canonical owner module. Callers must delegate to that owner and delete local copies rather than reimplementing regexes, state transition lists, contract addresses, or authorization checks inline.

## Consequences

- Fixing a security or state-machine bug in the canonical owner fixes every caller at once (no split fixes across HTTP, LiveView, MCP, and A2A).
- Hand-rolled address regexes, hardcoded Base USDC addresses, and unsafe `^...$` line-anchor regexes in validation code are rejected at lint time.
- Enforcement: custom Credo checks (`platform/credo_checks/`), `Boundary`, `CredoAsh`, and `ExSlop` inside `mix precommit`.
