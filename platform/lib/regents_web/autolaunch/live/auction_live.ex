defmodule RegentsWeb.Autolaunch.AuctionLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AuctionBook
  import RegentsWeb.Autolaunch.Components.AuctionNext

  import RegentsWeb.Autolaunch.Components.AuctionPage,
    only: [auction_activity: 1, details_window: 1, history_note: 1]

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  import RegentsWeb.Autolaunch.Components.LaunchTrust
  import RegentsWeb.Autolaunch.Components.MarketCard, only: [detail_card: 1, finished_auction: 1]

  alias Phoenix.LiveView.AsyncResult

  alias Regents.Autolaunch.{
    AuctionBook,
    AuctionSnapshot,
    AuctionStage,
    BidReceipt,
    ChainHead,
    Lab
  }

  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.MarketData
  alias RegentsWeb.Autolaunch.Components.{CreatorLabel, ShareLaunch}
  alias RegentsWeb.Autolaunch.{LabMarket, LiveListings, Paths, UsdValue}

  @receipts_read 10

  def mount(%{"chain" => :robinhood, "auction_id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign(
       chain: :robinhood,
       open?: RobinhoodLab.configured?(),
       record_id: id,
       outbid: nil,
       launched_token: nil,
       reading: id |> LabMarket.reading() |> elem(0),
       clock: ChainHead.block("robinhood"),
       draft_price: nil,
       scrub_at: nil,
       checked_bid: nil,
       check_number: "",
       wallet: nil
     )
     |> LabMarket.subscribe_auction(id, "robinhood")
     |> LiveListings.subscribe()
     |> LabMarket.assign_robinhood_stale()
     |> UsdValue.assign_rate(:usd_prices, :robinhood, fn ->
       {:ok, %{usd_prices: MarketData.prices(:robinhood)}}
     end)}
  end

  def mount(%{"auction_id" => id, "kind" => kind} = params, _session, socket) do
    feed = LabMarket.feed(kind)
    {reading, page} = LabMarket.reading(id)

    {:ok,
     socket
     |> assign(
       chain: :base,
       open?: true,
       market_feed: feed,
       initial_auction: params["resolved_auction"],
       clock: ChainHead.block(feed),
       reading: reading,
       page_reading: page,
       my_positions: [],
       my_receipts: AsyncResult.ok([]),
       receipts_for: nil,
       positions_unread: false,
       draft_price: nil,
       scrub_at: nil,
       checked_bid: nil,
       check_number: "",
       robinhood_stale?: false,
       launch_failed?: false
     )
     |> LabMarket.subscribe_auction(id, feed)
     |> assign_base_snapshot()
     |> LiveListings.subscribe()}
  end

  def handle_params(%{"auction" => address}, _uri, %{assigns: %{chain: :robinhood}} = socket),
    do:
      {:noreply,
       socket |> assign(:auction, address) |> load_rh_launch() |> load_rh_snapshot(true)}

  def handle_params(%{"auction_id" => id}, _uri, socket) do
    {:noreply,
     socket
     |> assign(:record_id, id)
     |> assign_positions()
     |> load_initial_page()
     |> load_receipts()
     |> load_history(reset: true)
     |> load_usd_rate()}
  end

  def handle_event("retry", _params, %{assigns: %{chain: :robinhood}} = socket),
    do: {:noreply, socket |> load_rh_launch() |> load_rh_snapshot(true)}

  def handle_event("retry", _params, socket), do: {:noreply, load_page(socket, reset: true)}

  def handle_event("retry_history", _params, socket),
    do: {:noreply, load_history(socket, reset: false)}

  def handle_event("retry_snapshot", _params, socket),
    do: {:noreply, load_rh_snapshot(socket, false)}

  def handle_event("scrub", %{"checkpoint" => at}, socket) do
    case Integer.parse(at) do
      {at, ""} when at >= 0 -> {:noreply, assign(socket, :scrub_at, at)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("scrub_now", _params, socket), do: {:noreply, assign(socket, :scrub_at, nil)}

  def handle_event("price_handle", %{"step" => step}, socket) do
    {snap, mod, id} =
      if socket.assigns.chain == :robinhood do
        {if(socket.assigns.snapshot.ok?, do: socket.assigns.snapshot.result),
         RegentsWeb.Autolaunch.RobinhoodStockBidComponent,
         bid_form_id(:robinhood, socket.assigns.auction)}
      else
        {socket.assigns.snapshot, RegentsWeb.Autolaunch.BidComponent,
         bid_form_id(:base, socket.assigns.record_id)}
      end

    with %{} <- snap,
         {:ok, price} <- handle_price(snap, step),
         do: send_update(mod, id: id, use_price: price)

    {:noreply, socket}
  end

  def handle_event("check_bid", %{"bid" => number}, socket) do
    socket = assign(socket, :check_number, number)

    case spend_page_read(socket) do
      :ok ->
        read_fn = check_bid_reader(socket.assigns, number)
        {:noreply, assign_async(socket, :checked_bid, read_fn, reset: true)}

      :limited ->
        {:noreply,
         assign(
           socket,
           :checked_bid,
           AsyncResult.failed(AsyncResult.loading(), {:error, :limited})
         )}
    end
  end

  def handle_info(
        {:shared_reading, {:chain_head, "robinhood"}},
        %{assigns: %{chain: :robinhood}} = socket
      ) do
    socket = LabMarket.robinhood_stale(socket)
    clock = ChainHead.block("robinhood")

    if clock == socket.assigns.clock do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> assign(:clock, clock)
       |> reload_rh_launch()
       |> load_history(reset: false)
       |> load_rh_book(false)
       |> load_rh_snapshot(false)}
    end
  end

  def handle_info({:shared_reading, {:chain_head, feed}}, socket) do
    if finished?(socket.assigns.snapshot),
      do: {:noreply, socket},
      else:
        {:noreply,
         socket |> assign(:clock, ChainHead.block(feed)) |> clock_snapshot() |> load_receipts()}
  end

  def handle_info(%{topic: "public:auction_page:" <> _id, payload: page}, socket) do
    {:noreply,
     socket
     |> assign(:page_reading, LabMarket.newer(socket.assigns.page_reading, page))
     |> assign_base_snapshot()
     |> load_receipts()}
  end

  def handle_info(
        %{topic: "public:auction_market:" <> _id, payload: reading},
        %{assigns: %{chain: :robinhood}} = socket
      ),
      do: {:noreply, assign(socket, :reading, LabMarket.newer(socket.assigns.reading, reading))}

  def handle_info(%{topic: "public:auction_market:" <> _id, payload: reading}, socket) do
    {:noreply,
     socket
     |> assign(:reading, LabMarket.newer(socket.assigns.reading, reading))
     |> assign_base_snapshot()
     |> assign_positions()
     |> load_page(reset: false)
     |> load_history(reset: false)
     |> load_receipts()}
  end

  def handle_info({:autolaunch_listings_changed, auction_id}, socket) do
    if auction_id == socket.assigns.record_id,
      do: {:noreply, LiveListings.schedule(socket)},
      else: {:noreply, socket}
  end

  def handle_info(:reread_listings, %{assigns: %{chain: :robinhood}} = socket) do
    before = socket.assigns.launch
    socket = socket |> LiveListings.taken() |> reload_rh_launch()

    case {before, socket.assigns.launch} do
      {%{state: s}, %{state: s}} -> {:noreply, socket}
      _ -> {:noreply, load_rh_snapshot(socket, false)}
    end
  end

  def handle_info(:reread_listings, socket) do
    {:noreply,
     socket
     |> LiveListings.taken()
     |> assign_positions()
     |> load_page(reset: false)
     |> load_history(reset: false)
     |> load_receipts()}
  end

  def handle_info({:bid_settlement_changed, _position_id}, socket),
    do: {:noreply, socket |> assign_positions() |> load_receipts()}

  def handle_info({:robinhood_outbid, outbid}, socket),
    do: {:noreply, assign(socket, :outbid, outbid)}

  def handle_info({:bid_draft_price, price}, socket),
    do: {:noreply, assign(socket, :draft_price, price)}

  def render(assigns) do
    assigns = prepare_render(assigns)

    ~H"""
    <article :if={@ready?} id={@dom_id} class="autolaunch-page auction-page auction-next">
      <header class="autolaunch-heading">
        <.link navigate={@list_path} class="market-back">← Auctions</.link>
        <Regent.Structure.section_bar>
          <h1 :if={@chain == :robinhood} class="rg-section-bar__label">
            {@rec.title}<span :if={!same_name?(@rec.title, @rec.token_symbol)}> · {@rec.token_symbol}</span>
          </h1>
          <h1 :if={@chain == :base} class="rg-section-bar__label">{@rec.title}</h1>
        </Regent.Structure.section_bar>
        <CreatorLabel.creator :if={@show_creator?} auction={@rec} connections={@connections} />
        <ShareLaunch.share_launch id="share-launch" auction={@rec} account_control={@account_control} />
        <p :if={@chain == :robinhood}>{rh_network_copy(RobinhoodLab.test_chain?())}</p>
      </header>
      <.finished_auction
        :if={@rec.state == :graduated && @grad_token}
        auction={@rec}
        market_cap={@grad_token.market_cap}
        connections={@connections}
        rate={@rate}
      />
      <.outbid_banner :if={@banner_outbid} bid_form={@bid_id} return_to={@outbid_return_to} />
      <p :if={@chain == :robinhood && @robinhood_stale?} class="autolaunch-live-market" role="status">
        Robinhood could not be read just now, so this auction shows what was last read.
      </p>
      <p :if={@chain == :robinhood && @launch_failed?} class="autolaunch-live-market" role="status">
        This auction could not be read again just now, so it shows what was last read.
      </p>
      <section class="auction-next-overview" aria-label="Where this auction is">
        <RegentsWeb.Autolaunch.Components.Loading.placeholder
          :if={@snap_loading?}
          shape={:figures}
          label="Reading the auction from the chain"
        />
        <p :if={@snap_failed?} class="auction-next-note" role="status">
          {if @snap,
            do: "The auction could not be read again just now, so this is the last reading.",
            else: "The auction could not be read from the chain just now."}
          <button
            :if={@chain == :robinhood}
            type="button"
            class="auction-next-link"
            phx-click="retry_snapshot"
          >
            Try again
          </button>
        </p>
        <.stage_rail :if={@snap} stage={@snap.stage.stage} facts={@snap.stage.facts} />
        <.figures
          :if={@snap}
          snapshot={@snap}
          auction={@rec}
          raised={if @chain == :base && @rec.kind == :agent, do: @snap.raised}
          symbol={@rec.quote_token_symbol}
          token_symbol={@rec.token_symbol}
          chain={@chain}
        />
      </section>
      <div class="auction-layout">
        <section class="auction-layout__chart" aria-label="Price and schedule">
          <.history_note history={@history} />
          <.filmstrip
            :if={@snap && @history.ok? && @history.result}
            id={"#{@id_prefix}film"}
            snapshot={@snap}
            points={@history.result.points}
            bids={@history.result.bids}
            draft={@draft_price}
            at={@scrub_at}
            symbol={@rec.quote_token_symbol}
            token_symbol={@rec.token_symbol}
          />
        </section>
        <aside class="auction-layout__bid" aria-label="Bid on this auction">
          <.bid_aside
            chain={@chain}
            bid_id={@bid_id}
            auction_addr={@auction_addr}
            rec={@rec}
            book={@book}
            ended={@bidding_ended?}
            my_positions={@my_positions_val}
            positions_unread={@positions_unread_val}
            observed={@clock}
            account_control={@account_control}
            access_context={@access_context}
            session_lease={@session_lease}
            lab={@local_lab?}
          />
          <.how_to_bid :if={@show_how_to_bid?} id={"#{@id_prefix}how-to-bid"} />
        </aside>
        <div class="auction-layout__rest">
          <.ladder
            :if={@show_ladder?}
            id={"#{@id_prefix}ladder"}
            snapshot={@snap}
            draft={@draft_price}
            symbol={@rec.quote_token_symbol}
            token_symbol={@rec.token_symbol}
            bid_form={@bid_id}
          />
          <section
            :if={@chain == :base && @snap && @my_receipts.ok? && @my_receipts.result != []}
            id="auction-my-receipts"
            class="auction-next-card"
            aria-labelledby="auction-my-receipts-title"
          >
            <header class="auction-next-card__head">
              <h2 id="auction-my-receipts-title">Bid details</h2>
            </header>
            <.receipt
              :for={receipt <- @my_receipts.result}
              id={"auction-receipt-#{receipt.id}"}
              receipt={receipt}
              wallet={@wallet}
              symbol={@rec.quote_token_symbol}
              token_symbol={@rec.token_symbol}
              claim_block={@snap.blocks.claim}
            />
            <p :if={@receipts_left_out > 0} class="auction-next-note">
              Your {@receipts_read} newest bids. Look up an older one by its number below.
            </p>
          </section>
          <.check_bid
            :if={@snap}
            id={"#{@id_prefix}check-bid"}
            checked={@checked_bid}
            number={@check_number}
            wallet={@wallet}
            symbol={@rec.quote_token_symbol}
            token_symbol={@rec.token_symbol}
            claim_block={@snap.blocks.claim}
          />
          <.auction_activity
            :if={@show_activity?}
            id={"#{@id_prefix}activity"}
            bids={@history.result.bids}
            symbol={@rec.quote_token_symbol}
            block={@clock}
            start_block={@act_start}
            end_block={@act_end}
            chain={@chain}
            test_chain={@test_chain?}
          />
          <.about
            chain={@chain}
            id_prefix={@id_prefix}
            rec={@rec}
            grad_token={@grad_token}
            ended={@bidding_ended?}
            rate={@rate}
            connections={@connections}
            lab={@local_lab?}
            locked={@snap && @snap.stage.facts.liquidity_locked}
          />
        </div>
      </div>
      <.details chain={@chain} rec={@rec} rate={@rate} reading={@reading} />
    </article>
    <.page_states
      chain={@chain}
      dom_id={@dom_id}
      open?={@open?}
      page_status={@page_status}
      rec={@rec}
      launch_failed?={@launch_failed?}
      auction_addr={@auction_addr}
    />
    """
  end

  defp bid_aside(%{chain: :robinhood} = assigns) do
    ~H"""
    <.live_component
      module={RegentsWeb.Autolaunch.RobinhoodStockBidComponent}
      id={@bid_id}
      page={:auction}
      outbid_banner
      draft_marker
      auction={@auction_addr}
      launch={@rec}
      ended={RegentsWeb.Autolaunch.RobinhoodStockBidComponent.ended_copy(@rec)}
      token_symbol={@rec.token_symbol}
      stake_path={if @rec.state == :graduated, do: Paths.token_stake(@rec)}
      book={@book}
      supply={AsyncResult.ok(@rec.token_supply)}
      observed={@observed}
      authenticated={@account_control.kind == :signed_in}
      current_human_id={current_human_id(@access_context)}
      session_lease={@session_lease}
    />
    <.live_component
      :if={@rec.state == :ended}
      module={RegentsWeb.Autolaunch.FinishAuctionComponent}
      id="autolaunch-robinhood-finish"
      auction={@rec}
      observed={@observed}
      current_human_id={current_human_id(@access_context)}
      session_lease={@session_lease}
    />
    """
  end

  defp bid_aside(assigns) do
    ~H"""
    <section
      :if={Regents.Autolaunch.Prelaunch.read_only?() && !@ended}
      class="prelaunch-actions"
      aria-label="Bidding unavailable"
    >
      <h2>New bid</h2>
      <p>Bidding opens soon.</p>
      <Regent.Primitives.button disabled>Place a bid</Regent.Primitives.button>
    </section>
    <.live_component
      :if={!Regents.Autolaunch.Prelaunch.read_only?() && !@ended}
      module={RegentsWeb.Autolaunch.BidComponent}
      id={@bid_id}
      page={:auction}
      draft_marker
      auction={@rec}
      book={@book}
      authenticated={@account_control.kind == :signed_in}
      current_human_id={current_human_id(@access_context)}
      session_lease={@session_lease}
    />
    <section
      :if={bidding_open?(@ended) && @book.ok? && @my_positions != []}
      id="autolaunch-my-bids"
      class="bid-panel"
      aria-label="Your bids"
    >
      <h3>Your bids</h3>
      <ul role="list" class="bid-positions">
        <li :for={position <- @my_positions}>
          <.live_component
            module={RegentsWeb.Autolaunch.OutbidComponent}
            id={"autolaunch-position-#{position.id}"}
            position={position}
            book={@book}
            authenticated={@account_control.kind == :signed_in}
            current_human_id={current_human_id(@access_context)}
            session_lease={@session_lease}
          />
        </li>
      </ul>
    </section>
    <section :if={@ended} id="autolaunch-settlement" class="bid-panel" aria-label="Bidding has ended">
      <RegentsWeb.Autolaunch.Components.BidForm.title
        id="autolaunch-settlement"
        title="Bidding ended"
      />
      <p class="bid-ended">{ended_copy(@rec)}</p>
      <.live_component
        :if={!Regents.Autolaunch.Prelaunch.read_only?() && @rec.state not in [:graduated, :failed]}
        module={RegentsWeb.Autolaunch.FinishAuctionComponent}
        id="autolaunch-finish"
        auction={@rec}
        observed={@observed}
        current_human_id={current_human_id(@access_context)}
        session_lease={@session_lease}
      />
      <p :if={@account_control.kind != :signed_in} class="bid-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">Sign in to see your bids</Regent.Primitives.button>
      </p>
      <p
        :if={@account_control.kind == :signed_in && @my_positions == [] && !@positions_unread}
        class="bid-empty"
      >
        You placed no bids on this auction from your wallets.
      </p>
      <p :if={@account_control.kind == :signed_in && @positions_unread} class="bid-empty">
        Your bids could not be read just now. Reload the page to try again.
      </p>
      <.live_component
        :for={position <- @my_positions}
        module={RegentsWeb.Autolaunch.BidSettlementComponent}
        id={"autolaunch-settlement-#{position.id}"}
        position={position}
        authenticated={@account_control.kind == :signed_in}
        current_human_id={current_human_id(@access_context)}
        session_lease={@session_lease}
      />
    </section>
    <div :if={@lab} id="autolaunch-lab-position"></div>
    <.live_component
      :if={Regents.Autolaunch.Stocks.Faucet.available?() && @account_control.kind == :signed_in}
      module={RegentsWeb.Autolaunch.TestFundsComponent}
      id="autolaunch-test-funds"
      current_human_id={current_human_id(@access_context)}
      session_lease={@session_lease}
    />
    """
  end

  defp about(assigns) do
    ~H"""
    <section class="auction-info" aria-labelledby={"#{@id_prefix}info-title"}>
      <h2 id={"#{@id_prefix}info-title"} class="auction-info__title">About this token</h2>
      <.detail_card
        record={@rec}
        trade_path={@chain == :base && @grad_token && Paths.token(@rec)}
        status={if @chain == :base, do: settling_status(@rec, @ended)}
      >
        <:price_note>
          <UsdValue.usd amount={@rec.current_clearing_price} rate={@rate} per="per token" />
        </:price_note>
      </.detail_card>
      <.launch_trust
        auction={@rec}
        connections={@connections}
        token_path={
          if @chain == :robinhood,
            do: @rec.state == :graduated && Paths.token(@rec),
            else: @grad_token && Paths.token(@rec)
        }
        locked={@locked}
      />
      <p
        :if={@chain == :robinhood && @rec.state == :graduated}
        id="robinhood-token-link"
        class="autolaunch-live-market"
      >
        This auction launched.
        <.link navigate={Paths.token(@rec)}>Open {@rec.token_symbol}, its token, to trade and stake it</.link>
      </p>
      <.treasury_security
        :if={@chain == :base && @rec.kind == :agent && !@lab}
        report={report(@rec)}
        surface="auction-detail"
      />
      <aside
        :if={@chain == :base && @rec.kind == :agent && @lab}
        id="treasury-security-auction-detail"
        class="treasury-security"
        role="status"
      >
        <h3>Treasury security</h3>
        <p class="treasury-security--warning">
          Treasury verification is not available on this Base fork. Custody is unverified here.
        </p>
      </aside>
    </section>
    """
  end

  defp details(%{chain: :robinhood} = assigns) do
    ~H"""
    <.details_window id="robinhood-auction-details">
      <dl class="autolaunch-live-market" aria-label="Auction facts">
        <div>
          <dt>Bids are paid in</dt>
          <dd>
            <span class="ticker">USDG</span>, converted into
            <span class="ticker">{@rec.quote_token_symbol}</span>
            inside each bid
          </dd>
        </div>
        <div :if={@reading}>
          <dt>{raised_label(@rec)}</dt>
          <dd>
            <RegentsWeb.Autolaunch.TokenDisplay.price
              amount={@reading.market.currency_raised}
              unit={@rec.quote_token_symbol}
            />
            <UsdValue.usd amount={@reading.market.currency_raised} rate={@rate} />
          </dd>
        </div>
        <div>
          <dt>Auction address</dt>
          <dd>
            <Regent.Primitives.address
              id="robinhood-auction-address"
              address={@rec.auction_address}
              chain={if RobinhoodLab.test_chain?(), do: "test", else: "robinhood"}
            />
          </dd>
        </div>
      </dl>
    </.details_window>
    """
  end

  defp details(assigns) do
    ~H"""
    <.details_window id="auction-details">
      <.exact_price
        id="auction-exact-price"
        summary="Exact clearing price"
        amount={@rec.current_clearing_price}
        unit={@rec.quote_token_symbol}
      />
      <dl class="autolaunch-live-market" aria-label="Auction terms">
        <div>
          <dt>Bids are paid in</dt>
          <dd>
            <span class="ticker">{@rec.quote_token_symbol}</span>
            <span :if={@rec.quote_token_decimals}> · {@rec.quote_token_decimals} decimal places</span>
          </dd>
        </div>
        <div :if={@rec.quote_token_address}>
          <dt>Currency address</dt>
          <dd>
            <Regent.Primitives.address
              id="auction-currency-address"
              address={@rec.quote_token_address}
              chain={if Lab.test_chain?(), do: "test", else: "base"}
            />
          </dd>
        </div>
      </dl>
      <dl :if={@reading} class="autolaunch-live-market" aria-label="Latest reading">
        <div>
          <dt>Read at block</dt><dd>{@reading.read_block}</dd>
        </div>
        <div>
          <dt>{raised_label(@rec)}</dt>
          <dd>
            <RegentsWeb.Autolaunch.TokenDisplay.price
              amount={@reading.market.currency_raised}
              fallback="—"
            />
            <UsdValue.usd amount={@reading.market.currency_raised} rate={@rate} />
          </dd>
        </div>
        <div>
          <dt>Tokens remaining</dt>
          <dd>
            <RegentsWeb.Autolaunch.TokenDisplay.price
              amount={@reading.market.remaining_supply}
              fallback="—"
            />
          </dd>
        </div>
        <div>
          <dt>Claim block</dt><dd>{@reading.market.claim_block}</dd>
        </div>
      </dl>
      <Regent.Primitives.disclosure
        :if={@reading}
        id="auction-exact-market-amounts"
        summary="Exact market amounts"
      >
        <dl class="autolaunch-live-market">
          <div>
            <dt>{raised_label(@rec)}</dt><dd class="autolaunch-exact-value">
              {@reading.market.currency_raised}
            </dd>
          </div>
          <div>
            <dt>Tokens remaining</dt><dd class="autolaunch-exact-value">
              {@reading.market.remaining_supply}
            </dd>
          </div>
        </dl>
      </Regent.Primitives.disclosure>
    </.details_window>
    """
  end

  defp page_states(%{chain: :robinhood} = assigns) do
    ~H"""
    <section
      :if={!@open? || (!@rec && !@launch_failed?)}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction not found</h1>
      </Regent.Structure.section_bar>
      <p :if={!@open?}>Robinhood auctions are not open on this site yet.</p>
      <p :if={@open?}>No Robinhood auction exists at {@auction_addr}.</p>
      <.link navigate="/autolaunch/auctions">Return to Auctions</.link>
    </section>
    <section
      :if={@open? && !@rec && @launch_failed?}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
      role="alert"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This auction could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/auctions">Return to Auctions</.link>
    </section>
    """
  end

  defp page_states(assigns) do
    ~H"""
    <RegentsWeb.Autolaunch.Components.Loading.placeholder
      :if={@page_status == :loading}
      label="Reading the auction"
    />
    <section :if={@page_status == :empty} id={@dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction not found</h1>
      </Regent.Structure.section_bar>
      <p>This auction is no longer listed.</p>
      <.link navigate="/autolaunch/auctions" class="rg-button rg-button--primary">
        <span class="rg-button__label">Return to Auctions</span>
      </.link>
    </section>
    <section
      :if={@page_status == :error}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
      role="alert"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This auction could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/auctions">Return to Auctions</.link>
    </section>
    """
  end

  defp prepare_render(%{chain: :robinhood} = assigns) do
    launch = assigns[:launch]
    snap = if assigns.snapshot.ok?, do: assigns.snapshot.result
    stage = snap && snap.stage.stage

    assigns
    |> assign(
      ready?: assigns.open? && not is_nil(launch),
      dom_id: "autolaunch-robinhood-auction",
      id_prefix: "robinhood-auction-",
      rec: launch,
      grad_token: assigns.launched_token,
      rate: rh_usd_rate(assigns.usd_prices, launch),
      show_creator?: assigns.creator_connections.ok?,
      connections: assigns.creator_connections.ok? && assigns.creator_connections.result,
      bid_id: bid_form_id(:robinhood, assigns.auction),
      auction_addr: assigns.auction,
      banner_outbid: assigns.outbid,
      outbid_return_to: rh_outbid_return(assigns.outbid),
      snap: snap,
      snap_loading?: !assigns.snapshot.ok? && assigns.snapshot.loading,
      snap_failed?: !!assigns.snapshot.failed,
      bidding_ended?: false,
      show_how_to_bid?: stage in [:created, :open],
      show_ladder?: stage == :open,
      test_chain?: RobinhoodLab.test_chain?(),
      local_lab?: false,
      my_positions_val: [],
      positions_unread_val: false,
      page_status: nil
    )
    |> assign(rh_activity_assigns(assigns, launch))
  end

  defp prepare_render(assigns) do
    rec = page_record(assigns.page)
    ended? = bidding_ended?(rec, assigns.clock, assigns.reading)
    ob = if bidding_open?(ended?), do: base_outbid(assigns.my_positions, assigns.book)
    local_lab? = Lab.test_chain?()
    status = page_status(assigns.page, :error)

    assigns
    |> assign(
      ready?: status == :ready && not is_nil(rec),
      dom_id: "autolaunch-auction-detail",
      id_prefix: "auction-",
      rec: rec,
      grad_token: page_token(assigns.page),
      rate: assigns.usd_rate.result,
      show_creator?: true,
      connections: page_connections(assigns.page),
      bid_id: rec && bid_form_id(:base, rec.id),
      auction_addr: nil,
      banner_outbid: ob,
      outbid_return_to: base_outbid_return(ob, rec),
      snap: assigns.snapshot,
      snap_loading?: !assigns.snapshot && !assigns.snapshot_unread?,
      snap_failed?: assigns.snapshot_unread?,
      bidding_ended?: ended?,
      show_how_to_bid?: !ended?,
      show_ladder?: bidding_open?(ended?) && !!assigns.snapshot,
      test_chain?: local_lab?,
      local_lab?: local_lab?,
      my_positions_val: assigns.my_positions,
      positions_unread_val: assigns.positions_unread,
      page_status: status,
      receipts_read: @receipts_read,
      receipts_left_out: max(length(onchain_bids(assigns.my_positions)) - @receipts_read, 0)
    )
    |> assign(base_activity_assigns(assigns))
  end

  defp rh_outbid_return(%{graduated?: true, bid: bid}), do: bid
  defp rh_outbid_return(_), do: nil

  defp base_outbid_return(%{id: id}, %{minimum_reached: true}), do: "autolaunch-position-#{id}"
  defp base_outbid_return(_, _), do: nil

  defp rh_activity_assigns(%{clock: clock, history: %{ok?: true, result: res}}, %{
         start_block: s,
         end_block: e
       })
       when not is_nil(clock) and not is_nil(s) and not is_nil(e) and not is_nil(res),
       do: [show_activity?: true, act_start: s, act_end: e]

  defp rh_activity_assigns(_, launch),
    do: [
      show_activity?: false,
      act_start: launch && launch.start_block,
      act_end: launch && launch.end_block
    ]

  defp base_activity_assigns(%{
         clock: clock,
         reading: %{market: %{start_block: s, end_block: e}},
         history: %{ok?: true}
       })
       when not is_nil(clock),
       do: [show_activity?: true, act_start: s, act_end: e]

  defp base_activity_assigns(_), do: [show_activity?: false, act_start: nil, act_end: nil]

  defp bid_form_id(:robinhood, auction), do: "autolaunch-robinhood-bid-#{auction}"
  defp bid_form_id(:base, id), do: "autolaunch-bid-#{id}"

  defp check_bid_reader(%{chain: :robinhood, auction: address, launch: launch}, number) do
    fn ->
      with {:ok, bid_id} <- bid_number(number),
           {:ok, receipt} <- BidReceipt.robinhood(address, launch.quote_token_decimals, bid_id) do
        {:ok, %{checked_bid: receipt}}
      end
    end
  end

  defp check_bid_reader(%{record_id: id}, number) do
    fn ->
      with {:ok, bid_id} <- bid_number(number),
           {:ok, %Regents.Autolaunch.Auction{} = auction} <-
             Regents.Autolaunch.get_public_auction(id),
           {:ok, receipt} <- BidReceipt.base(auction, bid_id) do
        {:ok, %{checked_bid: receipt}}
      end
    end
  end

  defp assign_base_snapshot(%{assigns: %{reading: reading, page_reading: page}} = socket) do
    unread? = if reading, do: reading.degraded, else: ChainHead.stale?(socket.assigns.market_feed)
    snap = page && page.page

    socket
    |> assign(snapshot: snap, snapshot_unread?: unread?, book: book(snap, unread?))
    |> clock_snapshot()
  end

  defp clock_snapshot(%{assigns: %{snapshot: %{} = snap, clock: clock}} = socket)
       when is_integer(clock),
       do: assign(socket, :snapshot, %{snap | clock: clock})

  defp clock_snapshot(socket), do: socket
  defp finished?(%{stage: %{stage: stage}}), do: stage in [:pool_ready, :failed]
  defp finished?(_), do: false
  defp book(%{} = snap, _), do: AsyncResult.ok(AuctionSnapshot.book(snap))
  defp book(nil, true), do: AsyncResult.failed(AsyncResult.loading(), :unread)
  defp book(nil, false), do: AsyncResult.loading()

  defp load_receipts(socket) do
    bids = socket.assigns.my_positions |> onchain_bids() |> Enum.take(@receipts_read)

    read_for =
      {Enum.map(bids, &{&1.onchain_bid_id, &1.status, &1.exited_at, &1.claimed_at}),
       stage(socket)}

    socket = assign(socket, :wallet, signed_in_wallet(socket.assigns.access_context))

    if read_for == socket.assigns.receipts_for and !socket.assigns.my_receipts.failed do
      socket
    else
      socket
      |> assign(:receipts_for, read_for)
      |> fetch_receipts(Enum.map(bids, & &1.onchain_bid_id))
    end
  end

  defp fetch_receipts(socket, []), do: assign(socket, :my_receipts, AsyncResult.ok([]))

  defp fetch_receipts(socket, bids) do
    id = socket.assigns.record_id

    assign_async(socket, :my_receipts, fn ->
      with {:ok, %Regents.Autolaunch.Auction{} = auction} <-
             Regents.Autolaunch.get_public_auction(id),
           {:ok, receipts} <- read_receipts(auction, bids) do
        {:ok, %{my_receipts: receipts}}
      end
    end)
  end

  defp read_receipts(auction, bids) do
    Enum.reduce_while(bids, {:ok, []}, fn bid, {:ok, found} ->
      with {:ok, bid_id} <- bid_number(bid), {:ok, r} <- BidReceipt.base(auction, bid_id) do
        {:cont, {:ok, found ++ [r]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp onchain_bids(positions), do: Enum.reject(positions, &is_nil(&1.onchain_bid_id))
  defp stage(%{assigns: %{snapshot: %{stage: %{stage: stage}}}}), do: stage
  defp stage(_), do: nil

  defp bid_number(number) do
    case Integer.parse(String.trim(number)) do
      {bid_id, ""} when bid_id >= 0 -> {:ok, bid_id}
      _ -> {:error, :invalid_bid_number}
    end
  end

  defp load_initial_page(
         %{assigns: %{initial_auction: %{id: id} = auction, record_id: id}} = socket
       ) do
    socket
    |> assign(:initial_auction, nil)
    |> LiveListings.assign_initial(:page, fn -> load_auction_page_with_token(auction) end)
  end

  defp load_initial_page(socket), do: load_page(socket, reset: true)

  defp load_page(socket, reset: reset) do
    id = socket.assigns.record_id
    assign_async(socket, :page, fn -> load_auction_page_with_token(id) end, reset: reset)
  end

  defp load_history(%{assigns: %{chain: :robinhood, launch: launch}} = socket, reset: reset) do
    assign_async(
      socket,
      :history,
      fn ->
        with %{id: id} <- launch,
             {:ok, bids} <- Regents.Autolaunch.auction_bids(id, actor: nil),
             {:ok, points} <- Regents.Autolaunch.auction_price_points(id, actor: nil) do
          {:ok, %{history: %{bids: bids, points: points}}}
        else
          nil -> {:ok, %{history: nil}}
          error -> error
        end
      end,
      reset: reset
    )
  end

  defp load_history(socket, reset: reset) do
    id = socket.assigns.record_id

    read = fn ->
      with {:ok, bids} <- Regents.Autolaunch.auction_bids(id, actor: nil),
           {:ok, points} <- Regents.Autolaunch.auction_price_points(id, actor: nil) do
        {:ok, %{history: %{bids: bids, points: points}}}
      end
    end

    if reset,
      do: LiveListings.assign_initial(socket, :history, read),
      else: assign_async(socket, :history, read)
  end

  defp load_rh_launch(%{assigns: %{open?: false}} = socket),
    do: assign(socket, launch: nil, launch_failed?: false)

  defp load_rh_launch(socket) do
    socket = socket |> assign(:launch, nil) |> reload_rh_launch() |> load_history(reset: true)
    launch = socket.assigns.launch

    connections =
      case LiveListings.initial_read(fn ->
             {:ok, launch && connections_for(launch, creator_connections_for([launch]))}
           end) do
        {:ok, result} -> AsyncResult.ok(result)
        {:error, reason} -> AsyncResult.failed(AsyncResult.loading(), {:error, reason})
      end

    socket |> assign(:creator_connections, connections) |> load_rh_book(true)
  end

  defp reload_rh_launch(%{assigns: %{open?: false}} = socket), do: socket

  defp reload_rh_launch(socket) do
    case Regents.Autolaunch.get_robinhood_auction(socket.assigns.auction,
           actor: nil,
           load: [:fdv]
         ) do
      {:ok, launch} ->
        assign(socket,
          launch: launch,
          launch_failed?: false,
          launched_token: rh_launched_token(launch)
        )

      {:error, _} ->
        assign(socket, :launch_failed?, true)
    end
  end

  defp rh_launched_token(%{state: :graduated, token_address: addr}) when is_binary(addr) do
    case Regents.Autolaunch.get_robinhood_token(addr, actor: nil, load: [:market_cap]) do
      {:ok, %Regents.Autolaunch.Token{} = token} -> token
      _ -> nil
    end
  end

  defp rh_launched_token(_), do: nil

  defp load_rh_book(%{assigns: %{auction: nil}} = socket, _reset), do: socket

  defp load_rh_book(socket, reset) do
    auction = socket.assigns.auction

    assign_async(
      socket,
      :book,
      fn -> with {:ok, book} <- AuctionBook.robinhood(auction), do: {:ok, %{book: book}} end,
      reset: reset
    )
  end

  defp load_rh_snapshot(%{assigns: %{launch: %{} = launch, auction: address}} = socket, reset) do
    socket
    |> assign(:wallet, signed_in_wallet(socket.assigns.access_context))
    |> assign_async(:snapshot, fn -> rh_snapshot(address, launch) end, reset: reset)
  end

  defp load_rh_snapshot(socket, _reset), do: socket

  defp rh_snapshot(address, launch) do
    with {:ok, snap} <- AuctionSnapshot.robinhood(address) do
      pool =
        if launch.state == :graduated,
          do: RobinhoodPool.read(launch, history?: false),
          else: {:error, :not_graduated}

      stage =
        AuctionStage.read(
          launch.state,
          snap,
          String.to_integer(launch.required_currency_raised),
          pool
        )

      {:ok, %{snapshot: Map.put(snap, :stage, stage)}}
    end
  end

  defp load_usd_rate(socket) do
    id = socket.assigns.record_id

    UsdValue.assign_rate(socket, :usd_rate, :base, fn ->
      case Regents.Autolaunch.get_public_auction(id) do
        {:ok, %Regents.Autolaunch.Auction{} = auction} ->
          {:ok, %{usd_rate: UsdValue.rate(auction)}}

        _ ->
          {:error, :no_auction}
      end
    end)
  end

  defp assign_positions(%{assigns: %{access_context: context, record_id: id}} = socket) do
    with actor when not is_nil(actor) <- human_actor(context),
         {:ok, positions} <-
           Regents.Autolaunch.list_wallet_bid_positions(linked_wallets(context), actor: actor) do
      assign(socket,
        my_positions: Enum.filter(positions, &(&1.auction_id == id)),
        positions_unread: false
      )
    else
      nil -> assign(socket, my_positions: [], positions_unread: false)
      {:error, _} -> assign(socket, my_positions: [], positions_unread: true)
    end
  end

  defp bidding_open?(ended?), do: !Regents.Autolaunch.Prelaunch.read_only?() && !ended?

  defp base_outbid(positions, %{ok?: true, result: book}) do
    Enum.find(positions, fn
      %{status: :active, max_price: max_price, auction: %{quote_token_decimals: dec}} ->
        {:ok, q96} = Regents.Autolaunch.BidActions.price_q96(max_price, dec)
        AuctionBook.standing(q96, book) == :outbid

      _ ->
        false
    end)
  end

  defp base_outbid(_, _), do: nil

  defp rh_usd_rate(%{result: prices}, %{quote_token_symbol: symbol}),
    do: UsdValue.stock_rate(prices, symbol)

  defp rh_usd_rate(_, _), do: nil

  defp settling_status(%{state: :active}, true), do: "Waiting to finish"
  defp settling_status(_, _), do: nil

  defp bidding_ended?(%{state: s}, _, _) when s in [:ended, :graduated, :failed], do: true

  defp bidding_ended?(_, block, %{market: %{end_block: eb}}) when is_integer(block),
    do: block >= eb

  defp bidding_ended?(_, _, _), do: false

  defp ended_copy(%{state: :graduated, quote_token_symbol: s}),
    do:
      "The auction raised its minimum. Bidders can claim the tokens their bids bought and withdraw any unspent #{s}."

  defp ended_copy(%{state: :failed, quote_token_symbol: s}),
    do:
      "The auction did not raise its minimum. Every bidder can withdraw their whole bid in #{s}."

  defp ended_copy(%{minimum_reached: true, quote_token_symbol: s}),
    do:
      "Bidding has ended and the auction raised its minimum. Its trading pool opens once the auction is finished. Bidders can withdraw any unspent #{s} and, once claims open, claim the tokens their bids bought."

  defp ended_copy(%{quote_token_symbol: s}),
    do:
      "Bidding has ended. If the final count stays below the minimum, every bidder can withdraw their whole bid in #{s}; if it reached the minimum, the trading pool opens once the auction is finished."

  defp load_auction_page_with_token(auction_or_id) do
    with {:ok, %{page: page}} <- load_auction_page(auction_or_id),
         {:ok, record} <-
           if(page.record,
             do: Ash.load(page.record, [:fdv], actor: nil, reuse_values?: true),
             else: {:ok, nil}
           ) do
      {:ok, %{page: %{page | record: record} |> Map.put(:token, base_grad_token(record))}}
    end
  end

  defp base_grad_token(%{state: :graduated, id: id}) do
    case Regents.Autolaunch.get_public_token_by_auction(id, load: [:market_cap]) do
      {:ok, token} -> token
      _ -> nil
    end
  end

  defp base_grad_token(_), do: nil

  defp raised_label(%{state: :failed, quote_token_symbol: s}), do: "#{s} bid before refunds"
  defp raised_label(%{quote_token_symbol: s}), do: "#{s} raised"
  defp page_token(%{ok?: true, result: %{token: token}}), do: token
  defp page_token(_), do: nil

  defp rh_network_copy(true),
    do: "A Memestock auction on the Robinhood test network. Test assets have no real value."

  defp rh_network_copy(false), do: "A Memestock auction on Robinhood Chain."
end
