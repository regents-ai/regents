defmodule RegentsWeb.Autolaunch.HomeLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.ChainIcon
  import RegentsWeb.Autolaunch.Components.LinkIcon

  import RegentsWeb.Autolaunch.Components.MarketCard,
    only: [
      auction_list: 1,
      auction_status: 1,
      backed_card: 1,
      connections_for: 2,
      explore_card: 1,
      figure_rate: 2,
      token_list: 1
    ]

  import RegentsWeb.Components.ValueCards

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regents.Autolaunch.{Lab, UsdRates}
  alias RegentsWeb.Autolaunch.Components.HomeProducts
  alias RegentsWeb.Autolaunch.{HomeMarket, LiveListings, Paths, PublicDocuments}

  @lists [auctions: "Auctions", tokens: "Tokens"]
  @earn_leader_refresh_ms :timer.minutes(1)
  @token_kinds [{"all", "All"}, {"memestock", "Memestock"}, {"revstake", "Revstake"}]
  @auction_kinds [{"all", "All"}, {"revstake", "Revstake"}, {"memestock", "Memestock"}]
  @statuses [new: "All", live: "Live", finished: "Finished"]
  @unfiltered %{q: "", chain: "all", kind: "all", x: false, ens: false, github: false}
  @no_connection %{x: false, ens: false, github: false}
  @empty_copy %{
    live:
      {"Nothing is live right now.", "New auctions show here while bidding is open.",
       [finished: "See finished auctions", tokens: "See tokens"]},
    finished:
      {"No auction has finished yet.", "Auctions show here once their bidding closes.",
       [new: "See every launch"]},
    tokens:
      {"No tokens have launched yet.", "Tokens appear here once their auction launches.",
       [new: "See every launch"]}
  }

  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(PublicDocuments.page("/autolaunch/app"))
     |> assign(
       structured_data: PublicDocuments.structured_data(),
       client_tag: Map.fetch!(session, "client_tag"),
       market_options: nil,
       records: [],
       records_kind: :auction,
       creators: %{},
       market_loading: true,
       market_failed: false,
       market_append: false,
       next_cursor: nil,
       has_more: false,
       local_lab: Lab.test_chain?(),
       listed: nil,
       backed: :unknown,
       coming: :unknown,
       rates: AsyncResult.loading(),
       earn_leader: nil,
       values: values(),
       lists: @lists,
       token_kinds: @token_kinds,
       auction_kinds: @auction_kinds,
       statuses: @statuses,
       unfiltered: @unfiltered,
       no_connection: @no_connection
     )
     |> start_async(:earn_leader, &HomeProducts.cached_earn_leader/0)}
  end

  def handle_params(params, _uri, socket) do
    opts = HomeMarket.options(params)

    {:noreply,
     socket
     |> assign(
       market_options: opts,
       list: if(params["view"] == "tokens", do: :tokens, else: :auctions),
       token_kind: opts.kind,
       kind: if(opts.view == "tokens", do: :token, else: :auction),
       tab: tab(opts),
       filtered?:
         opts.q != "" or opts.chain != "all" or opts.kind != "all" or opts.x or opts.ens or
           opts.github,
       filter_active?: filter_active?(opts),
       connections: Map.take(opts, [:x, :ens, :github])
     )
     |> show_market()}
  end

  defp values do
    for {id, name, headline, line, tint, action, href} <- [
          {"autolaunch/clearing", "Fair price", "One price for every bidder.",
           "Bids above the clearing price all pay that price, not their own limit.", "#ff5b19",
           "Read rules", ~p"/autolaunch/how-it-works#how-it-works-auction"},
          {"autolaunch/vault", "Locked liquidity", "Liquidity no one can pull.",
           "It sits in a contract that can only collect trading fees.", "#4fd3ec", "See fees",
           ~p"/autolaunch/how-it-works#how-it-works-fees"},
          {"autolaunch/address", "Stock tokens", "Every stock named exactly.",
           "Each stock shows its issuer and chain, and its exact address before you sign.",
           "#00c805", "See stocks", "/autolaunch/stocks"},
          {"autolaunch/signature", "Your wallet", "Your wallet signs everything.",
           "Autolaunch never holds your keys or your money.", "#e5e3d2", "See portfolio",
           "/autolaunch/portfolio"},
          {"autolaunch/handoff", "Agents", "Agents prepare, you sign.",
           "A paired agent can fill in your launch for you to check and sign.", "#f5c16c",
           "Pair agent", ~p"/account/agents"},
          {"autolaunch/blocks", "Onchain", "Figures from the chain.",
           "Auction prices, bids and amounts raised come from the auction contracts.", "#aecacd",
           "See auctions", ~p"/autolaunch/auctions"}
        ],
        do: %{
          id: id,
          name: name,
          headline: headline,
          line: line,
          tint: tint,
          action: action,
          href: href
        }
  end

  defp read_backed do
    with {:ok, auctions} <- Regents.Autolaunch.HomeMarket.auctions(%{sort: "volume"}, 6),
         do:
           {:ok,
            Enum.filter(
              auctions,
              &(match?(%Decimal{}, &1.bid_volume_usd) and Decimal.gt?(&1.bid_volume_usd, 0))
            )}
  end

  defp read_coming do
    with {:ok, live} <-
           Regents.Autolaunch.HomeMarket.auctions(%{state: "active", sort: "ending"}, 3),
         {:ok, opening} <- Regents.Autolaunch.HomeMarket.auctions(%{state: "created"}, 3),
         do: {:ok, Enum.take(live ++ opening, 3)}
  end

  defp row({:ok, auctions}), do: auctions
  defp row({:error, _}), do: :unknown

  def handle_info(:expire_earn_leader, socket),
    do:
      {:noreply,
       socket
       |> assign(:earn_leader, nil)
       |> start_async(:earn_leader, &HomeProducts.cached_earn_leader/0)}

  def handle_info(_, socket), do: {:noreply, socket}

  defp show_market(%{assigns: %{listed: nil}} = socket), do: first_market(socket)

  defp show_market(socket) do
    if Map.drop(socket.assigns.listed, [:display]) ==
         Map.drop(socket.assigns.market_options, [:display]),
       do: socket,
       else: load_market(socket, false)
  end

  def handle_event("load-more", _, %{assigns: %{market_loading: false, has_more: true}} = s),
    do: {:noreply, load_market(s, true)}

  def handle_event("retry", _, %{assigns: %{market_failed: true, market_loading: false}} = s),
    do: {:noreply, load_market(s, s.assigns.market_append)}

  def handle_event(_, _, s), do: {:noreply, s}

  def handle_async(:home_market, _, %{assigns: %{market_loading: false}} = s), do: {:noreply, s}
  def handle_async(:home_market, {:ok, {:ok, page}}, s), do: {:noreply, put_market(s, page)}
  def handle_async(:home_market, _, s), do: {:noreply, market_failed(s)}

  def handle_async(:earn_leader, {:ok, %{expires_at: d} = leader}, s) when is_integer(d) do
    if d > System.monotonic_time(:millisecond) do
      Process.send_after(self(), :expire_earn_leader, d, abs: true)
      {:noreply, assign(s, :earn_leader, leader)}
    else
      {:noreply, assign(s, :earn_leader, nil)}
    end
  end

  def handle_async(:earn_leader, {:ok, %{expires_at: nil} = leader}, s) do
    Process.send_after(self(), :expire_earn_leader, @earn_leader_refresh_ms)
    {:noreply, assign(s, :earn_leader, leader)}
  end

  def handle_async(:earn_leader, _, s), do: {:noreply, assign(s, :earn_leader, nil)}

  defp load_market(socket, append?) do
    opts = socket.assigns.market_options
    cursor = if append?, do: socket.assigns.next_cursor
    socket = assign(socket, listed: opts, market_append: append?)

    if LiveListings.admit(socket) == :ok,
      do:
        socket
        |> assign(market_loading: true, market_failed: false)
        |> start_async(:home_market, fn -> LiveListings.read(opts, cursor) end),
      else: market_failed(socket)
  end

  defp first_market(socket) do
    socket = assign(socket, market_append: false, listed: socket.assigns.market_options)

    if LiveListings.admit(socket) == :ok do
      socket =
        socket
        |> assign(backed: row(read_backed()), coming: row(read_coming()))
        |> assign_async(:rates, fn -> {:ok, %{rates: UsdRates.rates()}} end)

      case LiveListings.read(socket.assigns.market_options, nil) do
        {:ok, page} -> put_market(socket, page)
        _ -> market_failed(socket)
      end
    else
      market_failed(socket)
    end
  end

  defp put_market(s, page) do
    append? = s.assigns.market_append

    assign(s,
      records:
        if(append?,
          do: Enum.uniq_by(s.assigns.records ++ page.records, & &1.id),
          else: page.records
        ),
      records_kind: if(s.assigns.listed.view == "tokens", do: :token, else: :auction),
      creators:
        if(append?, do: Map.merge(s.assigns.creators, page.creators), else: page.creators),
      next_cursor: page.next_cursor,
      has_more: page.has_more,
      market_loading: false,
      market_failed: false
    )
  end

  defp market_failed(%{assigns: %{market_append: true}} = s),
    do: assign(s, market_loading: false, market_failed: true)

  defp market_failed(s),
    do:
      assign(s,
        records: [],
        creators: %{},
        next_cursor: nil,
        has_more: false,
        market_loading: false,
        market_failed: true
      )

  attr :patch, :string, required: true
  attr :selected, :boolean, required: true
  attr :label, :string, default: nil
  slot :inner_block, required: true

  defp filter_option(assigns) do
    ~H"""
    <.link
      patch={@patch}
      class="home-filter__option"
      aria-current={if @selected, do: "true"}
      aria-label={@label}
      title={@label}
    >
      <Regent.Icons.icon name="check" class="home-filter__check" />{render_slot(@inner_block)}
    </.link>
    """
  end

  defp tab(%{view: "tokens"}), do: :tokens
  defp tab(%{state: "all"}), do: :new
  defp tab(%{state: "active"}), do: :live
  defp tab(%{state: "finished"}), do: :finished
  defp tab(_), do: nil

  defp tab_options(:new), do: %{view: "auctions", state: "all", sort: "newest"}
  defp tab_options(:live), do: %{view: "auctions", state: "active", sort: "ending"}
  defp tab_options(:finished), do: %{view: "auctions", state: "finished", sort: "newest"}
  defp tab_options(:tokens), do: %{view: "tokens"}

  defp filter_active?(%{view: "tokens"} = o), do: o.chain != "all" or o.x or o.ens or o.github

  defp filter_active?(o),
    do: o.chain != "all" or o.kind != "all" or o.state != "all" or o.x or o.ens or o.github

  defp launch_button(assigns) do
    ~H"""
    <.link
      :if={!Regents.read_only?()}
      navigate="/autolaunch/create"
      class="rg-button rg-button--primary home-launch"
    >Launch yours</.link>
    <span :if={Regents.read_only?()} class="home-launch">
      <Regent.Primitives.button variant="secondary" disabled class="create-button">Launch yours</Regent.Primitives.button>
      <small>Opens soon</small>
    </span>
    """
  end

  defp coming_next(%{coming: :unknown} = assigns), do: ~H""

  defp coming_next(assigns) do
    ~H"""
    <section class="home-next" aria-labelledby="home-next-title">
      <h2 id="home-next-title">Coming next</h2>
      <ol :if={@coming != []} id="home-next-auctions" class="home-next__row">
        <li :for={a <- @coming} id={"home-next-card-#{a.id}"}>
          <.link navigate={Paths.auction(a)} class="home-next__card">
            <strong>{a.title}</strong><small>{a.token_symbol}</small>
            <.auction_status id={"home-next-#{a.id}"} auction={a} />
          </.link>
        </li>
      </ol>
      <div :if={@coming == []} class="home-next__empty">
        <Regent.Icons.icon name="clock" class="home-next__mark" />
        <div class="home-next__copy">
          <p><strong>No auction is taking bids right now</strong></p>
          <p class="home-next__sub">
            Browse graduated tokens above, explore onchain stocks, or launch a new fair-price auction.
          </p>
          <div class="home-next__links">
            <.link patch={@tokens_path}>Browse live tokens</.link>
            <a href="/autolaunch/stocks">Explore stocks</a>
            <.link :if={!Regents.read_only?()} navigate="/autolaunch/create">Launch yours</.link>
          </div>
        </div>
      </div>
    </section>
    """
  end

  defp bid_volume(%{backed: [_ | _]} = assigns) do
    ~H"""
    <section class="home-backed" aria-labelledby="home-backed-title">
      <h2 id="home-backed-title">Bid volume</h2>
      <ol class="home-backed__row">
        <li :for={{a, r} <- Enum.with_index(@backed, 1)}><.backed_card auction={a} rank={r} /></li>
      </ol>
    </section>
    """
  end

  defp bid_volume(assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <div class="home-page home-explore-page" id="home-explore">
      <header class="home-intro" aria-labelledby="autolaunch-explore-title">
        <div class="home-intro__copy">
          <p class="home-intro__kicker">Autolaunch · Base &amp; Robinhood Chain</p>
          <h1 id="autolaunch-explore-title">Fair-price token auctions and onchain stocks</h1>
          <p class="home-intro__lede">
            Bid in continuous clearing auctions, swap graduated Memestock and Revstake tokens, or trade tokenized stock pairs — your wallet signs every transaction.
          </p>
        </div>
        <div class="home-intro__actions">
          <.launch_button />
          <a href="/autolaunch/stocks" class="rg-button rg-button--quiet">Stocks</a>
          <a href="/autolaunch/how-it-works" class="rg-button rg-button--quiet">How it works</a>
        </div>
      </header>
      <HomeProducts.market_links earn_leader={@earn_leader} />
      <div class="home-toolbar">
        <nav
          id="home-lists"
          class="home-switch"
          aria-label="List"
          phx-hook="MotionTabs"
          data-active={@list}
          data-variant={RegentsWeb.Motion.standard("tabs")}
        >
          <span
            id="home-lists-ink"
            class="home-switch__ink"
            data-ink
            aria-hidden="true"
            phx-mounted={JS.ignore_attributes(["style"])}
          ></span>
          <.link
            :for={{l, label} <- @lists}
            patch={list_path(@market_options, l)}
            data-tab={l}
            aria-current={if @list == l, do: "page"}
          >{label}</.link>
        </nav>
        <span :if={@local_lab} class="home-network">{Lab.label()} · test assets</span>
        <p class="home-search-context" hidden={@market_options.q == ""}>
          <span>Results for “{@market_options.q}”</span>
          <button
            type="button"
            phx-click={
              [to: "#home-filters summary"]
              |> JS.focus()
              |> JS.patch(HomeMarket.path(@market_options, %{q: ""}))
            }
          >Clear search</button>
        </p>
        <details
          id="home-filters"
          class="home-filter"
          phx-hook=".FilterMenu"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary>
            Filter<span
              :if={@filter_active? and @market_options.q == ""}
              class="home-filter__active"
              aria-label="Filter active"
            ></span>
          </summary>
          <div
            class="home-filter__panel"
            data-panel="menu"
            phx-mounted={JS.ignore_attributes(["style"])}
          >
            <div class="home-filter__group" role="group" aria-label="Network">
              <span class="home-filter__label" aria-hidden="true">Network</span>
              <div class="home-filter__row">
                <.filter_option
                  patch={HomeMarket.path(@market_options, %{chain: "all"})}
                  selected={@market_options.chain == "all"}
                >
                  All
                </.filter_option>
                <.filter_option
                  :for={c <- [:base, :robinhood]}
                  patch={HomeMarket.path(@market_options, %{chain: Atom.to_string(c)})}
                  selected={@market_options.chain == Atom.to_string(c)}
                >
                  <.chain_icon chain={c} />
                </.filter_option>
              </div>
            </div>
            <div :if={@kind == :auction} class="home-filter__group" role="group" aria-label="Status">
              <span class="home-filter__label" aria-hidden="true">Status</span>
              <div class="home-filter__row">
                <.filter_option
                  :for={{st, l} <- @statuses}
                  patch={HomeMarket.path(@market_options, tab_options(st))}
                  selected={@tab == st}
                >
                  {l}
                </.filter_option>
              </div>
            </div>
            <div :if={@kind == :auction} class="home-filter__group" role="group" aria-label="Type">
              <span class="home-filter__label" aria-hidden="true">Type</span>
              <div class="home-filter__row">
                <.filter_option
                  :for={{v, l} <- @auction_kinds}
                  patch={HomeMarket.path(@market_options, %{kind: v})}
                  selected={@market_options.kind == v}
                >
                  {l}
                </.filter_option>
              </div>
            </div>
            <div class="home-filter__group" role="group" aria-label="Creator verified">
              <span class="home-filter__label" aria-hidden="true">Creator verified</span>
              <div class="home-filter__row">
                <.filter_option
                  patch={HomeMarket.path(@market_options, @no_connection)}
                  selected={@connections == @no_connection}
                >
                  Any
                </.filter_option>
                <.filter_option
                  :for={{k, l} <- [x: "X", ens: "ENS", github: "GitHub"]}
                  patch={HomeMarket.path(@market_options, %{@no_connection | k => true})}
                  selected={@connections == %{@no_connection | k => true}}
                  label={l}
                >
                  <.link_icon kind={k} />
                </.filter_option>
              </div>
            </div>
          </div>
        </details>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".FilterMenu">
          export default {
            mounted() {
              this.outside = (event) => { if (this.el.open && !this.el.contains(event.target)) this.el.open = false }
              this.escape = (event) => {
                if (event.key !== "Escape" || !this.el.open) return
                this.el.open = false
                this.el.querySelector("summary").focus()
              }
              document.addEventListener("pointerdown", this.outside)
              document.addEventListener("keydown", this.escape)
            },
            destroyed() {
              document.removeEventListener("pointerdown", this.outside)
              document.removeEventListener("keydown", this.escape)
            }
          }
        </script>
        <nav class="home-display" aria-label="Display">
          <.link
            :for={{d, label, icon} <- [{"list", "List", "list"}, {"grid", "Grid", "layout-grid"}]}
            patch={HomeMarket.path(@market_options, %{display: d})}
            aria-current={if @market_options.display == d, do: "page"}
            aria-label={label}
            title={label}
          >
            <Regent.Icons.icon name={icon} />
          </.link>
        </nav>
      </div>
      <nav
        :if={@list == :tokens}
        id="home-kinds"
        class="home-switch home-switch--kinds"
        aria-label="Token type"
        phx-hook="MotionTabs"
        data-active={@token_kind}
        data-variant={RegentsWeb.Motion.standard("tabs")}
      >
        <span
          id="home-kinds-ink"
          class="home-switch__ink"
          data-ink
          aria-hidden="true"
          phx-mounted={JS.ignore_attributes(["style"])}
        ></span>
        <.link
          :for={{k, l} <- @token_kinds}
          patch={HomeMarket.path(@market_options, %{view: "tokens", kind: k})}
          data-tab={k}
          aria-current={if @token_kind == k, do: "page"}
        >{l}</.link>
      </nav>
      <section
        id="home-market"
        class="home-market"
        aria-label="Launches"
        aria-busy={to_string(@market_loading)}
      >
        <div
          :if={@market_loading && @records == [] && @market_options.display == "grid"}
          class="home-coin-grid home-skeletons"
          aria-hidden="true"
        >
          <div :for={i <- 1..12} id={"home-skeleton-#{i}"} class="home-skeleton">
            <div class="loading-block home-skeleton__image"></div><div class="loading-block home-skeleton__line">
            </div><div class="loading-block home-skeleton__line home-skeleton__line--short"></div>
          </div>
        </div>
        <p :if={@market_loading} class="visually-hidden" role="status">Loading launches</p>
        <div
          :if={@records != [] && @market_options.display == "grid"}
          id="home-coin-grid"
          class="home-coin-grid"
          phx-hook="MotionCascade"
          data-variant={RegentsWeb.Motion.standard("grid")}
        >
          <.explore_card
            :for={{rec, i} <- Enum.with_index(@records)}
            kind={@records_kind}
            record={rec}
            lead={i == 0 and not match?([_ | _], @backed)}
            creator_connections={connections_for(rec, @creators)}
            rate={figure_rate(@rates, if(@records_kind == :auction, do: rec, else: rec.auction))}
          />
        </div>
        <.auction_list
          :if={
            @market_options.display == "list" && @kind == :auction &&
              (@records != [] || @market_loading)
          }
          creators={@creators}
          records={if @records_kind == :auction, do: @records, else: []}
          rates={@rates}
          loading={@market_loading}
        />
        <.token_list
          :if={
            @market_options.display == "list" && @kind == :token &&
              (@records != [] || @market_loading)
          }
          creators={@creators}
          records={if @records_kind == :token, do: @records, else: []}
          rates={@rates}
          loading={@market_loading}
        />
        <Regent.Primitives.notice :if={@market_failed} tone="error" class="home-market__error">
          <p>
            {if @market_append,
              do: "More launches could not be loaded. The ones shown are still here.",
              else: "Launches can't be shown right now."}
          </p>
          <Regent.Primitives.button phx-click="retry" variant="secondary">Try again</Regent.Primitives.button>
        </Regent.Primitives.notice>
        <div
          :if={!@market_loading && !@market_failed && @records == []}
          class="home-empty"
          role="status"
        >
          <%= cond do %>
            <% @filtered? -> %>
              <h2>Nothing matches</h2>
              <p>Try another name, ticker, address or creator, or clear the filters.</p>
              <.link
                patch={HomeMarket.path(@market_options, @unfiltered)}
                class="rg-button rg-button--secondary"
              >Clear filters</.link>
            <% @tab in [:live, :finished, :tokens] -> %>
              <% {title, line, routes} = empty_copy(@tab) %>
              <h2>{title}</h2><p>{line}</p>
              <div class="home-empty__routes">
                <.link
                  :for={{t, l} <- routes}
                  patch={HomeMarket.path(@market_options, tab_options(t))}
                  class="rg-button rg-button--secondary"
                >{l}</.link>
              </div>
            <% true -> %>
              <h2>No launches yet</h2><p>Be the first: a token you launch opens here for bids.</p><.launch_button />
          <% end %>
        </div>
        <div :if={@has_more && !@market_failed} class="home-load-more">
          <Regent.Primitives.button
            phx-click="load-more"
            disabled={@market_loading}
            variant="secondary"
          >{if @market_loading, do: "Loading…", else: "Load more"}</Regent.Primitives.button>
        </div>
        <p
          :if={!@market_loading && !@market_failed && @records != []}
          class="home-result-count"
          role="status"
        >
          Showing {count_label(length(@records), @records_kind)}{if !@has_more,
            do: " · All results loaded"}
        </p>
      </section>
      <.coming_next coming={@coming} tokens_path={list_path(@market_options, :tokens)} />
      <.bid_volume backed={@backed} />
      <section class="home-values" aria-labelledby="home-values-title">
        <h2 id="home-values-title">Principles</h2>
        <.value_cards id="cards-row" label="Principles" cards={@values} />
      </section>
    </div>
    """
  end

  defp list_path(opts, list), do: HomeMarket.path(opts, %{view: to_string(list), kind: "all"})
  defp empty_copy(tab), do: Map.fetch!(@empty_copy, tab)
  defp count_label(1, :token), do: "1 token"
  defp count_label(n, :token), do: "#{n} tokens"
  defp count_label(1, _), do: "1 auction"
  defp count_label(n, _), do: "#{n} auctions"
end
