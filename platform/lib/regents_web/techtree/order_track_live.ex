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

  alias RegentsWeb.Techtree.Components.{SkillInsights, UpliftProcess}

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

  defp fetch_authorized_order(%{assigns: %{auth_mode: :token}}, updated_id) do
    read_order(fn -> Factory.get_x402_skills_order(updated_id) end)
  end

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
    intake = inspect_material_intake(material_archive)
    intake_cases = extract_material_cases(material_archive)
    delivered_pkg = load_delivered_package(order, artifacts)
    delivered_manifest = build_delivered_manifest(delivered_pkg)

    merged_intake_cases =
      Map.merge((delivered_pkg && delivered_pkg.final_cases) || %{}, intake_cases)

    assign(socket,
      page_title: "#{order.title} — Live Uplift Tracker",
      order: order,
      preflight: SkillPreflight.from_order(order, intake, delivered_manifest),
      skill_diff: build_order_skill_diff(order, delivered_manifest, artifacts),
      intake_cases: merged_intake_cases,
      delivered_manifest: delivered_manifest,
      delivered_report_html: render_delivered_report(delivered_pkg),
      delivered_sha256: delivered_pkg && delivered_pkg.sha256,
      delivered_size: delivered_pkg && delivered_pkg.size,
      agent_name: resolve_paired_agent_name(order.agent_wallet)
    )
  end

  defp inspect_material_intake(bytes) when is_binary(bytes) do
    case Package.inspect_skills_intake(bytes) do
      {:ok, info} -> info
      _ -> nil
    end
  end

  defp inspect_material_intake(_bytes), do: nil

  defp extract_material_cases(bytes) when is_binary(bytes),
    do: SkillDiff.extract_intake_cases(bytes)

  defp extract_material_cases(_bytes), do: %{}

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
  end

  defp build_order_skill_diff(%Order{lane: :skills} = order, manifest, artifacts)
       when not is_nil(manifest) do
    SkillDiff.build_for_delivery(
      manifest: manifest,
      material_archive: artifacts && artifacts.material_archive,
      package_archive: artifacts && artifacts.staged_archive,
      live_progress: order.live_progress || %{}
    )
  end

  defp build_order_skill_diff(_order, _manifest, _artifacts), do: nil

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
                  <code>status_token</code>
                  below.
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

                  <p :if={@order.agent_wallet} id="track-agent-attribution" class="project-note">
                    Submitted by paired agent <strong :if={@agent_name}>{@agent_name}</strong>
                    <code title={@order.agent_wallet}>{short_wallet(@order.agent_wallet)}</code>
                  </p>

                  <Primitives.notice :if={@claim_notice} id="track-claim-notice" tone="info">
                    {@claim_notice}
                  </Primitives.notice>

                  <div class="project-download__action">
                    <a
                      :if={@auth_mode == :owner}
                      href={~p"/techtree/account/orders/#{@order.id}"}
                      class="rg-button rg-button--secondary"
                    >
                      Open in Account → Orders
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
                      <dt>Preferred model</dt>
                      <dd>
                        <code>{@order.preferred_model || "gemini-4-neon"}</code>
                        <span
                          :if={@order.runbook && is_binary(@order.runbook.target_effort)}
                          class="project-note"
                        >
                          · {@order.runbook.target_effort} effort
                        </span>
                      </dd>
                    </div>
                    <div :if={@order.runbook && is_binary(@order.runbook.env_mode)}>
                      <dt>Env mode</dt>
                      <dd><code>{@order.runbook.env_mode}</code></dd>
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
                        <strong>{ev["stage"]}</strong>
                        <span> · {ev["message"]}</span>
                        <% formatted_at = Format.format_iso_at(ev["at"]) %>
                        <span :if={formatted_at} class="project-note"> ({formatted_at})</span>
                      </li>
                    </ul>
                  </div>
                </section>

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
                  :if={@order.state == :delivered and @delivered_manifest}
                  id="track-delivered-summary"
                  class="account-panel"
                  aria-labelledby="track-delivered-title"
                >
                  <div class="project-verdict__head">
                    <h2 id="track-delivered-title">Delivered verdict &amp; package</h2>
                    <Primitives.status tone={verdict_tone(@delivered_manifest["verdict"])}>
                      {verdict_label(@delivered_manifest["verdict"])}
                    </Primitives.status>
                  </div>

                  <p :if={@order.handoff_explanation} class="project-goal">
                    {@order.handoff_explanation}
                  </p>

                  <dl
                    :if={is_map(@delivered_manifest["summary"])}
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

                  <div class="project-download__action">
                    <form
                      :if={@auth_mode == :token and is_binary(@status_token)}
                      method="post"
                      action={~p"/api/v1/techtree/skills/uplift/#{@order.id}/package"}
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
        pct_str = Format.fixed(Format.share_pct(solved, attempts), 1)
        "#{pct_str}% (#{Format.int(solved)}/#{Format.int(attempts)})"

      _ ->
        pct(summary["#{key}_rate"])
    end
  end

  defp summary_rate(_, _), do: "—"

  defp pct(val) when is_number(val), do: "#{Format.fixed(Format.clamp_pct(val * 100.0), 1)}%"
  defp pct(_), do: "—"

  defp format_bytes(b), do: Format.bytes(b)
end
