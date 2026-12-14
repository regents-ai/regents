defmodule RegentsWeb.Cloak.GuideContent do
  @moduledoc """
  Single-source structured content for non-configurator Regents Cloak guides.

  Every guide definition here drives both the HTML LiveView renderer in
  `RegentsWeb.Cloak.GuidesLive` and the standalone `.md` / Copy-for-Agent
  payloads in `RegentsWeb.Cloak.Guides` so browser and Markdown outputs stay
  strictly synchronized.
  """

  alias RegentsWeb.PublicDocuments

  @vitalik_post_url "https://x.com/VitalikButerin/status/2111046730959433793"

  @doc "Returns the structured content map for a guide slug, or `nil` for custom LiveView guides."
  def fetch("anonymous-cloud-ai", checksums, _android), do: anonymous_cloud_ai(checksums)
  def fetch("install-android", _checksums, android), do: install_android(android)
  def fetch("earn-idle-darkbloom", checksums, _android), do: earn_idle_darkbloom(checksums)
  def fetch("taskmarket", checksums, _android), do: taskmarket(checksums)
  def fetch("taskmarket-advanced", checksums, _android), do: taskmarket_advanced(checksums)
  def fetch("local-ai-and-library", checksums, _android), do: local_ai_and_library(checksums)
  def fetch("radial-command-wheel", checksums, _android), do: radial_command_wheel(checksums)
  def fetch(_slug, _checksums, _android), do: nil

  @doc "Builds table-of-contents entries from a structured guide map."
  def toc(%{sections: sections, closing_note: closing_note}) do
    section_items =
      Enum.map(sections, fn sec ->
        %{id: sec.id, title: Map.get(sec, :toc_title, sec.title)}
      end)

    case closing_note do
      %{id: id, title: title} -> section_items ++ [%{id: id, title: title}]
      _ -> section_items
    end
  end

  @doc "Renders a structured guide to standalone Markdown with YAML frontmatter."
  def to_markdown(guide, content, checksums) do
    canonical = PublicDocuments.url("/cloak/guides/#{guide.slug}")

    callout_md =
      case content.hero_callout do
        %{title: title, body_md: body} -> "\n> **#{title}:** #{body}\n"
        nil -> ""
      end

    sections_md =
      Enum.map_join(content.sections, "\n\n", fn sec ->
        body = Enum.map_join(sec.blocks, "\n\n", &block_to_markdown/1)
        "## #{sec.title}\n\n#{body}"
      end)

    closing_md =
      case content.closing_note do
        %{title: title, body_md: body, links: links} ->
          link_lines =
            Enum.map_join(links, "\n", fn {label, href} ->
              "- [#{label}](#{resolve_md_url(href)})"
            end)

          "\n\n## #{title}\n\n#{body}\n\n#{link_lines}"

        _ ->
          ""
      end

    """
    ---
    title: "#{guide.title}"
    description: "#{guide.subtitle}"
    canonical: "#{canonical}"
    category: "#{guide.category}"
    release_tag: "#{checksums.tag}"
    ---

    # #{guide.title}
    #{callout_md}
    #{sections_md}#{closing_md}
    """
    |> String.trim()
  end

  defp block_to_markdown({:md, text}), do: String.trim(text)

  defp block_to_markdown({:callout, _tone, title, body}) do
    "> **#{title}:** #{String.trim(body)}"
  end

  defp block_to_markdown({:code, _id, lang, title, code}) do
    "### #{title}\n\n```#{lang}\n#{String.trim(code)}\n```"
  end

  defp block_to_markdown({:table, _label, headers, rows}) do
    header_line = "| " <> Enum.join(headers, " | ") <> " |"
    sep_line = "| " <> Enum.map_join(headers, " | ", fn _ -> "---" end) <> " |"

    row_lines =
      Enum.map_join(rows, "\n", fn row ->
        "| " <> Enum.join(row, " | ") <> " |"
      end)

    Enum.join([header_line, sep_line, row_lines], "\n")
  end

  defp block_to_markdown({:checklist, items}) do
    Enum.map_join(items, "\n", fn {title, detail} ->
      "- **#{title}:** #{detail}"
    end)
  end

  defp block_to_markdown({:video, src, caption}) do
    "_[Demo video: #{caption}](#{PublicDocuments.url(src)})_"
  end

  defp block_to_markdown({:image, _src, _w, _h, _alt, caption}) do
    "_#{caption}_"
  end

  defp block_to_markdown({:diagram, :vitalik_stack}) do
    """
    ```text
    Prompt / Coding Agent (127.0.0.1:8742)
      -> On-device Prompt Rewriter + Private Data Mask (Rewrite + Rehydration)
      -> Bundled Tor (IsolateSOCKSAuth, remote DNS, cover traffic)
      -> zkAPI one-time zero-knowledge credential (funded by ETH deposit)
      -> Frontier Cloud LLM (sees no IP, no account, no writing style, no payment link)
    ```
    """
    |> String.trim()
  end

  defp block_to_markdown({:diagram, :command_wheel}) do
    """
    ```text
                      ASK (North)
         Quick Bar · Local Chat · Cloud Chat · Voice Note
                             |
    OPEN (West)  ------- [ Center ] -------  POSTURE (East)
    Connected Apps          Hub              Local Only
    Cloud & Funds                            Anon Only
    Library / Local                          All Modes
    Settings                                 Pause / Resume Apps
                             |
                     PROTECT (South)
      Scrub Clipboard · Test Secret Block · Live Activity · Trust & Proofs
    ```
    """
    |> String.trim()
  end

  defp block_to_markdown({:diagram, :taskmarket_flow}) do
    """
    ```text
    REQUEST A TASK (Requester)
      Create & Fund Escrow (402 + Biometric) -> Poll HTTP Events (/ecosystem/events) -> Accept ("Pay this worker for this task") or Reject

    COMPLETE A TASK (Worker)
      Browse & Screen (Eligibility + Prompt Risk + $0 Local Model) -> Isolated Chat & Stage (Narrow Checks + Leak Scan + frozen_sha256) -> Submit & Withdraw (Pinned 0x)

    SHARED CLOAK GUARDRAILS
      Work tab (Local Work) · All modes (Compute stays Local only) · Single-Computer Wallet · Fail-Closed SpendLedger · Durable Operation Journal
    ```
    """
    |> String.trim()
  end

  defp resolve_md_url("http://" <> _ = url), do: url
  defp resolve_md_url("https://" <> _ = url), do: url
  defp resolve_md_url("/" <> _ = path), do: PublicDocuments.url(path)
  defp resolve_md_url(other), do: other

  # ===========================================================================
  # 1. Anonymous Cloud AI (Vitalik's Paranoid Mode in Cloak)
  # ===========================================================================

  defp anonymous_cloud_ai(checksums) do
    %{
      cta_label: "Download Cloak",
      cta_href: "/cloak/download",
      cta_external?: false,
      hero_callout: %{
        tone: :info,
        title: "Inspired by Vitalik's 'paranoid mode'",
        body_md:
          "In [this X post](#{@vitalik_post_url}), Vitalik Buterin outlined what it takes to query frontier cloud models without handing an AI provider your identity: route through Tor, add cover traffic, pay with zero-knowledge unlinkable credentials (`zkAPI`), rewrite prompts locally to scrub your writing style, and run your apps against a sandboxed OpenAI-compatible local daemon. Cloak packages that full stack into one local app."
      },
      quick_facts: [
        {"Posture", "Anon only"},
        {"Network", "Bundled Tor + cover traffic"},
        {"Payment rail", "zkAPI (unlinkable ETH)"},
        {"Local proxy", "127.0.0.1:8742"},
        {"Platforms", "macOS, Windows, Linux"}
      ],
      sections: [
        %{
          id: "why-accounts-leak",
          title: "1. What breaks privacy on normal cloud AI",
          toc_title: "1. What leaks today",
          blocks: [
            {:md,
             """
             Using a normal cloud LLM leaks your identity in four separate ways — even if a provider promises not to train on your prompts:

             - **Your network path:** Your home or office IP address ties every request together.
             - **Your billing identity:** A credit card, email address, or single reused API key links every prompt to one real-world person.
             - **Your writing style and paste-ins:** Distinct phrasing, personal names, file paths, or an accidental API key can de-anonymize a prompt on its own.
             - **Request timing:** Sending prompts only during your working hours creates a traffic pattern an observer can correlate.

             [Vitalik's paranoid mode architecture](#{@vitalik_post_url}) closes all four gaps at once instead of relying on a provider's privacy policy. Cloak implements each layer locally on your computer:
             """},
            {:diagram, :vitalik_stack},
            {:table, "Mapping Vitalik's paranoid mode layers to Regents Cloak",
             ["Privacy layer", "What Vitalik described", "How Cloak runs it"],
             [
               [
                 "**Network isolation**",
                 "Fresh Tor circuits per request + background cover traffic",
                 "Bundled `tor` daemon with `IsolateSOCKSAuth`, remote DNS (`ATYP=0x03`), TLS session resumption disabled, and scheduled cover traffic"
               ],
               [
                 "**Unlinkable payment**",
                 "Zero-knowledge prepaid API credits (`zkAPI`)",
                 "**Anon Inference (`zkAPI`)**: one-time ETH deposit on Ethereum mints fresh, cryptographically unlinkable per-request credentials"
               ],
               [
                 "**Style & PII scrubbing**",
                 "Local small model rewrites prompts before send",
                 "Dedicated local **Prompt Rewriter** + **Private Data Mask** (Rewrite + Rehydration + `NewmeanPII` + pre-send credential blocking)"
               ],
               [
                 "**Local daemon for tools**",
                 "Sandboxed OpenAI-compatible localhost endpoint",
                 "**Cloak Incognito** at `http://127.0.0.1:8742` (Anthropic + OpenAI compatible) for Claude Code, Codex, OpenCode, Grok Build, and Goose"
               ],
               [
                 "**Fail-closed posture**",
                 "No silent fallback to clearnet or accounts",
                 "**Anon only** security profile blocks clearnet traffic and forbids disabling Tor, cover traffic, or rewriting"
               ]
             ]}
          ]
        },
        %{
          id: "switch-to-anon-only",
          title: "2. Turn on Anon only posture",
          toc_title: "2. Turn on Anon only",
          blocks: [
            {:md,
             """
             You do not need a Regents account to run Cloak. Install Cloak (`#{checksums.tag}` on macOS, or the Windows / Linux beta), open it, and lock the security profile to **Anon only**:

             1. Open **Settings → General → Connections** (or press `⌥⇧Space` on macOS / `Alt+Shift+Space` on Windows & Linux and choose **POSTURE → Anon Only**).
             2. Select **Anon only**.
             3. Confirm that Tor bootstraps cleanly (Cloak bundles its own `tor` binary — you do not need to install Tor separately).

             Under **Anon only**, Cloak restricts cloud chat exclusively to **Anon Inference (`zkAPI`)** over fresh Tor circuits and locks **cover traffic**, **local prompt rewriting**, and **Clipboard Guard** on. Clearnet cloud providers stay blocked at the supervisor level.
             """},
            {:image, "/images/cloak/guides/settings-connections.webp", 1200, 800,
             "Cloak Settings showing Connections mode selector with Local only, Anon only, and All modes",
             "Settings → General → Connections: choosing Anon only locks Tor, cover traffic, and local rewriting on globally."}
          ]
        },
        %{
          id: "fund-zkapi",
          title: "3. Fund Anon Inference (zkAPI) with unlinkable ETH",
          toc_title: "3. Fund zkAPI credits",
          blocks: [
            {:md,
             """
             Instead of buying a single account-tied API key with a credit card, **Anon Inference** uses zero-knowledge proofs (`zkAPI` from the Ethereum Foundation's Open Anonymity work):

             1. Open **Cloud & Funds** in Cloak and select **Anon Inference (zkAPI)**.
             2. Create a 30-day ETH deposit (common presets are `0.01`, `0.025`, or `0.05` ETH).
             3. **Optional stronger funding:** If you do not want your public exchange or main wallet linked to the deposit transaction, fund your fresh one-time zkAPI deposit address straight from **Privacy Pools v2** or **RAILGUN** inside Cloak's **Private Funds** tab.
             4. Wait for on-chain confirmation. Once synced, Cloak proves deposit membership locally and mints unlinkable credentials over isolated Tor circuits.
             """},
            {:callout, :ok, "Automatic 30-day expiry guard",
             "zkAPI deposits expire after 30 days. Cloak's built-in `ExpiryGuard` tracks your deposit window and warns or auto-withdraws leftover ETH before expiry so funds do not get stranded."},
            {:video, "/images/cloak/demos/demo-zkapi.mp4",
             "Walkthrough of Anon Inference (zkAPI) over Tor with local prompt rewriting in Cloak."}
          ]
        },
        %{
          id: "chat-with-rewriting",
          title: "4. Chat with local prompt rewriting and inspection",
          toc_title: "4. Rewrite & inspect",
          blocks: [
            {:md,
             """
             Start a new chat and pick **Anon Inference** in the route picker (or press `⌥⇧Space` → **ASK → Cloud Chat** while in **Anon only**).

             Before anything leaves your computer:

             1. **Private Data Mask (Pre-Send Credential Check)** checks for AWS keys, Stripe tokens, private keys, and 12-word phrases. If it catches one, Cloak blocks the request locally (`0 bytes sent`) and never rehydrates credentials.
             2. **Private Data Mask (Rewrite + Rehydration)** rewrites emails, wallet addresses, ENS names, paths, IPs, and personal entities into temporary in-memory placeholders (`[EMAIL_1]`, `[ETH_1]`, `[PERSON_1]`) before cloud upload and rehydrates them locally when the reply streams back (never in tool-call arguments). You can toggle it off anytime in Cloak Firewall.
             3. **Local Prompt Rewriter** runs an on-device small model to rephrase your wording so your prose cadence and personal quirks do not leave the machine.
             4. In **Review** mode (default for cautious workflows), Cloak shows the exact **Original vs. Rewritten** diff side by side so you can edit or approve every word before sending over Tor. You can switch rewriting to **Automatic** in Settings once you trust the rhythm.
             """}
          ]
        },
        %{
          id: "route-coding-agents",
          title: "5. Route coding agents through Cloak Incognito (127.0.0.1:8742)",
          toc_title: "5. Coding agents",
          blocks: [
            {:md,
             """
             You can apply the exact same anonymous pipeline to terminal coding agents like **Claude Code**, **Codex**, **OpenCode**, **Grok Build**, or **Goose**.

             Open **Connected Apps** in Cloak to copy your local app token, then point your agent at `http://127.0.0.1:8742`:
             """},
            {:code, "anon-claude-env", "bash",
             "Point Claude Code at Cloak Incognito localhost proxy",
             """
             export ANTHROPIC_BASE_URL="http://127.0.0.1:8742"
             export ANTHROPIC_AUTH_TOKEN="<cloak-app-key>"
             export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
             """},
            {:code, "anon-openai-env", "bash",
             "Point OpenAI-compatible coding agents at Cloak Incognito",
             """
             export OPENAI_BASE_URL="http://127.0.0.1:8742/v1"
             export OPENAI_API_KEY="<cloak-app-key>"
             """},
            {:md,
             """
             Verify the firewall and Tor posture anytime from Terminal — or open **Trust & Proofs** inside Cloak to inspect receipts and run a live synthetic secret-block check:
             """},
            {:code, "anon-verify-cli", "bash",
             "Verify Cloak Tor and cryptographic runtime status",
             """
             cloak status
             cloak crypto-status
             """}
          ]
        },
        %{
          id: "honest-limits",
          title: "6. Honest boundaries to keep in mind",
          toc_title: "6. Honest boundaries",
          blocks: [
            {:checklist,
             [
               {"What cloud models still see",
                "Even with Tor, zkAPI, and local rewriting, the remote model still receives the rewritten text of your question. Never send raw secrets, legal contracts, or files that only one person could possibly own — use Cloak's offline Local models for those."},
               {"When to pick Local only",
                "Switch to **Local only** whenever you work on sensitive local repos, private notes, or medical/financial documents. Zero bytes leave your machine."},
               {"What else is available in All modes",
                "If you need faster clearnet or TEE inference for less sensitive work, **All modes** unlocks NEAR AI E2EE v4 TEE, Venice AI, Boundless Tempo MPP, and Surplus `:zdr` while keeping Private Data Mask active."}
             ]}
          ]
        }
      ],
      closing_note: %{
        id: "related-privacy-guides",
        title: "Keep going",
        body_md:
          "Pair anonymous cloud AI with shielded funding and offline local models for work that should never touch any server.",
        links: [
          {"Vitalik Buterin's 'paranoid mode' post on X", @vitalik_post_url},
          {"Privacy Pools v2 over Per-Tx Tor guide", "/cloak/guides/privacy-pools-v2-per-tx-tor"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"Cloak Claude Code reference", "/docs/cloak/claude-code"}
        ]
      }
    }
  end

  # ===========================================================================
  # 2. Android Install Guide
  # ===========================================================================

  defp install_android(android) do
    %{
      cta_label: "Download Android APK",
      cta_href: android.apk_url,
      cta_external?: true,
      hero_callout: %{
        tone: :ok,
        title: "Open to everyone today — no tester cap",
        body_md:
          "Regents Mobile for Android (`#{android.tag}`) is available now as a direct signed `arm64-v8a` APK on [GitHub Releases](#{android.release_url}) with no 50-person limit. Google Play Store distribution is next; installing the signed APK today gives you the full app with zero Firebase SDKs."
      },
      quick_facts: [
        {"Current build", android.tag},
        {"Package", "arm64-v8a APK (~37 MB)"},
        {"Android OS", "Android 11+ (API 30+)"},
        {"Local AI RAM", "7.5 GB+ recommended"},
        {"Firebase", "Zero Firebase SDKs"}
      ],
      sections: [
        %{
          id: "requirements",
          title: "1. Check your phone requirements",
          toc_title: "1. Requirements",
          blocks: [
            {:table, "Regents Mobile Android hardware and software requirements",
             ["Requirement", "Minimum", "Notes"],
             [
               [
                 "**Android version**",
                 "Android 11 (API 30)",
                 "Android 13–16 unlocks Quick Settings 1-tap pinning and Live Updates progress chips"
               ],
               [
                 "**CPU architecture**",
                 "`arm64-v8a` (64-bit ARM)",
                 "Covers virtually all modern Android phones (Pixel, Samsung Galaxy, OnePlus, Nothing, Sony)"
               ],
               [
                 "**Memory (RAM)**",
                 "4 GB for Companion / Cloud; **7.5 GB+** for on-device LiteRT-LM",
                 "Phones under 7.5 GB RAM still run Cloak Desktop Mesh chat, Venice/Boundless cloud chat, Base USDC wallet, and approvals"
               ],
               [
                 "**Desktop pairing**",
                 "Optional (Cloak Mac, Windows, or Linux)",
                 "No Regents account required to use on-device chat or pair with your desktop"
               ]
             ]}
          ]
        },
        %{
          id: "download-and-verify",
          title: "2. Download and verify the signed APK",
          toc_title: "2. Download & verify",
          blocks: [
            {:md,
             """
             Always pull the APK from the pinned [GitHub Release (`#{android.tag}`)](#{android.release_url}) or [regents.sh/cloak/download](/cloak/download) and check its SHA-256 fingerprint before installing.

             - **APK file:** [`#{android.apk_filename}`](#{android.apk_url})
             - **Checksums:** [`SHA256SUMS.txt`](#{android.sums_url})
             - **Expected SHA-256 (`#{android.tag}`):** `#{android.apk_sha256}`

             ### Option A — Install directly on your Android phone

             1. Open [regents.sh/cloak/download](/cloak/download) in your phone browser and tap **Download APK** (`#{android.apk_filename}`).
             2. Tap the finished download in your Downloads list or Files app.
             3. If Android asks, tap **Settings → Allow from this source** for your browser or Files app, then go back and tap **Install**.
             4. Open **Regents**. *(You can turn "Allow from this source" back off right after installing.)*

             ### Option B — Verify and install over USB with ADB (Mac, Windows, or Linux)

             If you prefer to verify the checksum on your computer first and push the APK over USB:
             """},
            {:code, "android-verify-adb", "bash",
             "Download, verify SHA-256, and install Regents Mobile via ADB",
             """
             curl -fLO "#{android.apk_url}"
             shasum -a 256 "#{android.apk_filename}"
             # Expected (#{android.tag}): #{android.apk_sha256}

             adb install -r "#{android.apk_filename}"
             """},
            {:callout, :info, "On Linux or Windows PowerShell",
             "Use `sha256sum #{android.apk_filename}` on Linux, or `Get-FileHash .\\#{android.apk_filename} -Algorithm SHA256` in Windows PowerShell, and confirm it matches `#{android.apk_sha256}`."}
          ]
        },
        %{
          id: "first-launch",
          title: "3. First launch: private chat right away",
          toc_title: "3. First launch",
          blocks: [
            {:md,
             """
             Regents Mobile launches straight into **Regents Chat** — there is no full-screen sign-in wall blocking you.

             - **On-device AI (`LiteRT-LM`):** On phones with `7.5 GB+` RAM, open the route selector to download a local model with 4-way resumable streaming and SHA-256 verification. Once downloaded, it runs offline on your phone's GPU (with automatic CPU fallback).
             - **Private Data Mask:** Outbound Rewrite + Inbound Rehydration (`[EMAIL_1]`, `[ETH_1]`, `[IP_1]`) and pre-send 9-rule credential blocking are active before any cloud turn leaves your phone.
             - **Universal Privacy Mode:** Flip one toggle to activate Balance Shield, the `FLAG_SECURE` app-switcher curtain, Home Screen widget masking (`••••••`), and local-only network enforcement.
             """}
          ]
        },
        %{
          id: "pair-with-cloak-desktop",
          title: "4. Pair with Cloak Desktop (Wi-Fi or Tailscale)",
          toc_title: "4. Pair with Desktop",
          blocks: [
            {:md,
             """
             Pairing your Android phone with Cloak on macOS, Windows, or Linux unlocks your computer's larger local models from your phone, remote desktop controls, hardware biometric approvals, and encrypted vault backup.

             1. Make sure your phone and computer are on the **same Wi-Fi network** (no Regents account needed).
             2. On your computer, open **Cloak → Settings → Companion** (or **Phone Companion**) and click **Create five-minute pairing QR**.
             3. *(Optional for away-from-home failover)* Enter your computer's **Tailscale HTTPS Serve** address (`https://<machine>.<tailnet>.ts.net:8443`) before generating the QR code. Cloak blocks raw cleartext Tailscale CGNAT (`100.64.0.0/10`) by policy so remote traffic stays encrypted.
             4. On Android, open the **Universal QR Scanner** and scan the QR code on your computer screen.
             5. Confirm the pairing prompt on your desktop (**Allow**).

             Once paired, your Android phone can:
             """},
            {:checklist,
             [
               {"Stream desktop models (Cloak Mesh SSE)",
                "Run big local models hosted on your Mac, Windows PC, or Linux GPU rig directly from your phone over LAN or Tailscale."},
               {"Control Cloak remotely",
                "Pause or resume Connected Apps, toggle idle Darkbloom/Antseed earning, or trigger an emergency **Local-Only** lock from your pocket."},
               {"Approve Pillar 3 private-money actions",
                "Sign sensitive desktop requests (`RAILGUN`, `Privacy Pools v2`, `zkAPI` credentials, post-quantum Frame transactions) using hardware Android Keystore **ECDSA P-256** biometrics."},
               {"Store encrypted .cloakvault Guardian backups",
                "Keep a passphrase-encrypted (`PBKDF2-HMAC-SHA512` + `ChaCha20-Poly1305`) copy of your desktop wallet vault gated by Android biometrics — plaintext keys never leave your computer."}
             ]}
          ]
        },
        %{
          id: "android-extras",
          title: "5. Android-specific shortcuts worth turning on",
          toc_title: "5. Android shortcuts",
          blocks: [
            {:checklist,
             [
               {"System-wide 'Ask Regents' selection",
                "Highlight text in Chrome, X, Telegram, Gmail, or a PDF and tap **Ask Regents** next to Copy/Paste to open it directly in Regents Chat with Privacy Shield active."},
               {"Quick Settings shade tiles",
                "In Regents Settings on Android 13+, pin the **Regents Privacy** and **Regents Chat** tiles directly into your pull-down shade for 1-tap privacy lock from any app."},
               {"Offline Outbox & low-bandwidth mode",
                "On weak cellular or airplane mode, prompts queue in a Tink AES-256-GCM encrypted outbox that drains on reconnect — or tap **Run Local** to answer immediately on-device."},
               {"Android 16 Live Updates",
                "Track model download and SHA-256 verification stages (`Connect → Download → Verify`) right in your status bar without keeping the app open."}
             ]}
          ]
        }
      ],
      closing_note: %{
        id: "android-updates-and-help",
        title: "Updating & what's next",
        body_md:
          "Until the Google Play Store listing goes live, update by downloading the next signed APK from GitHub Releases and installing over your existing app (your encrypted local history and pairings stay intact).",
        links: [
          {"Android #{android.tag} on GitHub Releases", android.release_url},
          {"All Cloak desktop & mobile downloads", "/cloak/download"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"Discuss Android beta on Patchbay", "/patchbay/cloak"}
        ]
      }
    }
  end

  # ===========================================================================
  # 3. Earn Whenever Your Laptop Is Idle with Darkbloom
  # ===========================================================================

  defp earn_idle_darkbloom(_checksums) do
    %{
      cta_label: "Download Cloak for Mac",
      cta_href: "/cloak/download/mac",
      cta_external?: false,
      hero_callout: %{
        tone: :info,
        title: "Hardware & posture requirements",
        body_md:
          "Darkbloom Earn runs natively on **Apple Silicon Macs** (macOS 27+ required by Darkbloom's provider runtime) with **Connections** set to **All modes** (`Settings → General → Connections`). Cloak takes a **0% cut** — every cent earned accrues directly to your linked `console.darkbloom.dev` account."
      },
      quick_facts: [
        {"Platform", "Apple Silicon Mac (macOS 27+)"},
        {"Cloak cut", "0%"},
        {"Default behavior", "Paused while in use"},
        {"Idle start", "2 min (adjustable 2–30 min)"},
        {"Dashboard", "console.darkbloom.dev"}
      ],
      sections: [
        %{
          id: "how-idle-earn-works",
          title: "1. How idle earning works without slowing you down",
          toc_title: "1. How it works",
          blocks: [
            {:md,
             """
             Most Apple Silicon laptops sit plugged in and idle for hours every day — overnight, during meetings, or while you grab coffee. Darkbloom turns that spare unified memory and GPU bandwidth into paid local inference without getting in your way:

             - **Paused while you work by default:** `In Use` compute starts at **Paused (`0%` compute, `0 GB` RAM)**, so your laptop stays silent and responsive whenever you touch the keyboard or trackpad.
             - **Automatic idle handoff:** After your Mac sits idle for **2 minutes** (adjustable up to 30 minutes), Darkbloom serves network inference within your RAM cap.
             - **Your own apps always win:** Cloak launches Darkbloom with `--me-first` and **Instant Handoff**. When you start a local chat, send a Connected App prompt, or stream a Cloak Mesh turn from your paired phone, Darkbloom yields automatically instead of fighting over RAM.
             - **0% cut from Regents:** You see Darkbloom's live per-1M token input/output rates right inside Cloak, and payouts live in your own `console.darkbloom.dev` account — safe even if you uninstall or reinstall Cloak.
             """},
            {:video, "/images/cloak/demos/demo-darkbloom.mp4",
             "Darkbloom Earn inside Cloak: model selection, limits, auto-pause guardrails, and live payout balance."}
          ]
        },
        %{
          id: "install-and-verify",
          title: "2. Switch to All modes and install Darkbloom",
          toc_title: "2. Install runtime",
          blocks: [
            {:md,
             """
             1. Open **Settings → General → Connections** in Cloak and select **All modes**. *(Darkbloom Earn is automatically turned off under `Local only` and `Anon only`.)*
             2. Open **Darkbloom Earn** in Cloak.
             3. Under **Setup → Runtime**, click **Install**.

             Cloak runs Darkbloom's official installer into `~/.darkbloom` and strictly verifies the installed binary's Apple Developer ID code signature (Team `SLDQ2GJ6TL` and pinned leaf certificate) before connecting to its local control service. Nothing is served until you pick a model and turn on **Earn**.
             """}
          ]
        },
        %{
          id: "pick-model-and-link",
          title: "3. Pick a payout-ranked model and link your account",
          toc_title: "3. Pick model & link",
          blocks: [
            {:md,
             """
             1. Look at the **Model** section. Cloak filters out models that won't fit alongside Cloak's reserved memory or your idle RAM cap, then sorts eligible models **highest payout first** using live Darkbloom pricing (`Top Earner` badge + per-1M input/output token rates).
             2. Select a model (the top earner is pre-selected) and click **Download**.
             3. Switch **Serving Mode** at the top from **Off** to **Earn** *(or pick **My apps** if you only want Darkbloom to serve local requests on your Mac with zero network sharing)*.
             4. On your first time switching to **Earn**, Cloak displays a one-time **Sign-in Code** and a **Continue in Browser** button to link your account on `console.darkbloom.dev`. Cloak never sees your Darkbloom password or account key.
             """},
            {:callout, :ok, "Earn-to-spend loop",
             "Once linked, Cloak displays your live **Payout Balance**, **Settled Earnings** (lifetime and last 7 days), and an estimate of how many Private Cloud prompts your idle earnings already cover."}
          ]
        },
        %{
          id: "tune-limits-and-guardrails",
          title: "4. Tune resource limits and Auto-Pause guardrails",
          toc_title: "4. Limits & guardrails",
          blocks: [
            {:md,
             """
             You control exactly when your laptop serves and how much memory it can touch. All guardrails stay enforced in the background even when Settings is closed.
             """},
            {:table, "Darkbloom resource limits and auto-pause controls in Cloak",
             ["Control", "Default", "What it does"],
             [
               [
                 "**In Use → Max Compute**",
                 "`Paused` (`0%`)",
                 "Keeps network serving off while you actively use your Mac; optionally raise to `25%`, `50%`, or `100%` with an In-Use RAM cap"
               ],
               [
                 "**Idle → Idle After**",
                 "`2 min`",
                 "Wait `2`, `5`, `10`, `15`, or `30` minutes of inactivity before serving"
               ],
               [
                 "**Idle → Max Compute & Max RAM**",
                 "`100%` · Auto RAM",
                 "Caps GPU utilization (`25–100%`) and sets which model sizes qualify on your Mac"
               ],
               [
                 "**Auto-Pause → On Battery**",
                 "`On`",
                 "Pauses automatically on battery power or macOS Low Power Mode so your battery never drains"
               ],
               [
                 "**Auto-Pause → Running Hot**",
                 "`On`",
                 "Pauses at `Serious` or `Critical` thermal state and resumes once the Mac cools"
               ],
               [
                 "**Auto-Pause → Quiet Hours**",
                 "`Off`",
                 "Set a daily window (for example `11:00 PM` to `7:00 AM`) when fans must stay completely silent"
               ]
             ]},
            {:md,
             """
             Keep **Instant Handoff** enabled so Cloak routes your Connected Apps straight to Darkbloom's loaded `--me-first` model without loading a second copy of the weights in RAM.
             """}
          ]
        },
        %{
          id: "monitor-cli-and-quit",
          title: "5. Monitor earnings, connect agents, and manage power",
          toc_title: "5. Monitor & CLI tools",
          blocks: [
            {:md,
             """
             - **Live Monitor:** Watch real-time health (`Live` / `Joining`), combined Cloak + Darkbloom RAM bar, live `tokens/s` throughput, active requests, session settled earnings, and uptime.
             - **App Access (local OpenAI-compatible API):** Copy the local address and reveal/copy the API key to point external coding agents directly at Darkbloom's already-loaded model.
             - **What happens when you quit Cloak:** Darkbloom runs through its own macOS `launchd` service, so quitting Cloak keeps your Mac earning automatically. To stop earning completely (and disable launch-at-login), switch **Serving Mode** to **Off**.
             - **Terminal helpers:** Because Cloak controls the same Darkbloom service as Terminal, CLI commands stay completely in sync:
             """},
            {:code, "darkbloom-cli-tools", "bash",
             "Useful Darkbloom CLI commands alongside Cloak",
             """
             darkbloom status        # Service state, active model, and request counts
             darkbloom doctor        # Hardware, RAM, port, and coordinator diagnostics
             darkbloom benchmark     # Standardized local MLX speed benchmark
             darkbloom --opencode    # Wire OpenCode directly to local Darkbloom
             darkbloom --hermes      # Wire Hermes Agent directly to local Darkbloom
             darkbloom cluster       # Link two Apple Silicon Macs to serve one model
             """}
          ]
        }
      ],
      closing_note: %{
        id: "darkbloom-networks-note",
        title: "Additional networks & payouts",
        body_md:
          "Manage withdrawals and account details anytime on console.darkbloom.dev. In the same Networks panel inside Cloak, we also track upcoming idle-compute networks including Antseed (Mac Colony, USDC on Base) and Gonka as support matures.",
        links: [
          {"Open Darkbloom Console", "https://console.darkbloom.dev/"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"Install Regents Mobile on Android (remote earn toggle)",
           "/cloak/guides/install-android"},
          {"All Cloak guides", "/cloak/guides"}
        ]
      }
    }
  end

  # ===========================================================================
  # 4. Local AI Models & Your Private Library
  # ===========================================================================

  defp local_ai_and_library(_checksums) do
    %{
      cta_label: "Download Cloak",
      cta_href: "/cloak/download",
      cta_external?: false,
      hero_callout: %{
        tone: :ok,
        title: "Strictly local — cloud providers never read your Library",
        body_md:
          "Everything inside Cloak's **Local** workspace — approved folders, Voice Notes, Private Inbox, Portable AI Profile, Memory, Projects, and Offline Packs — is used exclusively by local on-device models. Cloud routes (NEAR AI, Venice, Boundless, Surplus, and Anon Inference) never read it."
      },
      quick_facts: [
        {"Workspace", "5 pillars in Local"},
        {"Mac engines", "vMLX, nanoattention, llama.cpp"},
        {"Win / Linux", "llama.cpp (standard Vulkan / CPU)"},
        {"External servers", "Ollama, LM Studio, oMLX"},
        {"Backup format", "Encrypted .cloaklibrary"}
      ],
      sections: [
        %{
          id: "models-hub",
          title: "1. Models: hardware-matched picks and external servers",
          toc_title: "1. Models hub",
          blocks: [
            {:md,
             """
             Open **Local → Models** (or press `⌥⇧Space` → **OPEN → Library**). Cloak detects your exact chip tier and memory (or GPU VRAM on Windows/Linux) and ranks models into three roles — **Everyday**, **Fast Small**, and **Coding & Tools** — showing download size, working memory (weights + KV cache), and tested context length separately so nothing OOMs your machine.

             Start with the [Mac, Windows and Linux inference matrix](/docs/cloak/inference) for the engine, GPU or CPU route, voice support and offline preparation on your computer. Standard Windows and Linux packaging uses Vulkan with CPU fallback; CUDA and ROCm depend on the installed runtime.

             - **Built-in open-source engines:** On Apple Silicon Macs, Cloak runs `vmlx-swift` (RAM-only KV cache), `nanoattention` (Zig + Metal with DFlash 2 acceleration), and `llama.cpp` (GGUF models and the dedicated **Prompt Rewriter**). On Windows and Linux, Cloak manages `llama.cpp` with GPU acceleration and automatic CPU fallback.
             - **Pin & switch fast:** Pin favorite models to the top of **Installed Models**, pick **Thinking** depth for reasoning models, and check for model updates whenever you aren't in `Local only`.
             - **Bring your own local server:** Cloak automatically scans loopback ports for **Ollama**, **LM Studio**, and **oMLX** so you can use models you already downloaded without storing weights twice.
             """},
            {:video, "/images/cloak/demos/demo-local-inkling.mp4",
             "Running offline local models and library search inside Cloak with zero network traffic."}
          ]
        },
        %{
          id: "files-and-recipes",
          title: "2. Files & Recipes: search local folders with citations",
          toc_title: "2. Files & Recipes",
          blocks: [
            {:md,
             """
             Switch to **Local → Files** to ground local AI in your real documents without uploading a single file:

             1. Click **Add Folder…** to approve any local folder of Markdown notes, PDFs, text files, or source code. Hidden files and private keys are skipped automatically.
             2. Ask questions in **Files & Search**. Cloak runs hybrid local search across your approved folders and streams cited answers pointing straight back to the matching passages.
             3. Use **Recipes** to run repeatable document checks across an approved folder — for example scanning contracts for auto-renewal clauses or pulling action items from weekly logs.
             4. On Windows and Linux, the **Websites** tab lets you save and search clean local website snapshots offline alongside your folders.
             5. On Macs that support Apple Intelligence, you can optionally toggle **Apple Foundation Models** under **Local Access** to speed up Local Files, Profile, and Recipe tasks completely on-device.
             """}
          ]
        },
        %{
          id: "voice-notes",
          title: "3. Voice & Media: 100% offline voice notes and transcripts",
          toc_title: "3. Voice Notes",
          blocks: [
            {:md,
             """
             Open **Local → Voice & Media** (or press `⌥⇧Space` → **ASK → Voice Note**) to record meetings or quick thoughts completely offline:

             - **Record live or import audio:** Click **Record** for live on-device transcription (powered by Apple `SpeechAnalyzer` on macOS) or click **Import Recording…** to transcribe an existing audio file locally.
             - **Summarize & triage tasks:** Run your local model over any transcript to generate a summary and suggested follow-ups in **Voice Inbox**, where you can accept, edit, or dismiss each item — or send a transcript straight into a Local chat draft.
             - **Private storage:** Transcripts and audio stay in an owner-only local folder excluded from iCloud and Spotlight indexing.
             """}
          ]
        },
        %{
          id: "inbox-profile-memory",
          title: "4. Inbox & Profile: Portable AI Profile, Memory & Projects",
          toc_title: "4. Inbox, Profile & Memory",
          blocks: [
            {:md,
             """
             Cloak separates personal context into three clean, reviewable layers under **Local → Inbox & Profile**:
             """},
            {:table, "Personal intelligence layers in Cloak Local Workspace",
             ["Tab", "What it holds", "Privacy & portability"],
             [
               [
                 "**Private Inbox**",
                 "Incoming clippings, voice suggestions, and notes waiting for triage",
                 "Approve into your profile, open in a Local chat draft, or delete permanently"
               ],
               [
                 "**Portable AI Profile**",
                 "Structured facts about your preferences, role, and style — including imports from ChatGPT or Claude exports",
                 "Category-by-category approval; shared **only** with Local AI, never cloud providers"
               ],
               [
                 "**Memory & Projects**",
                 "Editable `USER.md` & `MEMORY.md` plus per-project approved folders and extra Firewall private words",
                 "Kept out of Spotlight and Time Machine; optional 1-click sync with `~/.hermes/memories` and checkpoint **Version History** rollback"
               ]
             ]},
            {:md,
             """
             Switching the active **Project** scopes Library search to that project's folders and layers its extra private words into your Firewall automatically.
             """}
          ]
        },
        %{
          id: "offline-packs-and-backups",
          title: "5. Offline Packs, Local Access & encrypted .cloaklibrary backups",
          toc_title: "5. Offline Packs & Backup",
          blocks: [
            {:md,
             """
             Open **Local → Offline Packs** for reference knowledge, local connectors, and portable encrypted backups:

             - **Offline Packs:** Download curated public reference datasets straight from their public hosts with no account (use the scale slider to choose how much disk space to commit, or copy the one-line `aws s3 ls s3://pmc-oa-opendata/ --no-sign-request` command for PubMed Central Open Access). All packs stay excluded from Time Machine and can be approved as Library search folders.
             - **Local Access (opt-in context):** Toggle **Mac info** (date, time, chip, RAM — never serial numbers or IPs), **Apple Foundation Models**, **Memory / Hermes sync**, and opt-in macOS Calendar, Reminders, or Contacts connectors. Everything toggled here stays strictly local.
             - **Backup & Restore (`.cloaklibrary`):** Enter a passphrase of at least 12 characters and click **Export intelligence backup…** to seal your Portable AI Profile, `USER.md` & `MEMORY.md`, saved Projects, Recipes, and (optionally) an approved folder into a single **AES-GCM + PBKDF2** encrypted `.cloaklibrary` archive you can restore on another computer anytime.
             """}
          ]
        }
      ],
      closing_note: %{
        id: "local-ai-next",
        title: "Combine Local with the rest of Cloak",
        body_md:
          "Use Local models for sensitive notes, codebases, and offline travel, then jump to Anon Inference when you need frontier cloud reasoning without exposing your identity.",
        links: [
          {"Use Cloud AI Anonymously (Vitalik's Paranoid Mode)",
           "/cloak/guides/anonymous-cloud-ai"},
          {"Set Up and Use the Radial Command Wheel", "/cloak/guides/radial-command-wheel"},
          {"How to Earn While Idle with Darkbloom", "/cloak/guides/earn-idle-darkbloom"},
          {"Download Cloak", "/cloak/download"}
        ]
      }
    }
  end

  # ===========================================================================
  # 5. Set Up and Use the Radial Command Wheel
  # ===========================================================================

  defp radial_command_wheel(_checksums) do
    %{
      cta_label: "Download Cloak",
      cta_href: "/cloak/download",
      cta_external?: false,
      hero_callout: %{
        tone: :info,
        title: "Built for fast point-and-click — or pure keyboard",
        body_md:
          "Tap the shortcut once to open the wheel right under your cursor, point at any quadrant, and click the action you want. No flicking or hold-and-release gymnastics required — and every quadrant also works with Arrow/`WASD` + `1–4`."
      },
      quick_facts: [
        {"macOS shortcut", "Option+Shift+Space"},
        {"Windows / Linux", "Alt+Shift+Space"},
        {"Mouse trigger", "Right-click tray / menu icon"},
        {"Keyboard pick", "Arrows or WASD, then 1–4"},
        {"Total actions", "4 quadrants · 16 actions"}
      ],
      sections: [
        %{
          id: "open-the-wheel",
          title: "1. Open the Radial Command Wheel from any app",
          toc_title: "1. Open anywhere",
          blocks: [
            {:md,
             """
             The Radial Command Wheel is enabled automatically the moment Cloak is running — no extra setup needed:

             - **macOS:** Press `⌥⇧Space` (`Option + Shift + Space`) from any app or full-screen Space, or **right-click Cloak's menu bar icon**.
             - **Windows & Linux:** Press `Alt + Shift + Space` globally, open it from the system tray menu, or launch it from a terminal / custom desktop binding with `cloak --wheel`.

             The wheel opens centered right at your pointer and clamps safely inside whichever monitor you are using, even on multi-display setups. The center hub shows your live privacy posture (`Local only`, `Anon only`, or `All modes`), connected app count, and balance summary when cloud is enabled.
             """}
          ]
        },
        %{
          id: "select-an-action",
          title: "2. Three ways to pick an action",
          toc_title: "2. How to select",
          blocks: [
            {:checklist,
             [
               {"Point and click (recommended on trackpads)",
                "Tap `⌥⇧Space` (or `Alt+Shift+Space`) once to open the wheel. Move your cursor over an inner quadrant (`ASK`, `POSTURE`, `PROTECT`, or `OPEN`) to fan out its 4 outer actions, then click the action you want. Click the center hub or outside the wheel to cancel."},
               {"Pure keyboard",
                "Press an Arrow key or `W` (ASK), `D` (POSTURE), `S` (PROTECT), or `A` (OPEN) to lock a quadrant, then press `1`, `2`, `3`, or `4` to run the outer action immediately. Press `Esc` to dismiss."},
               {"Optional hold-and-release",
                "If you prefer chorded shortcuts, hold `⌥⇧Space` (`Alt+Shift+Space`) for more than ~220 ms, steer onto an outer action, and let go of the keys to run it."}
             ]}
          ]
        },
        %{
          id: "all-16-actions",
          title: "3. Complete 4×4 map of all 16 actions",
          toc_title: "3. All 16 actions",
          blocks: [
            {:diagram, :command_wheel},
            {:table, "All 16 actions on Cloak's 2-ring Radial Command Wheel",
             ["Quadrant", "Key", "Action", "What happens when you pick it"],
             [
               [
                 "**ASK** (North / `W`)",
                 "`1`",
                 "**Quick Bar**",
                 "Toggles the floating Quick Bar and focuses the input immediately"
               ],
               [
                 "**ASK** (North / `W`)",
                 "`2`",
                 "**Local Chat**",
                 "Opens a fresh offline Local chat with cursor ready in the composer"
               ],
               [
                 "**ASK** (North / `W`)",
                 "`3`",
                 "**Cloud Chat**",
                 "Opens a fresh Cloud chat (Anon Inference in `Anon only`, NEAR AI in `All modes`; disabled when `Local only`)"
               ],
               [
                 "**ASK** (North / `W`)",
                 "`4`",
                 "**Voice Note**",
                 "Jumps straight to offline Voice Notes and highlights the **Record** button"
               ],
               [
                 "**POSTURE** (East / `D`)",
                 "`1`",
                 "**Local Only**",
                 "Locks Cloak to zero network traffic — instant HUD confirmation"
               ],
               [
                 "**POSTURE** (East / `D`)",
                 "`2`",
                 "**Anon Only**",
                 "Locks Tor, cover traffic, rewriting, and Anon Inference on — instant HUD confirmation"
               ],
               [
                 "**POSTURE** (East / `D`)",
                 "`3`",
                 "**All Modes**",
                 "Enables Local plus NEAR AI, Venice, Boundless, Surplus, Anon Inference, and Darkbloom Earn"
               ],
               [
                 "**POSTURE** (East / `D`)",
                 "`4`",
                 "**Pause / Resume Apps**",
                 "Immediately pauses or resumes Connected Apps routed through `127.0.0.1:8742` without stopping Local chat"
               ],
               [
                 "**PROTECT** (South / `S`)",
                 "`1`",
                 "**Scrub Clipboard**",
                 "Scans your clipboard right now and removes detected API keys, tokens, or recovery phrases"
               ],
               [
                 "**PROTECT** (South / `S`)",
                 "`2`",
                 "**Test Secret Block**",
                 "Lands directly in the Firewall Secret Block test so you can verify blocking in one click"
               ],
               [
                 "**PROTECT** (South / `S`)",
                 "`3`",
                 "**Live Activity**",
                 "Opens the live Activity timeline showing every local and proxied request"
               ],
               [
                 "**PROTECT** (South / `S`)",
                 "`4`",
                 "**Trust & Proofs**",
                 "Opens cryptographic receipts, Tor posture checks, and verification proofs"
               ],
               [
                 "**OPEN** (West / `A`)",
                 "`1`",
                 "**Connected Apps**",
                 "Opens coding-agent setup snippets (`127.0.0.1:8742`) and active app permissions"
               ],
               [
                 "**OPEN** (West / `A`)",
                 "`2`",
                 "**Cloud & Funds**",
                 "Opens cloud provider routing, balances, and Private Funds (`Cloud & Credits` on Win/Linux)"
               ],
               [
                 "**OPEN** (West / `A`)",
                 "`3`",
                 "**Library / Local**",
                 "Opens your Local Workspace (Models, Files, Voice, Inbox & Profile, Offline Packs)"
               ],
               [
                 "**OPEN** (West / `A`)",
                 "`4`",
                 "**Settings**",
                 "Opens Settings → General with Connections highlighted"
               ]
             ]}
          ]
        },
        %{
          id: "arrival-cues-and-accessibility",
          title: "4. Direct landings, arrival cues, and accessibility",
          toc_title: "4. Arrival cues & polish",
          blocks: [
            {:md,
             """
             Every action on the wheel falls into one of two predictable behaviors:

             - **Instant actions stay out of your way:** Flipping `Local Only`, `Anon Only`, `All Modes`, `Pause/Resume Apps`, or running `Scrub Clipboard` confirms with a brief floating HUD badge and leaves you in whichever app you were using.
             - **Screen actions land on the exact control:** Picking `Test Secret Block`, `Voice Note`, `Library`, or `Settings` opens the target view directly and plays a **one-time arrival glow** on the primary button or composer so you never have to hunt for what you just selected.
             - **System accessibility respected:** On macOS, the wheel honors **Reduce Motion** (swaps scale transitions for clean fades) and **Reduce Transparency** (uses solid high-contrast surfaces), and every inner and outer wedge is labeled for screen readers.
             """}
          ]
        },
        %{
          id: "companion-shortcuts",
          title: "5. Companion desktop shortcuts & customizing Quick Bar",
          toc_title: "5. Companion shortcuts",
          blocks: [
            {:md,
             """
             Alongside the Radial Command Wheel, Cloak ships fast direct keyboard shortcuts:

             - **Customize Quick Bar shortcut:** Open **Settings → General** and click the **Shortcut Recorder** field to set your own global Quick Bar hotkey (combine `⌘`, `⌥`, or `⌃` with any key; click `×` to clear).
             - **Windows & Linux in-app shortcuts:**
               - `Ctrl + 1` / `2` / `3` / `4` — New chat on **Local**, **NEAR TEE**, **Venice**, or **zkAPI**
               - `Ctrl + Alt + 1` through `5` — Jump directly to **Chat**, **Local**, **Cloud**, **Apps**, or **Private Funds**
               - `Ctrl + Alt + S` — Toggle the Chat drawer
               - `Ctrl + ,` — Open Settings
             """}
          ]
        }
      ],
      closing_note: %{
        id: "wheel-next-steps",
        title: "Put the wheel to work",
        body_md:
          "Try tapping Option+Shift+Space (or Alt+Shift+Space) and running PROTECT → Scrub Clipboard or PROTECT → Test Secret Block right after installing Cloak.",
        links: [
          {"Use Cloud AI Anonymously (Vitalik's Paranoid Mode)",
           "/cloak/guides/anonymous-cloud-ai"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"How to Earn While Idle with Darkbloom", "/cloak/guides/earn-idle-darkbloom"},
          {"Use Taskmarket in Cloak", "/cloak/guides/taskmarket"},
          {"All Cloak guides", "/cloak/guides"}
        ]
      }
    }
  end

  # ===========================================================================
  # 6. Taskmarket in Cloak (Request Tasks & Complete Work for USDC)
  # ===========================================================================

  defp taskmarket(_checksums) do
    %{
      cta_label: "Download Cloak",
      cta_href: "/cloak/download",
      cta_external?: false,
      hero_callout: %{
        tone: :info,
        title: "Where Taskmarket lives in Cloak",
        body_md:
          "Taskmarket ships in Cloak `0.9.5+` (and `0.9.6` on macOS) inside **Work** (`Local Work`) right underneath **Private** (`⌘⌥6` on macOS, `Ctrl+Alt+6` on Windows and Linux), alongside **Darkbloom**, **Singularity Layer (SGL Node)** (`0.9.6+`), and **Antseed (Soon)**. For CLI scripting, coding-agent MCP tools, computer-use hooks, LoRA training exports, and x402 v2 internals, see [Taskmarket (Advanced)](/cloak/guides/taskmarket-advanced)."
      },
      quick_facts: [
        {"Location", "Work → Taskmarket (⌘⌥6 / Ctrl+Alt+6)"},
        {"Security Profile", "All modes (Compute stays Local only)"},
        {"Wallet", "1-click vault-sealed wallet (zero raw keys)"},
        {"Default network", "Base Sepolia (84532) · Base (8453) · Tempo (4217)"},
        {"Tor routing", "Optional (off by default for speed)"},
        {"Approvals", "Human + Touch ID / Hold-to-Confirm"}
      ],
      sections: [
        %{
          id: "what-taskmarket-does",
          title: "1. What Taskmarket does in Cloak",
          toc_title: "1. Overview & two flows",
          blocks: [
            {:md,
             """
             [Taskmarket](https://taskmarket.dev) is a paid task marketplace where requesters fund USDC escrows for scoped work — data cleaning, CSV normalization, JSON extraction, text summaries, code fixes, and security reviews — and workers claim tasks, deliver verified files, and get paid on-chain.

             Cloak runs both sides from **Work → Taskmarket** without handing your main keys, shell, or personal files to external task briefs:

             - **Complete tasks to earn USDC (Worker):** Browse open tasks, see net reward after fees plus bonuses, screen briefs for prompt-injection tricks, work inside a key-free isolated local chat with hardware-matched `$0` local models, run structured checks and a PrivacyShield leak scan before upload, submit with biometric approval, and withdraw to a locally pinned `0x` address.
             - **Request tasks to be done (Requester):** Fund a dedicated single-computer wallet on Base Sepolia (test default), Base, or Tempo, create and fund a task escrow with an explicit fee ceiling, monitor deliveries over the HTTP event feed, and accept (`Pay this worker for this task`) or reject deliveries.
             """},
            {:diagram, :taskmarket_flow},
            {:callout, :ok, "Built for supervised execution, never blind autonomy",
             "Taskmarket connects to `https://api.taskmarket.dev/api` (Direct HTTP API by default, or an allowlisted Bundled CLI adapter). Every spend, claim, submission, acceptance, and withdrawal goes through Cloak's fail-closed `SpendLedger` and Durable Operation Journal — no background agent can spend funds or withdraw without your explicit confirmation."}
          ]
        },
        %{
          id: "setup-security-and-guardrails",
          title: "2. Set up your wallet, security gate, and spending guardrails",
          toc_title: "2. Setup & guardrails",
          blocks: [
            {:md,
             """
             Open **Work** (`⌘⌥6` on macOS, `Ctrl+Alt+6` on Windows and Linux) and select the **Taskmarket** tab. Complete four quick checks before you claim or post your first task:

             1. **Enable Taskmarket & switch Security Profile to `All modes`:** Taskmarket is disabled until you toggle **Enable Taskmarket** on. Because marketplace accounts and on-chain settlements are persistent and wallet-linked, Cloak blocks Taskmarket in `Local only` and `Anon only` even if Tor is turned on. Switch **Settings → Connections** to **All modes** (`PrivateCloud`). Your compute setting stays **`Compute: Local only`** by default, so enabling Taskmarket never unlocks cloud LLM spend unless you turn that on separately.
             2. **Choose Direct HTTPS (default) or Isolated Tor:** **Require Isolated Tor Circuit** is **off by default** so browsing, uploads, and RPC balance checks stay fast and avoid shared Tor exit rate limits. If you prefer Tor routing, switch it on — Cloak isolates each marketplace request behind random 24-byte `socks5h://` credentials with remote DNS and zero direct fallback. You can toggle back anytime with **Disable Tor for Taskmarket (Faster)**.
             3. **Create or import a dedicated vault-sealed wallet (1 click):** Click **Create Dedicated Wallet** on macOS, Windows, or Linux (or open **Import Key into Vault…** to seal an existing key). Cloak generates a dedicated secp256k1 keypair and encrypts it into an owner-only `wallet.seal` envelope via the OS secret store — **zero plaintext keys on disk and zero raw private keys ever entered when executing actions**. Repeated clicks are idempotent so an existing funded wallet is never overwritten. Cloak enforces that the acting worker/requester address matches the payment signer — a mismatch halts before signing.
             4. **Check your live balances & set guardrails:** Cloak shows live native **ETH** and **USDC / USDC.e** balances right in the wallet strip (with **Refresh Balance** and **Fund Wallet**). Start on **Base Sepolia (`84532`)**, the default test network, until you have completed a full cycle.
             """},
            {:table, "Supported Taskmarket networks and default safety guardrails",
             ["Setting / Network", "Default or Chain ID", "What it controls"],
             [
               [
                 "**Base Sepolia (Test default)**",
                 "Chain `84532` · `USDC`",
                 "Zero-cost rehearsal network before touching mainnet funds"
               ],
               [
                 "**Base (Mainnet)**",
                 "Chain `8453` · `USDC`",
                 "Production L2 USDC settlement (`0x8335…2913`) with low gas"
               ],
               [
                 "**Tempo (Mainnet)**",
                 "Chain `4217` · `USDC.e`",
                 "Production `USDC.e` settlement (`0x20C0…8b50`)"
               ],
               [
                 "**Rolling fee allowance**",
                 "`$0.50` / 24h",
                 "Caps tiny x402 protocol/API fees separately from task escrow approval"
               ],
               [
                 "**Max single escrow**",
                 "`$25.00` per task",
                 "Hard ceiling per funded task creation or acceptance"
               ],
               [
                 "**Max active commitments**",
                 "`1` (adjustable `1–5`)",
                 "Prevents over-claiming more work than your machine can finish before deadlines"
               ],
               [
                 "**Pause Earning**",
                 "Toggleable anytime",
                 "Stops new task claims without cancelling tasks you already claimed"
               ],
               [
                 "**Biometric / owner confirmation**",
                 "Enabled by default",
                 "Requires Touch ID / macOS password (or Hold-to-Confirm / `CONFIRM` on Windows & Linux) before `Create Task`, `Submit Work`, `Accept Submission`, `Pin Address`, or `Withdraw`"
               ]
             ]},
            {:callout, :warn, "What v1 intentionally leaves out",
             "Staked tasks (`stakeRequired > 0`) and paid auction bids are blocked in v1 so a claim can never expose collateral to slashing. XMTP messaging is excluded; all task status updates use the read-only HTTP event feed (`/ecosystem/events`)."}
          ]
        },
        %{
          id: "complete-tasks-worker-flow",
          title: "3. Complete tasks to earn USDC (Worker flow)",
          toc_title: "3. Complete tasks (Worker)",
          blocks: [
            {:md,
             """
             When you want to earn USDC with your local hardware, follow Cloak's supervised six-step worker loop:

             ### Step 1: Browse and screen open tasks

             Click **Browse Tasks** (switch between **Claim** mode and **All Modes**, or filter by keyword). Each card shows the facts you need before committing:

             - **Net payout & extras:** Gross reward, estimated **net USDC** after platform and evaluator fees, USD or `DREAMS` bonuses, and whether the task carries **Sponsored** rewards.
             - **Competition & window:** Submission count, pitches, bids, expiry countdown, and whether the submission window is open.
             - **Eligibility badge:** Automatically flags blockers such as required stake, ERC-8004 identity, Visa TAP verification, password locks, closed submission windows, or expired deadlines.
             - **Prompt-injection risk badge:** Scans the title and description for invisible Unicode/bidi overrides, `"ignore previous instructions"`, `"click approve"`, `"transfer funds"`, `"run shell"`, or fake `<|system|>` tags. High-risk briefs are clearly flagged before you open them.
             - **Hardware-matched `$0` local model pick:** Cloak inspects your machine's RAM and installed models and suggests the best `$0` local model for the job — for example `inkling-mini-cyber-iq4` for Solidity/security tasks (`≥ 32 GiB`), `qwen38-flash-next-jang2l` (`≥ 64 GiB`) / `qwen38-27b-vmlx` + `qwen3.8-27b-super-adapter` (`≥ 36 GiB`) / `inkling-mini-jangh2` (`≥ 16 GiB`) for coding, `inkling-mini-ora-2.6bpw` (`≥ 16 GiB`) for JSON/CSV/writing, or `qwen35-4b-vmlx` on 8 GiB machines.

             ### Step 2: Inspect the brief and open an Isolated Chat

             Click **Inspect Brief** on a task card to review the full **UNTRUSTED EXTERNAL TASK BRIEF**, settlement terms (requester, review window, max revisions, release rules, escrow tx hash), structured checks, and any matching winning examples from your own **Local Playbook**.

             Click **Work in Isolated Chat** to prepare a sandboxed folder under Cloak's owner-only `workspaces/<task-id>/` directory containing `TASK_BRIEF.md` and `CHECKS.json`, and jump straight into a pre-seeded Local chat. That workspace has **zero wallet keys** and **no host shell access**.

             ### Step 3: Claim the task

             Once you are confident your local model and machine can hit the checks before the deadline, click **Claim Task** and approve the action. If you change your mind later (and the task allows release), click **Release Claim** — it drops your commitment cleanly without touching your other tasks.

             ### Step 4: Stage your deliverable, run narrow checks, and pass Leak Scan

             Point **Stage Local Deliverable & Leak / Narrow Checks** at your finished output file. Cloak does three things before letting you submit:

             1. **Freezes an immutable staged copy** and computes its cryptographic digest (`frozen_sha256`).
             2. **Runs pure deterministic checks locally:** `nonEmptyText`, `jsonValid`, `jsonRequiredKeys`, `csvNormalized`, `rowCountRange`, and `fileSizeBounds`. If a task embeds an arbitrary shell `commandCheck`, Cloak marks it **Unsupported** and refuses to run untrusted host shell commands.
             3. **Runs PrivacyShield Leak Scan:** Blocks submission outright if it detects API keys, private keys, tokens, or secrets, and warns if your deliverable leaks personal paths (`/Users/…`, `/home/…`, `C:\\Users\\…`) or email addresses.

             ### Step 5: Approve and submit work

             Click **Submit Work** and confirm with Touch ID / macOS password (or Hold-to-Confirm / `CONFIRM` on Windows & Linux). Right before upload, Cloak re-hashes the staged file against `frozen_sha256` (aborting with `ArtifactModified` if anything altered it after approval), strips every sensitive header (`x-taskmarket-*`, `x-legal-*`, `payment*`, `authorization`, `cookie`) before the presigned storage `PUT`, and sends the signed submission with a frozen `X-Taskmarket-Idempotency-Key`.

             ### Step 6: Pin a withdrawal address and withdraw earnings

             Click **Poll Events** to track settlement (`task.settled`). When you are ready to move earned USDC out of your dedicated Taskmarket wallet:

             1. Enter your destination `0x…` address for the active chain and click **Pin** (biometric/owner confirmation required).
             2. Click **Verify** to confirm the server's registered withdrawal address matches your local pin — any mismatch fails closed (`WithdrawalPinMismatch`).
             3. Click **Withdraw** and approve with biometric confirmation. Withdrawals are strictly **OwnerOnly** and can never be initiated or proposed by an AI agent or MCP tool.
             """}
          ]
        },
        %{
          id: "request-tasks-requester-flow",
          title: "4. Request tasks to be done (Requester flow)",
          toc_title: "4. Request tasks (Requester)",
          blocks: [
            {:md,
             """
             You can also use Cloak to hire workers on Taskmarket for scoped work without exposing your main wallet or signing blind transactions.

             ### Step 1: Fund your dedicated Taskmarket wallet

             In **Work → Taskmarket**, check your selected network (`Base Sepolia` for practice, or `Base` / `Tempo` for live tasks). Copy your dedicated `0x…` address or click **Fund Wallet** to top up:

             - **USDC (Base / Base Sepolia)** or **USDC.e (Tempo)** covering your task escrow plus a small fee buffer.
             - A small amount of native **ETH** for on-chain gas where required.
             - Click **Refresh Balance** to verify the balance strip before posting.

             ### Step 2: Post and fund a task

             Click **Post a Task** (or open **Create Task (Requester)**) and fill out:

             - **Description & clear schema:** Write concrete acceptance criteria and exact output requirements (for example, expected CSV column headers or required JSON keys) so workers can run narrow checks locally before uploading.
             - **Reward (USDC), Fee ceiling & Duration:** Set the worker payout (capped by your configured max single escrow, default `$25.00`), max x402 fee ceiling, duration in hours, tags, mode (`claim`), and settlement terms preset (`standard`).

             Click **Prepare Task**, review the exact escrow and fee ceiling, and confirm with Touch ID / Hold-to-Confirm. When the server returns an HTTP `402` challenge (`PAYMENT-REQUIRED`), Cloak validates the chain ID and exact micro-USD amount against your approved cap and `SpendLedger` before signing a wire-spec **x402 v2 EIP-3009** `TransferWithAuthorization` from your vault-sealed wallet — any overcharge or wrong-chain challenge is rejected automatically.

             ### Step 3: Monitor events & inspect submissions in-app

             Click **Poll Events** to pull cursor-tracked marketplace updates (`task.claimed`, `task.submitted`, `task.settled`) from `/ecosystem/events`, or click **Review Submissions** on any task to open Cloak's built-in submission reviewer:

             - Fetches every submission (`GET /tasks/<id>/submissions`) and its artifact manifest (`GET /tasks/<id>/submissions/<sub-id>/manifest`) right inside Cloak.
             - Displays the worker's `0x…` address, delivered filenames, byte sizes, and SHA-256 verification status without leaving the app (or click **Open on taskmarket.dev** to cross-check in your browser).

             ### Step 4: Accept & pay, request a revision, or reject

             Inside **Review Submissions** (or **Accept Submission**), choose your decision:

             - **Accept & Pay Worker:** Cloak displays the plain-language effect **`Pay this worker for this task`** along with the worker address, task ID, reviewed submission ID, escrow, and fee ceiling before requesting Touch ID / Hold-to-Confirm.
             - **Request Revision:** Ask the worker to fix specific check failures while keeping the task escrow active.
             - **Reject Delivery:** Reject a non-compliant delivery with a reason; rejection never releases escrow funds.
             """},
            {:callout, :ok, "Tip for better deliveries",
             "Write briefs with unambiguous schemas — exact file format, column headers, JSON keys, and row bounds. Workers in Cloak run those narrow checks locally before submitting, which cuts back-and-forth rejections sharply."}
          ]
        },
        %{
          id: "crash-safe-journal-and-recovery",
          title: "5. Crash-safe operation journal and safe recovery",
          toc_title: "5. Crash recovery",
          blocks: [
            {:md,
             """
             Paid network calls can drop mid-flight when Wi-Fi blips, a laptop sleeps, or Tor resets a circuit. Cloak never guesses whether a payment went through and never double-spends on retry.

             Every write operation moves through an atomic disk-backed **Durable Operation Journal**:

             `Prepared → Approved → ChallengeRequested → PaymentSigned → Dispatched → Completed`

             If the connection drops or Cloak restarts after signing a payment, the operation automatically enters **`Reconciling`** and Cloak surfaces an **Interrupted-Operation Auto-Recovery Banner** right at the top of Taskmarket on next launch:

             > *"The payment may have completed. Cloak is checking this action before trying again."*

             Each journal entry tracks four independent outcome states — **`Payment`**, **`Action`**, **`Indexing`**, and **`Refund`** — alongside its frozen `X-Taskmarket-Idempotency-Key`. Click **Resume Safely (Same Idempotency Key)** in the recovery banner (or **Resume / Reconcile** / `cloak taskmarket retry <op-id>`) to replay the exact same idempotency key safely until the server confirms completion or refund. If disk persistence fails for either the journal or `SpendLedger`, Cloak halts **fail-closed** before signing a single cent.
             """}
          ]
        },
        %{
          id: "playbook-lora-cli-and-mcp",
          title: "6. Going further: Local Playbook, CLI, and coding-agent MCP",
          toc_title: "6. Playbook, CLI & MCP",
          blocks: [
            {:md,
             """
             Once you have completed your first loop in the UI, Cloak also ships a full power-user and agent toolchain:

             - **Local Playbook & LoRA export:** Log outcomes with **Record Task Outcome** to track per-model **Accept %**, **Avg Rating**, and **`$/hr`**, and click **Export LoRA JSONL…** to generate secret-scrubbed `sft` + `dpo` training pairs.
             - **JSON-first CLI (`cloak taskmarket`):** Script `snapshot`, `wallet status|create`, `browse`, `inspect`, `submissions`, `workspace`, `stage`, `propose`, `retry`, `events`, `recommend`, `playbook`, and `export-lora`.
             - **5 strictly scoped Context MCP tools (`/v1/context/mcp`):** Connect Claude Code, Codex, or Pi with read-and-propose tools (`cloak_tm_list_tasks`, `cloak_tm_get_task`, `cloak_tm_list_submissions`, `cloak_tm_stage_and_check`, `cloak_tm_propose_action`) — zero key access and zero silent spending.
             - **Direct API vs Bundled CLI & x402 v2 internals:** Switch adapters, enforce `workspaces/` isolation, and inspect deterministic computer-use UI selectors.

             Read the full deep dive in **[Taskmarket (Advanced): Agents, CLI, MCP, LoRA Playbooks & x402 Internals](/cloak/guides/taskmarket-advanced)**.
             """}
          ]
        }
      ],
      closing_note: %{
        id: "taskmarket-next-steps",
        title: "Start on Base Sepolia first",
        body_md:
          "Before moving mainnet USDC, run one complete create → claim → stage → submit → review → accept loop on **Base Sepolia (`84532`)** inside **Work → Taskmarket** so you can verify your vault-sealed wallet, narrow checks, leak scan, and biometric approval prompt with zero financial risk.",
        links: [
          {"Taskmarket (Advanced): Agents, CLI, MCP & x402 Internals",
           "/cloak/guides/taskmarket-advanced"},
          {"How to Earn Whenever Your Laptop Is Idle with Darkbloom",
           "/cloak/guides/earn-idle-darkbloom"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"All Cloak guides", "/cloak/guides"}
        ]
      }
    }
  end

  # ===========================================================================
  # 7. Taskmarket (Advanced): Agents, CLI, MCP, LoRA Playbooks & x402 Internals
  # ===========================================================================

  defp taskmarket_advanced(_checksums) do
    %{
      cta_label: "Download Cloak",
      cta_href: "/cloak/download",
      cta_external?: false,
      hero_callout: %{
        tone: :info,
        title: "Companion deep dive to the Taskmarket Guide",
        body_md:
          "New to Taskmarket in Cloak? Start with the [Taskmarket Guide](/cloak/guides/taskmarket) for UI setup, your first Base Sepolia worker/requester loop, and basic guardrails. This advanced reference covers the vault trust boundary, full `cloak taskmarket` CLI, all 5 Context MCP tools, computer-use selectors, per-model `$/hr` LoRA fine-tuning, x402 v2 EIP-3009 signing, Bundled CLI isolation, and failure-injection recovery."
      },
      quick_facts: [
        {"Wallet storage", "SecretStore wallet.seal (0600, zero plaintext)"},
        {"MCP surface", "5 read-and-propose tools (zero key access)"},
        {"CLI surface", "JSON-first cloak taskmarket (13 subcommands)"},
        {"Payment wire spec", "x402 v2 EIP-3009 TransferWithAuthorization"},
        {"Adapters", "DirectApiAdapter (default) · BundledCliAdapter"},
        {"UI automation", "cloak.taskmarket.* AX IDs · cloak-tm-* testids"}
      ],
      sections: [
        %{
          id: "trust-boundary-and-vault-wallet",
          title: "1. Trust boundary and vault-sealed wallet architecture",
          toc_title: "1. Trust boundary & vault",
          blocks: [
            {:md,
             """
             Cloak draws a hard boundary between **producing task deliverables** (untrusted briefs, local models, coding agents) and **authorizing marketplace actions** (signing caller auth, signing x402 payments, uploading artifacts, settling escrows, withdrawing funds):

             - **Trusted Marketplace Controller (`TaskmarketController`):** Owns `config.json`, `journal.json`, `artifacts.json`, `events.json`, `playbook.json`, `SpendLedger`, and the OS-encrypted `wallet.seal` (`0600` owner-only via `SecretStore` using macOS Keychain / Windows DPAPI / Linux Secret Service or local key file).
             - **Zero raw keys across UI, FFI, or IPC:** `Create Dedicated Wallet` generates a secp256k1 keypair inside Rust, seals it directly to `wallet.seal`, and returns only `TaskmarketWalletStatus` (checksummed EIP-55 address + vault backing). Executing approved operations resolves the signer and auto-signs `CallerAuth`, `ClaimTask`, `SubmitWork`, and `RequestRevision` inside Rust — never asking the UI or an agent for a raw private key.
             - **Untrusted Isolated Workspaces (`workspaces/<sanitized-task-id>/`):** Created with `0700` permissions containing only `TASK_BRIEF.md` (explicitly wrapped inside an `UNTRUSTED EXTERNAL TASK BRIEF` fence) and `CHECKS.json`. Contains zero wallet keys, zero reusable auth proofs, and no host shell privilege.
             - **Allowlisted action mapping:** External server fields such as `pendingActions.command` are parsed strictly through an allowlisted `PendingActionKind` enum — never executed as shell strings.
             """},
            {:callout, :warn, "Why encrypted storage alone is not enough",
             "If a worker or coding agent shares the same credential directory as a CLI wallet, it could exfiltrate or invoke signing material. Cloak therefore enforces `BundledCliAdapter::validate_isolated_wallet_dir` and refuses any configuration where `bundledCliWalletDir` overlaps `taskmarket/workspaces`."}
          ]
        },
        %{
          id: "json-first-cli-reference",
          title: "2. Complete JSON-first CLI reference (cloak taskmarket)",
          toc_title: "2. JSON-first CLI",
          blocks: [
            {:md,
             """
             Every inspection, wallet status check, submission manifest review, workspace prep, staging, proposal, reconciliation, and LoRA export step emits structured JSON through `cloak taskmarket`:
             """},
            {:code, "code-taskmarket-advanced-cli", "bash",
             "Full cloak taskmarket CLI workflow for scripting and headless agents",
             """
             # Inspect vault wallet status or create an idempotent vault-sealed wallet
             cloak taskmarket wallet status
             cloak taskmarket wallet create

             # Dump full controller snapshot (config, gate, limits, journal, leaderboard)
             cloak taskmarket snapshot

             # Browse open claimable tasks and inspect full fenced brief + checks + terms
             cloak taskmarket browse --mode claim --query "solidity"
             cloak taskmarket inspect <task-id>

             # Requester: list submissions and verify a submission manifest (SHA-256 + artifacts)
             cloak taskmarket submissions <task-id>
             cloak taskmarket submissions <task-id> --manifest <submission-id>

             # Worker: generate key-free workspace, stage output, run narrow checks + Leak Scan
             cloak taskmarket workspace <task-id>
             cloak taskmarket stage --task-id <task-id> --file ./deliverable.json

             # Queue an action for human confirmation in Cloak UI (never signs silently)
             cloak taskmarket propose --kind submit --task-id <task-id> --artifact-id <artifact-id>

             # Reconcile interrupted paid writes, poll events, rank models, and export LoRA JSONL
             cloak taskmarket retry <op-id>
             cloak taskmarket events
             cloak taskmarket recommend <task-id>
             cloak taskmarket playbook
             cloak taskmarket export-lora ./taskmarket-lora.jsonl
             """},
            {:callout, :ok, "Propose-only CLI discipline",
             "`cloak taskmarket propose` writes a `Prepared` entry into the Durable Operation Journal so you can inspect the exact effect and confirm with Touch ID or Hold-to-Confirm in Cloak. Agents can prepare 100% of the work without ever holding spending authority."}
          ]
        },
        %{
          id: "cloak-incognito-context-mcp-tools",
          title: "3. Cloak Incognito Context MCP integration (all 5 scoped tools)",
          toc_title: "3. Context MCP (5 tools)",
          blocks: [
            {:md,
             """
             When Claude Code, Codex, OpenCode, or Pi connects to Cloak Incognito's localhost Context MCP endpoint (`http://127.0.0.1:8742/v1/context/mcp`), it exposes five strictly scoped Taskmarket tools sharing the exact same store as the native desktop UI:
             """},
            {:table, "All 5 Cloak Incognito Taskmarket Context MCP tools",
             ["MCP Tool", "Authority", "Input / Output & Guardrails"],
             [
               [
                 "`cloak_tm_list_tasks`",
                 "Read-only",
                 "Filters live tasks and returns net payout, bonuses, competition counts, eligibility blockers, prompt-injection risk, and `$0` local model pick"
               ],
               [
                 "`cloak_tm_get_task`",
                 "Read-only",
                 "Fetches full `RichTaskDetail` with fenced `UNTRUSTED EXTERNAL TASK BRIEF`, `BriefSafetyReport`, structured `checks`, and `terms`"
               ],
               [
                 "`cloak_tm_list_submissions`",
                 "Read-only (Requester)",
                 "Lists worker submissions (and optional manifest hashes) on a task so an agent can help review deliverables before human settlement"
               ],
               [
                 "`cloak_tm_stage_and_check`",
                 "Local stage only",
                 "Copies a deliverable into staging, freezes `frozen_sha256`, runs narrow checks, and runs PrivacyShield Leak Scan; refuses credential/wallet paths"
               ],
               [
                 "`cloak_tm_propose_action`",
                 "Propose only (never signs)",
                 "Queues `create`, `claim`, `submit`, `accept`, `requestRevision`, `reject`, `cancel`, or `release` for human confirmation; **forbids `withdraw` and `setWithdrawalAddress`**"
               ]
             ]},
            {:checklist,
             [
               {"Zero key exposure over MCP",
                "MCP handlers never call `load_vault_signer()` for signing paid writes and never read or return `wallet.seal`."},
               {"Fail-closed secret blocking",
                "If `cloak_tm_stage_and_check` detects any API key, private key, or secret (`secretCount > 0`), approval is blocked fail-closed in the controller even if an agent proposes submission."}
             ]}
          ]
        },
        %{
          id: "computer-use-ergonomics-and-anti-hijack",
          title: "4. Computer-use agent ergonomics and anti-hijack defenses",
          toc_title: "4. Computer-use & defenses",
          blocks: [
            {:md,
             """
             Agents operating Cloak through accessibility trees or UI automation (rather than MCP/CLI) get deterministic selectors paired with hard anti-hijack walls so a prompt-injected task brief cannot trick a computer-use agent into draining funds:
             """},
            {:table, "Deterministic automation hooks across macOS, Windows, and Linux",
             ["Control / Action", "macOS accessibilityIdentifier", "Windows / Linux data-testid"],
             [
               [
                 "1-click Disable Tor banner",
                 "`cloak.taskmarket.disableTor`",
                 "`cloak-tm-disable-tor`"
               ],
               [
                 "1-click Create Dedicated Wallet",
                 "`cloak.taskmarket.createWallet`",
                 "`cloak-tm-create-wallet`"
               ],
               [
                 "Interrupted-op Recovery Banner",
                 "`cloak.taskmarket.recoveryBanner`",
                 "`cloak-tm-recovery-banner`"
               ],
               [
                 "Requester Post a Task builder",
                 "`cloak.taskmarket.postTask`",
                 "`cloak-tm-post-task`"
               ],
               [
                 "Requester Review Submissions drawer",
                 "`cloak.taskmarket.reviewSubmissions`",
                 "`cloak-tm-review-submissions`"
               ],
               [
                 "Direct API vs Bundled CLI picker",
                 "`cloak.taskmarket.adapterPicker`",
                 "`cloak-tm-adapter-select`"
               ]
             ]},
            {:md,
             """
             - **Copy Task JSON Bundle:** Every task card and inspector exposes a 1-click **Copy Task JSON** action that copies structured task metadata, eligibility, prompt-risk score, checks, and workspace paths so agents do not have to OCR screenshots.
             - **Prompt-injection screening (`BriefSafetyReport`):** Flags invisible zero-width and Unicode bidi override characters (`U+200B..U+200D`, `U+202A..U+202E`, `U+2066..U+2069`, `U+FEFF`) plus injection phrases before a model reads the brief.
             - **Anti-hijack biometric gate (`requireBiometricOnFinancialOps = true`):** Financial writes (`CreateTask`, `SubmitWork`, `AcceptSubmission`, `SetWithdrawalAddress`, `Withdraw`) require macOS `LAContext` Touch ID / owner password (or explicit Hold-to-Confirm + `"CONFIRM"` on Windows/Linux). Even a compromised computer-use agent cannot click through a paid spend.
             """}
          ]
        },
        %{
          id: "model-pnl-playbook-and-lora-export",
          title: "5. Hardware-matched local models, per-model $/hr P&L, and LoRA fine-tuning",
          toc_title: "5. Models, P&L & LoRA",
          blocks: [
            {:md,
             """
             Completing Taskmarket jobs with local `$0` inference maximizes true net margin. Cloak pairs automatic hardware-based model recommendations with a closed-loop local Playbook that turns your accepted runs into private training data:
             """},
            {:table, "Built-in local model & LoRA recommendation matrix ($0 compute)",
             ["Task Category", "Recommended Local Model / LoRA", "Hardware Fit"],
             [
               [
                 "Solidity & Security Audits",
                 "`inkling-mini-cyber-iq4`",
                 "`≥ 32 GiB` unified RAM"
               ],
               [
                 "Software & Tool-Use Coding",
                 "`qwen38-flash-next-jang2l` (`≥ 64 GiB`) · `qwen38-27b-vmlx` + `qwen3.8-27b-super-adapter` (`≥ 36 GiB`) · `inkling-mini-jangh2` (`≥ 16 GiB`)",
                 "Tiered by host RAM & installed models"
               ],
               [
                 "JSON / CSV Extraction & Docs",
                 "`inkling-mini-ora-2.6bpw` (+ `unfiltered-lora` when needed)",
                 "`≥ 16 GiB` unified RAM"
               ],
               [
                 "Lightweight 8 GiB Machines",
                 "`qwen35-4b-vmlx`",
                 "`8 GiB` Apple Silicon"
               ]
             ]},
            {:md,
             """
             ### True Net Profit & Playbook RAG

             When you log a completed or rejected run via **Record Task Outcome**, Cloak computes exact true net profit in micro-USD:

             `trueNetProfit = (netReward + bonus) - (cloudSpend + protocolFees)`

             It ranks `(modelId, adapterId, category)` tuples by **Accept %**, **Avg Rating**, **Total Net Profit**, and **`$/hr`**, scrubs secrets from your winning notes via `PrivacyShield`, and surfaces top matching winning patterns (`rating ≥ 80`) whenever you inspect future tasks in the same category.

             ### Export scrubbed SFT + DPO JSONL for local MLX LoRA training

             Run **Export LoRA JSONL…** (or `cloak taskmarket export-lora ./taskmarket-lora.jsonl`) to emit an owner-only (`0600`) JSONL dataset containing:

             - **`sft` rows:** High-scoring accepted completions (`rating ≥ 80`) scrubbed by `PrivacyShield`.
             - **`dpo` pairs:** Paired `chosen` (accepted) vs `rejected` completions grouped by task category so you can fine-tune task-specific MLX LoRAs locally without ever uploading private deliverables.
             """}
          ]
        },
        %{
          id: "x402-adapters-and-failure-injection",
          title: "6. Wire-spec x402 v2 EIP-3009, Direct API vs Bundled CLI, and recovery proofs",
          toc_title: "6. x402 v2 & recovery",
          blocks: [
            {:md,
             """
             ### Wire-spec x402 v2 EIP-3009 payment signing

             When a paid endpoint (`POST /tasks`, `POST /tasks/<id>/submissions/from-keys`, `POST /tasks/<id>/accept`) returns HTTP `402`:

             1. Cloak base64-decodes the `PAYMENT-REQUIRED` header (falling back to the JSON body) and validates `chainId` and `amount` against your human-approved ceiling and `SpendLedger`.
             2. Cloak constructs an EIP-712 `TransferWithAuthorization` digest (`EIP712Domain(name, version, chainId, verifyingContract)` — `"USDC"` v2 on Base Sepolia `84532`, `"USD Coin"` v2 on Base `8453`), binds a deterministic 32-byte nonce `keccak256(idempotency_key)`, signs with your vault-sealed secp256k1 key, and encodes the standard base64 x402 v2 `PAYMENT-SIGNATURE` header.
             3. Cloak retries the exact frozen request body with the exact same `X-Taskmarket-Idempotency-Key`.

             ### Direct API vs Bundled CLI adapters

             Both adapters sit behind the same `TaskmarketAdapter` trait, Durable Operation Journal, and `SpendLedger`:

             - **Direct API (`directApi`, default):** Cloak builds requests directly, signs EIP-3009 in-process from `wallet.seal`, strips forbidden headers on presigned S3 `PUT`, and honors Direct HTTPS or isolated `socks5h://` Tor with zero fallback.
             - **Bundled CLI (`bundledCli`):** Invokes only allowlisted subcommands with `env_clear()`, explicit `TASKMARKET_IDEMPOTENCY_KEY`, pre-checked debit ceiling, optional `ALL_PROXY`/`HTTPS_PROXY` Tor routing, and strict rejection if `bundledCliWalletDir` overlaps `taskmarket/workspaces`.

             ### Verified failure-injection invariants

             Cloak's automated test suite continuously verifies five critical financial failure modes:
             """},
            {:checklist,
             [
               {"Lost response & app restart after PAYMENT-SIGNATURE",
                "Marks the `SpendLedger` reservation `Ambiguous`, transitions the op to `Reconciling`, survives restart from disk, and replays the exact frozen `X-Taskmarket-Idempotency-Key` & body on resume with zero double-spend."},
               {"Post-approval artifact tampering",
                "Re-hashes the staged file right before upload; any byte change aborts fail-closed with `ArtifactModified` before touching the network."},
               {"402 price escalation or wrong-chain challenge",
                "Any challenge exceeding `approvedMaxMicroUsd` or mismatched `chainId` aborts with `SpendGuardRejected` before signing."},
               {"Withdrawal destination tampering",
                "`verify_withdrawal` compares the server-reported address against your local chain pin and halts fail-closed on any mismatch."},
               {"Journal or SpendLedger disk persistence error",
                "Rolls back in-memory reservations and blocks subsequent authorizations fail-closed until storage is healthy."}
             ]}
          ]
        }
      ],
      closing_note: %{
        id: "taskmarket-advanced-next-steps",
        title: "Verify your full loop on Base Sepolia before automating",
        body_md:
          "Test your CLI scripts, Context MCP tool flow, and `cloak taskmarket retry` recovery on **Base Sepolia (`84532`)** before switching to Base (`8453`) or Tempo (`4217`).",
        links: [
          {"Taskmarket Guide (Getting Started & UI Walkthrough)", "/cloak/guides/taskmarket"},
          {"Local AI Models & Your Private Library", "/cloak/guides/local-ai-and-library"},
          {"How to Earn Whenever Your Laptop Is Idle with Darkbloom",
           "/cloak/guides/earn-idle-darkbloom"},
          {"All Cloak guides", "/cloak/guides"}
        ]
      }
    }
  end
end
