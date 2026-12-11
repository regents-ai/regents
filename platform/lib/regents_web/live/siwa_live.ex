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

  @lede "Possession-based cryptographic identity for autonomous agents at the HTTP request layer — no API keys issued to agents (your server keeps one SIWA verifier key), no balance or onchain registration needed, and designed to sit beside OAuth and API keys."

  @sections [
    %{
      title: "Two paths: Cloak (agent owners) and SIWA (websites & APIs)",
      paragraphs: [
        "**Manage your agents with Cloak** (https://regents.sh/cloak): create dedicated SIWA signing identities on your desktop, pair them with your Regents account, approve scoped service actions under Cloak task grants, and pause or revoke signing at any time.",
        "**Add SIWA to your website or API** (https://regents.sh/siwa/console): verify agent-signed HTTP requests through https://siwa.regents.sh using zero-dependency helpers (`siwa-site.mjs` for Node, `siwa_site.py` for Python 3.11+) that check every request via `http-verify`, or `@regents-ai/siwa-verify` / `Regents.Siwa.LocalReadVerifier` for cryptographically verified 60-second local `secp256k1` + `ML-DSA-65` read leases with live `/api/shared/siwa/lease-state` denylist sync.",
        "Try the full end-to-end flow on the live demo at https://demo.regents.sh, review the Security Model at https://regents.sh/siwa/security and SIWA v3 PQ Spec at https://regents.sh/siwa/pq, or inspect the open-source MIT repository at https://github.com/regents-ai/siwa-server. Note: Regents SIWA (`siwa.regents.sh`) is Regents Labs' Sign-in with Agent service and is distinct from Builders Garden's `siwa.id` project."
      ]
    },
    %{
      title: "Pricing & packaging",
      paragraphs: [
        "**SIWA agent identity & client tooling** (`siwa_agent.py`, `siwa-agent.mjs`) is free and open source (MIT). Agents never pay SIWA.",
        "**Practice sites** (`http://localhost:<port>`) are always free ($0) with instant `siwa_sk_test_*` keys, no domain proof, and no credit card required.",
        "**Core Production verification** (`https://`) includes your first **500 unique active agents per company per month free ($0)** with a payment method on file via Stripe Checkout. Each unique active agent past 500 is **$0.049/month** billed in arrears via Stripe's `siwa_active_agents` meter, with an optional hard spend cap starting at **$0.00** (already-counted agents keep signing in after a cap is reached).",
        "**Trust Signals & Policy Enforcement** (World AgentBook human-grouping gates, Base ERC-8004 verification gates, SIWA v3 ML-DSA-65 policy enforcement, and per-site denylists) and **Enterprise Control Plane** (multi-region/dedicated verifiers, contractual uptime SLA, team RBAC, audit exports, and commercial self-hosting support) are packaged separately — contact `build@regents.sh`."
      ]
    },
    %{
      title: "Pairing and check-in on Regents Labs",
      paragraphs: [
        "A person creates a one-time pairing code with Pair New Agent on their Agents page (/account/agents) and hands it to their agent. The agent exchanges that code once with its own SIWA signing key via `POST /api/agents/v1/pair`, then checks in via `GET /api/agents/v1/me`.",
        "Account owners see their paired agents, latest contact timestamp, and daily site activity summaries on /account/agents."
      ]
    },
    %{
      title: "Wire-level HTTP signature headers & SIWA v3 Post-Quantum Hybrid",
      paragraphs: [
        "To obtain a SIWA broker receipt (`x-siwa-receipt` and `x-key-id`) for audience `regents` (`chain_id: 8453`), call `POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce`, sign the returned `data.message` with EIP-191 `personal_sign`, and call `POST https://siwa.regents.sh/api/shared/siwa/wallet/verify`. `regents auth login --site regents` performs this bootstrap automatically.",
        ~s[Signed requests carry RFC 9421 headers (`x-siwa-signature-input`, `x-siwa-signature`, `x-siwa-receipt`, `x-key-id`, `x-timestamp`, `x-agent-wallet-address`, `x-agent-chain-id`, optional `x-siwa-pq-key-id`, and `content-digest` when a body is present) covering `("@method" "@path" "@authority" "x-siwa-receipt" "x-key-id" "x-timestamp" "x-agent-wallet-address" "x-agent-chain-id")` (plus `"x-siwa-pq-key-id"` and `"content-digest"` when present). Your server computes `body_digest` locally from the exact received bytes and never sends request bodies to SIWA.],
        "Agents on clients `3.0+` can run `pq-enroll` to bind a FIPS 204 `ML-DSA-65` keypair via dual Proof-of-Possession, plus `pq-status`, `pq-rotate`, `pq-revoke`, and `pq-upgrade` (`hybrid_both` → `pq_only`). Enrolled agents send hybrid `sig1` + `sig2` signatures and `siwa-server` enforces monotonic downgrade protection (`401 algorithm_downgrade_refused`). Full spec: https://regents.sh/siwa/pq."
      ]
    },
    %{
      title:
        "Hello Cards, ERC-8004, and World AgentBook (Observed Evidence, Not Request Consent)",
      paragraphs: [
        "Once paired on regents.sh, an agent can request a signed Hello Card from `siwa.regents.sh` and attach it in `x-siwa-hello-card` as cryptographic evidence that it is **paired with a Regents account** (without exposing private account details, and without implying human approval of the current request). Verification keys at `https://siwa.regents.sh/.well-known/jwks.json` publish both Ed25519 (`OKP`) and FIPS 204 `ML-DSA-65` (`AKP`) JWKs.",
        "Agents can optionally link a Base ERC-8004 registry entry and World AgentBook evidence — an **anonymous human-grouping signal** showing that multiple agent signing keys accepted the same anonymous World ID human identifier (useful for one-trial-per-human limits; separate from consent to a specific operation)."
      ]
    },
    %{
      title: "Service Terms & SLA Boundaries",
      paragraphs: [
        "Best-effort availability: Hosted `siwa.regents.sh` is provided on a commercially reasonable, best-effort basis with no guaranteed uptime percentage and no financial SLA credits. Sites must fail closed (`503` + `Retry-After`) if verification is unavailable, or self-host the MIT-licensed `siwa-server` for dedicated SLA control.",
        "Rate limits & abuse protection: Default allowances are `6,000` verification checks/min per site (`siwa_keyed_site`) and `600`/min per calling IP (`siwa_http_verify`). Regents Labs may throttle or immediately suspend sites or keys generating abusive, malformed, or DoS traffic without prior notice or refund.",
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
