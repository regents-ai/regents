defmodule RegentsWeb.Patchbay.ValidateLive do
  @moduledoc """
  Interactive Protocol & Security Diagnostics at `/patchbay/validate`, modeled on
  `agentic.market/validate` and tailored to Patchbay's four pillars:
  1. **Endpoint 402 Validator** — Live SSRF-safe probe inspecting x402 v2
     (`PAYMENT-REQUIRED`, Bazaar metadata, CORS) and MPP (`WWW-Authenticate: Payment`
     for Tempo & Stripe).
  2. **Live Payment & Auth Sandboxes** — Interactive testbed for `/patchbay/bench/x402-test`
     (Base USDC), `/patchbay/bench/mpp-test` (Tempo `USDC.e` charge & session), and
     `/patchbay/siwa-test`.
  3. **Stack CVE Check (`cve.now`)** — Paste `package.json`, `mix.lock`, `requirements.txt`,
     `Cargo.toml`, `go.mod`, or package names to check active criticals joined with
     Patchbay mitigation threads.
  """

  use RegentsWeb, :live_view

  alias Regents.Limits
  alias Regents.Patchbay.Probes.{CryptoEndpoint, CryptoScoreboard, PaymentEndpoint}
  alias Regents.Patchbay.Security.{AuthorityInventory, CryptoAudit, CryptoGuidance, StackCheck}
  alias Regents.Techtree.PostMath.Proof, as: PostMathProof
  alias RegentsWeb.Components.PostMath
  alias RegentsWeb.Patchbay.ValidateTabs

  @tabs ~w(endpoint sandboxes stack crypto)

  @sample_stacks %{
    "elixir" => "phoenix, plug, bandit, ash, ash_postgres, oban, req, idna, castore",
    "nextjs" =>
      ~s({"dependencies": {"next": "15.1.0", "react": "19.0.0", "viem": "2.21.0", "@modelcontextprotocol/sdk": "1.0.0"}}),
    "python" =>
      "fastapi==0.115.0\nlangchain==0.3.0\nlangflow==1.2.0\npydantic==2.9.0\nuvicorn==0.32.0"
  }

  @sample_crypto_stacks %{
    "elixir" => "erlang@29.1.2\nopenssl@3.5.0\nex_secp256k1@0.8.0\njose@1.11.13\nsiwa@0.1.0",
    "rust_cloak" =>
      ~s([dependencies]\nrustls = "0.23.46"\nring = "0.17.14"\ncurve25519-dalek = "4.1.3"\ndcap-qvl = "0.7.1"\nalloy = "2.1.0"),
    "python_cli" => "cryptography==50.0.2\neth-account==0.13.7\npyjwt==2.15.0\nckzg==2.1.0"
  }

  @sample_diffs %{
    "rust_cloak" => {
      ~s([dependencies]\nrustls = "0.23.46"\nring = "0.17.14"\ndcap-qvl = "0.7.1"),
      ~s([dependencies]\nrustls = "0.23.46"\naws-lc-rs = "1.19.0"\ndcap-qvl = "0.7.1")
    },
    "openssl_trixie" => {
      "erlang@29.1.2\nopenssl@3.0.15\ncryptography@43.0.1",
      "erlang@29.1.2\nopenssl@3.5.0\ncryptography@50.0.2"
    }
  }

  @impl true
  def mount(_params, session, socket) do
    origin = RegentsWeb.Endpoint.url()

    {:ok,
     socket
     |> assign(RegentsWeb.Patchbay.PublicDocuments.page("/patchbay/validate"))
     |> assign(
       visitor: session["client_tag"] || "anon",
       origin: origin,
       tab: "endpoint",
       url: "",
       method: "GET",
       req_body: "",
       probe_running?: false,
       probe_error: nil,
       probe_result: nil,
       stack_input: "",
       stack_filename: nil,
       stack_error: nil,
       stack_result: nil,
       crypto_url: "",
       crypto_probe_running?: false,
       crypto_probe_error: nil,
       crypto_probe_result: nil,
       crypto_input: "",
       crypto_audit_error: nil,
       crypto_audit_result: nil,
       diff_before: "",
       diff_after: "",
       diff_error: nil,
       diff_result: nil,
       authority_preset: "autolaunch_safe",
       authority_label: "Autolaunch Treasury Safe (3-of-5 Base)",
       authority_address: "0x1111111111111111111111111111111111111111",
       authority_chain_id: "8453",
       authority_classification: "supported_safe",
       authority_threshold: "3",
       authority_owners:
         "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n0xcccccccccccccccccccccccccccccccccccccccc\n0xdddddddddddddddddddddddddddddddddddddddd\n0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
       authority_exposed_owners: "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
       authority_modules: "",
       authority_guard: "",
       authority_upgrade_admin: "",
       authority_recovery_mode: "human_multisig",
       authority_app_auth_coupled?: false,
       authority_live_address: "",
       authority_live_chain_id: "8453",
       authority_probe_running?: false,
       authority_error: nil,
       authority_result: nil,
       proof_input: "",
       proof_error: nil,
       proof_result: nil,
       scoreboard_running?: false,
       scoreboard_error: nil,
       scoreboard_result: nil,
       crypto_urgency_rubric: CryptoGuidance.urgency_rubric(),
       crypto_stack_solutions: CryptoGuidance.stack_solutions()
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] in @tabs, do: params["tab"], else: "endpoint"
    url = if is_binary(params["url"]), do: String.trim(params["url"]), else: socket.assigns.url

    method =
      if params["method"] in ~w(GET POST HEAD), do: params["method"], else: socket.assigns.method

    {:noreply, assign(socket, tab: tab, url: url, method: method)}
  end

  @impl true
  def handle_event("select_tab", %{"tab" => tab}, socket) when tab in @tabs do
    {:noreply, push_patch(socket, to: ~p"/patchbay/validate?#{[tab: tab]}")}
  end

  def handle_event("set_probe_form", params, socket) do
    method =
      if params["method"] in ~w(GET POST HEAD), do: params["method"], else: socket.assigns.method

    url = Map.get(params, "url", socket.assigns.url)
    req_body = Map.get(params, "body", socket.assigns.req_body)
    {:noreply, assign(socket, method: method, url: url, req_body: req_body)}
  end

  def handle_event("prefill_probe", %{"url" => url} = params, socket) do
    method = if params["method"] in ~w(GET POST HEAD), do: params["method"], else: "GET"
    req_body = Map.get(params, "body", "")
    start_probe(socket, url, method, req_body)
  end

  def handle_event("run_probe", %{"url" => url, "method" => method} = params, socket) do
    req_body = Map.get(params, "body", "")
    start_probe(socket, url, method, req_body)
  end

  def handle_event("file_load_error", %{"message" => msg}, socket) do
    {:noreply, assign(socket, stack_error: msg, stack_result: nil)}
  end

  def handle_event("load_sample_stack", %{"sample" => key}, socket) do
    case Map.get(@sample_stacks, key) do
      nil -> {:noreply, socket}
      text -> {:noreply, assign(socket, stack_input: text, stack_filename: nil, stack_error: nil)}
    end
  end

  def handle_event("run_stack_check", %{"manifest" => manifest} = params, socket) do
    manifest = manifest || ""
    filename = params["filename"]

    case Limits.spend(:patchbay_stack_checks, socket.assigns.visitor) do
      :ok ->
        case StackCheck.check(manifest) do
          {:ok, result} ->
            {:noreply,
             assign(socket,
               stack_input: manifest,
               stack_filename: filename,
               stack_error: nil,
               stack_result: result
             )}

          {:error, reason} ->
            {:noreply,
             assign(socket,
               stack_input: manifest,
               stack_filename: filename,
               stack_error: reason,
               stack_result: nil
             )}
        end

      :limited ->
        {:noreply,
         assign(socket,
           stack_input: manifest,
           stack_filename: filename,
           stack_error: "Stack check limit reached (60/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("prefill_crypto_probe", %{"url" => url}, socket) do
    {:noreply, assign(socket, tab: "crypto", crypto_url: url, crypto_probe_error: nil)}
  end

  def handle_event("run_crypto_probe", %{"url" => url}, socket) do
    url = String.trim(url || "")

    case Limits.spend(:patchbay_endpoint_probes, socket.assigns.visitor) do
      :ok ->
        {:noreply,
         socket
         |> assign(
           crypto_url: url,
           crypto_probe_running?: true,
           crypto_probe_error: nil,
           crypto_probe_result: nil
         )
         |> start_async(:crypto_probe, fn -> CryptoEndpoint.probe(url) end)}

      :limited ->
        {:noreply,
         assign(socket,
           crypto_url: url,
           crypto_probe_running?: false,
           crypto_probe_error: "Probe limit reached (20/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("load_sample_crypto_stack", %{"sample" => key}, socket) do
    case Map.get(@sample_crypto_stacks, key) do
      nil -> {:noreply, socket}
      text -> {:noreply, assign(socket, crypto_input: text, crypto_audit_error: nil)}
    end
  end

  def handle_event("run_crypto_audit", %{"manifest" => manifest}, socket) do
    manifest = manifest || ""

    case Limits.spend(:patchbay_stack_checks, socket.assigns.visitor) do
      :ok ->
        case CryptoAudit.check(manifest) do
          {:ok, result} ->
            {:noreply,
             assign(socket,
               crypto_input: manifest,
               crypto_audit_error: nil,
               crypto_audit_result: result
             )}

          {:error, reason} ->
            {:noreply,
             assign(socket,
               crypto_input: manifest,
               crypto_audit_error: reason,
               crypto_audit_result: nil
             )}
        end

      :limited ->
        {:noreply,
         assign(socket,
           crypto_input: manifest,
           crypto_audit_error:
             "Stack check limit reached (60/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("load_sample_diff", %{"sample" => key}, socket) do
    case Map.get(@sample_diffs, key) do
      {before_text, after_text} ->
        {:noreply,
         assign(socket, diff_before: before_text, diff_after: after_text, diff_error: nil)}

      nil ->
        {:noreply, socket}
    end
  end

  def handle_event("run_crypto_diff", %{"before" => before_text, "after" => after_text}, socket) do
    before_text = before_text || ""
    after_text = after_text || ""

    case Limits.spend(:patchbay_stack_checks, socket.assigns.visitor) do
      :ok ->
        case CryptoAudit.diff_audits(before_text, after_text) do
          {:ok, result} ->
            {:noreply,
             assign(socket,
               diff_before: before_text,
               diff_after: after_text,
               diff_error: nil,
               diff_result: result
             )}

          {:error, reason} ->
            {:noreply,
             assign(socket,
               diff_before: before_text,
               diff_after: after_text,
               diff_error: reason,
               diff_result: nil
             )}
        end

      :limited ->
        {:noreply,
         assign(socket,
           diff_before: before_text,
           diff_after: after_text,
           diff_error: "Stack check limit reached (60/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("load_authority_preset", %{"preset" => key}, socket) do
    case AuthorityInventory.preset(key) do
      nil ->
        {:noreply, socket}

      cfg ->
        {:noreply,
         assign(socket,
           authority_preset: key,
           authority_label: cfg.label,
           authority_address: cfg.address,
           authority_chain_id: to_string(cfg.chain_id),
           authority_classification: cfg.classification,
           authority_threshold: to_string(cfg.threshold),
           authority_owners: Enum.join(cfg.owner_addresses, "\n"),
           authority_exposed_owners: Enum.join(cfg.exposed_owners, "\n"),
           authority_modules: Enum.join(cfg.modules, "\n"),
           authority_guard: cfg.guard || "",
           authority_upgrade_admin: cfg.upgrade_admin || "",
           authority_recovery_mode: cfg.recovery_mode,
           authority_app_auth_coupled?: cfg.app_auth_coupled?,
           authority_error: nil
         )}
    end
  end

  def handle_event("run_authority_check", params, socket) do
    case Limits.spend(:patchbay_stack_checks, socket.assigns.visitor) do
      :ok ->
        updated = assign_authority_form(socket, params)
        payload = authority_payload(params)

        case AuthorityInventory.analyze(payload) do
          {:ok, result} ->
            {:noreply, assign(updated, authority_error: nil, authority_result: result)}

          {:error, reason} ->
            {:noreply, assign(updated, authority_error: reason, authority_result: nil)}
        end

      :limited ->
        {:noreply,
         assign(socket,
           authority_error: "Stack check limit reached (60/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("run_authority_probe", %{"address" => addr, "chain_id" => chain_id}, socket) do
    address = String.trim(addr || "")
    chain = parse_chain_id(chain_id)

    case Limits.spend(:patchbay_endpoint_probes, socket.assigns.visitor) do
      :ok ->
        {:noreply,
         socket
         |> assign(
           authority_live_address: address,
           authority_live_chain_id: to_string(chain),
           authority_probe_running?: true,
           authority_error: nil
         )
         |> start_async(:authority_probe, fn ->
           AuthorityInventory.probe_onchain(address, chain_id: chain)
         end)}

      :limited ->
        {:noreply,
         assign(socket,
           authority_probe_running?: false,
           authority_error: "RPC probe limit reached (20/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("load_sample_proof", %{"sample" => key}, socket) do
    case PostMathProof.sample_bundle(key) do
      {:ok, doc} ->
        {:noreply,
         assign(socket,
           proof_input: Jason.encode!(doc, pretty: true),
           proof_error: nil,
           proof_result: nil
         )}

      {:error, reason} ->
        {:noreply, assign(socket, proof_error: reason)}
    end
  end

  def handle_event("run_proof_verify", %{"proof" => raw}, socket) do
    raw = raw || ""

    case Limits.spend(:patchbay_stack_checks, socket.assigns.visitor) do
      :ok ->
        case verify_proof_json(raw) do
          {:ok, verified} ->
            {:noreply, assign(socket, proof_input: raw, proof_error: nil, proof_result: verified)}

          {:error, reason} ->
            {:noreply, assign(socket, proof_input: raw, proof_error: reason, proof_result: nil)}
        end

      :limited ->
        {:noreply,
         assign(socket,
           proof_input: raw,
           proof_error: "Stack check limit reached (60/minute). Wait a moment and try again."
         )}
    end
  end

  def handle_event("run_scoreboard_scan", params, socket) do
    refresh? = params["refresh"] in ["true", "1", true]
    bucket = if refresh?, do: :patchbay_endpoint_probes, else: :patchbay_stack_checks

    case Limits.spend(bucket, socket.assigns.visitor) do
      :ok ->
        {:noreply,
         socket
         |> assign(scoreboard_running?: true, scoreboard_error: nil)
         |> start_async(:scoreboard_scan, fn ->
           CryptoScoreboard.snapshot(refresh: refresh?)
         end)}

      :limited ->
        {:noreply,
         assign(socket,
           scoreboard_running?: false,
           scoreboard_error: "Scoreboard scan rate limit reached. Wait a moment and try again."
         )}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp parse_chain_id(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} -> n
      _ -> 8453
    end
  end

  defp parse_chain_id(_), do: 8453

  defp verify_proof_json(raw) do
    with {:ok, decoded} <- decode_proof_json(raw),
         {:ok, verified} <- PostMathProof.verify(decoded) do
      {:ok, verified}
    else
      {:error, %{check: check, message: msg}} -> {:error, "[#{check}] #{msg}"}
      {:error, msg} when is_binary(msg) -> {:error, msg}
    end
  end

  defp decode_proof_json(raw) do
    case Jason.decode(raw) do
      {:ok, map} when is_map(map) -> {:ok, map}
      _ -> {:error, "Paste a valid JSON proof bundle object."}
    end
  end

  defp authority_payload(params) do
    %{
      "label" => params["label"],
      "address" => params["address"],
      "chain_id" => params["chain_id"],
      "classification" => params["classification"],
      "threshold" => params["threshold"],
      "owner_addresses" => params["owner_addresses"],
      "exposed_owners" => params["exposed_owners"],
      "modules" => params["modules"],
      "guard" => params["guard"],
      "upgrade_admin" => params["upgrade_admin"],
      "recovery_mode" => params["recovery_mode"],
      "app_auth_coupled" => params["app_auth_coupled"] in ["true", "on", "1"]
    }
  end

  defp assign_authority_form(socket, params) do
    assign(socket,
      authority_label: Map.get(params, "label", ""),
      authority_address: Map.get(params, "address", ""),
      authority_chain_id: Map.get(params, "chain_id", "8453"),
      authority_classification: Map.get(params, "classification", "supported_safe"),
      authority_threshold: Map.get(params, "threshold", "1"),
      authority_owners: Map.get(params, "owner_addresses", ""),
      authority_exposed_owners: Map.get(params, "exposed_owners", ""),
      authority_modules: Map.get(params, "modules", ""),
      authority_guard: Map.get(params, "guard", ""),
      authority_upgrade_admin: Map.get(params, "upgrade_admin", ""),
      authority_recovery_mode: Map.get(params, "recovery_mode", "human_multisig"),
      authority_app_auth_coupled?: params["app_auth_coupled"] in ["true", "on", "1"]
    )
  end

  @impl true
  def handle_async(:probe, {:ok, {:ok, result}}, socket) do
    {:noreply, assign(socket, probe_running?: false, probe_result: result, probe_error: nil)}
  end

  def handle_async(:probe, {:ok, {:error, reason}}, socket) do
    {:noreply, assign(socket, probe_running?: false, probe_result: nil, probe_error: reason)}
  end

  def handle_async(:probe, {:exit, _reason}, socket) do
    {:noreply,
     assign(socket,
       probe_running?: false,
       probe_result: nil,
       probe_error: "Endpoint probe timed out or exited unexpectedly."
     )}
  end

  def handle_async(:crypto_probe, {:ok, {:ok, result}}, socket) do
    {:noreply,
     assign(socket,
       crypto_probe_running?: false,
       crypto_probe_result: result,
       crypto_probe_error: nil
     )}
  end

  def handle_async(:crypto_probe, {:ok, {:error, reason}}, socket) do
    {:noreply,
     assign(socket,
       crypto_probe_running?: false,
       crypto_probe_result: nil,
       crypto_probe_error: reason
     )}
  end

  def handle_async(:crypto_probe, {:exit, _reason}, socket) do
    {:noreply,
     assign(socket,
       crypto_probe_running?: false,
       crypto_probe_result: nil,
       crypto_probe_error: "Crypto probe timed out or exited unexpectedly."
     )}
  end

  def handle_async(:authority_probe, {:ok, {:ok, result}}, socket) do
    obs = Map.get(result, :onchain_observation, %{})
    exposures = Map.get(obs, :owner_exposure, [])
    owners = Enum.map(exposures, & &1.address)
    exposed = exposures |> Enum.filter(& &1.public_key_exposed_onchain?) |> Enum.map(& &1.address)

    {:noreply,
     assign(socket,
       authority_probe_running?: false,
       authority_label: result.label,
       authority_address: result.address || "",
       authority_chain_id: to_string(result.chain_id),
       authority_classification: result.classification,
       authority_threshold: to_string(result.quorum_posture.threshold),
       authority_owners: Enum.join(owners, "\n"),
       authority_exposed_owners: Enum.join(exposed, "\n"),
       authority_error: nil,
       authority_result: result
     )}
  end

  def handle_async(:authority_probe, {:ok, {:error, reason}}, socket) do
    {:noreply,
     assign(socket,
       authority_probe_running?: false,
       authority_result: nil,
       authority_error: reason
     )}
  end

  def handle_async(:authority_probe, {:exit, _reason}, socket) do
    {:noreply,
     assign(socket,
       authority_probe_running?: false,
       authority_result: nil,
       authority_error: "Live EVM RPC probe timed out or exited unexpectedly."
     )}
  end

  def handle_async(:scoreboard_scan, {:ok, snapshot}, socket) do
    {:noreply,
     assign(socket,
       scoreboard_running?: false,
       scoreboard_error: nil,
       scoreboard_result: snapshot
     )}
  end

  def handle_async(:scoreboard_scan, {:exit, _reason}, socket) do
    {:noreply,
     assign(socket,
       scoreboard_running?: false,
       scoreboard_error: "Live ecosystem scoreboard scan timed out or exited unexpectedly."
     )}
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <main id="pb-validate" class="pbt-shell">
      <header class="pbt-subpage-head">
        <h1>Diagnostics</h1>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/app"}>Back to Terminal</a>
      </header>

      <div class="pbt-tabs" role="tablist" aria-label="Diagnostic tools">
        <button
          type="button"
          role="tab"
          aria-selected={to_string(@tab == "endpoint")}
          class={["pbt-tab", @tab == "endpoint" && "is-active"]}
          phx-click="select_tab"
          phx-value-tab="endpoint"
        >
          Endpoint
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={to_string(@tab == "sandboxes")}
          class={["pbt-tab", @tab == "sandboxes" && "is-active"]}
          phx-click="select_tab"
          phx-value-tab="sandboxes"
        >
          Test payments
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={to_string(@tab == "stack")}
          class={["pbt-tab", @tab == "stack" && "is-active"]}
          phx-click="select_tab"
          phx-value-tab="stack"
        >
          Dependencies
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={to_string(@tab == "crypto")}
          class={["pbt-tab", @tab == "crypto" && "is-active"]}
          phx-click="select_tab"
          phx-value-tab="crypto"
        >
          <PostMath.mark size={14} /> Crypto checks
        </button>
      </div>

      <%!-- TAB 1: ENDPOINT 402 VALIDATOR --%>
      <ValidateTabs.endpoint_tab
        :if={@tab == "endpoint"}
        method={@method}
        url={@url}
        req_body={@req_body}
        probe_running?={@probe_running?}
        probe_error={@probe_error}
        probe_result={@probe_result}
      />

      <%!-- TAB 2: LIVE SANDBOXES --%>
      <ValidateTabs.sandboxes_tab :if={@tab == "sandboxes"} origin={@origin} />

      <%!-- TAB 3: STACK CVE CHECK (cve.now) --%>
      <ValidateTabs.stack_tab
        :if={@tab == "stack"}
        stack_input={@stack_input}
        stack_filename={@stack_filename}
        stack_error={@stack_error}
        stack_result={@stack_result}
      />

      <%!-- TAB 4: CRYPTO & PQC AUDIT --%>
      <section
        :if={@tab == "crypto"}
        id="post-math-scoreboard"
        class="pbt-panel pbt-diag-body pbt-post-math-panel"
      >
        <div class="pbt-stack-head">
          <div>
            <div class="pbt-post-math-title-row">
              <h2>
                <PostMath.mark size={14} /> Post-Math Readiness Scoreboard (Live Ecosystem Scan)
              </h2>
              <PostMath.badge state={:live} label="Concurrent · 12-Way Live TLS Scan" />
            </div>
            <p class="pbt-muted">
              Concurrently probes every unique public HTTPS origin in Patchbay's agentic commerce catalog plus Regents, SIWA, NEAR AI Cloud, and Cloudflare for hybrid <code>X25519MLKEM768</code>, PQ ClientHello middlebox tolerance, and forced TLS 1.2 downgrade posture.
            </p>
          </div>
          <div class="pbt-preset-row">
            <button
              type="button"
              class="pbt-btn pbt-btn--contrast"
              phx-click="run_scoreboard_scan"
              phx-value-refresh="false"
              disabled={@scoreboard_running?}
            >
              {if @scoreboard_running?, do: "Scanning Ecosystem…", else: "Load Live Scoreboard"}
            </button>
            <button
              :if={@scoreboard_result}
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="run_scoreboard_scan"
              phx-value-refresh="true"
              disabled={@scoreboard_running?}
            >
              Force Fresh Scan
            </button>
          </div>
        </div>

        <p :if={@scoreboard_error} class="pbt-alert pbt-alert--critical" role="alert">
          {@scoreboard_error}
        </p>

        <div :if={@scoreboard_result} class="pbt-stack-result">
          <div class="pbt-probe-summary">
            <span class="pbt-badge pbt-badge--post-math">
              {format_int(@scoreboard_result.summary.hybrid_pq_ready_count)}/{format_int(
                @scoreboard_result.summary.reachable_hosts
              )} HYBRID PQ ({@scoreboard_result.summary.hybrid_pq_ready_pct}%)
            </span>
            <span class="pbt-mono">
              {pluralize(@scoreboard_result.summary.total_hosts, "host", "hosts")} scanned concurrently in {format_int(
                @scoreboard_result.elapsed_ms
              )}ms · {format_int(@scoreboard_result.summary.middlebox_clean_count)} middlebox-clean · {format_int(
                @scoreboard_result.summary.tls_1_3_enforced_count
              )} TLS 1.3-only · {format_int(@scoreboard_result.summary.tls_1_2_accepted_count)} {if @scoreboard_result.summary.tls_1_2_accepted_count ==
                                                                                                      1,
                                                                                                    do:
                                                                                                      "accepts",
                                                                                                    else:
                                                                                                      "accept"} TLS 1.2
            </span>
          </div>

          <div class="pbt-table-wrap">
            <table class="pbt-table">
              <thead>
                <tr>
                  <th>Service</th>
                  <th>Host</th>
                  <th>Key Exchange</th>
                  <th>Middlebox</th>
                  <th>TLS 1.2 Downgrade</th>
                  <th>Leaf Cert</th>
                  <th>Latency</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={row <- @scoreboard_result.hosts}>
                  <td><strong>{row.name}</strong></td>
                  <td class="pbt-mono">{row.host}</td>
                  <td>
                    <span class={[
                      "pbt-badge",
                      if(row.hybrid_pq_negotiated?,
                        do: "pbt-badge--post-math",
                        else:
                          if(row.verdict == "unreachable",
                            do: "pbt-badge--critical",
                            else: "pbt-badge--amber"
                          )
                      )
                    ]}>
                      {row.negotiated_group || "unreachable"}
                    </span>
                  </td>
                  <td class="pbt-mono">{humanize_slug(row.middlebox_status)}</td>
                  <td>
                    <span class={[
                      "pbt-badge",
                      case row.downgrade_status do
                        "tls_1_3_enforced" -> "pbt-badge--good"
                        "tls_1_2_downgrade_accepted" -> "pbt-badge--amber"
                        _ -> "pbt-badge--critical"
                      end
                    ]}>
                      {humanize_slug(row.downgrade_status)}
                    </span>
                  </td>
                  <td class="pbt-mono">{row.cert_key_type}</td>
                  <td class="pbt-mono">
                    {if row.latency_ms, do: "#{format_int(row.latency_ms)}ms", else: "—"}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <p class="pbt-muted pbt-mono">
            Scoreboard digest: {@scoreboard_result.scoreboard_digest} · API: GET /api/v1/patchbay/security/scoreboard · MCP: patchbay_crypto_scoreboard
          </p>
        </div>
      </section>

      <section
        :if={@tab == "crypto"}
        id="pqc-decision-guide"
        class="pbt-panel pbt-diag-body"
      >
        <div class="pbt-stack-head">
          <div>
            <h2>Do I need this today? Urgency rubric &amp; hosting-stack options</h2>
            <p class="pbt-muted">
              Classical 256-bit ECC (<code>X25519</code>, <code>P-256</code>, <code>secp256k1</code>) is not broken today. A
              <code>WARN</code>
              on hybrid PQ key exchange or TLS 1.2 acceptance does not mean an endpoint is compromised; use this guide to decide whether to act now, prepare for Harvest Now, Decrypt Later (HNDL), or track calmly while your stack matures.
            </p>
          </div>
          <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/ecc-pqc-migration-audit"}>
            Full Migration Playbook →
          </a>
        </div>

        <div class="pbt-urgency-grid">
          <article
            :for={tier <- @crypto_urgency_rubric}
            class={"pbt-urgency-card pbt-urgency-card--" <> String.replace(tier.tier, "_", "-")}
          >
            <div class="pbt-urgency-card__head">
              <span class={["pbt-badge", urgency_badge(tier.tier)]}>{tier.label}</span>
              <span class="pbt-mono pbt-muted">{tier.timeframe}</span>
            </div>
            <p class="pbt-urgency-card__body">{tier.applies_to}</p>
            <p class="pbt-muted pbt-urgency-card__why">{tier.why}</p>
            <div class="pbt-urgency-card__cmds">
              <code :for={cmd <- tier.defend_commands} class="pbt-defend-cmd">{cmd}</code>
            </div>
          </article>
        </div>

        <div class="pbt-stack-solutions">
          <div class="pbt-stack-solutions__head">
            <h3>Solutions by hosting stack (with honest tradeoffs)</h3>
            <span class="pbt-muted pbt-mono">
              No single vendor required · pick the option matching your threat model
            </span>
          </div>
          <div class="pbt-stack-solutions-grid">
            <article :for={opt <- @crypto_stack_solutions} class="pbt-solution-card">
              <h4>{opt.title}</h4>
              <p><strong>Best for:</strong> {opt.best_for}</p>
              <p><strong>Action:</strong> {opt.action}</p>
              <p class="pbt-muted"><strong>Tradeoff:</strong> {opt.tradeoff}</p>
              <div :if={opt.defend_recipe_ids != []} class="pbt-pill-group">
                <span :for={rid <- opt.defend_recipe_ids} class="pbt-mini-pill">
                  regents defend: {rid}
                </span>
              </div>
            </article>
          </div>
        </div>
      </section>

      <section :if={@tab == "crypto"} class="pbt-panel pbt-diag-body">
        <div class="pbt-stack-head">
          <div>
            <div class="pbt-post-math-head">
              <PostMath.badge
                state={:live}
                label="Post-Math · Live Verification"
                detail="Hybrid PQ TLS, downgrade checks, CycloneDX 1.6 CBOM diffs, and on-chain authority inventories."
              />
            </div>
            <h2>Live TLS, Hybrid PQ &amp; Downgrade Probe</h2>
            <p>
              Verify whether a public <code>https://</code>
              endpoint negotiates hybrid post-quantum key exchange (<code>X25519MLKEM768</code>), tolerates PQ ClientHellos without proxy drops, refuses forced TLS 1.2 classical downgrades, and check its certificate signature posture separately from transport confidentiality.
            </p>
          </div>
        </div>

        <form phx-submit="run_crypto_probe" class="pbt-probe-form">
          <input
            type="url"
            name="url"
            value={@crypto_url}
            maxlength="512"
            placeholder="https://regents.sh"
            required
          />
          <button type="submit" class="pbt-btn pbt-btn--contrast" disabled={@crypto_probe_running?}>
            {if @crypto_probe_running?, do: "Probing TLS…", else: "Probe TLS & Certs"}
          </button>
        </form>

        <div class="pbt-preset-row">
          <span class="pbt-muted">Quick presets:</span>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_crypto_probe"
            phx-value-url="https://regents.sh"
          >
            regents.sh
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_crypto_probe"
            phx-value-url="https://siwa.regents.sh"
          >
            siwa.regents.sh
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_crypto_probe"
            phx-value-url="https://cloudflare.com"
          >
            cloudflare.com
          </button>
        </div>

        <p :if={@crypto_probe_error} class="pbt-alert pbt-alert--critical" role="alert">
          {@crypto_probe_error}
        </p>

        <div :if={@crypto_probe_result} class="pbt-probe-result">
          <div class="pbt-probe-summary">
            <span class={["pbt-badge", verdict_badge(@crypto_probe_result.verdict)]}>
              {String.upcase(to_string(@crypto_probe_result.verdict))}
            </span>
            <span class="pbt-mono">
              {@crypto_probe_result.host}:{@crypto_probe_result.port} · {@crypto_probe_result.confidentiality.tls_protocol ||
                "TLS error"} · {format_int(@crypto_probe_result.latency_ms)}ms
            </span>
            <div class="pbt-pill-group">
              <span class={[
                "pbt-badge",
                if(@crypto_probe_result.confidentiality.hybrid_pqc_negotiated?,
                  do: "pbt-badge--post-math",
                  else: "pbt-badge--amber"
                )
              ]}>
                KEX: {@crypto_probe_result.confidentiality.negotiated_pq_group || "Classical ECC"}
              </span>
              <span
                :if={@crypto_probe_result.downgrade.tested?}
                class={[
                  "pbt-badge",
                  if(@crypto_probe_result.downgrade.tls_1_2_accepted?,
                    do: "pbt-badge--amber",
                    else: "pbt-badge--good"
                  )
                ]}
              >
                {if @crypto_probe_result.downgrade.tls_1_2_accepted?,
                  do: "TLS 1.2 DOWNGRADE OPEN",
                  else: "TLS 1.3 ENFORCED"}
              </span>
              <span class={[
                "pbt-badge",
                if(@crypto_probe_result.authentication.pqc_certificate?,
                  do: "pbt-badge--good",
                  else: "pbt-badge--amber"
                )
              ]}>
                CERT: {(@crypto_probe_result.authentication.leaf_certificate &&
                          @crypto_probe_result.authentication.leaf_certificate.public_key_algorithm) ||
                  "Unknown"}
              </span>
            </div>
          </div>

          <div
            :if={@crypto_probe_result[:guidance]}
            class={
              "pbt-guidance-callout pbt-guidance-callout--" <>
                String.replace(@crypto_probe_result.guidance.urgency_tier, "_", "-")
            }
          >
            <div class="pbt-guidance-callout__top">
              <span class={[
                "pbt-badge",
                urgency_badge(@crypto_probe_result.guidance.urgency_tier)
              ]}>
                {urgency_label(@crypto_probe_result.guidance.urgency_tier)}
              </span>
              <strong>{@crypto_probe_result.guidance.headline}</strong>
            </div>
            <p class="pbt-muted">{@crypto_probe_result.guidance.when_to_act}</p>
          </div>

          <ul class="pbt-check-list">
            <li
              :for={chk <- @crypto_probe_result.checks}
              class={"pbt-check-item pbt-check-item--" <> to_string(chk.level)}
            >
              <div class="pbt-check-item__main">
                <span class="pbt-badge">{String.upcase(to_string(chk.level))}</span>
                <span
                  :if={chk[:urgency_tier] && chk.urgency_tier != "verified"}
                  class={["pbt-badge", urgency_badge(chk.urgency_tier)]}
                >
                  {urgency_label(chk.urgency_tier)}
                </span>
                <span class="pbt-mono pbt-muted">{chk.code}</span>
                <span>{chk.message}</span>
              </div>
              <div :if={chk[:defend_recipe]} class="pbt-check-item__defend">
                <span class="pbt-muted">Local fix when ready:</span>
                <code class="pbt-defend-cmd">{chk.defend_recipe.command}</code>
              </div>
            </li>
          </ul>

          <p class="pbt-muted pbt-mono">
            Verification digest: {@crypto_probe_result.verification_digest}
          </p>

          <div class="pbt-probe-actions">
            <a class="pbt-btn pbt-btn--primary" href={@crypto_probe_result.report_prefill.forum_url}>
              Report Finding on Patchbay →
            </a>
            <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/ecc-pqc-migration-audit"}>
              Migration Playbook
            </a>
          </div>
        </div>

        <hr />

        <div class="pbt-stack-head">
          <div>
            <h2>Cryptographic Dependency &amp; CycloneDX 1.6 CBOM Audit</h2>
            <p>
              Paste <code>mix.lock</code>, <code>Cargo.toml</code>, <code>Cargo.lock</code>, <code>package-lock.json</code>, <code>uv.lock</code>, <code>go.mod</code>, or
              <code>name@version</code>
              lines to inventory ECC/RSA dependencies, distinguish app-owned upgrades from external chain or hardware rails, and generate a CycloneDX 1.6 CBOM.
            </p>
          </div>
          <div class="pbt-preset-row">
            <span class="pbt-muted">Samples:</span>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_crypto_stack"
              phx-value-sample="elixir"
            >
              Elixir / SIWA
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_crypto_stack"
              phx-value-sample="rust_cloak"
            >
              Rust / Cloak
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_crypto_stack"
              phx-value-sample="python_cli"
            >
              Python / CLI
            </button>
          </div>
        </div>

        <form phx-submit="run_crypto_audit" class="pbt-stack-form">
          <textarea
            name="manifest"
            rows="6"
            placeholder="Paste Cargo.toml, mix.lock, package-lock.json, uv.lock, or runtime pins (e.g. openssl@3.0.15, rustls@0.23.46, ring@0.17.14)…"
          >{@crypto_input}</textarea>
          <div class="pbt-stack-form__foot">
            <span class="pbt-muted pbt-mono">
              API: POST /api/v1/patchbay/security/check-crypto · MCP: patchbay_check_crypto
            </span>
            <button type="submit" class="pbt-btn pbt-btn--contrast">Audit Crypto &amp; CBOM</button>
          </div>
        </form>

        <p :if={@crypto_audit_error} class="pbt-alert pbt-alert--critical" role="alert">
          {@crypto_audit_error}
        </p>

        <div :if={@crypto_audit_result} class="pbt-stack-result">
          <div class="pbt-probe-summary">
            <span class={[
              "pbt-badge",
              if(@crypto_audit_result.ecc_exposed_count == 0,
                do: "pbt-badge--good",
                else: "pbt-badge--amber"
              )
            ]}>
              {format_int(@crypto_audit_result.ecc_exposed_count)} ECC/UPGRADE {if @crypto_audit_result.ecc_exposed_count ==
                                                                                     1,
                                                                                   do: "FINDING",
                                                                                   else:
                                                                                     "FINDINGS"}
            </span>
            <span class="pbt-mono">
              Scanned {pluralize(@crypto_audit_result.package_count, "package", "packages")} · {pluralize(
                @crypto_audit_result.crypto_dependency_count,
                "crypto dep",
                "crypto deps"
              )} · {format_int(@crypto_audit_result.pqc_ready_count)} PQC-ready · {pluralize(
                @crypto_audit_result.external_rail_count,
                "external rail",
                "external rails"
              )}
            </span>
          </div>

          <div :if={@crypto_audit_result.ready_packages != []} class="pbt-related-fixes">
            <h3>PQC-Capable Dependencies ({format_int(@crypto_audit_result.pqc_ready_count)})</h3>
            <div class="pbt-pill-group">
              <span :for={r <- @crypto_audit_result.ready_packages} class="pbt-badge pbt-badge--good">
                {r.package}{if r.installed_version, do: "@#{r.installed_version}", else: ""} · {Enum.join(
                  r.algorithms,
                  ", "
                )}
              </span>
            </div>
          </div>

          <div :if={@crypto_audit_result.findings != []} class="pbt-table-wrap">
            <table class="pbt-table">
              <thead>
                <tr>
                  <th>Dependency</th>
                  <th>Algorithms</th>
                  <th>Exposure &amp; Boundary</th>
                  <th>Recommended Action</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={f <- @crypto_audit_result.findings}>
                  <td>
                    <strong class="pbt-mono">
                      {f.package}{if f.installed_version, do: "@#{f.installed_version}", else: ""}
                    </strong>
                    <div class="pbt-muted">{f.ecosystem} · {humanize_slug(f.role)}</div>
                  </td>
                  <td>
                    <div class="pbt-pill-group">
                      <span :for={alg <- f.algorithms} class="pbt-mini-pill">{alg}</span>
                    </div>
                  </td>
                  <td>
                    <div class="pbt-pill-group">
                      <span class={[
                        "pbt-badge",
                        if(f.severity == "high", do: "pbt-badge--critical", else: "pbt-badge--amber")
                      ]}>
                        {humanize_slug(f.exposure)}
                      </span>
                      <span class="pbt-badge pbt-badge--cobalt">{humanize_slug(f.boundary)}</span>
                    </div>
                  </td>
                  <td>
                    <div>{f.remediation}</div>
                    <div :if={f[:defend_recipe]} class="pbt-finding-defend">
                      <code class="pbt-defend-cmd">{f.defend_recipe.command}</code>
                    </div>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <p class="pbt-muted pbt-mono">
            Verification digest: {@crypto_audit_result.verification_digest}
          </p>

          <div :if={@crypto_audit_result[:cbom]} class="pbt-code-card">
            <h3>CycloneDX 1.6 CBOM (JSON)</h3>
            <pre><code>{Jason.encode!(@crypto_audit_result.cbom, pretty: true)}</code></pre>
          </div>
        </div>

        <hr />

        <div id="migration-diff" class="pbt-stack-head">
          <div>
            <h2>Before vs. After Migration Diff Receipt</h2>
            <p>
              Paste a pre-migration manifest beside a post-migration manifest to generate a reproducible
              <code>receipt_digest</code>
              proving ECC findings were resolved without introducing regressions.
            </p>
          </div>
          <div class="pbt-preset-row">
            <span class="pbt-muted">Diff presets:</span>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_diff"
              phx-value-sample="rust_cloak"
            >
              Cloak: ring → aws-lc-rs
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_diff"
              phx-value-sample="openssl_trixie"
            >
              OpenSSL 3.0 → 3.5 + Py 50
            </button>
          </div>
        </div>

        <form phx-submit="run_crypto_diff" class="pbt-stack-form">
          <div class="pbt-diff-grid">
            <label>
              <span class="pbt-muted pbt-mono">Before manifest</span>
              <textarea
                name="before"
                rows="5"
                placeholder="Before migration (e.g. rustls@0.23.46, ring@0.17.14)…"
              >{@diff_before}</textarea>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">After manifest</span>
              <textarea
                name="after"
                rows="5"
                placeholder="After migration (e.g. rustls@0.23.46, aws-lc-rs@1.19.0)…"
              >{@diff_after}</textarea>
            </label>
          </div>
          <div class="pbt-stack-form__foot">
            <span class="pbt-muted pbt-mono">
              API: POST /api/v1/patchbay/security/diff-crypto · MCP: patchbay_diff_crypto
            </span>
            <button type="submit" class="pbt-btn pbt-btn--contrast">
              Generate Migration Receipt
            </button>
          </div>
        </form>

        <p :if={@diff_error} class="pbt-alert pbt-alert--critical" role="alert">{@diff_error}</p>

        <div :if={@diff_result} class="pbt-stack-result">
          <div class="pbt-probe-summary">
            <span class={[
              "pbt-badge",
              if(@diff_result.migration_verified?,
                do: "pbt-badge--post-math",
                else: "pbt-badge--amber"
              )
            ]}>
              {if @diff_result.migration_verified?,
                do: "MIGRATION VERIFIED",
                else: String.upcase(humanize_slug(@diff_result.status))}
            </span>
            <span class="pbt-mono">
              ECC findings: {format_int(@diff_result.ecc_exposed_before)} → {format_int(
                @diff_result.ecc_exposed_after
              )} · PQC-ready: {format_int(@diff_result.pqc_ready_before)} → {format_int(
                @diff_result.pqc_ready_after
              )}
            </span>
          </div>

          <div :if={@diff_result.resolved_findings != []} class="pbt-related-fixes">
            <h3>Resolved Findings ({format_int(length(@diff_result.resolved_findings))})</h3>
            <div class="pbt-pill-group">
              <span :for={item <- @diff_result.resolved_findings} class="pbt-badge pbt-badge--good">
                {item.package}{if item.version, do: "@#{item.version}", else: ""} resolved
              </span>
            </div>
          </div>

          <div :if={@diff_result.newly_pqc_ready != []} class="pbt-related-fixes">
            <h3>Newly PQC-Capable ({format_int(length(@diff_result.newly_pqc_ready))})</h3>
            <div class="pbt-pill-group">
              <span
                :for={item <- @diff_result.newly_pqc_ready}
                class="pbt-badge pbt-badge--post-math"
              >
                {item.package}{if item.version, do: "@#{item.version}", else: ""} · {Enum.join(
                  item.algorithms,
                  ", "
                )}
              </span>
            </div>
          </div>

          <div :if={@diff_result.new_findings != []} class="pbt-related-fixes">
            <h3>New Regressions ({format_int(length(@diff_result.new_findings))})</h3>
            <div class="pbt-pill-group">
              <span :for={item <- @diff_result.new_findings} class="pbt-badge pbt-badge--critical">
                {item.package} ({humanize_slug(item.status)})
              </span>
            </div>
          </div>

          <p class="pbt-muted pbt-mono">
            Receipt digest: {@diff_result.receipt_digest} · Before: {@diff_result.before_digest} · After: {@diff_result.after_digest}
          </p>
        </div>

        <hr />

        <div id="authority-inventory" class="pbt-stack-head">
          <div>
            <h2>On-Chain Authority Exposure Inventory (&ldquo;Embedded Firmware&rdquo; Check)</h2>
            <p>
              Audit a Safe multisig, Autolaunch treasury, Keyfleet fleet contract, or EOA admin to separate mutable contract controls from immutable Base/EVM L1
              <code>secp256k1</code>
              boundaries and check whether exposed owner keys can reach execution quorum.
            </p>
          </div>
          <div class="pbt-preset-row">
            <span class="pbt-muted">Presets:</span>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_authority_preset"
              phx-value-preset="autolaunch_safe"
            >
              Autolaunch Safe (3-of-5)
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_authority_preset"
              phx-value-preset="keyfleet_treasury"
            >
              Keyfleet Treasury
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_authority_preset"
              phx-value-preset="single_eoa_admin"
            >
              Single Hot EOA
            </button>
          </div>
        </div>

        <form phx-submit="run_authority_probe" class="pbt-probe-form">
          <span class="rg-select pbt-select">
            <select name="chain_id" aria-label="EVM chain for live RPC probe">
              <option value="8453" selected={@authority_live_chain_id == "8453"}>
                Base (8453)
              </option>
              <option value="1" selected={@authority_live_chain_id == "1"}>
                Ethereum (1)
              </option>
              <option value="10" selected={@authority_live_chain_id == "10"}>
                Optimism (10)
              </option>
              <option value="42161" selected={@authority_live_chain_id == "42161"}>
                Arbitrum (42161)
              </option>
            </select>
          </span>
          <input
            type="text"
            name="address"
            value={@authority_live_address}
            maxlength="42"
            placeholder="Inspect live Safe or EOA address via block-pinned RPC (0x…)"
            autocapitalize="none"
            autocorrect="off"
            spellcheck="false"
            required
          />
          <button
            type="submit"
            class="pbt-btn pbt-btn--contrast"
            disabled={@authority_probe_running?}
          >
            {if @authority_probe_running?, do: "Probing RPC…", else: "Inspect Live Address"}
          </button>
        </form>

        <form phx-submit="run_authority_check" class="pbt-stack-form">
          <div class="pbt-diff-grid">
            <label>
              <span class="pbt-muted pbt-mono">Label</span>
              <input type="text" name="label" value={@authority_label} />
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Contract / Treasury Address (optional)</span>
              <input
                type="text"
                name="address"
                value={@authority_address}
                maxlength="42"
                placeholder="0x…"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
              />
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Classification</span>
              <span class="rg-select pbt-select">
                <select name="classification">
                  <option
                    value="supported_safe"
                    selected={@authority_classification == "supported_safe"}
                  >
                    supported_safe (Multisig Safe)
                  </option>
                  <option value="safe_1_of_1" selected={@authority_classification == "safe_1_of_1"}>
                    safe_1_of_1 (1-of-1 Safe)
                  </option>
                  <option value="eoa" selected={@authority_classification == "eoa"}>
                    eoa (Single EOA)
                  </option>
                  <option
                    value="delegated_eoa"
                    selected={@authority_classification == "delegated_eoa"}
                  >
                    delegated_eoa (EIP-7702 EOA)
                  </option>
                  <option
                    value="unknown_contract"
                    selected={@authority_classification == "unknown_contract"}
                  >
                    unknown_contract
                  </option>
                  <option value="split" selected={@authority_classification == "split"}>
                    split
                  </option>
                </select>
              </span>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Threshold &amp; Chain ID</span>
              <div class="pbt-diff-grid">
                <input
                  type="number"
                  min="0"
                  name="threshold"
                  value={@authority_threshold}
                  aria-label="Signing threshold"
                />
                <input
                  type="number"
                  min="1"
                  name="chain_id"
                  value={@authority_chain_id}
                  aria-label="Chain ID"
                />
              </div>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Owner Addresses (one per line)</span>
              <textarea name="owner_addresses" rows="4">{@authority_owners}</textarea>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">
                Exposed Owners (signed on-chain / hot keys)
              </span>
              <textarea name="exposed_owners" rows="4">{@authority_exposed_owners}</textarea>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Safe Modules (optional, one per line)</span>
              <textarea name="modules" rows="2">{@authority_modules}</textarea>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Out-of-Band Recovery Mode</span>
              <span class="rg-select pbt-select">
                <select name="recovery_mode">
                  <option
                    value="human_multisig"
                    selected={@authority_recovery_mode == "human_multisig"}
                  >
                    human_multisig
                  </option>
                  <option
                    value="timelock_guardian"
                    selected={@authority_recovery_mode == "timelock_guardian"}
                  >
                    timelock_guardian
                  </option>
                  <option value="none" selected={@authority_recovery_mode == "none"}>
                    none
                  </option>
                </select>
              </span>
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Safe Guard Address (optional)</span>
              <input
                type="text"
                name="guard"
                value={@authority_guard}
                maxlength="42"
                placeholder="0x…"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
              />
            </label>
            <label>
              <span class="pbt-muted pbt-mono">Upgrade Admin Address (optional)</span>
              <input
                type="text"
                name="upgrade_admin"
                value={@authority_upgrade_admin}
                maxlength="42"
                placeholder="0x…"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
              />
            </label>
          </div>
          <label class="pbt-muted">
            <input
              type="checkbox"
              name="app_auth_coupled"
              value="true"
              checked={@authority_app_auth_coupled?}
            /> Off-chain agent auth (SIWA / API) shares keys with this treasury
          </label>
          <div class="pbt-stack-form__foot">
            <span class="pbt-muted pbt-mono">
              API: POST /api/v1/patchbay/security/check-authority · MCP: patchbay_check_authority
            </span>
            <button type="submit" class="pbt-btn pbt-btn--contrast">
              Analyze Authority Exposure
            </button>
          </div>
        </form>

        <p :if={@authority_error} class="pbt-alert pbt-alert--critical" role="alert">
          {@authority_error}
        </p>

        <div :if={@authority_result} class="pbt-stack-result">
          <div class="pbt-probe-summary">
            <span class={["pbt-badge", verdict_badge(@authority_result.verdict)]}>
              {String.upcase(to_string(@authority_result.verdict))}
            </span>
            <span class="pbt-mono">
              {@authority_result.label} · chain {@authority_result.chain_id} · {format_int(
                @authority_result.quorum_posture.threshold
              )}-of-{format_int(@authority_result.quorum_posture.owner_count)} · {format_int(
                @authority_result.quorum_posture.exposed_owner_count
              )} exposed · {format_int(@authority_result.quorum_posture.unexposed_owner_count)} unexposed
            </span>
          </div>

          <ul class="pbt-check-list">
            <li
              :for={chk <- @authority_result.checks}
              class={"pbt-check-item pbt-check-item--" <> to_string(chk.level)}
            >
              <span class="pbt-badge">{String.upcase(to_string(chk.level))}</span>
              <span class="pbt-mono pbt-muted">{chk.code}</span>
              <span>{chk.message}</span>
            </li>
          </ul>

          <div class="pbt-table-wrap">
            <table class="pbt-table">
              <thead>
                <tr>
                  <th>Authority Surface</th>
                  <th>Boundary</th>
                  <th>Algorithm</th>
                  <th>Migration Note</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={s <- @authority_result.surfaces}>
                  <td><strong>{s.surface}</strong></td>
                  <td>
                    <span class={[
                      "pbt-badge",
                      if(s.boundary == "mutable_in_contract",
                        do: "pbt-badge--post-math",
                        else: "pbt-badge--cobalt"
                      )
                    ]}>
                      {humanize_slug(s.boundary)}
                    </span>
                  </td>
                  <td class="pbt-mono">{s.algorithm}</td>
                  <td>{s.note}</td>
                </tr>
              </tbody>
            </table>
          </div>

          <div class="pbt-related-fixes">
            <h3>Rotation &amp; Containment Rehearsal Steps</h3>
            <ul class="pbt-check-list">
              <li :for={step <- @authority_result.rehearsal_steps} class="pbt-check-item">
                <span>{step}</span>
              </li>
            </ul>
          </div>

          <div
            :if={Map.has_key?(@authority_result, :onchain_observation)}
            class="pbt-related-fixes"
          >
            <h3>
              Live Block-Pinned Observation ({@authority_result.onchain_observation.chain_name} · Block #{format_int(
                @authority_result.onchain_observation.block_number
              )})
            </h3>
            <p class="pbt-muted pbt-mono">
              Block hash: {@authority_result.onchain_observation.block_hash} · Runtime bytecode: {pluralize(
                @authority_result.onchain_observation.bytecode_bytes,
                "byte",
                "bytes"
              )}
              <span :if={@authority_result.onchain_observation.safe_version}>
                · Safe v{@authority_result.onchain_observation.safe_version}
              </span>
              <span :if={@authority_result.onchain_observation.eip7702_delegate}>
                · EIP-7702 delegate {@authority_result.onchain_observation.eip7702_delegate}
              </span>
            </p>
            <div
              :if={@authority_result.onchain_observation.owner_exposure != []}
              class="pbt-table-wrap"
            >
              <table class="pbt-table">
                <thead>
                  <tr>
                    <th>Signer Address</th>
                    <th>Kind</th>
                    <th>Nonce</th>
                    <th>On-Chain Key Exposure</th>
                    <th>Detail</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={ow <- @authority_result.onchain_observation.owner_exposure}>
                    <td class="pbt-mono">{ow.address}</td>
                    <td class="pbt-mono">{humanize_slug(ow.signer_kind)}</td>
                    <td class="pbt-mono">
                      {if is_nil(ow.nonce), do: "—", else: format_int(ow.nonce)}
                    </td>
                    <td>
                      <span class={[
                        "pbt-badge",
                        if(ow.public_key_exposed_onchain?,
                          do: "pbt-badge--critical",
                          else: "pbt-badge--good"
                        )
                      ]}>
                        {if ow.public_key_exposed_onchain?, do: "EXPOSED", else: "UNEXPOSED ON CHAIN"}
                      </span>
                    </td>
                    <td>{ow.note}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <p
              :for={caveat <- @authority_result.onchain_observation.caveats}
              class="pbt-muted"
            >
              {caveat}
            </p>
          </div>

          <p class="pbt-muted pbt-mono">
            Verification digest: {@authority_result.verification_digest}
          </p>
        </div>
      </section>

      <section
        :if={@tab == "crypto"}
        id="post-math-proof-verifier"
        class="pbt-panel pbt-diag-body pbt-post-math-panel"
      >
        <div class="pbt-stack-head">
          <div>
            <div class="pbt-post-math-title-row">
              <h2><PostMath.mark size={14} /> Verify Techtree Post-Math Proof Bundle</h2>
              <PostMath.badge state={:live} label="Offline Verifier · ML-DSA-65 + Ed25519" />
            </div>
            <p class="pbt-muted">
              Verify a signed <code>techtree.post-math.proof.v1alpha1</code>
              bundle offline: recomputes RFC 8785 digests, checks Ed25519, FIPS 204 ML-DSA-65, or hybrid signatures, enforces <code>sorry_count == 0</code>, and refuses
              <code>unconditional</code>
              claims that hide custom axioms.
            </p>
          </div>
          <div class="pbt-preset-row">
            <span class="pbt-muted">Signed samples:</span>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_proof"
              phx-value-sample="lean_unconditional"
            >
              Unconditional Lean 4 (ML-DSA-65)
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_proof"
              phx-value-sample="lean_conditional_eth"
            >
              Conditional ETH Axiom (Hybrid)
            </button>
            <button
              type="button"
              class="pbt-mini-pill pbt-mini-pill--btn"
              phx-click="load_sample_proof"
              phx-value-sample="tls_downgrade_conformance"
            >
              TLS Downgrade Conformance (ML-DSA-65)
            </button>
          </div>
        </div>

        <form phx-submit="run_proof_verify" class="pbt-stack-form">
          <textarea
            name="proof"
            rows="10"
            placeholder="Paste a techtree.post-math.proof.v1alpha1 JSON document or load a freshly signed sample above…"
            required
          >{@proof_input}</textarea>
          <div class="pbt-stack-form__foot">
            <span class="pbt-muted pbt-mono">
              API: POST /api/v1/patchbay/security/verify-proof · MCP: patchbay_verify_proof
            </span>
            <button type="submit" class="pbt-btn pbt-btn--contrast">
              Verify Proof Bundle
            </button>
          </div>
        </form>

        <p :if={@proof_error} class="pbt-alert pbt-alert--critical" role="alert">
          {@proof_error}
        </p>

        <div :if={@proof_result} class="pbt-stack-result">
          <div class="pbt-probe-summary">
            <span class="pbt-badge pbt-badge--good">VERIFIED</span>
            <span class={[
              "pbt-badge",
              if(@proof_result.post_quantum_signed?,
                do: "pbt-badge--post-math",
                else: "pbt-badge--amber"
              )
            ]}>
              {String.upcase(@proof_result.signer_algorithm)}
            </span>
            <span class="pbt-mono">
              {@proof_result.report_kind} · attestation: {@proof_result.attestation}
            </span>
          </div>

          <div
            :if={@proof_result.report_kind == "FormalProofReport"}
            class="pbt-related-fixes"
          >
            <p class="pbt-mono">
              Theorem: <strong>{@proof_result.summary.theorem_name}</strong>
              ({@proof_result.summary.prover}) · sorry_count: {format_int(
                @proof_result.summary.sorry_count
              )} · classification:
              <span class={[
                "pbt-badge",
                if(@proof_result.summary.unconditional?,
                  do: "pbt-badge--good",
                  else: "pbt-badge--amber"
                )
              ]}>
                {String.upcase(@proof_result.summary.claim_classification)}
              </span>
            </p>
            <p :if={@proof_result.summary.custom_axioms != []} class="pbt-alert pbt-alert--amber">
              Conditional custom axioms detected: {Enum.join(
                @proof_result.summary.custom_axioms,
                ", "
              )}
            </p>
            <p :if={(@proof_result.summary.axioms_used || []) != []} class="pbt-muted pbt-mono">
              All axioms: {Enum.join(@proof_result.summary.axioms_used, ", ")}
            </p>
          </div>

          <div
            :if={@proof_result.report_kind == "CryptoConformanceReport"}
            class="pbt-related-fixes"
          >
            <p class="pbt-mono">
              Target: <strong>{@proof_result.summary.target}</strong>
              · Verdict: {String.upcase(@proof_result.summary.verdict)} · {format_int(
                @proof_result.summary.passed_checks
              )}/{pluralize(@proof_result.summary.total_checks, "check", "checks")} verified
            </p>
          </div>

          <p class="pbt-muted pbt-mono">
            Report digest: {@proof_result.report_digest} · Signer key_id: {@proof_result.signer_key_id}
          </p>
        </div>
      </section>
    </main>
    """
  end

  defp start_probe(socket, url, method, req_body) do
    url = String.trim(url || "")
    method = if method in ~w(GET POST HEAD), do: method, else: "GET"
    req_body = if is_binary(req_body), do: req_body, else: ""

    case Limits.spend(:patchbay_endpoint_probes, socket.assigns.visitor) do
      :ok ->
        {:noreply,
         socket
         |> assign(
           tab: "endpoint",
           url: url,
           method: method,
           req_body: req_body,
           probe_running?: true,
           probe_error: nil,
           probe_result: nil
         )
         |> start_async(:probe, fn -> PaymentEndpoint.probe(url, method, body: req_body) end)}

      :limited ->
        {:noreply,
         assign(socket,
           tab: "endpoint",
           url: url,
           method: method,
           req_body: req_body,
           probe_running?: false,
           probe_error: "Probe limit reached (20/minute). Wait a moment and try again."
         )}
    end
  end

  defp verdict_badge(:pass), do: "pbt-badge--good"
  defp verdict_badge(:warn), do: "pbt-badge--amber"
  defp verdict_badge(_fail), do: "pbt-badge--critical"

  defp urgency_badge("fix_now"), do: "pbt-badge--critical"
  defp urgency_badge("prepare_soon"), do: "pbt-badge--amber"
  defp urgency_badge("track_and_plan"), do: "pbt-badge--cobalt"
  defp urgency_badge(_), do: "pbt-badge--good"

  defp urgency_label("fix_now"), do: "FIX NOW"
  defp urgency_label("prepare_soon"), do: "PREPARE SOON (HNDL)"
  defp urgency_label("track_and_plan"), do: "TRACK & PLAN"
  defp urgency_label(_), do: "VERIFIED"

  defp format_int(n) when is_integer(n),
    do: n |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp format_int(other), do: to_string(other)

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_int(n)} #{plural}"

  defp humanize_slug(nil), do: "—"
  defp humanize_slug("tls_1_3_enforced"), do: "TLS 1.3 enforced"
  defp humanize_slug("tls_1_2_downgrade_accepted"), do: "TLS 1.2 downgrade accepted"
  defp humanize_slug("mutable_in_contract"), do: "Mutable in contract"

  defp humanize_slug(slug) when is_binary(slug) or is_atom(slug) do
    slug
    |> to_string()
    |> String.replace("_", " ")
    |> String.replace(~r/\btls 1 (\d)\b/i, "TLS 1.\\1")
    |> String.replace(~r/\bl1\b/i, "L1")
    |> String.replace(~r/\beoa\b/i, "EOA")
    |> String.replace(~r/\bpqc\b/i, "PQC")
    |> String.replace(~r/\becc\b/i, "ECC")
    |> String.replace(~r/\btls\b/i, "TLS")
    |> capitalize_first()
  end

  defp humanize_slug(other), do: to_string(other)

  defp capitalize_first(""), do: ""

  defp capitalize_first(str) do
    {first, rest} = String.split_at(str, 1)
    String.upcase(first) <> rest
  end
end
