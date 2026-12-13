> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

[Antseed](https://antseed.com) matches buyers of AI inference with providers. The full walkthrough below covers **Mac 0.11.0 Beta (985)**, **Mac 0.10.10 Stable (919)**, and **Mac 0.10.9 Beta (878)**. **Windows and Linux `0.11.0-beta.1`** add read-only **Antscan Network** offer browsing under Local Work (while full Antseed Use, Colony, and Serve controls remain Mac-only). Mac 0.10.8 shows a placeholder, and mobile does not have this workspace yet.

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

The preview loads a public snapshot of up to 5,000 offers. Search and sorting run on the Mac. A pinned offer records the comparison choice only. A price estimate, a selected route and approval to spend are separate decisions.

</details>
