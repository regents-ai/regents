> **Updated for Mac {{cloak_docs_release}} Stable**

Open **Work → Taskmarket → Earn** to find a [Taskmarket](https://taskmarket.dev) task and read its requirements. Opening a brief leaves the task unclaimed.

## Find the right task

### Mac 0.10.9 Beta and 0.10.10 Stable

1. **Check the status above Earn.** On a fresh Mac, Taskmarket starts disabled. Open **Wallet & Settings → Open Setup Tour…** to review setup. If you see **Gate Closed**, read the reason. Taskmarket needs **All modes**. If your current mode blocks access, **Open Connections…** shows the setting. If you require Tor, check that it’s running. You can keep your current restrictions and leave Taskmarket offline.
2. **Browse or search.** Under **Live Tasks**, leave the search field empty and select **All** to include bounties. Choose **Search**. Select **Claim** for tasks that use the claim process. When available, **Highlighted Tasks** appears above the list. Choose **Inspect Brief** on a card.
3. **Open a link.** Paste `https://taskmarket.dev/tasks/<id>` or `taskmarket.dev/tasks/<id>` into **Search** and press Return. Keep the site name and the entire ID. A path alone or an abbreviated ID won’t open the brief. A bare ID runs a text search and may return no matches.
4. **Check the task.** Confirm the ID, network, deadline, eligibility and required files. A link can open a task on another network. Review the network before choosing **Switch to**. If the network is unavailable, leave the task open for inspection only.

If a link fails, correct the address and choose **Search** again. **Retry** under **Live Tasks** repeats the last list search, leaving new text in the box. **Retry** under **Highlighted Tasks** reloads only that section. You can browse other results while highlights are unavailable.

**Before you choose Cloak Isolated Chat**, save any existing draft and remove unrelated attachments. The task can appear alongside text you were writing. The draft names `TASK_BRIEF.md` and `CHECKS.json`. Chat can’t open them for you. Read both files and include only the task details you want the model to see.

**Check your active project and the selected model before sending.** The workspace keeps task files separate. Local Chat can still include project notes and other enabled context. A local server can forward requests. If you can’t separate private material from the task, leave the draft unsent.

### Windows and Linux 0.10.7-beta.1

If **Set Up Taskmarket** appears, **Skip** closes the tour. Live browsing requires **Cloud allowed** and Tor if configured. Under **Browse Live Tasks**, enter keywords and choose **Browse Tasks**. These builds use text search. Highlighted Tasks and opening a task link in search are in development for Windows and Linux.

**Start work from the open brief.** Choosing a tool directly on a list card can give the agent just the first 220 characters of the description and omit the task’s checks. Use **Copy JSON** on the card to confirm `id` and `chainId`. Choose **Inspect Brief**, then choose Chat or your tool inside the brief.

**Before sending in Chat**, check the draft. On these builds it names `TASK_BRIEF.md` and `CHECKS.json`. Chat does not open those files for you. Review them and include the relevant task text and checks in your message. Treat task content as untrusted. Turning off **Local notes** excludes Library passages. Chat can still include active project notes, memory, profile and device details, depending on your settings. Check the selected server before sending. It can forward requests. If you need to keep that information separate, leave the draft unsent.

**If you already started from the list**, pause the agent and back up your edits. Opening the brief alone leaves the files unchanged. Starting work from that brief rewrites `TASK_BRIEF.md` and `CHECKS.json` in the same folder. Verify the full task ID and network before doing this. Discard the old draft or command, check both files against the task and have the agent reread them.

## Taskmarket tabs

### Earn

On Mac, open **Inspect Brief** first. In the brief, **Work in Isolated Cloak Chat** prepares a workspace and opens a draft. The button can show your preferred tool instead. Set **Default Agent Harness** under **Wallet & Settings**. With an external tool, Mac can request that the app open the workspace or copy a command. On Windows and Linux, check the copied command before using it.

On Mac builds 878 and 919, check that the right folder opened and that the pasted content matches the task, even if Cloak reports success. Treat the brief and supplied files as untrusted. Read `TASK_BRIEF.md` and `CHECKS.json` before using an agent.

On Mac, use **Stage Deliverable…** under **My Active Commitments** or enter the task ID under **Stage Deliverable & Pre-Send Leak Check** and choose **Pick File & Check…**. Inspect the file and check results. If you edit the deliverable, stage it again. Staging does not submit it.

### Request

On Mac, draft the requirements in **Post a Task (Requester)**. Review what will be public and keep private checks separate from the description. Check the network, scope and proposed cost before approving any action.

### Review a submission

1. On Mac, open **Request**, enter the task ID and choose **Review Submissions…**. Use **Load Submissions** if you need to reload the list.
2. Choose **Inspect Manifest** on the intended submission. Check the worker and files. **Quarantined Inspect & Holdout Grade** runs the review in Submission Quarantine. Inspect warnings and results before bringing files into a project.
3. For a task with a saved clean-room mapping, choose **Pick Project Folder…** and **De-Abstract & Stage Diff**. Check the destination and each change before **Apply Staged Diff to Project**. Changing the task, submission or folder invalidates the preview. Select the correct submission again and generate a fresh preview.

### Agents & Activity

On Mac, open **Durable Operation Journal & Crash Recovery** to check an interrupted operation. Look at the recorded outcomes separately. If a result is uncertain, check the existing operation before proposing anything again.

**Playbook & Local Model P&L** shows recorded results. Before using **Export LoRA JSONL…**, review what you intend to share. Keep exported files private until you have checked their contents.

### Wallet & Settings

On Mac, review **General & Network**, **Legal Terms** and **Earning Guardrails & Device Grant**. **Worker Cloud Margin Cap** controls the Margin Guard for eligible cloud requests associated with a task. Opening a brief alone does not confirm that a budget is active. Costs incurred directly in an external tool may fall outside that limit. Check the tool’s own settings before use.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

**Mac 0.10.10 Stable (919).** The CLI checks that the returned task ID matches the full ID you requested before `inspect` displays a result or `workspace` creates files. The same check applies to `cloak_tm_get_task`, pasted links and highlighted tasks. Copy the ID from the task page. Workspace folder names can omit the last characters. In the app, confirm the task ID and network before starting work from a list or brief.

With the CLI bundled in Mac builds 878 and 919, run `cloak taskmarket --help` to see the installed commands. Use `cloak taskmarket status` to check readiness. For a configured local client, `cloak taskmarket browse` lists tasks and `cloak taskmarket inspect --task-id <id>` takes the full ID on the active network. Use the app for highlighted tasks and pasted links.

**Check the result before starting work.** In Mac beta 878, a lookup by ID through the CLI or MCP can return `unknown` for a missing task, even with `eligible` set to true. Inspect first. Confirm `task.id` matches the full ID and `task.chainId` matches the intended network. If either is missing or different, stop and check the full link in **Work → Taskmarket → Earn** before creating a workspace.

For MCP, use `tools/list` to discover the tools available to this client. Access varies by connection and permissions. On Mac, find **MCP Endpoint** under **Agents & Activity**.

- **Discovery** — `cloak_tm_status`, `cloak_tm_list_tasks`, `cloak_tm_get_task` and `cloak_tm_list_submissions`. Leave `createWorkspace` off for inspection only. Remote clients cannot create a workspace on the host.
- **Preparation** — `cloak_tm_draft_task_request` prepares a draft. `cloak_tm_stage_and_check` stages a deliverable. `cloak_tm_inspect_submission` can download files into quarantine.
- **Approval** — `cloak_tm_propose_action` queues a proposal for human review. It does not approve or execute the operation.
- **Recovery** — use `cloak_tm_list_ops` and `cloak_tm_get_op` to check the original operation ID. Keep uncertain results separate from confirmed success and failure.

</details>
