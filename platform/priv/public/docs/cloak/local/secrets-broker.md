> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Secrets & SSH Broker** (**Local → Secrets & SSH Broker**, `⌘⌥2` / `Ctrl+Alt+2`, also linked from **Cloud AI → Overview**) lets local coding agents and remote Linux cloud VMs read specific 1Password secrets (`op://Vault/Item/field`), sign Git commits, and run timed SSH sessions **without storing 1Password sessions, `.env` credentials, or private SSH keys on the agent's disk**. Every single request pops an OS-native biometric approval prompt on your computer—**Touch ID / Login Password** on macOS, **Windows Hello** on Windows, or **Polkit / PAM** on Linux—showing the exact secret reference or `user@host`, requesting process, and stated reason before a single byte is released.

> **Credit & Open-Source Heritage:** Cloak's native Secrets & SSH Broker is built on the design, security model, and wire protocol of [`nearai/op-broker`](https://github.com/nearai/op-broker) (MIT License, Copyright (c) 2026 `op-broker` contributors), implemented natively in Swift on macOS and Rust (`cloak-core::secrets_broker`) on Windows and Linux.

> **How Secrets & SSH Broker connects all five Cloak pillars:** Pair **Secrets & SSH Broker** with [Connected Apps (Cloak Incognito)](/docs/cloak/apps) and [Private Data Mask](/docs/cloak/firewall) so coding agents like Claude Code, Codex, OpenCode, or Hermes never see raw static `.env` secrets on disk—and even if a tool injects a brokered secret into an environment variable at runtime, Cloak Incognito's pre-send tripwire still blocks accidental credential leaks to external LLM APIs. Under **`Local only`** mode in [Security Settings](/docs/cloak/settings/security), remote reverse SSH tunnels and remote `ssh-keyscan` are automatically stopped and disabled while local agent brokering continues safely.

## What Secrets & SSH Broker Does

Instead of giving a local agent or cloud devbox a long-lived 1Password service token or forwarding your entire `SSH_AUTH_SOCK` (`ssh -A`):

1. **Per-Request 1Password Secret Resolution (`op-remote`):** Agents call `op-remote read`, `op-remote run --env-file .env -- <cmd>`, or `op-remote inject` with a short `--reason`. Cloak validates every `op://Vault/Item/field` reference against your `allowed_vaults` allowlist in `policy.json`, enforces full-visibility prompt limits (so nothing is ever truncated off-screen), requires biometric approval, reads the value from your host `op` CLI, and hands back only the approved secret—never logging secret values to disk.
2. **Filtered SSH Agent Proxy (`ssh-agent.sock`):** Exposes only the SSH key names explicitly listed in `policy.json` (`ssh_keys`) from your upstream 1Password SSH agent. Keys marked `git_signing_only: true` can **only** sign `SSHSIG` `"git"` namespace payloads (`git-ssh-sign`) and are hard-blocked from SSH logins.
3. **OpenSSH 8.9+ Hostbound Timed SSH Approvals (`op-remote ssh-request`):** For multi-command SSH, SCP, or `rsync` sessions, an agent requests one timed window (e.g., 15 minutes) pinned to exact `user@host` targets from Cloak's pinned `known_hosts` list (`ssh-keyscan` ED25519 fingerprints). Cloak verifies the cryptographic `publickey-hostbound-v00@openssh.com` host key on every signing request, rejects `ssh -A` forwarded-agent cascades from being cached, expires approvals on **dual wall + monotonic clocks** (so sleeping your laptop or rolling back the clock never extends a window), and lets you revoke any approval immediately with **Revoke** or `op-remote ssh-done <id>`.
4. **Hardened Reverse SSH Tunnel for Remote Cloud VMs:** Enter an SSH host alias from `~/.ssh/config` (for example, `devbox`) and click **Start Tunnel** (or **Install on Remote Host** to deploy `op-remote` and `git-ssh-sign` to `~/.local/bin` on the VM). Cloak forwards `secrets.sock` and `ssh-agent.sock` into `~/.op-broker/` on the remote Linux VM with `-T -a -x`, `ForwardAgent=no`, `PermitLocalCommand=no`, atomic symlink swaps, and automatic exponential-backoff reconnect—and terminates the tunnel automatically if you switch to **`Local only`** mode.
5. **Fail-Closed Policy & Secret-Free Rotating Audit Log:** Any malformed or unreadable `policy.json` fails closed (zero allowed vaults, zero SSH keys, zero timed approvals). Every approval, denial, vault block, key block, and revocation writes a secret-free JSONL entry to `audit.log` (automatically rotated at 10 MiB, `0600` permissions).

## Platform Notes

> **Windows Note:** Windows runs the shared Rust `cloak-core::secrets_broker` engine behind owner-restricted local Named Pipes with **Windows Hello** (`UserConsentVerifier`) biometric approval, installs `op-remote` / `git-ssh-sign` helpers, and supports remote Linux devbox reverse SSH tunnels (`All modes` / `Anon only`).

> **Linux Note:** Linux runs `cloak-core::secrets_broker` over `0600` owner-only Unix domain sockets verified via **`SO_PEERCRED`** with **Polkit / PAM** owner re-authentication, compatible `~/.op-broker/` socket symlinks, and remote reverse SSH tunnels.

