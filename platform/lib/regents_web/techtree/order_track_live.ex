defmodule RegentsWeb.Techtree.OrderTrackLive do
  @moduledoc """
  Token-authenticated and owner-aware live tracking page for Techtree Uplift
  Factory orders at `/techtree/track/:id`.

  Allows permissionless `$1` USDC Base x402 and Tempo MPP buyers to watch their
  run update in real time without creating a Regents account by passing the
  signed `status_token` in the URL fragment (`#token=<status_token>`, read
  client-side by `OrderTrackToken` so the token never hits server logs or
  `Referer` headers) or pasting it into the unlock form. Signed-in Privy users
  whose account owns the order (including orders submitted by their paired
  agent) unlock automatically.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Regent.Primitives
  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    AdoptionGate,
    Order,
    SkillDiff,
    SkillPreflight
  }

  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.PublicDocuments
  alias RegentsWeb.Showcase.BreakUi

  alias RegentsWeb.Techtree.{
    BreakUiFixtures,
    Format,
    Layouts,
    Outage,
    Services,
    SkillsX402Controller
  }

  alias RegentsWeb.Techtree.Components.{AdoptionGateEvidence, SkillInsights, UpliftProcess}

  @impl true
  def mount(%{"id" => id} = params, _session, socket) do
    mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    if BreakUi.enabled?() and mode != :demo do
      {:ok,
       socket
       |> assign(
         diff_mode: "side_by_side",
         case_filter: "all",
         cases_page: 1,
         selected_case: nil,
         subscribed_order_id: nil,
         break_ui_mode: mode
       )
       |> assign(BreakUiFixtures.order_track_assigns(mode, id))}
    else
      socket =
        socket
        |> assign(
          page_title: "Live Uplift Tracker — Techtree",
          order_id: id,
          auth_mode: :locked,
          signed_in_human?: safe_human_actor(socket) != nil,
          token_error: nil,
          status_token: nil,
          claim_notice: nil,
          order: nil,
          preflight: nil,
          skill_diff: nil,
          intake_cases: %{},
          delivered_manifest: nil,
          autofa_diagnosis: nil,
          delivered_report_html: nil,
          delivered_sha256: nil,
          delivered_size: nil,
          agent_name: nil,
          diff_mode: "side_by_side",
          case_filter: "all",
          cases_page: 1,
          selected_case: nil,
          subscribed_order_id: nil
        )

      socket =
        case Ecto.UUID.cast(id) do
          {:ok, uuid} ->
            socket
            |> assign(:order_id, uuid)
            |> maybe_unlock_for_signed_in_owner(uuid)

          :error ->
            assign(socket, :token_error, "That order ID is not a valid UUID.")
        end

      {:ok, socket}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    if BreakUi.enabled?() do
      mode = BreakUi.mode(params)

      if mode != :demo do
        id = params["id"] || socket.assigns.order_id

        {:noreply,
         socket
         |> assign(break_ui_mode: mode)
         |> assign(BreakUiFixtures.order_track_assigns(mode, id))}
      else
        {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("authenticate_token", %{"token" => token}, socket) when is_binary(token) do
    case SkillsX402Controller.verify_status_token_for_order(socket.assigns.order_id, token) do
      {:ok, %Order{} = order} ->
        {:noreply,
         socket
         |> assign(auth_mode: :token, status_token: String.trim(token), token_error: nil)
         |> load_unlocked_order(order)}

      :database_down ->
        {:noreply,
         assign(socket, :token_error, "Order status could not be reached right now. Try again.")}

      _ ->
        {:noreply,
         assign(
           socket,
           :token_error,
           "That status token is invalid or does not match this order."
         )}
    end
  end

  def handle_event("authenticate_token", _params, socket) do
    {:noreply,
     assign(socket, :token_error, "Paste your status_token from the 201 Created receipt.")}
  end

  def handle_event("set_diff_mode", %{"mode" => mode}, socket)
      when mode in ["side_by_side", "unified"] do
    {:noreply, assign(socket, :diff_mode, mode)}
  end

  def handle_event("filter_cases", %{"filter" => filter}, socket)
      when filter in ~w(all improved regressed flaky same) do
    {:noreply, assign(socket, case_filter: filter, cases_page: 1)}
  end

  def handle_event("cases_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :cases_page, Format.parse_page(page))}
  end

  def handle_event("toggle_case", %{"case" => case_id}, socket) when is_binary(case_id) do
    next = if socket.assigns.selected_case == case_id, do: nil, else: case_id
    {:noreply, assign(socket, :selected_case, next)}
  end

  def handle_event("claim_order", _params, socket) do
    human = safe_human_actor(socket)
    order = socket.assigns.order

    if socket.assigns.auth_mode == :token and human != nil and match?(%Order{}, order) do
      case Factory.claim_x402_order_for_human(order, human) do
        {:ok, updated} ->
          {:noreply,
           socket
           |> assign(
             auth_mode: :owner,
             claim_notice:
               "Linked to your Regents account. This order now appears in Account → Orders."
           )
           |> load_unlocked_order(updated)}

        {:error, reason} ->
          {:noreply,
           assign(
             socket,
             :claim_notice,
             Factory.format_error(reason, "Order could not be linked right now.")
           )}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:order_updated, updated_id}, socket) do
    if authorized_update?(socket.assigns, updated_id) do
      {:noreply, refresh_unlocked_order(socket, updated_id)}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp authorized_update?(%{auth_mode: auth_mode, order_id: order_id}, updated_id),
    do: auth_mode in [:owner, :token] and updated_id == order_id

  defp refresh_unlocked_order(socket, updated_id) do
    case fetch_authorized_order(socket, updated_id) do
      %Order{} = refreshed ->
        socket
        |> load_unlocked_order(refreshed)
        |> RegentsWeb.TabBadge.notify(reason: "order_updated")

      nil ->
        socket
    end
  end

  defp fetch_authorized_order(%{assigns: %{auth_mode: :owner}} = socket, updated_id) do
    read_order(fn -> Factory.get_my_order(updated_id, actor: safe_human_actor(socket)) end)
  end

  defp fetch_authorized_order(
         %{assigns: %{auth_mode: :token, status_token: token}},
         updated_id
       )
       when is_binary(token) do
    case SkillsX402Controller.verify_status_token_for_order(updated_id, token) do
      {:ok, %Order{} = order} -> order
      _ -> nil
    end
  end

  defp fetch_authorized_order(_socket, _updated_id), do: nil

  defp read_order(fun) do
    case Outage.read(fun) do
      {:ok, {:ok, %Order{} = order}} -> order
      _ -> nil
    end
  end

  defp maybe_unlock_for_signed_in_owner(socket, uuid) do
    with actor when not is_nil(actor) <- safe_human_actor(socket),
         %Order{} = order <- read_order(fn -> Factory.get_my_order(uuid, actor: actor) end) do
      socket
      |> assign(auth_mode: :owner, token_error: nil)
      |> load_unlocked_order(order)
    else
      _ -> socket
    end
  end

  defp safe_human_actor(%{assigns: %{access_context: _}} = socket),
    do: Identity.human_actor(socket)

  defp safe_human_actor(_socket), do: nil

  defp load_unlocked_order(socket, %Order{} = order) do
    socket = maybe_subscribe(socket, order.id)
    artifacts = read_order(fn -> Factory.get_order_artifacts_for_insight(order.id) end)
    material_archive = artifacts && artifacts.material_archive
    intake = inspect_material_intake(order, material_archive)
    delivered_pkg = load_delivered_package(order, artifacts)
    delivered_manifest = build_delivered_manifest(delivered_pkg)

    assign(socket,
      page_title: "#{order.title} — Live Uplift Tracker",
      order: order,
      preflight: order_preflight(order, intake, delivered_manifest),
      skill_diff: build_order_skill_diff(order, delivered_manifest, artifacts),
      intake_cases: merge_intake_cases(order, material_archive, delivered_pkg),
      delivered_manifest: delivered_manifest,
      autofa_diagnosis: extract_autofa_diagnosis(order, artifacts),
      delivered_report_html: render_delivered_report(delivered_pkg),
      delivered_sha256: resolve_delivered_sha256(delivered_pkg, artifacts, order),
      delivered_size: resolve_delivered_size(delivered_pkg, artifacts),
      agent_name: resolve_paired_agent_name(order.agent_wallet)
    )
  end

  defp order_preflight(%Order{lane: :skills} = order, intake, delivered_manifest),
    do: SkillPreflight.from_order(order, intake, delivered_manifest)

  defp order_preflight(_order, _intake, _delivered_manifest), do: nil

  defp merge_intake_cases(%Order{lane: :skills} = order, material_archive, delivered_pkg) do
    intake_cases = extract_material_cases(order, material_archive)
    Map.merge((delivered_pkg && delivered_pkg.final_cases) || %{}, intake_cases)
  end

  defp merge_intake_cases(_order, _material_archive, delivered_pkg),
    do: (delivered_pkg && delivered_pkg.final_cases) || %{}

  defp resolve_delivered_sha256(%{sha256: sha}, _artifacts, _order) when is_binary(sha), do: sha
  defp resolve_delivered_sha256(_pkg, %{staged_sha256: sha}, _order) when is_binary(sha), do: sha

  defp resolve_delivered_sha256(_pkg, _artifacts, %Order{staged_sha256: sha}) when is_binary(sha),
    do: sha

  defp resolve_delivered_sha256(_pkg, _artifacts, _order), do: nil

  defp resolve_delivered_size(%{size: size}, _artifacts) when is_integer(size), do: size

  defp resolve_delivered_size(_pkg, %{staged_archive: bytes}) when is_binary(bytes),
    do: byte_size(bytes)

  defp resolve_delivered_size(_pkg, _artifacts), do: nil

  defp inspect_material_intake(%Order{lane: :skills} = order, bytes) when is_binary(bytes) do
    env_mode = order.runbook && order.runbook.env_mode

    case Package.inspect_skills_intake(bytes,
           allow_synthesized_env: Order.synthesized_env?(order),
           allow_adoption_gate: AdoptionGate.adoption_gate_env_mode?(env_mode)
         ) do
      {:ok, info} -> info
      _ -> nil
    end
  end

  defp inspect_material_intake(_order, _bytes), do: nil

  defp extract_material_cases(%Order{} = order, bytes) when is_binary(bytes),
    do:
      SkillDiff.extract_intake_cases(bytes, allow_synthesized_env: Order.synthesized_env?(order))

  defp extract_material_cases(_order, _bytes), do: %{}

  defp load_delivered_package(%Order{state: :delivered}, %{staged_archive: bytes})
       when is_binary(bytes) do
    case Package.read(bytes) do
      {:ok, verified} -> verified
      _ -> nil
    end
  end

  defp load_delivered_package(_order, _artifacts), do: nil

  defp build_delivered_manifest(nil), do: nil

  defp build_delivered_manifest(pkg) do
    pkg.manifest
    |> maybe_put_map("original_skill_md", pkg.original_skill_md)
    |> maybe_put_map("selected_skill_md", pkg.selected_skill_md)
    |> maybe_put_map("skill_patch", pkg.skill_patch)
    |> maybe_put_map("adoption_md", pkg.adoption_md)
    |> maybe_put_map("env_evolution", pkg.env_evolution)
    |> maybe_put_map("specialization_verification", pkg.specialization_verification)
    |> maybe_put_map("adoption_gate_v1", pkg.adoption_gate)
  end

  defp build_order_skill_diff(%Order{lane: :skills} = order, manifest, artifacts)
       when not is_nil(manifest) do
    SkillDiff.build_for_delivery(
      manifest: manifest,
      material_archive: artifacts && artifacts.material_archive,
      package_archive: artifacts && artifacts.staged_archive,
      live_progress: order.live_progress || %{},
      allow_synthesized_env: Order.synthesized_env?(order)
    )
  end

  defp build_order_skill_diff(_order, _manifest, _artifacts), do: nil

  defp extract_autofa_diagnosis(%Order{state: :delivered, offer: "trace-autofa-v1"}, %{
         staged_archive: bytes
       })
       when is_binary(bytes) do
    with {:ok, entries} <- :erl_tar.extract({:binary, bytes}, [:compressed, :memory]),
         files = Map.new(entries, fn {path, content} -> {to_string(path), content} end),
         %{} = summary <- decode_map(files["eval/autofa/summary.json"]) do
      routing = decode_map(files["eval/autofa/uplift_routing.json"])
      %{summary: summary, recommendations: recommendations(routing)}
    else
      _ -> nil
    end
  end

  defp extract_autofa_diagnosis(_order, _artifacts), do: nil

  defp decode_map(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, %{} = map} -> map
      _ -> nil
    end
  end

  defp decode_map(_raw), do: nil

  defp recommendations(%{"recommendations" => [_ | _] = list}), do: list

  defp recommendations(%{"recommended_lane" => lane} = routing)
       when is_binary(lane) and lane != "" do
    [%{"lane" => lane, "action" => routing["rationale"] || lane}]
  end

  defp recommendations(_routing), do: []

  defp resolve_paired_agent_name(wallet) when is_binary(wallet) and wallet != "" do
    case Map.get(Factory.paired_agent_names([wallet]), String.downcase(wallet)) do
      %{name: name} -> name
      _ -> nil
    end
  end

  defp resolve_paired_agent_name(_wallet), do: nil

  defp render_delivered_report(%{report: report}) when is_binary(report),
    do: PublicDocuments.html(report)

  defp render_delivered_report(_pkg), do: nil

  defp maybe_subscribe(socket, order_id) do
    if connected?(socket) and socket.assigns.subscribed_order_id != order_id do
      Phoenix.PubSub.subscribe(Regents.PubSub, Factory.order_topic(order_id))
      assign(socket, :subscribed_order_id, order_id)
    else
      socket
    end
  end

  defp maybe_put_map(map, _key, nil), do: map
  defp maybe_put_map(map, key, value), do: Map.put(map, key, value)

  @impl true
  def render(assigns) do
    assigns = assign_new(assigns, :cases_page, fn -> 1 end)

    ~H"""
    <Layouts.page wide flush>
      <div id="account-shell" class="account-shell">
        <.opening
          eyebrow="Techtree · Live Uplift Tracker"
          title={if @order, do: @order.title, else: "Track your Skill Uplift"}
          line={
            if @order,
              do:
                "Real-time pipeline telemetry, search curve, and verified package download for order #{String.slice(@order.id, 0, 8)}…",
              else:
                "Unlock with the signed status_token from your HTTP 201 receipt or sign in with the paired Regents account."
          }
          rise={false}
          book_call={false}
        />
        <div id="route-content" class="account-shell__body">
          <article id="order-track-page" class="account-page rg-utility project-page">
            <div id="order-track-token-hook" phx-hook="OrderTrackToken" class="account-stack">
              <section
                :if={@auth_mode == :locked}
                id="order-track-unlock"
                class="account-panel"
                aria-labelledby="order-track-unlock-title"
              >
                <h2 id="order-track-unlock-title">Unlock live tracker</h2>
                <p class="project-note">
                  If you opened a <code>tracking_url</code>
                  with <code>#token=…</code>, this page unlocks
                  automatically without sending the token in URL query strings. Otherwise paste your
                  <code>status_token</code> below.
                </p>

                <Primitives.notice :if={@token_error} id="order-track-error" tone="warning">
                  {@token_error}
                </Primitives.notice>

                <form
                  id="order-track-token-form"
                  phx-submit="authenticate_token"
                  class="project-form"
                >
                  <div class="rg-field">
                    <label for="order-track-token-input">Order status token</label>
                    <input
                      id="order-track-token-input"
                      type="password"
                      name="token"
                      maxlength="512"
                      required
                      autocomplete="off"
                      placeholder="Paste status_token from 201 Created response"
                      class="rg-input"
                    />
                  </div>
                  <button type="submit" class="rg-button rg-button--primary">
                    Open live run
                  </button>
                </form>
              </section>

              <div :if={@order} id="order-track-live-view" class="account-stack">
                <section class="account-panel" aria-labelledby="track-status-title">
                  <div class="project-verdict__head">
                    <h2 id="track-status-title">Live order status</h2>
                    <Primitives.status tone={state_tone(@order.state)}>
                      {state_label(@order.state)}
                    </Primitives.status>
                    <span :if={Order.active?(@order)} class="skill-live-indicator">
                      Live updates active
                    </span>
                  </div>

                  <p
                    :if={present?(@order.agent_wallet)}
                    id="track-agent-attribution"
                    class="project-note"
                  >
                    Submitted by paired agent
                    <strong :if={present?(@agent_name)}>{@agent_name}</strong>
                    <code title={@order.agent_wallet}>{short_wallet(@order.agent_wallet)}</code>
                  </p>

                  <Primitives.notice :if={@claim_notice} id="track-claim-notice" tone="info">
                    {@claim_notice}
                  </Primitives.notice>

                  <Primitives.notice
                    :if={@order.disputed_at}
                    id="track-dispute-notice"
                    tone="warning"
                  >
                    A Stripe payment dispute is recorded for this order; automated release is paused until resolved.
                  </Primitives.notice>

                  <Primitives.notice
                    :if={
                      @order.refunded_at ||
                        @order.refund_state in [:refund_due, :refund_submitted, :refund_failed]
                    }
                    id="track-refund-notice"
                    tone={if @order.refund_state == :refund_failed, do: "warning", else: "info"}
                  >
                    {track_refund_line(@order)}
                  </Primitives.notice>

                  <div class="project-download__action">
                    <a
                      :if={
                        Order.stripe_rail?(@order) and @order.state == :awaiting_payment and
                          is_nil(@order.paid_at) and Order.stripe_checkout_url(@order)
                      }
                      id="track-stripe-checkout-btn"
                      href={Order.stripe_checkout_url(@order)}
                      class="rg-button rg-button--primary"
                      rel="noopener noreferrer"
                    >
                      Complete card checkout on Stripe ↗
                    </a>
                    <a
                      :if={@auth_mode == :owner}
                      href={~p"/techtree/account/orders/#{@order.id}"}
                      class="rg-button rg-button--secondary"
                    >
                      Open in Account <span class="tt-dir-arrow" aria-hidden="true">→</span> Orders
                    </a>
                    <a
                      :if={@auth_mode == :owner and is_binary(@order.delivered_project_id)}
                      href={~p"/techtree/account/projects/#{@order.delivered_project_id}"}
                      class="rg-button rg-button--primary"
                    >
                      Open delivered project
                    </a>
                    <button
                      :if={
                        @auth_mode == :token and @signed_in_human? and
                          is_nil(@order.human_account_id)
                      }
                      id="track-claim-account-btn"
                      type="button"
                      phx-click="claim_order"
                      class="rg-button rg-button--secondary"
                    >
                      Claim into my Regents account
                    </button>
                  </div>

                  <dl class="project-facts project-facts--row">
                    <div>
                      <dt>Lane</dt>
                      <dd>{Services.fetch!(@order.lane).name}</dd>
                    </div>
                    <div>
                      <dt>Payment rail</dt>
                      <dd>{track_rail_label(@order)}</dd>
                    </div>
                    <div>
                      <dt>Preferred model</dt>
                      <dd>
                        <code>{@order.preferred_model || "gemini-4-neon"}</code><span
                          :if={present?((@order.live_progress || %{})["target_harness"])}
                          class="project-note"
                        > · harness <code>{(@order.live_progress || %{})["target_harness"]}</code></span><span
                          :if={@order.runbook && present?(@order.runbook.target_effort)}
                          class="project-note"
                        > · {@order.runbook.target_effort} effort</span>
                      </dd>
                    </div>
                    <div :if={@order.runbook && present?(@order.runbook.env_mode)}>
                      <dt>Env mode</dt>
                      <dd>{SkillInsights.human_env_mode(@order.runbook.env_mode)}</dd>
                    </div>
                    <div :if={@order.material_sha256}>
                      <dt>Input SHA-256</dt>
                      <dd>
                        <code title={@order.material_sha256}>
                          {String.slice(@order.material_sha256, 0, 14)}…
                        </code>
                      </dd>
                    </div>
                    <div :if={@order.payment_transaction_hash}>
                      <dt>Payment tx</dt>
                      <dd>
                        <code title={@order.payment_transaction_hash}>
                          {String.slice(@order.payment_transaction_hash, 0, 14)}…
                        </code>
                      </dd>
                    </div>
                  </dl>
                </section>

                <section
                  class="account-panel"
                  aria-labelledby="track-process-title"
                >
                  <h2 id="track-process-title">Pipeline &amp; search progress</h2>
                  <SkillInsights.live_telemetry_panel order={@order} id_prefix="track" />
                  <UpliftProcess.workbench
                    id={"track-uplift-#{@order.id}"}
                    model={UpliftProcess.from_order(@order)}
                    compact
                  />

                  <div :if={live_events(@order) != []} id="track-live-timeline" class="skill-timeline">
                    <h3>Recent events</h3>
                    <ul>
                      <li :for={ev <- Enum.reverse(live_events(@order))}>
                        <strong>{SkillInsights.human_stage(ev["stage"])}</strong><span :if={
                          present?(ev["message"])
                        }> · {ev["message"]}</span>
                        <% formatted_at = Format.format_iso_at(ev["at"]) %>
                        <span :if={formatted_at} class="project-note"> ({formatted_at})</span>
                      </li>
                    </ul>
                  </div>
                </section>

                <AdoptionGateEvidence.result_card
                  :if={
                    is_map(@delivered_manifest && @delivered_manifest["adoption_gate_v1"]) or
                      is_map((@order.live_progress || %{})["adoption_gate_v1"])
                  }
                  id="track-adoption-gate-result"
                  gate={
                    (@delivered_manifest && @delivered_manifest["adoption_gate_v1"]) ||
                      (@order.live_progress || %{})["adoption_gate_v1"]
                  }
                />

                <SkillInsights.preflight_contract_card
                  :if={@preflight}
                  id="track-preflight-card"
                  preflight={@preflight}
                  lane={@order.lane}
                />

                <SkillInsights.env_evolution_card
                  :if={
                    @order.lane == :skills and
                      (is_map(@delivered_manifest && @delivered_manifest["env_evolution"]) or
                         is_map((@order.live_progress || %{})["env_evolution"]))
                  }
                  id="track-env-evolution"
                  env_evolution={
                    (@delivered_manifest && @delivered_manifest["env_evolution"]) ||
                      (@order.live_progress || %{})["env_evolution"]
                  }
                />

                <SkillInsights.specialization_verification_card
                  :if={
                    is_map(@delivered_manifest && @delivered_manifest["specialization_verification"]) or
                      is_map((@order.live_progress || %{})["specialization_verification"])
                  }
                  id="track-specialization-verification"
                  verification={
                    (@delivered_manifest && @delivered_manifest["specialization_verification"]) ||
                      (@order.live_progress || %{})["specialization_verification"]
                  }
                />

                <section
                  :if={@order.input_fileverse_url || @order.output_fileverse_url}
                  id="track-fileverse-card"
                  class="account-panel"
                  aria-labelledby="track-fileverse-title"
                >
                  <h2 id="track-fileverse-title">Fileverse.io artifacts</h2>
                  <div class="project-download__action">
                    <a
                      :if={@order.input_fileverse_url}
                      href={@order.input_fileverse_url}
                      target="_blank"
                      rel="noopener"
                      class="rg-button rg-button--secondary"
                    >
                      Open initial input on Fileverse.io ↗
                    </a>
                    <a
                      :if={@order.output_fileverse_url}
                      href={@order.output_fileverse_url}
                      target="_blank"
                      rel="noopener"
                      class="rg-button rg-button--primary"
                    >
                      Open final output on Fileverse.io ↗
                    </a>
                  </div>
                </section>

                <section
                  :if={@order.state == :delivered}
                  id="track-delivered-summary"
                  class="account-panel"
                  aria-labelledby="track-delivered-title"
                >
                  <div class="project-verdict__head">
                    <h2 id="track-delivered-title">Delivered verdict &amp; package</h2>
                    <Primitives.status
                      :if={@delivered_manifest}
                      tone={verdict_tone(@delivered_manifest["verdict"])}
                    >
                      {verdict_label(@delivered_manifest["verdict"])}
                    </Primitives.status>
                    <Primitives.status :if={is_nil(@delivered_manifest)} tone="success">
                      Delivered
                    </Primitives.status>
                  </div>

                  <p :if={@order.handoff_explanation} class="project-goal">
                    {@order.handoff_explanation}
                  </p>

                  <p :if={is_nil(@delivered_manifest)} class="project-note">
                    The verified uplift archive is ready to download below.
                  </p>

                  <dl
                    :if={is_map(@delivered_manifest && @delivered_manifest["summary"])}
                    class="project-facts project-facts--row"
                  >
                    <div>
                      <dt>Original</dt>
                      <dd>{summary_rate(@delivered_manifest["summary"], "original")}</dd>
                    </div>
                    <div>
                      <dt>Revised</dt>
                      <dd>{summary_rate(@delivered_manifest["summary"], "selected")}</dd>
                    </div>
                    <div>
                      <dt>Regressions</dt>
                      <dd>{Format.int(@delivered_manifest["summary"]["regressions"] || 0)}</dd>
                    </div>
                  </dl>

                  <div
                    :if={is_map(@autofa_diagnosis)}
                    id="track-autofa-diagnosis-card"
                    class="skill-timeline"
                  >
                    <h3>Automated Failure Analysis Summary</h3>
                    <dl class="project-facts project-facts--row">
                      <div>
                        <dt>Rollouts</dt>
                        <dd>{Format.int(@autofa_diagnosis.summary["rollout_count"] || 0)}</dd>
                      </div>
                      <div>
                        <dt>Pass Rate</dt>
                        <dd>{pct(@autofa_diagnosis.summary["pass_rate"])}</dd>
                      </div>
                      <div>
                        <dt>Cheating Preflight</dt>
                        <dd>
                          <code>{@autofa_diagnosis.summary["cheating_status"] || "clean"}</code>
                        </dd>
                      </div>
                      <div>
                        <dt>Execution Mode</dt>
                        <dd>
                          <code>{@autofa_diagnosis.summary["execution_mode"] || "deterministic_screen"}</code>
                        </dd>
                      </div>
                    </dl>
                    <ul :if={@autofa_diagnosis.recommendations != []}>
                      <li :for={rec <- Enum.take(@autofa_diagnosis.recommendations, 4)}>
                        <strong>{rec["lane"]}</strong> · {rec["action"]}
                      </li>
                    </ul>
                    <p class="project-note">
                      <a href="/techtree/failures">Browse Techtree Failure Library &amp; AST-audited detectors →</a>
                    </p>
                  </div>

                  <div class="project-download__action">
                    <form
                      :if={@auth_mode == :token and is_binary(@status_token)}
                      method="post"
                      action={package_download_path(@order)}
                    >
                      <input type="hidden" name="status_token" value={@status_token} />
                      <button
                        id="track-download-package-btn"
                        type="submit"
                        class="rg-button rg-button--primary"
                      >
                        Download verified .tar.gz
                      </button>
                    </form>
                    <a
                      :if={@auth_mode == :owner and is_binary(@order.delivered_project_id)}
                      id="track-owner-download-btn"
                      href={~p"/techtree/account/projects/#{@order.delivered_project_id}/package"}
                      class="rg-button rg-button--primary"
                      download
                    >
                      Download verified .tar.gz
                    </a>
                    <a
                      :if={
                        @auth_mode == :owner and is_nil(@order.delivered_project_id) and
                          is_binary(@delivered_sha256)
                      }
                      id="track-owner-fallback-download-btn"
                      href={package_download_path(@order)}
                      class="rg-button rg-button--primary"
                      download
                    >
                      Download verified .tar.gz
                    </a>
                    <span :if={is_integer(@delivered_size)} class="project-note">
                      {format_bytes(@delivered_size)}
                    </span>
                  </div>

                  <dl :if={is_binary(@delivered_sha256)} class="project-facts">
                    <div>
                      <dt>Package SHA-256</dt>
                      <dd class="project-checksum">
                        <code id="track-package-sha256">{@delivered_sha256}</code>
                        <Primitives.copy_icon
                          id="track-package-sha256-copy"
                          text={@delivered_sha256}
                          label="Copy package SHA-256"
                        />
                      </dd>
                    </div>
                  </dl>
                </section>

                <SkillInsights.skill_diff_viewer
                  :if={@skill_diff}
                  id="track-skill-diff"
                  diff={@skill_diff}
                  mode={@diff_mode}
                />

                <SkillInsights.case_flip_matrix
                  :if={@delivered_manifest && is_list(@delivered_manifest["cases"])}
                  id="track-cases"
                  cases={@delivered_manifest["cases"]}
                  intake_cases={@intake_cases}
                  filter={@case_filter}
                  page={@cases_page}
                  selected_case={@selected_case}
                />

                <SkillInsights.deployment_guardrails_card
                  :if={@order.state == :delivered and @order.lane == :skills and @delivered_manifest}
                  id="track-deployment-guardrails"
                  verdict={@delivered_manifest["verdict"]}
                  setup={@delivered_manifest["setup"] || %{}}
                  summary={@delivered_manifest["summary"] || %{}}
                  preflight={@preflight}
                  live_progress={@order.live_progress || %{}}
                />

                <section
                  :if={@delivered_report_html}
                  class="account-panel"
                  aria-labelledby="track-report-title"
                >
                  <h2 id="track-report-title">Verification report</h2>
                  <div class="docs-prose project-report">{@delivered_report_html}</div>
                </section>
              </div>
            </div>
          </article>
        </div>
      </div>
    </Layouts.page>
    """
  end

  defp live_events(%{live_progress: %{"events" => events}}) when is_list(events), do: events
  defp live_events(_), do: []

  defp short_wallet(w) when is_binary(w) and byte_size(w) > 12,
    do: "#{String.slice(w, 0, 6)}…#{String.slice(w, -4, 4)}"

  defp short_wallet(w), do: w

  defp state_tone(:delivered), do: "success"
  defp state_tone(s) when s in [:paid, :running, :review, :awaiting_decision], do: "info"
  defp state_tone(s) when s in [:failed, :cancelled, :refused, :expired], do: "warning"
  defp state_tone(_), do: "neutral"

  defp state_label(:paid), do: "Paid · queued"
  defp state_label(:running), do: "Running"
  defp state_label(:review), do: "Verifying package"
  defp state_label(:delivered), do: "Delivered"
  defp state_label(:failed), do: "Failed"
  defp state_label(:cancelled), do: "Cancelled"

  defp state_label(other),
    do: other |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()

  defp verdict_tone("improved"), do: "success"
  defp verdict_tone("pass_bar_met"), do: "success"
  defp verdict_tone("inconclusive"), do: "info"
  defp verdict_tone(_), do: "warning"

  defp verdict_label("improved"), do: "Improved"
  defp verdict_label("not_improved"), do: "Not improved"
  defp verdict_label("inconclusive"), do: "Inconclusive"

  defp verdict_label(other) when is_binary(other),
    do: String.replace(other, "_", " ") |> String.capitalize()

  defp verdict_label(_), do: "Verified"

  defp summary_rate(summary, key) when is_map(summary) do
    case summary[key] do
      %{"solved" => solved, "attempts" => attempts}
      when is_integer(solved) and is_integer(attempts) and attempts > 0 ->
        clamped_solved = solved |> max(0) |> min(attempts)
        pct_str = Format.fixed(Format.share_pct(clamped_solved, attempts), 1)
        "#{pct_str}% (#{Format.int(clamped_solved)}/#{Format.int(attempts)})"

      _ ->
        pct(summary["#{key}_rate"])
    end
  end

  defp summary_rate(_, _), do: "—"

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_), do: false

  defp pct(val) when is_number(val), do: "#{Format.fixed(Format.clamp_pct(val * 100.0), 1)}%"
  defp pct(_), do: "—"

  defp format_bytes(b), do: Format.bytes(b)

  defp package_download_path(%Order{lane: :environments, id: id}),
    do: ~p"/api/v1/techtree/environments/uplift/#{id}/package"

  defp package_download_path(%Order{lane: :evals, offer: "personal-agent-bench-v1", id: id}),
    do: ~p"/api/v1/techtree/agent-bench/#{id}/package"

  defp package_download_path(%Order{lane: :evals, offer: "trace-autofa-v1", id: id}),
    do: ~p"/api/v1/techtree/trace-diagnosis/#{id}/package"

  defp package_download_path(%Order{id: id}),
    do: ~p"/api/v1/techtree/skills/uplift/#{id}/package"

  defp track_rail_label(%Order{
         payment_rail: "stripe_checkout",
         stripe_checkout_session_id: "spt:" <> _
       }),
       do: "Stripe MPP (USD)"

  defp track_rail_label(%Order{payment_rail: "stripe_checkout"}), do: "Stripe Checkout (USD)"
  defp track_rail_label(%Order{payment_rail: "tempo_mpp"}), do: "Tempo MPP (USDC.e)"
  defp track_rail_label(%Order{payment_rail: "base_x402"}), do: "Base x402 (USDC)"
  defp track_rail_label(%Order{payment_rail: "arc_x402"}), do: "Arc x402 (USDC)"
  defp track_rail_label(%Order{payment_rail: "arc_mpp"}), do: "Arc MPP (USDC)"
  defp track_rail_label(%Order{payment_rail: "arc_direct"}), do: "Arc USDC"
  defp track_rail_label(%Order{offer: "skills-pilot-card-v1"}), do: "Stripe card (USD)"

  defp track_rail_label(%Order{payment_reference: "stripe:" <> _}), do: "Stripe Checkout (USD)"
  defp track_rail_label(%Order{payment_reference: "tempo:" <> _}), do: "Tempo MPP (USDC.e)"
  defp track_rail_label(%Order{payment_reference: "arc:" <> _}), do: "Arc USDC"
  defp track_rail_label(%Order{payment_reference: "base:x402:" <> _}), do: "Base x402 (USDC)"
  defp track_rail_label(_), do: "On-chain USDC"

  defp track_refund_line(%Order{} = order) do
    dest = refund_destination_label(order)
    amount = refund_amount_label(order.refund_cents)
    format_track_refund_status(order, amount, dest)
  end

  defp refund_destination_label(order) do
    if Order.stripe_rail?(order),
      do: "to your card via Stripe",
      else: "to the original paying wallet"
  end

  defp refund_amount_label(cents) when is_integer(cents) and cents > 0, do: Format.cents(cents)
  defp refund_amount_label(_), do: "full refund"

  defp format_track_refund_status(%Order{refunded_at: %DateTime{}} = order, amount, dest) do
    suffix =
      case refund_reference_label(order) do
        ref when is_binary(ref) -> " (#{ref})"
        nil -> ""
      end

    "Refund confirmed: #{amount} returned #{dest}#{suffix}."
  end

  defp format_track_refund_status(%Order{refund_state: :refund_failed}, amount, dest),
    do:
      "Refund of #{amount} #{dest} encountered a provider error and is queued for operator review."

  defp format_track_refund_status(_order, amount, dest),
    do: "Refund due: #{amount} queued #{dest}."

  defp refund_reference_label(%Order{stripe_refund_reference: ref})
       when is_binary(ref) and ref != "",
       do: ref

  defp refund_reference_label(%Order{refund_transaction_hash: tx})
       when is_binary(tx) and tx != "",
       do: tx

  defp refund_reference_label(_order), do: nil
end
