defmodule RegentsWeb.Autolaunch.TokensLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.MarketCard, only: [token_list: 1, list_tools: 1]
  import RegentsWeb.Autolaunch.LiveListings, only: [list_feedback: 1]

  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias RegentsWeb.Autolaunch.{HomeMarket, LiveListings, PublicDocuments}

  @filter_keys ~w(chain x ens github)

  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(PublicDocuments.page("/autolaunch/tokens"))
     |> assign(:client_tag, Map.fetch!(session, "client_tag"))
     |> LiveListings.paged()}
  end

  def handle_params(params, _uri, socket) do
    options = params |> Map.put("view", "tokens") |> HomeMarket.options()
    {:noreply, LiveListings.filtered(socket, options)}
  end

  def handle_event(ev, params, socket),
    do: LiveListings.handle_list_event(ev, params, socket, "/autolaunch/tokens", @filter_keys)

  defp stocks_path(options),
    do:
      ~p"/autolaunch/stocks?#{UpcomingCatalog.filters(%{"q" => options.q, "chain" => options.chain})}"

  def render(assigns) do
    ~H"""
    <div class="autolaunch-page market-list-page" id="tokens-list">
      <header class="market-list__header">
        <h1 id="tokens-list-title">Launched tokens</h1>
        <.link navigate={stocks_path(@options)} class="standalone-link">Looking for stock tokens?</.link>
      </header>
      <.list_tools kind="tokens" options={@options} />
      <section
        id="tokens-market"
        class="market-list"
        aria-labelledby="tokens-list-title"
        aria-busy={to_string(@loading)}
      >
        <p :if={@loading} class="visually-hidden" role="status">Loading tokens</p>
        <.token_list
          :if={@records != [] or @loading}
          directory_options={@options}
          creators={@creators}
          records={@records}
          rates={@rates}
          loading={@loading}
        />
        <.list_feedback
          noun="tokens"
          failed={@failed}
          append={assigns[:append] || false}
          loading={@loading}
          has_more={@has_more}
          empty={!@loading && !@failed && @records == []}
        >
          <:empty_state>
            <h2>
              {if LiveListings.filtered?(@options), do: "No matching tokens", else: "No tokens yet"}
            </h2>
            <p>
              {if LiveListings.filtered?(@options),
                do: "Try a different search, or clear your filters.",
                else:
                  "Tokens appear here after their auctions graduate. Follow an open auction to see its bids and closing time."}
            </p>
            <.link
              :if={LiveListings.filtered?(@options)}
              patch={
                HomeMarket.path(
                  @options,
                  %{q: "", chain: "all", x: false, ens: false, github: false},
                  "/autolaunch/tokens"
                )
              }
              class="rg-button rg-button--secondary"
            >Clear filters</.link>
            <.link
              :if={!LiveListings.filtered?(@options)}
              navigate={~p"/autolaunch/auctions"}
              class="rg-button rg-button--secondary"
            >Browse auctions</.link>
          </:empty_state>
        </.list_feedback>
      </section>
    </div>
    """
  end
end