## Quick Setup (3 Minutes)

1. **Install the local helpers:** Open **Local → Secrets & SSH Broker** and click **Install Local CLI** to place `op-remote` and `git-ssh-sign` in `~/.local/bin` and link `~/.op-broker/secrets.sock` and `~/.op-broker/ssh-agent.sock`.
2. **Allowlist vaults and SSH keys:** Choose **Edit policy.json** on Mac or **Edit Policy** where shown (or add vaults/keys inline) to set `allowed_vaults` (e.g. `["Agents"]`), `ssh_keys`, optional `git_signing_only` keys, and `ssh_approval_max_minutes`.
3. **Start the broker (and optional remote tunnel):** Click **Start Broker**. If you work on a cloud Linux VM, pin its ED25519 host key before installing the remote CLI. Use **Pinned SSH Hosts (known_hosts)** / **Pinned Known Hosts**, then **Install Remote CLI…** / **Install on Remote Host** and **Start Tunnel**. Across macOS `0.11.0 Beta (985)` and Windows & Linux `0.11.0-beta.1`, an old tunnel cannot overwrite the next attempt's status, Cloak distinguishes SSH startup from a verified connection, edits save in order, entries persist on failed host scans, and copying confirms only after the clipboard accepts the prompt.
4. **Verify without prompting:** Run `op-remote status` locally or on your remote VM—it checks socket reachability, policy health, and active approvals without triggering a biometric prompt.

## Use Cases

### Use Case 1: Giving a Cloud Devbox Agent Deploy Credentials Without Leaving Keys on the Server
Keep your production 1Password vault and SSH keys exclusively on your Mac or desktop. Start Cloak's reverse SSH tunnel to your cloud Linux devbox and drop Cloak's `<!-- op-broker:begin -->` instructions snippet into your repo's `AGENTS.md`. When your remote agent needs a deploy token or `rsync` access, your Mac prompts with Touch ID showing the exact secret reference or `user@host`, process, and reason—and closing your laptop or stopping the tunnel cuts off all access immediately.

### Use Case 2: Signed Git Commits Without Exposing Login SSH Keys
Mark your Git signing key with `"git_signing_only": true` in `policy.json` and configure Git's `gpg.ssh.program` to `~/.local/bin/git-ssh-sign`. Local or remote agents can request a biometric-approved Git commit signature, while any attempt to reuse that key for an SSH login to a server is hard-blocked (`blocked-not-git-signing`).

### Use Case 3: Layered Defense With Cloak Incognito Private Data Mask
Run `op-remote run --env-file .env --reason "Run staging migration" -- ./migrate.sh` so secrets exist only inside that child process's memory rather than in plaintext `.env` files. Meanwhile, **Cloak Incognito (`127.0.0.1:8742`)** ensures your coding agent cannot accidentally copy an injected credential into a cloud LLM prompt.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pair zero-disk credentials with Cloak's localhost LLM firewall (`127.0.0.1:8742`).
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — catch any secret before a single byte leaves to an external AI provider.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — automatically tear down remote SSH tunnels whenever you switch to **`Local only`**.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — launch or stop your remote cloud host tunnel straight from the **Cloud AI → Overview** broker status card.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Upstream credit:** Built on `nearai/op-broker` (MIT License, `https://github.com/nearai/op-broker`).
- **Implementations:**
  - macOS: `app/Sources/CloakChat/SecretsBroker.swift` (wire protocol, fail-closed policy parser, SSH agent proxy, dual-clock approvals, rotating JSONL audit) + `app/Sources/RegentsCloak/SecretsBrokerService.swift` (`LAContext` Touch ID/Login Password approver, reverse SSH tunnel supervisor, embedded `op-remote` / `git-ssh-sign`) + `SecretsBrokerView.swift`.
  - Windows & Linux: `core/crates/cloak-core/src/secrets_broker.rs` + `windows/src-tauri/src/secrets_broker.rs` + `windows/src/components/SecretsBrokerPane.tsx`.
- **Sockets & state paths:** `~/.local/share/op-broker/{policy.json,known_hosts,audit.log,secrets.sock,agent.sock}` (`0700` dir, `0600` files/sockets) with compatibility symlinks in `~/.op-broker/{secrets.sock,ssh-agent.sock}`.
- **Wire actions (`secrets.sock`, newline-delimited JSON):** `ping`, `read` (`refs`: 1–20 validated `op://Vault/Item/field` strings, `<= 320` chars prompt budget), `ssh-request` (`hosts`, `minutes`, `why <= 100` chars, optional `user`/`keys`), `ssh-done` (`id`).
- **SSH agent proxy (`agent.sock`):** Filters `SSH_AGENTC_REQUEST_IDENTITIES` (`11`) to `policy.ssh_keys`; parses `SSHSIG` namespace (`"git"` enforced for `git_signing_only`), OpenSSH 8.9+ `publickey-hostbound-v00@openssh.com` (`SSH2_MSG_USERAUTH_REQUEST = 50`), and `session-bind@openssh.com` (`27`) to detect and refuse caching for `ssh -A` forwarded requests.
- **4-state status:** Active across macOS, Windows, and Linux in `0.10.6`; remote SSH tunnels and remote `ssh-keyscan` automatically disable when `securityProfile == .localOnly`.

</details>
