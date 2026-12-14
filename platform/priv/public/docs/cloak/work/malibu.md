> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Work → Malibu** in Cloak `0.11.0` Beta wraps the external Malibu Apple Silicon provider CLI (`macprovider-cli`) inside Cloak's shared **`WorkHostPrimitives`** verification, posture enforcement, resource arbitration, and owner-approval framework — without bundling proprietary third-party code into Cloak.

> **Honest Scope & Economics Boundary:**
> - **Dual-Axis Accounting:** Cloak keeps **settled Base USDC payouts**, **MALIBU beta points**, and **advertised/estimated yields** strictly separated so beta points are never displayed as cash balance.
> - **Hardware & Platform Verification:** Binary discovery checks `~/macprovider/macprovider-cli` first using `O_NOFOLLOW`, owner-only directory verification, and Apple Developer ID verification (`Team YF7XNRJUG4`, `live.malibu.provider.cli`) before executing any command.
> - **Zero Raw Invite Leaks:** Malibu invite keys (`MAL1-…`) are stored in Keychain, passed only via zeroized `0600` ephemeral files (`MACPROVIDER_REFERRAL_CODE_FILE`), and blocked from MCP tool inputs (`cloak_malibu_*`).

## Universal Resource Coordination (`MemoryGovernor`)

Cloak's `MemoryGovernor` enforces budget admission across heavy models and auxiliary runtimes, and implements the 5-tier `LeasePriority` / `WorkLeaseKind` coordination contract (Work-host caller wiring queued in `0.11.0` Beta; see [`/cloak/capabilities.json`](/cloak/capabilities.json)):
- **Conservative Single-Lease Default:** At most **1 active background GPU-serving lease** (`Darkbloom`, `Antseed`, or `Malibu`) runs at once under the `WorkLeaseKind` policy.
- **Checkpoint-Aware Preemption:** Foreground Chat (`ForegroundUser`) and active coding agents (`InteractiveAgent`) can preempt only checkpointable lower-priority leases, while non-preemptible provers and reserved policy/approval headroom remain protected.
- **Local-Only MCP (`cloak_malibu_describe`, `cloak_malibu_host_status`):** Strictly read-only locally and enforced fail-closed (`-32003`) over Remote MCP Bridge leases.

## Try combining with…

- [Malibu Cloud Client](/docs/cloak/cloud/malibu) — use `api.malibu.tech/v1` explicitly in Chat or Cloak Incognito.
- [Darkbloom](/docs/cloak/work/darkbloom) & [Antseed Colony](/docs/cloak/work/antseed) — compare Cloak's Work integrations side by side.
