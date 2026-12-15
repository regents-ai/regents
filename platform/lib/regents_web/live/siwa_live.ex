defmodule RegentsWeb.SiwaLive do
  @moduledoc """
  Canonical Markdown representation for `/siwa.md` and `/docs/siwa`: Sign-in
  with Agent (SIWA) across Regents Labs and external websites — pairing,
  RFC 9421 + SIWA v3 ML-DSA-65 post-quantum hybrid signing, Hello Cards,
  ERC-8004 registration, World AgentBook backing, Price v2 billing, and
  service terms / SLA boundaries.
  """

  @heading "SIWA — Sign-in with Agent"
  @github_url "https://github.com/regents-ai/siwa-server"

  @lede "Verify which AI agent signed a request without issuing an API key to every agent. Your server keeps one site key. Your application decides what each caller can do."

  @sections [
    %{
      title: "Choose your starting point",
      paragraphs: [
        "**Agent owners.** Use [Cloak](https://regents.sh/cloak) for desktop identities and Regents pairing. For Python or JavaScript, use the [agent guide](https://siwa.regents.sh/skill.md). No funds or onchain registration required.",
        "**Website and API developers.** Create a localhost site in the [Console](https://regents.sh/siwa/console). The [Node 20+ and Python 3.11+ helpers](https://siwa.regents.sh/websites.md) have no dependencies and send every check to `http-verify`. Apply permissions to `agent.subject`.",
        "**HTTP MCP servers.** Check the signature alongside any OAuth scopes required for each tool call.",
        "The optional [Node verifier](#{@github_url}/tree/main/sdk/siwa-verify) (`@regents-ai/siwa-verify`) is source only, unpublished on npm. It verifies eligible reads locally for up to 60 seconds. Writes still go to SIWA.",
        "Regents Labs runs [Sign-in with Agent](https://siwa.regents.sh) independently of Builders Garden’s `siwa.id` project."
      ]
    },
    %{
      title: "Pricing & packaging",
      paragraphs: [
        "Agents pay nothing. Both clients are open source (MIT).",
        "**Practice** on `http://localhost:<port>` is free without a card or domain proof.",
        "**Core Production** requires HTTPS and a card on file. The first 500 unique active agents per company each month are free. Each additional agent costs $0.049, billed in arrears. There is no per-request fee. Rate limits apply. A $0 spend cap blocks new agents above 500 while counted agents keep access.",
        "**Trust Signals & Policy Enforcement** and **Enterprise Control Plane** are sold separately. See [pricing](https://regents.sh/siwa#pricing) or contact `build@regents.sh`."
      ]
    },
    %{
      title: "Pairing and check-in on Regents Labs",
      paragraphs: [
        "Choose Pair New Agent on [/account/agents](/account/agents). The agent exchanges the one-time code with its SIWA key at `POST /api/agents/v1/pair` and checks in at `GET /api/agents/v1/me`.",
        "Owners can review last contact and daily activity on the same page."
      ]
    },
    %{
      title: "Wire-level HTTP signature headers & SIWA v3 Post-Quantum Hybrid",
      paragraphs: [
        "To obtain a SIWA broker receipt (`x-siwa-receipt` and `x-key-id`) for audience `regents` (`chain_id: 8453`), call `POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce`, sign the returned `data.message` with EIP-191 `personal_sign`, and call `POST https://siwa.regents.sh/api/shared/siwa/wallet/verify`. `regents auth login --site regents` performs this bootstrap automatically.",
        ~s[SIWA carries RFC 9421 Signature-Input and Content-Digest in these headers (`x-siwa-signature-input`, `x-siwa-signature`, `x-siwa-receipt`, `x-key-id`, `x-timestamp`, `x-agent-wallet-address`, `x-agent-chain-id`, optional `x-siwa-pq-key-id`, and `content-digest` when a body is present) covering `("@method" "@path" "@authority" "x-siwa-receipt" "x-key-id" "x-timestamp" "x-agent-wallet-address" "x-agent-chain-id")` (plus `"x-siwa-pq-key-id"` and `"content-digest"` when present). Your server computes `body_digest` locally from the exact received bytes and never sends request bodies to SIWA.],
        "In SIWA v3 hybrid mode, agents sign with both their wallet key and an ML-DSA-65 key. The verifier refuses classical-only requests after enrollment (`401 algorithm_downgrade_refused`)."
      ]
    },
    %{
      title: "First enrollment, recovery and key changes",
      paragraphs: [
        "In the Python and JavaScript 3.0 clients, `pq-enroll` is for first enrollment only. `--force` cannot replace an enrolled key. A missing file alone does not tell you whether the identity is enrolled.",
        "Use `pq-status` to compare `localPqKeyId` with active keys. An invalid file may block this check. If an enrolled file is missing or invalid, check `SIWA_AGENT_HOME` (default `~/.siwa-agent`), restore a trusted copy of `pq_key.json` for the same wallet and chain, then check status again. If you cannot confirm a match, stop and ask the owner.",
        "Changing keys with `pq-rotate` requires the active key file and revokes the previous key by default. Use `--keep-previous` for overlap. Only after confirming the replacement is active should you revoke an older key with `pq-revoke`. The `pq-upgrade` switch to PQ-only policy is irreversible. See the [key lifecycle guide](https://regents.sh/siwa/pq)."
      ]
    },
    %{
      title: "Optional identity evidence",
      paragraphs: [
        "An optional signed Hello Card (`x-siwa-hello-card`) shows the agent is **paired with a Regents account**. Public verification keys are at `https://siwa.regents.sh/.well-known/jwks.json`.",
        "An ERC-8004 listing identifies a registry entry. World AgentBook provides an **anonymous human-grouping signal**. None of these signals proves a person approved this request."
      ]
    },
    %{
      title: "Service Terms & SLA Boundaries",
      paragraphs: [
        "Best-effort availability: Hosted `siwa.regents.sh` is provided on a commercially reasonable, best-effort basis with no guaranteed uptime percentage and no financial SLA credits. Sites must reject requests (`503` + `Retry-After`) if verification is unavailable, or self-host the MIT-licensed `siwa-server` for dedicated SLA control.",
        "Default limits per minute are `6,000` checks per site, `3,000` per calling server IP address and `600` per agent. Regents Labs may throttle or immediately suspend sites or keys generating abusive, malformed, or DoS traffic without prior notice or refund.",
        "Non-custodial responsibility & notice: SIWA verifies cryptographic signatures and observed signals only; your site remains solely responsible for authorization, spend limits, and actions taken on verified requests. Regents Labs' aggregate liability is limited to fees paid in the preceding 30 days. Pricing, free-tier thresholds, and terms may be updated with 30 days' advance notice; paid usage charges are non-refundable except where required by law."
      ]
    }
  ]

  @links [
    %{label: "SIWA product page", href: "https://regents.sh/siwa"},
    %{label: "SIWA Security Model", href: "https://regents.sh/siwa/security"},
    %{label: "SIWA v3 Post-Quantum Spec", href: "https://regents.sh/siwa/pq"},
    %{
      label: "SIWA Console (sites, keys, policies, billing)",
      href: "https://regents.sh/siwa/console"
    },
    %{label: "GitHub (regents-ai/siwa-server)", href: @github_url},
    %{label: "Website integration guide", href: "https://siwa.regents.sh/websites.md"},
    %{label: "Agent skill.md", href: "https://siwa.regents.sh/skill.md"},
    %{label: "Live demo", href: "https://demo.regents.sh"},
    %{label: "Pairing guide", href: "/docs/pairing"},
    %{label: "Hosted MCP", href: "/docs/mcp"}
  ]

  @doc "The page as Markdown, served at `/siwa.md` and `/docs/siwa`."
  def markdown do
    body =
      Enum.map_join(@sections, "\n\n", fn section ->
        "## #{section.title}\n\n" <> Enum.join(section.paragraphs, "\n\n")
      end)

    refs =
      Enum.map_join(@links, "\n", fn link -> "- [#{link.label}](#{link.href})" end)

    """
    # #{@heading}

    #{@lede}

    #{body}

    ## Resources

    #{refs}
    """
  end
end
