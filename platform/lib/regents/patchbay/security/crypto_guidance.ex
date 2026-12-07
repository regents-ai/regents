defmodule Regents.Patchbay.Security.CryptoGuidance do
  @moduledoc """
  Calm, decision-grade post-quantum and cryptographic migration guidance for
  Patchbay's live TLS probe, CBOM stack audit, and `/patchbay/validate?tab=crypto`.

  Provides:
  1. A three-tier "Do I need this today?" urgency rubric separating broken
     primitives from Harvest Now, Decrypt Later (HNDL) confidentiality risk and
     public/ephemeral endpoints that can safely plan ahead.
  2. Stack-specific migration options with explicit operational and privacy
     tradeoffs (including third-party CDN TLS termination).
  3. Exact mappings from `probe-crypto` checks and `check-crypto` findings to
     runnable `regents defend` recipes shipped in `regents-cli >= 2.0.1`.
  """

  @defend_recipes %{
    "dockerfile-openssl35-pqc-runtime" => %{
      recipe_id: "dockerfile-openssl35-pqc-runtime",
      command:
        "regents defend run --target . --recipe dockerfile-openssl35-pqc-runtime --file Dockerfile",
      summary:
        "Upgrade legacy Debian/Ubuntu runtime stages to Debian Trixie (OpenSSL 3.5+) so self-hosted TLS and Erlang/Python runtimes support X25519MLKEM768 and ML-DSA-65."
    },
    "rustls-pq-kex-preference" => %{
      recipe_id: "rustls-pq-kex-preference",
      command:
        "regents defend run --target . --recipe rustls-pq-kex-preference --file Cargo.toml",
      summary:
        "Switch rustls from ring to aws-lc-rs so Rust TLS clients and servers can negotiate hybrid X25519MLKEM768."
    },
    "tls-minimum-v13-config" => %{
      recipe_id: "tls-minimum-v13-config",
      command:
        "regents defend run --target . --recipe tls-minimum-v13-config --file <tls-config-file>",
      summary:
        "Remove TLS 1.0/1.1/1.2 downgrade paths in nginx, HAProxy, Caddy, or Elixir/Erlang :ssl configuration and enforce TLS 1.3 minimum."
    },
    "cbom-p0-broken-primitives" => %{
      recipe_id: "cbom-p0-broken-primitives",
      command:
        "regents defend run --target . --recipe cbom-p0-broken-primitives --file <source-file>",
      summary:
        "Audit source code for P0 broken cryptographic primitives (MD5, SHA-1, RC4, AES-ECB, DES/3DES, RSA-1024) and emit a clean-env Repair Record."
    }
  }

  @doc "Three-tier decision rubric answering whether a team needs to act today."
  @spec urgency_rubric() :: [map()]
  def urgency_rubric do
    [
      %{
        tier: "fix_now",
        label: "Fix now",
        timeframe: "Immediate (P0)",
        applies_to:
          "Broken classical primitives (MD5, SHA-1, RC4, AES-ECB, 3DES, RSA-1024), TLS 1.0/1.1, or PQ ClientHello middlebox drops (`pq_client_hello_intolerant`).",
        why:
          "Actively exploitable today or already breaks modern browsers and agents offering hybrid PQ ClientHellos.",
        defend_commands: [
          "regents defend run --target . --recipe cbom-p0-broken-primitives --file <source-file>",
          "regents defend run --target . --recipe tls-minimum-v13-config --file <tls-config-file>"
        ]
      },
      %{
        tier: "prepare_soon",
        label: "Prepare soon (HNDL)",
        timeframe: "Next planned infra cycle",
        applies_to:
          "Endpoints carrying multi-year secrets (private AI prompts, medical/financial/legal records, private messages, long-lived API secrets) still negotiating classical X25519 or accepting TLS 1.2 downgrades.",
        why:
          "Nothing in 256-bit ECC is broken today, but passive traffic recorded now could be decrypted years later if a cryptographically relevant quantum computer or discrete-log breakthrough arrives.",
        defend_commands: [
          "regents defend run --target . --recipe dockerfile-openssl35-pqc-runtime --file Dockerfile",
          "regents defend run --target . --recipe rustls-pq-kex-preference --file Cargo.toml",
          "regents defend run --target . --recipe tls-minimum-v13-config --file <tls-config-file>"
        ]
      },
      %{
        tier: "track_and_plan",
        label: "Track & plan",
        timeframe: "Monitor (no rush)",
        applies_to:
          "Public web pages, public read APIs, short-lived auth nonces/tokens expiring in minutes, and post-quantum X.509 leaf certificates (not yet issued by public WebPKI CAs).",
        why:
          "Short-lived or public traffic has low Harvest Now, Decrypt Later value; keep TLS 1.3 clean, track your CBOM, and wait for clean platform support instead of rushing a risky proxy cutover.",
        defend_commands: [
          "regents call patchbay_probe_crypto --scope patchbay -a url=https://<your-host> --json",
          ~s(regents call patchbay_check_crypto --scope patchbay --input '{"manifest":"<lockfile-contents>"}' --json)
        ]
      }
    ]
  end

  @doc "Stack-specific migration paths with explicit operational and privacy tradeoffs."
  @spec stack_solutions() :: [map()]
  def stack_solutions do
    [
      %{
        id: "managed_cdn_edge",
        title: "Managed PQ Edge Proxy (Cloudflare / Fastly)",
        best_for:
          "Fastest HNDL coverage if you already front your app with Cloudflare or Fastly and want zero origin proxy maintenance.",
        action:
          "Enable proxied edge TLS (Full strict), keep X25519MLKEM768 enabled, and optionally set Minimum TLS Version to 1.3 once legacy clients are checked.",
        tradeoff:
          "Requires DNS cutover, adds a hop in front of WebSockets/SSE, may need WAF tuning for agent CLIs, and the CDN terminates TLS (seeing plaintext at the edge).",
        defend_recipe_ids: []
      },
      %{
        id: "self_hosted_openssl35",
        title: "Self-Hosted Edge (OpenSSL 3.5+ / nginx / Envoy / HAProxy / Caddy)",
        best_for:
          "Services handling sensitive traffic that want end-to-end TLS termination inside their own infrastructure without a third-party MITM proxy.",
        action:
          "Move base images to Debian Trixie (OpenSSL 3.5+), list X25519MLKEM768 first in TLS 1.3 groups, and remove TLS 1.2 fallback where your clients support TLS 1.3.",
        tradeoff: "You own certificate renewal, proxy config maintenance, and OpenSSL patching.",
        defend_recipe_ids: ["dockerfile-openssl35-pqc-runtime", "tls-minimum-v13-config"]
      },
      %{
        id: "managed_paas_origin",
        title: "Wait on Managed PaaS Proxy (Fly.io / Render / Heroku)",
        best_for:
          "Public sites and ephemeral-token APIs where adding an external CDN proxy today creates more operational or privacy cost than HNDL risk.",
        action:
          "Keep direct TLS 1.3 clean, verify zero middlebox intolerance with probe-crypto, and upgrade app/container crypto libraries (OpenSSL 3.5+, cryptography >= 50, OTP 28.1+) while tracking PaaS proxy support.",
        tradeoff:
          "Wire traffic stays classical X25519 until the managed edge adds X25519MLKEM768 or you move TLS termination.",
        defend_recipe_ids: ["dockerfile-openssl35-pqc-runtime"]
      },
      %{
        id: "client_rustls_strict",
        title: "Client-Side Guardrails (rustls + aws-lc-rs + TLS 1.3 Minimum)",
        best_for:
          "CLI tools, agents, and local gateways calling PQ-ready upstreams (such as confidential AI inference APIs) so an active path attacker cannot downgrade to TLS 1.2.",
        action:
          "Replace ring with aws-lc-rs, promote X25519MLKEM768 to slot 0 in kx_groups, enforce TLS 1.3 minimum, and fail closed on classical fallback for high-sensitivity upstreams.",
        tradeoff: "Refuses legacy TLS 1.2-only endpoints unless scoped to known PQ-ready hosts.",
        defend_recipe_ids: ["rustls-pq-kex-preference", "tls-minimum-v13-config"]
      }
    ]
  end

  @doc "Return the runnable `regents defend` recipe matching a `probe-crypto` check code, if any."
  @spec defend_recipe_for_check(String.t()) :: map() | nil
  def defend_recipe_for_check("pq_kex_missing"),
    do: Map.fetch!(@defend_recipes, "dockerfile-openssl35-pqc-runtime")

  def defend_recipe_for_check("pq_client_hello_intolerant"),
    do: Map.fetch!(@defend_recipes, "dockerfile-openssl35-pqc-runtime")

  def defend_recipe_for_check("tls_1_2_downgrade_accepted"),
    do: Map.fetch!(@defend_recipes, "tls-minimum-v13-config")

  def defend_recipe_for_check("tls_legacy_version"),
    do: Map.fetch!(@defend_recipes, "tls-minimum-v13-config")

  def defend_recipe_for_check(_other), do: nil

  @doc "Urgency tier for an individual `probe-crypto` check code."
  @spec urgency_for_check(String.t()) :: String.t()
  def urgency_for_check(code)
      when code in ["tls_connect_failed", "tls_legacy_version", "pq_client_hello_intolerant"],
      do: "fix_now"

  def urgency_for_check(code)
      when code in ["pq_kex_missing", "tls_1_2_downgrade_accepted"],
      do: "prepare_soon"

  def urgency_for_check(code)
      when code in ["cert_auth_classical_ecc", "cert_auth_classical_rsa"],
      do: "track_and_plan"

  def urgency_for_check(_pass_code), do: "verified"

  @doc "Return the matching `regents defend` recipe for a `check-crypto` dependency finding."
  @spec defend_recipe_for_finding(String.t(), String.t(), String.t()) :: map() | nil
  def defend_recipe_for_finding(_pkg, "pqc_ready", _boundary), do: nil

  def defend_recipe_for_finding(pkg, _status, _boundary) when pkg in ["ring", "rustls"],
    do: Map.fetch!(@defend_recipes, "rustls-pq-kex-preference")

  def defend_recipe_for_finding(pkg, _status, _boundary)
      when pkg in ["openssl", "erlang", "otp", "libssl"],
      do: Map.fetch!(@defend_recipes, "dockerfile-openssl35-pqc-runtime")

  def defend_recipe_for_finding(_pkg, _status, "app_owned"),
    do: Map.fetch!(@defend_recipes, "cbom-p0-broken-primitives")

  def defend_recipe_for_finding(_pkg, _status, _boundary), do: nil

  @doc "Urgency tier for a `check-crypto` dependency finding."
  @spec urgency_for_finding(String.t(), String.t(), String.t()) :: String.t()
  def urgency_for_finding("pqc_ready", _boundary, _exposure), do: "verified"

  def urgency_for_finding(_status, boundary, _exposure)
      when boundary in ["external_chain", "external_hardware"],
      do: "track_and_plan"

  def urgency_for_finding(_status, "app_owned", exposure)
      when exposure in ["confidentiality", "both"],
      do: "prepare_soon"

  def urgency_for_finding(_status, _boundary, _exposure), do: "track_and_plan"

  @doc """
  Build contextual decision guidance for a `CryptoEndpoint.analyze_handshake/1` result.
  """
  @spec for_probe_result(map()) :: map()
  def for_probe_result(result) when is_map(result) do
    checks = Map.get(result, :checks, [])
    codes = MapSet.new(Enum.map(checks, & &1.code))

    {tier, headline, when_to_act} = classify_probe_urgency(codes)

    recommended =
      checks
      |> Enum.reduce(%{}, &accumulate_check_recipe/2)
      |> Map.values()
      |> Enum.sort_by(& &1.recipe_id)

    %{
      urgency_tier: tier,
      headline: headline,
      when_to_act: when_to_act,
      recommended_defend_recipes: recommended,
      urgency_rubric: urgency_rubric(),
      stack_solutions: stack_solutions()
    }
  end

  @doc """
  Build contextual decision guidance for a `CryptoAudit.check/2` findings list.
  """
  @spec for_audit_findings([map()]) :: map()
  def for_audit_findings(findings) when is_list(findings) do
    recommended =
      findings
      |> Enum.reduce(%{}, &accumulate_finding_recipe/2)
      |> Map.values()
      |> Enum.sort_by(& &1.recipe_id)

    has_app_confidentiality? =
      Enum.any?(
        findings,
        &(&1.boundary == "app_owned" and &1.exposure in ["confidentiality", "both"])
      )

    {tier, headline, when_to_act} =
      cond do
        findings == [] ->
          {
            "track_and_plan",
            "No app-owned ECC upgrade blockers detected in this manifest.",
            "Keep dependencies current and verify live TLS endpoints with probe-crypto."
          }

        has_app_confidentiality? ->
          {
            "prepare_soon",
            "App-owned TLS/confidentiality dependencies can be upgraded cleanly ahead of HNDL risk.",
            "Prioritize app-owned provider upgrades (rustls -> aws-lc-rs, OpenSSL 3.5+) for services carrying multi-year confidential data; external chain and hardware rails are tracked separately."
          }

        true ->
          {
            "track_and_plan",
            "Detected classical signing or external-rail dependencies; plan algorithm agility calmly.",
            "Classical 256-bit ECC is not broken today. Separate off-chain authentication keys (for example via SIWA v3 ML-DSA-65 co-signing) from immutable L1 chain rails."
          }
      end

    %{
      urgency_tier: tier,
      headline: headline,
      when_to_act: when_to_act,
      recommended_defend_recipes: recommended,
      urgency_rubric: urgency_rubric(),
      stack_solutions: stack_solutions()
    }
  end

  defp classify_probe_urgency(codes) do
    cond do
      MapSet.member?(codes, "tls_connect_failed") or
        MapSet.member?(codes, "tls_legacy_version") or
          MapSet.member?(codes, "pq_client_hello_intolerant") ->
        {
          "fix_now",
          "Fix now: transport handshake or PQ ClientHello compatibility failed.",
          "Modern browsers and agent runtimes already send hybrid X25519MLKEM768 ClientHellos by default; resolve middlebox drops or pre-TLS-1.3 negotiation immediately."
        }

      MapSet.member?(codes, "pq_kex_missing") ->
        {
          "prepare_soon",
          "Prepare soon if this host carries multi-year secrets; safe to track if traffic is public or short-lived.",
          "Classical 256-bit ECC is not broken today. Prioritize hybrid X25519MLKEM768 + TLS 1.3 minimum for endpoints carrying confidential prompts, private messages, or long-term secrets (HNDL protection); public pages and short-lived auth APIs can wait for clean edge/PaaS support instead of rushing a CDN cutover."
        }

      MapSet.member?(codes, "tls_1_2_downgrade_accepted") ->
        {
          "prepare_soon",
          "Hybrid PQ key exchange works, but TLS 1.2 downgrade remains open.",
          "Because TLS 1.2 is still accepted, an active path attacker can strip X25519MLKEM768 unless clients enforce TLS 1.3 minimum. Tighten server minimum TLS to 1.3 once legacy clients are verified, or pin TLS 1.3 minimum in your own clients."
        }

      true ->
        {
          "track_and_plan",
          "Transport confidentiality is post-quantum ready; track WebPKI certificate migration.",
          "Hybrid PQ key exchange and TLS 1.3 enforcement are active. Classical leaf certificates remain standard across public CAs today; track PQ X.509 standards and use ML-DSA-65 co-signing (SIWA v3) for off-chain agent identity."
        }
    end
  end

  defp accumulate_check_recipe(chk, acc) do
    case defend_recipe_for_check(chk.code) do
      nil ->
        acc

      recipe ->
        Map.update(
          acc,
          recipe.recipe_id,
          Map.put(recipe, :check_codes, [chk.code]),
          &%{&1 | check_codes: &1.check_codes ++ [chk.code]}
        )
    end
  end

  defp accumulate_finding_recipe(%{defend_recipe: %{} = recipe, package: package}, acc) do
    Map.update(
      acc,
      recipe.recipe_id,
      Map.put(recipe, :packages, [package]),
      &append_unique_package(&1, package)
    )
  end

  defp accumulate_finding_recipe(_finding, acc), do: acc

  defp append_unique_package(existing, package) do
    if package in existing.packages,
      do: existing,
      else: %{existing | packages: existing.packages ++ [package]}
  end
end
