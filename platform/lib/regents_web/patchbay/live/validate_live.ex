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
  alias RegentsWeb.Components.PostMath
  alias RegentsWeb.Patchbay.{BreakUiFixtures, Format, ValidateCryptoTab, ValidateTabs}
  alias RegentsWeb.Showcase.BreakUi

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
       scoreboard_running?: false,
       scoreboard_error: nil,
       scoreboard_result: nil,
       hosts_page: 1,
       findings_page: 1,
       owner_exposure_page: 1,
       matches_page: 1,
       probe_checks_page: 1,
       crypto_checks_page: 1,
       crypto_urgency_rubric: CryptoGuidance.urgency_rubric(),
       crypto_stack_solutions: CryptoGuidance.stack_solutions(),
       break_ui_mode: :demo,
       break_ui_dir: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo
    break_ui_dir = if BreakUi.enabled?() and BreakUi.rtl?(params), do: "rtl", else: nil
    tab = if params["tab"] in @tabs, do: params["tab"], else: "endpoint"

    if break_ui_mode != :demo do
      {:noreply, apply_break_ui_validate(socket, params, tab, break_ui_mode, break_ui_dir)}
    else
      {:noreply, apply_live_validate(socket, params, tab, break_ui_dir)}
    end
  end

  defp apply_break_ui_validate(socket, params, tab, break_ui_mode, break_ui_dir) do
    fx = BreakUiFixtures.validate_assigns(break_ui_mode)

    socket
    |> assign(fx)
    |> assign(
      tab: tab,
      url: param_url(params["url"], fx.url, reject_blank?: true),
      method: param_method(params["method"], fx.method),
      hosts_page: 1,
      findings_page: 1,
      owner_exposure_page: 1,
      matches_page: 1,
      probe_checks_page: 1,
      crypto_checks_page: 1,
      break_ui_mode: break_ui_mode,
      break_ui_dir: break_ui_dir
    )
  end

  defp apply_live_validate(socket, params, tab, break_ui_dir) do
    socket =
      if socket.assigns[:break_ui_mode] != :demo,
        do: assign(socket, BreakUiFixtures.validate_assigns(:empty)),
        else: socket

    assign(socket,
      tab: tab,
      url: param_url(params["url"], socket.assigns.url, reject_blank?: false),
      method: param_method(params["method"], socket.assigns.method),
      break_ui_mode: :demo,
      break_ui_dir: break_ui_dir
    )
  end

  defp param_url(raw, fallback, opts) when is_binary(raw) do
    trimmed = String.trim(raw)
    if Keyword.get(opts, :reject_blank?) and trimmed == "", do: fallback, else: trimmed
  end

  defp param_url(_raw, fallback, _opts), do: fallback

  defp param_method(method, _fallback) when method in ~w(GET POST HEAD), do: method
  defp param_method(_method, fallback), do: fallback

  @impl true
  def handle_event("select_tab", %{"tab" => tab}, socket) when tab in @tabs do
    query =
      [tab: tab]
      |> then(fn q ->
        if BreakUi.enabled?() and socket.assigns[:break_ui_mode] not in [nil, :demo],
          do: q ++ [data: Atom.to_string(socket.assigns.break_ui_mode)],
          else: q
      end)
      |> then(fn q ->
        if BreakUi.enabled?() and socket.assigns[:break_ui_dir] == "rtl",
          do: q ++ [dir: "rtl"],
          else: q
      end)

    {:noreply, push_patch(socket, to: ~p"/patchbay/validate?#{query}")}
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
               stack_result: result,
               matches_page: 1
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
               crypto_audit_result: result,
               findings_page: 1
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
            {:noreply,
             assign(updated,
               authority_error: nil,
               authority_result: result,
               owner_exposure_page: 1
             )}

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

  def handle_event("paginate_validate", %{"section" => section, "page" => raw_page}, socket) do
    page = Format.parse_page(raw_page)

    assign_key =
      case section do
        "hosts" -> :hosts_page
        "findings" -> :findings_page
        "owner_exposure" -> :owner_exposure_page
        "matches" -> :matches_page
        "probe_checks" -> :probe_checks_page
        "crypto_checks" -> :crypto_checks_page
        _ -> nil
      end

    if assign_key, do: {:noreply, assign(socket, assign_key, page)}, else: {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp parse_chain_id(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} -> n
      _ -> 8453
    end
  end

  defp parse_chain_id(_), do: 8453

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
    {:noreply,
     assign(socket,
       probe_running?: false,
       probe_result: result,
       probe_error: nil,
       probe_checks_page: 1
     )}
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
       crypto_probe_error: nil,
       crypto_checks_page: 1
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
       authority_result: result,
       owner_exposure_page: 1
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
       scoreboard_result: snapshot,
       hosts_page: 1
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

      <div class="pbt-tabs pbt-diag-tabs" role="tablist" aria-label="Diagnostic tools">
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
        probe_checks_page={@probe_checks_page}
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
        matches_page={@matches_page}
      />

      <%!-- TAB 4: CRYPTO & PQC AUDIT --%>
      <ValidateCryptoTab.crypto_tab
        :if={@tab == "crypto"}
        scoreboard_running?={@scoreboard_running?}
        scoreboard_error={@scoreboard_error}
        scoreboard_result={@scoreboard_result}
        crypto_urgency_rubric={@crypto_urgency_rubric}
        crypto_stack_solutions={@crypto_stack_solutions}
        crypto_url={@crypto_url}
        crypto_probe_running?={@crypto_probe_running?}
        crypto_probe_error={@crypto_probe_error}
        crypto_probe_result={@crypto_probe_result}
        crypto_input={@crypto_input}
        crypto_audit_error={@crypto_audit_error}
        crypto_audit_result={@crypto_audit_result}
        diff_before={@diff_before}
        diff_after={@diff_after}
        diff_error={@diff_error}
        diff_result={@diff_result}
        authority_label={@authority_label}
        authority_address={@authority_address}
        authority_chain_id={@authority_chain_id}
        authority_classification={@authority_classification}
        authority_threshold={@authority_threshold}
        authority_owners={@authority_owners}
        authority_exposed_owners={@authority_exposed_owners}
        authority_modules={@authority_modules}
        authority_guard={@authority_guard}
        authority_upgrade_admin={@authority_upgrade_admin}
        authority_recovery_mode={@authority_recovery_mode}
        authority_app_auth_coupled?={@authority_app_auth_coupled?}
        authority_live_address={@authority_live_address}
        authority_live_chain_id={@authority_live_chain_id}
        authority_probe_running?={@authority_probe_running?}
        authority_error={@authority_error}
        authority_result={@authority_result}
        hosts_page={@hosts_page}
        findings_page={@findings_page}
        owner_exposure_page={@owner_exposure_page}
        crypto_checks_page={@crypto_checks_page}
      />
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
end
