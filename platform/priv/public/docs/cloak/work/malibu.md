> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

**Work → Malibu** in Cloak `0.11.0` Beta wraps the external Malibu Apple Silicon provider CLI (`macprovider-cli`) inside Cloak's shared **`WorkHostPrimitives`** verification, posture enforcement, resource arbitration, and owner-approval framework — without bundling proprietary third-party code into Cloak.

> **Honest Scope & Economics Boundary:**
> - **Dual-Axis Accounting:** Cloak keeps **settled Base USDC payouts**, **MALIBU beta points**, and **advertised/estimated yields** strictly separated so beta points are never displayed as cash balance.
> - **Hardware & Platform Verification:** Binary discovery checks `~/macprovider/macprovider-cli` first using `O_NOFOLLOW`, owner-only directory verification, and Apple Developer ID verification (`Team YF7XNRJUG4`, `live.malibu.provider.cli`) before executing any command.
> - **Zero Raw Invite Leaks:** Malibu invite keys (`MAL1-…`) are stored in Keychain, passed only via zeroized `0600` ephemeral files (`MACPROVIDER_REFERRAL_CODE_FILE`), and blocked from MCP tool inputs (`cloak_malibu_*`).

## Top Stories (Human + Agent)

1. **Run a verified Apple Silicon Malibu host without blind installs:** Instead of piping an unverified shell script into `bash`, Cloak verifies `macprovider-cli` for Apple Developer ID signing (`Team YF7XNRJUG4`, `live.malibu.provider.cli`) and Hardened Runtime before running commands. Click **Fetch & Inspect install.sh** to save the installer to a private file, check its SHA-256 and `bash -n` syntax without executing it, and explicitly confirm **Run --dry-run** or **Run Verified Script**. Store your `MAL1-…` invite in **Save to Keychain** so Cloak never logs or echoes it.
2. **Read live pool capacity with honest economics upfront:** Click **Refresh** on **Live Network Pool** to inspect ready hosts, free slots, median time to first token, decode speed, and 24-hour uptime directly from Malibu, alongside plain-English disclosures separating settled **USDC (Base)** payouts from **MALIBU Points** so beta points are never shown as cash balance. Jump directly to [Cloud AI → Malibu](/docs/cloak/cloud/malibu) with **Set Up Cloud API**.
3. **Let local coding agents check host status without opening remote access:** Connected local coding agents can inspect host status through read-only local MCP tools (`cloak_malibu_describe`, `cloak_malibu_host_status`) while raw invite keys stay blocked from tool inputs and Remote MCP Bridge requests are denied fail-closed (`-32003`). `Work → Malibu` is macOS-first (`0.11.0-1188` Mac Beta; not shipped on Windows, Linux, or mobile).

## Universal Resource Coordination (`MemoryGovernor`)

Cloak's `MemoryGovernor` enforces budget admission across heavy models and auxiliary runtimes, and implements the 5-tier `LeasePriority` / `WorkLeaseKind` coordination contract (Work-host caller wiring queued in `0.11.0` Beta; see [`/cloak/capabilities.json`](/cloak/capabilities.json)):
- **Conservative Single-Lease Default:** At most **1 active background GPU-serving lease** (`Darkbloom`, `Antseed`, or `Malibu`) runs at once under the `WorkLeaseKind` policy.
- **Checkpoint-Aware Preemption:** Foreground Chat (`ForegroundUser`) and active coding agents (`InteractiveAgent`) can preempt only checkpointable lower-priority leases, while non-preemptible provers and reserved policy/approval headroom remain protected.
- **Local-Only MCP (`cloak_malibu_describe`, `cloak_malibu_host_status`):** Strictly read-only locally and enforced fail-closed (`-32003`) over Remote MCP Bridge leases.

## Try combining with…

- [Malibu Cloud Client](/docs/cloak/cloud/malibu) — use `api.malibu.tech/v1` explicitly in Chat or Cloak Incognito.
- [Darkbloom](/docs/cloak/work/darkbloom) & [Antseed Colony](/docs/cloak/work/antseed) — compare Cloak's Work integrations side by side.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **External binary verification (`WorkHostPrimitives`):** Checks `~/macprovider/macprovider-cli` first with `O_NOFOLLOW`, owner-only directory checks, and Apple Developer ID verification (`Team YF7XNRJUG4`, `live.malibu.provider.cli`) without bundling proprietary third-party code.
- **Secret & MCP hygiene:** Malibu invite keys (`MAL1-…`) stay sealed in Keychain, transfer only via zeroized `0600` ephemeral files (`MACPROVIDER_REFERRAL_CODE_FILE`), and are rejected in MCP inputs (`cloak_malibu_*`). `cloak_malibu_describe` and `cloak_malibu_host_status` are strictly read-only locally and fail closed (`-32003`) over Remote MCP Bridge leases.
- **Dual-axis accounting & `MemoryGovernor`:** Settled Base USDC payouts, MALIBU beta points, and advertised estimates are never merged (beta points never render as cash balance). `MemoryGovernor::try_acquire_work_lease` single-lease arbitration across `Darkbloom`, `Antseed`, and `Malibu` is implemented and unit-tested in `core/crates/cloak-core/src/memory_governor.rs`, while live Work-host caller wiring is queued in `0.11.0` Beta (`implemented`, not yet `enforced` in `/cloak/capabilities.json`). Parse-only `bash -n` + SHA-256 staging is live for `Fetch & Inspect install.sh`.

</details>
