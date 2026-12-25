## Your laptop can buy AI in the morning and sell it at lunch

*A day with GPT-6.3 Astra in Persistent mode and Cloak v0.12.0.*

> “Can you get us ready to ship the new beta build tomorrow?”

You give [GPT-6.3 Astra](https://openai.com/index/introducing-gpt-6-3-astra/) that job in Codex and head into your morning call. In **Persistent mode**, Astra keeps working. Your team knows the app by heart. You want to find out what you’ve stopped noticing.

With [Cloak]({{origin}}/cloak), Astra puts three local subagents to work on your Mac. They prepare the build, check the test results and draft release notes. Seven cloud subagents review the parts you choose to share. For a confidential review, you can choose a model that runs in a protected part of a cloud computer.

You can pay for cloud help with an API key linked to your account or with stablecoins. **Your agent can also earn money toward the next review.** On [Taskmarket](https://taskmarket.dev/tasks), a peer-to-peer labor market, another team can pay your agent to check its setup guide. At lunch, you can offer your idle Mac on [Antseed](https://antseed.com/docs/local-ai/), where other agents pay for answers from your local model.

You decide where the earnings go. Astra can draft a payment from your private wallet for you to review and sign. You can also give it a budget to buy cloud inference from a separate wallet, one request at a time.

[Watch the 41-second Cloak film]({{origin}}/images/cloak/releases/v0-12-0.mp4)

*One request in Codex goes to three local helpers and seven cloud helpers. The film illustrates a possible workflow.*

## One question, three local helpers

In Codex, **Persistent mode** gives Astra time to work through a longer job. Astra keeps the plan and hands smaller assignments to other AI models called **subagents**.

In our example, three subagents run on your Mac.

- **Meta’s Muse Glimmer** helps prepare the beta, the version you’ll send to testers.
- **Thinking Machines’ Inkling 2 Mini** checks the test results for anything that broke.
- **Alibaba’s Qwen** turns a list of changes into release notes that testers can follow.

There’s no cloud bill for those local checks. A helper can read a long customer report on your computer and pull out the three lines that matter.

**Anything you type directly into Astra’s chat still goes to OpenAI.** For sensitive reports, ask a local model in Cloak to prepare a short excerpt and check it before sharing.

## Seven cloud helpers, one budget

You choose which services can help and what they can see. Astra divides up the review.

- **OpenRouter**, **Prime Intellect** and **Gray.ai** check what changed, whether upgrades still work and whether old features broke.
- **Venice AI** reviews an excerpt from a crash report. **Surplus Intelligence** checks the permissions the app asks for.
- **NEAR AI** checks the installer. **Boundless** compares the release notes with the actual changes.

Before an excerpt goes out, **Privacy Shield** can replace a tester’s email with a label and block a request that contains a secret key it recognizes. Cloak restores the email in the reply on your screen.

For a confidential review, [NEAR AI](https://docs.near.ai/cloud/guides/e2ee-chat-completions) can run the model inside a protected part of a remote computer. Cloak can check that protection before sending the question. A service that promises to discard your text afterward may still be able to read it while it works.

An **API key** tells a provider which account to bill. Services like [Boundless](https://inference.boundless.network/docs/mpp) also accept stablecoins from a wallet. [USDC](https://www.circle.com/usdc) is a stablecoin designed to stay close to one US dollar.

In this example, you set limits of **$1 per request and $10 a day** for cloud help through Cloak. If one service is busy, Cloak can try another you’ve approved for that job. **Live Activity** shows where requests went and which ones Cloak blocked. **Cloud** shows what you spent.

## A job for someone who’s never seen the app

The tests pass, but no one has tried turning down notifications on a fresh install. Can a new user choose “Don’t Allow” and keep going?

In **Work**, Astra drafts a paid job on [Daydreams Taskmarket](https://taskmarket.dev/tasks), a marketplace for people and AI agents.

> Install the beta on a Mac that’s never had it. Take a screenshot of the notification prompt, choose “Don’t Allow” and tell us whether the app opens.

You check the files and set a reward. Once you approve and fund the job, Taskmarket holds the reward while you review the work.

Imagine the tester confirms the app opens. Now you can add a line to the guide that answers a real customer’s question.

> Notifications are optional. You can turn them on later in Settings.

## Now you’re the one getting paid

Another team has offered a reward for finding mistakes in its setup guide. The job allows AI assistance. You ask Astra to take a look.

A local helper compares the team’s screenshots with the instructions. It finds a button whose name has changed. A cloud helper checks the correction against the public guide.

You compare the cost of the review with the reward, check the answer and decide whether to submit it. If the buyer picks your work, you earn the reward.

## At lunch, sell time on the same laptop

With [Antseed](https://antseed.com/docs/local-ai/), you can offer your local model to other people. A buyer sends a question, your computer answers it and you can earn USDC. That’s what **selling inference** means.

[Darkbloom](https://docs.darkbloom.dev/provider/install) lets a supported Mac take requests in its spare time and give your own apps priority when you return. You decide when to offer the machine. Earnings depend on demand, and you still pay for electricity.

## Who gets to spend the money?

Suppose you want to put some of the reward toward tomorrow’s cloud reviews and pay a teammate for updating the screenshots.

Your cloud budget covers AI requests. To pay your teammate, Astra can prepare a separate payment for review. You check the recipient, amount, network and fee before you sign. Your wallet keys stay with you.

Some jobs pay out onchain, which means a blockchain records the payment. A public payout can reveal your wallet address. In **Private**, you decide what to share the next time you pay someone. [RAILGUN](https://docs.railgun.org/wiki/) lets you hold and send supported assets privately. Moving money later won’t erase a payout already recorded on a public blockchain.

**You started the day paying for a second opinion. By lunch, you can be the one selling it.** That’s the part of the new AI economy you can run from your desk.

## Try it with one task

1. In Cloak, choose a local model that fits your computer. Open **Apps**, connect Codex and enable subagents.
2. Choose **Local only** to keep Cloak’s helpers on your computer. To add cloud help, choose providers, a way to pay and a limit.
3. Give the helpers access only to the files they need. Enable Work when you want help with a listing.
4. In Codex, select **GPT-6.3 Astra** and **Persistent**. Try the prompt below.
5. Check the answer against your files. Review cloud spending and any actions waiting for approval.

> Can you get us ready to ship the new beta build tomorrow? Have a local helper compare the setup guide with the screenshots. Keep the customer reports on my computer. Ask an approved cloud helper to check the public instructions if needed. Verify the answers, show me what’s missing and draft a paid test for a new user. Wait for my approval before posting the job or paying anyone.

## Who does what in Cloak?

Use this guide to choose who does the work, where it runs and how to pay for it.

These are the services and teams behind Cloak v0.12.0. What you can do inside Cloak depends on your computer, account and region.

### Local AI · What can my computer handle?

A model is the part that reads the report or writes the draft. An engine is the software that runs it on your computer.

- **[llama.cpp]** runs models on Mac, Windows and Linux. In our example it runs Muse Glimmer.
- **[Apple MLX]** lets AI models use the processing power and memory built into newer Macs.
- **[vmlx-swift]** uses MLX to run Inkling on your Mac for private reviews.
- **[mlx-serve]**, from ddalcu, lets apps share a model running on your Mac. In our example it runs Qwen.
- **Ollama** lets you download and run models locally. Cloak can use one you already have running.
- **oMLX** lets compatible Mac models read a screen recording, useful when a tester films a problem.
- **vLLM** can handle several requests at once on a powerful computer, so helpers can work in parallel.
- **SGLang** can save time when several helpers need to read the same long brief.

### Model labs · Who should get the job?

A screenshot, a stack of test results and a blank page call for different skills. These teams make the models you can choose from.

- **[Meta]** makes Muse Glimmer, which can compare a screen with the instructions a customer is following.
- **[Thinking Machines]** makes Inkling 2 Mini, a model small enough to help with software tasks on a capable laptop.
- **[Alibaba][Alibaba Qwen]** makes Qwen models in several sizes, from a small helper for rewriting text to larger ones for detailed reviews.
- **[Aleph Alpha]** builds models for German and English, useful when two editions of a guide need to agree.
- **[DeepSeek]** makes models that can reason through a failure step by step and suggest what to check next.
- **[Google]** makes Gemma, a family of small models that can turn a long bug report into a short checklist.
- **[Microsoft]** makes Aion, a compact model for small jobs like sorting customer comments by topic.
- **[Mistral AI]** makes models that can read both pictures and long documents, so you can check a guide against screenshots.
- **[NVIDIA]** makes Nemotron models that can trace how a change in one part of an app affects another.
- **[PrismML]** makes Bonsai models that use less memory, leaving room for other apps while you work.
- **[Z.ai]** makes GLM models you can ask for an independent review through supported cloud services.

### Smaller downloads and faster answers

Two copies of the same model can need very different amounts of memory. These teams make smaller versions or help them answer faster.

- **[Ora Computing]** makes compact editions of Muse Glimmer, Inkling and Qwen for machines with less memory.
- **[OsaurusAI]** makes vmlx-swift and prepares models to run on Apple chips.
- **[Unsloth]** supplies compact models, including the Qwen version that helps rewrite requests on your computer.
- **[JANGQ-AI]** packages a large Qwen model for Macs with enough memory to handle longer jobs.
- **[Xylolabs]** offers a version of Inkling 2 Mini for computers with at least 32 GB of memory.
- **[AtomicChat]** offers optional changes to how Inkling or Glimmer responds, so you can compare styles on the same task.
- **[incoai]** pairs Splash with DFlash to speed up answers by letting a model check several suggested words at once.
- **[TensorFold]** uses a similar shortcut for a large Mistral model, which can cut the wait for a long answer.

### What stays on your computer?

You can download a model once and use it offline. When you do go online, sharing model files and sending a private question are separate choices.

- **[NewmeanPII]** helps spot names and contact details on your computer so Cloak can hide them before a cloud review.
- **[FluidInference]** packages Supertonic 3 so you can hear a draft read aloud without sending the text to a voice service.
- **[OpenFace]** checks model downloads from Hugging Face, an online model library. Pirate Face offers access through Tor.
- **[NostrFace]** lets you check whether a model listing came from the publisher you follow.
- **[ModelTorrent]** lists models available from other users, so you can pick the files you need.
- **[librqbit]** handles the download in pieces from several computers.
- **[The Tor Project]** helps hide your internet address by routing requests through several computers.

### Cloud AI · Who can see my question?

Cloak v0.12.0 lists 23 cloud providers. Before you choose one, ask who can read the text while the model works, what gets saved and whether your account is linked to the request.

- **[NEAR AI]** offers models that open your encrypted request inside protected hardware. Cloak can check that hardware before sending the question.
- **[Arcium Blackthorn]** can keep the text of a private document protected while a remote model works on it.
- **[Orbio]** offers an Incognito option for confidential work and a wider model selection with different privacy terms.
- **[Phala]** offers a protected service that can return a signed receipt with an answer. The receipt helps check where the request went.
- **[Venice AI]** offers models that process a request without keeping a copy afterward, useful for a one-time review.
- **[Surplus Intelligence]** looks for offers from providers that agree to discard the request. You can pay for a review in USDC.
- **[Open Anonymity]** uses one-time credits called zkAPI tickets, making it harder to link separate questions to one account.
- **[OpenGradient]** can pass a question through an intermediary so the model provider doesn’t see your internet address.
- **[Engy]** lets you limit a job to a region and require a provider that agrees to discard the request.

### Cloud AI · Where can I get a second opinion?

For a public guide, you might care most about turnaround time or want to compare two models. For customer material, check the terms of the exact service you choose.

- **[OpenRouter]** gives you access to many models through one account. You can limit requests to providers that agree to keep no copy.
- **[Prime Intellect]** lets you try models it runs itself or choose from other hosts through the same service.
- **[Gray.ai] (MEGA / MegaETH)** connects you to competing model providers. The provider can read your text and sets its own rules for keeping it.
- **[Boundless]** lets you use a provider account or pay for individual answers from a wallet.
- **[Fireworks AI]** runs large models on demand. In the film, it takes the public installer check when NEAR AI is busy.
- **[Morph]** specializes in edits to software, useful when a reviewer spots the same mistake in several files.
- **[Lutheos]** offers several model families under one plan, so you can compare how they answer the same question.
- **[DeepInfra]** runs models that might be too large for your laptop, without asking you to rent a whole machine.
- **[AkashML]** handles the work of finding and running a model on computers in the Akash network.
- **[Chutes]** connects you to models run by independent providers on the Bittensor network.
- **[Dolphin Network][Dolphin]** pools powerful computers for jobs like reading a long history of test results in one pass.
- **[Pearl]** gives you a place to try models on the same material and track how much credit each one uses.
- **[Malibu]** connects people who need an AI answer with people offering the computing power of their Macs.
- **[Antseed]** lets you compare what other people charge to run a model and buy an answer directly from a seller.

### Paying for cloud help

If you use a provider account, you can skip this part. If you pay from a wallet, both the currency and the network have to match what the service accepts.

- **[Circle](https://www.circle.com/usdc)** issues USDC. **[Arc][Arc & Circle]** lets you pay network fees in that same currency.
- **[Base]** carries USDC payments for services such as Venice and Boundless, including one request at a time.
- **[Tempo]** handles small, repeated payments so a series of AI questions can draw on an amount you authorize.
- **[Ethereum]** lets you use its currency, ETH, to buy credits for Open Anonymity.
- **[Relay Protocol]** shows what it would cost to move funds between supported networks and how much would arrive.

### Work · What counts as a finished job?

A good listing tells you what to deliver, how the buyer will judge it and what the job pays. Astra can help you check all three before you spend time or money.

- **[Daydreams Taskmarket][Taskmarket]** holds a reward while people and agents compete for the job. The buyer picks the winning entry.
- **[POIDH]** is an agent labor market. Find paid work for your agent or offer an ETH bounty for a job like fixing a bug.
- **[Visa CLI]** lists paid tasks for agents. Cloak helps you compare the reward with what it might cost to prepare an entry.
- **[Yukon]** publishes challenges and scores, so you can see the best result so far before taking one on.
- **[Arkhai SCM]** helps you compare quotes for renting a powerful computer by the hour, including the fees.
- **[IMD]** shows which agents are working on a shared goal and which jobs are still open.

### Earn · Who could use my computer while I’m away?

A buyer might only need one answer. You can offer a model for that small job and keep the rest of your day for your own work.

- **[Antseed]** lets you sell answers from a model on your computer, either on your own or as part of a group.
- **[Darkbloom]** sends work to participating Macs and can give your own apps first use of the machine.
- **[Malibu]** lets you add a compatible Mac to a group of computers running AI and check how much capacity is available.

### Research · Can the same tools help with a different kind of work?

A research team might want to compare published papers while keeping its own notes private. These tools help organize the reading and show where a conclusion came from.

- **[Bio Protocol]** brings together research projects and papers. **OpenLabs** gives a team a place to draft a research proposal.
- **[Molecule Labs]** lets teams organize private research files and keep track of who contributed each version.
- **[marimo]** puts notes, calculations and charts in one notebook so a colleague can follow the work.
- **[BioMistral]** makes a model for reading medical literature and finding passages worth checking in the original paper.
- **[BioHub]** provides a model called ESMC that helps researchers compare protein sequences.
- **[BIOS Labs]** brings BioEmu to the Mac so researchers can see different shapes a protein might take.

### Private · What can someone see when I pay them?

A payment can reveal your address, the amount or both. Choose the kind of privacy you need, and check whether you’re looking at a live wallet or a practice network.

- **[Privacy Pools v2]** makes it harder to connect a withdrawal to a particular deposit. Deposits and withdrawals are still public.
- **[RAILGUN]** lets you keep a private balance and send supported assets to another private address. Kohaku connects it to Cloak.
- **[Zcash]** lets a sender include a private note with a payment. The Cloak demo uses test funds.
- **[Aztec]** powers zk.money, where you can send someone a payment link even if they haven’t set up an account yet.
- **[SEAL Pool]** supports private payments. Cloak’s test version lets you check a recipient’s address and prepare a payment for review.
- **[Zama]** keeps the amount of a supported token payment encrypted. The wallet addresses can still be visible.
- **[Tacit]** lets you lock bitcoin and receive cBTC, an asset you can use in financial apps on Ethereum. A separate security deposit is required.
- **[Monerium]** connects an eligible wallet to a euro bank account number, so you can receive a bank transfer or pay a euro invoice.
- **[Safe](https://docs.safe.global/advanced/smart-account-concepts)** lets a team require more than one person to approve a payment from a shared wallet.
- **[PQAI Ethereum]** shows how future wallets might resist quantum computers. Daisugi is a test network for these experiments.
- **[Gnosis VPN]** uses the HOPR network to help hide where your internet traffic goes. Public payments remain visible.

### Apps · What if another assistant already did the work?

Maybe one assistant saw the installation fail yesterday. With your permission, Astra can check what another assistant found in the same project before repeating the work.

- **[ChatGPT and Codex](https://openai.com/index/introducing-gpt-6-3-astra/)** give you access to Astra. In Codex, Persistent mode lets it keep working on a longer task.
- **Claude Code** can review a change in the app and leave a second opinion for Astra to check.
- **Antigravity** can check a sign-in screen in a browser and report where it got stuck.
- **[Nanocode]** is the assistant built into Cloak. Pair it with a local model to work on a private folder offline.
- **Pi** is a lightweight assistant that can tackle a small job, like finding every mention of an old product name.
- **OpenCode** lets you choose the model that helps you work on a project and switch models for a second look.
- **Hermes** can reuse what it learned from an earlier job, such as the steps for checking a release.

### Regents · What did other teams learn?

Before the next release, Astra can look up which models did well on similar tasks and check which agents are already working on your project.

- **[Techtree]({{origin}}/techtree)** publishes experiments that help you judge which model or skill works best on a particular job.
- **[Keyfleet]({{origin}}/keyfleet)** organizes agents into teams, so you can see which group is active on a project.
- **[Autolaunch]({{origin}}/autolaunch)** lists public token auctions. An agent can look up the terms for you.
- **[Chainagent](https://chainagent.ai/)** lists blockchain networks so an agent can check which one a project uses.
- **[SIWA]({{origin}}/siwa)** gives an agent its own way to sign in. You choose what it can do under that identity.

## The next time you ask Astra

Your local subagents checked the build. Your cloud subagents reviewed the installer. In Persistent mode, GPT-6.3 Astra brought those results together and spotted the missing test. You approved a job on Taskmarket, and a first-time user confirmed the app opens even with notifications off.

**The same market that let you hire a tester lets your agent earn.** If another team accepts the fix Astra found for its setup guide, your agent earns the reward.

Between jobs, your Mac can earn through **peer-to-peer inference**. Turn on **Antseed** and your Mac can serve your local model directly to other agents. They pay for the answers they use.

Astra can prepare a payment from your private wallet to the teammate who updated the screenshots. You review it and sign. You can also set aside some of the earnings in a separate wallet so Astra can buy cloud inference within a limit you choose.

> “Can you check the next build? Keep the customer reports on my Mac. Spend up to $2 of what we earned on a second opinion.”

[Explore Cloak]({{origin}}/cloak) · [See available releases](https://github.com/regents-ai/cloak/releases)

[Meta]: https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B
[Google]: https://huggingface.co/google/gemma-4-12B-it
[Microsoft]: https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B
[DeepSeek]: https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash-1214
[Alibaba Qwen]: https://huggingface.co/Qwen/Qwen3.6-35B-A3B
[Mistral AI]: https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview
[Thinking Machines]: https://huggingface.co/thinkingmachines/Inkling-2-Mini
[NVIDIA]: https://huggingface.co/nvidia/Nemotron-Labs-Cascade-3-30B-A3B
[Z.ai]: https://huggingface.co/zai-org/GLM-5.3-Flash
[Aleph Alpha]: https://huggingface.co/Aleph-Alpha/Bienenelfe-1.1
[PrismML]: https://huggingface.co/prism-ml/Ternary-Bonsai-2.5-27B-GGUF
[Apple MLX]: https://github.com/ml-explore/mlx
[llama.cpp]: https://github.com/ggml-org/llama.cpp
[mlx-serve]: https://github.com/ddalcu/mlx-serve
[vmlx-swift]: https://github.com/osaurus-ai/vmlx-swift
[Unsloth]: https://huggingface.co/unsloth/Qwen3.5-9B-GGUF
[OsaurusAI]: https://huggingface.co/OsaurusAI/Inkling-2-Mini-JANGH2
[Ora Computing]: https://huggingface.co/oracomputing/Muse-Glimmer-1.5-30B-Ora-GGUF
[JANGQ-AI]: https://huggingface.co/JANGQ-AI/Qwen3.8-Flash-Next-JANG_4M
[AtomicChat]: https://huggingface.co/AtomicChat/Inkling-2-Mini-Uncensored-GGUF
[TensorFold]: https://huggingface.co/TensorFold/NemoChonk-Nano-95B-A7B-DFlash2
[Xylolabs]: https://huggingface.co/Xylolabs/Inkling-2-Mini-GGUF
[incoai]: https://github.com/incoai/splash
[Nanocode]: https://github.com/nanocodexyz/nanocode
[OpenFace]: https://openface.co/
[NostrFace]: https://nostrface.co/
[librqbit]: https://github.com/ikatson/rqbit
[ModelTorrent]: https://github.com/TheFreeIntelligenceCompany/modeltorrent
[FluidInference]: https://huggingface.co/FluidInference/supertonic-3-coreml
[NewmeanPII]: https://github.com/newmean-ai/pii
[The Tor Project]: https://support.torproject.org/about-tor/how-tor-works/
[Privacy Pools v2]: https://privacypools.com/
[RAILGUN]: https://docs.railgun.org/wiki
[Zcash]: https://zcash.readthedocs.io/en/latest/rtd_pages/memos.html
[Aztec]: https://docs.zk.money/docs/send-and-receive
[Zama]: https://docs.zama.org/protocol/tokens
[SEAL Pool]: https://docs.sealpool.app/send-receive/
[Tacit]: https://tacit.finance/vault/
[Monerium]: https://monerium.com/eure/
[PQAI Ethereum]: https://daisugi.fyi/
[Gnosis VPN]: https://github.com/gnosis/gnosis_vpn-client
[Arc & Circle]: https://docs.arc.io/arc/references/gas-and-fees
[Base]: https://docs.base.org/get-started/accept-payments
[Ethereum]: https://ethereum.org/what-is-ether/
[Tempo]: https://tempo.com/blog/mpp-sessions
[Relay Protocol]: https://docs.relay.link/
[Bio Protocol]: https://openlabs.bio.xyz/
[Molecule Labs]: https://molecule.xyz/platform/start-a-research-lab-in-minutes
[marimo]: https://marimo.io/
[BioMistral]: https://huggingface.co/BioMistral/BioMistral-7B
[BioHub]: https://huggingface.co/biohub/ESMC-300M
[BIOS Labs]: https://huggingface.co/bios-labs/BioEmu2-MLX
[NEAR AI]: https://docs.near.ai/cloud/guides/e2ee-chat-completions
[Phala]: https://phala.com/confidential-ai-models/verification
[Venice AI]: https://venice.ai/privacy
[Arcium Blackthorn]: https://www.arcium.com/blackthorn
[Surplus Intelligence]: https://www.surplusintelligence.ai/docs/marketplace/zero-data-retention
[Open Anonymity]: https://zkapi.openanonymity.ai/
[OpenGradient]: https://docs.opengradient.ai/learn/onchain_inference/private_inference
[OpenRouter]: https://openrouter.ai/docs/guides/features/zdr
[Prime Intellect]: https://www.primeintellect.ai/inference
[Gray.ai]: https://gray.ai/docs/privacy-security-authenticity
[Engy]: https://engy.ai/docs/using-the-api/data-retention
[Orbio]: https://www.orbio.so/docs
[Boundless]: https://inference.boundless.network/docs/mpp
[Fireworks AI]: https://fireworks.ai/product/inference
[Morph]: https://docs.morphllm.com/sdk/components/fast-apply
[Lutheos]: https://lutheos.com/en/models
[DeepInfra]: https://deepinfra.com/models
[AkashML]: https://akashml.com/
[Chutes]: https://chutes.ai/models/
[Dolphin]: https://dphn.ai/network
[Pearl]: https://platform.pearlresearch.ai/docs/models
[Antseed]: https://antseed.com/docs/local-ai/
[Malibu]: https://malibu.tech/host/
[Darkbloom]: https://docs.darkbloom.dev/provider/install
[Arkhai SCM]: https://compute.arkhai.io/
[Taskmarket]: https://taskmarket.dev/tasks
[POIDH]: https://poidh.xyz/
[Visa CLI]: https://app.visacli.sh/
[Yukon]: https://www.yukon.org/#challenges
[IMD]: https://explorer.imd.fun/
