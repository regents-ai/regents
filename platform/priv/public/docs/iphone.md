## Check your iPhone compatibility

| Capability | Requirement | What works |
| --- | --- | --- |
| **App compatible** | iPhone running **iOS 18 or newer** | Cloud chat (Venice or Boundless), paired agent status & payment review, Base USDC balance & owner-signed transfers |
| **Offline Inkling compatible** | **iOS 18+**, at least **8 GB RAM** (iPhone 15 Pro / iPhone 16 series or newer), and **13 GB free storage** | Local on-device Inkling 2 Mini chat without network access — **only after** downloading the model asset |

## Install the beta (Build 2.0.0 (24) · Approved)

1. Get [TestFlight from Apple](https://apps.apple.com/app/testflight/id899247664).
2. Open the [Public TestFlight invite](https://testflight.apple.com/join/3m3VVGjF) on your iPhone and tap **View in TestFlight**.
3. Accept the invitation and tap **Install**. For updates, open TestFlight and tap **Update** next to Regents.

## First steps

- Start a private chat. Choose Venice or Boundless for cloud chat on any iOS 18+ iPhone, or download Inkling 2 Mini for offline chat on compatible 8 GB+ devices.
- Connect your iPhone, [Regents Cloak](/cloak) desktop app, and [regents.sh](/) web account with the optional three-device guide, or [set up an agent](/start) with a 10-minute pairing code to review its payment requests in the app.
- Check your Base USDC balance and transfers. You review and sign every payment yourself.
- Tap the top-left **`?`** button on any screen for tailored help or to send feedback directly with an optional screenshot.

## Offline chat & Airplane Mode (download before travel)

**Important:** Installing the TestFlight app alone does **not** make your iPhone ready for offline chat. An iPhone without the downloaded Inkling 2 Mini model asset cannot run offline inference.

Before traveling or going offline:
1. Confirm your iPhone has **at least 8 GB of memory** and **13 GB of free storage**.
2. Connect to Wi-Fi, open **Control Deck** in Regents, and download **Inkling 2 Mini** (Build 23+ enforces **Wait for Wi-Fi** by default so cellular links never discard paused checkpoints unless you explicitly tap **Download Anyway**).
3. Wait until Control Deck confirms the model download is complete before disconnecting from the network.

In **Build 2.0.0 (24)**, SIWA agent pairing, native sheet navigation with guaranteed Back/Close exits, contextual **`?`** Help & direct feedback, and the optional Phone + Cloak Desktop + Web guide join encrypted-at-rest Airplane Mode snapshots (Wallet balances, Receive QR codes, paired agents, spend guardrails, and payment request history) and offline-aware Hybrid Auto routing.

[View the iPhone source on GitHub](https://github.com/regents-ai/ios).
