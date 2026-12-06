defmodule RegentsWeb.Autolaunch.TokensLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias RegentsWeb.Autolaunch.{HomeMarket, LiveListings}

  @filter_keys ~w(chain x ens github)

  def mount(_, session, socket),
    do: LiveListings.mount_list(socket, "/autolaunch/tokens", session)

  def handle_params(params, _, socket),
    do:
      {:noreply,
       LiveListings.filtered(socket, params |> Map.put("view", "tokens") |> HomeMarket.options())}

  def handle_event(ev, params, socket),
    do: LiveListings.handle_list_event(ev, params, socket, "/autolaunch/tokens", @filter_keys)

  def render(assigns) do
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
        <.link navigate={~p"/autolaunch/auctions"} class="rg-button rg-button--secondary">Browse auctions</.link>
      </:unfiltered_empty>
    </LiveListings.list_page>
    """
  end
end
