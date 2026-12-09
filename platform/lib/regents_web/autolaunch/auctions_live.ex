defmodule RegentsWeb.Autolaunch.AuctionsLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias Regents.Autolaunch.{AuctionStats, Prelaunch}
  alias RegentsWeb.Autolaunch.{HomeMarket, LiveListings}

  @all %{state: "all", sort: "newest", x: false, ens: false, github: false}
  @filter_keys ~w(chain state x ens github)

  def mount(_, session, socket),
    do: LiveListings.mount_list(socket, "/autolaunch/auctions", session, all: @all)

  def handle_params(params, _, socket) do
    options = params |> Map.put("view", "auctions") |> HomeMarket.options()

    {:noreply,
     LiveListings.filtered(socket, options,
       revstake_stats: &AuctionStats.revstake/0,
       memestock_stats: &AuctionStats.memestock/0
     )}
  end

  def handle_event(ev, params, socket),
    do: LiveListings.handle_list_event(ev, params, socket, "/autolaunch/auctions", @filter_keys)

  defp list_path(options, changes), do: HomeMarket.path(options, changes, "/autolaunch/auctions")

  defp empty_copy("all"),
    do: {"No auctions yet", "Auctions appear here once someone launches a token."}

  defp empty_copy("active"),
    do: {"No live auctions", "New auctions show here while bidding is open."}

  defp empty_copy(_),
    do: {"No auctions with this status", "Try another status, or see every auction."}

  defp empty_routes(%{state: "active"} = o, _),
    do: [
      {list_path(o, %{state: "graduated"}), "See graduated auctions"},
      {~p"/autolaunch/tokens", "See tokens"}
    ]

  defp empty_routes(o, all), do: [{list_path(o, all), "See every auction"}]

  def render(assigns) do
    {title, line} = empty_copy(assigns.options.state)
    assigns = assign(assigns, empty_title: title, empty_line: line, ro?: Prelaunch.read_only?())

    ~H"""
    <LiveListings.list_page
      kind="auctions"
      title="Auctions"
      s={assigns}
      clear_patch={list_path(@options, Map.merge(@all, %{q: "", chain: "all"}))}
    >
      <:top>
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
            :for={{path, label} <- empty_routes(@options, @all)}
            navigate={path}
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

  defp stat_count(%{ok?: true, result: c}, key),
    do: c |> Map.fetch!(key) |> RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int()
  defp stat_count(_, _), do: "…"
end
