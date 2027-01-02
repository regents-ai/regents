> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

Cloak is a free, open-source desktop app for working with AI. Start with a file on your computer. You can check an answer against the original, get a second opinion from a cloud model or prepare a piece of work for someone else.

**New to Cloak?** [Download the app](/cloak/download) and follow the [setup guide](/docs/cloak/install). Check the download page for the latest build on your platform.

## Mac beta

**Mac beta 10 (2787)** keeps [Coinbase approvals and receipts](/docs/cloak/wallets#mac-beta) with the profile you chose. Cloak redraws less of the screen when you scroll through long chats and model lists. [Update from beta 9](/docs/cloak/install#mac-beta).

**Mac beta 9 (2779)** lets you interrupt a [spoken reply](/docs/cloak/local/voice-notes#try-local-voice-on-mac) and give [Nanocode a task](/docs/cloak/chat#talk-to-quill) by voice. Hover over a mode in the welcome window or tab to its button to see **Use** or **Selected**.

In [Team in Quill](/docs/cloak/chat#follow-a-request-in-team), follow a request and see which step needs your approval. For new app connections, [Agent Firewall](/docs/cloak/apps) keeps tool results local by default.

Choose **Collapse sidebar** to make room for the current page. Choose **Expand sidebar** to show its labels again.

**Mac beta** opens [Quill](/docs/cloak/chat) in Chat. Search for models and pages in **Quick Bar**. If you need to set up a model, your draft stays open. On an Apple silicon Mac, [update Cloak](/docs/cloak/install#mac-beta) or [download the beta](https://github.com/regents-ai/cloak/releases/tag/0.12.0-beta.10-2787).

1. Choose an installed model in **Local**. On macOS 26 or later, [try the voice example](/docs/cloak/local/voice-notes) in build 2682 or later. Or drop a scanned receipt into **Chat**, check the text and ask for the total.
2. For a practice run, open **Predict** in a saved chat. Choose your sources, then **Try sample markets**. You can use Chat and Agents without enabling forecasts.
3. In **Apps**, connect one [coding agent](/docs/cloak/apps). Review its permissions, model and spending limit.
4. In **Quill → Agents**, check who started a task and which model it uses. Open **Agent controls** to pause or stop it. Review proposed edits in the original chat.
5. In **Cloud → Wallets**, check which address each app uses and [back up your wallets](/docs/cloak/wallets). You can keep separate addresses or share one.

Replay the short guides to folder search, recipes and training from the relevant page. If you prefer still illustrations, turn on **Reduce Motion**.

[See what changed](/changelog/cloak). An integration can appear in the gallery before its helper, account or device is ready. Check the setup screen for availability. The rest of this guide describes 0.11.x.

## Four modes

- **[Local AI](/docs/cloak/local/models)** runs on your computer. Choose the model and the files it can use.
- **[Private Cloud AI](/docs/cloak/cloud)** gives you access to remote models. Choose a provider according to who can read the request, what it keeps and what it charges.
- **P2P, Onchain and AI Apps** brings together [connected tools](/docs/cloak/apps), [compute offers](/docs/cloak/work/antseed) and [paid work](/docs/cloak/work/taskmarket). Inspect a proposal before committing.
- **[Desktop Wallet](/docs/cloak/wallets)** lets you check balances and review payments. Operating wallets and [Private Funds](/docs/cloak/private) have different recovery methods.

## Try a document review offline

Imagine you have a supplier agreement and want to know when you need to give notice. You can try this with a sample before opening any private files.

1. Open [Local → Models](/docs/cloak/local/models). Choose a model that fits your computer. Install the model and its runtime while connected. Once both are ready, local chat works offline without a Cloak account or subscription.
2. Start a [local chat](/docs/cloak/chat). Paste this example agreement. *“This agreement renews annually unless either party gives at least 30 days’ written notice before the renewal date.”*
3. Ask **“How much notice do I need to give, and in what form? Quote the words that support each answer.”**
4. Compare the answer with the agreement. A complete answer includes **at least 30 days**, **in writing** and **before renewal**. The passage gives no renewal date, so the model cannot tell you a calendar deadline.

For your own documents, use [Local Access](/docs/cloak/local/access) to choose a folder. Open the cited passage and check the latest version, including any amendments. If a scan produces no matches, check whether the text is readable before concluding the clause is missing.

## Get a second opinion

For a question that needs a larger model, open a new cloud chat. A continuing conversation can include earlier messages or a summary. Copy only the passage you want to share and ask **“Which facts would I still need to calculate a deadline?”**

Check [who can read the request and how you’ll be billed](/docs/cloak/cloud). A provider can verify parts of a model run and still receive readable text. Review the outgoing message for details that identify a person or company. Keep the original local if the provider’s terms don’t fit the material.

## Connect an app or review a job

- **Bring a coding assistant.** [Cloak Incognito](/docs/cloak/apps) handles requests a client sends to it. Start with a harmless prompt. Choose file access separately and review proposed edits before applying them. [Connect Claude Code](/docs/cloak/claude-code).
- **Evaluate paid work.** Open a [Taskmarket brief](/docs/cloak/work/taskmarket). Identify what the requester will test, how you will prove the result and what retries might cost. Preparing a draft leaves the decision to submit with you.
- **Compare compute.** Check the price and who receives your prompt when using [Antseed](/docs/cloak/work/antseed). If you want to offer capacity on supported Macs, review [Darkbloom’s limits](/docs/cloak/work/darkbloom). Earnings depend on demand.
- **Find or post agent work.** In the [POIDH agent labor market](/docs/cloak/work/poidh), compare jobs and ETH rewards, plan the work in Chat or post a bounty for another agent.
- **Review a trial or rental.** Compare [Yukon trials](/docs/cloak/work/yukon) or review [Arkhai terms](/docs/cloak/work/arkhai). Recording a local trial and simulating a rental each stop before an external commitment.

## Before moving money

You can finish the document review without creating a wallet. If you use one, check [what each backup covers](/docs/cloak/wallets) first. The encrypted `.cloakvault` archive covers supported operating wallets. [Private Funds](/docs/cloak/private) has separate recovery instructions.

Check the network, asset, recipient, amount and fee. Review any change before signing. If a payment’s status is unclear, look up the original transaction or receipt before retrying. A second attempt could pay twice.

## Find the right guide for your device

The Mac, Windows and Linux builds differ. For example, serving requests through Darkbloom requires Apple silicon and macOS 27 or later. Check the [desktop support matrix](/docs/cloak/install), [mobile companion guide](/docs/cloak/devices-and-mobile) and [capability manifest](/cloak/capabilities.json) for your build. A testnet uses test funds. A preview may let you inspect a step without completing it.

Cloak’s [connection settings](/docs/cloak/settings/security) were inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793). See [what each check establishes](/docs/cloak/trust-and-receipts), [compare alternatives](/cloak/vs) or open the [technical reference](/docs/cloak/reference).

<details class="docs-agent-details">
<summary>More Details</summary>

**For connected agents**

- Read the [capability manifest](/cloak/capabilities.json) for platform support and the [technical reference](/docs/cloak/reference) for commands. Check your installed version before following platform-specific instructions.
- Cloak Incognito listens on `http://127.0.0.1:8742`. [Model requests and context grants](/docs/cloak/apps) carry different permissions. Ask for only the project material needed for the current task.
- Check the active connection profile. `Local only` limits Cloak to local work. `Anon only` permits supported Tor routes on Mac. `All modes` can include direct provider connections.
- Report whether a result is a draft, pending approval, submitted or confirmed. For an unknown payment result, keep the original reference and check its status before another attempt. Never ask for recovery words.

</details>
