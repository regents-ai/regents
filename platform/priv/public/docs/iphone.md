## Check your iPhone compatibility

| Capability | Requirement | What works |
| --- | --- | --- |
| **App compatible** | iPhone running **iOS 18 or newer** | Cloud chat (Venice or Boundless), paired agent status & payment review, Base USDC balance & owner-signed transfers |
| **Offline Inkling compatible** | **iOS 18+**, at least **8 GB RAM** and **13 GB of free storage** for the first download | After setup, Inkling 2 Mini can answer new messages without a network connection. |

## Install the beta

This guide covers **2.0.0 (24)**, approved for public TestFlight testing in December 2026. Check which build TestFlight offers you. The labels below may differ on another build.

1. Get [TestFlight from Apple](https://apps.apple.com/app/testflight/id899247664).
2. Open the [Public TestFlight invite](https://testflight.apple.com/join/3m3VVGjF) on your iPhone and tap **View in TestFlight**.
3. Accept the invitation and tap **Install**. For updates, open TestFlight and tap **Update** next to Regents.

## First steps

- Start a private chat. Choose Venice or Boundless for cloud chat or set up Inkling 2 Mini for offline chat on a compatible iPhone.
- Connect your iPhone, [Regents Cloak](/cloak) desktop app, and [regents.sh](/) web account with the optional three-device guide, or [set up an agent](/start) with a 10-minute pairing code to review its payment requests in the app.
- Check your Base USDC balance and transfers. You review and sign every payment yourself.
- Tap the top-left **`?`** button on any screen for tailored help or to send feedback directly with an optional screenshot.

## Offline chat & Airplane Mode (download before travel)

Installing the TestFlight app alone does **not** make your iPhone ready for offline chat. Download Inkling over Wi-Fi, then try a new message offline.

1. In **Chat**, open the **…** menu and tap **Settings**. Scroll to **On-Device Model (Apple Silicon MLX)**.
2. Tap **Download Inkling for offline chat**. The files total about 9.45 GB. If prompted, choose **Wait for Wi-Fi** to avoid using cellular data.
3. When you see **Installed**, stay on Wi-Fi and tap **Verify SHA-256 Integrity**. Build 24 looks up the file list online. Wait for the message confirming how many files verified.

### Try a new message offline

1. In **Chat**, open **… → New Chat**. Tap the model name at the top, find **On-device** and tap **Use Inkling 2 Mini**.
2. Check that the model name at the top reads **Inkling 2 Mini**. Turn on Airplane Mode and make sure Wi-Fi is off.
3. Ask a new question, such as “What are three things to pack for a hike?” A fresh reply confirms offline chat works. Saved messages alone don’t confirm that the model can answer.
4. Restore your usual connections. If you received no reply, check the selected model and the download status before relying on offline chat.

### If the download stops

Return to the same section in **Settings** and follow the status shown.

- To stop temporarily, tap **Pause Download**. If you see **Partial Download**, tap **Resume Download** on Wi-Fi. **Delete Partial Files** discards your progress.
- If you chose **Wait for Wi-Fi**, return here when connected. Tap **Resume Download** if available, or **Download Inkling for offline chat** if the download never started.
- If a download or file check fails, read the error and check Wi-Fi and free storage. In **Settings → Allowed connections**, **iPhone only** blocks downloads and online file checks.
- Once you resolve the error, tap **Retry Download** if shown. When **Installed** returns, verify the files again and repeat the offline check. If the error persists, tap **?** in Chat for help. Include the build number and error text.

[View the iPhone source on GitHub](https://github.com/regents-ai/ios).
