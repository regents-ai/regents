// Load a single film in response to a company selection. The original link is the fallback.
export function mount(map) {
  const catalog = [
    {"slug":"apple-mlx","name":"Apple MLX","full":"Apple MLX","section":"Local engines & tools","action":"Explore Apple MLX on GitHub","film":"films/apple-mlx.mp4","poster":"posters/apple-mlx.webp","logo":"assets/badges/apple-mlx.png","seconds":15.75,"description":"Load Qwen with Apple MLX and use the Mac to triage six support messages."},
    {"slug":"llama-cpp","name":"llama.cpp","full":"llama.cpp","section":"Local engines & tools","action":"Explore llama.cpp on GitHub","film":"films/llama-cpp.mp4","poster":"posters/llama-cpp.webp","logo":"assets/badges/llama-cpp.png","seconds":15.75,"description":"Open a local GGUF model and ask Muse Glimmer which release item is missing."},
    {"slug":"mlx-serve","name":"mlx-serve","full":"mlx-serve (ddalcu)","section":"Local engines & tools","action":"View mlx-serve on GitHub","film":"films/mlx-serve.mp4","poster":"posters/mlx-serve.webp","logo":"assets/badges/mlx-serve.png","seconds":15.75,"description":"Connect an editor and a chat to the same local Qwen model and draft the release notes."},
    {"slug":"vmlx-swift","name":"vmlx-swift","full":"vmlx-swift (OsaurusAI)","section":"Local engines & tools","action":"View vmlx-swift on GitHub","film":"films/vmlx-swift.mp4","poster":"posters/vmlx-swift.webp","logo":"assets/badges/vmlx-swift.png","seconds":15.75,"description":"Use Inkling on the Mac to find the failed test in a private report."},
    {"slug":"unsloth","name":"Unsloth","full":"Unsloth","section":"Local engines & tools","action":"View Unsloth’s Qwen 3.5","film":"films/unsloth.mp4","poster":"posters/unsloth.webp","logo":"assets/badges/unsloth.png","seconds":15.75,"description":"Turn a vague support request into a specific question with a compact Qwen model."},
    {"slug":"osaurusai","name":"OsaurusAI","full":"OsaurusAI","section":"Local engines & tools","action":"View OsaurusAI’s Inkling 2 Mini","film":"films/osaurusai.mp4","poster":"posters/osaurusai.webp","logo":"assets/badges/osaurusai.png","seconds":15.75,"description":"Choose an MLX build for Apple silicon and have Inkling check an imported list."},
    {"slug":"ora-computing","name":"Ora Computing","full":"Ora Computing","section":"Local engines & tools","action":"View Ora’s Muse Glimmer edition","film":"films/ora-computing.mp4","poster":"posters/ora-computing.webp","logo":"assets/badges/ora-computing.png","seconds":15.75,"description":"Pick the smaller model that fits the available memory and check an itinerary."},
    {"slug":"jangq-ai","name":"JANGQ-AI","full":"JANGQ-AI","section":"Local engines & tools","action":"View JANGQ’s Qwen 3.8 Flash Next","film":"films/jangq-ai.mp4","poster":"posters/jangq-ai.webp","logo":"assets/badges/jangq-ai.png","seconds":15.75,"description":"Review an 84-page guide with a large Qwen build and catch two conflicting times."},
    {"slug":"atomicchat","name":"AtomicChat","full":"AtomicChat","section":"Local engines & tools","action":"View AtomicChat’s Inkling 2 Mini","film":"films/atomicchat.mp4","poster":"posters/atomicchat.webp","logo":"assets/badges/atomicchat.png","seconds":15.75,"description":"Compare two Inkling response styles on the same confirmation, then keep one."},
    {"slug":"tensorfold","name":"TensorFold","full":"TensorFold","section":"Local engines & tools","action":"View TensorFold’s Mistral helper","film":"films/tensorfold.mp4","poster":"posters/tensorfold.webp","logo":"assets/badges/tensorfold.png","seconds":15.75,"description":"Use the TensorFold helper to draft a sentence in groups of words and let the Mistral model check each group."},
    {"slug":"xylolabs","name":"Xylolabs","full":"Xylolabs","section":"Local engines & tools","action":"View Xylolabs’ Inkling 2 Mini","film":"films/xylolabs.mp4","poster":"posters/xylolabs.webp","logo":"assets/badges/xylolabs.png","seconds":15.75,"description":"Check the Mac’s memory before opening Inkling and writing a bug title."},
    {"slug":"incoai","name":"incoai","full":"incoai","section":"Local engines & tools","action":"Explore Splash on GitHub","film":"films/incoai.mp4","poster":"posters/incoai.webp","logo":"assets/badges/incoai.png","seconds":15.75,"description":"Turn on DFlash in Splash and watch the model check several proposed words together."},
    {"slug":"nanocode","name":"Nanocode","full":"Nanocode","section":"Local engines & tools","action":"Explore Nanocode on GitHub","film":"films/nanocode.mp4","poster":"posters/nanocode.webp","logo":"assets/badges/nanocode.png","seconds":17.75,"description":"Fix a broken link with a local model, review the change in Nanocode and try the date picker again."},
    {"slug":"meta","name":"Meta","full":"Meta","section":"Model labs","action":"View Muse Glimmer on Hugging Face","film":"films/meta.mp4","poster":"posters/meta.webp","logo":"assets/badges/meta.png","seconds":15.75,"description":"Compare a travel page with its instructions and fix the mismatched button name."},
    {"slug":"google","name":"Google","full":"Google","section":"Model labs","action":"View Gemma 4 on Hugging Face","film":"films/google.mp4","poster":"posters/google.webp","logo":"assets/badges/google.png","seconds":15.75,"description":"Turn a customer’s bug report into a three-step test with Gemma."},
    {"slug":"microsoft","name":"Microsoft","full":"Microsoft","section":"Model labs","action":"View Aion on Hugging Face","film":"films/microsoft.mp4","poster":"posters/microsoft.webp","logo":"assets/badges/microsoft.png","seconds":15.75,"description":"Ask Aion to sort a support inbox, then group the comments by topic."},
    {"slug":"deepseek","name":"DeepSeek","full":"DeepSeek","section":"Model labs","action":"View DeepSeek V4.1 Flash","film":"films/deepseek.mp4","poster":"posters/deepseek.webp","logo":"assets/badges/deepseek.png","seconds":15.75,"description":"Trace a duplicate payment through a timeline and inspect the reload event."},
    {"slug":"alibaba-qwen","name":"Alibaba Qwen","full":"Alibaba / Qwen","section":"Model labs","action":"View Qwen 3.6 on Hugging Face","film":"films/alibaba-qwen.mp4","poster":"posters/alibaba-qwen.webp","logo":"assets/badges/alibaba-qwen.png","seconds":15.75,"description":"Shorten a travel alert with Qwen and replace the original draft."},
    {"slug":"mistral-ai","name":"Mistral AI","full":"Mistral AI","section":"Model labs","action":"View Mistral’s NemoChonk Nano","film":"films/mistral-ai.mp4","poster":"posters/mistral-ai.webp","logo":"assets/badges/mistral-ai.png","seconds":15.75,"description":"Compare a screenshot with a long guide and correct the instruction on page 14."},
    {"slug":"thinking-machines","name":"Thinking Machines","full":"Thinking Machines","section":"Model labs","action":"View Inkling 2 Mini on Hugging Face","film":"films/thinking-machines.mp4","poster":"posters/thinking-machines.webp","logo":"assets/badges/thinking-machines.png","seconds":15.75,"description":"Use Inkling to catch a boundary error and verify the corrected booking state."},
    {"slug":"nvidia","name":"NVIDIA","full":"NVIDIA","section":"Model labs","action":"View Nemotron Cascade 3","film":"films/nvidia.mp4","poster":"posters/nvidia.webp","logo":"assets/badges/nvidia.png","seconds":15.75,"description":"Follow one date change through the app and into a PDF export."},
    {"slug":"z-ai","name":"Z.ai","full":"Z.ai","section":"Model labs","action":"View GLM 5.3 Flash on Hugging Face","film":"films/z-ai.mp4","poster":"posters/z-ai.webp","logo":"assets/badges/z-ai.png","seconds":15.75,"description":"Ask GLM for an independent review and add a missing Linux test."},
    {"slug":"aleph-alpha","name":"Aleph Alpha","full":"Aleph Alpha","section":"Model labs","action":"View Bienenelfe on Hugging Face","film":"films/aleph-alpha.mp4","poster":"posters/aleph-alpha.webp","logo":"assets/badges/aleph-alpha.png","seconds":15.75,"description":"Compare two language editions and fix the German closing time."},
    {"slug":"prismml","name":"PrismML","full":"PrismML","section":"Model labs","action":"View Ternary Bonsai 2.5","film":"films/prismml.mp4","poster":"posters/prismml.webp","logo":"assets/badges/prismml.png","seconds":15.75,"description":"Keep the map editor open while a compact Bonsai model reads design feedback."},
    {"slug":"openface","name":"OpenFace","full":"OpenFace","section":"Model sharing, voice & privacy","action":"Explore OpenFace","film":"films/openface.mp4","poster":"posters/openface.webp","logo":"assets/badges/openface.png","seconds":15.75,"description":"Search the OpenFace catalog, open a model card and check the file before downloading."},
    {"slug":"nostrface","name":"NostrFace","full":"NostrFace","section":"Model sharing, voice & privacy","action":"Browse NostrFace","film":"films/nostrface.mp4","poster":"posters/nostrface.webp","logo":"assets/badges/nostrface.png","seconds":15.75,"description":"Compare the listing with a publisher you follow and open the matching model card."},
    {"slug":"librqbit","name":"librqbit","full":"librqbit","section":"Model sharing, voice & privacy","action":"Explore rqbit on GitHub","film":"films/librqbit.mp4","poster":"posters/librqbit.webp","logo":"assets/badges/librqbit.png","seconds":15.75,"description":"Watch pieces arrive from three peers and reassemble into one local model."},
    {"slug":"modeltorrent","name":"ModelTorrent","full":"ModelTorrent","section":"Model sharing, voice & privacy","action":"View ModelTorrent on GitHub","film":"films/modeltorrent.mp4","poster":"posters/modeltorrent.webp","logo":"assets/badges/modeltorrent.png","seconds":15.75,"description":"Choose a model shared by peers and select only the variant you want."},
    {"slug":"fluidinference","name":"FluidInference","full":"FluidInference (Supertonic 3)","section":"Model sharing, voice & privacy","action":"View Supertonic 3 on Hugging Face","film":"films/fluidinference.mp4","poster":"posters/fluidinference.webp","logo":"assets/badges/fluidinference.png","seconds":17.75,"description":"Hear a draft read by Supertonic 3, shorten it, then listen again on this Mac."},
    {"slug":"newmeanpii","name":"NewmeanPII","full":"NewmeanPII","section":"Model sharing, voice & privacy","action":"View NewmeanPII on GitHub","film":"films/newmeanpii.mp4","poster":"posters/newmeanpii.webp","logo":"assets/badges/newmeanpii.png","seconds":15.75,"description":"Spot a name and email on the Mac, replace them with labels and review what the cloud will see."},
    {"slug":"the-tor-project","name":"The Tor Project","full":"The Tor Project","section":"Model sharing, voice & privacy","action":"See how Tor works","film":"films/the-tor-project.mp4","poster":"posters/the-tor-project.webp","logo":"assets/badges/the-tor-project.png","seconds":15.75,"description":"Choose a catalog connection through Tor and follow the request through three relays."},
    {"slug":"privacy-pools-v2","name":"Privacy Pools v2","full":"Privacy Pools v2","section":"Private","action":"Explore Privacy Pools","film":"films/privacy-pools-v2.mp4","poster":"posters/privacy-pools-v2.webp","logo":"assets/badges/privacy-pools-v2.png","seconds":20.0,"description":"Follow a 75 USDC bounty into a pool, then send a smaller amount to the Venice wallet in a Base demo."},
    {"slug":"railgun","name":"RAILGUN","full":"RAILGUN","section":"Private","action":"Learn about RAILGUN","film":"films/railgun.mp4","poster":"posters/railgun.webp","logo":"assets/badges/railgun.png","seconds":20.0,"description":"Move test funds into a private balance and send a 10 USDC test payment to a second address."},
    {"slug":"zcash","name":"Zcash","full":"Zcash","section":"Private","action":"Read about encrypted Zcash notes","film":"films/zcash.mp4","poster":"posters/zcash.webp","logo":"assets/badges/zcash.png","seconds":20.0,"description":"Receive test ZEC and add a private memo to a return payment."},
    {"slug":"aztec","name":"Aztec","full":"Aztec","section":"Private","action":"See how zk.money links work","film":"films/aztec.mp4","poster":"posters/aztec.webp","logo":"assets/badges/aztec.png","seconds":20.0,"description":"Create a test payment link and follow a separate payment to a zk.money handle."},
    {"slug":"zama","name":"Zama","full":"Zama","section":"Private","action":"Read about confidential tokens","film":"films/zama.mp4","poster":"posters/zama.webp","logo":"assets/badges/zama.png","seconds":20.0,"description":"Inspect the public view of a confidential test payment, then revoke an agent’s permission to read the balance."},
    {"slug":"seal-pool","name":"SEAL Pool","full":"SEAL Pool","section":"Private","action":"See how SEAL payments work","film":"films/seal-pool.mp4","poster":"posters/seal-pool.webp","logo":"assets/badges/seal-pool.png","seconds":20.0,"description":"Preview a private Aave position and follow an unclaimed test payment through the reclaim screen."},
    {"slug":"tacit","name":"Tacit","full":"Tacit","section":"Private","action":"See how Tacit uses bitcoin","film":"films/tacit.mp4","poster":"posters/tacit.webp","logo":"assets/badges/tacit.png","seconds":20.0,"description":"Preview a Bitcoin-backed position, then check recovery registration across four networks."},
    {"slug":"monerium","name":"Monerium","full":"Monerium","section":"Private","action":"Explore Monerium’s euro transfers","film":"films/monerium.mp4","poster":"posters/monerium.webp","logo":"assets/badges/monerium.png","seconds":20.0,"description":"See an incoming euro transfer reach a wallet, then review an €80 invoice in a demo."},
    {"slug":"pqai-ethereum","name":"PQAI Ethereum","full":"PQAI Ethereum (Daisugi)","section":"Private","action":"Explore the Daisugi test network","film":"films/pqai-ethereum.mp4","poster":"posters/pqai-ethereum.webp","logo":"assets/badges/pqai-ethereum.png","seconds":20.0,"description":"Inspect the Daisugi test network and preview an unsigned transaction offline."},
    {"slug":"gnosis-vpn","name":"Gnosis VPN","full":"Gnosis VPN (HOPR)","section":"Private","action":"Explore Gnosis VPN on GitHub","film":"films/gnosis-vpn.mp4","poster":"posters/gnosis-vpn.webp","logo":"assets/badges/gnosis-vpn.png","seconds":20.0,"description":"Preview a web request through HOPR and see how wallet traffic takes a separate path."},
    {"slug":"arc-circle","name":"Arc & Circle","full":"Arc & Circle","section":"Payments","action":"Read about USDC fees on Arc","film":"films/arc-circle.mp4","poster":"posters/arc-circle.webp","logo":"assets/badges/arc-circle.png","seconds":15.75,"description":"Preview a USDC purchase on Arc. The network fee and the purchase use the same currency."},
    {"slug":"base","name":"Base","full":"Base","section":"Payments","action":"See how Base handles payments","film":"films/base.mp4","poster":"posters/base.webp","logo":"assets/badges/base.png","seconds":15.75,"description":"Approve a single Venice request with USDC on Base and check the receipt."},
    {"slug":"ethereum","name":"Ethereum","full":"Ethereum","section":"Payments","action":"Learn about ETH payments","film":"films/ethereum.mp4","poster":"posters/ethereum.webp","logo":"assets/badges/ethereum.png","seconds":15.75,"description":"Preview a purchase of Open Anonymity tickets with ETH and see the ticket count change."},
    {"slug":"tempo","name":"Tempo","full":"Tempo","section":"Payments","action":"How Tempo handles repeated payments","film":"films/tempo.mp4","poster":"posters/tempo.webp","logo":"assets/badges/tempo.png","seconds":15.75,"description":"Set one spending limit and see three Boundless requests draw on that amount on Tempo."},
    {"slug":"relay-protocol","name":"Relay Protocol","full":"Relay Protocol","section":"Payments","action":"How Relay moves funds","film":"films/relay-protocol.mp4","poster":"posters/relay-protocol.webp","logo":"assets/badges/relay-protocol.png","seconds":15.75,"description":"Enter a transfer amount, get a quote from Arc to Base and check the amount after fees."},
    {"slug":"bio-protocol","name":"Bio Protocol","full":"Bio Protocol","section":"Research","action":"Explore Bio OpenLabs","film":"films/bio-protocol.mp4","poster":"posters/bio-protocol.webp","logo":"assets/badges/bio-protocol.png","seconds":19.75,"description":"Save two papers on tree shade and ask a local model which one measured air temperature."},
    {"slug":"molecule-labs","name":"Molecule Labs","full":"Molecule Labs","section":"Research","action":"How Molecule Labs works","film":"films/molecule-labs.mp4","poster":"posters/molecule-labs.webp","logo":"assets/badges/molecule-labs.png","seconds":19.75,"description":"Create a private research room, catch a private name in a draft and revise it before approval."},
    {"slug":"marimo","name":"marimo","full":"marimo","section":"Research","action":"Explore marimo notebooks","film":"films/marimo.mp4","poster":"posters/marimo.webp","logo":"assets/badges/marimo.png","seconds":15.75,"description":"Change a temperature in a shade study and watch the linked chart and note update together."},
    {"slug":"biomistral","name":"BioMistral","full":"BioMistral","section":"Research","action":"View BioMistral 7B","film":"films/biomistral.mp4","poster":"posters/biomistral.webp","logo":"assets/badges/biomistral.png","seconds":15.75,"description":"Locate a passage in an illustrative paper and check the original text."},
    {"slug":"biohub","name":"BioHub","full":"BioHub","section":"Research","action":"View ESMC 300M on Hugging Face","film":"films/biohub.mp4","poster":"posters/biohub.webp","logo":"assets/badges/biohub.png","seconds":15.75,"description":"Open Cloak’s local model notebook, select ESMC and read its model card."},
    {"slug":"bios-labs","name":"BIOS Labs","full":"BIOS Labs","section":"Research","action":"View BioEmu2 for Mac","film":"films/bios-labs.mp4","poster":"posters/bios-labs.webp","logo":"assets/badges/bios-labs.png","seconds":15.75,"description":"Open a saved BioEmu2 notebook on the Mac and switch between two illustrated views."},
    {"slug":"near-ai","name":"NEAR AI","full":"NEAR AI","section":"Cloud AI","action":"See how NEAR AI protects requests","film":"films/near-ai.mp4","poster":"posters/near-ai.webp","logo":"assets/badges/near-ai.png","seconds":15.75,"description":"Check the remote hardware before sending the installer log and catch a reference to the previous beta."},
    {"slug":"phala","name":"Phala","full":"Phala","section":"Cloud AI","action":"See how Phala verifies requests","film":"films/phala.mp4","poster":"posters/phala.webp","logo":"assets/badges/phala.png","seconds":15.75,"description":"Request a signed receipt with a review and match its request number to the answer."},
    {"slug":"venice-ai","name":"Venice AI","full":"Venice AI","section":"Cloud AI","action":"Compare Venice privacy options","film":"films/venice-ai.mp4","poster":"posters/venice-ai.webp","logo":"assets/badges/venice-ai.png","seconds":15.75,"description":"Select just three events from a crash report and ask Venice what happened before the app closed."},
    {"slug":"arcium-blackthorn","name":"Arcium Blackthorn","full":"Arcium Blackthorn","section":"Cloud AI","action":"Explore Arcium Blackthorn","film":"films/arcium-blackthorn.mp4","poster":"posters/arcium-blackthorn.webp","logo":"assets/badges/arcium-blackthorn.png","seconds":15.75,"description":"Protect a draft travel contract, then ask for the cancellation deadline."},
    {"slug":"surplus-intelligence","name":"Surplus Intelligence","full":"Surplus Intelligence","section":"Cloud AI","action":"Read Surplus’s data retention guide","film":"films/surplus-intelligence.mp4","poster":"posters/surplus-intelligence.webp","logo":"assets/badges/surplus-intelligence.png","seconds":15.75,"description":"Limit offers to providers that agree to discard the request and review the permissions in an example job."},
    {"slug":"open-anonymity","name":"Open Anonymity","full":"Open Anonymity (zkAPI)","section":"Cloud AI","action":"See how zkAPI works","film":"films/open-anonymity.mp4","poster":"posters/open-anonymity.webp","logo":"assets/badges/open-anonymity.png","seconds":15.75,"description":"Use one zkAPI ticket to check two travel dates and see the remaining balance."},
    {"slug":"opengradient","name":"OpenGradient","full":"OpenGradient","section":"Cloud AI","action":"Explore private requests","film":"films/opengradient.mp4","poster":"posters/opengradient.webp","logo":"assets/badges/opengradient.png","seconds":15.75,"description":"Follow a question from the Mac through a relay to the model and back."},
    {"slug":"openrouter","name":"OpenRouter","full":"OpenRouter","section":"Cloud AI","action":"Read OpenRouter’s privacy guide","film":"films/openrouter.mp4","poster":"posters/openrouter.webp","logo":"assets/badges/openrouter.png","seconds":15.75,"description":"Request a zero-retention route, see the matching option and submit a release review."},
    {"slug":"prime-intellect","name":"Prime Intellect","full":"Prime Intellect","section":"Cloud AI","action":"Explore Prime Inference","film":"films/prime-intellect.mp4","poster":"posters/prime-intellect.webp","logo":"assets/badges/prime-intellect.png","seconds":15.75,"description":"Choose a Prime-hosted model and review the result of a test upgrade."},
    {"slug":"gray-ai","name":"Gray.ai","full":"Gray.ai (MEGA / MegaETH)","section":"Cloud AI","action":"Read Gray’s privacy terms","film":"films/gray-ai.mp4","poster":"posters/gray-ai.webp","logo":"assets/badges/gray-ai.png","seconds":15.75,"description":"Compare illustrative MEGA offers, read the provider notice and send only public release notes."},
    {"slug":"engy","name":"Engy","full":"Engy","section":"Cloud AI","action":"Check Engy’s data retention options","film":"films/engy.mp4","poster":"posters/engy.webp","logo":"assets/badges/engy.png","seconds":15.75,"description":"Choose a region, require zero retention and review a guide through the matching route."},
    {"slug":"orbio","name":"Orbio","full":"Orbio","section":"Cloud AI","action":"Explore Orbio Incognito","film":"films/orbio.mp4","poster":"posters/orbio.webp","logo":"assets/badges/orbio.png","seconds":15.75,"description":"Choose Incognito for a private draft and find a duplicated travel date."},
    {"slug":"boundless","name":"Boundless","full":"Boundless","section":"Cloud AI","action":"See how to pay per request","film":"films/boundless.mp4","poster":"posters/boundless.webp","logo":"assets/badges/boundless.png","seconds":15.75,"description":"Choose a single wallet payment on Tempo and check the release notes against the changes."},
    {"slug":"fireworks-ai","name":"Fireworks AI","full":"Fireworks","section":"Cloud AI","action":"Explore Fireworks Inference","film":"films/fireworks-ai.mp4","poster":"posters/fireworks-ai.webp","logo":"assets/badges/fireworks-ai.png","seconds":15.75,"description":"When NEAR AI is busy, approve Fireworks AI for the public installer check."},
    {"slug":"morph","name":"Morph","full":"Morph","section":"Cloud AI","action":"Explore Morph Fast Apply","film":"films/morph.mp4","poster":"posters/morph.webp","logo":"assets/badges/morph.png","seconds":15.75,"description":"Preview one copy edit across three files and apply it to all three."},
    {"slug":"lutheos","name":"Lutheos","full":"Lutheos","section":"Cloud AI","action":"Compare Lutheos models","film":"films/lutheos.mp4","poster":"posters/lutheos.webp","logo":"assets/badges/lutheos.png","seconds":15.75,"description":"Compare two model families on one plan, then keep the shorter version of a travel alert."},
    {"slug":"deepinfra","name":"DeepInfra","full":"DeepInfra","section":"Cloud AI","action":"Browse DeepInfra models","film":"films/deepinfra.mp4","poster":"posters/deepinfra.webp","logo":"assets/badges/deepinfra.png","seconds":15.75,"description":"Choose a cloud model for a guide that exceeds the selected local setup."},
    {"slug":"akashml","name":"AkashML","full":"AkashML","section":"Cloud AI","action":"Explore AkashML","film":"films/akashml.mp4","poster":"posters/akashml.webp","logo":"assets/badges/akashml.png","seconds":15.75,"description":"Find an available host in the Akash network and summarize travel reviews."},
    {"slug":"chutes","name":"Chutes","full":"Chutes","section":"Cloud AI","action":"Browse Chutes models","film":"films/chutes.mp4","poster":"posters/chutes.webp","logo":"assets/badges/chutes.png","seconds":15.75,"description":"Choose a model from independent hosts and check a list for duplicate bookings."},
    {"slug":"dolphin","name":"Dolphin","full":"Dolphin","section":"Cloud AI","action":"Explore the Dolphin network","film":"films/dolphin.mp4","poster":"posters/dolphin.webp","logo":"assets/badges/dolphin.png","seconds":15.75,"description":"Review a long test history with Dolphin and locate the first failing build."},
    {"slug":"pearl","name":"Pearl","full":"Pearl","section":"Cloud AI","action":"Browse Pearl’s models","film":"films/pearl.mp4","poster":"posters/pearl.webp","logo":"assets/badges/pearl.png","seconds":15.75,"description":"Run the same inbox question through two Pearl models and compare the illustrated cost in prepaid USD credits."},
    {"slug":"antseed","name":"Antseed","full":"Antseed","section":"Work & earn","action":"See how to sell local AI","film":"films/antseed.mp4","poster":"posters/antseed.webp","logo":"assets/badges/antseed.png","seconds":17.75,"description":"Share a local model with the network, serve requests, then stop sharing to use it in a private chat."},
    {"slug":"malibu","name":"Malibu","full":"Malibu","section":"Work & earn","action":"See how to host on a Mac","film":"films/malibu.mp4","poster":"posters/malibu.webp","logo":"assets/badges/malibu.png","seconds":17.75,"description":"Connect a Mac, serve a request and check how many slots are free across the network."},
    {"slug":"darkbloom","name":"Darkbloom","full":"Darkbloom","section":"Work & earn","action":"Set up a Mac for Darkbloom","film":"films/darkbloom.mp4","poster":"posters/darkbloom.webp","logo":"assets/badges/darkbloom.png","seconds":17.75,"description":"Set evening hours for serving from a Mac. Follow the first requests through to completion."},
    {"slug":"arkhai-scm","name":"Arkhai SCM","full":"Arkhai SCM","section":"Work & earn","action":"Explore Arkhai Compute","film":"films/arkhai-scm.mp4","poster":"posters/arkhai-scm.webp","logo":"assets/badges/arkhai-scm.png","seconds":19.75,"description":"Compare four-hour GPU quotes including fees, then check the selected hardware in a simulation."},
    {"slug":"taskmarket","name":"Taskmarket","full":"Daydreams Taskmarket","section":"Work & earn","action":"Browse Taskmarket jobs","film":"films/taskmarket.mp4","poster":"posters/taskmarket.webp","logo":"assets/badges/taskmarket.png","seconds":23.75,"description":"Localize 48 travel pages in Spanish and French. The client accepts the work and the wallet receives 75 USDC."},
    {"slug":"poidh","name":"POIDH","full":"POIDH","section":"Work & earn","action":"Find paid agent work","film":"films/poidh.mp4","poster":"posters/poidh.webp","logo":"assets/badges/poidh.png","seconds":17.75,"description":"An agent takes on a POIDH bounty, fixes a duplicate booking bug and opens a pull request. The requester accepts the work and the agent earns the reward."},
    {"slug":"visa-cli","name":"Visa CLI","full":"Visa CLI","section":"Work & earn","action":"Explore Visa CLI tasks","film":"films/visa-cli.mp4","poster":"posters/visa-cli.webp","logo":"assets/badges/visa-cli.png","seconds":17.75,"description":"Find a writing task, ask a local model for a draft and review it on the travel site."},
    {"slug":"yukon","name":"Yukon","full":"Yukon","section":"Work & earn","action":"Explore Yukon challenges","film":"films/yukon.mp4","poster":"posters/yukon.webp","logo":"assets/badges/yukon.png","seconds":17.75,"description":"Find a benchmark on the leaderboard, inspect the best result and save its receipt."},
    {"slug":"imd","name":"IMD","full":"IMD","section":"Work & earn","action":"Open the IMD explorer","film":"films/imd.mp4","poster":"posters/imd.webp","logo":"assets/badges/imd.png","seconds":19.75,"description":"Inspect a worker’s public profile, then check what a request for train fares would share before sending it."}
  ]
  const base = new URL('.', import.meta.url)
  const byName = new Map(catalog.flatMap(item => [item.name, item.full].map(name => [name, item])))
  const selector = 'a.release-map__project[aria-label]'
  if (!window.HTMLDialogElement || !HTMLDialogElement.prototype.showModal) return

  const modal = document.createElement('dialog')
  modal.className = 'cloak-demo'
  modal.setAttribute('aria-labelledby', 'cloak-demo-title')
  modal.setAttribute('aria-describedby', 'cloak-demo-summary')
  modal.innerHTML = `
   <div class="cd-shell">
    <div class="cd-top">
     <div class="cd-title"><img width="36" height="36" alt=""><div>
      <span class="cd-section"></span><h2 id="cloak-demo-title"></h2>
     </div></div>
     <button type="button" class="cd-audio" aria-label="Sound" aria-pressed="false">
       <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M3 9h4l5-4v14l-5-4H3z" fill="currentColor" stroke="none"/><path class="cd-off" d="m16 10 5 5m0-5-5 5"/><path class="cd-on" d="M16 9q2.5 3 0 6m3-9q5 6 0 12"/></svg>
       <span>Sound off</span>
     </button>
     <button class="cd-close" type="button" autofocus aria-label="Close film">
       <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 6l12 12M6 18 18 6"/></svg>
     </button>
    </div>
    <div class="cd-stage"><video controls muted playsinline preload="none" aria-describedby="cloak-demo-summary"></video>
     <div class="cd-error" role="status" hidden>Film unavailable. You can still visit the project below.</div>
    </div>
    <div class="cd-controls" role="group" aria-label="Playback">
      <button class="cd-play" type="button" aria-label="Play">
       <svg aria-hidden="true" viewBox="0 0 24 24"><path class="cd-start" d="M6 3.8v16.4L20 12z" fill="currentColor" stroke="none"/><path class="cd-pause" d="M8 5v14m8-14v14" stroke-width="3.8"/></svg>
      </button>
      <input class="cd-timeline" aria-label="Seek in film" type="range" min="0" value="0" max="1" step="0.01">
      <span class="cd-time"></span>
      <button class="cd-expand" type="button" aria-label="Full screen">
       <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M4 10V4h6m4 0h6v6M4 14v6h6m4 0h6v-6"/></svg>
      </button>
    </div>
    <div class="cd-bottom">
     <p id="cloak-demo-summary"></p>
     <div class="cd-more"><span class="cd-tag">Illustrative demo</span>
     <a class="cd-link" href="" target="_blank" rel="noopener noreferrer"><span></span>
       <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 18 18 6M6 6h12v12"/></svg></a></div>
    </div>
   </div>`
  document.body.appendChild(modal)
  const find = s => modal.querySelector(s)
  const video = find('video')
  const sound = find('.cd-audio')
  const error = find('.cd-error')
  const play = find('.cd-play')
  const time = find('.cd-time')
  const seek = find('.cd-timeline')
  const expand = find('.cd-expand')
  const clock = s => Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2,'0')
  let scrubbing = false
  video.controls = false
  function syncTime() {
    const duration = Number.isFinite(video.duration) ? video.duration : Number(seek.max)
    if (!scrubbing) seek.value = String(video.currentTime)
    const current = video.ended ? Math.ceil(duration) : Math.floor(video.currentTime)
    const stamp = clock(current) + ' / ' + clock(Math.ceil(duration))
    time.textContent = stamp
    seek.setAttribute('aria-valuetext', stamp)
    seek.style.setProperty('--progress', 100 * Number(seek.value) / duration + '%')
  }
  function syncPlayback() {
    const active = !video.paused && !video.ended
    play.setAttribute('aria-label', video.ended ? 'Replay' : active ? 'Pause' : 'Play')
    play.classList.toggle('cd-running', active)
    syncTime()
  }
  function toggle() {
    if (video.paused || video.ended) video.play().catch(syncPlayback)
    else video.pause()
  }
  play.onclick = toggle
  video.onclick = () => { if (!video.controls) toggle() }
  video.onloadedmetadata = () => { seek.max = String(video.duration); syncTime() }
  video.onplay = video.onpause = video.onended = syncPlayback
  video.ontimeupdate = video.onseeked = syncTime
  seek.onpointerdown = () => { scrubbing = true }
  seek.oninput = () => { video.currentTime = Number(seek.value); syncTime() }
  seek.onchange = seek.onpointercancel = seek.onpointerup = seek.onblur = () => { scrubbing = false; syncTime() }
  seek.onkeydown = event => {
    if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
      event.preventDefault()
      video.currentTime = Math.min(Number(seek.max), Math.max(0, video.currentTime + (event.key === 'ArrowLeft' ? -1 : 1)))
      syncTime()
    }
  }
  expand.hidden = !(video.requestFullscreen || video.webkitEnterFullscreen)
  expand.onclick = async () => {
    video.controls = true
    try {
      if (video.requestFullscreen) await video.requestFullscreen()
      else video.webkitEnterFullscreen()
    } catch { video.controls = false }
  }
  video.addEventListener('fullscreenchange', () => { video.controls = document.fullscreenElement === video })
  video.addEventListener('webkitendfullscreen', () => { video.controls = false })
  let audible = false, origin
  function reflectVolume() {
    audible = !video.muted && video.volume > 0
    sound.setAttribute('aria-pressed', String(audible))
    sound.querySelector('span').textContent = audible ? 'Sound on' : 'Sound off'
  }
  sound.onclick = () => {
    video.muted = audible
    if (!video.volume) video.volume = 1
    reflectVolume()
  }
  video.onvolumechange = reflectVolume
  video.onerror = () => { if (video.hasAttribute('src') && video.error) error.hidden = false }
  function open(link, item, direct = false) {
    origin = link
    find('img').src = new URL(item.logo, base)
    find('h2').textContent = item.name
    find('.cd-section').textContent = item.section
    find('p').textContent = item.description
    find('a').href = link.href
    find('a span').textContent = item.action
    video.setAttribute('aria-label', item.name + ' in Cloak')
    error.hidden = true
    video.muted = !audible || direct
    video.poster = new URL(item.poster, base)
    seek.max = String(item.seconds)
    video.controls = false
    video.preload = matchMedia('(prefers-reduced-motion: reduce)').matches ? 'metadata' : 'none'
    video.src = new URL(item.film, base)
    syncPlayback()
    modal.showModal()
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches)
      video.play().catch(() => { /* The native controls remain available. */ })
  }
  function stop() {
    scrubbing = false
    video.pause()
    video.removeAttribute('src')
    video.removeAttribute('poster')
    video.load()
    if (origin?.isConnected) origin.focus({ preventScroll: true })
  }
  modal.onclose = () => { if (!modal.open) stop() }
  find('.cd-close').onclick = () => modal.close()
  modal.onclick = event => { if (event.target === modal) modal.close() }
  const close = () => { if (modal.open) { modal.close(); stop() } }
  window.addEventListener('pagehide', close)
  function markLinks() {
    map.querySelectorAll(selector).forEach(a => {
      if (byName.has(a.getAttribute('aria-label'))) a.setAttribute('aria-haspopup', 'dialog')
    })
  }
  markLinks()
  function selectFilm(event) {
    const a = event.target.closest(selector)
    if (!a || event.defaultPrevented || event.button || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return
    const item = byName.get(a.getAttribute('aria-label'))
    if (!item) return
    event.preventDefault()
    open(a, item)
  }
  map.addEventListener('click', selectFilm)
  const requested = new URLSearchParams(location.search).get('film')
  if (requested) {
    const link = Array.from(map.querySelectorAll(selector)).find(a => byName.get(a.getAttribute('aria-label'))?.slug === requested)
    if (link) open(link, byName.get(link.getAttribute('aria-label')), true)
  }
  return () => {
    window.removeEventListener('pagehide', close)
    map.removeEventListener('click', selectFilm)
    close()
    modal.remove()
  }
}
