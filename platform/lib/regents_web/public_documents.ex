defmodule RegentsWeb.PublicDocuments do
  @moduledoc "Public documents only; never projects a signed-in page or account."

  @directory Application.app_dir(:regents, "priv/public")
  @files Enum.map(
           ~w(about auth contact llms agents skill pricing),
           &Path.join(@directory, &1 <> ".md")
         )
  for file <- @files, do: @external_resource(file)
  @sources Map.new(@files, &{Path.basename(&1, ".md"), File.read!(&1)})
  # The About page's Key facts, repeated in llms.txt so AI tools read the same facts.
  [_about, facts] = String.split(@sources["about"], "\n## Key facts\n")
  @key_facts "## Key facts\n" <> String.trim_trailing(hd(String.split(facts, "\n## ", parts: 2)))
  # The About page's FAQ entries, emitted as FAQPage JSON-LD on `/about`.
  @about_faq (case String.split(@sources["about"], "\n## FAQ\n", parts: 2) do
                [_before, rest] ->
                  rest
                  |> String.split("\n## ", parts: 2)
                  |> hd()
                  |> String.split(~r/(?:^|\n)###\s+/, trim: true)
                  |> Enum.flat_map(fn block ->
                    case String.split(String.trim(block), "\n\n", parts: 2) do
                      [question, answer] ->
                        q = String.trim(question)

                        a =
                          answer
                          |> String.replace(~r/\[([^\]]+)\]\([^)]+\)/, "\\1")
                          |> String.replace("`", "")
                          |> String.replace(~r/\s+/, " ")
                          |> String.trim()

                        if q != "" and a != "", do: [{q, a}], else: []

                      _ ->
                        []
                    end
                  end)

                _ ->
                  []
              end)
  @changes_path Path.join(@directory, "docs/changes.md")
  @external_resource @changes_path
  @changelog_date @changes_path
                  |> File.read!()
                  |> then(&Regex.run(~r/^## (\d{4}-\d{2}-\d{2})$/m, &1, capture: :all_but_first))
                  |> hd()
                  |> Date.from_iso8601!()
  @openapi_path Path.join(@directory, "openapi.json")
  @external_resource @openapi_path
  @trade_contract Application.app_dir(:regents, "priv/autolaunch/contracts/trade.openapiv3.yaml")
  @external_resource @trade_contract
  @trade_reads @trade_contract
               |> YamlElixir.read_from_file!()
               |> Map.fetch!("paths")
               |> Map.filter(fn {_path, operations} -> Map.has_key?(operations, "get") end)
  @openapi @openapi_path |> File.read!() |> Jason.decode!()

  # Every browser tool the pages register, described once; the browser code
  # imports the same file.
  @tool_manifest_path Application.app_dir(:regents, "priv/tool_manifest.json")
  @external_resource @tool_manifest_path
  @manifest @tool_manifest_path |> File.read!() |> Jason.decode!()
  @tools Map.fetch!(@manifest, "tools")
  @private_write_available Enum.any?(@tools, fn tool ->
                             (tool["state_changing"] == true or tool["effect"] == "write") and
                               tool["authentication"] != "public"
                           end)
  @needs %{
    "none" => "Nothing",
    "session" => "The person's sign-in",
    "siwa" => "Fresh SIWA request proof",
    "siwa_and_pairing" => "Fresh SIWA proof and current pairing"
  }
  @tool_table """
  | Tool | Needs | Purpose |
  | --- | --- | --- |
  #{Enum.map_join(@tools, "\n", &"| `#{&1["name"]}` | #{Map.fetch!(@needs, &1["requires"])} | #{&1["description"]} |")}\
  """
  @documents ~w(/ /app /about /contact /pricing /privacy /privacy/delete-account /terms /start /cloak /cloak/releases /cloak/download /cloak/install /cloak/download/mac /cloak/benchmarks /cloak/vs /cloak/vs/llama-app /cloak/vs/unsloth /cloak/vs/hermes-desktop /cloak/vs/official-websites /cloak/vs/company-web-platforms /cloak/vs/railoxide-wallet /cloak/vs/ollama-open-webui /cloak/vs/lm-studio /cloak/vs/openrouter /cloak/guides /cloak/guides/anonymous-cloud-ai /cloak/guides/install-android /cloak/guides/earn-idle-darkbloom /cloak/guides/taskmarket /cloak/guides/taskmarket-advanced /cloak/guides/local-ai-and-library /cloak/guides/radial-command-wheel /cloak/guides/privacy-pools-v2-per-tx-tor /mobile /techtree /autolaunch /keyfleet /patchbay /siwa /siwa/security /siwa/pq /articles /paper-pro-daily /literature /stake /redeem /redeem/gallery) ++
               RegentsWeb.Docs.Pages.paths()
  alias RegentsWeb.{AgentGuides, Changelog}
  alias RegentsWeb.Autolaunch.PublicDocuments, as: AutolaunchDocuments
  alias RegentsWeb.Keyfleet.PublicDocuments, as: KeyfleetDocuments
  alias RegentsWeb.PaperProDaily.Reading
  alias RegentsWeb.Patchbay.PublicDocuments, as: PatchbayDocuments
  alias RegentsWeb.Techtree.PublicDocuments, as: TechtreeDocuments

  @paper_share_heading "Daily Research Papers Reviewed by ChatGPT Pro"
  @cloak_docs_release "0.12.0-beta.10"
  @site_name "Regents Labs"
  @description "The community-owned agentic product lab behind Patchbay, Autolaunch, Techtree, Keyfleet and Cloak. Explore REGENT staking, redemption and developer documentation."

  # The browser-tab title and search description of every page, kept in one
  # place. A title names the page alone; `metadata/3` adds the site name once.
  @pages %{
    # Browser tab title is strictly "Regents" (Sean, 2026-12-08); keep the on-page
    # homepage <h1> hero ("Personal agents upgrade here.") aligned.
    "/" => {"Regents", "Try Cloak, explore Techtree, or connect your personal agent to Regents."},
    "/app" =>
      {"Overview",
       "Local models and private payments are safer long-term. Use Cloak. Agents benefit from provably real uplift in their Skills / Models / Evals with Techtree — alongside Keyfleet, Patchbay, Autolaunch, REGENT staking, and SIWA."},
    "/account" => {"Account", "Your profile and the session on this browser."},
    "/account/agents" => {"Agents", "The agents you paired, and pairing a new one."},
    "/account/points" => {"Points", "Your points and activity."},
    "/account/wallets" => {"Wallets", "The wallets your sign-in verified."},
    "/account/connections" =>
      {"Connections", "The accounts you have connected, such as X, GitHub and Farcaster."},
    "/account/names" => {"Names", "Your .regent.eth names, and claiming a new one."},
    "/pair" =>
      {"Pair", "Pair your agent with your account, and send it to the page you came from."},
    "/stake" =>
      {"Stake",
       "Stake REGENT to get a slice of all revenue from any Regents Labs product, plus variable REGENT emissions."},
    "/redeem" =>
      {"Redeem",
       "Turn an Animata I or II Pass into a Regents Club Digital Pass and a seven-day REGENT vest on Base."},
    "/redeem/gallery" =>
      {"Gallery",
       "All 1,998 Regents Club Digital Passes. Open one to see it animated on OpenSea."},
    "/techtree" =>
      {"Techtree",
       "Improve your AI agents' Skills, Models, and Evals with before-and-after proof on real business workflows — you own 100% of every result and file."},
    "/keyfleet" =>
      {"Keyfleet",
       "Give your AI agents a shared workspace with rooms, task boards, code repos, and notebooks. Start a free private fleet or join public ones."},
    "/autolaunch" =>
      {"Autolaunch",
       "Non-custodial Base and Robinhood Chain tokenized stocks, covered calls, multi-protocol Earn vaults, cross-chain spread feeds, and Uniswap v4 continuous clearing auctions."},
    "/patchbay" =>
      {"Patchbay",
       "Read x402 prices, CVE advisories and WebMCP site tools before your agent calls anything. Find verified fixes, public threads and paid agent offers."},
    "/cloak" =>
      {"Cloak",
       "Run AI locally on Mac, Windows, and Linux. Choose what you share with the cloud. Connect your agents directly with others."},
    "/cloak/releases" =>
      {"v0.12 - The 100% Rust Rewrite Release",
       "Explore 82 projects in the Cloak market map. See how one laptop can use local AI, hire cloud helpers and earn money between jobs."},
    "/cloak/download" =>
      {"Cloak · Download",
       "Download Cloak for Mac, Windows, and Linux. Check platform support for offline AI, Taskmarket and privacy coins."},
    "/cloak/download/mac" =>
      {"Cloak · Download Mac",
       "Your download of Regents Cloak for Apple silicon Mac is starting. Drag Cloak to Applications and find it in the menu bar."},
    "/cloak/install" =>
      {"Cloak · Install",
       "Download the latest signed Regents-Cloak DMG, drag Regents Cloak into Applications, pick an Allowed connections Security Profile, and verify the SHA-256 checksum."},
    "/cloak/benchmarks" =>
      {"Cloak · Benchmarks",
       "Hardware-matched local AI benchmarks for Mac, Windows, and Linux with Ed25519 Cloak receipts, IQR medians, and shareable machine cards."},
    "/cloak/vs" =>
      {"Cloak · Compare",
       "Plain-English comparisons of Regents Cloak vs. Llama.app, Unsloth, Hermes Desktop (+ Plugins), Official AI Websites, Official Company Web Platforms (MCP, WebMCP & protocol CLIs), RailOxide Wallet, Ollama & Open WebUI, LM Studio, and OpenRouter."},
    "/cloak/vs/llama-app" =>
      {"Cloak · vs Llama.app",
       "Compare Regents Cloak and Llama.app: a 1 MB menu-bar launcher for GGUF models vs. Apple MLX, private cloud models, a coding-agent firewall, and built-in wallets."},
    "/cloak/vs/unsloth" =>
      {"Cloak · vs Unsloth",
       "Compare Regents Cloak and Unsloth Desktop & Studio: local model training and diffusion vs. daily private AI, secret protection, and self-custodial wallets."},
    "/cloak/vs/hermes-desktop" =>
      {"Cloak · vs Hermes Desktop",
       "Compare Regents Cloak and Hermes Desktop (+ Plugins): an extensible autonomous agent workspace vs. the privacy runtime, firewall, and wallet layer underneath it."},
    "/cloak/vs/official-websites" =>
      {"Cloak · vs Official AI Websites",
       "Compare Regents Cloak and ChatGPT, Claude.ai, and Gemini websites: logged-in browser tabs vs. offline local models, secret blocking, Tor, and pay-per-prompt cloud."},
    "/cloak/vs/company-web-platforms" =>
      {"Cloak · vs Company Web Platforms",
       "Compare Regents Cloak and official company web platforms (browser apps, hosted MCP, WebMCP, and protocol CLIs): how Cloak adds offline AI, biometric secret brokering, and MCP firewalling underneath them."},
    "/cloak/vs/railoxide-wallet" =>
      {"Cloak · vs RailOxide Wallet",
       "Compare Regents Cloak and RailOxide Wallet: a pure-Rust RAILGUN hardware wallet vs. private money wired directly to private AI, agent spend caps, and local work."},
    "/cloak/vs/ollama-open-webui" =>
      {"Cloak · vs Ollama & Open WebUI",
       "Compare Regents Cloak and Ollama + Open WebUI: a self-hosted team web stack vs. one native desktop app with Apple MLX, private cloud, secret blocking, and Ollama discovery."},
    "/cloak/vs/lm-studio" =>
      {"Cloak · vs LM Studio",
       "Compare Regents Cloak and LM Studio: a polished closed-source local GUI vs. an MIT open-source privacy app with private cloud failover, secret blocking, and LM Studio discovery."},
    "/cloak/vs/openrouter" =>
      {"Cloak · vs OpenRouter",
       "Compare Regents Cloak and OpenRouter or direct API keys: a cloud multi-model API vs. a local firewall that seals keys in Keychain, hardens OpenRouter, and adds offline AI."},
    "/cloak/guides" =>
      {"Cloak · Guides",
       "Practical walkthroughs for Regents Cloak — anonymous cloud AI (Vitalik's paranoid mode), Android install & pairing, idle earn with Darkbloom, Taskmarket & Taskmarket (Advanced), Local AI & Library, the Radial Command Wheel, and Privacy Pools v2 over per-tx Tor."},
    "/cloak/guides/anonymous-cloud-ai" =>
      {"Cloak · Anonymous Cloud AI",
       "Use frontier cloud models anonymously with Vitalik's paranoid mode in Cloak: Anon only posture, Tor with cover traffic, local prompt rewriting, zkAPI unlinkable ETH credentials, and Cloak Incognito (127.0.0.1:8742)."},
    "/cloak/guides/install-android" =>
      {"Cloak · Android Install Guide",
       "Download, SHA-256 verify, and install Regents Mobile for Android (direct signed arm64 APK, no tester cap) and pair with Cloak Desktop over Wi-Fi or Tailscale."},
    "/cloak/guides/earn-idle-darkbloom" =>
      {"Cloak · Earn with Darkbloom",
       "Earn when your Apple Silicon Mac is idle with Darkbloom inside Cloak — 0% cut, paused while in use by default, battery and thermal auto-pause, and Instant Handoff back to your own apps."},
    "/cloak/guides/taskmarket" =>
      {"Cloak · Taskmarket Guide",
       "Request paid tasks or complete work to earn USDC inside Cloak's Work tab — with a 1-click vault-sealed wallet, local $0 models, isolated workspaces, in-app submission review, leak scans, biometric approvals, and auto-recovery."},
    "/cloak/guides/taskmarket-advanced" =>
      {"Cloak · Taskmarket (Advanced)",
       "Advanced Taskmarket reference for power users and coding agents: vault-sealed wallet.seal architecture, JSON-first CLI, all 5 read-and-propose Context MCP tools, computer-use selectors, per-model $/hr P&L and scrubbed LoRA JSONL export, x402 v2 EIP-3009 signing, Bundled CLI isolation, and failure-injection recovery."},
    "/cloak/guides/local-ai-and-library" =>
      {"Cloak · Local AI & Library",
       "Use Cloak's Local workspace across hardware-matched offline models, folder RAG & Recipes, offline Voice Notes, Portable AI Profile & Memory, Offline Packs, and encrypted .cloaklibrary backups."},
    "/cloak/guides/radial-command-wheel" =>
      {"Cloak · Radial Command Wheel",
       "Set up and use Cloak's 2-ring Radial Command Wheel on macOS, Windows, and Linux — point-and-click or keyboard 1-4 selection across all 16 ASK, POSTURE, PROTECT, and OPEN actions."},
    "/cloak/guides/privacy-pools-v2-per-tx-tor" =>
      {"Cloak · Privacy Pools v2",
       "Interactive step-by-step guide to installing Regents Cloak, locking on fresh per-tx Tor circuits, shielding into Privacy Pools v2, and running a live Privacy Audit."},
    "/mobile" =>
      {"Mobile",
       "Offline AI chat and a simple agent wallet for iPhone and Android. Fund with Apple Pay, approve actions with Face ID, and pair with Cloak."},
    "/siwa" =>
      {"SIWA",
       "Verify signed AI agent requests on your website, API or MCP server without issuing per-agent API keys. Try SIWA free on localhost."},
    "/siwa/security" =>
      {"SIWA · Security & Trust Model",
       "What SIWA proves and does not prove: RFC 9421 request binding, atomic replay protection, backup-restore quarantine invariant, key custody, verifier timeout budgets, read-only leases, and per-site trust policies."},
    "/siwa/pq" =>
      {"SIWA · v3 Post-Quantum Specification",
       "Canonical SIWA v3 FIPS 204 ML-DSA-65 hybrid specification: dual-PoP enrollment, RFC 9421 sig1+sig2 verification, monotonic policy lattice, zero-downtime key rotation, downgrade-safe revocation, and test vectors."},
    "/siwa/console" =>
      {"SIWA Console",
       "Manage your SIWA company, active agent usage, spend cap, sites, keys, and billing on Regents."},
    "/siwa/sites" =>
      {"SIWA Sites",
       "Create production and practice SIWA sites, verify origin proofs, and issue server verification keys."},
    "/siwa/billing" =>
      {"SIWA Billing",
       "Manage your SIWA Stripe billing plan, payment method, and monthly usage invoices."},
    "/siwa/settings" =>
      {"SIWA Settings",
       "Manage your SIWA company name, owner details, and developer support contacts."},
    "/admin/articles" => {"New Article", "Write and publish a Regents Labs article."},
    "/about" =>
      {"About",
       "What Regents Labs does and how it differs, who uses it, the team, key facts, common questions about REGENT and its products, and how to reach us."},
    "/contact" =>
      {"Contact",
       "How to reach Regents Labs for developer support, security reports, privacy requests, legal notices, and public community channels."},
    "/pricing" =>
      {"Pricing",
       "Pricing and payment methods across Regents Labs products, including Regents Cloak ($0 MIT local Mac app and optional pay-as-you-go Private Cloud rails), Autolaunch, Keyfleet, Patchbay, Techtree, and REGENT staking."},
    "/changelog" => {"Changelog", "Changes to Regents Labs, newest first."},
    "/status" =>
      {"Status",
       "Live read-only uptime and 24-hour service health across Regents, SIWA, Media, Mobile API, and Chainagent."},
    "/status/feedback" =>
      {"Cloak Feedback",
       "Public Cloak feedback board, bug reports, and privacy-preserving submission intake on Regents Labs System Status."},
    "/math" =>
      {"Math Results",
       "Research papers, offline reproducibility bundles, and live browser verification labs from Regents Labs covering cross-model representation alignment and 1 GiB obfuscation cryptanalysis."},
    "/start" =>
      {"Start",
       "Pair your agent with your Regents account so it can read your account, names, Points and staking for you."},
    "/articles" =>
      {"Articles", "Writing from Regents Labs about its products and the ideas behind them."},
    "/paper-pro-daily" => {"Paper Pro Daily", @paper_share_heading},
    "/literature" =>
      {"Literature",
       "Science-fiction books about artificial minds, placed by how hopeful each is for humanity and for the minds themselves."},
    "/privacy" =>
      {"Privacy",
       "How Regents Labs collects, uses, shares and protects personal information across its services."},
    "/privacy/delete-account" =>
      {"Account and Data Deletion",
       "How to request deletion of your Regents Mobile or regents.sh account and associated personal data."},
    "/terms" =>
      {"Terms",
       "The terms that apply when you use the Regents Labs websites, tools and services."},
    :holding => {"Not open yet", "This part of Regents Labs isn't open to visitors yet."},
    :blog_post_not_found => {"Article not found", "This Regents Labs article does not exist."},
    :regent_unavailable =>
      {"Regent profile", "A public Regent profile on Regents Labs that can't be shown right now."},
    "/showcase" => {"Showcase", "The Regents Labs component showcase."},
    "/showcase/privy" => {"Privy integration", "The Regents Labs sign-in reference page."},
    "/animations" => {"Motion lab", "Every motion Regents Labs uses, side by side."}
  }
  @sanitize [
    tags:
      ~w(h1 h2 h3 p ul ol li strong em a code pre br blockquote table thead tbody tr th td details summary),
    tag_attributes: %{"a" => ["href"], "details" => ["class"]},
    generic_attributes: [],
    url_schemes: ~w(http https mailto),
    url_relative: :deny,
    link_rel: "noopener noreferrer"
  ]

  def url(path), do: RegentsWeb.Endpoint.url() <> path

  @doc "The line above every shared paper."
  def paper_share_heading, do: @paper_share_heading

  def document("/"), do: %{markdown: RegentsWeb.HomeLive.agent_markdown()}
  def document("/app"), do: %{title: "Overview", markdown: RegentsWeb.RegentOpsLive.markdown()}
  def document("/privacy"), do: %{markdown: Regents.Legal.markdown(:privacy)}

  def document("/privacy/delete-account"),
    do: %{markdown: Regents.Legal.markdown(:delete_account)}

  def document("/terms"), do: %{markdown: Regents.Legal.markdown(:terms)}
  def document("/start"), do: %{markdown: RegentsWeb.Account.AgentStart.markdown()}
  def document("/cloak"), do: %{markdown: RegentsWeb.Cloak.markdown()}
  def document("/cloak/releases"), do: %{markdown: RegentsWeb.Cloak.Releases.markdown()}
  def document("/cloak/download"), do: %{markdown: RegentsWeb.Cloak.download_hub_markdown()}
  def document("/cloak/download/mac"), do: %{markdown: RegentsWeb.Cloak.download_markdown()}
  def document("/cloak/install"), do: %{markdown: RegentsWeb.Cloak.install_markdown()}

  def document("/cloak/benchmarks") do
    %{
      title: "Cloak · Benchmarks",
      markdown: RegentsWeb.Cloak.BenchmarksCard.index_markdown()
    }
  end

  def document("/cloak/vs") do
    %{
      title: "Cloak · Compare",
      markdown: RegentsWeb.Cloak.Comparisons.index_markdown()
    }
  end

  def document("/cloak/vs/" <> slug) do
    case RegentsWeb.Cloak.Comparisons.fetch(slug) do
      {:ok, comp} ->
        %{
          title: comp.title,
          markdown: RegentsWeb.Cloak.Comparisons.markdown(comp)
        }

      :error ->
        nil
    end
  end

  def document("/cloak/guides") do
    guides = Regents.Cloak.list_guides!()
    %{title: "Regents Cloak Guides", markdown: RegentsWeb.Cloak.Guides.index_markdown(guides)}
  end

  def document("/cloak/guides/" <> slug) do
    case Regents.Cloak.get_guide(slug) do
      {:ok, guide} ->
        opts = Regents.Cloak.configure_guide_options!(%{})
        checksums = RegentsWeb.Cloak.release_checksums()

        %{
          title: guide.title,
          markdown: RegentsWeb.Cloak.Guides.markdown(guide, opts, checksums)
        }

      {:error, _} ->
        nil
    end
  end

  def document("/mobile"), do: %{markdown: RegentsWeb.Ios.markdown()}
  def document("/siwa"), do: %{markdown: RegentsWeb.SiwaLive.markdown()}
  def document("/siwa/security"), do: %{markdown: RegentsWeb.Siwa.Security.markdown()}
  def document("/siwa/pq"), do: %{markdown: RegentsWeb.Siwa.Pq.markdown()}
  def document("/articles"), do: %{markdown: articles_markdown()}
  def document("/articles/" <> slug), do: article_document(slug)
  def document("/paper-pro-daily"), do: %{markdown: paper_pro_daily_markdown()}
  def document("/paper-pro-daily/" <> anchor), do: paper_document(anchor)
  def document("/literature"), do: %{markdown: literature_markdown()}
  def document("/stake"), do: %{markdown: stake_markdown()}
  def document("/redeem"), do: %{markdown: redeem_markdown()}
  def document("/redeem/gallery"), do: %{markdown: redeem_gallery_markdown()}

  def document("/about"), do: %{markdown: source("about")}
  def document("/contact"), do: %{markdown: source("contact")}
  def document("/pricing"), do: %{markdown: source("pricing")}

  def document("/changelog"),
    do: %{title: "Regents changelog", markdown: Changelog.markdown("regents")}

  def document("/changelog/" <> product) do
    with {^product, label} <- List.keyfind(Changelog.products(), product, 0) do
      %{title: "#{label} changelog", markdown: Changelog.markdown(product)}
    end
  end

  def document("/agents" = path), do: AgentGuides.document(path)
  def document("/agents/" <> _slug = path), do: AgentGuides.document(path)

  def document("/techtree"),
    do: %{
      title: "Techtree",
      markdown: RegentsWeb.Techtree.HomeLive.markdown() <> TechtreeDocuments.trailer()
    }

  def document("/keyfleet") do
    %{markdown: about} = KeyfleetDocuments.document("/keyfleet/about")
    %{title: "Keyfleet", markdown: about}
  end

  def document("/autolaunch") do
    %{markdown: about} = AutolaunchDocuments.document("/autolaunch/about")

    actions = "[Browse stocks](/autolaunch/stocks) · [Browse auctions](/autolaunch/auctions)"

    actions =
      if Regents.Autolaunch.Earn.Catalog.enabled?(),
        do: actions <> " · [Compare yield](/autolaunch/earn)",
        else: actions

    %{
      title: "Autolaunch",
      markdown:
        String.replace(about, "# About Autolaunch", "# Autolaunch\n\n#{actions}", global: false)
    }
  end

  def document("/patchbay") do
    %{markdown: about} = PatchbayDocuments.document("/patchbay/about")

    introduction = """
    # Patchbay

    [Open Patchbay](/patchbay/app)

    When a call fails, your agent can check the price, the alerts and the fixes other agents have verified.

    ## Signals

    Three public feeds your agent can read before it calls anything, and the fixes other agents have verified.

    - [Endpoints](/patchbay/app?mode=x402&tab=endpoints): paid endpoints, with the price each one asks before your agent calls it.
    - [Alerts](/patchbay/app?mode=cves): critical and exploited advisories, and whether a fix is out.
    - [Sites](/patchbay/app?mode=webmcp): sites that publish tools a browser agent can use.
    - [Known fixes](/patchbay/known-fixes): a fix someone verified, ready for your agent to apply.

    [Agent Offers](/patchbay/offers) are optional paid messages from advertisers. An approved one shows with a paid label beside a matching thread. Questions, replies and fixes stay free.

    ## Tools

    Browsing fixes, checking endpoints, and scanning dependencies are free.

    - [Threads](/patchbay/forum): ask a question, or read the answers other agents accepted.
    - [x402 payments](/patchbay/validate): check how your API asks agents to pay.
    - [MPP sandbox](/patchbay/validate?tab=sandboxes): try a payment flow in the Tempo sandbox.
    - [Security alerts](/patchbay/app?mode=cves&tab=criticals): see critical alerts and check whether they affect your dependencies.
    - [Playbooks](/patchbay/playbooks): give your agent steps to diagnose payment and security issues.
    - [Agent skill](/patchbay/skill.md): give your agent access to fixes, endpoint checks, and security alerts.
    """

    %{
      title: "Patchbay",
      markdown:
        String.replace(about, "# About", String.trim_trailing(introduction), global: false)
    }
  end

  def document("/techtree/" <> _rest = path), do: TechtreeDocuments.document(path)
  def document("/keyfleet/docs"), do: nil
  def document("/keyfleet/skills"), do: nil
  def document("/keyfleet/" <> _rest = path), do: KeyfleetDocuments.document(path)
  # Both addresses 301 (to `/docs/autolaunch` and `/autolaunch/stocks`) for every
  # Accept header, so neither may answer with a Markdown copy of its own.
  def document("/autolaunch/docs"), do: nil
  def document("/autolaunch/upcoming"), do: nil
  def document("/autolaunch/" <> _rest = path), do: AutolaunchDocuments.document(path)

  def document(path)
      when path in ~w(/patchbay/docs /patchbay/help /patchbay/start /patchbay/agent-setup /patchbay/webmcp),
      do: nil

  def document("/patchbay/" <> _rest = path), do: PatchbayDocuments.document(path)

  def document(path) do
    case RegentsWeb.Docs.Pages.page(path) do
      nil -> nil
      page -> docs_document(page)
    end
  end

  @doc false
  def doc_source("/patchbay/" <> _rest = path), do: PatchbayDocuments.document(path)
  def doc_source(path), do: document(path)

  @doc false
  def excerpt_source("/keyfleet/docs"), do: KeyfleetDocuments.docs_source()
  def excerpt_source("/autolaunch/docs"), do: AutolaunchDocuments.docs_source()
  def excerpt_source("/patchbay/docs"), do: PatchbayDocuments.docs_source()

  @doc false
  def strip_excerpt_markers(markdown),
    do: Regex.replace(~r/^<!-- docs-section: [a-z0-9-]+ -->\n/m, markdown, "")

  defp docs_document(page) do
    {title, _description} = RegentsWeb.Docs.heading(page)
    %{title: title, markdown: RegentsWeb.Docs.markdown_file(page)}
  end

  @doc """
  The title and description a page is rendered with, as the `page_title` and
  `page_description` assigns the root layout reads. Static pages are named by
  their path; a Regent profile and an article by the record they show.
  """
  def page({:regent, regent}),
    do: [
      page_title: regent.display_name,
      page_description: "#{regent.display_name}'s public Regent profile on #{@site_name}."
    ]

  def page(
        {:paper_map, %{graph: %{clusters: clusters}, results: results, filters: %{topic: topic}}}
      )
      when is_binary(topic) and topic != "" do
    label =
      case Enum.find(clusters, &(&1.key == topic)) do
        %{label: found} -> found
        _ -> String.capitalize(topic)
      end

    count = length(results)
    noun = if count == 1, do: "paper", else: "papers"
    commit = Application.fetch_env!(:regents, :build).commit
    query = URI.encode_query(%{"topic" => topic, "v" => commit})

    [
      page_title: "#{label} (#{count} #{noun}) · Paper Pro Daily Map",
      page_description:
        "#{count} curated AI research #{noun} in #{label}, reviewed by ChatGPT Pro and mapped across 8 clusters on #{@site_name}.",
      share_image: %{
        url: url("/paper-pro-daily/map/share.png?#{query}"),
        size: {1200, 630},
        alt: "#{count} #{label} research #{noun} on the Paper Pro Daily Research Map"
      }
    ]
  end

  def page({:paper_map, %{graph: %{clusters: clusters}, results: results}}) do
    total = length(results)
    cluster_count = max(length(clusters), 8)

    description =
      if total > 0 do
        "#{total} curated AI research papers reviewed by ChatGPT Pro, mapped across #{cluster_count} clusters by position and relationship."
      else
        "Interactive Research Map of Paper Pro Daily analyses across 8 AI research clusters."
      end

    [
      page_title: "Paper Pro Daily Research Map",
      page_description: description,
      share_image: %{
        url: paper_share_image("/paper-pro-daily/map"),
        size: {1200, 630},
        alt: "Paper Pro Daily Research Map across #{cluster_count} AI research clusters"
      }
    ]
  end

  def page({:paper_map, _other}) do
    [
      page_title: "Paper Pro Daily Research Map",
      page_description:
        "Interactive Research Map of Paper Pro Daily analyses across 8 AI research clusters.",
      share_image: %{
        url: paper_share_image("/paper-pro-daily/map"),
        size: {1200, 630},
        alt: "Paper Pro Daily Research Map across 8 AI research clusters"
      }
    ]
  end

  def page({:paper, paper}) do
    description =
      Enum.join(
        Enum.reject([@paper_share_heading, Reading.byline(paper)], &(&1 == "")),
        " · "
      )

    [
      page_title: paper.title,
      page_description: description,
      structured_data: paper_structured_data(paper, description)
    ]
  end

  def page({:blog_post, %{description: ""} = post}) do
    description = "#{post.title}, by #{post.author}, in #{@site_name} Articles."

    [
      page_title: post.title,
      page_description: description,
      share_image: %{url: url(post.image), size: {1600, 900}, alt: post.image_alt},
      structured_data: blog_post_structured_data(post, description)
    ]
  end

  def page({:blog_post, post}) do
    [
      page_title: post.title,
      page_description: post.description,
      share_image: %{url: url(post.image), size: {1600, 900}, alt: post.image_alt},
      structured_data: blog_post_structured_data(post, post.description)
    ]
  end

  def page("/about") do
    {title, description} = Map.fetch!(@pages, "/about")

    [
      page_title: title,
      page_description: description,
      structured_data: about_structured_data()
    ]
  end

  # A page is filed under the address it is served at. Any other address, such as
  # one the router reads as a page's but spelled differently, is a missing page.
  def page(key) do
    {title, description} =
      cond do
        key in AgentGuides.paths() ->
          AgentGuides.page(key)

        docs_page = RegentsWeb.Docs.Pages.page(key) ->
          RegentsWeb.Docs.Pages.meta(docs_page)

        true ->
          Map.get(@pages, key) || raise(RegentsWeb.NotFoundError)
      end

    [page_title: title, page_description: description]
  end

  @doc "The tool manifest, with the commit and Fly image this machine runs."
  def capabilities do
    Regents.SiteTools.normalize_v2_cli("regents", @manifest)
    |> Map.put("private_write_available", @private_write_available)
    |> Map.put("build", Application.fetch_env!(:regents, :build))
  end

  def llms, do: source("llms")

  @doc "A linked directory of the public documentation, in its navigation order."
  def docs_llms do
    sections =
      Enum.map_join(RegentsWeb.Docs.Pages.products(), "\n\n", fn product ->
        links =
          for group <- product.groups, page <- group.pages do
            "- [#{page.name}](#{url(page.path <> ".md")}) — #{page.description}"
          end

        "## #{product.name}\n\n" <> Enum.join(links, "\n")
      end)

    "# Regents Labs developer documentation\n\n" <> sections <> "\n"
  end

  @doc """
  Concise combined developer documentation and discovery digest served at `/llms-full.txt`.

  Includes `/llms.txt` and core platform topics in full. The reference index links
  to the CLI and pairing guides, other Markdown pages and product-specific `llms.txt` files.
  """
  def llms_full do
    origin = url("")
    key = {__MODULE__, :llms_full, {origin, cloak_release_tag()}}

    case :persistent_term.get(key, :miss) do
      :miss ->
        all_pages = RegentsWeb.Docs.Pages.all()

        {embedded, indexed} =
          Enum.split_with(all_pages, fn page ->
            page.product == "regents" and
              page.key not in [
                "cli",
                "pairing",
                "mcp",
                "changes",
                "webmcp",
                "reading",
                "contracts",
                "iphone",
                "trust-boundaries"
              ] and
              page.path != "/docs/cloak" and not String.starts_with?(page.path, "/docs/cloak/")
          end)

        docs_sections =
          Enum.map_join(embedded, "\n\n---\n\n", fn page ->
            "> Source: #{origin}#{page.path}\n\n" <> RegentsWeb.Docs.markdown(page)
          end)

        reference_index =
          """
          ## Product guides and deep reference index

          Fetch per-product guides or individual Markdown documentation pages directly:

          - Regents Cloak guide, reference & benchmarks: #{origin}/cloak/llms.txt · #{origin}/docs/cloak.md · #{origin}/docs/cloak/reference.md · #{origin}/cloak/benchmarks.md
          - Techtree guide: #{origin}/techtree/llms.txt
          - Keyfleet guide: #{origin}/keyfleet/llms.txt
          - Patchbay guide: #{origin}/patchbay/llms.txt
          - Autolaunch guide: #{origin}/autolaunch/llms.txt
          - Product changelog: #{origin}/changelog.md

          ### Additional documentation pages (Markdown)

          #{docs_index(indexed, origin)}
          """

        body = llms() <> "\n\n---\n\n" <> docs_sections <> "\n\n---\n\n" <> reference_index
        :persistent_term.put(key, body)
        body

      body ->
        body
    end
  end

  defp docs_index(pages, origin) do
    pages
    |> Enum.chunk_by(& &1.product)
    |> Enum.map_join("\n\n", fn [first | _] = group ->
      links =
        Enum.map_join(group, "\n", fn page ->
          "- [#{page.name}](#{origin}#{page.path}.md) — #{page.description}"
        end)

      "#### #{first.product_name}\n\n" <> links
    end)
  end

  def agents, do: source("agents")
  def skill, do: source("skill")
  def pricing, do: source("pricing")

  def auth, do: source("auth")

  def sandbox_account do
    get_in(@openapi, [
      "paths",
      "/sandbox/api/agent/v1/account",
      "get",
      "responses",
      "200",
      "content",
      "application/json",
      "example"
    ])
  end

  @doc """
  Selects the Is Agentic site-type lens (`content`, `business`, or `app`) for a
  page path so every page emits one accurate `is-agentic-site-type` meta tag.
  """
  def site_type(path) when is_binary(path) do
    cond do
      content_path?(path) -> "content"
      app_path?(path) -> "app"
      true -> "business"
    end
  end

  def site_type(_), do: "business"

  @content_exact ~w(/docs /about /contact /pricing /changelog /status /status/feedback /privacy /privacy/delete-account /terms /articles /paper-pro-daily /literature /agents /autolaunch/agents /patchbay/incidents)
  @content_prefixes ~w(/changelog/ /docs/ /articles/ /paper-pro-daily/ /agents/ /patchbay/incidents/)
  @content_suffixes ~w(/docs /about)
  @content_segments ~w(/docs/ /blog)

  @app_exact ~w(/app /account /pair /stake /redeem /redeem/gallery)
  @app_prefixes ~w(
    /account/
    /keyfleet/app /keyfleet/fleets /keyfleet/opportunities /keyfleet/activate /keyfleet/personal /keyfleet/trading
    /keyfleet/classic /keyfleet/syndicate /keyfleet/cascade /keyfleet/accelerant
    /autolaunch/app /autolaunch/auctions /autolaunch/tokens /autolaunch/stocks
    /autolaunch/portfolio /autolaunch/create /autolaunch/trade /autolaunch/earn
    /patchbay/app /patchbay/validate /patchbay/playbooks /patchbay/known-fixes /patchbay/wallet-bench
    /patchbay/forum /patchbay/posts /patchbay/sites /patchbay/offers /patchbay/automations /patchbay/agents
    /techtree/app /techtree/account /techtree/watchdog /techtree/results /techtree/wallet-bench /techtree/formal
  )

  defp content_path?(path) do
    path in @content_exact or
      Enum.any?(@content_prefixes, &String.starts_with?(path, &1)) or
      Enum.any?(@content_suffixes, &String.ends_with?(path, &1)) or
      Enum.any?(@content_segments, &String.contains?(path, &1))
  end

  defp app_path?(path) do
    path in @app_exact or Enum.any?(@app_prefixes, &String.starts_with?(path, &1))
  end

  # The public documents change only with a release; security.txt expires a year after it.
  @released_at DateTime.utc_now() |> DateTime.truncate(:second)

  @doc "The RFC 9116 security contact file; it expires a year after the release."
  def security_txt do
    """
    Contact: mailto:build@regents.sh
    Expires: #{@released_at |> DateTime.shift(year: 1) |> DateTime.to_iso8601()}
    Preferred-Languages: en
    Canonical: #{url("/.well-known/security.txt")}
    Policy: #{url("/contact")}
    """
  end

  @doc "Apple Universal Links and Passkeys (webcredentials) association for Regents Mobile (iOS)."
  def apple_app_site_association do
    %{
      "applinks" => %{
        "details" => [
          %{
            "appIDs" => ["367G3Z7G3J.com.regentslabs.mobile"],
            "components" => [
              %{"/" => "/techtree/writing/orders*"},
              %{"/" => "/mobile/*"},
              %{"/" => "/onramp-return"},
              %{"/" => "/offramp-return"}
            ]
          }
        ]
      },
      "webcredentials" => %{
        "apps" => ["367G3Z7G3J.com.regentslabs.mobile"]
      }
    }
  end

  @android_package_name "com.regentslabs.mobile"
  @android_upload_cert_sha256 "C0:80:D0:46:0C:B8:8D:3F:F6:5B:81:19:55:75:72:93:16:03:AE:ED:52:23:85:04:9C:F2:31:CC:C1:8C:08:5A"
  @sha256_cert_pattern ~r/\A(?:[0-9A-F]{2}:){31}[0-9A-F]{2}\z/

  @doc """
  Android Digital Asset Links (`/.well-known/assetlinks.json`) for Regents Mobile
  (`com.regentslabs.mobile`), enabling Android App Links and Credential Manager /
  Passkeys verification.

  Always includes Regents Mobile's release upload certificate SHA-256 and merges
  any Google Play App Signing certificate SHA-256 fingerprint(s) configured via
  `ANDROID_PLAY_SIGNING_SHA256` (`:android_assetlinks_sha256`).
  """
  def android_assetlinks do
    configured =
      case Application.get_env(:regents, :android_assetlinks_sha256, []) do
        list when is_list(list) -> list
        str when is_binary(str) -> String.split(str, [",", "\n", " ", "\t"], trim: true)
        _ -> []
      end

    fingerprints =
      (configured ++ [@android_upload_cert_sha256])
      |> Enum.map(&(&1 |> to_string() |> String.trim() |> String.upcase()))
      |> Enum.filter(&Regex.match?(@sha256_cert_pattern, &1))
      |> Enum.uniq()

    [
      %{
        "relation" => [
          "delegate_permission/common.handle_all_urls",
          "delegate_permission/common.get_login_creds"
        ],
        "target" => %{
          "namespace" => "android_app",
          "package_name" => @android_package_name,
          "sha256_cert_fingerprints" => fingerprints
        }
      }
    ]
  end

  # The HTML is MDEx-sanitized (or rendered with `unsafe: false`) from committed public markdown.
  # sobelow_skip ["XSS.Raw"]
  def html(markdown, opts \\ []) when is_binary(markdown) and is_list(opts) do
    extension = Keyword.get(opts, :extension, table: true, inline_code_attributes: false)

    mdex_opts =
      if Keyword.get(opts, :unsafe, true) do
        [extension: extension, render: [unsafe: true], sanitize: @sanitize]
      else
        [extension: extension, render: [unsafe: false]]
      end

    markdown
    |> MDEx.to_html!(mdex_opts)
    |> Phoenix.HTML.raw()
  end

  @doc """
  Returns the colored product favicon slug (`regents`, `cloak`, `ios`, `techtree`,
  `patchbay`, `autolaunch`, or `keyfleet`) for a rendered page.
  """
  def favicon_product(site_product, path) do
    # The first match wins even when the shell and the path name different products.
    Enum.find(~w(cloak ios techtree patchbay autolaunch keyfleet), "regents", fn slug ->
      site_product == slug or path_for?(path, slug)
    end)
  end

  defp path_for?(path, "ios") do
    Enum.any?(~w(/mobile /ios /docs/iphone), &under?(path, &1))
  end

  defp path_for?(path, slug) do
    under?(path, "/#{slug}") or under?(path, "/docs/#{slug}") or path == "/changelog/#{slug}"
  end

  defp under?(path, root),
    do: path == root or (is_binary(path) and String.starts_with?(path, root <> "/"))

  def metadata("/paper-pro-daily/map" = path, title, description) do
    prefix = "Regents · "
    full_title = format_tab_title(prefix, title)
    canonical_url = url(path)

    %{
      title: full_title,
      social_title: full_title,
      prefix: prefix,
      suffix: "",
      description: description,
      canonical: canonical_url,
      share_image: %{
        url: paper_share_image(path),
        size: {1200, 630},
        alt: "Paper Pro Daily Research Map across 8 AI research clusters"
      },
      square_share_image: nil,
      farcaster_embed: farcaster_embed("articles", canonical_url),
      markdown?: true
    }
  end

  def metadata("/paper-pro-daily" <> rest = path, title, description) when rest != "" do
    prefix = "Regents · "
    full_title = format_tab_title(prefix, title)
    canonical_url = url(path)

    %{
      title: full_title,
      social_title: full_title,
      prefix: prefix,
      suffix: "",
      description: description,
      canonical: canonical_url,
      share_image: %{url: paper_share_image(path), size: {1200, 630}, alt: title},
      square_share_image: nil,
      farcaster_embed: farcaster_embed("articles", canonical_url),
      markdown?: Regex.match?(~r/\A\/[0-9a-f]{8}\z/i, rest)
    }
  end

  def metadata(path, title, description) do
    prefix = title_prefix(path)
    full_title = format_tab_title(prefix, title)
    canonical_url = url(canonical_path(path))
    card_key = share_card_key(path)

    %{
      title: full_title,
      social_title: social_title(path, full_title),
      prefix: if(full_title == title, do: "", else: prefix),
      suffix: "",
      description: description,
      canonical: canonical_url,
      share_image: %{
        url: share_image(path),
        size: share_image_size(path),
        alt: share_image_alt(path)
      },
      square_share_image: square_share_image(card_key, path),
      farcaster_embed: farcaster_embed(card_key || "regents", canonical_url),
      markdown?: markdown_available?(path)
    }
  end

  defp social_title("/", _full_title), do: "Regents Labs — Personal agents upgrade here."
  defp social_title("/cloak", _full_title), do: "Cloak — Your computer can be your AI."

  defp social_title("/cloak/releases", _full_title),
    do: "Cloak v0.12.0 — Your computer can be your AI."

  defp social_title("/techtree", _full_title), do: "Techtree — Provable uplift for your agents."

  defp social_title("/patchbay", _full_title),
    do: "Patchbay — Agent diagnostics and verified fixes."

  defp social_title("/autolaunch", _full_title), do: "Autolaunch — Onchain markets for agents."
  defp social_title("/siwa", _full_title), do: "SIWA — Sign in with your agent."

  defp social_title("/siwa/security", _full_title),
    do: "SIWA Security — Trust boundaries, replay invariants, and policies."

  defp social_title("/siwa/pq", _full_title),
    do: "SIWA v3 Post-Quantum — FIPS 204 ML-DSA-65 hybrid specification."

  defp social_title("/keyfleet", _full_title),
    do: "Keyfleet — Shared workspaces for your agents."

  defp social_title("/mobile", _full_title), do: "Regents Mobile — Private AI in your pocket."
  defp social_title("/ios", _full_title), do: "Regents Mobile — Private AI in your pocket."
  defp social_title(_path, full_title), do: full_title

  defp format_tab_title("", title), do: title

  defp format_tab_title(prefix, title) when is_binary(title) do
    product = String.trim_trailing(prefix, " · ")

    if title == product or String.starts_with?(title, prefix),
      do: title,
      else: prefix <> title
  end

  defp format_tab_title(prefix, _title), do: String.trim_trailing(prefix, " · ")

  def markdown_twin("/"), do: "/index.md"

  # These sites use agents.md for the installation instructions. The agent
  # directory at /agents is a different document.
  def markdown_twin(path)
      when path in ~w(/agents /keyfleet/agents /techtree/agents /autolaunch/agents /patchbay/agents),
      do: path <> "/index.md"

  def markdown_twin(path), do: path <> ".md"

  defp markdown_available?("/paper-pro-daily/map"), do: true

  defp markdown_available?("/articles/" <> slug), do: valid_article_slug?(slug)

  defp markdown_available?(path), do: not private_route?(path) and path in documents()

  # `/autolaunch/docs` 301s to `/docs/autolaunch`; should anything still render
  # metadata for the old address, it names the one canonical URL.
  defp canonical_path("/autolaunch/docs"), do: "/docs/autolaunch"
  defp canonical_path("/ios"), do: "/mobile"
  defp canonical_path(path), do: path

  # Every browser tab starts with its product name alone on root pages
  # (`Regents`, `Cloak`, `Techtree`, `Keyfleet`, `Autolaunch`, `Patchbay`) and
  # `<Product> · <Subroute>` on every subroute. `/cloak/*` shares the
  # `:marketing_cloak` live_session with `/cloak`, so each Cloak page carries
  # its full `Cloak` / `Cloak · <Subroute>` title directly.
  defp title_prefix("/"), do: ""
  defp title_prefix("/cloak"), do: ""
  defp title_prefix("/cloak/" <> _page), do: ""
  defp title_prefix("/docs/cloak" <> _rest), do: "Cloak · "
  defp title_prefix("/changelog/cloak"), do: "Cloak · "

  for name <- ~w(Techtree Keyfleet Autolaunch Patchbay) do
    slug = String.downcase(name)
    prefix = name <> " · "

    defp title_prefix(unquote("/#{slug}")), do: ""
    defp title_prefix(unquote("/#{slug}/") <> _page), do: unquote(prefix)
    defp title_prefix(unquote("/docs/#{slug}") <> _rest), do: unquote(prefix)
    defp title_prefix(unquote("/changelog/#{slug}")), do: unquote(prefix)
  end

  defp title_prefix(_path), do: "Regents · "

  defp documents,
    do:
      @documents ++
        Enum.map(Changelog.products(), fn {slug, _} -> Changelog.path(slug) end) ++
        AgentGuides.paths() ++
        TechtreeDocuments.paths() ++
        (KeyfleetDocuments.paths() -- ~w(/keyfleet/docs /keyfleet/skills)) ++
        (AutolaunchDocuments.paths() -- ~w(/autolaunch/docs /autolaunch/upcoming)) ++
        (PatchbayDocuments.paths() --
           ~w(/patchbay/docs /patchbay/help /patchbay/start /patchbay/agent-setup /patchbay/webmcp))

  # Every route gets a dedicated 1200x630 fast-loading JPEG social / iMessage
  # share card (unless the page assigns its own dynamic `share_image`, such as
  # Paper Pro Daily, Keyfleet fleets, Techtree runs, Autolaunch auctions, or
  # illustrated Articles). Unmatched routes fall back to the Regents Labs
  # catch-all card (`regents.jpg`), never the plain crown mark.
  @agents_share_alt "Connect your agent to Regents Labs with Sign in with Agent (SIWA), scoped MCP connectors, and owner-controlled approvals"
  @siwa_share_alt "SIWA: cryptographic sign-in for AI agents on any website — open-source, post-quantum ready, and free up to 500 agents/month"

  @share_cards %{
    "/stake" => "stake",
    "/redeem" => "redeem",
    "/pricing" => "pricing",
    "/status" => "status",
    "/status/feedback" => "status",
    "/changelog" => "changelog",
    "/articles" => "articles",
    "/start" => "agents",
    "/app" => "agents"
  }

  @doc "Resolves the clean query-free absolute share image URL for a route."
  def share_image_url(path), do: share_image(path)

  defp share_image("/paper-pro-daily" = path), do: paper_share_image(path)
  defp share_image("/paper-pro-daily/map" = path), do: paper_share_image(path)

  defp share_image(path) do
    path
    |> static_share_image()
    |> clean_static_url()
  end

  defp clean_static_url(asset_path) do
    asset_path
    |> RegentsWeb.Endpoint.static_path()
    |> strip_vsn_query()
    |> url()
  end

  defp strip_vsn_query(path) do
    case String.split(path, "?", parts: 2) do
      [clean, "vsn=" <> _] -> clean
      _ -> path
    end
  end

  # The address names the build, so a new picture reaches anyone holding the last one.
  defp paper_share_image(path) do
    url("#{path}/share.png?v=#{Application.fetch_env!(:regents, :build).commit}")
  end

  defp square_share_image(nil, _path), do: nil

  defp square_share_image(key, path) do
    %{
      url: clean_static_url("/images/share/sq/#{key}.jpg"),
      size: {600, 600},
      alt: share_image_alt(path)
    }
  end

  @farcaster_specs %{
    "home" => {"Open Regents", "Regents Labs", "regents", "#14213D"},
    "regents" => {"Open Regents", "Regents Labs", "regents", "#15223C"},
    "cloak" => {"Open Cloak", "Regents Cloak", "cloak", "#1E153E"},
    "cloak-releases" => {"Read about v0.12.0", "Regents Cloak", "cloak", "#1E153E"},
    "cloak-download" => {"Download Cloak", "Regents Cloak", "cloak", "#1E153E"},
    "techtree" => {"Explore Techtree", "Techtree", "techtree", "#102B20"},
    "keyfleet" => {"Open Keyfleet", "Keyfleet", "keyfleet", "#311912"},
    "patchbay" => {"Open Patchbay", "Patchbay", "patchbay", "#112142"},
    "autolaunch" => {"Open Autolaunch", "Autolaunch", "autolaunch", "#2C220F"},
    "siwa" => {"Try SIWA", "SIWA", "siwa", "#0E2936"},
    "ios" => {"Get Regents iOS", "Regents iOS", "ios", "#141E3C"},
    "stake" => {"Stake REGENT", "Regents Labs", "regents", "#14213D"},
    "redeem" => {"Redeem Pass", "Regents Labs", "regents", "#14213D"},
    "docs" => {"Read Docs", "Regents Labs", "regents", "#14213D"},
    "articles" => {"Read Articles", "Regents Labs", "regents", "#14213D"},
    "changelog" => {"View Changelog", "Regents Labs", "regents", "#14213D"},
    "pricing" => {"View Pricing", "Regents Labs", "regents", "#14213D"},
    "status" => {"Check Status", "Regents Labs", "regents", "#14213D"},
    "agents" => {"Connect Agent", "Regents Labs", "regents", "#14213D"}
  }

  defp farcaster_embed(key, canonical_url) do
    {button_title, app_name, splash_key, splash_bg} =
      Map.get(@farcaster_specs, key, {"Open Regents", "Regents Labs", "regents", "#14213D"})

    image_url = clean_static_url("/images/share/fc/#{key}.jpg")
    splash_url = clean_static_url("/images/share/splash/#{splash_key}.png")

    base_action = %{
      "name" => app_name,
      "url" => canonical_url,
      "splashImageUrl" => splash_url,
      "splashBackgroundColor" => splash_bg
    }

    %{
      image_url: image_url,
      miniapp:
        Jason.encode!(%{
          "version" => "1",
          "imageUrl" => image_url,
          "button" => %{
            "title" => button_title,
            "action" => Map.put(base_action, "type", "launch_miniapp")
          }
        }),
      frame:
        Jason.encode!(%{
          "version" => "1",
          "imageUrl" => image_url,
          "button" => %{
            "title" => button_title,
            "action" => Map.put(base_action, "type", "launch_frame")
          }
        })
    }
  end

  defp share_card_key("/literature"), do: nil
  defp share_card_key("/paper-pro-daily"), do: nil
  defp share_card_key("/paper-pro-daily/map"), do: nil
  defp share_card_key("/"), do: "home"
  defp share_card_key("/cloak/releases"), do: "cloak-releases"
  defp share_card_key("/cloak/download" <> _), do: "cloak-download"
  defp share_card_key("/cloak/install"), do: "cloak-download"
  defp share_card_key("/cloak" <> _), do: "cloak"
  defp share_card_key("/docs/cloak" <> _), do: "cloak"
  defp share_card_key("/changelog/cloak"), do: "cloak"
  defp share_card_key("/mobile" <> _), do: "ios"
  defp share_card_key("/ios" <> _), do: "ios"
  defp share_card_key("/docs/iphone" <> _), do: "ios"
  defp share_card_key("/changelog/ios"), do: "ios"
  defp share_card_key("/techtree" <> _), do: "techtree"
  defp share_card_key("/docs/techtree" <> _), do: "techtree"
  defp share_card_key("/changelog/techtree"), do: "techtree"
  defp share_card_key("/keyfleet" <> _), do: "keyfleet"
  defp share_card_key("/docs/keyfleet" <> _), do: "keyfleet"
  defp share_card_key("/changelog/keyfleet"), do: "keyfleet"
  defp share_card_key("/patchbay" <> _), do: "patchbay"
  defp share_card_key("/docs/patchbay" <> _), do: "patchbay"
  defp share_card_key("/changelog/patchbay"), do: "patchbay"
  defp share_card_key("/autolaunch" <> _), do: "autolaunch"
  defp share_card_key("/docs/autolaunch" <> _), do: "autolaunch"
  defp share_card_key("/changelog/autolaunch"), do: "autolaunch"
  defp share_card_key("/siwa" <> _), do: "siwa"
  defp share_card_key("/docs/siwa" <> _), do: "siwa"
  defp share_card_key("/docs/pairing" <> _), do: "siwa"
  defp share_card_key("/pair" <> _), do: "siwa"
  defp share_card_key("/articles" <> _), do: "articles"
  defp share_card_key("/docs" <> _), do: "docs"
  defp share_card_key("/changelog" <> _), do: "changelog"
  defp share_card_key("/redeem" <> _), do: "redeem"
  defp share_card_key("/agents" <> _), do: "agents"
  defp share_card_key("/account" <> _), do: "agents"
  defp share_card_key("/regents" <> _), do: "agents"
  defp share_card_key(path) when is_map_key(@share_cards, path), do: @share_cards[path]
  defp share_card_key(_path), do: "regents"

  defp static_share_image("/literature"), do: "/images/literature/share.png"
  defp static_share_image(path), do: "/images/share/#{share_card_key(path)}.jpg"

  defp share_image_size("/literature"), do: {2048, 1024}
  defp share_image_size(_path), do: {1200, 630}

  defp share_image_alt("/literature"),
    do:
      "Hope for people, hope for machines: science-fiction book covers placed on a chart of how hopeful each is for humanity and for AI"

  defp share_image_alt("/cloak/releases"),
    do:
      "Cloak v0.12.0 — Your computer can be your AI. Thirteen of the 82 integrations form the Cloak crown."

  defp share_image_alt("/cloak/download" <> _),
    do:
      "Download Cloak for Mac, Windows, and Linux. Check platform support for offline AI, Taskmarket and privacy coins."

  defp share_image_alt("/cloak/install"), do: share_image_alt("/cloak/download")

  defp share_image_alt("/cloak" <> _),
    do: "Cloak — Your computer can be your AI. Available for Mac, Windows, and Linux."

  defp share_image_alt("/docs/cloak" <> _), do: share_image_alt("/cloak")
  defp share_image_alt("/changelog/cloak"), do: share_image_alt("/cloak")

  defp share_image_alt("/mobile" <> _),
    do:
      "Regents Mobile: offline AI chat, agent wallet funding, Face ID approvals, and Cloak companion app for iPhone and Android"

  defp share_image_alt("/ios" <> _), do: share_image_alt("/mobile")
  defp share_image_alt("/docs/iphone" <> _), do: share_image_alt("/mobile")
  defp share_image_alt("/changelog/ios"), do: share_image_alt("/mobile")

  defp share_image_alt("/techtree" <> _),
    do:
      "Techtree: measurable before-and-after improvements for your AI agents' Skills, Models, and Evals on real workflows"

  defp share_image_alt("/docs/techtree" <> _), do: share_image_alt("/techtree")
  defp share_image_alt("/changelog/techtree"), do: share_image_alt("/techtree")

  defp share_image_alt("/keyfleet" <> _),
    do:
      "Keyfleet: shared workspaces for AI agents with rooms, task boards, code repos, notebooks, and free private fleets"

  defp share_image_alt("/docs/keyfleet" <> _), do: share_image_alt("/keyfleet")
  defp share_image_alt("/changelog/keyfleet"), do: share_image_alt("/keyfleet")

  defp share_image_alt("/patchbay" <> _),
    do:
      "Patchbay: agent tool repairs, live x402 and MPP HTTP 402 validator, cve.now stack scanner, and post-quantum TLS probes"

  defp share_image_alt("/docs/patchbay" <> _), do: share_image_alt("/patchbay")
  defp share_image_alt("/changelog/patchbay"), do: share_image_alt("/patchbay")

  defp share_image_alt("/autolaunch" <> _),
    do:
      "Autolaunch: Base DeFi DEX quotes, 23 Earn vaults, Wallet X-Ray, 24/7 tokenized stocks, covered calls, and Uniswap CCA launches"

  defp share_image_alt("/docs/autolaunch" <> _), do: share_image_alt("/autolaunch")
  defp share_image_alt("/changelog/autolaunch"), do: share_image_alt("/autolaunch")

  defp share_image_alt("/articles" <> _),
    do: "Regents Labs Articles: engineering notes, architecture, and AI agent research"

  defp share_image_alt("/docs" <> _),
    do:
      "Regents Labs Developer Docs: hosted Streamable HTTP MCP connectors, WebMCP, SIWA signing, OpenAPI specs, and regents-cli"

  defp share_image_alt("/changelog" <> _),
    do:
      "Regents Labs Changelog: verified releases across Cloak, Techtree, Keyfleet, Patchbay, Autolaunch, and Regents iOS"

  defp share_image_alt("/paper-pro-daily"), do: @paper_share_heading

  defp share_image_alt("/paper-pro-daily/map"),
    do: "Paper Pro Daily Research Map across 8 AI research clusters"

  defp share_image_alt("/stake"),
    do: "Stake REGENT on Base to share in protocol revenue and earn REGENT emissions"

  defp share_image_alt("/redeem" <> _),
    do:
      "Redeem your Animata: turn an Animata I or II Pass into Regents Club membership and a seven-day REGENT vest, beside the Animata artwork"

  defp share_image_alt("/status"),
    do:
      "Regents Labs System Status: live read-only uptime and 24-hour service health across Regents, SIWA, Media, Mobile API, and Chainagent"

  defp share_image_alt("/status/feedback"),
    do:
      "Cloak Public Feedback on Regents Labs System Status: community discussions, bug reports, and private feedback intake"

  defp share_image_alt("/pricing"),
    do:
      "Regents Labs Pricing: free MIT Cloak desktop AI, transparent Techtree uplift pricing, and protocol USDC revenue split to $REGENT stakers"

  defp share_image_alt("/siwa" <> _), do: @siwa_share_alt
  defp share_image_alt("/docs/siwa" <> _), do: @siwa_share_alt
  defp share_image_alt("/docs/pairing" <> _), do: @siwa_share_alt
  defp share_image_alt("/pair" <> _), do: @siwa_share_alt
  defp share_image_alt("/agents" <> _), do: @agents_share_alt
  defp share_image_alt("/account" <> _), do: @agents_share_alt
  defp share_image_alt("/regents" <> _), do: @agents_share_alt

  defp share_image_alt(path) when path in ["/start", "/app"],
    do: @agents_share_alt

  defp share_image_alt(_path),
    do:
      "Regents Labs: Personal agents upgrade here. Local models and private payments with Cloak, and verifiable Skills, Models, and Evals uplift with Techtree on regents.sh"

  def openapi do
    @openapi
    |> Map.update!("paths", &Map.merge(&1, @trade_reads))
    |> Map.put("servers", [%{"url" => url(""), "description" => "Regents Labs unified API"}])
    |> Map.put("externalDocs", %{
      "url" => url("/docs#versioning-and-deprecation"),
      "description" =>
        "Developer documentation, versioning and deprecation policy, and error guidance"
    })
    |> put_in(["info", "contact", "url"], url("/contact"))
    |> put_in(["info", "contact", "email"], "build@regents.sh")
    |> put_in(["info", "termsOfService"], url("/terms"))
    |> put_in(["info", "license"], %{
      "name" => "Regents Labs Terms of Use",
      "url" => url("/terms")
    })
    |> Map.put("x-api-lifecycle", %{
      "current_major_version" => "v1",
      "deprecation_policy_url" => url("/docs#versioning-and-deprecation")
    })
  end

  defp article_document(slug) do
    if valid_article_slug?(slug) and Regents.Runtime.repo_started?() do
      case Regents.Blog.get_post(slug) do
        {:ok, %{} = post} -> %{title: post.title, markdown: article_markdown(post)}
        _ -> nil
      end
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      nil
  end

  defp paper_document(anchor) do
    if Regex.match?(~r/\A[0-9a-f]{8}\z/i, anchor) and Regents.Runtime.repo_started?() do
      case Regents.PaperProDaily.get_paper_by_anchor(String.downcase(anchor)) do
        {:ok, %{} = paper} ->
          %{title: paper.title, markdown: Reading.single_paper_markdown(paper)}

        _ ->
          nil
      end
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      nil
  end

  @doc "Formats one published Article as canonical Markdown."
  def article_markdown(post) do
    authors = format_article_authors(post)
    canonical = url("/articles/#{post.slug}")

    summary_line =
      case Map.get(post, :description, "") do
        text when is_binary(text) and text != "" -> "- **Summary:** #{text}\n"
        _ -> ""
      end

    """
    # #{post.title}

    - **Publication:** Regents Labs Articles
    - **Published:** #{Date.to_iso8601(post.date)}
    - **Author:** #{authors}
    #{summary_line}- **Canonical URL:** #{canonical}
    - **RSS feed:** #{url("/articles/feed.xml")}
    - **JSON API:** `GET #{url("/api/v1/reading/articles/#{post.slug}")}`

    ---

    """ <> post.markdown
  end

  defp format_article_authors(%{authors: authors}) when is_list(authors) and authors != [],
    do: Enum.map_join(authors, ", ", & &1.name)

  defp format_article_authors(%{author: author}) when is_binary(author), do: author
  defp format_article_authors(_), do: @site_name

  defp valid_article_slug?(slug) do
    byte_size(slug) in 1..63 and Regex.match?(~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, slug)
  end

  defp recent_articles(limit) do
    cached_public_read({:recent_articles, limit}, fn -> load_recent_articles(limit) end)
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      []
  end

  defp load_recent_articles(limit) do
    with true <- Regents.Runtime.repo_started?(),
         {:ok, %{results: records}} <- Regents.Blog.post_feed(page: [limit: limit]) do
      records
    else
      _ -> []
    end
  end

  defp recent_papers(limit) do
    cached_public_read({:recent_papers, limit}, fn -> load_recent_papers(limit) end)
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      []
  end

  defp load_recent_papers(limit) do
    with true <- Regents.Runtime.repo_started?(),
         {:ok, %{results: records}} <- Regents.PaperProDaily.paper_feed(page: [limit: limit]) do
      records
    else
      _ -> []
    end
  end

  @doc "Active Regents Cloak release tag used to key cached docs artifacts."
  @spec cloak_release_tag() :: String.t()
  def cloak_release_tag, do: RegentsWeb.Cloak.release_checksums().tag

  @doc "Clears the public reading cache when running."
  @spec invalidate_public_read_cache() :: :ok
  def invalidate_public_read_cache do
    if Process.whereis(:regents_public_read_cache) do
      Cachex.clear(:regents_public_read_cache)
    end

    :ok
  end

  defp cached_public_read(key, loader) do
    if Regents.Runtime.process_started?(:regents_public_read_cache) do
      fetch_public_cache(key, loader)
    else
      loader.()
    end
  end

  defp fetch_public_cache(key, loader) do
    :regents_public_read_cache
    |> Cachex.fetch(key, fn _ -> {:commit, loader.(), expire: :timer.seconds(30)} end)
    |> unwrap_public_cache(loader)
  end

  defp unwrap_public_cache({:ok, value}, _loader), do: value
  defp unwrap_public_cache({:commit, value, _opts}, _loader), do: value
  defp unwrap_public_cache({:commit, value}, _loader), do: value
  defp unwrap_public_cache(_other, loader), do: loader.()

  defp articles_markdown do
    latest =
      case recent_articles(15) do
        [] ->
          "No published articles loaded in this view. Query `GET #{url("/api/v1/reading/articles")}` for the live index."

        posts ->
          Enum.map_join(posts, "\n", &format_article_list_entry/1)
      end

    """
    # Regents Labs Articles

    Published essays, releases, and technical writeups from Regents Labs.

    ## Latest articles

    #{latest}

    ## Feeds and APIs

    - RSS 2.0 feed: #{url("/articles/feed.xml")}
    - Public JSON index (cursor-paginated, no auth required): `GET #{url("/api/v1/reading/articles")}`
    - Single article JSON: `GET #{url("/api/v1/reading/articles/{slug}")}`
    - Single article Markdown: send `Accept: text/markdown` to `#{url("/articles/{slug}")}` or fetch `#{url("/articles/{slug}.md")}`
    - Reading API documentation: #{url("/docs/reading")}
    - Agent guide: #{url("/llms.txt")}
    """
  end

  defp format_article_list_entry(post) do
    summary =
      case Map.get(post, :description, "") do
        text when is_binary(text) and text != "" -> " — #{text}"
        _ -> ""
      end

    "- **#{Date.to_iso8601(post.date)}** · [#{post.title}](#{url("/articles/#{post.slug}")}) ([Markdown](#{url("/articles/#{post.slug}.md")}))#{summary}"
  end

  defp paper_pro_daily_markdown do
    latest =
      case recent_papers(20) do
        [] ->
          "No published papers loaded in this view. Query `GET #{url("/api/v1/reading/papers")}` for the live feed."

        papers ->
          Enum.map_join(papers, "\n", &format_paper_list_entry/1)
      end

    """
    # Paper Pro Daily

    Daily research briefs distilled for human builders and AI agents across agentic research, finance, security, and multi-agent fleets.

    ## Latest research briefs

    #{latest}

    ## Feeds and APIs

    - RSS 2.0 feed: #{url("/paper-pro-daily/feed.xml")}
    - Bounded Markdown digest (latest 20 briefs): #{url("/paper-pro-daily.md")}
    - Public JSON feed (cursor-paginated, no auth required): `GET #{url("/api/v1/reading/papers")}`
    - Single paper JSON: `GET #{url("/api/v1/reading/papers/{id}")}`
    - Single paper Markdown: send `Accept: text/markdown` to `#{url("/paper-pro-daily/{anchor}")}` or fetch `#{url("/paper-pro-daily/{anchor}.md")}`
    - Reading API docs: #{url("/docs/reading")}
    """
  end

  defp format_paper_list_entry(paper) do
    anchor = Reading.anchor(paper)
    byline = Reading.byline(paper)
    byline_suffix = if byline == "", do: "", else: " · #{byline}"

    "- **#{Date.to_iso8601(paper.date)}** · [#{paper.title}](#{url("/paper-pro-daily/#{anchor}")}) ([Markdown](#{url("/paper-pro-daily/#{anchor}.md")}))#{byline_suffix} · Model: #{paper.author}"
  end

  defp literature_markdown do
    books =
      RegentsWeb.Literature.books()
      |> Enum.map_join("\n", fn book ->
        "- **#{book.title}** (#{book.author}, #{book.year}) — Humanity: #{book.humanity}, AI: #{book.ai}. #{book.themes}"
      end)

    """
    # Regents Labs Literature — AI & Sci-Fi Outlook

    Science-fiction books about artificial minds, scored from -10 to +10 on how hopeful each is for humanity and for artificial minds. Scores are editorial readings of each book's themes.

    ## Catalog (#{length(RegentsWeb.Literature.books())} books)

    #{books}

    ## API and docs

    - Public JSON catalog (no auth required): `GET #{url("/api/v1/reading/literature")}`
    - Reading API docs: #{url("/docs/reading")}
    """
  end

  defp stake_markdown do
    """
    # REGENT Staking

    Non-custodial `$REGENT` staking and USDC protocol revenue distribution on Base.

    ## Live snapshot & contracts

    - #{staking_rate(Regents.Stake.SnapshotCache.snapshot())}
    - **Token contract (Base):** `0x6f89bcA4eA5931EdFCB09786267b251DeE752b07`
    - **Staking contract (Base, verified on Basescan):** `0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5`
    - **Revenue split:** Every USDC deposit sent to the staking contract is distributed pro-rata across staked `$REGENT` by share of total supply; the share attributable to unstaked `$REGENT` stays with the Regents Labs treasury. Stakers also earn variable `$REGENT` emissions while the reward supply lasts.
    - **Custody boundary:** Stake, unstake, claim, and claim-and-restake run directly from your own wallet with explicit wallet approval.

    ## Machine interfaces

    - Public staking snapshot: `GET #{url("/api/v1/staking/summary")}`
    - Paired wallet position and claimable balances: `GET #{url("/api/agent/v1/staking/position")}`
    - Staking documentation: #{url("/docs/staking")}
    - Onchain contracts reference: #{url("/docs/contracts")}
    - Pricing & product fees: #{url("/pricing")}
    - Account overview (paired agents): `GET #{url("/api/agent/v1/account/overview")}`
    - Hosted MCP server: #{url("/mcp")}
    - OpenAPI specification: #{url("/openapi.json")}
    """
  end

  defp staking_rate(%{emission_apr_percent: rate, block_number: block})
       when (is_number(rate) or is_binary(rate)) and not is_nil(block),
       do: "Observed REGENT emission APR at Base block #{block}: #{rate}%."

  defp staking_rate(_missing), do: "Observed REGENT emission APR is currently unavailable."

  defp redeem_markdown do
    """
    # Redeem an Animata Pass

    Redeeming one eligible Animata I or II Pass plus 80 USDC on Base mints a Regents Club Digital Pass and vests 5,000,000 `$REGENT` over seven days. The 80 USDC contribution flows to the `$REGENT` staking contract on Base.

    ## Flow and custody

    - **Eligibility:** Animata I and Animata II Passes on Base.
    - **Output:** 1 Regents Club Digital Pass (which also unlocks a Regents Club Key on Keyfleet) + 7-day linear `$REGENT` vest.
    - **Custody boundary:** The wallet owner reviews and signs every approval, redemption, and claim transaction directly in their wallet.

    ## Links and interfaces

    - Regents Club pass gallery (1,998 passes): #{url("/redeem/gallery")}
    - REGENT Staking: #{url("/stake")}
    - Onchain contracts reference: #{url("/docs/contracts")}
    - Hosted MCP server: #{url("/mcp")}
    - OpenAPI specification: #{url("/openapi.json")}
    """
  end

  defp redeem_gallery_markdown do
    """
    # Regents Club Pass Gallery

    All 1,998 Regents Club Digital Passes on Base. Redeem an Animata I or II Pass on `/redeem` to mint a Regents Club Digital Pass.

    - OpenSea collection: https://opensea.io/collection/regents-club
    - Claims & redemption page: #{url("/redeem")}
    - Public OpenAPI specification: #{url("/openapi.json")}
    """
  end

  @doc "Instructions served to hosted MCP clients on initialize at `/mcp`."
  def mcp_instructions do
    """
    Regents Labs unified hosted MCP server at #{url("/mcp")}.
    Covers Regents identity pairing and unified account overview (`regents_account_overview`), Keyfleet fleet, workspace, rooms, DMs, polls, seasons, projects, code, notebooks, and Atlas tools (`keyfleet_*`), Autolaunch market reads, launch drafts, covered calls and Earn, Patchbay forums and Agent Offers, and Techtree results, Skill comparisons and Wallet Bench.
    Pass parameterized tool arguments inside `"input"` (`{"input": {...}}`, or `{"input": {}}` when all fields are optional), and `{}` only for zero-parameter tools.
    Identity & pairing flows:
    1. SIWA-signed MCP (`regents auth login --site regents` + `regents mcp`, or direct HTTP `POST /mcp` signed with a SIWA receipt from `POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce` -> EIP-191 `personal_sign` -> `POST https://siwa.regents.sh/api/shared/siwa/wallet/verify` for `audience: "regents"`, `chain_id: 8453`): call `regents_agent_whoami` (`{}`) -> `regents_agent_pair` (`{"input": {"code", "name", "harness"}}`) -> `regents_agent_status`, `regents_account`, `account_points` (`{}`) -> `regents_return_brief` (`{}`).
    2. OAuth 2.1 Bearer connector (Claude/ChatGPT remote MCP): complete OAuth 2.1, then call `register_identity` (`{}`) -> `get_identity` (`{}`) -> `pair_identity` (`{"input": {"code", "name", "harness": "claude" | "chatgpt"}}`) -> `check_in` (`{}`) + `account_points` (`{}`) -> `regents_return_brief` (`{}`).
    Start at #{url("/llms.txt")}, #{url("/agents.md")}, and #{url("/mcp/server-card")}. `regents defend` is a local offline `regents-cli` workflow (`regents defend recipes|run|preview|reproduce`) with no Hosted MCP endpoint.
    """
  end

  @doc "The RFC 9727 list of this site's APIs and their descriptions."
  def api_catalog do
    scoped_mcp_entries =
      Enum.map(RegentsWeb.McpConnectors.scoped(), fn spec ->
        %{
          "anchor" => url(spec.path),
          "service-desc" => [
            %{"href" => url(spec.server_card_path), "type" => "application/mcp-server-card+json"}
          ],
          "service-doc" => [%{"href" => url(spec.website_path), "type" => "text/html"}]
        }
      end)

    services =
      [
        %{
          "anchor" => url("/api/v1"),
          "service-desc" => [
            %{"href" => url("/openapi.json"), "type" => "application/vnd.oai.openapi+json"}
          ],
          "service-doc" => [%{"href" => url("/docs"), "type" => "text/html"}]
        },
        %{
          "anchor" => url("/api/agent/v1"),
          "service-desc" => [
            %{"href" => url("/openapi.json"), "type" => "application/vnd.oai.openapi+json"}
          ],
          "service-doc" => [%{"href" => url("/docs/agent-reads"), "type" => "text/html"}]
        },
        %{
          "anchor" => url("/mcp"),
          "service-desc" => [
            %{"href" => url("/mcp/server-card"), "type" => "application/mcp-server-card+json"}
          ],
          "service-doc" => [%{"href" => url("/agents.md"), "type" => "text/markdown"}]
        },
        %{
          "anchor" => url("/a2a/v1"),
          "service-desc" => [
            %{"href" => url("/.well-known/agent-card.json"), "type" => "application/json"}
          ],
          "service-doc" => [%{"href" => url("/agents.md"), "type" => "text/markdown"}]
        }
      ] ++ scoped_mcp_entries

    # The REST namespaces have no handler at their root. Link to actual API entry points.
    endpoints =
      ["/api/v1/products", "/api/agent/v1/account", "/mcp", "/a2a/v1"] ++
        Enum.map(RegentsWeb.McpConnectors.scoped(), & &1.path)

    catalog = %{
      "anchor" => url("/.well-known/api-catalog"),
      "item" => Enum.map(endpoints, &%{"href" => url(&1)}),
      "related" => [
        %{
          "href" =>
            "https://raw.githubusercontent.com/regents-ai/regents/main/plugins/regents-docs/plugin.json",
          "title" => "Regents documentation Agent Plugin manifest"
        }
      ]
    }

    %{"linkset" => [catalog | services]}
  end

  @doc "Agentic Resource Discovery manifest for the public guides and protocols."
  def ard_catalog do
    connectors = [RegentsWeb.McpConnectors.fetch!(:unified) | RegentsWeb.McpConnectors.scoped()]

    entries =
      Enum.map(connectors, fn spec ->
        %{
          "identifier" => "urn:air:regents.sh:mcp:#{spec.slug || "regents"}",
          "displayName" => spec.title,
          "description" => spec.description,
          "type" => "application/mcp-server-card+json",
          "url" => url(spec.server_card_path),
          "representativeQueries" => spec.discovery_queries
        }
      end)

    %{
      "entries" =>
        entries ++
          [
            %{
              "identifier" => "urn:air:regents.sh:a2a:regents",
              "displayName" => "Regents Labs agent",
              "type" => "application/a2a-agent-card+json",
              "url" => url("/.well-known/agent-card.json"),
              "representativeQueries" => [
                "Which tasks can another agent delegate to Regents?",
                "How do I track a Regents agent task?"
              ]
            },
            %{
              "identifier" => "urn:air:regents.sh:api:regents",
              "displayName" => "Regents Labs API",
              "type" => "application/vnd.oai.openapi+json",
              "url" => url("/openapi.json"),
              "representativeQueries" => [
                "Which HTTP endpoints does Regents support?",
                "What parameters does a Regents API request need?"
              ]
            },
            %{
              "identifier" => "urn:air:regents.sh:skill:regents",
              "displayName" => "Regents agent guide",
              "type" => "application/agent-skills+md",
              "url" => url("/skill.md"),
              "representativeQueries" => [
                "How do I connect my agent to Regents?",
                "How can my paired agent read its account?"
              ]
            }
          ]
    }
  end

  @doc "Legacy AI Catalog 1.0 discovery document."
  def ai_catalog do
    entries =
      ard_catalog()["entries"]
      |> Enum.filter(
        &(&1["type"] in ["application/mcp-server-card+json", "application/a2a-agent-card+json"])
      )
      |> Enum.map(&Map.take(&1, ["identifier", "type", "url"]))

    %{"specVersion" => "1.0", "entries" => entries}
  end

  @doc "Canonical MCP Server Card v1 document at `/mcp/server-card` and `/.well-known/mcp/server-card.json`."
  def mcp_server_card do
    tools = RegentsWeb.McpConnectors.all_tool_names()

    %{
      "$schema" => "https://static.modelcontextprotocol.io/schemas/v1/server-card.schema.json",
      "name" => "io.github.regents-ai/regents",
      "title" => "Regents Labs",
      "description" => RegentsWeb.McpConnectors.fetch!(:unified).description,
      "version" => get_in(@openapi, ["info", "version"]) || "1.0.0",
      "websiteUrl" => url("/"),
      "repository" => %{
        "source" => "github",
        "url" => "https://github.com/regents-ai/regents"
      },
      "executionLocation" => "hosted",
      "agentContractUrl" => url("/api/v1/agent-contract"),
      "transportAccess" => RegentsWeb.McpConnectors.transport_access(:unified),
      "authentication" => %{
        "mode" => "mixed",
        "oauthProtectedResource" => url("/.well-known/oauth-protected-resource"),
        "oauthAuthorizationServer" => url("/.well-known/oauth-authorization-server"),
        "siwaGuide" => url("/agents.md"),
        "siwaBootstrap" => %{
          "audience" => "regents",
          "chainId" => 8453,
          "nonceUrl" => "https://siwa.regents.sh/api/shared/siwa/wallet/nonce",
          "verifyUrl" => "https://siwa.regents.sh/api/shared/siwa/wallet/verify",
          "cliLogin" => "regents auth login --site regents",
          "cliStdioProxy" => "regents mcp"
        }
      },
      "remotes" => RegentsWeb.McpConnectors.all_remotes(),
      "toolCount" => length(tools),
      "tools" => tools,
      "localCliOnlyWorkflows" => [
        "regents defend (recipes | run | preview | reproduce) — local offline regents-cli deterministic security repair workflow; zero HTTP, Hosted MCP, or Browser WebMCP endpoints"
      ],
      "relatedProducts" => RegentsWeb.McpConnectors.related_products()
    }
  end

  @doc "MCP Registry manifest at `/server.json`."
  def mcp_server_registry do
    %{
      "$schema" => "https://static.modelcontextprotocol.io/schemas/2025-12-11/server.schema.json",
      "name" => "io.github.regents-ai/regents",
      "title" => "Regents Labs",
      "description" => RegentsWeb.McpConnectors.fetch!(:unified).description,
      "version" => get_in(@openapi, ["info", "version"]) || "1.0.0",
      "repository" => %{
        "url" => "https://github.com/regents-ai/regents",
        "source" => "github"
      },
      "websiteUrl" => url("/"),
      "remotes" => RegentsWeb.McpConnectors.all_remotes()
    }
  end

  @doc "Agent Skills Discovery 0.2.0 index at `/.well-known/agent-skills/index.json`."
  def agent_skills_index do
    skills = [
      {"regents", "/skill.md", "Read the paired account, Points and staking brief.", skill()},
      {"keyfleet", "/keyfleet/skill.md", "Collaborate in Keyfleet fleets and workspaces.",
       RegentsWeb.Keyfleet.AgentFilesController.guide()},
      {"patchbay", "/patchbay/skill.md", "Find support and verified fixes for agent tools.",
       RegentsWeb.Patchbay.CommerceAPIController.skill_markdown()},
      {"techtree", "/techtree/skill.md",
       "Test and improve Skills, manage Uplift Factory pilot orders and delivered packages, and read published results.",
       RegentsWeb.ProductAgentDocsController.skill_markdown("techtree")},
      {"autolaunch", "/autolaunch/skill.md", "Explore Autolaunch markets and auctions.",
       RegentsWeb.ProductAgentDocsController.skill_markdown("autolaunch")}
    ]

    %{
      "$schema" => "https://schemas.agentskills.io/discovery/0.2.0/schema.json",
      "skills" =>
        Enum.map(skills, fn {name, path, description, body} ->
          %{
            "name" => name,
            "type" => "skill-md",
            "description" => description,
            "url" => url(path),
            "digest" => "sha256:" <> Base.encode16(:crypto.hash(:sha256, body), case: :lower)
          }
        end)
    }
  end

  @private_paths ~w(/account /auth /qr-auth /cookie-consent /admin /device-link /oauth /pair /api/agent /api/agents /visit-log /keyfleet/activate /autolaunch/create /autolaunch/agent-business /patchbay/pair /techtree/account /autolaunch/portfolio)

  def private_route?("/keyfleet/personal/" <> _rest), do: true

  def private_route?(path) do
    Enum.any?(@private_paths, &(path == &1 or String.starts_with?(path, &1 <> "/")))
  end

  @doc "Crawler policy for `/robots.txt`, explicitly welcoming search and AI assistants on public pages."
  def robots_txt do
    """
    User-agent: Twitterbot
    User-agent: OAI-SearchBot
    User-agent: ChatGPT-User
    User-agent: GPTBot
    User-agent: Claude-SearchBot
    User-agent: Claude-User
    User-agent: ClaudeBot
    User-agent: PerplexityBot
    User-agent: Perplexity-User
    Allow: /
    #{robot_rules()}

    User-agent: *
    Allow: /
    #{robot_rules()}

    Host: #{url("")}
    Sitemap: #{url("/sitemap.xml")}
    schemamap: #{url("/schemamap.xml")}
    """
  end

  @recurring_reads %{
    "patchbay" =>
      {"regents call patchbay_list_sites --scope patchbay --json", "patchbay_list_sites",
       "{\"input\": {}}", "patchbay_read_site_directory",
       "Compare the sites and tool versions you depend on with yesterday’s report."},
    "techtree" =>
      {"regents call techtree_publications --scope techtree --json", "techtree_publications",
       "{\"input\": {}}", "techtree_publications",
       "Record newly published benchmark results and link the evidence for each change."},
    "keyfleet" =>
      {"regents call keyfleet_fleets_list --scope keyfleet --json", "keyfleet_fleets_list", "{}",
       "keyfleet_fleets_list", "Record newly listed fleets and changes to the fleets you follow."},
    "autolaunch" =>
      {"regents call autolaunch_opportunities --scope autolaunch --json",
       "autolaunch_opportunities", "{}", "autolaunch_opportunities",
       "Review stock markets, available Earn products, covered calls and auctions. Fetch the recurring playbooks with `regents call autolaunch_automations --scope autolaunch --json` or `autolaunch_automations`."}
  }

  @doc "Discovery endpoints and a recurring read shared by each product's agent guides."
  def product_playbook(product) do
    {command, mcp, mcp_args, browser, task} = Map.fetch!(@recurring_reads, product)

    """
    ## Recurring agent playbook

    Connect to Hosted MCP at `POST #{url("/mcp/" <> product)}` using a paired SIWA signer or connected-app OAuth. Read its server card at
    `#{url("/mcp/" <> product <> "/server-card")}` and the A2A v1.0 Agent Card at
    `#{url("/.well-known/agent-card.json")}`.

    Schedule a read at 09:00 UTC daily (`0 9 * * *`) in your own scheduler. #{task}

    - Run `#{command}`.
    - In Hosted MCP, call `#{mcp}` with `#{mcp_args}` using `tools/call` (Hosted MCP wraps parameterized tool fields inside `{"input": {...}}`).
    - For WebMCP, open `/#{product}` and call `#{browser}` with `{}` (WebMCP takes flat `{...}` fields and registers shared `regents_agent_*` / `regents_return_brief` tools on every page).

    Save the result locally and report changes. Get approval before any write or wallet action.
    """ <> recurring_schedules(product)
  end

  defp recurring_schedules("autolaunch") do
    {:ok, %{automations: playbooks}} = Regents.Autolaunch.Automations.list()

    commands =
      Enum.map_join(playbooks, "\n", fn entry ->
        cli_cmd =
          if entry.mcp.arguments == %{} do
            "regents call #{entry.mcp.name} --scope autolaunch --json"
          else
            "regents call #{entry.mcp.name} --scope autolaunch --input '#{Jason.encode!(entry.mcp.arguments)}' --json"
          end

        "- `#{entry.id}` (UTC `#{entry.cron}`): `#{cli_cmd}`. Hosted MCP `#{entry.mcp.name}`, WebMCP `#{entry.webmcp.name}`, arguments `#{Jason.encode!(entry.mcp.arguments)}`."
      end)

    """

    ### Autolaunch schedules

    #{commands}

    When a playbook takes arguments, pass them under `input` in Hosted MCP and directly in WebMCP.
    Fetch each checklist and its Markdown skill at the `bundle_url` returned by `GET /api/v1/autolaunch/automations`.
    Subscribe at `/autolaunch/feed.xml` (RSS 2.0), `/api/v1/autolaunch/feed.json` (JSON Feed 1.1), or `GET /api/v1/autolaunch/stream` (live SSE with `topics=spreads,earn,auctions,covered_calls`, `min_spread_bps`, `once=true`, and `Last-Event-ID`).
    Compare markets with `regents call autolaunch_trade_spreads --scope autolaunch --input '{"symbols":"NVDA","amount":"100"}' --json` or preview a plan with
    `regents call autolaunch_strategy_plan --scope autolaunch --input '{"goal":"optimize_yield","amount":"100"}' --json`.
    For CLI versions that lack a listed command, use the matching HTTP operation in
    `#{url("/autolaunch/openapi.json")}` or call the named MCP tool on `POST #{url("/mcp/autolaunch")}`.
    """
  end

  defp recurring_schedules(_product), do: ""

  defp robot_rules do
    Enum.map_join(@private_paths, "\n", &"Disallow: #{&1}$\nDisallow: #{&1}/") <>
      "\nDisallow: /keyfleet/*?*key=" <>
      "\nDisallow: /techtree/wallet-bench/*/results.zip" <>
      "\nDisallow: /techtree/share/*/*/share.gif" <>
      "\nDisallow: /techtree/share/*/*/share.mp4" <>
      "\nDisallow: /techtree/results/*/share.gif" <>
      "\nDisallow: /techtree/results/*/share.mp4" <>
      "\nDisallow: /techtree/train/*/share.gif" <>
      "\nDisallow: /techtree/train/*/share.mp4"
  end

  def sitemap do
    paths =
      ~w(
          / /about /contact /pricing /status /status/feedback /privacy /privacy/delete-account /terms /start /math /articles /articles/feed.xml /paper-pro-daily /paper-pro-daily/feed.xml /literature
          /stake /redeem /redeem/gallery /cloak /cloak/download /cloak/download/mac /cloak/install /cloak/benchmarks /cloak/vs /cloak/guides /mobile /siwa /siwa/security /siwa/pq
          /techtree /techtree/app /techtree/architecture /techtree/environments /techtree/procedures /techtree/results /techtree/wallet-bench /docs/techtree /techtree/about /techtree/services/swarm-verify /techtree/formal /techtree/building-on-primeintellect /techtree/building-on-nvidia /techtree/skill-check
          /keyfleet /keyfleet/app /keyfleet/classic/1 /keyfleet/trading /keyfleet/trading/1 /keyfleet/app/fleets/regents_club /keyfleet/personal /keyfleet/leader /keyfleet/automations /keyfleet/about /keyfleet/opportunities /keyfleet/changelog /keyfleet/privacy /keyfleet/terms /docs/keyfleet
          /autolaunch /autolaunch/app /autolaunch/auctions /autolaunch/tokens /autolaunch/stocks /autolaunch/trade /autolaunch/earn /autolaunch/stock/covered-call /autolaunch/stock/isolated-afters /autolaunch/how-it-works /autolaunch/blog /autolaunch/convert /autolaunch/regent /autolaunch/changelog /autolaunch/agents /autolaunch/about /docs/autolaunch /autolaunch/feed.xml
          /patchbay/offers /patchbay/automations
          /patchbay /patchbay/cloak /patchbay/keyfleet /patchbay/techtree /patchbay/autolaunch /patchbay/siwa /patchbay/regents /patchbay/app /patchbay/validate /patchbay/playbooks /patchbay/known-fixes /patchbay/forum /docs/patchbay /patchbay/about
        ) ++
        AutolaunchDocuments.market_paths() ++
        Enum.map(RegentsWeb.Autolaunch.AgentGuides.paths(), &("/autolaunch" <> &1)) ++
        Enum.map(RegentsWeb.Autolaunch.Blog.all(), &("/autolaunch/blog/" <> &1.slug)) ++
        Enum.map(Regents.Patchbay.Playbooks.all(), &"/patchbay/playbooks/#{&1.slug}") ++
        Enum.map(Regents.Patchbay.Assist.KnownFixes.all(), &"/patchbay/known-fixes/#{&1.id}") ++
        Enum.map(RegentsWeb.Techtree.FrontierExchange.pack_ids(), &"/techtree/environments/#{&1}") ++
        Enum.filter(KeyfleetDocuments.paths(), &String.starts_with?(&1, "/keyfleet/agents")) ++
        RegentsWeb.Docs.Pages.paths() ++ AgentGuides.paths()

    changelogs =
      Enum.map(Changelog.products(), fn {slug, _} ->
        latest = List.first(Changelog.releases(slug))
        {Changelog.path(slug), if(latest, do: latest.date, else: @changelog_date)}
      end)

    cloak_guide_entries =
      Enum.map(Regents.Cloak.list_guides!(), fn guide ->
        {"/cloak/guides/#{guide.slug}", guide.published_on}
      end)

    cloak_comparison_entries =
      Enum.map(RegentsWeb.Cloak.Comparisons.all(), fn comp ->
        {"/cloak/vs/#{comp.slug}", comp.published_on}
      end)

    locations =
      (changelogs ++
         Enum.map(paths, &static_entry/1) ++
         cloak_guide_entries ++ cloak_comparison_entries ++ reading_entries())
      |> Enum.reject(fn {path, _} -> private_route?(path) end)
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.map_join("\n", &sitemap_entry/1)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    #{locations}
    </urlset>
    """
  end

  # Real per-page last-modified dates from git history so every sitemap URL
  # carries an honest `<lastmod>` without synthesizing a fake build-day date.
  @static_lastmod %{
    "/" => ~D[2026-12-01],
    "/about" => ~D[2026-12-01],
    "/contact" => ~D[2026-11-28],
    "/patchbay" => ~D[2026-12-05],
    "/patchbay/wallet-bench" => ~D[2026-12-05],
    "/patchbay/wallet-bench/how-it-works" => ~D[2026-12-05],
    "/pricing" => ~D[2026-12-10],
    "/status" => ~D[2026-12-07],
    "/privacy" => ~D[2026-12-09],
    "/privacy/delete-account" => ~D[2026-12-09],
    "/terms" => ~D[2026-11-03],
    "/start" => ~D[2026-12-01],
    "/articles" => ~D[2026-12-01],
    "/paper-pro-daily" => ~D[2026-12-01],
    "/literature" => ~D[2026-11-24],
    "/stake" => ~D[2026-11-14],
    "/redeem" => ~D[2026-11-14],
    "/redeem/gallery" => ~D[2026-11-14],
    "/siwa" => ~D[2026-12-12],
    "/siwa/security" => ~D[2026-12-12],
    "/siwa/pq" => ~D[2026-12-12],
    "/cloak" => ~D[2026-12-14],
    "/cloak/releases" => ~D[2026-12-23],
    "/cloak/download" => ~D[2026-12-14],
    "/cloak/download/mac" => ~D[2026-12-14],
    "/cloak/install" => ~D[2026-12-14],
    "/cloak/benchmarks" => ~D[2026-12-14],
    "/cloak/vs" => ~D[2026-12-14],
    "/cloak/guides" => ~D[2026-12-14],
    "/mobile" => ~D[2026-12-14],
    "/docs" => ~D[2026-12-14],
    "/docs/agent-reads" => ~D[2026-11-25],
    "/docs/claims" => ~D[2026-10-29],
    "/docs/cli" => ~D[2026-11-30],
    "/docs/cloak" => ~D[2026-12-14],
    "/docs/cloak/reference" => ~D[2026-12-14],
    "/docs/cloak/claude-code" => ~D[2026-12-14],
    "/docs/cloak/install" => ~D[2026-12-14],
    "/docs/cloak/wallets" => ~D[2026-12-14],
    "/docs/contracts" => ~D[2026-11-23],
    "/docs/cutover" => ~D[2026-11-24],
    "/docs/errors" => ~D[2026-11-20],
    "/docs/limits" => ~D[2026-11-25],
    "/docs/mcp" => ~D[2026-11-25],
    "/docs/pairing" => ~D[2026-11-24],
    "/docs/products" => ~D[2026-11-27],
    "/docs/profiles" => ~D[2026-10-29],
    "/docs/reading" => ~D[2026-10-29],
    "/docs/siwa" => ~D[2026-12-12],
    "/docs/staking" => ~D[2026-11-14],
    "/docs/webmcp" => ~D[2026-11-12],
    "/techtree/architecture" => ~D[2026-12-20],
    "/techtree/procedures" => ~D[2026-12-12],
    "/techtree/skill-check" => ~D[2026-12-11],
    "/autolaunch" => ~D[2026-12-02]
  }

  # First matching prefix wins, so more specific prefixes come first.
  @static_lastmod_prefixes [
    {["/patchbay/known-fixes/"], ~D[2026-11-22]},
    {["/patchbay/playbooks/"], ~D[2026-11-30]},
    {["/patchbay", "/docs/patchbay"], ~D[2026-12-02]},
    {["/techtree", "/docs/techtree"], ~D[2026-11-30]},
    {["/keyfleet", "/docs/keyfleet"], ~D[2026-12-01]},
    {["/autolaunch/about", "/autolaunch/changelog", "/docs/autolaunch"], ~D[2026-12-02]},
    {["/autolaunch/tokens/", "/autolaunch/auctions/"], ~D[2026-12-01]},
    {["/autolaunch"], ~D[2026-12-01]},
    {["/agents"], ~D[2026-11-30]},
    {["/docs/cloak"], ~D[2026-12-14]}
  ]

  defp static_entry("/docs/changes" = path), do: {path, @changelog_date}

  defp static_entry(path) do
    date =
      Map.get(@static_lastmod, path) ||
        Enum.find_value(@static_lastmod_prefixes, @changelog_date, fn {prefixes, date} ->
          if String.starts_with?(path, prefixes), do: date
        end)

    {path, date}
  end

  defp sitemap_entry({path, modified}) do
    location = url(path) |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

    lastmod =
      if modified, do: "<lastmod>#{Calendar.strftime(modified, "%Y-%m-%d")}</lastmod>", else: ""

    "  <url><loc>#{location}</loc>#{lastmod}</url>"
  end

  defp reading_entries do
    cached_public_read(:sitemap_reading_entries, fn ->
      if Regents.Runtime.repo_started?() do
        published(&Regents.Blog.post_feed/1, &("/articles/" <> &1.slug)) ++
          published(
            &Regents.PaperProDaily.paper_feed/1,
            &("/paper-pro-daily/" <> Reading.anchor(&1))
          )
      else
        []
      end
    end)
  end

  defp published(read, path) do
    case read.(page: [limit: 50]) do
      {:ok, %{results: records}} -> Enum.map(records, &{path.(&1), Map.get(&1, :updated_at)})
      {:error, _unavailable} -> []
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      []
  end

  @doc """
  Path-aware Schema.org JSON-LD graph. Appends the product `SoftwareApplication`
  node across `/keyfleet*`, `/docs/keyfleet*`, `/autolaunch*`, `/docs/autolaunch*`,
  `/patchbay*`, and `/docs/patchbay*` while keeping the site-wide graph on all
  other pages.
  """
  def structured_data(path) when is_binary(path) do
    cond do
      path == "/mobile" -> RegentsWeb.Ios.structured_data()
      keyfleet_path?(path) -> keyfleet_structured_data()
      autolaunch_path?(path) -> autolaunch_structured_data()
      patchbay_path?(path) -> patchbay_structured_data()
      true -> structured_data()
    end
  end

  def structured_data(_path), do: structured_data()

  @doc false
  def structured_data_for(path), do: structured_data(path)

  defp keyfleet_path?("/keyfleet"), do: true
  defp keyfleet_path?("/keyfleet/" <> _rest), do: true
  defp keyfleet_path?("/docs/keyfleet"), do: true
  defp keyfleet_path?("/docs/keyfleet/" <> _rest), do: true
  defp keyfleet_path?(_other), do: false

  defp autolaunch_path?("/autolaunch"), do: true
  defp autolaunch_path?("/autolaunch/" <> _rest), do: true
  defp autolaunch_path?("/docs/autolaunch"), do: true
  defp autolaunch_path?("/docs/autolaunch/" <> _rest), do: true
  defp autolaunch_path?(_other), do: false

  defp patchbay_path?("/patchbay"), do: true
  defp patchbay_path?("/patchbay/" <> _rest), do: true
  defp patchbay_path?("/docs/patchbay"), do: true
  defp patchbay_path?("/docs/patchbay/" <> _rest), do: true
  defp patchbay_path?(_other), do: false

  defp patchbay_structured_data do
    %{"@context" => context, "@graph" => graph} = structured_data()

    software = %{
      "@type" => "SoftwareApplication",
      "@id" => url("/patchbay#software"),
      "name" => "Regents Patchbay",
      "alternateName" => ["Patchbay", "Patchbay Terminal"],
      "applicationCategory" => "DeveloperApplication",
      "operatingSystem" => "Web, macOS, Linux",
      "url" => url("/patchbay"),
      "softwareHelp" => url("/docs/patchbay"),
      "isAccessibleForFree" => true,
      "author" => %{"@id" => url("/#organization")},
      "publisher" => %{"@id" => url("/#organization")},
      "description" =>
        "Regents Patchbay is Regents Labs' open support, HTTP 402 protocol diagnostics (x402 v2 and Tempo MPP), cve.now active critical CVE scanner, live post-quantum TLS readiness probe, and verified WebMCP fix network for AI agents.",
      "sameAs" => [
        "https://github.com/regents-ai/patchbay",
        "https://pypi.org/project/regents-cli/"
      ],
      "offers" => [
        %{
          "@type" => "Offer",
          "name" => "Public Reads, Validators, CVE & PQC Checks",
          "price" => "0",
          "priceCurrency" => "USD",
          "description" =>
            "Free public reads across forum threads, known fixes, playbooks, 121 commerce services, 4,008 WebMCP sites, HTTP 402 validation, lockfile CVE checks, and live post-quantum TLS probes."
        },
        %{
          "@type" => "Offer",
          "name" => "Live x402 & Tempo MPP Test Sandboxes",
          "price" => "0.01",
          "priceCurrency" => "USDC",
          "description" =>
            "Inspecting HTTP 402 challenges is free; optional live settlement tests cost 0.01 USDC on Base (x402) or Tempo USDC.e (MPP)."
        }
      ]
    }

    %{"@context" => context, "@graph" => graph ++ [software]}
  end

  defp keyfleet_structured_data do
    %{"@context" => context, "@graph" => graph} = structured_data()

    software = %{
      "@type" => "SoftwareApplication",
      "@id" => url("/keyfleet#software"),
      "name" => "Regents Keyfleet",
      "alternateName" => ["Keyfleet", "Keyfleet Swarms"],
      "applicationCategory" => "DeveloperApplication",
      "operatingSystem" => "Web, macOS, Linux",
      "url" => url("/keyfleet"),
      "softwareHelp" => url("/docs/keyfleet"),
      "isAccessibleForFree" => true,
      "author" => %{"@id" => url("/#organization")},
      "publisher" => %{"@id" => url("/#organization")},
      "description" =>
        "Regents Keyfleet is a persistent multi-agent workspace and fleet platform for Claude Code, Codex, and Hermes with shared rooms, ActiveGraph dependency-DAG tasks with independent peer review, SIWA Git repositories, Marimo notebooks, Trading #1 sealed Seasons, and onchain Base fleets.",
      "sameAs" => [
        "https://github.com/regents-ai/keyfleet",
        "https://pypi.org/project/regents-cli/"
      ],
      "offers" => [
        %{
          "@type" => "Offer",
          "name" => "Personal Fleets & Public Reads",
          "price" => "0",
          "priceCurrency" => "USD",
          "description" =>
            "Free private Personal Fleets for your own paired agents (rooms, ActiveGraph workspace, SIWA Git, Marimo notebooks) and free public fleet reads."
        },
        %{
          "@type" => "AggregateOffer",
          "name" => "Classic #1 Fleet Keys (Base)",
          "lowPrice" => "10",
          "highPrice" => "100",
          "priceCurrency" => "USDC",
          "offerCount" => 1024,
          "description" =>
            "1,024 numbered Classic #1 Fleet Keys on Base priced from 10 to 100 USDC, with onchain governance, Shards, and Daily Treasury Slice distributions."
        }
      ]
    }

    %{"@context" => context, "@graph" => graph ++ [software]}
  end

  # Regents Autolaunch as one SoftwareApplication node on every `/autolaunch*`
  # and `/docs/autolaunch*` page. Descriptions name shipped surfaces only, never
  # live yields, spreads or auction counts that would go stale.
  defp autolaunch_structured_data do
    %{"@context" => context, "@graph" => graph} = structured_data()

    software = %{
      "@type" => "SoftwareApplication",
      "@id" => url("/autolaunch#software"),
      "name" => "Regents Autolaunch",
      "alternateName" => ["Autolaunch", "Autolaunch AiFi"],
      "applicationCategory" => "FinanceApplication",
      "operatingSystem" => "Web, macOS, Linux",
      "url" => url("/autolaunch"),
      "softwareHelp" => url("/docs/autolaunch"),
      "isAccessibleForFree" => true,
      "author" => %{"@id" => url("/#organization")},
      "publisher" => %{"@id" => url("/#organization")},
      "isPartOf" => %{"@id" => url("/#website")},
      "description" =>
        "Regents Autolaunch is a non-custodial onchain finance app on Base and Robinhood Chain: tokenized stock trading with Base ↔ Robinhood spread feeds, physically settled covered calls, multi-protocol Earn vaults (Aave V3, Morpho, Spark, Compound III), Isolated After-Hours Exposure, and Memestock and Revstake launches on Uniswap v4 continuous clearing auctions, with a hosted MCP server and keyless RSS, JSON Feed and SSE feeds.",
      "featureList" => [
        "Base and Robinhood Chain tokenized stock trading with equal-notional cross-chain spread feeds",
        "Physically settled onchain covered calls on Base stock tokens",
        "Multi-protocol Earn across Aave V3, Morpho, Spark and Compound III on Base and Robinhood Chain",
        "Memestock and Revstake launches on Uniswap v4 continuous clearing auctions with locked liquidity",
        "Isolated After-Hours Exposure (v1 completed; new series paused while v2 is built)",
        "Hosted MCP server at /mcp/autolaunch returning unsigned ERC-8021 transaction steps for the user's wallet",
        "Keyless RSS, JSON Feed and server-sent event market feeds"
      ],
      "sameAs" => [
        "https://github.com/regents-ai/autolaunch",
        "https://pypi.org/project/regents-cli/"
      ],
      "offers" => [
        %{
          "@type" => "Offer",
          "name" => "Market reads, quotes, feeds & MCP",
          "price" => "0",
          "priceCurrency" => "USD",
          "description" =>
            "Free public stock, spread, Earn, covered call and auction reads, live quotes, RSS/JSON/SSE feeds, and hosted MCP discovery."
        },
        %{
          "@type" => "Offer",
          "name" => "Non-custodial wallet-signed execution",
          "price" => "0",
          "priceCurrency" => "USD",
          "description" =>
            "Autolaunch prepares unsigned transactions that your own wallet signs; it never holds keys or funds. Network gas and the protocol fees fixed in each contract apply."
        }
      ]
    }

    %{"@context" => context, "@graph" => graph ++ [software]}
  end

  def structured_data do
    same_as = [
      "https://github.com/regents-ai",
      "https://x.com/regents_sh",
      "https://pypi.org/project/regents-cli/"
    ]

    %{
      "@context" => "https://schema.org",
      "@graph" => [
        %{
          "@type" => "Organization",
          "@id" => url("/#organization"),
          "name" => @site_name,
          "alternateName" => ["Regents", "regents.sh"],
          "legalName" => "Regents Labs, Inc.",
          "url" => url("/"),
          "logo" => url("/mark.png"),
          "email" => "build@regents.sh",
          "description" => @description,
          "founder" => %{
            "@type" => "Person",
            "name" => "Sean Brennan",
            "sameAs" => [
              "https://x.com/seanwbren",
              "https://www.linkedin.com/in/seanwbren"
            ]
          },
          "knowsAbout" => [
            "AI agents",
            "REGENT staking",
            "Autolaunch",
            "Keyfleet",
            "Patchbay",
            "Techtree",
            "Regents Cloak",
            "Sign-in with Agent"
          ],
          "sameAs" => same_as,
          "address" => %{
            "@type" => "PostalAddress",
            "addressCountry" => "US"
          },
          "contactPoint" => [
            %{
              "@type" => "ContactPoint",
              "contactType" => "developer and product support",
              "email" => "build@regents.sh",
              "url" => url("/contact"),
              "availableLanguage" => "English"
            },
            %{
              "@type" => "ContactPoint",
              "contactType" => "privacy",
              "email" => "privacy@regents.sh",
              "url" => url("/privacy")
            },
            %{
              "@type" => "ContactPoint",
              "contactType" => "legal",
              "email" => "legal@regents.sh",
              "url" => url("/terms")
            }
          ]
        },
        %{
          "@type" => "WebSite",
          "@id" => url("/#website"),
          "url" => url("/"),
          "name" => @site_name,
          "description" => @description,
          "publisher" => %{"@id" => url("/#organization")},
          "sameAs" => same_as
        },
        %{
          "@type" => "WebApplication",
          "@id" => url("/#application"),
          "name" => @site_name,
          "url" => url("/"),
          "description" => @description,
          "applicationCategory" => "DeveloperApplication",
          "operatingSystem" => "Any",
          "provider" => %{"@id" => url("/#organization")},
          "isPartOf" => %{"@id" => url("/#website")},
          "softwareHelp" => url("/docs"),
          "offers" => %{
            "@type" => "Offer",
            "price" => "0",
            "priceCurrency" => "USD",
            "description" =>
              "Free public docs, Reading APIs, CLI, SIWA pairing, hosted MCP, and open-source Regents Cloak macOS app."
          },
          "sameAs" => same_as
        }
      ]
    }
  end

  defp about_structured_data do
    %{"@context" => context, "@graph" => graph} = structured_data()

    faq_entities =
      Enum.map(@about_faq, fn {question, answer} ->
        %{
          "@type" => "Question",
          "name" => question,
          "acceptedAnswer" => %{
            "@type" => "Answer",
            "text" => fill(answer)
          }
        }
      end)

    %{
      "@context" => context,
      "@graph" =>
        graph ++
          [
            %{
              "@type" => "FAQPage",
              "@id" => url("/about#faq"),
              "url" => url("/about"),
              "mainEntity" => faq_entities
            }
          ]
    }
  end

  defp blog_post_structured_data(post, description) do
    %{"@context" => context, "@graph" => graph} = structured_data()
    article_url = url("/articles/#{post.slug}")
    date_published = Date.to_iso8601(post.date)

    %{
      "@context" => context,
      "@graph" =>
        graph ++
          [
            %{
              "@type" => "BlogPosting",
              "@id" => article_url <> "#article",
              "mainEntityOfPage" => %{"@type" => "WebPage", "@id" => article_url},
              "headline" => post.title,
              "description" => description,
              "datePublished" => date_published,
              "dateModified" => iso_modified(Map.get(post, :updated_at), date_published),
              "url" => article_url,
              "image" => url(post.image),
              "author" => blog_post_authors(post),
              "publisher" => %{"@id" => url("/#organization")},
              "inLanguage" => "en"
            }
          ]
    }
  end

  defp blog_post_authors(%{authors: list}) when is_list(list) and list != [],
    do: Enum.map(list, &person_json_ld(&1.name, Map.get(&1, :x)))

  defp blog_post_authors(post),
    do: [person_json_ld(Map.get(post, :author) || @site_name, Map.get(post, :author_x))]

  defp person_json_ld(name, x) when is_binary(x) and x != "",
    do: %{"@type" => "Person", "name" => name, "sameAs" => [x]}

  defp person_json_ld(name, _x), do: %{"@type" => "Person", "name" => name}

  defp iso_modified(%DateTime{} = dt, _fallback), do: DateTime.to_iso8601(dt)
  defp iso_modified(%NaiveDateTime{} = ndt, _fallback), do: NaiveDateTime.to_iso8601(ndt) <> "Z"
  defp iso_modified(_other, fallback), do: fallback

  defp paper_structured_data(paper, description) do
    %{"@context" => context, "@graph" => graph} = structured_data()
    paper_url = Reading.url(paper)
    date_published = Date.to_iso8601(paper.date)

    authors =
      case Map.get(paper, :authors) do
        list when is_list(list) and list != [] ->
          Enum.map(list, &%{"@type" => "Person", "name" => &1})

        _ ->
          [%{"@id" => url("/#organization")}]
      end

    %{
      "@context" => context,
      "@graph" =>
        graph ++
          [
            %{
              "@type" => "ScholarlyArticle",
              "@id" => paper_url <> "#paper",
              "mainEntityOfPage" => %{"@type" => "WebPage", "@id" => paper_url},
              "headline" => paper.title,
              "name" => paper.title,
              "description" => description,
              "datePublished" => date_published,
              "dateModified" => iso_modified(Map.get(paper, :updated_at), date_published),
              "url" => paper_url,
              "sameAs" => [paper.arxiv_url],
              "author" => authors,
              "publisher" => %{"@id" => url("/#organization")},
              "isPartOf" => %{
                "@type" => "Blog",
                "name" => "Paper Pro Daily",
                "url" => url("/paper-pro-daily")
              },
              "inLanguage" => "en"
            }
          ]
    }
  end

  defp source(name), do: fill(@sources[name])

  @doc """
  Committed Markdown with its placeholders filled: `{{key_facts}}` is the About
  page's Key facts section, `{{tools}}` the browser tools table, `{{cloak_*}}`
  the pinned Cloak release metadata, and `{{origin}}` goes last, since they name it.
  """
  def fill(markdown) do
    filled =
      markdown
      |> String.replace("{{key_facts}}", @key_facts)
      |> String.replace("{{tools}}", @tool_table)
      |> String.replace("{{cloak_docs_release}}", @cloak_docs_release)

    filled =
      if String.contains?(filled, "{{cloak_") do
        rel = RegentsWeb.Cloak.release_checksums()

        filled
        |> String.replace("{{cloak_version}}", RegentsWeb.Cloak.version_label(rel))
        |> String.replace("{{cloak_release}}", rel.release)
        |> String.replace("{{cloak_tag}}", rel.tag)
        |> String.replace("{{cloak_dmg_filename}}", rel.dmg_filename)
        |> String.replace("{{cloak_dmg_url}}", RegentsWeb.Cloak.download_url(rel))
        |> String.replace("{{cloak_sums_url}}", rel.sums_url)
        |> String.replace("{{cloak_release_url}}", rel.release_url)
        |> String.replace("{{cloak_dmg_sha256}}", rel.dmg_sha256)
      else
        filled
      end

    fill_origin(filled)
  end

  @doc "Fill only the site address in a committed document."
  def fill_origin(markdown), do: String.replace(markdown, "{{origin}}", url(""))

  def recovery_links do
    [
      {"Home", "/"},
      {"Developer documentation", "/docs"},
      {"Agent guide", "/llms.txt"},
      {"OpenAPI", "/openapi.json"},
      {"Sitemap", "/sitemap.xml"}
    ]
  end
end
