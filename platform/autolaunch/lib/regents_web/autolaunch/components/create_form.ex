defmodule RegentsWeb.Autolaunch.Components.CreateForm do
  @moduledoc false
  use RegentsWeb, :html
  require Logger

  import Phoenix.LiveView,
    only: [
      allow_upload: 3,
      connected?: 1,
      consume_uploaded_entry: 3,
      push_event: 3,
      put_private: 3,
      send_update: 2,
      start_async: 3
    ]

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [link_icon: 1]
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch, as: AL
  alias Regents.Autolaunch.LaunchActions, as: RevstakeLaunchActions
  alias Regents.Autolaunch.Stocks.{FeeSchedule, LaunchActions}

  alias Regents.Autolaunch.{AgentDrafts, ChainHead, ImageColor, LaunchChain, LaunchLinks}
  alias Regents.Autolaunch.{LaunchDraftImageStorage, Listings, StoredImage, Ticker}
  alias Regents.Autolaunch.Stocks.LaunchDraftImageStorage, as: StocksImageStorage

  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, MarketCard}
  alias RegentsWeb.Live.Session

  @link_params ~w(telegram discord other_link_1 other_link_2 other_link_3)
  @proceeds %{
    memestock: [
      {:pool, "Trading pool, locked forever", "All of it",
       "Paired with the pool tokens at the final auction price."},
      {:creator, "You, the creator", "None",
       "There is no launch fee. You earn a share of every trade instead."}
    ],
    revstake: [
      {:pool, "Trading pool, locked forever", "Up to half",
       "Paired with the pool tokens at the final auction price."},
      {:creator, "Your treasury", "At least half",
       "Every REGENT the pool does not take, as soon as the pool opens. There is no launch fee."}
    ]
  }
  @agent_labels %{
    name: "Name",
    symbol: "Ticker",
    description: "Description",
    website: "Website",
    telegram: "Telegram",
    discord: "Discord",
    other_link_1: "Link",
    other_link_2: "Link",
    other_link_3: "Link",
    image: "Picture",
    treasury: "Treasury address",
    treasury_path: "Treasury owner",
    chain: "Chain",
    stock_address: "Paired stock"
  }
  @treasury_paths %{
    safe: "A Safe",
    contract: "A smart contract account",
    eoa: "A private key (EOA)"
  }
  @missing_labels %{
    name: "name",
    symbol: "ticker",
    description: "description",
    website: "a full https:// website",
    telegram: "a t.me Telegram link",
    discord: "a Discord invite link",
    other_link_1: "a full https:// link",
    other_link_2: "a full https:// link",
    other_link_3: "a full https:// link",
    image: "image",
    stock_address: "paired stock",
    treasury: "treasury"
  }

  def saved_value(src, f), do: Map.get(src, String.to_existing_atom(f)) || ""

  def base_assigns(socket, page_path, stored_params, extra \\ []) do
    socket
    |> assign(RegentsWeb.Autolaunch.PublicDocuments.page(page_path))
    |> assign(
      [
        draft_values: Map.new(stored_params, &{&1, ""}),
        draft_errors: %{},
        draft_notice: nil,
        image_notice: nil,
        image_color: nil,
        creator_connections: %{},
        reviewing?: false,
        launched?: false,
        listings: 0,
        ticker_taken?: false,
        launches_paused?: false,
        current_human_id: nil,
        status: :loading
      ] ++ extra
    )
  end

  def mount_actor(socket, nil, cfg) do
    s = cfg.assign_sketch.(socket, cfg.blank)
    {:ok, if(connected?(s) and cfg[:on_guest], do: cfg.on_guest.(s), else: s)}
  end

  def mount_actor(socket, actor, cfg) do
    s =
      socket
      |> ensure_upload(cfg.upload, cfg.progress)
      |> assign(current_human_id: actor.human_account_id)

    if connected?(s) do
      s =
        s
        |> subscribe_once(:listings, &Listings.subscribe/0)
        |> subscribe_once({:agent_drafts, cfg.kind, actor.human_account_id}, fn ->
          AgentDrafts.subscribe(Atom.to_string(cfg.kind), actor.human_account_id)
        end)
        |> subscribe_once({:linked_identities, actor.human_account_id}, fn ->
          Accounts.subscribe_linked_identities(actor.human_account_id)
        end)

      {:ok, s |> cfg.on_connected.(actor) |> assign_ticker_taken()}
    else
      {:ok, s}
    end
  end

  defp ensure_upload(socket, upload_key, progress) do
    if Map.has_key?(socket.assigns[:uploads] || %{}, upload_key) do
      socket
    else
      allow_upload(socket, upload_key,
        accept: ~w(.png .jpg .jpeg .webp),
        max_entries: 1,
        max_file_size: 2_097_152,
        auto_upload: true,
        progress: progress
      )
    end
  end

  defp subscribe_once(socket, key, fun) do
    subs = socket.private[:create_form_subs] || MapSet.new()

    if MapSet.member?(subs, key) do
      socket
    else
      fun.()
      put_private(socket, :create_form_subs, MapSet.put(subs, key))
    end
  end

  def handle_paused_async({:ok, {:ok, p}}, s), do: {:noreply, assign(s, launches_paused?: p)}
  def handle_paused_async(_, s), do: {:noreply, s}

  def handle_common_info({:launch_review, :open}, s, _),
    do: {:noreply, assign(s, reviewing?: true, draft_notice: nil)}

  def handle_common_info({:launch_review, news}, s, cfg) when news in [:closed, :launched] do
    s =
      s
      |> then(&if(news == :launched && cfg[:on_launched], do: cfg.on_launched.(&1), else: &1))
      |> assign(reviewing?: false, launched?: news == :launched)

    case human_actor(s) do
      nil -> {:noreply, s}
      actor -> {:noreply, s |> cfg.reload_view.(actor) |> assign_ticker_taken()}
    end
  end

  def handle_common_info({:autolaunch_listings_changed, _}, s, _),
    do: {:noreply, update(s, :listings, &(&1 + 1))}

  def handle_common_info({:creator_connections, :changed}, s, cfg),
    do: {:noreply, cfg.assign_connections.(s)}

  def handle_common_info({:linked_identities_changed, _, _}, s, cfg),
    do: {:noreply, refresh_linked_identities(s, cfg.assign_connections)}

  def handle_common_info({:shared_reading, {:chain_head, h}}, s, %{head: h, paused: p}),
    do: {:noreply, start_async(s, :launches_paused, p)}

  def handle_common_info({:agent_draft_saved, k}, %{assigns: %{reviewing?: true}} = s, %{kind: k}),
      do: {:noreply, s}

  def handle_common_info({:agent_draft_saved, k}, s, %{kind: k} = cfg) do
    actor = human_actor(s)
    unsaved = Map.take(s.assigns.draft_values, Map.keys(s.assigns.draft_errors))

    case cfg.reload_draft.(actor) do
      {:ok, draft} ->
        s = cfg.assign_loaded.(s, draft, actor)

        {:noreply,
         s
         |> assign(draft_values: Map.merge(s.assigns.draft_values, unsaved))
         |> assign_ticker_taken()
         |> then(cfg[:after_agent] || (& &1))}

      {:error, _} ->
        {:noreply, s}
    end
  end

  def handle_common_info(_, s, _), do: {:noreply, s}

  def merge_typed(s, params, root, keys),
    do:
      assign(s,
        draft_values: Map.merge(s.assigns.draft_values, Map.take(params[root] || %{}, keys))
      )

  def autosave_field(socket, src, f, v, save_fn) do
    if v == saved_value(src, f) and not is_map_key(socket.assigns.draft_errors, f),
      do: {:noreply, socket},
      else: {:noreply, save_fn.()}
  end

  def persist_draft(socket, kind, stored_params, action, values, write_fn, opts) do
    case do_persist_draft(human_actor(socket), socket, kind, action, values, write_fn, opts) do
      {:ok, saved} -> {:ok, saved}
      err -> {:error, field_errors(err, stored_params)}
    end
  end

  defp do_persist_draft(nil, socket, kind, action, values, _write_fn, opts) do
    with {:ok, s} <- sketch_draft(kind, socket.assigns.sketch, action, values),
         do: {:ok, opts[:sketch].(socket, s)}
  end

  defp do_persist_draft(actor, socket, kind, _action, _values, write_fn, opts) do
    with {:ok, saved} <- save_draft(socket, actor, kind, &write_fn.(&1, actor)),
         {:ok, loaded} <- if(opts[:reload?], do: reload_draft(kind, actor), else: {:ok, saved}),
         do: {:ok, opts[:saved].(socket, loaded, actor)}
  end

  def apply_autosave(socket, values, res, opts) do
    refused =
      if opts[:keep_other_errors?],
        do: Map.drop(socket.assigns.draft_errors, Map.keys(values)),
        else: %{}

    unsaved = Map.take(socket.assigns.draft_values, Map.keys(refused))

    case res do
      {:ok, saved} ->
        saved
        |> then(opts[:on_saved] || (& &1))
        |> assign(
          draft_values: Map.merge(saved.assigns.draft_values, unsaved),
          draft_errors: refused,
          draft_notice: saved_notice(saved, opts[:saved_msg])
        )

      {:error, errors} ->
        assign(socket,
          draft_values: Map.merge(socket.assigns.draft_values, values),
          draft_errors: Map.merge(refused, errors),
          draft_notice: unsaved_notice(socket, errors)
        )
    end
    |> assign_ticker_taken()
  end

  def wallet_spec(a, draft, side, extra \\ %{}) do
    Map.merge(
      %{
        module: RegentsWeb.Autolaunch.LaunchWalletComponent,
        draft: draft,
        listings: a.listings,
        current_human_id: a.current_human_id,
        session_lease: a.session_lease,
        side: side
      },
      extra
    )
  end

  def restore_event(%{assigns: %{status: :error}} = s, _, _), do: {:reply, %{taken: false}, s}
  def restore_event(s, values, f), do: {:reply, %{taken: true}, f.(s, values)}

  def keep_unsaved(socket, blank, params, extra_fn \\ & &1)

  def keep_unsaved(%{assigns: %{current_human_id: nil}} = s, blank, params, extra_fn) do
    fresh = draft_values(blank, params)
    vals = Map.reject(s.assigns.draft_values, fn {k, v} -> fresh[k] == v end)
    push_event(s, "keep_draft", %{values: extra_fn.(vals)})
  end

  def keep_unsaved(s, _, _, _), do: s

  def update_image_color(s, same, same), do: s
  def update_image_color(s, _, img), do: assign(s, image_color: ImageColor.for_url(img))

  def reload_draft(kind, actor) do
    case get_draft(kind, actor) do
      {:ok, nil} -> {:error, :draft_missing}
      other -> other
    end
  end

  def human_actor(%{assigns: %{access_context: %{principal: {:human, %{id: id}}}}})
      when is_integer(id),
      do: %Human{human_account_id: id}

  def human_actor(_), do: nil

  def creator_connections(id) do
    c = %{creator_human_account_id: id}
    AutolaunchHelpers.connections_for(c, AutolaunchHelpers.creator_connections_for([c]))
  end

  def refresh_linked_identities(%{assigns: %{current_human_id: id}} = s, assign_fn)
      when is_integer(id) do
    send_update(RegentsWeb.Autolaunch.CreatorConnectionsComponent,
      id: "creator-connections",
      current_human_id: id,
      session_lease: s.assigns.session_lease
    )

    assign_fn.(s)
  end

  def refresh_linked_identities(s, _), do: s

  def assign_ticker_taken(s),
    do: assign(s, ticker_taken?: Ticker.taken?(s.assigns.draft_values["symbol"]))

  def watch_launches_paused(socket, head_name, read_fn) do
    if connected?(socket) do
      socket
      |> subscribe_once({:chain_head, head_name}, fn ->
        SharedReading.subscribe(ChainHead.key(head_name))
      end)
      |> start_async(:launches_paused, read_fn)
    else
      socket
    end
  end

  def current_or_new_draft(socket, actor, kind) do
    case get_draft(kind, actor) do
      {:ok, nil} -> Session.transact(socket, fn -> found_or_new_draft(kind, actor) end)
      read -> read
    end
  end

  def save_draft(socket, actor, kind, write_fn),
    do:
      Session.transact(socket, fn ->
        with {:ok, d} <- found_or_new_draft(kind, actor), do: write_fn.(d)
      end)

  defp found_or_new_draft(kind, actor) do
    case get_draft(kind, actor) do
      {:ok, nil} -> create_draft(kind, actor)
      read -> read
    end
  end

  defp get_draft(:revstake, a), do: AL.get_my_account_launch_draft(actor: a)
  defp get_draft(:memestock, a), do: AL.get_my_stocks_launch_draft(actor: a)
  defp create_draft(:revstake, a), do: AL.create_launch_draft(%{}, actor: a)
  defp create_draft(:memestock, a), do: AL.create_stocks_launch_draft(%{}, actor: a)
  defp sketch_draft(:revstake, sk, act, v), do: AL.sketch_launch_draft(sk, act, v)
  defp sketch_draft(:memestock, sk, act, v), do: AL.sketch_stocks_launch_draft(sk, act, v)

  def draft_values(draft, params) do
    Map.new(params, fn p ->
      v = Map.get(draft, String.to_existing_atom(p))
      {p, if(is_nil(v), do: "", else: to_string(v))}
    end)
  end

  def saved_notice(%{assigns: %{current_human_id: nil}}, _), do: nil
  def saved_notice(_, msg), do: %{tone: :success, message: msg}
  def unsaved_notice(%{assigns: %{current_human_id: nil}}, _), do: nil

  def unsaved_notice(_, errors) when errors == %{},
    do: %{
      tone: :error,
      message: "That change could not be saved just now. Try again in a moment."
    }

  def unsaved_notice(_, _),
    do: %{tone: :error, message: "That change could not be saved. Check the marked field."}

  def field_errors({:error, %Ash.Changeset{errors: e}}, params),
    do: field_errors({:error, Ash.Error.to_error_class(e)}, params)

  def field_errors({:error, %Ash.Error.Invalid{errors: errors}} = failure, params) do
    marked =
      for %{field: f} = e <- errors,
          to_string(f) in params,
          into: %{},
          do: {to_string(f), error_message(e)}

    if marked == %{}, do: unmarked(failure), else: marked
  end

  def field_errors({:error, :sign_in_unread}, _), do: %{}
  def field_errors(failure, _), do: unmarked(failure)

  defp unmarked(failure) do
    Logger.warning("launch draft could not be saved: #{inspect(failure)}")
    %{}
  end

  defp error_message(%Ash.Error.Changes.Required{}), do: "Fill this in."
  defp error_message(%{message: msg}), do: msg

  # Phoenix supplies the completed-upload temp path; never user-controlled.
  # sobelow_skip ["Traversal.FileModule"]
  def finish_image(kind, entry, socket, on_saved) do
    storage = if kind == :revstake, do: LaunchDraftImageStorage, else: StocksImageStorage

    with bytes when is_binary(bytes) <-
           consume_uploaded_entry(socket, entry, fn %{path: path} -> File.read(path) end),
         %Human{} = actor <- human_actor(socket),
         {:ok, stored} <-
           save_draft(
             socket,
             actor,
             kind,
             &storage.store_and_attach(&1, bytes, entry.client_type, entry.client_name, actor)
           ) do
      {:noreply, on_saved.(socket, stored, actor)}
    else
      {:error, ended} when ended in [:stale_authority, :session_lease_required] ->
        {:noreply, Session.lapse(socket)}

      err ->
        {:noreply, assign(socket, image_notice: image_error_copy(err))}
    end
  end

  defp image_error_copy({:error, :image_changed}),
    do:
      "The saved image changed while this one was uploading. Your newer image was kept; choose again to replace it."

  defp image_error_copy({:error, :too_many_pixels}),
    do: "That picture is too big. Choose one no larger than 4096 by 4096 pixels."

  defp image_error_copy({:error, :sign_in_unread}),
    do: "That did not go through. Try again in a moment."

  defp image_error_copy(_), do: "That file is not a complete PNG, JPEG, or WebP image under 2 MB."

  def present(value, placeholder) do
    case String.trim(value || "") do
      "" -> placeholder
      trimmed -> trimmed
    end
  end

  def marked(errors, values) do
    links = Map.new(LaunchLinks.fields(), &{&1, values[Atom.to_string(&1)]})
    {symbol, website} = {values["symbol"], values["website"]}

    LaunchLinks.problems(links)
    |> Map.new(fn {f, hint} -> {Atom.to_string(f), hint} end)
    |> then(
      &if(symbol in [nil, ""] or Ticker.complete?(symbol),
        do: &1,
        else: Map.put(&1, "symbol", Ticker.hint())
      )
    )
    |> then(
      &if(website in [nil, ""] or LaunchLinks.web_link?(website),
        do: &1,
        else: Map.put(&1, "website", LaunchLinks.web_link_hint())
      )
    )
    |> Map.merge(errors)
  end

  def typed(draft, values, params) do
    typed = Map.new(params, &{String.to_existing_atom(&1), values[&1]})
    Map.merge(draft, %{typed | symbol: String.upcase(typed.symbol)})
  end

  def still_needed(fields) do
    case Enum.split(Enum.map(fields, &Map.fetch!(@missing_labels, &1)), -1) do
      {[], [only]} -> only
      {rest, [last]} -> Enum.join(rest, ", ") <> " and " <> last
    end
  end

  def finish_restore(socket, events, sections, values, save_fn, saved_msg) do
    {socket, unsaved, errors} =
      Enum.reduce(events, {socket, %{}, %{}}, fn event, acc ->
        restore_section(acc, event, Map.take(values, Map.fetch!(sections, event)), save_fn)
      end)

    socket
    |> assign(
      draft_values: Map.merge(socket.assigns.draft_values, unsaved),
      draft_errors: errors,
      draft_notice:
        if(unsaved == %{},
          do: saved_notice(socket, saved_msg),
          else: unsaved_notice(socket, errors)
        )
    )
    |> assign_ticker_taken()
  end

  defp restore_section(acc, _, section, _) when map_size(section) == 0, do: acc

  defp restore_section({sock, unsaved, errors}, event, section, save_fn) do
    case save_fn.(sock, event, section) do
      {:ok, sock} -> {sock, unsaved, errors}
      {:error, marked} -> {sock, Map.merge(unsaved, section), Map.merge(errors, marked)}
    end
  end

  # --- Shared UI Components ---

  attr :state, :map, required: true
  attr :page, :map, required: true
  attr :field_ctx, :map, required: true
  attr :card, :map, required: true
  attr :plan, :map, required: true
  slot :chain_picker, required: true
  slot :after_identity
  slot :after_socials
  slot :wallet
  slot :summary_rows, required: true
  slot :launch_controls, required: true
  slot :after_launch

  def create_page(assigns) do
    vals = assigns.field_ctx.values
    st = assigns.state

    assigns =
      assign(assigns,
        upload: st[:uploads][assigns.page.upload_key],
        links_given?: Enum.any?(@link_params, &(vals[&1] != "")),
        card:
          Map.merge(assigns.card, %{
            name: vals["name"],
            symbol: vals["symbol"],
            image: vals["image"],
            color: st.image_color,
            connections: st.creator_connections
          })
      )

    ~H"""
    <div class="create-page">
      <header class="create-page__header">
        <h1>{@page.heading}</h1>
        <nav class="launch-kind" aria-label="Launch type">
          <.link patch={~p"/autolaunch/create"} aria-current={@page.kind == :memestock && "page"}>Memestock</.link>
          <.link
            patch={~p"/autolaunch/agent-business"}
            aria-current={@page.kind == :revstake && "page"}
          >Revstake</.link>
        </nav>
      </header>
      <div :if={@state.status == :error} class="autolaunch-empty" role="alert">
        <h2>Your draft didn’t open</h2>
        <p>It could not be read just now. Nothing you saved is lost.</p>
        <a href={@page.href} class="rg-button rg-button--primary"><span class="rg-button__label">Try again</span></a>
      </div>
      <div :if={@state.status != :error} id={@page[:layout_id]} class="create-page__layout">
        <div class="create-page__main">
          <section
            id={@page[:section_id]}
            class={@page.section_class}
            data-chain={@page[:data_chain]}
            aria-label={@page.section_label}
          >
            <.agent_set_fields :if={@page.draft} draft={@page.draft} />
            <form
              id={@field_ctx.form_id}
              class="create-page__fields"
              phx-change={@page.change_event}
              phx-submit={@page.submit_event}
            >
              <div class="create-page__identity">
                <.image_upload
                  upload={@upload}
                  image={@field_ctx.values["image"]}
                  notice={@state.image_notice}
                />
                <div class="create-page__stack">
                  <.draft_field f={@field_ctx} param="name" label="Name" />
                  <.draft_field
                    f={@field_ctx}
                    param="symbol"
                    label="Ticker"
                    hint={@page[:symbol_hint]}
                    warning={@page[:symbol_warning]}
                  />
                  {render_slot(@chain_picker)}
                </div>
              </div>
              {render_slot(@after_identity)}
              <.token_folds
                f={@field_ctx}
                fold_prefix={@page.fold_prefix}
                links_given?={@links_given?}
                description_placeholder={@page[:desc_placeholder]}
              />
            </form>
            <.fold id={"#{@page.fold_prefix}-socials"} icon="user" title="Socials">
              <.live_component
                :if={@state.current_human_id}
                module={RegentsWeb.Autolaunch.CreatorConnectionsComponent}
                id="creator-connections"
                current_human_id={@state.current_human_id}
                session_lease={@state.session_lease}
                bare
                notify
              />
              <ul :if={!@state.current_human_id} class="connections__list">
                <.connection
                  :for={{l, i} <- [{"X", :x}, {"GitHub", :github}, {"ENS", :ens}]}
                  label={l}
                  icon={i}
                >
                  <:actions>
                    <Regent.Primitives.button
                      type="button"
                      variant="secondary"
                      data-account-target="sign-in"
                    >Sign in</Regent.Primitives.button>
                  </:actions>
                </.connection>
              </ul>
            </.fold>
            {render_slot(@after_socials)}
          </section>
          {render_slot(@wallet)}
        </div>
        <aside id="create-preview" class="create-page__side" aria-label="Your launch">
          <.summary_card card={@card}>{render_slot(@summary_rows)}</.summary_card>
          <div id={@page.tx_id} class="create-page__launch">
            {render_slot(@launch_controls)}
            <p
              :if={@state.draft_notice}
              class={"create-page__notice create-page__notice--#{@state.draft_notice.tone}"}
              role={if @state.draft_notice.tone == :error, do: "alert", else: "status"}
            >
              {@state.draft_notice.message}
            </p>
          </div>
          {render_slot(@after_launch)}
        </aside>
      </div>
      <section
        :if={@state.status != :error}
        class="create-page__info"
        aria-labelledby="create-info-title"
      >
        <h2 id="create-info-title" class="create-page__info-title">Details</h2>
        <.launch_plan plan={@plan} />
      </section>
      <.draft_carry_over
        id={@page.carry_id}
        key={"autolaunch:create:#{@page.kind}"}
        signed_in={@state.current_human_id != nil}
      />
    </div>
    """
  end

  attr :show, :boolean, required: true

  def paused_notice(assigns),
    do:
      ~H'<p :if={@show} class="create-page__notice" role="status">New launches are paused right now.</p>'

  attr :show, :boolean, required: true

  def sign_in_launch_button(assigns) do
    ~H"""
    <Regent.Primitives.button
      :if={@show}
      type="button"
      class="create-page__launch-button"
      data-account-target="sign-in"
    >Sign in to save and launch</Regent.Primitives.button>
    """
  end

  attr :show, :boolean, required: true
  attr :missing, :list, required: true

  def review_needed(assigns) do
    ~H"""
    <%= if @show do %>
      <Regent.Primitives.button type="button" class="create-page__launch-button" disabled>Review launch</Regent.Primitives.button>
      <p class="create-page__need">Still needed: {still_needed(@missing)}</p>
    <% end %>
    """
  end

  attr :id, :string, required: true
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :open, :boolean, default: false
  slot :inner_block, required: true

  def fold(assigns) do
    ~H"""
    <details id={@id} class="create-fold" open={@open} phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="create-fold__head">
        <span class="create-fold__icon"><Regent.Icons.icon name={@icon} /></span>
        <span class="create-fold__title">{@title}</span>
        <Regent.Icons.icon name="chevron-down" class="create-fold__chevron" />
      </summary>
      <div class="create-fold__body">{render_slot(@inner_block)}</div>
    </details>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  slot :current, required: true
  slot :inner_block, required: true

  def menu(assigns) do
    ~H"""
    <div
      id={@id}
      class="create-menu"
      phx-hook="MotionPanels"
      phx-click-away={close_menu(@id)}
      phx-window-keydown={close_menu(@id)}
      phx-key="Escape"
    >
      <span id={"#{@id}-label"} class="create-page__label">{@label}</span>
      <button
        type="button"
        id={"#{@id}-button"}
        class="create-menu__button"
        aria-haspopup="true"
        aria-expanded="false"
        aria-controls={"#{@id}-list"}
        aria-labelledby={"#{@id}-label #{@id}-button"}
        phx-mounted={JS.ignore_attributes(["aria-expanded"])}
        phx-click={toggle_menu(@id)}
      >
        {render_slot(@current)}
        <Regent.Icons.icon name="chevron-down" class="create-menu__chevron" />
      </button>
      <div
        id={"#{@id}-list"}
        class="create-menu__list"
        hidden
        phx-hook=".CreateMenu"
        data-close={close_menu(@id)}
        data-button={"#{@id}-button"}
        {RegentsWeb.Motion.panel("menu", ["hidden"])}
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".CreateMenu">
      export default {
        mounted() {
          const container = this.el.closest(".create-menu"), button = document.getElementById(this.el.dataset.button)
          this.close = () => { if (!this.el.hidden) this.js().exec(this.el.dataset.close) }
          this.onPointerDown = e => { if (!this.el.hidden && container && !container.contains(e.target)) this.close() }
          this.onFocusOut = e => { if (!this.el.hidden && container && (!(e.relatedTarget instanceof Node) || !container.contains(e.relatedTarget))) this.close() }
          document.addEventListener("pointerdown", this.onPointerDown, true)
          container?.addEventListener("focusout", this.onFocusOut)
          this.el.addEventListener("click", e => { if (e.detail > 0 && e.target.closest("label")) this.close() })
          this.el.addEventListener("keydown", e => { if (e.key === "Enter" && e.target.type === "radio") { e.preventDefault(); this.close(); button?.focus() } })
        },
        destroyed() {
          document.removeEventListener("pointerdown", this.onPointerDown, true)
          this.el.closest(".create-menu")?.removeEventListener("focusout", this.onFocusOut)
        }
      }
    </script>
    """
  end

  def close_menu(js \\ %JS{}, id),
    do:
      js
      |> JS.set_attribute({"hidden", "hidden"}, to: "##{id}-list")
      |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id}-button")

  def toggle_menu(id),
    do:
      JS.toggle_attribute({"hidden", "hidden"}, to: "##{id}-list")
      |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "##{id}-button")
      |> JS.focus_first(to: "##{id}-list")

  attr :f, :map, required: true
  attr :param, :string, required: true
  attr :label, :string, required: true
  attr :kind, :atom, default: :text
  attr :optional, :boolean, default: false
  attr :placeholder, :string, default: nil
  attr :hint, :string, default: nil
  attr :warning, :string, default: nil
  slot :inner_block

  def draft_field(assigns) do
    f = assigns.f
    {val, err} = {f.values[assigns.param], f.errors[assigns.param]}
    id = "#{f.form_id}-#{assigns.param}"

    desc =
      [assigns.hint && "#{id}-hint", assigns.warning && "#{id}-warning", err && "#{id}-error"]
      |> Enum.filter(&is_binary/1)
      |> Enum.join(" ")

    maxlength = field_maxlength(assigns.param)
    name_bytes = if assigns.param == "name", do: byte_size(val || ""), else: nil

    assigns =
      assign(assigns,
        id: id,
        val: val,
        err: err,
        name_bytes: name_bytes,
        common:
          [
            id: id,
            name: "#{f.prefix}[#{assigns.param}]",
            form: f[:attach?] && f.form_id,
            placeholder: assigns.placeholder,
            maxlength: maxlength,
            "aria-invalid": err && "true",
            "aria-describedby": if(desc != "", do: desc),
            "phx-debounce": "150",
            "phx-blur": f.blur,
            "phx-value-field": assigns.param
          ]
          |> Enum.reject(&is_nil(elem(&1, 1)))
      )

    ~H"""
    <div class="rg-field create-field">
      <div class="create-field__label-row">
        <label for={@id}>{@label}<span :if={@optional} class="create-field__optional">optional</span></label>
        <span
          :if={!is_nil(@name_bytes)}
          class={["create-field__counter", @name_bytes > 64 && "create-field__counter--over"]}
          aria-live="polite"
        >
          {@name_bytes} / 64 bytes
        </span>
      </div>
      <textarea :if={@kind == :long_text} rows="3" {@common}>{@val}</textarea>
      <input :if={@kind == :text} type="text" value={@val} autocomplete="off" {@common} />
      {render_slot(@inner_block)}
      <p :if={@hint} id={"#{@id}-hint"} class="create-page__hint">{@hint}</p>
      <p :if={@warning} id={"#{@id}-warning"} class="create-page__hint" role="status">{@warning}</p>
      <p
        :if={@err}
        id={"#{@id}-error"}
        class="autolaunch-draft-error"
        role="alert"
        phx-hook={@f[:refusal?] && "MotionRefusal"}
        data-refused={@f[:refusal?]}
      >
        {@err}
      </p>
    </div>
    """
  end

  defp token_folds(assigns) do
    ~H"""
    <div class="create-page__folds">
      <.fold id={"#{@fold_prefix}-token-about"} icon="file-text" title="Description & website" open>
        <.draft_field
          f={@f}
          param="description"
          label="Description"
          kind={:long_text}
          placeholder={@description_placeholder}
        />
        <.draft_field f={@f} param="website" label="Website" optional placeholder="https://" />
      </.fold>
      <.fold id={"#{@fold_prefix}-token-links"} icon="link" title="Links" open={@links_given?}>
        <div class="create-page__pair">
          <.draft_field
            :for={
              {p, l, ph} <- [
                {"telegram", "Telegram", "https://t.me/yourgroup"},
                {"discord", "Discord", "https://discord.gg/invite"}
              ]
            }
            f={@f}
            param={p}
            label={l}
            optional
            placeholder={ph}
          />
        </div>
        <.draft_field
          :for={p <- ~w(other_link_1 other_link_2 other_link_3)}
          f={@f}
          param={p}
          label="Other link"
          optional
          placeholder="https://"
        />
      </.fold>
    </div>
    """
  end

  defp summary_card(assigns) do
    c = assigns.card

    assigns =
      assign(assigns,
        c: c,
        name: present(c.name, "Your token"),
        symbol: present(String.upcase(c.symbol || ""), "TICKER"),
        creator: List.first(MarketCard.connection_list(c.connections || %{}))
      )

    ~H"""
    <article id={@c.id} class="create-card rg-panel rg-panel--surface">
      <div class="create-card__top">
        <span class="create-card__tile" style={@c.color && "--image-color: #{@c.color}"}>
          <img
            :if={AutolaunchHelpers.present?(@c.image)}
            src={StoredImage.sized(@c.image, 160)}
            alt=""
            width="56"
            height="56"
            decoding="async"
            data-img-fallback="monogram"
          />
          <span
            hidden={AutolaunchHelpers.present?(@c.image)}
            data-img-fallback-target
            aria-hidden="true"
          >
            {AutolaunchHelpers.monogram(@name)}
          </span>
        </span>
        <div class="create-card__names">
          <strong>{@name}</strong>
          <span>{@symbol} / {@c.pair}</span>
          <span :if={@creator}>by {@creator.handle}</span>
        </div>
      </div>
      <span class="create-card__chain">
        <span class={"create-chain create-chain--#{@c.chain}"} aria-hidden="true"></span>
        {LaunchChain.label(@c.chain)}
      </span>
      <div class="create-card__sold">
        <span class="create-card__meter" aria-hidden="true"><i style={"width: #{@c.sold}"}></i></span>
        <p><span>Auction</span><span>{@c.sold}</span></p>
      </div>
      <dl class="create-card__rows">{render_slot(@inner_block)}</dl>
      <Regent.Primitives.disclosure
        id={"#{@c.id}-terms"}
        summary="Every term"
        class="create-card__terms"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <dl class="create-card__rows create-card__rows--terms">
          <div :for={{l, v} <- @c.terms}>
            <dt>{l}</dt><dd>{v}</dd>
          </div>
        </dl>
      </Regent.Primitives.disclosure>
    </article>
    """
  end

  defp draft_carry_over(assigns) do
    ~H"""
    <div
      id={@id}
      hidden
      phx-hook=".DraftCarryOver"
      data-key={@key}
      data-signed-in={to_string(@signed_in)}
    >
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".DraftCarryOver">
      export default {
        mounted() {
          const key = this.el.dataset.key, signedIn = this.el.dataset.signedIn === "true"
          let values = null
          try { values = JSON.parse(sessionStorage.getItem(key) ?? "null") } catch { values = null }
          if (!signedIn) {
            this.handleEvent("keep_draft", ({values}) => {
              try {
                if (Object.keys(values).length === 0) sessionStorage.removeItem(key)
                else sessionStorage.setItem(key, JSON.stringify(values))
              } catch {}
            })
          }
          if (values && typeof values === "object" && Object.keys(values).length > 0) {
            this.pushEvent("restore_draft", {values}, ({taken}) => {
              if (!signedIn || !taken) return
              try { sessionStorage.removeItem(key) } catch {}
            })
          }
        }
      }
    </script>
    """
  end

  defp image_upload(assigns) do
    up = assigns.upload

    assigns =
      assign(assigns,
        image: assigns.image || "",
        errors:
          if(up,
            do: upload_errors(up) ++ Enum.flat_map(up.entries, &upload_errors(up, &1)),
            else: []
          )
      )

    ~H"""
    <div class="image-upload">
      <span class="image-upload__label">Token image</span>
      <button :if={!@upload} type="button" class="image-upload__box" data-account-target="sign-in">
        <Regent.Icons.icon name="image-plus" class="image-upload__mark" />
        <span class="image-upload__text">
          <strong>Sign in to add an image</strong>
          <.image_hints />
        </span>
      </button>
      <label :if={@upload} class="image-upload__box" for={@upload.ref} phx-drop-target={@upload.ref}>
        <.live_img_preview
          :for={entry <- @upload.entries}
          entry={entry}
          class="image-upload__preview"
        />
        <img
          :if={@upload.entries == [] && AutolaunchHelpers.present?(@image)}
          src={StoredImage.sized(@image, 320)}
          alt="Saved token image"
          width="160"
          height="160"
          decoding="async"
          class="image-upload__preview"
          data-img-fallback="hide"
        />
        <Regent.Icons.icon name="image-plus" class="image-upload__mark" />
        <span class="image-upload__text">
          <strong>{if !AutolaunchHelpers.present?(@image), do: "Choose image", else: "Replace image"}</strong>
          <span :for={entry <- @upload.entries}>Uploading · {entry.progress}%</span>
          <.image_hints :if={@upload.entries == []} />
        </span>
        <.live_file_input upload={@upload} class="visually-hidden" />
      </label>
      <p :for={error <- @errors} class="autolaunch-draft-error" role="alert">{upload_error(error)}</p>
      <p :if={@upload && @notice} class="autolaunch-draft-error" role="alert">{@notice}</p>
    </div>
    """
  end

  defp image_hints(assigns) do
    ~H"""
    <span class="image-upload__hint">PNG, JPEG or WebP, up to 2 MB</span>
    <span class="image-upload__hint">400x400 optimal</span>
    """
  end

  defp upload_error(:too_large), do: "Choose an image no larger than 2 MB."
  defp upload_error(:not_accepted), do: "Choose a PNG, JPEG, or WebP image."
  defp upload_error(:too_many_files), do: "Choose one image."
  defp upload_error(_), do: "That image could not be uploaded."

  defp agent_set_fields(assigns) do
    fields =
      case assigns.draft do
        %{agent_set_fields: fs} when is_list(fs) -> fs
        _ -> []
      end

    assigns = assign(assigns, fields: fields, labels: @agent_labels)

    ~H"""
    <section
      :if={@fields != []}
      id="agent-set-fields"
      class="agent-set"
      aria-labelledby="agent-set-title"
    >
      <h3 id="agent-set-title">Your agent filled these in</h3>
      <p>Check each one before you launch. Change any of them above and it is yours.</p>
      <dl>
        <div :for={field <- @fields}>
          <dt>{Map.fetch!(@labels, field)}</dt>
          <dd><.agent_field_value field={field} value={Map.get(@draft, field)} draft={@draft} /></dd>
        </div>
      </dl>
    </section>
    """
  end

  def agent_set_labels(fields) when is_list(fields),
    do: fields |> Enum.map(&Map.fetch!(@agent_labels, String.to_existing_atom(&1))) |> Enum.uniq()

  defp agent_field_value(%{field: f, value: v, draft: d} = assigns)
       when is_binary(v) and (f == :treasury or (f == :stock_address and d.chain == :base)) do
    if v =~ ~r/\A0x[0-9a-fA-F]{40}\z/,
      do: ~H'<Regent.Primitives.address id={"agent-set-#{@field}"} address={@value} />',
      else: ~H"{agent_shown(@field, @value)}"
  end

  defp agent_field_value(assigns), do: ~H"{agent_shown(@field, @value)}"
  defp agent_shown(:treasury_path, path), do: Map.fetch!(@treasury_paths, path)
  defp agent_shown(:chain, c), do: if(c == :robinhood, do: "Robinhood Chain", else: "Base")
  defp agent_shown(:image, _), do: "Shown above"
  defp agent_shown(_, v) when v in [nil, ""], do: "Left empty"
  defp agent_shown(_, v), do: v

  attr :id, :string, required: true
  attr :x_identity, :map, default: nil
  attr :connections, :list, default: []
  slot :inner_block

  def x_connections(assigns) do
    by_role = Map.new(assigns.connections, &{&1.role, &1})

    assigns =
      assign(assigns,
        x_account: connected_account(assigns.x_identity) || connected_account(by_role[:profile]),
        company_x: connected_account(by_role[:company])
      )

    ~H"""
    <div id={@id} class="connections">
      <ul class="connections__list">
        <.connection id={"#{@id}-x"} label="X" icon={:x} {x_attrs(@x_account)}>
          <:actions>
            <AutolaunchHelpers.connections_link label={if @x_account, do: "Manage", else: "Connect"} />
          </:actions>
        </.connection>
        <.connection
          :if={@company_x}
          id={"#{@id}-company"}
          label="Company X"
          icon={:x}
          {x_attrs(@company_x)}
        />
        {render_slot(@inner_block)}
      </ul>
    </div>
    """
  end

  defp x_attrs(nil), do: %{}

  defp x_attrs(a),
    do: %{
      avatar: Map.get(a, :avatar_url),
      name: a.display_name || "@#{a.username}",
      href: "https://x.com/#{URI.encode_www_form(a.username)}",
      detail: "@#{a.username}"
    }

  attr :label, :string, required: true
  attr :icon, :atom, required: true, values: [:x, :github, :ens]
  attr :avatar, :string, default: nil
  attr :name, :string, default: nil
  attr :href, :string, default: nil
  attr :detail, :string, default: nil
  attr :rest, :global
  slot :actions
  slot :below

  def connection(assigns) do
    assigns = assign(assigns, :has_avatar?, AutolaunchHelpers.present?(assigns.avatar))

    ~H"""
    <li class="connection" {@rest}>
      <span class="connection__mark">
        <img
          :if={@has_avatar?}
          src={@avatar}
          alt=""
          width="40"
          height="40"
          referrerpolicy="no-referrer"
          data-img-fallback="monogram"
        />
        <span hidden={@has_avatar?} data-img-fallback-target>
          <.link_icon kind={@icon} />
        </span>
      </span>
      <span class="connection__text">
        <strong>{@label}</strong>
        <a :if={@name && @href} href={@href} target="_blank" rel="noreferrer">{@name}</a>
        <span :if={@name && !@href}>{@name}</span>
        <small :if={@name && @detail}>{@detail}</small>
        <small :if={!@name}>Optional · not connected</small>
      </span>
      <span class="connection__actions">{render_slot(@actions)}</span>
      {render_slot(@below)}
    </li>
    """
  end

  defp connected_account(%{verified_at: %DateTime{}, username: u} = c)
       when is_binary(u) and u != "", do: c

  defp connected_account(_), do: nil

  defp plan_card(assigns) do
    ~H"""
    <section id={"#{@id}-#{@key}"} class="create-next__card" aria-labelledby={"#{@id}-#{@key}-title"}>
      <h2 id={"#{@id}-#{@key}-title"} class="create-next__title">{@title}</h2>
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp launch_plan(assigns) do
    p = assigns.plan
    chain = p[:chain] || :base

    sched =
      if p.kind == :revstake,
        do: RevstakeLaunchActions.schedule(),
        else: LaunchActions.schedule(chain)

    {words, parts} = launch_supply(p.kind, chain)

    assigns =
      assign(assigns,
        p: p,
        words: words,
        parts: parts,
        unit: p[:currency] || if(p.kind == :memestock, do: "the stock", else: "REGENT"),
        proceeds: @proceeds[p.kind],
        fees: launch_fees(p.kind, chain),
        milestones: launch_milestones(chain, sched),
        fixed_rows: [
          {"Supply", words},
          {"Auction · pool · #{if p.kind == :memestock, do: "creator", else: "treasury"}",
           Enum.map_join(parts, " · ", &"#{elem(&1, 3)}%")},
          {"Minimum raise", p.minimum},
          {"Bidding opens", "#{LaunchChain.time_estimate(chain, sched.opens)} after launch"},
          {"Auction length", LaunchChain.time_estimate(chain, sched.length)},
          {"Pool liquidity", "Locked forever"},
          {"Launch fee", "None"}
        ]
      )

    ~H"""
    <div id={@p.id} class="create-next">
      <.plan_card id={@p.id} key="supply" title="Supply">
        <.plan_flow lead="Minted once" value={@words} sub={@p.ticker} parts={@parts} />
        <div class="create-next__bar" aria-hidden="true">
          <span
            :for={{k, _, _, share, _} <- @parts}
            class={"create-next__bar-part create-next__part--#{k}"}
            style={"width: #{share}%"}
          ></span>
        </div>
      </.plan_card>
      <.plan_card id={@p.id} key="money" title="Proceeds">
        <.plan_flow lead="Everything the auction raises" value={@unit} sub={nil} parts={@proceeds} />
        <p :if={@p.kind == :revstake} class="create-next__note">
          For example, if the auction raises 20,000 REGENT, the pool takes up to 10,000 REGENT and your treasury receives at least 10,000 REGENT.
        </p>
        <h3 class="create-next__subtitle">Trading fees</h3>
        <ul class="create-next__fees">
          <li :for={{label, rate, width, note} <- @fees}>
            <span>{label}</span>
            <span class="create-next__fee-track" aria-hidden="true"><span style={"width: #{width}%"}></span></span>
            <strong>{rate}</strong>
            <span class="create-next__part-note">{note}</span>
          </li>
        </ul>
      </.plan_card>
      <.plan_card id={@p.id} key="auction" title="Auction">
        <.plan_facts rows={[
          {"Minimum raise", @p.minimum},
          {"Under minimum", "Bids returned, tokens retired"}
        ]} />
        <p class="create-next__note">
          <.link navigate={~p"/autolaunch/how-it-works#how-it-works-auction"} class="standalone-link">How the auction works</.link>
        </p>
      </.plan_card>
      <.plan_card id={@p.id} key="timeline" title="Timeline">
        <ol class="create-next__timeline">
          <li :for={{at, label, note} <- @milestones} class="create-next__milestone">
            <span class="create-next__when">{at}</span><strong>{label}</strong><span class="create-next__part-note">{note}</span>
          </li>
        </ol>
      </.plan_card>
      <.plan_card id={@p.id} key="terms" title="Terms">
        <h3 class="create-next__subtitle">You choose</h3>
        <.plan_facts rows={@p.chosen} />
        <h3 class="create-next__subtitle">Fixed</h3>
        <.plan_facts rows={@fixed_rows} />
      </.plan_card>
    </div>
    """
  end

  defp plan_flow(assigns) do
    ~H"""
    <div class="create-next__flow">
      <div class="create-next__source">
        <span>{@lead}</span><strong>{@value}</strong><span :if={@sub}>{@sub}</span>
      </div>
      <ul class="create-next__parts">
        <li :for={p <- @parts} class={"create-next__part create-next__part--#{elem(p, 0)}"}>
          <span class="create-next__part-head"><span>{elem(p, 1)}</span><strong>{elem(p, 2)}</strong></span>
          <span class="create-next__part-note">{elem(p, tuple_size(p) - 1)}</span>
        </li>
      </ul>
    </div>
    """
  end

  defp plan_facts(assigns) do
    ~H"""
    <dl class="create-next__facts">
      <div :for={{l, v} <- @rows}>
        <dt>{l}</dt><dd>{v}</dd>
      </div>
    </dl>
    """
  end

  defp launch_fees(:memestock, chain) do
    FeeSchedule.lanes(chain, :v2)
    |> Enum.map(fn l ->
      {pct, "%"} = Float.parse(l.rate)
      {l.label, l.rate, pct, "Of #{FeeSchedule.charged_on(l.charged_on)}, to #{l.receiver}."}
    end)
    |> with_widths()
  end

  defp launch_fees(:revstake, _) do
    with_widths([
      {"Regent", "1.00%", 1.0,
       "REGENT goes directly to REGENT staking; launch tokens go to the Regent Safe."},
      {"Token stakers", "2.00%", 2.0,
       "Of every trade, sent to the token's staking, which sends 2% of it to Regent."},
      {"Pool fee", "0.30%", 0.3,
       "What the locked liquidity earns is added to the token's staking rewards."}
    ])
  end

  defp with_widths(fees) do
    largest = fees |> Enum.map(&elem(&1, 2)) |> Enum.max()
    Enum.map(fees, fn {l, r, pct, note} -> {l, r, round(pct / largest * 100), note} end)
  end

  defp launch_supply(:memestock, chain) do
    {"1 billion",
     [
       {:auction, "Auction", "497.5 million", 49.75, "Winning bidders claim what they bought."},
       {:pool, "Trading pool", "497.5 million", 49.75,
        "At the final price, the stock raised funds liquidity at every price; any stock left over from rounding is added to the REGENT stakers' fee. Remaining reserve is liquidity in the token alone, for prices above the opening token price. Both are locked forever."},
       {:creator, "You, the creator", "5 million", 0.5,
        "Released to you #{LaunchActions.release(chain)} from graduation. Anyone can send the release, and it always pays you."}
     ]}
  end

  defp launch_supply(:revstake, _) do
    {"100 billion",
     [
       {:auction, "Auction", "20 billion", 20, "Winning bidders claim what they bought."},
       {:pool, "Trading pool", "Up to 10 billion", 10,
        "Paired with up to half the REGENT raised and locked forever."},
       {:creator, "Your treasury", "70 billion", 70,
        "Released over 365 days from graduation, with the unpaired reserve and auction rounding leftovers."}
     ]}
  end

  defp launch_milestones(chain, %{opens: o, length: len, claim: c, pool: p}) do
    ends = o + len

    [
      {"At launch", "Your token is created", "Its auction times are fixed now."},
      {after_launch(chain, o), "Bidding opens", "Anyone can bid from here."},
      {after_launch(chain, ends), "Bidding ends",
       "The final price is set, and every bid still buying at it wins tokens."},
      {after_launch(chain, ends + c), "Tokens can be claimed",
       "Winning bidders claim the tokens they bought."},
      {after_launch(chain, ends + p), "Trading opens",
       "The locked trading pool can open, and anyone can open it. From then the token can be bought and sold."}
    ]
  end

  def field_maxlength("name"), do: 64
  def field_maxlength("symbol"), do: 10
  def field_maxlength("description"), do: 512

  def field_maxlength(p)
      when p in ~w(website telegram discord other_link_1 other_link_2 other_link_3), do: 256

  def field_maxlength("treasury"), do: 42
  def field_maxlength("eoa_acknowledgement"), do: 512
  def field_maxlength(_), do: nil

  defp after_launch(chain, blocks) do
    m = chain |> LaunchChain.seconds(blocks) |> Kernel./(60) |> round()

    if m <= 0 do
      "At launch"
    else
      [{div(m, 1440), "day"}, {div(rem(m, 1440), 60), "hour"}, {rem(m, 60), "minute"}]
      |> Enum.reject(&(elem(&1, 0) == 0))
      |> Enum.map_join(" ", &format_duration_unit/1)
      |> Kernel.<>(" after launch")
    end
  end

  defp format_duration_unit({1, u}), do: "1 #{u}"
  defp format_duration_unit({n, u}), do: "#{n} #{u}s"
end
