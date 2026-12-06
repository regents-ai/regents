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
  alias RegentsWeb.Autolaunch.{BidComponent, LabMarket, LiveListings, Paths, UsdValue}
  alias RegentsWeb.Autolaunch.Components.{CreatorLabel, ShareLaunch}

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

  def handle_params(%{"auction" => addr}, _uri, %{assigns: %{chain: :robinhood}} = socket),
    do: {:noreply, socket |> assign(:auction, addr) |> load_rh_launch() |> load_rh_snapshot(true)}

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

  def handle_event("retry", _, %{assigns: %{chain: :robinhood}} = s),
    do: {:noreply, s |> load_rh_launch() |> load_rh_snapshot(true)}

  def handle_event("retry", _, s), do: {:noreply, load_page(s, reset: true)}
  def handle_event("retry_history", _, s), do: {:noreply, load_history(s, reset: false)}
  def handle_event("retry_snapshot", _, s), do: {:noreply, load_rh_snapshot(s, false)}
  def handle_event("scrub_now", _, s), do: {:noreply, assign(s, :scrub_at, nil)}

  def handle_event("scrub", %{"checkpoint" => at}, socket) do
    case Integer.parse(at) do
      {at, ""} when at >= 0 -> {:noreply, assign(socket, :scrub_at, at)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("price_handle", %{"step" => step}, socket) do
    {snap, id} =
      if socket.assigns.chain == :robinhood,
        do:
          {if(socket.assigns.snapshot.ok?, do: socket.assigns.snapshot.result),
           bid_form_id(:robinhood, socket.assigns.auction)},
        else: {socket.assigns.snapshot, bid_form_id(:base, socket.assigns.record_id)}

    with %{} <- snap,
         {:ok, price} <- handle_price(snap, step),
         do: send_update(BidComponent, id: id, use_price: price)

    {:noreply, socket}
  end

  def handle_event("check_bid", %{"bid" => number}, socket) do
    socket = assign(socket, :check_number, number)

    case spend_page_read(socket) do
      :ok ->
        {:noreply,
         assign_async(socket, :checked_bid, check_bid_reader(socket.assigns, number), reset: true)}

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

  def handle_info(%{topic: "public:auction_page:" <> _, payload: page}, socket) do
    {:noreply,
     socket
     |> assign(:page_reading, LabMarket.newer(socket.assigns.page_reading, page))
     |> assign_base_snapshot()
     |> load_receipts()}
  end

  def handle_info(
        %{topic: "public:auction_market:" <> _, payload: r},
        %{assigns: %{chain: :robinhood}} = s
      ),
      do: {:noreply, assign(s, :reading, LabMarket.newer(s.assigns.reading, r))}

  def handle_info(%{topic: "public:auction_market:" <> _, payload: r}, s) do
    {:noreply,
     s
     |> assign(:reading, LabMarket.newer(s.assigns.reading, r))
     |> assign_base_snapshot()
     |> assign_positions()
     |> load_page(reset: false)
     |> load_history(reset: false)
     |> load_receipts()}
  end

  def handle_info({:autolaunch_listings_changed, id}, s),
    do: {:noreply, if(id == s.assigns.record_id, do: LiveListings.schedule(s), else: s)}

  def handle_info(:reread_listings, %{assigns: %{chain: :robinhood}} = s) do
    before = s.assigns.launch
    s = s |> LiveListings.taken() |> reload_rh_launch()

    {:noreply,
     if(match?({%{state: st}, %{state: st}}, {before, s.assigns.launch}),
       do: s,
       else: load_rh_snapshot(s, false)
     )}
  end

  def handle_info(:reread_listings, s),
    do:
      {:noreply,
       s
       |> LiveListings.taken()
       |> assign_positions()
       |> load_page(reset: false)
       |> load_history(reset: false)
       |> load_receipts()}

  def handle_info({:bid_settlement_changed, _}, s),
    do: {:noreply, s |> assign_positions() |> load_receipts()}

  def handle_info({:robinhood_outbid, o}, s), do: {:noreply, assign(s, :outbid, o)}
  def handle_info({:bid_draft_price, p}, s), do: {:noreply, assign(s, :draft_price, p)}

  def render(assigns) do
    assigns = prepare_render(assigns)

    ~H"""
    <article :if={@ready?} id={@dom_id} class="autolaunch-page auction-page auction-next">
      <header class="autolaunch-heading">
        <.link navigate={@list_path} class="market-back">← Auctions</.link>
        <Regent.Structure.section_bar>
          <h1 class="rg-section-bar__label">
            {@rec.title}<span :if={@chain == :robinhood && !same_name?(@rec.title, @rec.token_symbol)}> · {@rec.token_symbol}</span>
          </h1>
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
          >Try again</button>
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
      module={BidComponent}
      chain={:robinhood}
      id={@bid_id}
      page={:auction}
      outbid_banner
      draft_marker
      auction={@auction_addr}
      launch={@rec}
      ended={BidComponent.ended_copy(@rec)}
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
      module={BidComponent}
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
      <p class="bid-ended">{BidComponent.ended_copy(@rec, true)}</p>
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

  defp page_states(assigns) do
    rh? = assigns.chain == :robinhood

    not_found? =
      if rh?,
        do: !assigns.open? || (!assigns.rec && !assigns.launch_failed?),
        else: assigns.page_status == :empty

    error? =
      if rh?,
        do: assigns.open? && !assigns.rec && assigns.launch_failed?,
        else: assigns.page_status == :error

    assigns = assign(assigns, rh?: rh?, not_found?: not_found?, error?: error?)

    ~H"""
    <RegentsWeb.Autolaunch.Components.Loading.placeholder
      :if={!@rh? && @page_status == :loading}
      label="Reading the auction"
    />
    <section :if={@not_found?} id={@dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction not found</h1>
      </Regent.Structure.section_bar>
      <p :if={@rh? && !@open?}>Robinhood auctions are not open on this site yet.</p>
      <p :if={@rh? && @open?}>No Robinhood auction exists at {@auction_addr}.</p>
      <p :if={!@rh?}>This auction is no longer listed.</p>
      <.link navigate="/autolaunch/auctions" class={if !@rh?, do: "rg-button rg-button--primary"}>
        <span :if={!@rh?} class="rg-button__label">Return to Auctions</span>
        <span :if={@rh?}>Return to Auctions</span>
      </.link>
    </section>
    <section :if={@error?} id={@dom_id} class="autolaunch-page autolaunch-empty" role="alert">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This auction could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/auctions">Return to Auctions</.link>
    </section>
    """
  end

  defp prepare_render(%{chain: :robinhood} = a) do
    launch = a[:launch]
    snap = if a.snapshot.ok?, do: a.snapshot.result
    stage = snap && snap.stage.stage

    a
    |> assign(
      ready?: a.open? && not is_nil(launch),
      dom_id: "autolaunch-robinhood-auction",
      id_prefix: "robinhood-auction-",
      rec: launch,
      grad_token: a.launched_token,
      rate: rh_usd_rate(a.usd_prices, launch),
      show_creator?: a.creator_connections.ok?,
      connections: a.creator_connections.ok? && a.creator_connections.result,
      bid_id: bid_form_id(:robinhood, a.auction),
      auction_addr: a.auction,
      banner_outbid: a.outbid,
      outbid_return_to: if(match?(%{graduated?: true}, a.outbid), do: a.outbid.bid),
      snap: snap,
      snap_loading?: !a.snapshot.ok? && a.snapshot.loading,
      snap_failed?: !!a.snapshot.failed,
      bidding_ended?: false,
      show_how_to_bid?: stage in [:created, :open],
      show_ladder?: stage == :open,
      test_chain?: RobinhoodLab.test_chain?(),
      local_lab?: false,
      my_positions_val: [],
      positions_unread_val: false,
      page_status: nil
    )
    |> assign(rh_activity_assigns(a, launch))
  end

  defp prepare_render(a) do
    rec = page_record(a.page)
    ended? = bidding_ended?(rec, a.clock, a.reading)
    ob = if bidding_open?(ended?), do: base_outbid(a.my_positions, a.book)
    local_lab? = Lab.test_chain?()
    status = page_status(a.page, :error)

    a
    |> assign(
      ready?: status == :ready && not is_nil(rec),
      dom_id: "autolaunch-auction-detail",
      id_prefix: "auction-",
      rec: rec,
      grad_token: page_token(a.page),
      rate: a.usd_rate.result,
      show_creator?: true,
      connections: page_connections(a.page),
      bid_id: rec && bid_form_id(:base, rec.id),
      auction_addr: nil,
      banner_outbid: ob,
      outbid_return_to: if(ob && rec && rec.minimum_reached, do: "autolaunch-position-#{ob.id}"),
      snap: a.snapshot,
      snap_loading?: !a.snapshot && !a.snapshot_unread?,
      snap_failed?: a.snapshot_unread?,
      bidding_ended?: ended?,
      show_how_to_bid?: !ended?,
      show_ladder?: bidding_open?(ended?) && !!a.snapshot,
      test_chain?: local_lab?,
      local_lab?: local_lab?,
      my_positions_val: a.my_positions,
      positions_unread_val: a.positions_unread,
      page_status: status,
      receipts_read: @receipts_read,
      receipts_left_out: max(length(onchain_bids(a.my_positions)) - @receipts_read, 0)
    )
    |> assign(base_activity_assigns(a))
  end

  defp rh_activity_assigns(%{clock: c, history: %{ok?: true, result: r}}, %{
         start_block: s,
         end_block: e
       })
       when not is_nil(c) and not is_nil(s) and not is_nil(e) and not is_nil(r),
       do: [show_activity?: true, act_start: s, act_end: e]

  defp rh_activity_assigns(_, l),
    do: [show_activity?: false, act_start: l && l.start_block, act_end: l && l.end_block]

  defp base_activity_assigns(%{
         clock: c,
         reading: %{market: %{start_block: s, end_block: e}},
         history: %{ok?: true}
       })
       when not is_nil(c),
       do: [show_activity?: true, act_start: s, act_end: e]

  defp base_activity_assigns(_), do: [show_activity?: false, act_start: nil, act_end: nil]

  defp bid_form_id(:robinhood, a), do: "autolaunch-robinhood-bid-#{a}"
  defp bid_form_id(:base, id), do: "autolaunch-bid-#{id}"

  defp check_bid_reader(%{chain: :robinhood, auction: addr, launch: l}, num) do
    fn ->
      with {:ok, bid_id} <- bid_number(num),
           {:ok, receipt} <- BidReceipt.robinhood(addr, l.quote_token_decimals, bid_id),
           do: {:ok, %{checked_bid: receipt}}
    end
  end

  defp check_bid_reader(%{record_id: id}, num) do
    fn ->
      with {:ok, bid_id} <- bid_number(num),
           {:ok, %Regents.Autolaunch.Auction{} = a} <- Regents.Autolaunch.get_public_auction(id),
           {:ok, receipt} <- BidReceipt.base(a, bid_id),
           do: {:ok, %{checked_bid: receipt}}
    end
  end

  defp assign_base_snapshot(%{assigns: %{reading: r, page_reading: p}} = s) do
    unread? = if r, do: r.degraded, else: ChainHead.stale?(s.assigns.market_feed)
    snap = p && p.page

    s
    |> assign(snapshot: snap, snapshot_unread?: unread?, book: book(snap, unread?))
    |> clock_snapshot()
  end

  defp clock_snapshot(%{assigns: %{snapshot: %{} = snap, clock: c}} = s) when is_integer(c),
    do: assign(s, :snapshot, %{snap | clock: c})

  defp clock_snapshot(s), do: s
  defp finished?(%{stage: %{stage: st}}), do: st in [:pool_ready, :failed]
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

    if read_for == socket.assigns.receipts_for and !socket.assigns.my_receipts.failed,
      do: socket,
      else:
        socket
        |> assign(:receipts_for, read_for)
        |> fetch_receipts(Enum.map(bids, & &1.onchain_bid_id))
  end

  defp fetch_receipts(s, []), do: assign(s, :my_receipts, AsyncResult.ok([]))

  defp fetch_receipts(s, bids) do
    id = s.assigns.record_id

    assign_async(s, :my_receipts, fn ->
      with {:ok, %Regents.Autolaunch.Auction{} = a} <- Regents.Autolaunch.get_public_auction(id),
           {:ok, receipts} <- read_receipts(a, bids),
           do: {:ok, %{my_receipts: receipts}}
    end)
  end

  defp read_receipts(a, bids) do
    Enum.reduce_while(bids, {:ok, []}, fn bid, {:ok, found} ->
      with {:ok, bid_id} <- bid_number(bid), {:ok, r} <- BidReceipt.base(a, bid_id) do
        {:cont, {:ok, found ++ [r]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp onchain_bids(ps), do: Enum.reject(ps, &is_nil(&1.onchain_bid_id))
  defp stage(%{assigns: %{snapshot: %{stage: %{stage: st}}}}), do: st
  defp stage(_), do: nil

  defp bid_number(n) do
    case Integer.parse(String.trim(n)) do
      {id, ""} when id >= 0 -> {:ok, id}
      _ -> {:error, :invalid_bid_number}
    end
  end

  defp load_initial_page(%{assigns: %{initial_auction: %{id: id} = a, record_id: id}} = s),
    do:
      s
      |> assign(:initial_auction, nil)
      |> LiveListings.assign_initial(:page, fn -> load_auction_page_with_token(a) end)

  defp load_initial_page(s), do: load_page(s, reset: true)

  defp load_page(s, reset: reset) do
    id = s.assigns.record_id
    assign_async(s, :page, fn -> load_auction_page_with_token(id) end, reset: reset)
  end

  defp load_history(%{assigns: %{chain: :robinhood, launch: l}} = s, reset: reset) do
    assign_async(
      s,
      :history,
      fn -> if l, do: read_history(l.id), else: {:ok, %{history: nil}} end,
      reset: reset
    )
  end

  defp load_history(s, reset: reset) do
    id = s.assigns.record_id
    read = fn -> read_history(id) end

    if reset,
      do: LiveListings.assign_initial(s, :history, read),
      else: assign_async(s, :history, read)
  end

  defp read_history(id) do
    with {:ok, bids} <- Regents.Autolaunch.auction_bids(id, actor: nil),
         {:ok, points} <- Regents.Autolaunch.auction_price_points(id, actor: nil),
         do: {:ok, %{history: %{bids: bids, points: points}}}
  end

  defp load_rh_launch(%{assigns: %{open?: false}} = s),
    do: assign(s, launch: nil, launch_failed?: false)

  defp load_rh_launch(s) do
    s = s |> assign(:launch, nil) |> reload_rh_launch() |> load_history(reset: true)
    l = s.assigns.launch

    conns =
      case LiveListings.initial_read(fn ->
             {:ok, l && connections_for(l, creator_connections_for([l]))}
           end) do
        {:ok, r} -> AsyncResult.ok(r)
        {:error, r} -> AsyncResult.failed(AsyncResult.loading(), {:error, r})
      end

    s |> assign(:creator_connections, conns) |> load_rh_book(true)
  end

  defp reload_rh_launch(%{assigns: %{open?: false}} = s), do: s

  defp reload_rh_launch(s) do
    case Regents.Autolaunch.get_robinhood_auction(s.assigns.auction, actor: nil, load: [:fdv]) do
      {:ok, l} ->
        assign(s, launch: l, launch_failed?: false, launched_token: rh_launched_token(l))

      {:error, _} ->
        assign(s, :launch_failed?, true)
    end
  end

  defp rh_launched_token(%{state: :graduated, token_address: addr}) when is_binary(addr) do
    case Regents.Autolaunch.get_robinhood_token(addr, actor: nil, load: [:market_cap]) do
      {:ok, %Regents.Autolaunch.Token{} = t} -> t
      _ -> nil
    end
  end

  defp rh_launched_token(_), do: nil
  defp load_rh_book(%{assigns: %{auction: nil}} = s, _), do: s

  defp load_rh_book(s, reset) do
    a = s.assigns.auction

    assign_async(
      s,
      :book,
      fn -> with {:ok, book} <- AuctionBook.robinhood(a), do: {:ok, %{book: book}} end,
      reset: reset
    )
  end

  defp load_rh_snapshot(%{assigns: %{launch: %{} = l, auction: addr}} = s, reset),
    do:
      s
      |> assign(:wallet, signed_in_wallet(s.assigns.access_context))
      |> assign_async(:snapshot, fn -> rh_snapshot(addr, l) end, reset: reset)

  defp load_rh_snapshot(s, _), do: s

  defp rh_snapshot(addr, l) do
    with {:ok, snap} <- AuctionSnapshot.robinhood(addr) do
      pool =
        if l.state == :graduated,
          do: RobinhoodPool.read(l, history?: false),
          else: {:error, :not_graduated}

      stage =
        AuctionStage.read(l.state, snap, String.to_integer(l.required_currency_raised), pool)

      {:ok, %{snapshot: Map.put(snap, :stage, stage)}}
    end
  end

  defp load_usd_rate(s) do
    id = s.assigns.record_id

    UsdValue.assign_rate(s, :usd_rate, :base, fn ->
      case Regents.Autolaunch.get_public_auction(id) do
        {:ok, %Regents.Autolaunch.Auction{} = a} -> {:ok, %{usd_rate: UsdValue.rate(a)}}
        _ -> {:error, :no_auction}
      end
    end)
  end

  defp assign_positions(%{assigns: %{access_context: ctx, record_id: id}} = s) do
    with actor when not is_nil(actor) <- human_actor(ctx),
         {:ok, ps} <-
           Regents.Autolaunch.list_wallet_bid_positions(linked_wallets(ctx), actor: actor) do
      assign(s, my_positions: Enum.filter(ps, &(&1.auction_id == id)), positions_unread: false)
    else
      nil -> assign(s, my_positions: [], positions_unread: false)
      {:error, _} -> assign(s, my_positions: [], positions_unread: true)
    end
  end

  defp bidding_open?(ended?), do: !Regents.Autolaunch.Prelaunch.read_only?() && !ended?

  defp base_outbid(ps, %{ok?: true, result: book}) do
    Enum.find(ps, fn
      %{status: :active, max_price: max, auction: %{quote_token_decimals: dec}} ->
        {:ok, q96} = Regents.Autolaunch.BidActions.price_q96(max, dec)
        AuctionBook.standing(q96, book) == :outbid

      _ ->
        false
    end)
  end

  defp base_outbid(_, _), do: nil
  defp rh_usd_rate(%{result: ps}, %{quote_token_symbol: s}), do: UsdValue.stock_rate(ps, s)
  defp rh_usd_rate(_, _), do: nil
  defp settling_status(%{state: :active}, true), do: "Waiting to finish"
  defp settling_status(_, _), do: nil
  defp bidding_ended?(%{state: s}, _, _) when s in [:ended, :graduated, :failed], do: true
  defp bidding_ended?(_, b, %{market: %{end_block: eb}}) when is_integer(b), do: b >= eb
  defp bidding_ended?(_, _, _), do: false

  defp load_auction_page_with_token(a_or_id) do
    with {:ok, %{page: page}} <- load_auction_page(a_or_id),
         {:ok, rec} <-
           if(page.record,
             do: Ash.load(page.record, [:fdv], actor: nil, reuse_values?: true),
             else: {:ok, nil}
           ) do
      {:ok, %{page: %{page | record: rec} |> Map.put(:token, base_grad_token(rec))}}
    end
  end

  defp base_grad_token(%{state: :graduated, id: id}) do
    case Regents.Autolaunch.get_public_token_by_auction(id, load: [:market_cap]) do
      {:ok, t} -> t
      _ -> nil
    end
  end

  defp base_grad_token(_), do: nil
  defp raised_label(%{state: :failed, quote_token_symbol: s}), do: "#{s} bid before refunds"
  defp raised_label(%{quote_token_symbol: s}), do: "#{s} raised"
  defp page_token(%{ok?: true, result: %{token: t}}), do: t
  defp page_token(_), do: nil

  defp rh_network_copy(true),
    do: "A Memestock auction on the Robinhood test network. Test assets have no real value."

  defp rh_network_copy(false), do: "A Memestock auction on Robinhood Chain."
end
