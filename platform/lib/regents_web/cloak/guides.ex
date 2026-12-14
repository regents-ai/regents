defmodule RegentsWeb.Cloak.Guides do
  @moduledoc """
  Content, Markdown/LaTeX rendering, syntax-highlighted code blocks, and
  agent-copy payloads for `/cloak/guides` and `/cloak/guides/:slug`.

  Every tailored guide output is derived deterministically from a validated
  `Regents.Cloak.Guide` + `Regents.Cloak.GuideOptions` pair and the live
  `RegentsWeb.Cloak.release_checksums/0` snapshot so browser views, `.md`
  endpoints, "Copy for Agent", and "Ask AI" links stay in lockstep.
  """

  alias Regents.Cloak.{Guide, GuideOptions}
  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.GuideContent

  @mdex_extension [
    table: true,
    strikethrough: true,
    math_dollars: true,
    inline_code_attributes: false
  ]

  @mdex_prose_extension [
    table: true,
    strikethrough: true,
    math_dollars: false,
    inline_code_attributes: false
  ]

  @doc "Canonical path for the Cloak guides index."
  def index_path, do: "/cloak/guides"

  @doc "Canonical path for a guide, optionally encoding non-default Ash choices in the query."
  def guide_path(slug, opts \\ nil)

  def guide_path(slug, nil), do: "/cloak/guides/#{slug}"

  def guide_path(slug, %GuideOptions{} = opts) do
    case GuideOptions.to_query_params(opts) do
      empty when map_size(empty) == 0 -> "/cloak/guides/#{slug}"
      query -> "/cloak/guides/#{slug}?" <> URI.encode_query(query)
    end
  end

  @doc "Canonical standalone Markdown path for a guide, preserving any Ash toggle query."
  def markdown_path(slug, opts \\ nil)

  def markdown_path(slug, nil), do: "/cloak/guides/#{slug}.md"

  def markdown_path(slug, %GuideOptions{} = opts) do
    case GuideOptions.to_query_params(opts) do
      empty when map_size(empty) == 0 -> "/cloak/guides/#{slug}.md"
      query -> "/cloak/guides/#{slug}.md?" <> URI.encode_query(query)
    end
  end

  @doc "Renders trusted Markdown (including `$...$` and `$$...$$` LaTeX) to sanitized HTML."
  def render_markdown(markdown) when is_binary(markdown) do
    PublicDocuments.html(markdown, extension: @mdex_extension, unsafe: false)
  end

  @doc "Renders trusted Markdown prose without `$...$` LaTeX parsing (safe for literal dollar signs)."
  def render_prose_markdown(markdown) when is_binary(markdown) do
    PublicDocuments.html(markdown, extension: @mdex_prose_extension, unsafe: false)
  end

  @doc "Returns the structured content map for a non-configurator guide, or `nil`."
  def structured_content(%Guide{slug: slug}, checksums) do
    GuideContent.fetch(slug, checksums, Cloak.android_beta_release())
  end

  @doc "Builds the Ask AI (`Claude` / `ChatGPT`) links matching `/docs`."
  def ask_ai_links(%Guide{} = guide, opts \\ nil) do
    effective_opts = if guide.interactive_options?, do: opts, else: nil
    md_url = PublicDocuments.url(markdown_path(guide.slug, effective_opts))

    prompt =
      "Read #{md_url} and help me walk through this Regents Cloak guide step by step. " <>
        "Never ask me to paste private keys, 12-word recovery phrases, or viewing keys."

    encoded = URI.encode_www_form(prompt)

    %{
      claude: "https://claude.ai/new?q=" <> encoded,
      chatgpt: "https://chatgpt.com/?q=" <> encoded
    }
  end

  @doc "Table-of-contents entries for any Cloak guide."
  def toc(%Guide{slug: "privacy-pools-v2-per-tx-tor"}) do
    [
      %{id: "configure-guide", title: "Tailor this guide"},
      %{id: "step-1-install", title: "1. Install Cloak"},
      %{id: "step-2-tor", title: "2. Lock on fresh per-tx Tor"},
      %{id: "step-3-wallet", title: "3. Create or import a wallet"},
      %{id: "step-4-fund", title: "4. Fund the wallet"},
      %{id: "step-5-privacy-pools", title: "5. Use Privacy Pools v2"},
      %{id: "step-6-verify", title: "6. Verify your setup"},
      %{id: "security-note", title: "Security note"}
    ]
  end

  def toc(%Guide{} = guide) do
    case structured_content(guide, Cloak.release_checksums()) do
      nil -> []
      content -> GuideContent.toc(content)
    end
  end

  @doc "Human-readable badge metadata for the current Ash `GuideOptions` posture."
  def posture_meta(%GuideOptions{} = opts) do
    case GuideOptions.posture(opts) do
      :strongest ->
        %{
          id: :strongest,
          label: "Strongest privacy path",
          detail: "Global Anon only Tor lock + fresh or hardware-backed wallet."
        }

      :testnet ->
        %{
          id: :testnet,
          label: "Sepolia practice path",
          detail: "Zero-cost testnet run before moving mainnet funds."
        }

      :read_only ->
        %{
          id: :read_only,
          label: "Read-only watch path",
          detail: "Viewing Key tracks balances without spending keys on this Mac."
        }

      :balanced ->
        %{
          id: :balanced,
          label: "Balanced path",
          detail:
            "Per-tx Tor active; consider a fresh wallet or global Anon only for max separation."
        }
    end
  end

  @doc "Network & asset matrix for Step 4 and Markdown exports."
  def network_spec(:base) do
    %{
      name: "Base",
      chain_id: 8453,
      gas_note:
        "A small amount of ETH on Base (~0.0005 ETH) for your initial deposit transaction.",
      assets: [
        %{
          id: :usdc,
          symbol: "USDC → ppUSDC",
          minimum: "≥ 10 USDC",
          yield_note: "Earns Aave v3 yield while shielded as ppUSDC",
          example_amount: "50 USDC or 100 USDC"
        },
        %{
          id: :eth,
          symbol: "ETH → ppETH",
          minimum: "≥ 0.004 ETH",
          yield_note: "Native ETH or yield-bearing ppETH pool on Base",
          example_amount: "0.05 ETH or 0.1 ETH"
        }
      ],
      usdt_supported?: false
    }
  end

  def network_spec(:ethereum) do
    %{
      name: "Ethereum",
      chain_id: 1,
      gas_note: "Enough ETH on Ethereum mainnet to cover L1 gas for your deposit transaction.",
      assets: [
        %{
          id: :usdc,
          symbol: "USDC → ppUSDC",
          minimum: "≥ 10 USDC",
          yield_note: "Shielded ERC-20 pool on Ethereum mainnet",
          example_amount: "100 USDC or 250 USDC"
        },
        %{
          id: :eth,
          symbol: "ETH → ppETH",
          minimum: "≥ 0.004 ETH",
          yield_note: "Native ETH or ppETH shielded pool",
          example_amount: "0.1 ETH or 0.5 ETH"
        },
        %{
          id: :usdt,
          symbol: "USDT → ppUSDT",
          minimum: "≥ 10 USDT",
          yield_note: "Shielded USDT pool on Ethereum mainnet",
          example_amount: "100 USDT or 250 USDT"
        }
      ],
      usdt_supported?: true
    }
  end

  def network_spec(:sepolia) do
    %{
      name: "Sepolia (Testnet)",
      chain_id: 11_155_111,
      gas_note:
        "Free Sepolia test ETH from a public faucet — ideal for zero-cost practice first.",
      assets: [
        %{
          id: :eth,
          symbol: "Sepolia ETH",
          minimum: "≥ 0.004 test ETH",
          yield_note: "Zero-cost testnet rehearsal of deposit, ASP sync, and relayed withdraw",
          example_amount: "0.05 test ETH"
        },
        %{
          id: :usdc,
          symbol: "Sepolia USDC",
          minimum: "Testnet USDC",
          yield_note: "Practice ERC-20 approval + Privacy Pools v2 shielding",
          example_amount: "25 test USDC"
        },
        %{
          id: :usdt,
          symbol: "Sepolia USDT",
          minimum: "Testnet USDT",
          yield_note: "Practice USDT pool deposit and withdrawal",
          example_amount: "25 test USDT"
        }
      ],
      usdt_supported?: true
    }
  end

  @doc "Returns the currently active asset record for the selected network."
  def active_asset_spec(%GuideOptions{} = opts) do
    spec = network_spec(opts.network)
    Enum.find(spec.assets, List.first(spec.assets), &(&1.id == opts.asset))
  end

  @doc "Wraps a single code snippet into a clean agent prompt for the `@` header button."
  def code_agent_prompt(title, lang, code, %Guide{} = guide, opts) do
    effective_opts = if guide.interactive_options?, do: opts, else: nil
    url = PublicDocuments.url(guide_path(guide.slug, effective_opts))

    """
    Follow this step from the Regents Cloak guide (#{url}):
    Step: #{title}

    ```#{lang}
    #{String.trim(code)}
    ```

    Verify the output locally. Never print or transmit private keys, 12-word recovery phrases, or viewing keys.
    """
    |> String.trim()
  end

  @doc """
  Lightweight syntax tokenizer for shell/JSON guide blocks matching the dark
  terminal aesthetic (commands white, subcommands warm gold, numeric flags violet).
  """
  def highlight_lines(code, "bash") do
    code
    |> String.trim_trailing()
    |> String.split("\n")
    |> Enum.map(&highlight_bash_line/1)
  end

  def highlight_lines(code, "json") do
    code
    |> String.trim_trailing()
    |> String.split("\n")
    |> Enum.map(&highlight_json_line/1)
  end

  def highlight_lines(code, _lang) do
    code
    |> String.trim_trailing()
    |> String.split("\n")
    |> Enum.map(&[{:plain, &1}])
  end

  @doc "Markdown index for `/cloak/guides` (`Accept: text/markdown` or `/cloak/guides.md`)."
  def index_markdown(guides) do
    entries =
      Enum.map_join(guides, "\n\n", fn guide ->
        url = PublicDocuments.url(guide_path(guide.slug))
        md_url = PublicDocuments.url(markdown_path(guide.slug))

        topics_label =
          if guide.interactive_options?, do: "Toggleable choices (Ash)", else: "Covers"

        """
        ## #{guide.title}

        - **Category:** #{guide.category} · #{guide.reading_minutes} min read
        - **Guide:** #{url}
        - **Standalone Markdown:** #{md_url}
        - **#{topics_label}:** #{Enum.join(guide.interactive_choices, ", ")}

        #{guide.summary}
        """
        |> String.trim()
      end)

    """
    ---
    title: "Regents Cloak Guides"
    description: "Practical walkthroughs for Regents Cloak — anonymous cloud AI (Vitalik's paranoid mode), Android install & pairing, earning while idle with Darkbloom, Taskmarket (requesting and completing paid tasks), Local AI & Library, the Radial Command Wheel, and Privacy Pools v2 over per-tx Tor."
    canonical: "#{PublicDocuments.url(index_path())}"
    ---

    # Regents Cloak Guides

    Practical walkthroughs for running Regents Cloak across macOS, Windows, Linux, and Android. Every guide has a standalone `.md` twin and one-click Copy for Agent export.

    #{entries}
    """
    |> String.trim()
  end

  @doc "Tailored standalone Markdown with YAML frontmatter for `/cloak/guides/:slug.md` and Copy Markdown."
  def markdown(
        %Guide{slug: "privacy-pools-v2-per-tx-tor"} = guide,
        %GuideOptions{} = opts,
        checksums
      ) do
    net = network_spec(opts.network)
    asset = active_asset_spec(opts)
    canonical = PublicDocuments.url(guide_path(guide.slug, opts))

    """
    ---
    title: "#{guide.title}"
    description: "#{guide.subtitle}"
    canonical: "#{canonical}"
    release_tag: "#{checksums.tag}"
    selected_options:
      install_method: "#{opts.install_method}"
      tor_mode: "#{opts.tor_mode}"
      multi_rpc_quorum: #{opts.multi_rpc_quorum}
      wallet_source: "#{opts.wallet_source}"
      network: "#{opts.network}"
      asset: "#{opts.asset}"
      prewarm_circuits: #{opts.prewarm_circuits}
      show_math: #{opts.show_math}
    ---

    # #{guide.title}

    > **Included in Cloak `#{checksums.release}` #{checksums.channel}:** Cloak `#{checksums.release}` ships with bundled Tor, global **Anon only** mode (macOS), and **Private Funds** (Privacy Pools v2 and RAILGUN testnet preview) on Mac. On first use, accept the local **Cloak Private Funds Beta Terms**; on macOS, Cloak downloads the signed, Apple-notarized `anon_funds_ppv2` proving pack on demand. *(Do not send funds to `ERC-5564` `st:` stealth addresses—incoming announcement scanning and sweeping are not implemented yet.)*

    ## 1. Install Cloak (macOS — No Account Needed)

    - **No sign-up or Regents account required.** Cloak runs 100% locally with bundled Tor included (you do not need to install Tor separately).

    #{install_markdown(opts.install_method, checksums)}

    ## 2. Lock On Fresh Per-Tx Tor Circuits

    #{tor_markdown(opts.tor_mode)}

    **What Cloak does automatically under the hood (zero config needed):**

    - Runs its bundled `tor` daemon on an owner-only Unix socket with `IsolateSOCKSAuth` and remote DNS (`ATYP=0x03`).
    - Mints fresh random 128-bit SOCKS5 credentials on every RPC, ASP, and relayer request — so every transaction and quote uses its own Tor circuit.
    - Disables TLS session resumption (`Resumption::disabled()`) and HTTP connection pooling (`pool_max_idle_per_host(0)`) so relayers and RPCs cannot correlate two circuits via TLS session tickets.
    - Enforces a bulk-only ASP firewall (blocks individual note `/labels` lookups) and fails closed if Tor drops.
    #{tor_math_markdown(opts.show_math)}#{quorum_markdown(opts, net)}

    ## 3. Create or Import a Wallet

    #{wallet_markdown(opts.wallet_source)}

    **Local storage & clipboard guarantees:**

    - Local wallet state is encrypted on disk with **CSW2 AEAD** (`0600`, opaque HMAC filename).
    - Any copied secrets auto-clear from the macOS clipboard after **30 seconds** with `.currentHostOnly` so they never sync via Universal Clipboard.

    ## 4. Fund the Wallet (#{net.name} · #{asset.symbol})

    1. Select **#{net.name}** (Chain ID `#{net.chain_id}`) at the top of **Private Funds**.
    2. Copy your **Public address (`0x…`)** under **Addresses** and send funds from an exchange or another wallet:
       - **Gas:** #{net.gas_note}
       - **Selected asset:** **#{asset.symbol}** (`#{asset.minimum}` — #{asset.yield_note}).

    | Network | Supported Privacy Pools v2 Assets & Minimums |
    | --- | --- |
    | **Base** | ETH (≥ 0.004 ETH), USDC → ppUSDC (≥ 10 USDC, earns Aave v3 yield), ETH → ppETH (≥ 0.004 ETH) |
    | **Ethereum** | ETH (≥ 0.004 ETH), USDC → ppUSDC, USDT → ppUSDT, ETH → ppETH |
    | **Sepolia (testnet)** | ETH, USDC, USDT (zero-cost testing first) |

    ## 5. Use Privacy Pools v2 Over Per-Tx Tor

    #{step5_markdown(opts, net, asset)}
    #{pp_math_markdown(opts.show_math)}

    ## 6. Verify Your Privacy Setup Anytime

    Click **Privacy Audit…** in Cloak to run a live self-check confirming:

    - Isolated Tor (`IsolateSOCKSAuth`, remote DNS `ATYP=0x03`, TLS resumption off)
    - Encrypted `CSW2` local state (`0600`, opaque filename)
    - SHA-256 verification of all cached ZK circuits
    - Live RPC quorum & Chainlink oracle checks
    - Optional **Copy redacted proof** button (strips addresses, balances, and secrets) to share or archive your audit status

    You can also verify Cloak's local runtime and cryptographic posture from Terminal:

    ```bash
    cloak status
    cloak crypto-status
    ```

    ## Security Note (Dec 2026)

    Keep shielded balances modest while Privacy Pools and RAILGUN transition off BN254 Groth16 to next-generation / post-quantum proving, and always back up your 12-word recovery phrase offline before wiping or switching Macs.
    """
    |> String.trim()
  end

  def markdown(%Guide{} = guide, _opts, checksums) do
    case structured_content(guide, checksums) do
      nil -> ""
      content -> GuideContent.to_markdown(guide, content, checksums)
    end
  end

  defp install_markdown(:homebrew, _checksums) do
    """
    Install via Homebrew (recommended — also installs the `cloak` CLI):

    ```bash
    brew install --cask regents-ai/tap/regents-cloak
    ```

    Verify the installed app signature and notarization:

    ```bash
    codesign -dvv --strict "/Applications/Cloak.app"
    spctl --assess --type execute -vv "/Applications/Cloak.app"
    ```
    """
    |> String.trim()
  end

  defp install_markdown(:dmg, checksums) do
    """
    Download the signed, Apple-notarized DMG (`#{checksums.dmg_filename}`) from #{PublicDocuments.url("/cloak/download/mac")} or [GitHub Releases](#{checksums.release_url}), drag **Cloak** into `/Applications`, and open it.

    Verify the download against `SHA256SUMS.txt` or #{PublicDocuments.url("/cloak/install#verify")}:

    ```bash
    shasum -a 256 ~/Downloads/#{checksums.dmg_filename}
    # Expected SHA-256 (#{checksums.tag}): #{checksums.dmg_sha256}
    ```
    """
    |> String.trim()
  end

  defp tor_markdown(:anon_only) do
    "- Open **Cloak → Settings → General → Connections** and pick **Anon only** (locks Tor on globally with zero clearnet fallback across the entire app)."
  end

  defp tor_markdown(:wallet_only) do
    "- Keep **Use Tor for Cloak Private Funds** switched **on** inside **Private Funds → Privacy & Nodes** so every wallet RPC, ASP sync, and relayer submission stays strictly inside isolated Tor circuits while other Cloak tabs remain flexible."
  end

  defp quorum_markdown(%{multi_rpc_quorum: false}, _net), do: ""

  defp quorum_markdown(%{multi_rpc_quorum: true, network: network}, net) do
    """

    ### Multi-RPC Quorum (Enabled)

    Under **Privacy & Nodes → Configure…**, add **2+ independent HTTPS RPC URLs** for #{net.name} so Cloak verifies finalized block hashes across independent providers over separate Tor circuits and fails closed on quorum disagreement:

    ```json
    {
      "network": "#{network}",
      "rpc_urls": [
        "https://rpc-provider-a.example/#{network}",
        "https://rpc-provider-b.example/#{network}"
      ],
      "quorum_required": 2
    }
    ```
    """
  end

  defp wallet_markdown(:create_new) do
    """
    **Selected path: Create New Wallet (recommended for strongest privacy)**

    - Click **Create wallet** in Cloak. This generates a fresh 12-word BIP-39 recovery phrase locally and seals it in your macOS Keychain (protected by Touch ID / login password).
    - Write down your 12 words offline on paper or metal before funding.
    - Using a fresh wallet avoids linking historical public EOA activity to new Privacy Pools v2 deposits.
    """
    |> String.trim()
  end

  defp wallet_markdown(:import_seed) do
    """
    **Selected path: Import Existing 12-Word Phrase**

    - Click **Add existing (import)** and paste your existing 12-word BIP-39 recovery phrase.
    - Cloak derives your standard Ethereum EOA (`m/44'/60'/0'/0/0`) and derives/restores your Privacy Pools v2 vault keys deterministically on-device.
    - **Privacy tip:** Importing an existing wallet works cleanly, but using a fresh wallet avoids linking old public EOA activity to new Privacy Pools deposits.
    """
    |> String.trim()
  end

  defp wallet_markdown(:viewing_key) do
    """
    **Selected path: Viewing Key (Read-Only Tracking)**

    - Click **Add existing (import)** and paste a **Viewing Key** to track shielded balances and ASP inclusion status with zero spending keys stored on this Mac.
    - Deposits, withdrawals, and ragequits require a signing wallet (new seed, imported seed, or USB hardware device).
    """
    |> String.trim()
  end

  defp wallet_markdown(:hardware_usb) do
    """
    **Selected path: USB Hardware Wallet (Ledger / Trezor)**

    - Click **USB Hardware…** and connect your Ledger or Trezor over USB (**Bluetooth is blocked** by policy).
    - Cloak derives shielded wallet keys deterministically from a hardware signature while keeping the root seed strictly on your device.
    """
    |> String.trim()
  end

  defp prewarm_markdown(true) do
    "- **Pre-warm ZK circuits (enabled, recommended):** Click **Pre-warm** under **Privacy & Nodes** once so Groth16 proving artifacts are cached locally and SHA-256 verified upfront — preventing on-demand download timing leaks right before a transaction."
  end

  defp prewarm_markdown(false) do
    "- **On-demand circuit fetch:** Proving artifacts download and SHA-256 verify on first shield/withdraw. For strongest timing-leak resistance, switch **Pre-warm** on before transacting."
  end

  defp tor_math_markdown(false), do: ""

  defp tor_math_markdown(true) do
    """

    **Circuit Isolation Model (LaTeX):**

    For each request $i \\in \\{\\text{deposit},\\; \\text{ASP}_{\\text{bulk}},\\; \\text{quote},\\; \\text{relay}\\}$, Cloak draws a fresh 128-bit SOCKS5 credential $u_i \\xleftarrow{\\$} \\{0,1\\}^{128}$ with TLS resumption disabled, enforcing independent exit paths $C_i \\perp C_j$ for all $i \\neq j$.
    """
  end

  defp pp_math_markdown(false), do: ""

  defp pp_math_markdown(true) do
    """

    **Privacy Pools v2 Zero-Knowledge Relation (LaTeX):**

    Each shielded note commits value $v$, ASP label $\\ell$, nullifier key $k$, and randomness $r$ via Poseidon:

    $$C = \\mathrm{Poseidon}(v,\\; \\ell,\\; k,\\; r), \\qquad h = \\mathrm{Poseidon}(k,\\; \\ell)$$

    A private withdrawal proves locally inside Cloak's zero-network sandbox that:

    $$\\pi_{\\text{Groth16}} : \\exists\\,(v, \\ell, k, r, \\mathrm{path}_{\\text{state}}, \\mathrm{path}_{\\text{ASP}}) \\text{ s.t. } C \\in R_{\\text{state}} \\;\\land\\; \\ell \\in R_{\\text{ASP}} \\;\\land\\; h \\notin \\mathcal{N}$$

    without revealing which deposit commitment $C$ is spent, while proving membership in the active Association Set root $R_{\\text{ASP}}$.
    """
  end

  defp step5_markdown(%{wallet_source: :viewing_key, prewarm_circuits: prewarm}, _net, _asset) do
    """
    #{prewarm_markdown(prewarm)}

    - Because you selected **Viewing Key (read-only)**, Cloak syncs the bulk Association Set Provider (ASP) root over an isolated Tor circuit and shows which notes are **Pending ASP** vs. **Spendable** without holding spending authority.
    - To execute a deposit, relayed withdrawal, or emergency ragequit, switch Step 3 to **Create New Wallet**, **Import 12-Word Phrase**, or **USB Hardware**.
    """
    |> String.trim()
  end

  defp step5_markdown(%{prewarm_circuits: prewarm}, net, asset) do
    """
    #{prewarm_markdown(prewarm)}

    ### Deposit (Shield)

    1. Choose **Privacy Pools v2**, select **#{asset.symbol}** on **#{net.name}**, and enter a common, round deposit amount (for example, #{asset.example_amount}) to maximize anonymity-set overlap.
    2. Approve with **Touch ID**. Cloak broadcasts the deposit over a fresh Tor circuit and saves the encrypted note locally.

    ### Wait for ASP Inclusion

    1. Cloak syncs the **Association Set Provider (ASP)** in bulk over a separate Tor circuit (never querying your individual note `/labels`).
    2. Once your deposit enters the active ASP root, the note transitions from **Pending ASP** to **Spendable**.

    ### Withdraw or Pay Privately

    1. Choose **Withdraw / Pay** and enter a fresh recipient `0x` address (**never** your original funding EOA, and **do not** send to `ERC-5564` `st:` stealth addresses—scanning and sweeping are not implemented yet; use a fresh Cloak ephemeral wallet instead).
    2. Review the relayer fee cap and confirm with **Touch ID**.
    3. Cloak generates the Groth16 proof locally inside a **zero-network sandbox** and submits it to the Privacy Pools v2 relayer over a brand-new isolated Tor circuit separate from earlier RPC and ASP syncs.

    ### Emergency Exit (Ragequit)

    - **Ragequit** is always available permissionlessly to exit directly back to the original depositor address if an ASP ever excludes a note. Ragequit breaks unlinkability and requires explicit confirmation.
    """
    |> String.trim()
  end

  @doc "Agent-ready prompt wrapping the tailored Markdown for the top `Copy for Agent` button."
  def agent_prompt(%Guide{} = guide, %GuideOptions{} = opts, checksums) do
    effective_opts = if guide.interactive_options?, do: opts, else: nil
    canonical = PublicDocuments.url(guide_path(guide.slug, effective_opts))

    """
    Help me execute the Regents Cloak guide "#{guide.title}" (#{canonical}) using the walkthrough below.
    IMPORTANT SAFETY RULE: Never ask me to paste private keys, 12-word recovery phrases, or viewing keys into chat, and never bypass Tor or SHA-256 verification checks.

    #{markdown(guide, opts, checksums)}
    """
    |> String.trim()
  end

  # --- Lightweight Syntax Highlighter matching dark terminal styling ---

  @bash_subcommands ~w(install upgrade tap status crypto-status assess verify doctor benchmark cluster logs login schedule taskmarket wallet submissions snapshot browse inspect workspace stage propose retry events recommend playbook export-lora)

  defp highlight_bash_line(line) do
    trimmed = String.trim_leading(line)

    if String.starts_with?(trimmed, "#") do
      [{:comment, line}]
    else
      line
      |> String.split(~r/(\s+)/, include_captures: true)
      |> classify_bash_tokens(0, [])
      |> Enum.reverse()
    end
  end

  defp classify_bash_tokens([], _word_idx, acc), do: acc

  defp classify_bash_tokens([part | rest], word_idx, acc) do
    if Regex.match?(~r/\A\s+\z/, part) do
      classify_bash_tokens(rest, word_idx, [{:plain, part} | acc])
    else
      classify_bash_tokens(rest, word_idx + 1, [{bash_token_kind(part, word_idx), part} | acc])
    end
  end

  defp bash_token_kind(_part, 0), do: :cmd
  defp bash_token_kind(part, 1) when part in @bash_subcommands, do: :subcmd
  defp bash_token_kind("-" <> _rest, _idx), do: :flag
  defp bash_token_kind("\"" <> _rest, _idx), do: :str
  defp bash_token_kind("'" <> _rest, _idx), do: :str
  defp bash_token_kind("~" <> _rest, _idx), do: :path

  defp bash_token_kind(part, _idx) do
    cond do
      Regex.match?(~r/\A\d+\z/, part) -> :num
      String.contains?(part, "/") -> :path
      true -> :plain
    end
  end

  defp highlight_json_line(line) do
    Regex.split(
      ~r/("(?:[^"\\]|\\.)*"(?=\s*:)|"(?:[^"\\]|\\.)*"|\b\d+\b|\b(?:true|false|null)\b)/,
      line,
      include_captures: true,
      trim: false
    )
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn part ->
      cond do
        String.starts_with?(part, "\"") and
            String.contains?(line, part <> ":") ->
          {:flag, part}

        String.starts_with?(part, "\"") ->
          {:str, part}

        Regex.match?(~r/\A\d+\z/, part) ->
          {:num, part}

        part in ~w(true false null) ->
          {:subcmd, part}

        true ->
          {:plain, part}
      end
    end)
  end
end
