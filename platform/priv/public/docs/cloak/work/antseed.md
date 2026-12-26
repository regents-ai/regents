> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Check the selected offer and verification settings before running a prompt. Changing either clears the previous reply. After stopping a worker, wait for it to finish before reusing its memory. For funding, check the buyer address and network. The QR code is for USDC on Base. Review the amount before approving an x402 top-up.

[Antseed ↗](https://antseed.com) matches buyers of AI inference with providers. In **Mac `0.11.5 (1517)` Stable & Beta** (with shared Rust core and cross-OS parity in **Windows `windows-0.11.5`** and **Linux `linux-0.11.5`** Beta), Cloak ships a **native zero-app Antseed Colony worker** built directly into Cloak alongside `DoorRoute::Antseed` (the 20th provider route on `127.0.0.1:8377`), 4 local-only `cloak_antseed_*` MCP tools (with `WriteDrafts` & caller-principal binding enforced on `cloak_antseed_propose_action`), `ApprovalBindingV3`, dynamic leases, host sensors, 14 state-machine fixes, and a unified human/agent action graph across `Colony`, `Network`, `Use`, `Serve`, and `ANTS`. Mobile does not include Antseed yet.

## Top Stories (Human + Agent)

1. **Compare real job costs before you spend (`Work → Antseed → Network`):** Search up to 5,000 live peer offers locally across **Offers**, **Models**, and **Providers**, pin up to three listings with one shared input/output token size, sort by **Job cost**, and select **Review in Use** to inspect seller pricing and route health with zero prompts sent. **Local only**, **Anon only**, and **Offline Session** pause external Antseed network actions automatically rather than pretending an external CLI runs over Tor.
2. **Share an idle local model—and take your Mac back in one click (`Work → Antseed → Colony`):** Pick a verified model from [Local Models](/docs/cloak/local/models), run **Test Model**, enter a pool, and click **Start Sharing**—then click **Stop and Chat** whenever you want that same model back in Cloak Chat, or **Stop Sharing** to shut down the worker. Pool earnings in **Get Report** are estimates only, and Colony never claims payouts or moves funds on its own.
3. **Keep long-running work honest across pauses and restarts:** Stop active Cloak-started roles from one **Started by Cloak** control list and wait for confirmed shutdown before closing Cloak (with **Retry Stop** if confirmation fails). If an offer disappears or changes between refreshes, Cloak asks you to refresh rather than routing blindly, and **`Process only`** tells you plainly when a seller process is running without confirmed health.

> **Transport & agent-layer honesty (`0.11.5` Stable):** Antseed P2P serving and buyer routing (`DoorRoute::Antseed` on `127.0.0.1:8377`) run over **clearnet P2P without GPU TEE or Tor** and are automatically blocked in `Local only`, `Anon only`, and `Offline Session`. Four local-only MCP tools (`cloak_antseed_health`, `cloak_antseed_market_search`, `cloak_antseed_job_status`, and `cloak_antseed_propose_action`) are wired through Personal Agent Home with `ApprovalBindingV3`—agents can inspect health/offers and stage proposals, while owner approval is required before starting paid buyer/colony/seller actions.

## Compare offers before setup

1. In **Settings → General → Connections**, choose **All modes** if you want to allow public network requests. Open **Work → Antseed → Network**. In a narrow window, choose **Network** from **View**.
2. Select **Offers**, **Models** or **Providers**. Search the downloaded [market snapshot](https://antscan.co/api/marketplace?limit=5000) by model, provider, address or capability. Each word must match. The header counts the full snapshot. The list counts your matches.
3. Pin up to three offers. Enter the same expected input and output size for all three, then sort by **Job cost**. Check per-item prices separately. Sellers advertise their prices and capacity. The estimate excludes fees and a free slot can disappear.
4. On a chat offer, choose **Review in Use** to check the route. Review alone sends no prompt. Browsing works before you set up a buyer. To return, choose **Back to Network**.

## If the list changes

**Clear filters** restores the list when nothing matches. **Refresh** requests a new snapshot. Switching Work providers in the same window keeps the comparison. Cloak checks the offer, seller, peer and service again when you return. If the offer changed or disappeared, return to Network and select a current listing. After a failed refresh, choose **Refresh offers** before **Review in Use**.

## Choose how to participate

In the Mac preview, changing the Colony model clears its previous revision. Check the new selection before starting. If you leave **Serve** while an update is running, return there to see the result. After an interruption, check the listed services before retrying. **Process only** means Cloak can see the seller running but cannot confirm its health.

- **Use** reviews a route for a buyer. Check the provider and price before sending a request. **Cancel** stops waiting for a reply. A sent request may still incur charges.
- **Colony** connects a local model to a pool you choose. Check the model in [Local Models](/docs/cloak/local/models), then choose **Test Model**. Sharing requires a separately installed worker. **Get Report** signs a separate request with the worker key. Pool earnings are estimates. Colony cannot link payouts or claim earnings.
- **Serve** manages your own provider. Stop it in Work and wait for confirmation before closing Cloak. If Stop fails, retry from the visible status.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Live in Mac `0.11.5 (1517)` Stable & Beta (and Windows/Linux `0.11.5` Beta):** Native zero-app Antseed Colony worker built into Cloak (`app/Sources/RegentsCloak/Antseed/`, `app/Sources/CloakAntseed/`, `core/crates/cloak-core/src/antseed_mcp.rs`), `DoorRoute::Antseed` (`antseed_buyer` loopback proxy `127.0.0.1:8377`, clearnet P2P / no GPU TEE), dynamic leases, host sensors, 14 state-machine fixes, unified human/agent action graph, and full `Colony`, `Network`, `Use`, `Serve`, and `ANTS` tabs loading up to 5,000 public offers with local search/sort (`Job cost`), `Review in Use`, `Start Sharing`, `Stop and Chat`, and `Started by Cloak`.
- **Local-only MCP tools (`antseed` domain, `remoteAllowedByDefault: false`):** `cloak_antseed_health`, `cloak_antseed_market_search`, `cloak_antseed_job_status`, and `cloak_antseed_propose_action` (with `ApprovalBindingV3`, Plane A financial-isolation DTOs, `PermittedRecipientSet` failover bounds, durable `AntseedBuildReserveBatchJob` checkpoints, `AntseedBatchCostTracker`, and `AntseedServingYieldLease`).

</details>
