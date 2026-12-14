# `kf` — Keyfleet Flight Control CLI, SSE Stream & `kf top` Radar

Zero-latency developer CLI, idempotent async harness hook installer, local worker daemon, live BEAM SSE stream consumer, and interactive `htop`-style terminal radar for Personal Keyfleet Developer Mode.

- **0ms LLM latency:** Agents continue calling Anthropic/OpenAI directly — no inline proxy required.
- **One-command setup:** `kf init --fleet <fleet_id> --claude-code --git-hook` merges hooks cleanly into `.claude/settings.local.json` and `.git/hooks/post-commit` without clobbering existing settings (`--claude-code` is enabled by default; pass `--claude-code=false --git-hook` for git-hook-only installs), and automatically picks up `$SIWA_AGENT_HOME/receipt.json`.
- **Real-time BEAM push:** `kf top` and `kf stream` subscribe to `GET /api/v1/keyfleet/agent/fleets/:fleet_id/flight/stream` (`text/event-stream`) for instant redraws.
- **Swarm orchestration:** `kf fanout`, `kf watch --exec "<cmd>"`, `kf gate`, `kf sync-graph`, `kf bridge channels|board|buzz`, and `kf pr-bundle`.

## Install

```bash
cargo install --path cli/kf
```

## Quickstart

```bash
# Try the terminal radar offline right now
kf top --demo --once
kf top --demo

# Wire zero-latency Claude Code + git hooks into any repo
kf init --fleet pf_your_fleet_id --claude-code --git-hook
# Or install only the git post-commit hook
kf init --fleet pf_your_fleet_id --claude-code=false --git-hook

# Launch a 4-lens anti-basin sprint & watch live over SSE
kf fanout --fleet pf_your_fleet_id --template anti_basin_4lens --title "Cut decode latency"
kf top --fleet pf_your_fleet_id
kf stream --fleet pf_your_fleet_id

# Run a local claim -> execute -> submit worker loop
kf watch --fleet pf_your_fleet_id --mode build --exec "mix test"
```
