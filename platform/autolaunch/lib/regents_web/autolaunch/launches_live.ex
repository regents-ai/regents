defmodule RegentsWeb.Autolaunch.LaunchesLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.{AuctionStats, Prelaunch}
  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, HomeMarket, LiveListings, PublicDocuments}

  @auctions_all %{state: "all", sort: "newest", x: false, ens: false, github: false}
  @auctions_filter_keys ~w(chain state x ens github)
  @tokens_filter_keys ~w(chain x ens github)

  def mount(params, session, socket) do
    action = action_from_socket(socket)
    break_mode = BreakUiFixtures.resolve_mode(params)

    LiveListings.mount_list(socket, path_for(action), session,
      all: @auctions_all,
      revstake_stats: %AsyncResult{},
      memestock_stats: %AsyncResult{},
      break_ui_mode: break_mode
    )
  end

  def handle_params(params, _uri, socket) do
    action = action_from_socket(socket)
    path = path_for(action)
    options = params |> Map.put("view", view_for(action)) |> HomeMarket.options()
    socket = assign(socket, PublicDocuments.page(path))
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) do
      {:noreply,
       socket
       |> assign(options: options, break_ui_mode: break_mode, visible_limit: 25)
       |> assign(BreakUiFixtures.launches(action, break_mode))}
    else
      socket =
        case {action, socket.assigns.options} do
          {:auctions, nil} ->
            LiveListings.filtered(socket, options,
              revstake_stats: &AuctionStats.revstake/0,
              memestock_stats: &AuctionStats.memestock/0
            )

          {:auctions, _} ->
            socket
            |> maybe_load_auction_stats()
            |> LiveListings.filtered(options)

          {:tokens, _} ->
            LiveListings.filtered(socket, options)
        end

      {:noreply, socket}
    end
  end

  def handle_event(ev, params, socket) do
    action = action_from_socket(socket)
    LiveListings.handle_list_event(ev, params, socket, path_for(action), filter_keys_for(action))
  end

  def render(assigns) do
    action = render_action(assigns)

    if action == :tokens do
      render_tokens(assign(assigns, action: :tokens))
    else
      render_auctions(assign(assigns, action: :auctions))
    end
  end

  defp render_auctions(assigns) do
    {title, line} = empty_copy(assigns.options.state)

    assigns =
      assign(assigns,
        all: assigns[:all] || @auctions_all,
        empty_title: title,
        empty_line: line,
        ro?: Prelaunch.read_only?(),
        revstake_stats: assigns[:revstake_stats] || %AsyncResult{},
        memestock_stats: assigns[:memestock_stats] || %AsyncResult{}
      )

    ~H"""
    <LiveListings.list_page
      kind="auctions"
      title="Auctions"
      s={assigns}
      clear_patch={auctions_path(@options, Map.merge(@all, %{q: "", chain: "all"}))}
    >
      <:top>
        <.launches_tabs active={:auctions} />
        <section id="auction-stats" class="auction-stats rg-support-band" aria-label="Auction counts">
          <.stats_group id="auction-stats-revstake" title="Revstake Auctions" stats={@revstake_stats} />
          <.stats_group
            id="auction-stats-memestock"
            title="Memestock Auctions"
            stats={@memestock_stats}
          />
        </section>
      </:top>
      <:header_action>
        <Regent.Primitives.button :if={@ro?} disabled title="Opens soon">Launch auction</Regent.Primitives.button>
        <.link :if={!@ro?} navigate="/autolaunch/create" class="rg-button rg-button--primary">
          <span class="rg-button__label">Launch auction</span>
        </.link>
      </:header_action>
      <:unfiltered_empty>
        <h2>{@empty_title}</h2>
        <p>{@empty_line}</p>
        <div :if={@options.state != "all"} class="market-list__routes">
          <.link
            :for={{path, label, patch?} <- empty_routes(@options, @all)}
            patch={if patch?, do: path}
            navigate={if !patch?, do: path}
            class="rg-button rg-button--secondary"
          >
            {label}
          </.link>
        </div>
        <.link
          :if={@options.state in ["active", "all"] && !@ro?}
          navigate="/autolaunch/create"
          class="rg-button rg-button--secondary"
        >
          Launch auction
        </.link>
        <.link
          :if={@options.state in ["active", "all"] && @ro?}
          navigate={~p"/autolaunch/how-it-works"}
          class="rg-button rg-button--secondary"
        >
          How it works
        </.link>
      </:unfiltered_empty>
    </LiveListings.list_page>
    """
  end

  defp render_tokens(assigns) do
    ~H"""
    <LiveListings.list_page
      kind="tokens"
      title="Launched tokens"
      s={assigns}
      clear_patch={
        HomeMarket.path(
          @options,
          %{q: "", chain: "all", x: false, ens: false, github: false},
          "/autolaunch/tokens"
        )
      }
    >
      <:top>
        <.launches_tabs active={:tokens} />
      </:top>
      <:header_action>
        <.link
          navigate={
            ~p"/autolaunch/stocks?#{UpcomingCatalog.filters(%{"q" => @options.q, "chain" => @options.chain})}"
          }
          class="standalone-link"
        >
          Looking for stock tokens?
        </.link>
      </:header_action>
      <:unfiltered_empty>
        <h2>No tokens yet</h2>
        <p>
          Tokens appear here after their auctions graduate. Follow an open auction to see its bids and closing time.
        </p>
        <.link patch={~p"/autolaunch/auctions"} class="rg-button rg-button--secondary">Browse auctions</.link>
      </:unfiltered_empty>
    </LiveListings.list_page>
    """
  end

  attr :active, :atom, required: true

  defp launches_tabs(assigns) do
    ~H"""
    <nav id="launches-tabs" class="autolaunch-tabs autolaunch-tabs--bar" aria-label="Launchpad views">
      <.link patch={~p"/autolaunch/auctions"} aria-current={@active == :auctions && "page"}>Auctions</.link>
      <.link patch={~p"/autolaunch/tokens"} aria-current={@active == :tokens && "page"}>Launched Tokens</.link>
    </nav>
    """
  end

  defp stats_group(assigns) do
    ~H"""
    <div id={@id} class="auction-stats__group" aria-busy={to_string(@stats.loading != nil)}>
      <p class="auction-stats__title">{@title}</p>
      <p :if={@stats.failed && !@stats.ok?} class="auction-stats__note">
        Counts unavailable right now
      </p>
      <dl :if={@stats.ok? || !@stats.failed} class="auction-stats__counts">
        <div :for={{l, k} <- [{"Live:", :live}, {"Graduated:", :graduated}]}>
          <dt>{l}</dt><dd>{stat_count(@stats, k)}</dd>
        </div>
      </dl>
      <p :if={@stats.failed && @stats.ok?} class="auction-stats__note">Last counts read</p>
    </div>
    """
  end

  defp maybe_load_auction_stats(socket) do
    stats = socket.assigns[:revstake_stats]

    if is_nil(stats) or (is_nil(stats.result) and is_nil(stats.loading) and is_nil(stats.failed)) do
      {_status, socket} =
        LiveListings.spend(socket,
          revstake_stats: &AuctionStats.revstake/0,
          memestock_stats: &AuctionStats.memestock/0
        )

      socket
    else
      socket
    end
  end

  defp action_from_socket(%{assigns: %{live_action: :tokens}}), do: :tokens
  defp action_from_socket(_), do: :auctions

  defp render_action(%{live_action: a}) when a in [:auctions, :tokens], do: a
  defp render_action(%{options: %{view: "tokens"}}), do: :tokens
  defp render_action(_), do: :auctions

  defp path_for(:tokens), do: "/autolaunch/tokens"
  defp path_for(:auctions), do: "/autolaunch/auctions"

  defp view_for(:tokens), do: "tokens"
  defp view_for(:auctions), do: "auctions"

  defp filter_keys_for(:tokens), do: @tokens_filter_keys
  defp filter_keys_for(:auctions), do: @auctions_filter_keys

  defp auctions_path(options, changes),
    do: HomeMarket.path(options, changes, "/autolaunch/auctions")

  defp empty_copy("all"),
    do: {"No auctions yet", "Auctions appear here once someone launches a token."}

  defp empty_copy("active"),
    do: {"No live auctions", "New auctions show here while bidding is open."}

  defp empty_copy(_),
    do: {"No auctions with this status", "Try another status, or see every auction."}

  defp empty_routes(%{state: "active"} = o, _),
    do: [
      {auctions_path(o, %{state: "graduated"}), "See graduated auctions", true},
      {~p"/autolaunch/tokens", "See tokens", true}
    ]

  defp empty_routes(o, all), do: [{auctions_path(o, all), "See every auction", true}]

  defp stat_count(%{ok?: true, result: c}, key),
    do: c |> Map.fetch!(key) |> RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int()

  defp stat_count(_, _), do: "…"
end
