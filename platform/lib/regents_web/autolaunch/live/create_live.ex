defmodule RegentsWeb.Autolaunch.CreateLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.CreateForm
  import RegentsWeb.Autolaunch.Components.CreateNext

  import RegentsWeb.Autolaunch.Components.DraftCarryOver,
    only: [draft_carry_over: 1, keep_draft: 2]

  import RegentsWeb.Autolaunch.Components.ImagePicker
  import RegentsWeb.Autolaunch.Components.LaunchKindChoice

  import RegentsWeb.Autolaunch.CreateDraft,
    only: [draft_error_state: 1, draft_field: 1, socials_fold: 1, token_folds: 1]

  alias RegentChain.Address
  alias Regents.Account.Accounts

  alias Regents.Autolaunch.{
    AgentDrafts,
    ChainHead,
    ImageColor,
    Lab,
    LaunchActions,
    LaunchDraft,
    LaunchDraftImageStorage,
    Listings,
    TreasurySecurity
  }

  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.Components.MarketCard
  alias RegentsWeb.Autolaunch.{CreateDraft, DraftMarks, UsdValue}
  alias RegentsWeb.Live.Session

  @link_params CreateDraft.link_params()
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

  @no_connections_ack "I realize my Revstake auction may not appear in the gallery or list, because reputation and social proof are important for raising initial funds for an agent"
  @eoa_ack "This auction will be owned by my EOA private key, and significant harm and token value will happen if it is lost or compromised. I was warned to create a Gnosis Safe or 0xSplits smart account as the owner, and I realize auction bidders and token owners will see that it is EOA-owned and more risky. I accept these problems, and wish to continue with EOA ownership of the token."

  def mount(_params, _session, socket) do
    actor = CreateDraft.human_actor(socket)

    socket =
      socket
      |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/agent-business"))
      |> assign(
        launch_drafts: [],
        draft_values: @stored_params |> Map.new(&{&1, ""}) |> Map.put("treasury_path", "safe"),
        draft_errors: %{},
        draft_notice: nil,
        image_notice: nil,
        image_color: nil,
        creator_connections: %{},
        has_connections: false,
        connections_waived: false,
        no_connections_typed: "",
        reviewing?: false,
        launched?: false,
        listings: 0,
        ticker_taken?: false,
        treasury_check: nil,
        launches_paused?: false,
        current_human_id: actor && actor.human_account_id,
        status: :loading
      )
      |> UsdValue.assign_rate(:regent_rate, :base, fn ->
        {:ok, %{regent_rate: UsdValue.rate(%{kind: :agent})}}
      end)
      |> watch_launches_paused()

    mount_for_actor(socket, actor)
  end

  defp mount_for_actor(socket, nil), do: {:ok, assign_sketch(socket, %LaunchDraft{})}

  defp mount_for_actor(socket, actor) do
    socket =
      allow_upload(socket, :launch_image,
        accept: ~w(.png .jpg .jpeg .webp),
        max_entries: 1,
        max_file_size: 2_097_152,
        auto_upload: true,
        progress: &handle_image_progress/3
      )

    if connected?(socket) do
      Listings.subscribe()
      AgentDrafts.subscribe("revstake", actor.human_account_id)
      Accounts.subscribe_linked_identities(actor.human_account_id)
      {:ok, socket |> load_create(actor) |> CreateDraft.assign_ticker_taken()}
    else
      {:ok, socket}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  def handle_event(event, params, socket) when event in @autosave_events do
    values = Map.take(params["launch_draft"] || %{}, Map.fetch!(@sections, event))
    {:noreply, autosaved(socket, event, values)}
  end

  def handle_event("type_launch_token_details", params, socket),
    do: {:noreply, typed_values(socket, params)}

  def handle_event("type_launch_treasury", params, socket),
    do: {:noreply, socket |> typed_values(params) |> check_treasury()}

  def handle_event("autosave_launch_field", %{"field" => field, "value" => value}, socket)
      when is_map_key(@typed_fields, field) and is_binary(value) do
    if value == saved_value(socket, field) and not is_map_key(socket.assigns.draft_errors, field),
      do: {:noreply, socket},
      else: {:noreply, autosaved(socket, Map.fetch!(@typed_fields, field), %{field => value})}
  end

  def handle_event("restore_draft", %{"values" => values}, socket) when is_map(values) do
    if socket.assigns.status == :error,
      do: {:reply, %{taken: false}, socket},
      else: {:reply, %{taken: true}, restore(socket, values)}
  end

  def handle_event(
        "confirm_agent_treasury",
        %{"treasury" => treasury, "confirmed" => "true"},
        socket
      )
      when is_binary(treasury) do
    actor = CreateDraft.human_actor(socket)

    with {:ok, _} <- Session.transact(socket, fn -> confirm_treasury(actor, treasury) end),
         {:ok, draft} <- reload_draft(actor) do
      {:noreply, assign_loaded_draft(socket, draft, actor)}
    else
      _ ->
        socket =
          case reload_draft(actor) do
            {:ok, draft} -> assign_loaded_draft(socket, draft, actor)
            {:error, _} -> socket
          end

        {:noreply,
         assign(socket,
           draft_notice: %{
             tone: :error,
             message: "The treasury could not be confirmed. Check it and tick again."
           }
         )}
    end
  end

  def handle_event("confirm_agent_treasury", _, socket), do: {:noreply, socket}

  def handle_event("no_connections_typed", %{"typed" => typed}, socket) when is_binary(typed),
    do: {:noreply, assign(socket, no_connections_typed: typed)}

  def handle_event("no_connections_confirmed", %{"typed" => typed}, socket) when is_binary(typed),
    do:
      {:noreply,
       assign(socket,
         no_connections_typed: typed,
         connections_waived: String.trim(typed) == @no_connections_ack
       )}

  def render(assigns) do
    draft = List.first(assigns.launch_drafts)
    typed = draft && DraftMarks.typed(draft, assigns.draft_values, @typed_params)
    treasury_done? = typed && treasury_ready?(typed, assigns.treasury_check)

    assigns =
      assign(assigns,
        launch_image_upload: assigns[:uploads][:launch_image],
        active_draft: draft,
        launch_ready?: typed && LaunchDraft.token_details_complete?(typed) && treasury_done?,
        confirm_treasury?: draft && LaunchDraft.treasury_confirmation_needed?(draft),
        missing:
          LaunchDraft.missing_token_details(typed || %{}) ++
            if(treasury_done?, do: [], else: [:treasury]),
        custody: custody(assigns.draft_values["treasury_path"]),
        terms: @terms,
        marks: marks(assigns.draft_errors, assigns.draft_values),
        links_given?: Enum.any?(@link_params, &(assigns.draft_values[&1] != "")),
        opening: LaunchActions.opening()
      )

    ~H"""
    <div class="create-page">
      <header class="create-page__header">
        <h1>Create Revstake</h1>
        <.launch_kind_choice current={:revstake} />
      </header>
      <.draft_error_state :if={@status == :error} href="/autolaunch/agent-business" />
      <div :if={@status != :error} id="autolaunch-create" class="create-page__layout">
        <div class="create-page__main">
          <section
            class="create-page__form rg-panel rg-panel--surface"
            aria-label="Your Revstake token"
          >
            <RegentsWeb.Autolaunch.Components.AgentSetFields.agent_set_fields
              :if={@active_draft}
              draft={@active_draft}
            />
            <form
              id="launch-token-details"
              class="create-page__fields"
              phx-change="type_launch_token_details"
              phx-submit="autosave_launch_token_details"
            >
              <div class="create-page__identity">
                <.image_upload
                  upload={@launch_image_upload}
                  image={@draft_values["image"]}
                  notice={@image_notice}
                />
                <div class="create-page__stack">
                  <.draft_field
                    form_id="launch-token-details"
                    prefix="launch_draft"
                    blur_event="autosave_launch_field"
                    param="name"
                    label="Name"
                    value={@draft_values["name"]}
                    error={@marks["name"]}
                    motion_refusal
                  />
                  <.draft_field
                    form_id="launch-token-details"
                    prefix="launch_draft"
                    blur_event="autosave_launch_field"
                    param="symbol"
                    label="Ticker"
                    value={@draft_values["symbol"]}
                    error={@marks["symbol"]}
                    warning={@ticker_taken? && "Another launch already uses this ticker."}
                    motion_refusal
                  />
                  <div class="create-menu">
                    <span class="create-page__label">Chain</span>
                    <span class="create-menu__button create-menu__button--fixed">
                      <span class="create-chain create-chain--base" aria-hidden="true"></span>
                      <span class="create-menu__value">Base</span>
                    </span>
                  </div>
                </div>
              </div>
              <.token_folds
                fold_prefix="launch"
                form_id="launch-token-details"
                prefix="launch_draft"
                blur_event="autosave_launch_field"
                values={@draft_values}
                errors={@marks}
                links_given?={@links_given?}
                motion_refusal
              />
            </form>
            <.socials_fold
              id="launch-socials"
              current_human_id={@current_human_id}
              session_lease={@session_lease}
            />
            <p class="create-page__section">Settings</p>
            <.fold id="launch-treasury" icon="shield-check" title="Treasury" open>
              <form
                id="launch-treasury-details"
                class="create-page__fields"
                phx-change="type_launch_treasury"
                phx-submit="autosave_launch_treasury"
              >
                <.custody_menu form_id="launch-treasury-details" path={@custody} />
                <.draft_field
                  form_id="launch-treasury-details"
                  prefix="launch_draft"
                  blur_event="autosave_launch_field"
                  param="treasury"
                  label="Treasury address"
                  value={@draft_values["treasury"]}
                  error={@marks["treasury"]}
                  motion_refusal
                >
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
          </section>
          <.live_component
            :if={
              @active_draft &&
                (@launched? ||
                   (((@launch_ready? && !@confirm_treasury?) || @reviewing?) &&
                      (@has_connections || @connections_waived)))
            }
            module={RegentsWeb.Autolaunch.LaunchWalletComponent}
            id={"autolaunch-launch-wallet-#{@active_draft.id}"}
            draft={@active_draft}
            authenticated
            launches_paused?={@launches_paused?}
            listings={@listings}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
            side="#launch-side"
          />
        </div>
        <aside id="create-preview" class="create-page__side" aria-label="Your launch">
          <.summary_card
            id="revstake-summary"
            name={@draft_values["name"]}
            symbol={@draft_values["symbol"]}
            image={@draft_values["image"]}
            color={@image_color}
            pair="REGENT"
            chain={:base}
            sold="20%"
            connections={@creator_connections}
            terms={@terms}
          >
            <:row label="Opening price">
              <MarketCard.price_figure
                amount={@opening.price}
                unit="REGENT"
                rate={regent_rate(@regent_rate)}
              />
            </:row>
            <:row label="FDV">
              {MarketCard.money(@opening.fdv, regent_rate(@regent_rate), "REGENT")}
            </:row>
            <:row label="Raises in">REGENT</:row>
            <:row label="Treasury">{@custody.name}</:row>
          </.summary_card>
          <div id="launch-transactions" class="create-page__launch">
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
              <p class="create-page__need">Still needed: {DraftMarks.still_needed(@missing)}</p>
            <% end %>
            <Regent.Primitives.button
              :if={!@current_human_id}
              type="button"
              class="create-page__launch-button"
              data-account-target="sign-in"
            >
              Sign in to save and launch
            </Regent.Primitives.button>
            <p
              :if={@draft_notice}
              class={"create-page__notice create-page__notice--#{@draft_notice.tone}"}
              role={if @draft_notice.tone == :error, do: "alert", else: "status"}
            >
              {@draft_notice.message}
            </p>
          </div>
        </aside>
      </div>
      <section :if={@status != :error} class="create-page__info" aria-labelledby="create-info-title">
        <h2 id="create-info-title" class="create-page__info-title">Details</h2>
        <.launch_plan
          id="revstake-plan"
          kind={:revstake}
          ticker={CreateDraft.present(@draft_values["symbol"], "tokens")}
          minimum="About 0.000000001 REGENT, the whole sale at the floor price, so any real bid reaches it"
          chosen={[{"Treasury", CreateDraft.present(@draft_values["treasury"], "Not set yet")}]}
        />
      </section>
      <.draft_carry_over
        id="launch-carry-over"
        key="autolaunch:create:revstake"
        signed_in={@current_human_id != nil}
      />
    </div>
    """
  end

  def handle_info({:launch_review, :open}, socket),
    do: {:noreply, assign(socket, reviewing?: true, draft_notice: nil)}

  def handle_info({:launch_review, news}, socket) when news in [:closed, :launched] do
    socket = assign(socket, reviewing?: false, launched?: news == :launched)

    socket =
      if news == :launched,
        do: assign(socket, connections_waived: false, no_connections_typed: ""),
        else: socket

    case CreateDraft.human_actor(socket) do
      nil -> {:noreply, socket}
      actor -> {:noreply, socket |> load_create(actor) |> CreateDraft.assign_ticker_taken()}
    end
  end

  def handle_info({:autolaunch_listings_changed, _}, socket),
    do: {:noreply, update(socket, :listings, &(&1 + 1))}

  def handle_info({:creator_connections, :changed}, socket),
    do: {:noreply, assign_connections(socket)}

  def handle_info({:linked_identities_changed, _, _}, socket),
    do: {:noreply, CreateDraft.refresh_linked_identities(socket, &assign_connections/1)}

  def handle_info({:shared_reading, {:chain_head, "base"}}, socket),
    do: {:noreply, read_launches_paused(socket)}

  def handle_info({:agent_draft_saved, "revstake"}, %{assigns: %{reviewing?: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:agent_draft_saved, "revstake"}, socket) do
    actor = CreateDraft.human_actor(socket)
    unsaved = Map.take(socket.assigns.draft_values, Map.keys(socket.assigns.draft_errors))

    case reload_draft(actor) do
      {:ok, draft} ->
        socket = assign_loaded_draft(socket, draft, actor)

        {:noreply,
         socket
         |> assign(draft_values: Map.merge(socket.assigns.draft_values, unsaved))
         |> CreateDraft.assign_ticker_taken()
         |> check_treasury()}

      {:error, _} ->
        {:noreply, socket}
    end
  end

  def handle_async(:treasury_check, result, socket),
    do: {:noreply, assign(socket, treasury_check: checked(socket.assigns.treasury_check, result))}

  def handle_async(:launches_paused, {:ok, {:ok, paused}}, socket),
    do: {:noreply, assign(socket, launches_paused?: paused)}

  def handle_async(:launches_paused, _, socket), do: {:noreply, socket}

  defp typed_values(socket, params) do
    values = Map.take(params["launch_draft"] || %{}, @typed_params)
    assign(socket, draft_values: Map.merge(socket.assigns.draft_values, values))
  end

  defp saved_value(socket, field) do
    draft = List.first(socket.assigns.launch_drafts) || socket.assigns.sketch
    Map.get(draft, String.to_existing_atom(field)) || ""
  end

  defp autosaved(socket, event, values) do
    refused = Map.drop(socket.assigns.draft_errors, Map.keys(values))
    unsaved = Map.take(socket.assigns.draft_values, Map.keys(refused))

    socket =
      case save_section(socket, event, values) do
        {:ok, saved} ->
          assign(saved,
            draft_values: Map.merge(saved.assigns.draft_values, unsaved),
            draft_errors: refused,
            draft_notice: CreateDraft.saved_notice(saved, "Saved to your account.")
          )

        {:error, errors} ->
          assign(socket,
            draft_values: Map.merge(socket.assigns.draft_values, values),
            draft_errors: Map.merge(refused, errors),
            draft_notice: CreateDraft.unsaved_notice(socket, errors)
          )
      end

    socket |> CreateDraft.assign_ticker_taken() |> check_treasury() |> keep()
  end

  defp save_section(socket, event, values) do
    case CreateDraft.human_actor(socket) do
      nil ->
        case Regents.Autolaunch.sketch_launch_draft(
               socket.assigns.sketch,
               Map.fetch!(@actions, event),
               values
             ) do
          {:ok, sketch} -> {:ok, assign_sketch(socket, sketch)}
          error -> {:error, CreateDraft.field_errors(error, @stored_params)}
        end

      actor ->
        with {:ok, _} <- save_draft(socket, actor, &autosave_draft(event, &1, values, actor)),
             {:ok, reloaded} <- reload_draft(actor) do
          {:ok, assign_loaded_draft(socket, reloaded, actor)}
        else
          error -> {:error, CreateDraft.field_errors(error, @stored_params)}
        end
    end
  end

  defp restore(socket, values) do
    values = Map.filter(values, fn {_, v} -> is_binary(v) end)

    {socket, unsaved, errors} =
      CreateDraft.restore_sections(socket, @autosave_events, @sections, values, &save_section/3)

    socket
    |> assign(
      draft_values: Map.merge(socket.assigns.draft_values, unsaved),
      draft_errors: errors,
      draft_notice:
        if(unsaved == %{},
          do: CreateDraft.saved_notice(socket, "Saved to your account."),
          else: CreateDraft.unsaved_notice(socket, errors)
        )
    )
    |> CreateDraft.assign_ticker_taken()
    |> check_treasury()
  end

  defp keep(%{assigns: %{current_human_id: nil}} = socket) do
    fresh = CreateDraft.draft_values(%LaunchDraft{}, @stored_params)
    keep_draft(socket, Map.reject(socket.assigns.draft_values, fn {k, v} -> fresh[k] == v end))
  end

  defp keep(socket), do: socket

  defp assign_sketch(socket, sketch),
    do:
      assign(socket,
        sketch: sketch,
        draft_values: CreateDraft.draft_values(sketch, @stored_params),
        status: :ready
      )

  defp autosave_draft("autosave_launch_token_details", d, v, a),
    do: Regents.Autolaunch.autosave_launch_token_details(d, v, actor: a)

  defp autosave_draft("autosave_launch_treasury", d, v, a),
    do: Regents.Autolaunch.autosave_launch_treasury(d, v, actor: a)

  defp handle_image_progress(:launch_image, %{done?: true} = entry, socket) do
    CreateDraft.finish_image(entry, socket, &attach_image/4, fn s, stored, actor ->
      s
      |> assign_loaded_draft(stored.draft, actor)
      |> assign_draft_values(
        stored.draft
        |> CreateDraft.draft_values(@stored_params)
        |> Map.put("image", LaunchDraftImageStorage.public_url(stored.image))
      )
      |> assign(draft_errors: %{}, image_notice: nil)
    end)
  end

  defp handle_image_progress(:launch_image, _, socket), do: {:noreply, socket}

  defp load_create(socket, actor) do
    case current_or_new_draft(socket, actor) do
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

  defp watch_launches_paused(socket) do
    if connected?(socket) do
      SharedReading.subscribe(ChainHead.key("base"))
      read_launches_paused(socket)
    else
      socket
    end
  end

  defp read_launches_paused(socket),
    do: start_async(socket, :launches_paused, &LaunchActions.launches_paused/0)

  defp assign_loaded_draft(socket, draft, actor) do
    socket
    |> assign_draft_values(CreateDraft.draft_values(draft, @stored_params))
    |> assign(launch_drafts: [draft], current_human_id: actor.human_account_id, status: :ready)
  end

  defp assign_draft_values(
         %{assigns: %{draft_values: %{"image" => img}}} = socket,
         %{"image" => img} = values
       ),
       do: assign(socket, draft_values: values)

  defp assign_draft_values(socket, %{"image" => img} = values),
    do: assign(socket, draft_values: values, image_color: ImageColor.for_url(img))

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

  defp safe_address(%{"treasury_path" => "safe", "treasury" => t}) do
    if LaunchDraft.treasury_address?(t) and not Lab.test_chain?(), do: String.downcase(t)
  end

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

  defp save_draft(socket, actor, write),
    do:
      Session.transact(socket, fn -> with {:ok, d} <- found_or_new_draft(actor), do: write.(d) end)

  defp attach_image(socket, actor, bytes, entry),
    do:
      save_draft(
        socket,
        actor,
        &LaunchDraftImageStorage.store_and_attach(
          &1,
          bytes,
          entry.client_type,
          entry.client_name,
          actor
        )
      )

  defp confirm_treasury(actor, treasury) do
    with {:ok, d} <- reload_draft(actor),
         do: Regents.Autolaunch.confirm_launch_agent_treasury(d, treasury, actor: actor)
  end

  defp current_or_new_draft(socket, actor) do
    case Regents.Autolaunch.get_my_account_launch_draft(actor: actor) do
      {:ok, nil} -> Session.transact(socket, fn -> found_or_new_draft(actor) end)
      read -> read
    end
  end

  defp found_or_new_draft(actor) do
    case Regents.Autolaunch.get_my_account_launch_draft(actor: actor) do
      {:ok, nil} -> Regents.Autolaunch.create_launch_draft(%{}, actor: actor)
      read -> read
    end
  end

  defp reload_draft(actor) do
    case Regents.Autolaunch.get_my_account_launch_draft(actor: actor) do
      {:ok, nil} -> {:error, :image_unavailable}
      other -> other
    end
  end

  defp assign_connections(%{assigns: %{current_human_id: id}} = socket),
    do:
      assign(socket,
        has_connections: Regents.Autolaunch.PublicIdentity.connected?(id),
        creator_connections: CreateDraft.creator_connections(id)
      )

  defp treasury_ready?(draft, check),
    do:
      LaunchDraft.treasury_complete?(draft) and
        (draft.treasury_path != :safe or Lab.test_chain?() or safe_found?(draft.treasury, check))

  defp safe_found?(t, %{address: a, state: :two_of_three_safe}), do: Address.equal?(t, a)
  defp safe_found?(_, _), do: false

  defp regent_rate(%{ok?: true, result: %Decimal{} = r}), do: r
  defp regent_rate(_), do: nil

  defp safe_line(%{state: :two_of_three_safe}), do: "2-of-3 Safe found"
  defp safe_line(%{state: :wallet}), do: "This is a wallet, not a Safe"
  defp safe_line(%{state: :no_safe}), do: "No Safe at this address"
  defp safe_line(%{state: :other_safe}), do: "Safe, but not 2 of 3"
  defp safe_line(%{state: :unread}), do: "Base could not be read just now"
  defp safe_line(_), do: nil

  defp custody(path) do
    value = if path in [nil, ""], do: "safe", else: to_string(path)
    Enum.find(@custody_options, &(&1.value == value))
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
    >
      Create a Safe
    </a>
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
      >
        Skip connections
      </Regent.Primitives.button>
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
            >
              Cancel
            </Regent.Primitives.button>
            <Regent.Primitives.button type="submit" disabled={!@matched?}>Continue</Regent.Primitives.button>
          </div>
        </form>
      </dialog>
    </div>
    """
  end

  defp marks(errors, values) do
    marks = DraftMarks.marked(errors, values)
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
