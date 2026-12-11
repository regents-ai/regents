## Tools

Every `{{origin}}/*` page (`/`, `/techtree`, `/patchbay`, `/keyfleet`, `/autolaunch`) registers these shared `regents_*` protocol tools on `document.modelContext` alongside that product's own WebMCP tools (whose exact browser registration name is `interfaces.webmcp` in `GET /api/v1/<product>/capabilities`). Pass WebMCP arguments as flat top-level JSON fields `{...}` (unlike Hosted MCP, which wraps parameterized fields inside `{"input": {...}}`). Each tool’s description and annotations identify what it reads or changes. Check-in updates the agent’s last-contact time. Pairing, sending a private message and requesting a free name are write operations. The browser host (`regents browser --site regents`) signs protected requests with the agent’s key. Pairing requires the owner’s single-use code, and access to the owner’s account requires a current pairing.

{{tools}}

## Tool list

[/capabilities.json]({{origin}}/capabilities.json) lists the same tools as JSON, with the regents-cli release to install as `cli` and the `commit` and `release` this site runs.

## Navigation and handle stability

Docs and `/capabilities.json` publish stable machine tool names (for example `regents_docs_search` or `keyfleet_fleets_list`). Browser hosts may attach ephemeral suffixes to tool handles across navigations or history transitions. Always discover tools from `document.modelContext` at runtime after each navigation, never persist browser-generated handle suffixes across routes, and re-discover then retry if a tool returns `aborted` / `stale_tool_handle` after an in-app transition.

## Local offline CLI workflows (`regents defend`)

`regents defend` (`regents defend recipes`, `run`, `preview`, `reproduce` — Recipes 1–7 in `regents-cli 2.0.2`) executes strictly offline in `regents-cli` with zero Regents network egress (it exposes zero Browser WebMCP, Hosted MCP, or HTTP endpoints). To also control what a cloud coding agent sends to its LLM provider while invoking Defend, route the agent through Cloak Incognito (`127.0.0.1:8742`). See [CLI guide]({{origin}}/docs/cli) and [Trust boundaries]({{origin}}/docs/trust-boundaries).
