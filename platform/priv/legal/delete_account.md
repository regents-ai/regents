# Account and Data Deletion

**Effective date:** December 9, 2026  
**Operator:** Regents Labs, Inc. (“Regents Labs,” “we,” “us,” or “our”)  
**Covered apps and services:** **Regents Mobile** (`com.regentslabs.mobile` on Android and iOS), **regents.sh**, and connected Regents Labs services.

You can request deletion of your Regents account and associated personal data at any time, even if you have already uninstalled Regents Mobile from your device.

## 1. How to request account deletion

1. Send an email to **[privacy@regents.sh](mailto:privacy@regents.sh)** with the subject line **Account Deletion Request**.
2. Send the request from the email address associated with your Regents account, or include the public wallet address or Privy account identifier linked to your account.
3. For wallet-linked accounts, we may ask you to verify ownership with a non-transactional signature or by authenticating through the same sign-in method used for the account. **We will never ask for your private key or recovery phrase.**
4. Once ownership is verified, we process deletion of your server-side account records within **30 days** and confirm by email.

## 2. What is deleted when you delete your account

When we complete an account deletion request, we delete or de-identify server-side records linked to your Regents account, including:

- Your Regents account profile, handle, and linked email or social login identifiers (including triggering deletion of your authentication profile with our authentication provider, Privy, where applicable).
- Paired AI agent links (Sign-in with Agent / SIWA pairings) and mobile companion registration metadata.
- In-app feedback messages and any optional screenshots you submitted through Regents Mobile or Regents Cloak.
- Private drafts and account preference records stored on Regents Labs servers.

## 3. Deleting data stored locally on your device

Regents Mobile stores local AI chats, downloaded on-device models (such as Gemma), Cloak Desktop LAN pairing tokens, and local wallet session keys **only on your device** (encrypted via Android Keystore / iOS Keychain and app-private storage). Regents Labs does not have a copy of this local data.

To delete local device data immediately without contacting us:

- **Android:** Open **Settings → Apps → Regents → Storage & cache → Clear storage**, or uninstall **Regents**.
- **iPhone:** Delete the **Regents** app from your Home Screen.

## 4. Deleting specific data without deleting your account

You can remove specific data while keeping your Regents account active:

- **Unpair an AI agent:** Open the **Agents** tab in Regents Mobile (or [regents.sh/account/agents](https://regents.sh/account/agents)) and remove or unpair the agent.
- **Delete local AI chats or downloaded models:** Delete individual threads or models directly inside Regents Mobile.
- **Delete feedback or support messages:** Email **[privacy@regents.sh](mailto:privacy@regents.sh)** with the subject **Partial Data Deletion Request** specifying the record to remove.

## 5. Data that may be retained or cannot be deleted

Certain records cannot be deleted or may be retained for limited periods as described in our [Privacy Policy](https://regents.sh/privacy):

- **Public blockchain records:** Smart account deployments, USDC transfers, staking transactions, and other onchain activity on Base, Ethereum, or Tempo are recorded permanently on public blockchains outside Regents Labs’ control.
- **Non-custodial wallet funds:** Deleting your Regents account does not seize or transfer funds held in your self-custodial smart account or external wallets. Export or transfer any funds you wish to keep before requesting account deletion.
- **Security, fraud, and legal compliance records:** Minimal authentication, anti-abuse, payment reconciliation, or legal compliance logs may be retained where required by law or to protect users and prevent fraud.
- **Rolling backups and SIWA audit logs:** Encrypted infrastructure backups are overwritten on a rolling cycle of up to **30 days**, and SIWA agent request-metadata logs automatically expire after **30 days** (they never store request contents).

## 6. Contact

For questions about account deletion or your privacy rights:

**Regents Labs, Inc.**  
Privacy email: **[privacy@regents.sh](mailto:privacy@regents.sh)**  
Privacy Policy: **[https://regents.sh/privacy](https://regents.sh/privacy)**
