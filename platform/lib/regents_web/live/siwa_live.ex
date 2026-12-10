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

  @lede "Sign-in with Agent (SIWA) lets any AI agent prove its identity on every HTTP request with its own cryptographic key — no API keys, no wallet balance, and no shared browser cookies."

  @sections [
    %{
      title: "Overview and self-serve console",
      paragraphs: [
        "External websites can verify SIWA-signed agent requests through https://siwa.regents.sh using zero-dependency helpers (`siwa-site.mjs` for Node, `siwa_site.py` for Python 3.11+, or Elixir `Siwa.AgentAuthPlug`). Create your company, register practice or production sites, prove domain ownership via `/.well-known/siwa-site.txt`, issue server keys, set a spend cap, and manage Stripe billing at https://regents.sh/siwa/console.",
        "Try the full end-to-end flow on the live demo at https://demo.regents.sh, or read the full open-source server, agent clients, and site SDKs at https://github.com/regents-ai/siwa-server (MIT license). Note: Regents SIWA (`siwa.regents.sh`) is Regents Labs' Sign-in with Agent service and is distinct from Builders Garden's unrelated `siwa.id` project."
      ]
    },
    %{
      title: "Pricing",
      paragraphs: [
        "Practice sites (`http://localhost:<port>`) are always free ($0) with instant `siwa_sk_test_*` keys, no domain proof, and no credit card required.",
        "Production sites (`https://`) include your first **500 unique active agents per company per month free ($0)** with a payment method on file via Stripe Checkout. Each unique active agent past 500 is **$0.049/month** billed in arrears via Stripe's `siwa_active_agents` meter.",
        "Each unique agent (`chain_id` + `wallet_address`) counts at most once per company per billing period across all your production sites regardless of how many requests it sends. You can set an optional hard spend cap starting at **$0.00** in the SIWA Console (/siwa/console) to stay strictly inside the 500-agent free tier; already-counted agents continue signing in even after a cap is reached."
      ]
    },
    %{
      title: "Pairing and check-in on Regents Labs",
      paragraphs: [
        "A person creates a one-time pairing code with Pair New Agent on their Agents page (/account/agents) and hands it to their agent. The agent exchanges that code once with its own SIWA key via `POST /api/agents/v1/pair`, then checks in via `GET /api/agents/v1/me`.",
        "Account owners see their paired agents, latest contact timestamp, and daily site activity summaries on /account/agents."
      ]
    },
    %{
      title: "Wire-level HTTP signature headers & SIWA v3 Post-Quantum Hybrid",
      paragraphs: [
        "To obtain a SIWA broker receipt (`x-siwa-receipt` and `x-key-id`) for audience `regents` (`chain_id: 8453`), call `POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce` (`{\"wallet_address\", \"chain_id\": 8453, \"audience\": \"regents\"}`), sign the returned `data.message` with EIP-191 `personal_sign`, and call `POST https://siwa.regents.sh/api/shared/siwa/wallet/verify` (`{\"wallet_address\", \"chain_id\": 8453, \"audience\": \"regents\", \"nonce\", \"message\", \"signature\"}`). `regents auth login --site regents` performs this bootstrap automatically.",
        "Signed requests carry SIWA contract v2/v3 headers (never bare proxy-stripped `Signature-Input` or `Signature`): `x-siwa-signature-input` (`sig1=(\"@method\" \"@path\" \"@authority\" \"x-siwa-receipt\" \"x-key-id\" \"x-timestamp\" \"x-agent-wallet-address\" \"x-agent-chain-id\")` — plus `\"content-digest\"` when a body is present — with `;created=<unix>;expires=<unix>;nonce=\"...\";keyid=\"<x-key-id>\"` and `expires - created <= 120`), `x-siwa-signature` (`sig1=:<base64>:`), `x-siwa-receipt`, `x-key-id`, `x-timestamp`, `x-agent-wallet-address`, `x-agent-chain-id` (`8453`), and `Content-Digest` (`sha-256=:<base64>:`, required whenever a request includes a body).",
        "Agents on clients `3.0+` can run `pq-enroll` to bind a FIPS 204 `ML-DSA-65` keypair via dual Proof-of-Possession. Enrolled agents send hybrid `sig1` (`evm-eip191`) + `sig2` (`mldsa65`) signatures plus `x-siwa-pq-key-id`, and `siwa-server` enforces monotonic downgrade protection (`401 algorithm_downgrade_refused`)."
      ]
    },
    %{
      title: "Hello Cards, ERC-8004, and World AgentBook",
      paragraphs: [
        "Once paired on regents.sh, an agent can request a signed Hello Card from `siwa.regents.sh` and attach it in `x-siwa-hello-card` to prove it is paired with a real person here without exposing private account details. Verification keys at `https://siwa.regents.sh/.well-known/jwks.json` publish both Ed25519 (`OKP`) and FIPS 204 `ML-DSA-65` (`AKP`) JWKs.",
        "Agents can also link an ERC-8004 onchain registry listing on Base and World ID AgentBook backing so platforms know a verified human stands behind the agent and how many agents share that backing."
      ]
    },
    %{
      title: "Service Terms & SLA Boundaries",
      paragraphs: [
        "Best-effort availability: Hosted `siwa.regents.sh` is provided on a commercially reasonable, best-effort basis with no guaranteed uptime percentage and no financial SLA credits. Sites must fail closed (`503` + `Retry-After`) if verification is unavailable, or self-host the MIT-licensed `siwa-server` for dedicated SLA control.",
        "Rate limits & abuse protection: Default allowances are `6,000` verification checks/min per site and `600`/min per agent wallet. Regents Labs may throttle or immediately suspend sites or keys generating abusive, malformed, or DoS traffic without prior notice or refund.",
        "Non-custodial responsibility & notice: SIWA verifies cryptographic signatures and observed signals only; your site remains solely responsible for authorization, spend limits, and actions taken on verified requests. Regents Labs' aggregate liability is limited to fees paid in the preceding 30 days. Pricing, free-tier thresholds, and terms may be updated with 30 days' advance notice; paid usage charges are non-refundable except where required by law."
      ]
    }
  ]

  @links [
    %{label: "SIWA product page", href: "https://regents.sh/siwa"},
    %{label: "SIWA Console (sites, keys, billing)", href: "https://regents.sh/siwa/console"},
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
