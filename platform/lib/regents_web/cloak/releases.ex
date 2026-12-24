defmodule RegentsWeb.Cloak.Releases do
  @moduledoc "The release map uses the same project links as the article’s directory."
  use RegentsWeb, :html

  alias RegentsWeb.Cloak.CloakLive
  alias RegentsWeb.PublicDocuments

  @external_resource Application.app_dir(:regents, "priv/public/cloak-releases.md")
  [title, subtitle, body] = String.split(File.read!(@external_resource), "\n\n", parts: 3)
  @heading title <> "\n\n" <> subtitle
  @body body
  [intro, story] = String.split(@body, ~r/^\[.*?\]\(.*?\.mp4\)$/m)
  @intro intro
  @story story

  # Cloak 0.12.0 beta (c06a40ada). Names also key the article’s link definitions.
  # Each entry contains the name, logo, optional version or model, and purpose.
  @columns [
    [
      {"Local engines & tools",
       [
         [
           {"Apple MLX", "releases/apple.png", nil,
            "Runs AI models using the shared memory on Apple silicon."},
           {"llama.cpp", "releases/ggml-org.jpg", "b13595, Linux ROCm b13468",
            "Runs models offline on Mac, Windows and Linux."},
           {"mlx-serve", "releases/ml-explore.png", "26.12.6",
            "Lets several apps use one model running on your Mac."}
         ],
         [
           {"vmlx-swift", "releases/osaurus-ai.png", "revision 52fdb628",
            "Runs models like Inkling on Apple silicon."},
           {"Unsloth", "releases/unslothai.png", "Qwen 3.5 9B",
            "Provides the compact model Cloak uses to rewrite requests locally."},
           {"OsaurusAI", "releases/osaurus-ai.png", "Inkling 2 Mini JANGH2",
            "Packs Inkling into less memory for Mac users."}
         ],
         [
           {"Ora Computing", "releases/ora.png", "Muse Glimmer 1.5 30B",
            "Compresses Glimmer so it needs less memory on your computer."},
           {"JANGQ-AI", "releases/jang.png", "Qwen 3.8 Flash Next JANG_4M",
            "Packages Qwen for longer reviews on a Mac."}
         ],
         [
           {"AtomicChat", "releases/atomic.png", "Inkling 2 Mini Uncensored",
            "Offers an alternative edition for comparing how Inkling answers the same prompt."},
           {"TensorFold", "releases/tensorfold.png", "1.4.8, DFlash2",
            "Speeds up NemoChonk by checking several suggested words at once."}
         ],
         [
           {"Xylolabs", "releases/xylo.png", "Inkling 2 Mini GGUF",
            "Packages Inkling for Macs with at least 32 GB of memory."},
           {"incoai", "releases/incoai.png", "Splash 1.7.3, tested",
            "Speeds up local replies by predicting the next few words."},
           {"Nanocode", "logos/nanocode.png", "1.0.0",
            "Works on files with a local model so you can review changes offline."}
         ]
       ]},
      {"Model labs",
       [
         [
           {"Meta", "releases/meta-models.png", "Muse Glimmer 1.5 30B",
            "Checks a screenshot against written instructions."},
           {"Google", "releases/google-deepmind.png", "Gemma 4 12B IT, test model",
            "Turns a long bug report into a checklist."},
           {"Microsoft", "releases/microsoft.png", "Aion 1.0 Instruct 2.3B, under evaluation",
            "Sorts short messages by topic."}
         ],
         [
           {"DeepSeek", "releases/deepseek-ai.png", "V4.1 Flash 1214",
            "Works through possible causes of a failed test."},
           {"Alibaba Qwen", "releases/qwen.png", "Qwen 3.6 35B-A3B",
            "Turns a list of changes into release notes."},
           {"Mistral AI", "releases/mistralai.png", "NemoChonk Nano 95B-A7B Preview",
            "Compares screenshots with a long setup guide."}
         ],
         [
           {"Thinking Machines", "releases/thinking-machines.png", "Inkling 2 Mini",
            "Scans test results for errors on your computer."},
           {"NVIDIA", "releases/nvidia.png", "Nemotron Labs Cascade 3 30B-A3B",
            "Traces how a code change affects other parts of an app."},
           {"Z.ai", "releases/zai-org.png", "GLM 5.3 Flash",
            "Gives a second opinion on a draft through a cloud provider."}
         ],
         [
           {"Aleph Alpha", "releases/aleph-alpha.png", "Bienenelfe 1.1, linked example",
            "Cloak lists Kolibri 1.1 for evaluation on long English and German documents."},
           {"PrismML", "releases/prism.png", "Ternary Bonsai 2.5 27B, under evaluation",
            "Uses less memory to leave room for other apps."}
         ]
       ]},
      {"Model sharing, voice & privacy",
       [
         [
           {"OpenFace", "releases/openface-ai.png", "packing format v1.1",
            "Checks that downloaded model files match the published list."},
           {"NostrFace", "releases/nostr.png", nil, "Checks who signed a model listing."},
           {"librqbit", "releases/rqbit.png", "9.1.0",
            "Downloads pieces of a model from several computers at once."}
         ],
         [
           {"ModelTorrent", "releases/thefreeintelligencecompany.png", "BitTorrent v1",
            "Lists model files you can download from other people."},
           {"FluidInference", "releases/fluidinference.png", "Supertonic 3",
            "Reads a draft aloud on your Mac."}
         ],
         [
           {"NewmeanPII", "releases/newmean-ai.png", "1.7.3",
            "Spots names and contact details before a prompt leaves your computer."},
           {"The Tor Project", "releases/torproject.png", "Tor 0.4.9.16",
            "Routes traffic through several relays to hide your IP address from the destination."}
         ]
       ]}
    ],
    [
      {"Private",
       [
         [
           {"Privacy Pools v2", "logos/privacy-pools-light.svg", "SDK 1.1.0",
            "Makes it harder to link a withdrawal to a specific deposit."},
           {"RAILGUN", "logos/railgun.png", "v2, Kohaku",
            "Lets you hold and send supported assets privately."}
         ],
         [
           {"Zcash", "logos/zcash.svg", nil,
            "Attaches a private note to a payment. Cloak’s demo uses test funds."},
           {"Aztec", "logos/aztec.svg", "zk.money v6",
            "Creates a payment link the recipient can claim later."},
           {"Zama", "releases/zama.png", "Sepolia v1",
            "Tests transfers with encrypted amounts on a practice network."}
         ],
         [
           {"SEAL Pool", "logos/seal.png", "Sepolia revision 88d78416",
            "Checks a recipient’s address before a test payment."},
           {"Tacit", "logos/tacit-light.svg", nil,
            "Lets you lock bitcoin and use cBTC in financial apps on Ethereum."},
           {"Monerium", "releases/monerium.png", "API v2",
            "Connects a wallet to a euro bank account for transfers."}
         ],
         [
           {"PQAI Ethereum", "releases/leanethereum.jpg", "LeanSPHINCS v5",
            "Tests new wallet signatures on the Daisugi network."},
           {"Gnosis VPN", "releases/gnosis.png", "1.5.1",
            "Routes internet traffic through the HOPR network."}
         ]
       ]},
      {"Payments",
       [
         [
           {"Arc & Circle", "releases/circlefin.png", "Circle fees API v2",
            "Lets you pay fees on Arc in USDC."},
           {"Base", "releases/base.png", "x402 v2",
            "Carries USDC payments for individual AI requests."},
           {"Ethereum", "releases/ethereum.png", nil,
            "Lets you spend ETH on one-time AI credits."}
         ],
         [
           {"Tempo", "releases/tempo.png", "MPP 0.20.0",
            "Pays for a series of requests within a limit you approve."},
           {"Relay Protocol", "releases/reservoirprotocol.png", "quotes API v2",
            "Shows the cost of moving funds between networks and how much would arrive."}
         ]
       ]},
      {"Research",
       [
         [
           {"Bio Protocol", "logos/bio.png", nil,
            "Helps teams find papers and draft research proposals in OpenLabs."},
           {"Molecule Labs", "logos/molecule-light.svg", nil,
            "Organizes research files and tracks who contributed each version."}
         ],
         [
           {"marimo", "releases/marimo-team.png", "0.26.1",
            "Combines notes, calculations and charts in one interactive notebook."},
           {"BioMistral", "releases/biomistral.png", "7B model",
            "Finds passages worth checking in medical papers."}
         ],
         [
           {"BioHub", "releases/evo.png", "ESMC 300M",
            "Helps researchers compare protein sequences."},
           {"BIOS Labs", "releases/bios.png", "BioEmu2-MLX",
            "Shows researchers how a protein can change shape."}
         ]
       ]}
    ],
    [
      {"Cloud AI",
       [
         [
           {"NEAR AI", "logos/near-ai.svg", "encrypted chat v4",
            "Lets Cloak check the remote hardware before sending an encrypted prompt."},
           {"Phala", "logos/phala.svg", "API v1",
            "Returns a signed receipt so you can check where a model ran."},
           {"Venice AI", "logos/venice.png", "API v1",
            "Offers models that discard your prompt after answering."}
         ],
         [
           {"Arcium Blackthorn", "logos/blackthorn.png", "API v1",
            "Processes sensitive documents on protected cloud hardware."},
           {"Surplus Intelligence", "logos/surplus.png", "API v1, x402 v2",
            "Finds providers that agree to discard your request and accept USDC."}
         ],
         [
           {"Open Anonymity", "logos/zkapi-light.svg", "zkAPI v1",
            "Uses one-time credits to make separate questions harder to link."},
           {"OpenGradient", "logos/opengradient-light.svg", "private API v1",
            "Passes prompts through a relay to hide your IP address from the model provider."}
         ],
         [
           {"OpenRouter", "logos/openrouter.svg", "API v1",
            "Lets you exclude providers that keep copies of your prompts."},
           {"Prime Intellect", "releases/prime.png", "API v1",
            "Lets you choose between models it hosts and models run by other providers."}
         ],
         [
           {"Gray.ai", "releases/gray.png", "API v1",
            "Routes requests to competing AI providers on MegaETH."},
           {"Engy", "logos/engy.svg", "API v1",
            "Filters providers by region and whether they keep your request."},
           {"Orbio", "logos/orbio.png", "Incognito 0.1.0-alpha.9",
            "Offers a confidential route for sensitive prompts alongside its standard model catalog."}
         ],
         [
           {"Boundless", "logos/boundless-light.svg", "API v1, x402 v2",
            "Lets you use account credits or pay for each answer from a wallet."},
           {"Fireworks AI", "releases/fireworks.png", "API v1",
            "Runs large models on demand when your preferred provider is busy."},
           {"Morph", "releases/morph.png", "API v1",
            "Applies suggested code changes across files."}
         ],
         [
           {"Lutheos", "releases/lutheos.png", "API v1",
            "Lets you compare answers from several model families under one plan."},
           {"DeepInfra", "releases/deepinfra.png", "API v1",
            "Runs larger models without making you rent an entire computer."},
           {"AkashML", "releases/akashml.png", "API v1",
            "Finds computers on the Akash network to run your model."}
         ],
         [
           {"Chutes", "logos/chutes-light.svg", "API v1",
            "Connects you to models hosted by independent providers on Bittensor."},
           {"Dolphin", "logos/dolphin.png", "API v1",
            "Pools computing power to review long documents or test histories."},
           {"Pearl", "logos/pearl-light.svg", "API v1",
            "Tracks the credits each model uses when you compare answers."}
         ]
       ]},
      {"Work & earn",
       [
         [
           {"Antseed", "logos/antseed-light.svg", "CLI 0.1.286+",
            "Lets you buy answers from peers or earn USDC by serving a local model."},
           {"Malibu", "logos/malibu.png", "API v1",
            "Connects people who need AI answers with people offering spare Mac capacity."},
           {"Darkbloom", "logos/darkbloom.svg", "0.10.16+",
            "Runs paid AI jobs on an idle Mac while giving your apps priority."}
         ],
         [
           {"Arkhai SCM", "logos/arkhai.svg", "0.5.0",
            "Compares hourly prices and fees for renting computing power."},
           {"Taskmarket", "logos/taskmarket.svg", "signing rules 1.72.0",
            "Holds a job’s reward until the buyer picks a winning submission."}
         ],
         [
           {"POIDH", "logos/poidh.png", "v3",
            "Pays a reward for a photo or screenshot that proves a task is done."},
           {"Visa CLI", "logos/visa.png", "5.0.1",
            "Lists paid tasks so you can compare the reward with the cost of entering."}
         ],
         [
           {"Yukon", "logos/yukon.png", nil, "Shows open challenges and the best score to beat."},
           {"IMD", "logos/imd.svg", "protocol v1, worker 0.1.51+",
            "Shows which agents share a goal and which jobs are open."}
         ]
       ]}
    ]
  ]

  defp release_title, do: PublicDocuments.page("/cloak/releases")[:page_title]

  # Keep the grouped links usable even in Markdown readers that hide images.
  def markdown do
    links = RegentsWeb.Cloak.integration_links()
    groups = for column <- @columns, group <- column, do: markdown_group(group, links)

    PublicDocuments.fill_origin("""
    # #{release_title()}

    [![Cloak v0.12.0 market map]({{origin}}/images/cloak/releases/v0-12-0-map.png)]({{origin}}/cloak/releases)

    ## #{map_size(links)} integrations for your local agent to thrive

    Each label identifies a model, tool or connection used with Cloak v0.12.0. A “+” marks a minimum version.

    #{Enum.join(groups, "\n\n")}

    ---

    #{@heading}

    #{@body}\
    """)
  end

  defp markdown_group({section, rows}, links) do
    projects =
      for row <- rows, {name, _image, version, purpose} <- row do
        label = if version, do: " (#{version})", else: ""
        "- [#{name}](#{Map.fetch!(links, name)})#{label} — #{purpose}"
      end

    "**#{section}**\n\n#{Enum.join(projects, "\n")}"
  end

  def project_columns(assigns) do
    assigns = assign(assigns, columns: @columns, links: RegentsWeb.Cloak.integration_links())

    ~H"""
    <div :for={column <- @columns} class="release-map__column">
      <section :for={{title, rows} <- column}>
        <h2>{title}</h2>
        <div class="release-map__group">
          <div :for={row <- rows} class="release-map__row">
            <a
              :for={{name, image, _version, _purpose} <- row}
              href={Map.fetch!(@links, name)}
              class="release-map__project"
              aria-label={name}
              target="_blank"
              rel="noopener noreferrer"
            >
              <span><img src={~p"/images/cloak/#{String.split(image, "/")}"} alt="" /></span>
              <span>{if name == "Visa CLI", do: "CLI", else: name}</span>
            </a>
          </div>
        </div>
      </section>
    </div>
    """
  end

  attr :download_cta, :map, required: true
  attr :checksums, :map, required: true
  attr :platform_releases, :map, required: true

  def page(assigns) do
    assigns =
      assign(assigns,
        title: release_title(),
        heading: @heading,
        intro: @intro,
        story: @story
      )

    ~H"""
    <div class="cloak cloak-releases">
      <header class="release-hero">
        <svg viewBox="0 0 178 106" fill="currentColor" aria-hidden="true">
          <use href="#mark-crown" />
        </svg>
        <span class="release-hero__wordmark">Cloak</span>
        <h1>{@title}</h1>
        <CloakLive.download_actions
          download_cta={@download_cta}
          checksums={@checksums}
          platform_releases={@platform_releases}
        >
          <a class="release-map__read" href="#cloak-release">Read about v0.12.0 ↓</a>
        </CloakLive.download_actions>
      </header>
      <section class="release-map" aria-label="Cloak market map">
        <.project_columns />
      </section>
      <article id="cloak-release" tabindex="-1">
        {PublicDocuments.html(@heading)}
        <Regent.Primitives.copy_button
          id="cloak-release-copy"
          url="/cloak/releases.md"
        >
          <Regent.Icons.icon name="copy" /> Copy Page as Markdown
        </Regent.Primitives.copy_button>
        {PublicDocuments.html(PublicDocuments.fill_origin(@intro))}
        <video
          controls
          playsinline
          preload="metadata"
          poster={~p"/images/cloak/releases/v0-12-0.jpg"}
          width="1280"
          height="720"
          src={~p"/images/cloak/releases/v0-12-0.mp4"}
          aria-label="Cloak v0.12.0 with GPT-6.3 Astra in Persistent mode"
        >
          <a href={~p"/images/cloak/releases/v0-12-0.mp4"}>Watch the 41-second Cloak film</a>
        </video>
        {PublicDocuments.html(PublicDocuments.fill_origin(@story))}
      </article>
    </div>
    """
  end
end
