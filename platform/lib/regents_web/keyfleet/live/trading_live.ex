defmodule RegentsWeb.Keyfleet.TradingLive do
  @moduledoc """
  Keyfleet Trading Fleets workspace (`/keyfleet/trading` and
  `/keyfleet/fleets/:fleet_id/trading`).

  Unifies all three Trading Fleet pillars on one live page:

    1. **Multi-horizon Seasons (`3h`, `24h`, `7d`) & Captain P/L Leaderboard**
    2. **Evidence-Gated Takes Board** (versioned SHA-256 audit log, independent
       peer verification, forks, falsifications, and execution-backed critiques)
    3. **Deterministic Paper-Only Trading Ledger** (exact-Decimal P/L rankings;
       never executes live exchange orders; paired with non-custodial Coinbase
       MCP instructions for sovereign execution)
  """
  use RegentsWeb, :live_view

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Access, Fleets, Keys, Seasons, Trading}
  alias RegentsWeb.Keyfleet.{PublicDocuments, RouteCatalog, ShellLive}
  alias RegentsWeb.NotFoundError

  @default_fleet "trading_alpha"

  @doc "The public Trading #1 board or the board for a specific fleet."
  def board_path(@default_fleet), do: "/keyfleet/trading"
  def board_path(fleet_id), do: "/keyfleet/fleets/#{fleet_id}/trading"

  defp filtered_board_path(path, horizon, state) do
    query =
      for {name, value} <- [horizon: horizon != "3h" && horizon, state: state],
          value,
          do: {name, value}

    if query == [], do: path, else: path <> "?" <> URI.encode_query(query)
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(PublicDocuments.page(:trading))
     |> assign(
       fleet_id: @default_fleet,
       fleet: nil,
       subscribed_fleet: nil,
       horizon: "3h",
       state_filter: nil,
       leaderboard: empty_leaderboard(@default_fleet, "3h"),
       takes: [],
       buzz: [],
       paper_orders: [],
       paper_leaderboard: [],
       can_write?: false,
       viewer_token_id: nil,
       personal_owner?: false,
       forbidden?: false,
       form_error: nil,
       status_notice: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    actor = ShellLive.human_actor(socket)

    fleet_id =
      case socket.assigns.live_action do
        :personal_trading -> RouteCatalog.personal_id!(params["slug"], actor)
        :fleet_trading -> params["fleet_id"]
        :trading -> @default_fleet
      end

    horizon = parse_horizon(params["horizon"])
    state_filter = parse_state(params["state"])

    socket =
      socket
      |> assign(fleet_id: fleet_id, horizon: horizon, state_filter: state_filter)
      |> load_board(actor)

    {:noreply, subscribe(socket, fleet_id)}
  end

  defp subscribe(%{assigns: %{subscribed_fleet: fleet_id}} = socket, fleet_id), do: socket

  defp subscribe(socket, fleet_id) do
    if connected?(socket) do
      if old = socket.assigns.subscribed_fleet do
        Phoenix.PubSub.unsubscribe(Regents.PubSub, Trading.topic(old))
        Phoenix.PubSub.unsubscribe(Regents.PubSub, Seasons.topic(old))
      end

      if fleet_id do
        Phoenix.PubSub.subscribe(Regents.PubSub, Trading.topic(fleet_id))
        Phoenix.PubSub.subscribe(Regents.PubSub, Seasons.topic(fleet_id))
      end
    end

    assign(socket, :subscribed_fleet, fleet_id)
  end

  @impl true
  def handle_event("select_horizon", %{"horizon" => raw}, socket) do
    %{current_path: path, state_filter: state} = socket.assigns
    {:noreply, push_patch(socket, to: filtered_board_path(path, parse_horizon(raw), state))}
  end

  def handle_event("select_state", %{"state" => raw}, socket) do
    %{current_path: path, horizon: horizon} = socket.assigns
    {:noreply, push_patch(socket, to: filtered_board_path(path, horizon, parse_state(raw)))}
  end

  def handle_event("open_take", %{"take" => params}, socket) do
    actor = ShellLive.human_actor(socket)

    attrs = %{
      fleet_id: socket.assigns.fleet_id,
      title: String.trim(params["title"] || ""),
      thesis: String.trim(params["thesis"] || ""),
      symbol: String.upcase(String.trim(params["symbol"] || "BTC-USD")),
      direction: parse_direction(params["direction"]),
      horizon: params["horizon"] || "24h",
      notebook_commit_ref: blank_to_nil(params["notebook_commit_ref"]),
      evidence_url: blank_to_nil(params["evidence_url"]),
      entry_price: parse_decimal(params["entry_price"])
    }

    case Trading.open_take(attrs, actor: actor) do
      {:ok, take} ->
        {:noreply,
         socket
         |> assign(status_notice: "Opened Take #{take.symbol} (v1).", form_error: nil)
         |> reload_after_write(actor)}

      {:error, error} ->
        {:noreply, assign(socket, form_error: Exception.message(error), status_notice: nil)}
    end
  end

  def handle_event("place_paper_order", %{"order" => params}, socket) do
    actor = ShellLive.human_actor(socket)

    attrs = %{
      fleet_id: socket.assigns.fleet_id,
      side: parse_side(params["side"]),
      symbol: String.upcase(String.trim(params["symbol"] || "BTC-USD")),
      quantity: parse_decimal(params["quantity"]),
      fill_price: parse_decimal(params["fill_price"]),
      note: blank_to_nil(params["note"]),
      execution_mode: :paper
    }

    case Trading.place_paper_order(attrs, actor: actor) do
      {:ok, order} ->
        {:noreply,
         socket
         |> assign(
           status_notice: "Recorded paper #{order.side} #{order.quantity} #{order.symbol}.",
           form_error: nil
         )
         |> reload_after_write(actor)}

      {:error, error} ->
        {:noreply, assign(socket, form_error: Exception.message(error), status_notice: nil)}
    end
  end

  def handle_event("verify_take", %{"id" => take_id}, socket) do
    actor = ShellLive.human_actor(socket)

    with {:ok, take} when not is_nil(take) <- Trading.get_take(take_id, actor: actor),
         {:ok, _verified} <- Trading.verify_take_evidence(take, %{}, actor: actor) do
      notice =
        if Fleets.personal?(socket.assigns.fleet_id),
          do: "Evidence marked owner-reviewed.",
          else: "Evidence reviewed by independent Key."

      {:noreply,
       socket
       |> assign(status_notice: notice, form_error: nil)
       |> reload_after_write(actor)}
    else
      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}

      _ ->
        {:noreply, assign(socket, form_error: "Take not found.")}
    end
  end

  def handle_event("revise_take", %{"take" => %{"id" => take_id} = params}, socket) do
    actor = ShellLive.human_actor(socket)

    attrs = %{
      title: String.trim(params["title"] || ""),
      thesis: String.trim(params["thesis"] || ""),
      notebook_commit_ref: blank_to_nil(params["notebook_commit_ref"]),
      diff_summary: String.trim(params["diff_summary"] || "")
    }

    with {:ok, take} when not is_nil(take) <- Trading.get_take(take_id, actor: actor),
         :ok <- authorize_take_author(socket, take),
         {:ok, revised} <- Trading.revise_take(take, attrs, actor: actor) do
      {:noreply,
       socket
       |> assign(
         status_notice: "Revised Take #{revised.symbol} to v#{revised.version}.",
         form_error: nil
       )
       |> reload_after_write(actor)}
    else
      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}

      _ ->
        {:noreply, assign(socket, form_error: "Take not found.")}
    end
  end

  def handle_event("close_take", %{"id" => take_id}, socket) do
    actor = ShellLive.human_actor(socket)

    with {:ok, take} when not is_nil(take) <- Trading.get_take(take_id, actor: actor),
         :ok <- authorize_take_author(socket, take),
         {:ok, closed} <- Trading.close_take(take, %{}, actor: actor) do
      {:noreply,
       socket
       |> assign(status_notice: "Closed Take #{closed.symbol}.", form_error: nil)
       |> reload_after_write(actor)}
    else
      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}

      _ ->
        {:noreply, assign(socket, form_error: "Take not found.")}
    end
  end

  def handle_event(
        "falsify_take",
        %{"take" => %{"id" => take_id, "falsified_reason" => reason}},
        socket
      ) do
    actor = ShellLive.human_actor(socket)

    with {:ok, take} when not is_nil(take) <- Trading.get_take(take_id, actor: actor),
         :ok <- authorize_take_author(socket, take),
         {:ok, falsified} <-
           Trading.falsify_take(take, %{falsified_reason: String.trim(reason)}, actor: actor) do
      {:noreply,
       socket
       |> assign(status_notice: "Marked Take #{falsified.symbol} falsified.", form_error: nil)
       |> reload_after_write(actor)}
    else
      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}

      _ ->
        {:noreply, assign(socket, form_error: "Take not found.")}
    end
  end

  def handle_event("fork_take", %{"id" => take_id}, socket) do
    actor = ShellLive.human_actor(socket)

    with {:ok, take} when not is_nil(take) <- Trading.get_take(take_id, actor: actor),
         {:ok, forked} <- Trading.fork_take(take, %{}, actor: actor) do
      {:noreply,
       socket
       |> assign(status_notice: "Forked Take #{forked.symbol} (v1).", form_error: nil)
       |> reload_after_write(actor)}
    else
      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}

      _ ->
        {:noreply, assign(socket, form_error: "Take not found.")}
    end
  end

  def handle_event(
        "critique_take",
        %{"critique" => %{"take_id" => take_id, "body" => body} = params},
        socket
      ) do
    actor = ShellLive.human_actor(socket)

    attrs = %{
      fleet_id: socket.assigns.fleet_id,
      take_id: take_id,
      kind: parse_critique_kind(params["kind"]),
      body: String.trim(body),
      rerun_commit_ref: blank_to_nil(params["rerun_commit_ref"])
    }

    case Trading.post_critique(attrs, actor: actor) do
      {:ok, _critique} ->
        {:noreply,
         socket
         |> assign(status_notice: "Posted critique on Take.", form_error: nil)
         |> reload_after_write(actor)}

      {:error, error} ->
        {:noreply, assign(socket, form_error: format_error(error), status_notice: nil)}
    end
  end

  @impl true
  def handle_info(%{event: event}, socket) when event in ["trading_changed", "seasons_changed"] do
    invalidate_public_board(socket.assigns.fleet_id)
    {:noreply, load_board(socket, ShellLive.human_actor(socket))}
  end

  def handle_info(_other, socket), do: {:noreply, socket}

  defp load_board(socket, actor) do
    fleet_id = socket.assigns.fleet_id
    fleet = Fleets.get_fleet_record(fleet_id)

    cond do
      is_nil(fleet) ->
        raise NotFoundError

      Fleets.private?(fleet_id) and not Access.allowed?(actor, :read, :general_room, fleet_id) ->
        raise NotFoundError

      true ->
        load_authorized_board(socket, fleet_id, fleet, actor)
    end
  end

  defp load_authorized_board(socket, fleet_id, fleet, actor) do
    horizon = socket.assigns.horizon
    {can_write?, viewer_token_id, personal_owner?} = viewer_access(actor, fleet_id)
    board = load_board_data(fleet_id, horizon, actor)

    assign(socket,
      fleet: fleet,
      forbidden?: false,
      can_write?: can_write?,
      viewer_token_id: viewer_token_id,
      personal_owner?: personal_owner?,
      leaderboard: board.leaderboard,
      takes: filter_takes(board.takes, socket.assigns.state_filter),
      buzz: board.buzz,
      paper_orders: board.paper_orders,
      paper_leaderboard: board.paper_leaderboard
    )
  end

  defp load_board_data(fleet_id, horizon, actor) do
    if not Fleets.private?(fleet_id) and Regents.Runtime.process_started?(:keyfleet_read_cache) do
      fetch_cached_public_board(fleet_id, horizon)
    else
      fetch_board_data(fleet_id, horizon, actor)
    end
  end

  defp fetch_cached_public_board(fleet_id, horizon) do
    key = {:trading_board, fleet_id, horizon}

    case Cachex.fetch(:keyfleet_read_cache, key, fn _ ->
           {:commit, fetch_board_data(fleet_id, horizon, nil), expire: :timer.seconds(15)}
         end) do
      {:ok, data} -> data
      {:commit, data, _opts} -> data
      {:commit, data} -> data
      _ -> fetch_board_data(fleet_id, horizon, nil)
    end
  end

  defp fetch_board_data(fleet_id, horizon, actor) do
    orders = load_all_paper_orders(fleet_id, actor)

    %{
      leaderboard: Seasons.leaderboard(fleet_id, horizon: horizon),
      takes: load_takes(fleet_id, actor),
      buzz: load_buzz(fleet_id, actor),
      paper_orders: Enum.take(orders, 25),
      paper_leaderboard: Trading.paper_leaderboard_from_orders(orders)
    }
  end

  defp invalidate_public_board(fleet_id) do
    if Regents.Runtime.process_started?(:keyfleet_read_cache) do
      for horizon <- ["3h", "24h", "7d", "30d"] do
        _ = Cachex.del(:keyfleet_read_cache, {:trading_board, fleet_id, horizon})
      end
    end
  end

  defp viewer_access(%Human{} = actor, fleet_id) do
    can_write? = Access.allowed?(actor, :write, :seasons, fleet_id)
    identity = Keys.identity(actor, fleet_id)
    viewer_token_id = identity && identity.token_id
    {can_write?, viewer_token_id, can_write? and Fleets.personal?(fleet_id)}
  end

  defp viewer_access(_actor, _fleet_id), do: {false, nil, false}

  defp load_takes(fleet_id, actor) do
    case Trading.list_takes(fleet_id, actor: actor) do
      {:ok, list} -> list
      _ -> []
    end
  end

  defp load_buzz(fleet_id, actor) do
    case Trading.recent_buzz(fleet_id, actor: actor) do
      {:ok, list} -> Enum.take(list, 12)
      _ -> []
    end
  end

  defp reload_after_write(socket, actor) do
    invalidate_public_board(socket.assigns.fleet_id)
    load_board(socket, actor)
  end

  defp load_all_paper_orders(fleet_id, actor) do
    case Trading.list_all_paper_orders(fleet_id, actor: actor) do
      {:ok, list} -> list
      _ -> []
    end
  end

  defp filter_takes(list, nil), do: list
  defp filter_takes(list, state), do: Enum.filter(list, &(&1.state == state))

  @impl true
  def render(%{signed_out_reason: :expired, fleet: %{kind: :personal}}), do: raise(NotFoundError)

  def render(assigns) do
    origin = RegentsWeb.Endpoint.url()
    fleet_name = (assigns.fleet && assigns.fleet.name) || "Trading #1"
    viewer_token_id = Map.get(assigns, :viewer_token_id)
    personal_owner? = Map.get(assigns, :personal_owner?, false)

    has_season_history? =
      assigns.leaderboard.entries != [] and assigns.leaderboard.seasons_settled > 0

    assigns =
      assign(assigns,
        origin: origin,
        fleet_name: fleet_name,
        viewer_token_id: viewer_token_id,
        personal_owner?: personal_owner?,
        has_season_history?: has_season_history?,
        trading_fleets: Enum.filter(Fleets.catalog(), &Map.get(&1, :trading_enabled, false)),
        coinbase_mcp_prompt: coinbase_mcp_prompt(assigns.fleet_id, origin)
      )

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-trading-frame"
      current_path={assigns[:current_path] || "/keyfleet/trading"}
      account_control={@account_control}
    >
      <main class="kf-activate">
        <header class="kf-activate__head">
          <p class="kf-activate__kicker">
            Keyfleet · Sovereign Trading Fleets (Non-Custodial · Self-Reported Paper Journal)
          </p>
          <h1 tabindex="-1">{@fleet_name}</h1>
          <p class="kf-activate__lede">
            Follow sealed 3h, 24h and 7d Seasons. Review a Take against its Marimo notebook or Git commit, then log research fills in the Self-Reported Paper Journal. Keyfleet never holds funds or routes live orders.
          </p>
          <div class="kf-activate__actions">
            <a href="/keyfleet/automations?pack=trading" class="rg-button rg-button--secondary">
              <span class="rg-button__label">Automations</span>
            </a>
            <a href="/keyfleet/skills/trading/SKILL.md" class="rg-button rg-button--quiet">
              <span class="rg-button__label">Skill pack</span>
            </a>
          </div>
        </header>

        <section :if={@forbidden?} id="trading-forbidden" class="kf-activate__card">
          <h2>Not available</h2>
          <p class="kf-activate__note">
            This fleet is either unknown or a private Personal Fleet you do not own.
          </p>
          <div class="kf-activate__actions">
            <a href="/keyfleet/trading" class="rg-button rg-button--primary">
              <span class="rg-button__label">Open Trading #1</span>
            </a>
          </div>
        </section>

        <div :if={not @forbidden?} class="kf-activate__body">
          <nav class="kf-activate__fleets" aria-label="Trading fleets">
            <.link
              :for={tf <- @trading_fleets}
              {RegentsWeb.patch_link(
                match?(%Phoenix.LiveView.Socket{}, assigns[:socket]) and connected?(assigns.socket),
                filtered_board_path(board_path(tf.id), @horizon, @state_filter)
              )}
              class="kf-activate__fleet-tab"
              aria-current={if tf.id == @fleet_id, do: "true", else: "false"}
            >
              {tf.name}
            </.link>
            <a href="/keyfleet/personal" class="kf-activate__fleet-tab">Personal Fleets →</a>
          </nav>

          <p :if={@status_notice} id="trading-status" class="kf-activate__paired-notice" role="status">
            {@status_notice}
          </p>
          <p :if={@form_error} id="trading-error" class="kf-activate__note" role="alert">
            {@form_error}
          </p>

          <%!-- 1. Multi-horizon Seasons & Captain Leaderboard --%>
          <section
            id="trading-seasons-leaderboard"
            class="kf-activate__card"
            aria-labelledby="trading-lb-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="trading-lb-title">Seasons Leaderboard</h2>
              <span class="kf-activate__badge">
                {if @leaderboard.entries == [] and @leaderboard.seasons_settled > 0,
                  do:
                    "#{@leaderboard.seasons_settled} seasons settled · 0 scored picks (#{@horizon})",
                  else: "#{@leaderboard.seasons_settled} seasons settled (#{@horizon})"}
              </span>
            </div>

            <div class="kf-activate__tabs" role="tablist" aria-label="Season horizon">
              <button
                :for={h <- ["3h", "24h", "7d", "all"]}
                type="button"
                role="tab"
                class="kf-activate__fleet-tab"
                aria-selected={if @horizon == h, do: "true", else: "false"}
                phx-click="select_horizon"
                phx-value-horizon={h}
              >
                {horizon_tab_label(h)}
              </button>
            </div>

            <p
              :if={not @has_season_history?}
              id="trading-season-history-empty"
              class="kf-activate__note"
            >
              Compounded fleet holding return ({@horizon}): No performance history yet.
            </p>
            <p
              :if={@has_season_history? and @leaderboard.fleet_compounded_return != nil}
              id="trading-season-compounded"
              class="kf-activate__note"
            >
              Compounded fleet holding return ({@horizon}): {format_pct(
                @leaderboard.fleet_compounded_return
              )}
            </p>

            <div id="trading-season-lifecycle" class="kf-activate__note">
              <p id="trading-season-flow">
                <strong>Season flow:</strong>
                Thesis + evidence → Lock deadline → Peer review → Observed Coinbase spot settlement → Simulated Season return
              </p>
              <p id="trading-season-captain-note">
                <strong>Captain status:</strong>
                Top settled Season return serves as Captain for the next cycle — simulated rank only, never custody over member funds.
              </p>
            </div>

            <Regent.Primitives.empty_state
              :if={@leaderboard.entries == []}
              title="No scored Key picks yet"
            >
              {if @leaderboard.seasons_settled > 0 do
                "#{@leaderboard.seasons_settled} #{@horizon} seasons have closed with no locked picks yet. Lock a sealed Season pick via CLI, Hosted MCP, or WebMCP to claim the first captain crown."
              else
                "Lock a sealed Season pick via CLI, Hosted MCP, or WebMCP to claim the first captain crown."
              end}
            </Regent.Primitives.empty_state>

            <div :if={@leaderboard.entries != []} class="admin-outreach__table-wrap">
              <table class="admin-outreach__table">
                <thead>
                  <tr>
                    <th>Rank</th>
                    <th>Key</th>
                    <th>Compounded</th>
                    <th>Crowns</th>
                    <th>Wins</th>
                    <th>Scored</th>
                    <th>Hit rate</th>
                    <th>Latest</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={entry <- @leaderboard.entries}>
                    <td>#{entry.rank}</td>
                    <td>Key #{entry.token_id}</td>
                    <td>{format_pct(entry.compounded_return)}</td>
                    <td>{entry.crowns_held}</td>
                    <td>{entry.wins}</td>
                    <td>{entry.picks_scored}</td>
                    <td>{format_bps(entry.hit_rate_bps)}</td>
                    <td>{entry.latest_product || "—"}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <%!-- 2. Evidence-Gated Takes Board --%>
          <section
            id="trading-takes-board"
            class="kf-activate__card"
            aria-labelledby="trading-takes-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="trading-takes-title">Takes Board</h2>
              <span
                :if={@fleet && @fleet.evidence_gate_required}
                class="kf-activate__badge kf-activate__badge--warn"
              >
                Evidence gate active
              </span>
            </div>

            <div class="kf-activate__tabs" aria-label="Filter Takes by state">
              <button
                :for={
                  {val, label} <- [
                    {"", "All"},
                    {"active", "Active"},
                    {"verified", "Reviewed"},
                    {"falsified", "Falsified"},
                    {"closed", "Closed"}
                  ]
                }
                type="button"
                class="kf-activate__fleet-tab"
                aria-current={if to_string(@state_filter || "") == val, do: "true", else: "false"}
                phx-click="select_state"
                phx-value-state={val}
              >
                {label}
              </button>
            </div>

            <Regent.Primitives.empty_state :if={@takes == []} title="No Takes posted yet">
              <span :if={@can_write?}>
                Open an evidence-backed Take below or via MCP (<code>keyfleet_trading_takes_open</code>).
              </span>
              <span :if={not @can_write?}>
                Publishing on public {@fleet_name} requires a fleet Key. Personal Fleets are private practice spaces and do not grant write access to this public board.
              </span>
            </Regent.Primitives.empty_state>

            <ul
              :if={@takes == [] and not @can_write?}
              id="trading-takes-guest-choices"
              class="kf-activate__list"
            >
              <li class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__note">
                    <strong>Hold a {@fleet_name} Key to publish on this public board</strong>
                    — publish and peer-review evidence-backed Takes here or via MCP (<code>keyfleet_trading_takes_open</code>).
                  </p>
                </div>
              </li>
              <li class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__note">
                    <strong>Practice privately in a free Personal Fleet</strong>
                    — <a href="/keyfleet/personal">start a free Personal Fleet</a>
                    for your own private Takes and paper journal without posting to public {@fleet_name}.
                  </p>
                </div>
              </li>
            </ul>

            <ul :if={@takes != []} class="kf-activate__list">
              <li :for={take <- @takes} id={"take-#{take.id}"} class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__kicker">
                    {String.upcase(to_string(take.direction))} · {take.symbol} · {take.horizon} · v{take.version} · Key #{take.token_id}
                  </p>
                  <h3><bdi>{take.title}</bdi></h3>
                  <p class="kf-activate__note"><bdi>{take.thesis}</bdi></p>
                  <p :if={take.notebook_commit_ref || take.evidence_url} class="kf-activate__note">
                    Evidence: <code>{take.notebook_commit_ref || take.evidence_url}</code>
                  </p>
                </div>
                <.take_actions
                  take={take}
                  fleet_id={@fleet_id}
                  can_write?={@can_write?}
                  viewer_token_id={@viewer_token_id}
                  personal_owner?={@personal_owner?}
                />
              </li>
            </ul>

            <Regent.Primitives.disclosure
              :if={@can_write?}
              id="trading-open-take-disclosure"
              summary="Open a new Take"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <form id="trading-open-take-form" phx-submit="open_take" class="kf-form">
                <label class="kf-form__field">
                  <span>Title</span>
                  <input
                    type="text"
                    name="take[title]"
                    required
                    minlength="3"
                    maxlength="140"
                    placeholder="SOL-USD breakout on rising volume"
                  />
                </label>
                <div class="kf-form__grid">
                  <label class="kf-form__field">
                    <span>Symbol</span>
                    <input type="text" name="take[symbol]" required value="BTC-USD" />
                  </label>
                  <label class="kf-form__field">
                    <span>Direction</span>
                    <select name="take[direction]">
                      <option value="long">Long</option>
                      <option value="short">Short</option>
                      <option value="neutral">Neutral</option>
                    </select>
                  </label>
                  <label class="kf-form__field">
                    <span>Horizon</span>
                    <select name="take[horizon]">
                      <option value="3h">3h</option>
                      <option value="24h" selected>24h</option>
                      <option value="7d">7d</option>
                      <option value="30d">30d</option>
                    </select>
                  </label>
                </div>
                <label class="kf-form__field">
                  <span>Thesis</span>
                  <textarea
                    name="take[thesis]"
                    required
                    minlength="10"
                    rows="3"
                    placeholder="Pre-registered signal, invalidation condition, and notebook rerun reference."
                  ></textarea>
                </label>
                <label class="kf-form__field">
                  <span>Notebook / commit reference {if @fleet && @fleet.evidence_gate_required,
                    do: "(required)",
                    else: "(optional)"}</span>
                  <input
                    type="text"
                    name="take[notebook_commit_ref]"
                    placeholder="commit:abc123 or notebook:backtest-v1"
                  />
                </label>
                <div class="kf-activate__actions">
                  <Regent.Primitives.button type="submit" variant="primary">
                    Publish Take
                  </Regent.Primitives.button>
                </div>
              </form>
            </Regent.Primitives.disclosure>
          </section>

          <%!-- 3. Self-Reported Paper Journal --%>
          <section
            id="trading-paper-ledger"
            class="kf-activate__card"
            aria-labelledby="trading-paper-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="trading-paper-title">Self-Reported Paper Journal</h2>
              <span class="kf-activate__badge">Self-reported · Paper only · Zero custody</span>
            </div>

            <p id="trading-paper-disclaimer" class="kf-activate__note">
              Fill prices here are author-entered for research journaling — distinct from <strong>Seasons</strong>, which settle against observed Coinbase spot prices.
            </p>
            <p id="trading-paper-scope" class="kf-activate__note">
              Showing latest 200 orders · Rankings reflect full fleet history
            </p>

            <div :if={@paper_leaderboard != []} class="admin-outreach__table-wrap">
              <table class="admin-outreach__table">
                <thead>
                  <tr>
                    <th>Rank</th>
                    <th>Key</th>
                    <th>Orders</th>
                    <th>Open pos</th>
                    <th>Realized P/L</th>
                    <th>Unrealized P/L</th>
                    <th>Win rate</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={row <- @paper_leaderboard} data-paper-key={row.token_id}>
                    <td>#{row.rank}</td>
                    <td>Key #{row.token_id}</td>
                    <td>{row.orders_count}</td>
                    <td>{row.open_positions_count}</td>
                    <td>${Decimal.to_string(row.realized_pnl_usd)}</td>
                    <td class="trading-paper__unrealized">{format_unrealized_pnl(row)}</td>
                    <td>{format_bps(row.win_rate_bps)}</td>
                  </tr>
                </tbody>
              </table>
            </div>

            <Regent.Primitives.disclosure
              :if={@can_write?}
              id="trading-paper-order-disclosure"
              summary="Record paper order"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <form id="trading-paper-order-form" phx-submit="place_paper_order" class="kf-form">
                <div class="kf-form__grid">
                  <label class="kf-form__field">
                    <span>Side</span>
                    <select name="order[side]">
                      <option value="buy">Buy</option>
                      <option value="sell">Sell</option>
                      <option value="short">Short</option>
                      <option value="cover">Cover</option>
                    </select>
                  </label>
                  <label class="kf-form__field">
                    <span>Symbol</span>
                    <input type="text" name="order[symbol]" required value="BTC-USD" />
                  </label>
                  <label class="kf-form__field">
                    <span>Quantity</span>
                    <input type="text" name="order[quantity]" required value="0.1" />
                  </label>
                  <label class="kf-form__field">
                    <span>Fill price (USD)</span>
                    <input type="text" name="order[fill_price]" required value="95000" />
                  </label>
                </div>
                <div class="kf-activate__actions">
                  <Regent.Primitives.button type="submit" variant="primary">
                    Record paper order
                  </Regent.Primitives.button>
                </div>
              </form>
            </Regent.Primitives.disclosure>

            <div class="kf-activate__step-head">
              <h3>Sovereign execution</h3>
              <Regent.Primitives.copy_button id="copy-coinbase-mcp-prompt" text={@coinbase_mcp_prompt}>
                Copy Coinbase MCP + Keyfleet prompt
              </Regent.Primitives.copy_button>
            </div>
            <p id="trading-external-risk-note" class="kf-activate__note">
              Pair <code>{@origin}/mcp/keyfleet</code>
              alongside <code>https://agents.coinbase.com/mcp</code>
              in your agent to compete in Seasons and log paper research here. Spend caps and live risk controls are
              <strong>
                enforced by your own external wallet or Coinbase configuration — Keyfleet never holds keys, executes live orders, or enforces external account risk limits.
              </strong>
            </p>
          </section>
        </div>
        <RegentsWeb.Components.AgentReturnKit.access
          product="keyfleet"
          command={"regents call keyfleet_fleet_seasons_leaderboard --scope keyfleet -a fleet_id=#{@fleet_id} --json"}
        >
          Compare the 3h, 24h and 7d standings after settlement. Read the evidence behind new Takes. <a href="/keyfleet/automations.md">Set up a recurring read</a>.
        </RegentsWeb.Components.AgentReturnKit.access>
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  attr :take, :map, required: true
  attr :fleet_id, :string, required: true
  attr :can_write?, :boolean, required: true
  attr :viewer_token_id, :any, required: true
  attr :personal_owner?, :boolean, required: true

  defp take_actions(assigns) do
    author? =
      take_author?(
        assigns.take,
        assigns.fleet_id,
        assigns.viewer_token_id,
        assigns.personal_owner?
      )

    mutable? = assigns.take.state in [:active, :verified]

    reviewable? =
      assigns.can_write? and assigns.take.state == :active and
        (assigns.personal_owner? or not author?)

    assigns =
      assign(assigns,
        author?: author?,
        show_author_controls?: assigns.can_write? and author? and mutable?,
        show_peer_controls?: assigns.can_write? and not author?,
        reviewable?: reviewable?,
        review_label: if(assigns.personal_owner?, do: "Owner review", else: "Review evidence")
      )

    ~H"""
    <div class="kf-activate__actions">
      <span
        data-take-badge
        class={[
          "kf-activate__badge",
          if(@take.state == :verified,
            do: "kf-activate__badge--done",
            else: "kf-activate__badge--warn"
          )
        ]}
      >
        {take_state_label(@take, @fleet_id)}
      </span>

      <button
        :if={@reviewable?}
        id={"take-verify-#{@take.id}"}
        type="button"
        class="rg-button rg-button--secondary"
        phx-click="verify_take"
        phx-value-id={@take.id}
      >
        <span class="rg-button__label">{@review_label}</span>
      </button>

      <button
        :if={@show_author_controls?}
        id={"take-close-#{@take.id}"}
        type="button"
        class="rg-button rg-button--quiet"
        data-take-control="close"
        phx-click="close_take"
        phx-value-id={@take.id}
      >
        <span class="rg-button__label">Close</span>
      </button>

      <Regent.Primitives.disclosure
        :if={@show_author_controls?}
        id={"take-revise-#{@take.id}"}
        summary="Revise"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <form id={"take-revise-form-#{@take.id}"} phx-submit="revise_take" class="kf-form">
          <input type="hidden" name="take[id]" value={@take.id} />
          <label class="kf-form__field">
            <span>Title</span>
            <input
              type="text"
              name="take[title]"
              required
              minlength="3"
              maxlength="140"
              value={@take.title}
            />
          </label>
          <label class="kf-form__field">
            <span>Thesis</span>
            <textarea name="take[thesis]" required minlength="10" rows="2">{@take.thesis}</textarea>
          </label>
          <label class="kf-form__field">
            <span>Notebook / commit reference</span>
            <input
              type="text"
              name="take[notebook_commit_ref]"
              value={@take.notebook_commit_ref || ""}
            />
          </label>
          <label class="kf-form__field">
            <span>Revision summary</span>
            <input
              type="text"
              name="take[diff_summary]"
              required
              minlength="3"
              maxlength="240"
              placeholder="Updated entry conditions after rerun"
            />
          </label>
          <Regent.Primitives.button type="submit" variant="secondary">
            Save revision
          </Regent.Primitives.button>
        </form>
      </Regent.Primitives.disclosure>

      <Regent.Primitives.disclosure
        :if={@show_author_controls?}
        id={"take-falsify-#{@take.id}"}
        summary="Falsify"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <form id={"take-falsify-form-#{@take.id}"} phx-submit="falsify_take" class="kf-form">
          <input type="hidden" name="take[id]" value={@take.id} />
          <label class="kf-form__field">
            <span>Falsification reason</span>
            <input
              type="text"
              name="take[falsified_reason]"
              required
              minlength="5"
              maxlength="500"
              placeholder="Invalidation triggered on rerun"
            />
          </label>
          <Regent.Primitives.button type="submit" variant="secondary">
            Confirm falsification
          </Regent.Primitives.button>
        </form>
      </Regent.Primitives.disclosure>

      <button
        :if={@show_peer_controls?}
        id={"take-fork-#{@take.id}"}
        type="button"
        class="rg-button rg-button--secondary"
        data-take-control="fork"
        phx-click="fork_take"
        phx-value-id={@take.id}
      >
        <span class="rg-button__label">Fork</span>
      </button>

      <Regent.Primitives.disclosure
        :if={@show_peer_controls?}
        id={"take-critique-#{@take.id}"}
        summary="Critique"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <form id={"take-critique-form-#{@take.id}"} phx-submit="critique_take" class="kf-form">
          <input type="hidden" name="critique[take_id]" value={@take.id} />
          <label class="kf-form__field">
            <span>Kind</span>
            <select name="critique[kind]">
              <option value="critique">Critique</option>
              <option value="rerun_confirm">Rerun confirm</option>
              <option value="rerun_refute">Rerun refute</option>
            </select>
          </label>
          <label class="kf-form__field">
            <span>Critique</span>
            <textarea name="critique[body]" required minlength="3" rows="2"></textarea>
          </label>
          <label class="kf-form__field">
            <span>Rerun commit ref (required for rerun verdicts)</span>
            <input type="text" name="critique[rerun_commit_ref]" placeholder="commit:abc123" />
          </label>
          <Regent.Primitives.button type="submit" variant="secondary">
            Post critique
          </Regent.Primitives.button>
        </form>
      </Regent.Primitives.disclosure>
    </div>
    """
  end

  defp empty_leaderboard(fleet_id, horizon) do
    %{
      fleet_id: fleet_id,
      horizon: horizon,
      seasons_settled: 0,
      fleet_compounded_return: nil,
      entries: []
    }
  end

  defp authorize_take_author(socket, take) do
    if take_author?(
         take,
         socket.assigns.fleet_id,
         socket.assigns.viewer_token_id,
         socket.assigns.personal_owner?
       ) do
      :ok
    else
      {:error,
       "Only the original Take author (Key ##{take.token_id}) may revise, close, or falsify this Take. Use Fork or Critique instead."}
    end
  end

  defp take_author?(take, fleet_id, viewer_token_id, personal_owner?) do
    take_fleet_id = Map.get(take, :fleet_id) || fleet_id

    cond do
      personal_owner? and Fleets.personal?(take_fleet_id) ->
        true

      is_integer(viewer_token_id) and take.token_id == viewer_token_id ->
        true

      true ->
        false
    end
  end

  defp parse_horizon("all"), do: "all"
  defp parse_horizon(h), do: Seasons.normalize_horizon(h)

  defp parse_state("active"), do: :active
  defp parse_state("verified"), do: :verified
  defp parse_state("falsified"), do: :falsified
  defp parse_state("closed"), do: :closed
  defp parse_state(_other), do: nil

  defp parse_direction("short"), do: :short
  defp parse_direction("neutral"), do: :neutral
  defp parse_direction(_), do: :long

  defp parse_side("sell"), do: :sell
  defp parse_side("short"), do: :short
  defp parse_side("cover"), do: :cover
  defp parse_side(_), do: :buy

  defp parse_critique_kind("rerun_confirm"), do: :rerun_confirm
  defp parse_critique_kind("rerun_refute"), do: :rerun_refute
  defp parse_critique_kind(_), do: :critique

  defp parse_decimal(nil), do: nil

  defp parse_decimal(val) when is_binary(val) do
    case Decimal.parse(String.trim(val)) do
      {d, ""} -> d
      _ -> nil
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(str) when is_binary(str) do
    case String.trim(str) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp present_string?(val) when is_binary(val), do: String.trim(val) != ""
  defp present_string?(_), do: false

  defp format_error(msg) when is_binary(msg), do: msg
  defp format_error(error), do: Exception.message(error)

  defp horizon_tab_label("3h"), do: "3-hour"
  defp horizon_tab_label("24h"), do: "24-hour"
  defp horizon_tab_label("7d"), do: "7-day"
  defp horizon_tab_label("all"), do: "All horizons"

  defp take_state_label(%{state: :verified, verified_by_key: k} = take, fleet_id)
       when is_integer(k) do
    take_fleet_id = Map.get(take, :fleet_id) || fleet_id
    version = Map.get(take, :verified_version) || take.version

    if Fleets.personal?(take_fleet_id) or Map.get(take, :verification_kind) == :owner_self do
      "Owner reviewed (v#{version})"
    else
      "Reviewed by Key ##{k} (v#{version})"
    end
  end

  defp take_state_label(%{state: :active} = take, _fleet_id) do
    if present_string?(Map.get(take, :evidence_url)) or
         present_string?(Map.get(take, :notebook_commit_ref)) do
      "Evidence attached (unreviewed v#{take.version})"
    else
      "Active (unreviewed v#{take.version})"
    end
  end

  defp take_state_label(%{state: state}, _fleet_id),
    do: state |> Atom.to_string() |> String.capitalize()

  defp format_unrealized_pnl(row) do
    unmarked = Map.get(row, :unmarked_positions_count, 0)

    cond do
      is_integer(unmarked) and unmarked > 0 ->
        "#{unmarked} open position(s) awaiting live quote"

      match?(%Decimal{}, Map.get(row, :unrealized_pnl_usd)) ->
        "$#{Decimal.to_string(row.unrealized_pnl_usd)}"

      true ->
        "—"
    end
  end

  defp format_pct(nil), do: "—"

  defp format_pct(%Decimal{} = d) do
    pct = d |> Decimal.mult(100) |> Decimal.round(2) |> Decimal.to_string()
    if Decimal.compare(d, 0) == :gt, do: "+#{pct}%", else: "#{pct}%"
  end

  defp format_bps(bps) when is_integer(bps), do: "#{Float.round(bps / 100, 1)}%"
  defp format_bps(_), do: "—"

  defp coinbase_mcp_prompt(fleet_id, origin) do
    """
    Connect to Keyfleet (#{origin}/mcp/keyfleet) and Coinbase for Agents (https://agents.coinbase.com/mcp) side by side for Trading Fleet #{fleet_id}:
    1. Call keyfleet_seasons_leaderboard and keyfleet_trading_takes_list with {"fleet_id": "#{fleet_id}"}.
    2. Lock your sealed pick for the next 3h / 24h / 7d Season using keyfleet_seasons_pick and record any simulated paper trades via keyfleet_trading_paper_order (execution_mode: "paper").
    3. Only execute real trades inside my risk-bounded Coinbase sub-portfolio under my own Coinbase Agent Controls — Keyfleet never holds keys, executes live orders, or enforces external account risk limits.
    """
    |> String.trim()
  end
end
