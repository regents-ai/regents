defmodule RegentsWeb.Autolaunch.CreateLive do
  @moduledoc false
  use RegentsWeb, :live_view
  import RegentsWeb.Autolaunch.Components.CreateForm

  alias RegentChain.Address

  alias Regents.Autolaunch.{
    Lab,
    LaunchActions,
    LaunchDraft,
    LaunchDraftImageStorage,
    TreasurySecurity
  }

  alias RegentsWeb.Autolaunch.Components.{CreateForm, MarketCard}
  alias RegentsWeb.Autolaunch.UsdValue
  alias RegentsWeb.Live.Session

  @link_params CreateForm.link_params()
  @detail_params ~w(name symbol description website) ++ @link_params
  @sections %{
    "autosave_launch_token_details" => @detail_params,
    "autosave_launch_treasury" => ~w(treasury treasury_path eoa_acknowledgement)
  }
  @typed_fields for {ev, ps} <- @sections, p <- ps, p != "treasury_path", into: %{}, do: {p, ev}
  @typed_params Map.keys(@typed_fields)
  @stored_params @detail_params ++ ~w(image treasury treasury_path eoa_acknowledgement)
  @autosave_events ~w(autosave_launch_token_details autosave_launch_treasury)
  @actions %{
    "autosave_launch_token_details" => :autosave_token_details,
    "autosave_launch_treasury" => :autosave_treasury
  }
  @custody_options [
    %{value: "safe", name: "Safe", sub: "2-of-3 Safe on Base", icon: "shield-check"},
    %{
      value: "contract",
      name: "Contract",
      sub: "Existing contract, never checked",
      icon: "file-text"
    },
    %{value: "eoa", name: "Single key", sub: "One private key, highest risk", icon: "key-round"}
  ]
  @terms [
    {"Total supply", "100 billion tokens"},
    {"Sold in the auction", "20% (20 billion tokens)"},
    {"Opening price", "The lowest the auction accepts"},
    {"Minimum raise",
     "About 0.000000001 REGENT, the whole sale at the floor price, so any real bid reaches it. If bids fall short, bidders get their REGENT back."},
    {"Trading pool", "Up to 10% of the tokens, paired with up to half the raise"},
    {"Your treasury",
     "At least half the raise at graduation, and 70% of the tokens, plus unpaired reserve and auction rounding leftovers, over 365 days from graduation"},
    {"Trading fees",
     "2% goes to the token’s staking; 1% goes to REGENT staking when collected in REGENT, or to the Regent Safe when collected in launch tokens. The 0.30% pool fee is separate"}
  ]
  @safe_lines %{
    two_of_three_safe: "2-of-3 Safe found",
    wallet: "This is a wallet, not a Safe",
    no_safe: "No Safe at this address",
    other_safe: "Safe, but not 2 of 3",
    unread: "Base could not be read just now"
  }
  @no_connections_ack "I realize my Revstake auction may not appear in the gallery or list, because reputation and social proof are important for raising initial funds for an agent"
  @eoa_ack "This auction will be owned by my EOA private key, and significant harm and token value will happen if it is lost or compromised. I was warned to create a Gnosis Safe or 0xSplits smart account as the owner, and I realize auction bidders and token owners will see that it is EOA-owned and more risky. I accept these problems, and wish to continue with EOA ownership of the token."

  def mount(_, _, socket) do
    actor = CreateForm.human_actor(socket)

    socket =
      socket
      |> CreateForm.base_assigns("/autolaunch/agent-business", @stored_params,
        launch_drafts: [],
        draft_values: @stored_params |> Map.new(&{&1, ""}) |> Map.put("treasury_path", "safe"),
        has_connections: false,
        connections_waived: false,
        no_connections_typed: "",
        treasury_check: nil,
        current_human_id: actor && actor.human_account_id
      )
      |> UsdValue.assign_rate(:regent_rate, :base, fn ->
        {:ok, %{regent_rate: UsdValue.rate(%{kind: :agent})}}
      end)
      |> CreateForm.watch_launches_paused("base", &LaunchActions.launches_paused/0)

    mount_for_actor(socket, actor)
  end

  defp mount_for_actor(socket, nil), do: {:ok, assign_sketch(socket, %LaunchDraft{})}

  defp mount_for_actor(socket, actor) do
    socket = CreateForm.allow_image_upload(socket, :launch_image, &handle_image_progress/3)

    if connected?(socket) do
      CreateForm.subscribe_creator(actor, "revstake")
      {:ok, socket |> load_create(actor) |> CreateForm.assign_ticker_taken()}
    else
      {:ok, socket}
    end
  end

  def handle_params(_, _, socket), do: {:noreply, socket}

  def handle_event(event, params, socket) when event in @autosave_events do
    values = Map.take(params["launch_draft"] || %{}, Map.fetch!(@sections, event))
    {:noreply, autosaved(socket, event, values)}
  end

  def handle_event("type_launch_token_details", params, s),
    do: {:noreply, CreateForm.merge_typed(s, params, "launch_draft", @typed_params)}

  def handle_event("type_launch_treasury", params, s),
    do:
      {:noreply,
       s |> CreateForm.merge_typed(params, "launch_draft", @typed_params) |> check_treasury()}

  def handle_event("autosave_launch_field", %{"field" => f, "value" => v}, socket)
      when is_map_key(@typed_fields, f) and is_binary(v) do
    src = List.first(socket.assigns.launch_drafts) || socket.assigns.sketch

    if v == CreateForm.saved_value(src, f) and not is_map_key(socket.assigns.draft_errors, f),
      do: {:noreply, socket},
      else: {:noreply, autosaved(socket, Map.fetch!(@typed_fields, f), %{f => v})}
  end

  def handle_event("restore_draft", %{"values" => values}, socket) when is_map(values),
    do: CreateForm.restore_event(socket, values, &restore/2)

  def handle_event("confirm_agent_treasury", %{"treasury" => t, "confirmed" => "true"}, socket)
      when is_binary(t) do
    actor = CreateForm.human_actor(socket)

    with {:ok, _} <- Session.transact(socket, fn -> confirm_treasury(actor, t) end),
         {:ok, draft} <- reload_draft(actor) do
      {:noreply, assign_loaded_draft(socket, draft, actor)}
    else
      _ ->
        s =
          case reload_draft(actor) do
            {:ok, d} -> assign_loaded_draft(socket, d, actor)
            _ -> socket
          end

        {:noreply,
         assign(s,
           draft_notice: %{
             tone: :error,
             message: "The treasury could not be confirmed. Check it and tick again."
           }
         )}
    end
  end

  def handle_event("confirm_agent_treasury", _, s), do: {:noreply, s}

  def handle_event("no_connections_typed", %{"typed" => t}, s) when is_binary(t),
    do: {:noreply, assign(s, no_connections_typed: t)}

  def handle_event("no_connections_confirmed", %{"typed" => t}, s) when is_binary(t),
    do:
      {:noreply,
       assign(s,
         no_connections_typed: t,
         connections_waived: String.trim(t) == @no_connections_ack
       )}

  def render(assigns) do
    draft = List.first(assigns.launch_drafts)
    typed = draft && CreateForm.typed(draft, assigns.draft_values, @typed_params)
    t_done? = typed && treasury_ready?(typed, assigns.treasury_check)
    marks = marks(assigns.draft_errors, assigns.draft_values)
    ready? = typed && LaunchDraft.token_details_complete?(typed) && t_done?
    confirm? = draft && LaunchDraft.treasury_confirmation_needed?(draft)
    custody = custody(assigns.draft_values["treasury_path"])

    assigns =
      assign(assigns,
        active_draft: draft,
        launch_ready?: ready?,
        confirm_treasury?: confirm?,
        missing:
          LaunchDraft.missing_token_details(typed || %{}) ++
            if(t_done?, do: [], else: [:treasury]),
        custody: custody,
        opening: LaunchActions.opening(),
        rate: regent_rate(assigns.regent_rate),
        field_ctx: %{
          form_id: "launch-token-details",
          prefix: "launch_draft",
          blur: "autosave_launch_field",
          values: assigns.draft_values,
          errors: marks,
          refusal?: true
        },
        treasury_ctx: %{
          form_id: "launch-treasury-details",
          prefix: "launch_draft",
          blur: "autosave_launch_field",
          values: assigns.draft_values,
          errors: marks,
          refusal?: true
        },
        page: %{
          kind: :revstake,
          heading: "Create Revstake",
          href: "/autolaunch/agent-business",
          status: assigns.status,
          layout_id: "autolaunch-create",
          section_class: "create-page__form rg-panel rg-panel--surface",
          section_label: "Your Revstake token",
          draft: draft,
          change_event: "type_launch_token_details",
          submit_event: "autosave_launch_token_details",
          upload: assigns[:uploads][:launch_image],
          image_notice: assigns.image_notice,
          symbol_warning: assigns.ticker_taken? && "Another launch already uses this ticker.",
          fold_prefix: "launch",
          links_given?: Enum.any?(@link_params, &(assigns.draft_values[&1] != "")),
          human_id: assigns.current_human_id,
          session_lease: assigns.session_lease,
          tx_id: "launch-transactions",
          notice: assigns.draft_notice,
          carry_id: "launch-carry-over",
          carry_key: "autolaunch:create:revstake"
        },
        card: %{
          id: "revstake-summary",
          name: assigns.draft_values["name"],
          symbol: assigns.draft_values["symbol"],
          image: assigns.draft_values["image"],
          color: assigns.image_color,
          pair: "REGENT",
          chain: :base,
          sold: "20%",
          connections: assigns.creator_connections,
          terms: @terms
        },
        plan: %{
          id: "revstake-plan",
          kind: :revstake,
          ticker: CreateForm.present(assigns.draft_values["symbol"], "tokens"),
          minimum:
            "About 0.000000001 REGENT, the whole sale at the floor price, so any real bid reaches it",
          chosen: [
            {"Treasury", CreateForm.present(assigns.draft_values["treasury"], "Not set yet")}
          ]
        },
        wallet_comp: wallet_comp(draft, assigns, ready?, confirm?)
      )

    ~H"""
    <.create_page page={@page} field_ctx={@field_ctx} card={@card} plan={@plan}>
      <:chain_picker>
        <div class="create-menu">
          <span class="create-page__label">Chain</span>
          <span class="create-menu__button create-menu__button--fixed">
            <span class="create-chain create-chain--base" aria-hidden="true"></span>
            <span class="create-menu__value">Base</span>
          </span>
        </div>
      </:chain_picker>
      <:after_socials>
        <p class="create-page__section">Settings</p>
        <.fold id="launch-treasury" icon="shield-check" title="Treasury" open>
          <form
            id="launch-treasury-details"
            class="create-page__fields"
            phx-change="type_launch_treasury"
            phx-submit="autosave_launch_treasury"
          >
            <.custody_menu form_id="launch-treasury-details" path={@custody} />
            <.draft_field f={@treasury_ctx} param="treasury" label="Treasury address">
              <p
                id="launch-treasury-details-check"
                class="create-page__hint create-page__check"
                role="status"
              >
                {safe_line(@treasury_check)}
              </p>
            </.draft_field>
            <.eoa_warning
              :if={@custody.value == "eoa"}
              form_id="launch-treasury-details"
              acknowledgement={@draft_values["eoa_acknowledgement"]}
              error={@draft_errors["eoa_acknowledgement"]}
            />
          </form>
        </.fold>
      </:after_socials>
      <:wallet><.live_component :if={@wallet_comp} {@wallet_comp} /></:wallet>
      <:summary_rows>
        <div>
          <dt>Opening price</dt><dd>
            <MarketCard.price_figure amount={@opening.price} unit="REGENT" rate={@rate} />
          </dd>
        </div>
        <div>
          <dt>FDV</dt><dd>{MarketCard.money(@opening.fdv, @rate, "REGENT")}</dd>
        </div>
        <div>
          <dt>Raises in</dt><dd>REGENT</dd>
        </div>
        <div>
          <dt>Treasury</dt><dd>{@custody.name}</dd>
        </div>
      </:summary_rows>
      <:launch_controls>
        <p :if={@launches_paused?} class="create-page__notice" role="status">
          New launches are paused right now.
        </p>
        <.agent_treasury
          :if={@launch_ready? && !@reviewing? && @confirm_treasury?}
          treasury={@active_draft.treasury}
        />
        <.no_connections
          :if={@launch_ready? && !@confirm_treasury? && !@has_connections && !@connections_waived}
          typed={@no_connections_typed}
        />
        <div id="launch-side" class="create-page__launch-card"></div>
        <%= if @current_human_id && !@launch_ready? && !@reviewing? && !@launched? do %>
          <Regent.Primitives.button type="button" class="create-page__launch-button" disabled>Review launch</Regent.Primitives.button>
          <p class="create-page__need">Still needed: {CreateForm.still_needed(@missing)}</p>
        <% end %>
        <Regent.Primitives.button
          :if={!@current_human_id}
          type="button"
          class="create-page__launch-button"
          data-account-target="sign-in"
        >Sign in to save and launch</Regent.Primitives.button>
      </:launch_controls>
    </.create_page>
    """
  end

  defp wallet_comp(draft, a, ready?, confirm?) do
    show? =
      draft &&
        (a.launched? ||
           (((ready? && !confirm?) || a.reviewing?) && (a.has_connections || a.connections_waived)))

    if show?,
      do: %{
        module: RegentsWeb.Autolaunch.LaunchWalletComponent,
        id: "autolaunch-launch-wallet-#{draft.id}",
        draft: draft,
        authenticated: true,
        launches_paused?: a.launches_paused?,
        listings: a.listings,
        current_human_id: a.current_human_id,
        session_lease: a.session_lease,
        side: "#launch-side"
      }
  end

  def handle_info(msg, socket) do
    CreateForm.handle_common_info(msg, socket, %{
      kind: "revstake",
      head: "base",
      paused: &LaunchActions.launches_paused/0,
      reload_view: &load_create/2,
      reload_draft: &reload_draft/1,
      assign_loaded: &assign_loaded_draft/3,
      assign_connections: &assign_connections/1,
      after_agent: &check_treasury/1,
      on_launched: &assign(&1, connections_waived: false, no_connections_typed: "")
    })
  end

  def handle_async(:treasury_check, res, s),
    do: {:noreply, assign(s, treasury_check: checked(s.assigns.treasury_check, res))}

  def handle_async(:launches_paused, {:ok, {:ok, p}}, s),
    do: {:noreply, assign(s, launches_paused?: p)}

  def handle_async(:launches_paused, _, s), do: {:noreply, s}

  defp autosaved(socket, event, values) do
    refused = Map.drop(socket.assigns.draft_errors, Map.keys(values))
    unsaved = Map.take(socket.assigns.draft_values, Map.keys(refused))

    socket =
      case save_section(socket, event, values) do
        {:ok, saved} ->
          assign(saved,
            draft_values: Map.merge(saved.assigns.draft_values, unsaved),
            draft_errors: refused,
            draft_notice: CreateForm.saved_notice(saved, "Saved to your account.")
          )

        {:error, errors} ->
          assign(socket,
            draft_values: Map.merge(socket.assigns.draft_values, values),
            draft_errors: Map.merge(refused, errors),
            draft_notice: CreateForm.unsaved_notice(socket, errors)
          )
      end

    socket |> CreateForm.assign_ticker_taken() |> check_treasury() |> keep()
  end

  defp save_section(socket, event, values) do
    case CreateForm.human_actor(socket) do
      nil ->
        case Regents.Autolaunch.sketch_launch_draft(
               socket.assigns.sketch,
               Map.fetch!(@actions, event),
               values
             ) do
          {:ok, sketch} -> {:ok, assign_sketch(socket, sketch)}
          error -> {:error, CreateForm.field_errors(error, @stored_params)}
        end

      actor ->
        with {:ok, _} <- save_draft(socket, actor, &autosave_draft(event, &1, values, actor)),
             {:ok, reloaded} <- reload_draft(actor) do
          {:ok, assign_loaded_draft(socket, reloaded, actor)}
        else
          error -> {:error, CreateForm.field_errors(error, @stored_params)}
        end
    end
  end

  defp restore(socket, values) do
    values = Map.filter(values, fn {_, v} -> is_binary(v) end)

    socket
    |> CreateForm.finish_restore(
      @autosave_events,
      @sections,
      values,
      &save_section/3,
      "Saved to your account."
    )
    |> check_treasury()
  end

  defp keep(s), do: CreateForm.keep_unsaved(s, %LaunchDraft{}, @stored_params)

  defp assign_sketch(s, sketch),
    do:
      assign(s,
        sketch: sketch,
        draft_values: CreateForm.draft_values(sketch, @stored_params),
        status: :ready
      )

  defp autosave_draft("autosave_launch_token_details", d, v, a),
    do: Regents.Autolaunch.autosave_launch_token_details(d, v, actor: a)

  defp autosave_draft("autosave_launch_treasury", d, v, a),
    do: Regents.Autolaunch.autosave_launch_treasury(d, v, actor: a)

  defp handle_image_progress(:launch_image, %{done?: true} = entry, socket) do
    CreateForm.finish_image(entry, socket, &attach_image/4, fn s, stored, actor ->
      s
      |> assign_loaded_draft(stored.draft, actor)
      |> assign_draft_values(
        stored.draft
        |> CreateForm.draft_values(@stored_params)
        |> Map.put("image", LaunchDraftImageStorage.public_url(stored.image))
      )
      |> assign(draft_errors: %{}, image_notice: nil)
    end)
  end

  defp handle_image_progress(:launch_image, _, s), do: {:noreply, s}

  defp load_create(socket, actor) do
    case CreateForm.current_or_new_draft(socket, actor, &get_draft/1, &create_draft/1) do
      {:ok, draft} ->
        socket
        |> assign_loaded_draft(draft, actor)
        |> assign(status: :ready)
        |> assign_connections()
        |> check_treasury()

      {:error, _} ->
        assign(socket, status: :error)
    end
  end

  defp assign_loaded_draft(s, draft, actor),
    do:
      s
      |> assign_draft_values(CreateForm.draft_values(draft, @stored_params))
      |> assign(launch_drafts: [draft], current_human_id: actor.human_account_id, status: :ready)

  defp assign_draft_values(s, %{"image" => img} = v),
    do:
      s
      |> CreateForm.update_image_color(s.assigns.draft_values["image"], img)
      |> assign(draft_values: v)

  defp check_treasury(socket) do
    case {safe_address(socket.assigns.draft_values), socket.assigns.treasury_check} do
      {nil, _} ->
        assign(socket, treasury_check: nil)

      {addr, %{address: addr, state: s}} when s != :unread ->
        socket

      {addr, _} ->
        socket
        |> assign(treasury_check: %{address: addr, state: :checking})
        |> start_async(:treasury_check, fn -> {addr, safe_check(addr)} end)
    end
  end

  defp safe_address(%{"treasury_path" => "safe", "treasury" => t}),
    do: if(LaunchDraft.treasury_address?(t) and not Lab.test_chain?(), do: String.downcase(t))

  defp safe_address(_), do: nil

  defp safe_check(addr) do
    case TreasurySecurity.safe_check(addr) do
      {:ok, ans} -> ans
      {:error, _} -> :unread
    end
  end

  defp checked(%{address: a, state: :checking} = c, {:ok, {a, ans}}), do: %{c | state: ans}
  defp checked(%{state: :checking} = c, {:exit, _}), do: %{c | state: :unread}
  defp checked(c, _), do: c
  defp get_draft(a), do: Regents.Autolaunch.get_my_account_launch_draft(actor: a)
  defp create_draft(a), do: Regents.Autolaunch.create_launch_draft(%{}, actor: a)

  defp save_draft(s, a, write),
    do: CreateForm.save_draft(s, a, &get_draft/1, &create_draft/1, write)

  defp attach_image(s, actor, bytes, entry),
    do: CreateForm.attach_image(&save_draft/3, LaunchDraftImageStorage, s, actor, bytes, entry)

  defp confirm_treasury(actor, t),
    do:
      with(
        {:ok, d} <- reload_draft(actor),
        do: Regents.Autolaunch.confirm_launch_agent_treasury(d, t, actor: actor)
      )

  defp reload_draft(actor),
    do: CreateForm.reload_or_error(&get_draft/1, actor, :image_unavailable)

  defp assign_connections(%{assigns: %{current_human_id: id}} = s),
    do:
      assign(s,
        has_connections: Regents.Autolaunch.PublicIdentity.connected?(id),
        creator_connections: CreateForm.creator_connections(id)
      )

  defp treasury_ready?(d, c),
    do:
      LaunchDraft.treasury_complete?(d) and
        (d.treasury_path != :safe or Lab.test_chain?() or safe_found?(d.treasury, c))

  defp safe_found?(t, %{address: a, state: :two_of_three_safe}), do: Address.equal?(t, a)
  defp safe_found?(_, _), do: false
  defp regent_rate(%{ok?: true, result: %Decimal{} = r}), do: r
  defp regent_rate(_), do: nil
  defp safe_line(%{state: st}), do: Map.get(@safe_lines, st)
  defp safe_line(_), do: nil

  defp custody(path) do
    val = if path in [nil, ""], do: "safe", else: to_string(path)
    Enum.find(@custody_options, &(&1.value == val))
  end

  defp custody_menu(assigns) do
    assigns = assign(assigns, :options, @custody_options)

    ~H"""
    <.menu id={"#{@form_id}-custody"} label="Treasury type">
      <:current>
        <span class="create-menu__icon"><Regent.Icons.icon name={@path.icon} /></span>
        <span class="create-menu__value">{@path.name}<small>{@path.sub}</small></span>
      </:current>
      <label :for={option <- @options} class="create-menu__option">
        <input
          type="radio"
          name="launch_draft[treasury_path]"
          value={option.value}
          checked={option.value == @path.value}
          class="visually-hidden"
          phx-change="autosave_launch_treasury"
        />
        <span class="create-menu__icon"><Regent.Icons.icon name={option.icon} /></span>
        <span class="create-menu__name">{option.name}</span>
        <span class="create-menu__sub">{option.sub}</span>
        <Regent.Icons.icon name="check" class="create-menu__check" />
      </label>
    </.menu>
    <a
      :if={@path.value == "safe"}
      href="https://app.safe.global/new-safe/create?chain=base"
      class="standalone-link"
      target="_blank"
      rel="noopener noreferrer"
    >Create a Safe</a>
    """
  end

  defp eoa_warning(assigns) do
    id = "#{assigns.form_id}-eoa-acknowledgement"

    assigns =
      assign(assigns,
        id: id,
        warning_copy: @eoa_ack,
        acknowledged?: assigns.acknowledgement == @eoa_ack,
        described_by:
          Enum.join(Enum.filter(["#{id}-warning", assigns.error && "#{id}-error"], & &1), " ")
      )

    ~H"""
    <div class="rg-field create-field autolaunch-custody-eoa">
      <label for={@id}>Warning</label>
      <p class="create-page__hint">Type this exactly to use a single key.</p>
      <p id={"#{@id}-warning"} class="autolaunch-custody-warning">{@warning_copy}</p>
      <textarea
        id={@id}
        name="launch_draft[eoa_acknowledgement]"
        class={@acknowledged? && "autolaunch-custody-ack--matched"}
        autocomplete="off"
        aria-invalid={@error && "true"}
        aria-describedby={@described_by}
        phx-debounce="150"
        phx-blur="autosave_launch_field"
        phx-value-field="eoa_acknowledgement"
      >{@acknowledgement}</textarea>
      <p :if={@acknowledged?} class="autolaunch-custody-ack-matched" role="status">
        <Regent.Icons.icon name="check" /> Warning typed exactly. Risk acknowledged.
      </p>
      <p
        :if={@error}
        id={"#{@id}-error"}
        class="autolaunch-draft-error"
        role="alert"
        phx-hook="MotionRefusal"
        data-refused
      >
        {@error}
      </p>
    </div>
    """
  end

  defp agent_treasury(assigns) do
    ~H"""
    <form id="launch-agent-treasury" class="agent-treasury" phx-change="confirm_agent_treasury">
      <p class="agent-treasury__address">{@treasury}</p>
      <input type="hidden" name="treasury" value={@treasury} />
      <label
        id={"launch-agent-treasury-#{String.downcase(@treasury)}"}
        class="agent-treasury__confirm"
      >
        <input type="checkbox" name="confirmed" value="true" />
        This smart contract will receive all treasury funds
      </label>
    </form>
    """
  end

  defp no_connections(assigns) do
    assigns =
      assign(assigns,
        warning: @no_connections_ack,
        matched?: String.trim(assigns.typed) == @no_connections_ack
      )

    ~H"""
    <div id="launch-no-connections" class="no-connections">
      <p>
        You haven't connected X, GitHub or ENS. Connect one under Socials, or launch without them.
      </p>
      <Regent.Primitives.button
        type="button"
        variant="secondary"
        phx-click={JS.dispatch("autolaunch:open-dialog", to: "#launch-no-connections-dialog")}
      >Skip connections</Regent.Primitives.button>
      <dialog
        id="launch-no-connections-dialog"
        class="no-connections__dialog"
        aria-labelledby="launch-no-connections-title"
        {RegentsWeb.Motion.panel("sheet", ["open"])}
      >
        <form
          id="launch-no-connections-form"
          class="rg-field"
          phx-change="no_connections_typed"
          phx-submit="no_connections_confirmed"
        >
          <h2 id="launch-no-connections-title">Launch without connections</h2>
          <label for="launch-no-connections-typed">Type this sentence exactly to continue:</label>
          <p id="launch-no-connections-warning" class="no-connections__warning">{@warning}</p>
          <textarea
            id="launch-no-connections-typed"
            name="typed"
            rows="4"
            autocomplete="off"
            spellcheck="false"
            aria-describedby="launch-no-connections-warning"
          >{@typed}</textarea>
          <div class="no-connections__actions">
            <Regent.Primitives.button
              type="button"
              variant="secondary"
              phx-click={JS.dispatch("autolaunch:close-dialog", to: "#launch-no-connections-dialog")}
            >Cancel</Regent.Primitives.button>
            <Regent.Primitives.button type="submit" disabled={!@matched?}>Continue</Regent.Primitives.button>
          </div>
        </form>
      </dialog>
    </div>
    """
  end

  defp marks(errors, values) do
    marks = CreateForm.marked(errors, values)
    t = values["treasury"]

    if t in [nil, ""] or LaunchDraft.treasury_address?(t),
      do: marks,
      else:
        Map.put_new(
          marks,
          "treasury",
          "Not a whole address yet. Copy it from your wallet or Safe."
        )
  end
end
