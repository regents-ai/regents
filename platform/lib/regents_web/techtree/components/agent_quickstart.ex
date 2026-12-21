defmodule RegentsWeb.Techtree.Components.AgentQuickstart do
  @moduledoc """
  Canopy-styled interactive 3-rail agent quickstart workbench shared by
  `/techtree/services/skills` and `/techtree/services/environments`.

  Provides:
  - Compact rail & pricing summary (`Base x402`, `Tempo MPP`, `Stripe MPP`, `Stripe Checkout`)
  - 5 copy-pasteable agent tabs (`$0 Dry-run`, `Stripe SPT (MPP)`, `Tempo MPP`, `Base x402`, `Stripe Checkout`)
  - Live `$0` HTTP 402 challenge header preview generated from current host configuration
  """

  use Phoenix.Component

  alias Regent.Primitives
  alias Regents.Techtree.Billing.{SelfServe, StripeConfig}
  alias Regents.Techtree.Factory.{PaymentRails, PilotInvoice}
  alias RegentsWeb.Techtree.Format

  @tabs [
    {"cli", "One-command CLI"},
    {"probe", "$0 Dry-run (curl)"},
    {"base_x402", "Base x402 (TS)"},
    {"tempo_mpp", "Tempo MPP (mppx)"},
    {"stripe_spt", "Stripe SPT (MPP)"},
    {"stripe_checkout", "Stripe Checkout"}
  ]

  @valid_tab_ids Enum.map(@tabs, &elem(&1, 0))

  @doc "Normalizes a tab id string to one of the supported quickstart tabs."
  @spec normalize_tab(term()) :: String.t()
  def normalize_tab(tab) when tab in @valid_tab_ids, do: tab
  def normalize_tab(_), do: "probe"

  attr :id, :string, required: true
  attr :lane, :atom, required: true
  attr :active_tab, :string, default: "probe"
  attr :show_preview, :boolean, default: false

  def workbench(assigns) do
    lane = assigns.lane
    active_tab = normalize_tab(assigns.active_tab)
    origin = RegentsWeb.Endpoint.url()
    price_usd = SelfServe.price_usdc(lane)
    price_cents = SelfServe.price_cents(lane)
    slots = SelfServe.max_slots(lane)
    base_path = lane_base_path(lane)
    stripe_enabled? = StripeConfig.configured?()
    stripe_mpp_enabled? = StripeConfig.mpp_enabled?()
    snippet = snippet_for(lane, active_tab, origin, price_usd, price_cents)
    tab_meta = tab_meta(lane, active_tab, base_path)

    preview =
      if assigns.show_preview do
        build_live_402_preview(lane, origin, base_path, price_cents)
      else
        nil
      end

    assigns =
      assign(assigns,
        tabs: @tabs,
        active_tab: active_tab,
        origin: origin,
        price_usd: price_usd,
        slots: slots,
        base_path: base_path,
        stripe_enabled?: stripe_enabled?,
        stripe_mpp_enabled?: stripe_mpp_enabled?,
        snippet: snippet,
        tab_meta: tab_meta,
        preview: preview
      )

    ~H"""
    <div id={@id} class="tt-quickstart">
      <div class="tt-quickstart__head">
        <div>
          <p class="mk-eyebrow">Permissionless 3-rail API</p>
          <h3>
            {if @lane == :environments,
              do: "Run Environment Uplift from any agent or CLI",
              else: "Run Skill Uplift from any agent or CLI"}
          </h3>
          <p class="tt-quickstart__lead">
            No Regents account or sales call required. Pay
            <strong class="tt-num">${@price_usd}</strong>
            ({Format.plural(@slots, "self-serve slot", "self-serve slots")}) via Base x402,
            Tempo MPP, Stripe MPP Shared Payment Tokens, or Stripe Checkout. Every run returns
            a signed <code>status_token</code>
            and full ${@price_usd} refund protection on failure or no-gain.
          </p>
          <p :if={@lane == :skills} class="tt-quickstart__lead">
            Send inline JSON (<code>skill_md</code>
            + cases or <code>synthesize_env: true</code>
            via <code>Skill2Env</code>), optional <code>repo_url</code>
            (<code>Repo2RLEnv</code>) and <code>traces</code>
            (<code>NeMo-Relay</code>), delivering the revised <code>SKILL.md</code>
            plus coupled <code>Initial Env</code>
            <span class="tt-dir-arrow" aria-hidden="true">→</span>
            <code>Final Env</code> snapshots.
          </p>
          <p :if={@lane == :environments} class="tt-quickstart__lead">
            Submit a <code>repo_url</code>, <code>harbor_tasks</code>, <code>description_md</code>,
            or <code>.tar.gz</code>
            pack for Harbor, OpenEnv, or Verifiers with <code>oracle=1.0</code>, <code>nop=0.0</code>,
            and <code>0/N</code> tamper soundness gates.
          </p>
        </div>
        <div class="tt-quickstart__badges" aria-label="Supported payment rails">
          <span class="tt-quickstart__pill">Base x402 · USDC</span>
          <span class="tt-quickstart__pill">Tempo MPP · USDC.e</span>
          <span class="tt-quickstart__pill">
            Stripe MPP · SPT{if @stripe_mpp_enabled?, do: " (live)", else: " (off on host)"}
          </span>
          <span class="tt-quickstart__pill">
            Stripe Checkout · USD{if @stripe_enabled?, do: " (live)", else: " (off on host)"}
          </span>
        </div>
      </div>

      <dl class="tt-quickstart__rails">
        <div>
          <dt>Dual-rail (x402 + MPP)</dt>
          <dd><code>POST {@base_path}</code></dd>
        </div>
        <div>
          <dt>Base x402 v2</dt>
          <dd><code>POST {@base_path}/x402</code></dd>
        </div>
        <div>
          <dt>Tempo &amp; Stripe MPP</dt>
          <dd><code>POST {@base_path}/mpp</code></dd>
        </div>
        <div>
          <dt>Stripe Checkout (card)</dt>
          <dd><code>POST {@base_path}/stripe</code></dd>
        </div>
      </dl>

      <div
        class="tt-quickstart__tabs"
        role="tablist"
        aria-label="Agent payment examples"
      >
        <button
          :for={{tab_id, label} <- @tabs}
          id={"#{@id}-tab-#{tab_id}"}
          type="button"
          role="tab"
          aria-selected={to_string(@active_tab == tab_id)}
          aria-controls={"#{@id}-panel"}
          class={["tt-quickstart__tab", @active_tab == tab_id && "tt-quickstart__tab--active"]}
          phx-click="select_quickstart_tab"
          phx-value-tab={tab_id}
        >
          {label}
        </button>
      </div>

      <div
        id={"#{@id}-panel"}
        class="tt-quickstart__panel"
        role="tabpanel"
        aria-labelledby={"#{@id}-tab-#{@active_tab}"}
      >
        <div class="tt-quickstart__codebar">
          <div class="tt-quickstart__meta">
            <strong>{@tab_meta.title}</strong>
            <span>{@tab_meta.note}</span>
          </div>
          <Primitives.copy_button
            id={"#{@id}-copy-#{@active_tab}"}
            variant="secondary"
            text={@snippet}
          >
            Copy snippet
          </Primitives.copy_button>
        </div>
        <pre class="tt-quickstart__pre" dir="ltr"><code>{@snippet}</code></pre>
      </div>

      <div class="tt-quickstart__footer">
        <Primitives.button
          id={"#{@id}-preview-toggle"}
          type="button"
          variant="secondary"
          phx-click="toggle_challenge_preview"
        >
          {if @show_preview,
            do: "Hide live HTTP 402 preview",
            else: "Preview live HTTP 402 headers ($0)"}
        </Primitives.button>
        <a class="text-link" href={@base_path}>
          Inspect discovery JSON <span class="tt-dir-arrow" aria-hidden="true">→</span>
        </a>
      </div>

      <div :if={@preview} id={"#{@id}-preview"} class="tt-quickstart__preview">
        <div class="tt-quickstart__codebar">
          <div class="tt-quickstart__meta">
            <strong>Live HTTP 402 challenge preview ($0 dry-run)</strong>
            <span>Generated from this host's current rail configuration.</span>
          </div>
          <Primitives.copy_button
            id={"#{@id}-copy-preview"}
            variant="secondary"
            text={@preview}
          >
            Copy headers
          </Primitives.copy_button>
        </div>
        <pre class="tt-quickstart__pre" dir="ltr"><code>{@preview}</code></pre>
      </div>
    </div>
    """
  end

  defp lane_base_path(:environments), do: "/api/v1/techtree/environments/uplift"
  defp lane_base_path(:trace_autofa), do: "/api/v1/techtree/trace-diagnosis"
  defp lane_base_path(:evals), do: "/api/v1/techtree/agent-bench"
  defp lane_base_path(_skills), do: "/api/v1/techtree/skills/uplift"

  defp tab_meta(_lane, "cli", _base_path) do
    %{
      title: "regents uplift pay (built-in Base x402, Tempo MPP, Stripe & purchase journal)",
      note:
        "Handles $0 preflight, price-ceiling check, signing, --wait polling, and SHA-256 package download."
    }
  end

  defp tab_meta(lane, "probe", base_path) do
    %{
      title: "POST #{base_path} ($0 validation + 402 challenges)",
      note:
        case lane do
          :environments ->
            "Validates repo_url, target_harness, and expected_nop_reward=0.0 before any charge."

          :trace_autofa ->
            "Validates rollout traces and blocks (or scrubs) live secrets at $0 before any charge."

          :evals ->
            "Validates your agent setup and blocks live secrets or keys at $0 before any charge."

          _ ->
            "Validates skill_md, cases, or synthesize_env=true before any charge."
        end
    }
  end

  defp tab_meta(_lane, "stripe_spt", base_path) do
    %{
      title: "POST #{base_path}/mpp · Authorization: Payment (method=\"stripe\")",
      note:
        "Machine-to-machine Stripe Shared Payment Token (spt_...) charge via link-cli or Stripe SPT API."
    }
  end

  defp tab_meta(_lane, "tempo_mpp", base_path) do
    %{
      title: "POST #{base_path}/mpp · Authorization: Payment (method=\"tempo\")",
      note: "Memo-bound Tempo USDC.e pull charge compatible with wevm/mppx."
    }
  end

  defp tab_meta(_lane, "base_x402", base_path) do
    %{
      title: "POST #{base_path}/x402 · PAYMENT-SIGNATURE (x402 v2)",
      note: "Exact EIP-3009 USDC transfer on Base Mainnet (eip155:8453)."
    }
  end

  defp tab_meta(_lane, "stripe_checkout", base_path) do
    %{
      title: "POST #{base_path}/stripe · Hosted USD Checkout Session",
      note: "Returns checkout_url, status_token, and tracking_url for card, Apple Pay, or Link."
    }
  end

  defp snippet_for(lane, "cli", _origin, _price_usd, _cents) do
    case lane do
      :environments ->
        """
        # Install stock regents-cli and run a paid Environment Uplift with --wait:
        uv tool install regents-cli
        export EVM_PRIVATE_KEY=0x... # funded with Base USDC (or TEMPO_PRIVATE_KEY for --rail mpp)
        regents uplift pay --lane environments --rail x402 \\
          --repo-url https://github.com/org/repo --target-harness harbor --wait
        """
        |> String.trim()

      :trace_autofa ->
        """
        uv tool install regents-cli
        export EVM_PRIVATE_KEY=0x...
        regents uplift pay --lane trace-diagnosis --rail x402 \\
          --archive ./traces.tar.gz --wait
        """
        |> String.trim()

      :evals ->
        """
        uv tool install regents-cli
        export EVM_PRIVATE_KEY=0x...
        regents uplift pay --lane agent-bench --rail x402 \\
          --skill ./SOUL.md --wait
        """
        |> String.trim()

      _skills ->
        """
        # Install stock regents-cli and pay $1.00 USDC (no account or .tar.gz needed):
        uv tool install regents-cli
        export EVM_PRIVATE_KEY=0x... # funded with Base USDC (or TEMPO_PRIVATE_KEY for --rail mpp)
        regents uplift pay --lane skills --rail x402 \\
          --skill ./SKILL.md --synthesize-env --model gemini-4-neon --wait
        """
        |> String.trim()
    end
  end

  defp snippet_for(lane, "probe", origin, _price_usd, _cents) do
    url = origin <> lane_base_path(lane)
    body = sample_json_body(lane)

    """
    # 1. Validate inputs at $0 cost and inspect HTTP 402 payment challenges:
    curl -i -X POST #{url} \\
      -H "content-type: application/json" \\
      -d '#{body}'
    """
    |> String.trim()
  end

  defp snippet_for(lane, "stripe_spt", origin, price_usd, cents) do
    url = origin <> lane_base_path(lane) <> "/mpp"
    body = sample_json_body(lane)

    """
    // Stripe MPP (method="stripe", Shared Payment Token spt_...) — $#{price_usd} USD
    // Mint an SPT for #{cents} cents via `link-cli` or Stripe SPT API using the 402 networkId.
    const url = "#{url}";
    const body = #{body};

    // 1. Probe for signed WWW-Authenticate: Payment challenge (method="stripe")
    const probe = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    const { mpp_challenges } = await probe.json();
    const stripeChallenge = mpp_challenges.find((c) => c.method === "stripe");

    // 2. Submit Authorization: Payment with single-use spt_... and idempotent request_id
    const cred = btoa(JSON.stringify({
      challenge: {
        id: stripeChallenge.id,
        method: "stripe",
        intent: "charge",
        expires: stripeChallenge.expires,
        request: stripeChallenge.request_base64url,
      },
      payload: { spt: process.env.STRIPE_SPT }, // e.g. spt_...
    })).replace(/\\+/g, "-").replace(/\\//g, "_").replace(/=+$/, "");

    const paid = await fetch(url, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "idempotency-key": crypto.randomUUID(),
        "authorization": `Payment ${cred}`,
      },
      body: JSON.stringify(body),
    });
    const receipt = await paid.json();
    console.log(receipt.order_id, receipt.tracking_url, paid.headers.get("payment-receipt"));
    """
    |> String.trim()
  end

  defp snippet_for(lane, "tempo_mpp", origin, price_usd, _cents) do
    url = origin <> lane_base_path(lane) <> "/mpp"
    body = sample_json_body(lane)

    """
    // Tempo Mainnet USDC.e MPP pull charge (eip155:4217) — $#{price_usd} USDC.e
    import { Mppx, tempo } from "mppx/client";
    import { privateKeyToAccount } from "viem/accounts";

    const mppx = Mppx.create({
      methods: [tempo({ account: privateKeyToAccount(process.env.TEMPO_PRIVATE_KEY) })],
    });

    const res = await mppx.fetch("#{url}", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "idempotency-key": crypto.randomUUID(),
      },
      body: JSON.stringify(#{body}),
    });

    const order = await res.json();
    console.log(order.order_id, order.tracking_url, res.headers.get("payment-receipt"));
    """
    |> String.trim()
  end

  defp snippet_for(lane, "base_x402", origin, price_usd, _cents) do
    url = origin <> lane_base_path(lane) <> "/x402"
    body = sample_json_body(lane)

    """
    // Base Mainnet USDC x402 v2 exact payment (eip155:8453) — $#{price_usd} USDC
    import { wrapFetchWithPayment, x402Client } from "@x402/fetch";
    import { registerExactEvmScheme } from "@x402/evm/exact/client";
    import { privateKeyToAccount } from "viem/accounts";

    const client = new x402Client();
    registerExactEvmScheme(client, { signer: privateKeyToAccount(process.env.EVM_PRIVATE_KEY) });
    const fetchWithPay = wrapFetchWithPayment(fetch, client);

    const res = await fetchWithPay("#{url}", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "idempotency-key": crypto.randomUUID(),
      },
      body: JSON.stringify(#{body}),
    });

    const order = await res.json();
    console.log(order.order_id, order.tracking_url, res.headers.get("payment-response"));
    """
    |> String.trim()
  end

  defp snippet_for(lane, "stripe_checkout", origin, price_usd, _cents) do
    url = origin <> lane_base_path(lane) <> "/stripe"
    body = sample_json_body(lane)

    """
    # Create a hosted Stripe Checkout Session ($#{price_usd} USD, automatic refund on failure/no-gain):
    curl -sS -X POST #{url} \\
      -H "content-type: application/json" \\
      -H "idempotency-key: $(uuidgen)" \\
      -d '#{body}' | jq '{order_id, checkout_url, tracking_url, status_token}'
    """
    |> String.trim()
  end

  defp sample_json_body(:environments) do
    ~s({"repo_url":"https://github.com/org/repo","target_harness":"harbor","expected_nop_reward":0.0,"title":"Harbor Environment Uplift"})
  end

  defp sample_json_body(_skills) do
    ~s({"skill_md":"# My Agent Skill\\nValidate tool inputs before execution.","synthesize_env":true,"preferred_model":"gemini-4-neon","target_effort":"high"})
  end

  defp build_live_402_preview(lane, origin, base_path, price_cents) do
    treasury = PilotInvoice.treasury()

    stripe_mpp =
      case StripeConfig.mpp_config() do
        {:ok, cfg} -> cfg
        :error -> nil
      end

    secret = Application.fetch_env!(:regents, RegentsWeb.Endpoint)[:secret_key_base]

    challenges =
      PaymentRails.build_mpp_challenges(treasury, secret,
        price_cents: price_cents,
        description: SelfServe.description(lane, price_cents),
        methods: ["tempo", "arc", "stripe"],
        stripe_mpp: stripe_mpp
      )

    x402_line =
      if is_binary(treasury) do
        "PAYMENT-REQUIRED: <base64 x402 v2 · Base eip155:8453 & Arc eip155:5042 · #{PaymentRails.price_atomic(price_cents)} atomic USDC -> #{treasury}>"
      else
        "# Base/Arc x402 inactive (TECHTREE_SKILLS_PILOT_TREASURY unset on this host)"
      end

    mpp_lines =
      case challenges do
        [] ->
          [
            "# No MPP headers active (configure TECHTREE_SKILLS_PILOT_TREASURY or TECHTREE_STRIPE_NETWORK_ID)"
          ]

        list ->
          Enum.map(list, fn ch -> "WWW-Authenticate: #{ch.header}" end)
      end

    stripe_note =
      if is_nil(stripe_mpp) do
        [
          "# Tip: set TECHTREE_STRIPE_NETWORK_ID to emit WWW-Authenticate: Payment method=\"stripe\" SPT challenges alongside Tempo/Arc."
        ]
      else
        []
      end

    ([
       "HTTP/1.1 402 Payment Required",
       "Content-Type: application/json",
       "X-Target: POST #{origin}#{base_path}",
       x402_line
     ] ++
       mpp_lines ++ stripe_note)
    |> Enum.join("\n")
  end
end
