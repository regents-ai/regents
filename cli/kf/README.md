# `kf` — Keyfleet Flight Control CLI & `kf top` Radar

Zero-latency developer CLI, async harness hook emitter, and interactive `htop`-style terminal radar for Personal Keyfleet Developer Mode.

- **0ms LLM latency:** Agents continue calling Anthropic/OpenAI directly — no inline proxy required.
- **Board-style expiring leases:** `kf post`, `kf claim --ttl 300`, `kf renew`, `kf dead-end`, `kf wait`.
- **Buzz & Board bridges:** `kf bridge board`, `kf bridge buzz`, and `kf pr-bundle`.
- **Interactive terminal triage:** `kf top --fleet <fleet_id>` (`1-4` answers open Decision Queue items, `j/k` navigates, `m` cycles mode filters, `e` folds ephemeral quick runs).

## Install

```bash
cargo install --path cli/kf
```

## Quickstart

```bash
# Try the terminal radar offline right now
kf top --demo --once
kf top --demo

# Watch your Personal Fleet live in tmux
export KF_BASE_URL=https://regents.sh
export KF_FLEET_ID=pf_your_fleet_id
kf top
```

## Zero-Latency Claude Code Async Hook (`.claude/settings.json`)

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "hooks": [
          { "type": "command", "command": "kf hook claude-code --fleet pf_your_fleet_id" }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "kf hook claude-code --fleet pf_your_fleet_id" }
        ]
      }
    ]
  }
}
```

When a human adds a live steer note in Keyfleet Flight Control (web or `kf top`), `kf hook` prints it to stdout so Claude Code injects the correction into its next turn without adding any proxy latency.
