defmodule RegentsWeb.Autolaunch.AuctionsLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.MarketCard, only: [auction_list: 1, list_tools: 1]
  import RegentsWeb.Autolaunch.LiveListings, only: [list_feedback: 1]

  alias Phoenix.LiveView.AsyncResult
  alias RegentsWeb.Autolaunch.{HomeMarket, LiveListings, PublicDocuments}

  @all %{state: "all", sort: "newest", x: false, ens: false, github: false}
  @filter_keys ~w(chain state x ens github)

  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(PublicDocuments.page("/autolaunch/auctions"))
     |> assign(client_tag: Map.fetch!(session, "client_tag"), all: @all)
     |> LiveListings.paged()}
  end

  def handle_params(params, _uri, socket) do
    options = params |> Map.put("view", "auctions") |> HomeMarket.options()

    {:noreply,
     LiveListings.filtered(socket, options,
       revstake_stats: &Regents.Autolaunch.AuctionStats.revstake/0,
       memestock_stats: &Regents.Autolaunch.AuctionStats.memestock/0
     )}
  end

  def handle_event(ev, params, socket),
    do: LiveListings.handle_list_event(ev, params, socket, "/autolaunch/auctions", @filter_keys)

  defp list_path(options, changes), do: HomeMarket.path(options, changes, "/autolaunch/auctions")
  defp empty_title("all"), do: "No auctions yet"
  defp empty_title("active"), do: "No live auctions"
  defp empty_title(_), do: "No auctions with this status"
  defp empty_line("all"), do: "Auctions appear here once someone launches a token."
  defp empty_line("active"), do: "New auctions show here while bidding is open."
  defp empty_line(_), do: "Try another status, or see every auction."

  defp empty_routes(%{state: "active"} = options, _all),
    do: [
      {list_path(options, %{state: "graduated"}), "See graduated auctions"},
      {~p"/autolaunch/tokens", "See tokens"}
    ]

  defp empty_routes(options, all), do: [{list_path(options, all), "See every auction"}]

  def render(assigns) do
    ~H"""
    <div class="autolaunch-page market-list-page" id="auctions-list">
      <.auction_stats revstake={@revstake_stats} memestock={@memestock_stats} />
      <header class="market-list__header">
        <h1 id="auctions-list-title">Auctions</h1>
        <Regent.Primitives.button
          :if={Regents.Autolaunch.Prelaunch.read_only?()}
          disabled
          title="Opens soon"
        >Launch auction</Regent.Primitives.button>
        <.link
          :if={!Regents.Autolaunch.Prelaunch.read_only?()}
          navigate="/autolaunch/create"
          class="rg-button rg-button--primary"
        ><span class="rg-button__label">Launch auction</span></.link>
      </header>
      <.list_tools kind="auctions" options={@options} />
      <section
        id="auctions-market"
        class="market-list"
        aria-labelledby="auctions-list-title"
        aria-busy={to_string(@loading)}
      >
        <p :if={@loading} class="visually-hidden" role="status">Loading auctions</p>
        <.auction_list
          :if={@records != [] or @loading}
          directory_options={@options}
          creators={@creators}
          records={@records}
          rates={@rates}
          loading={@loading}
        />
        <.list_feedback
          noun="auctions"
          failed={@failed}
          append={assigns[:append] || false}
          loading={@loading}
          has_more={@has_more}
          empty={!@loading && !@failed && @records == []}
        >
          <:empty_state>
            <%= if LiveListings.filtered?(@options) do %>
              <h2>No matching auctions</h2>
              <p>Try a different search, or clear your filters.</p>
              <.link
                patch={list_path(@options, Map.merge(@all, %{q: "", chain: "all"}))}
                class="rg-button rg-button--secondary"
              >Clear filters</.link>
            <% else %>
              <h2>{empty_title(@options.state)}</h2>
              <p>{empty_line(@options.state)}</p>
              <div :if={@options.state != "all"} class="market-list__routes">
                <.link
                  :for={{path, label} <- empty_routes(@options, @all)}
                  navigate={path}
                  class="rg-button rg-button--secondary"
                >{label}</.link>
              </div>
              <.link
                :if={
                  @options.state in ["active", "all"] && !Regents.Autolaunch.Prelaunch.read_only?()
                }
                navigate="/autolaunch/create"
                class="rg-button rg-button--secondary"
              >Launch auction</.link>
              <.link
                :if={@options.state in ["active", "all"] && Regents.Autolaunch.Prelaunch.read_only?()}
                navigate={~p"/autolaunch/how-it-works"}
                class="rg-button rg-button--secondary"
              >How it works</.link>
            <% end %>
          </:empty_state>
        </.list_feedback>
      </section>
    </div>
    """
  end

  attr :revstake, AsyncResult, required: true
  attr :memestock, AsyncResult, required: true

  defp auction_stats(assigns) do
    ~H"""
    <section id="auction-stats" class="auction-stats rg-support-band" aria-label="Auction counts">
      <.stats_group id="auction-stats-revstake" title="Revstake Auctions" stats={@revstake} />
      <.stats_group id="auction-stats-memestock" title="Memestock Auctions" stats={@memestock} />
    </section>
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
        <div>
          <dt>Live:</dt><dd>{stat_count(@stats, :live)}</dd>
        </div>
        <div>
          <dt>Graduated:</dt><dd>{stat_count(@stats, :graduated)}</dd>
        </div>
      </dl>
      <p :if={@stats.failed && @stats.ok?} class="auction-stats__note">Last counts read</p>
    </div>
    """
  end

  defp stat_count(%{ok?: true, result: c}, key), do: Map.fetch!(c, key)
  defp stat_count(_, _), do: "…"
end
