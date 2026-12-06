defmodule RegentsWeb.Autolaunch.AuctionLive do
  @moduledoc false
  use RegentsWeb, :live_view
  import RegentsWeb.Autolaunch.Components.AuctionBook
  import RegentsWeb.Autolaunch.Components.AuctionNext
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
  alias RegentsWeb.Autolaunch.Components.{MarketCard, ShareDialog}

  @receipts_read 10
  @common_mount [draft_price: nil, scrub_at: nil, checked_bid: nil, check_number: ""]

  def mount(%{"chain" => :robinhood, "auction_id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign(@common_mount)
     |> assign(
       chain: :robinhood,
       open?: RobinhoodLab.configured?(),
       record_id: id,
       outbid: nil,
       launched_token: nil,
       reading: id |> LabMarket.reading() |> elem(0),
       clock: ChainHead.block("robinhood"),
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
     |> assign(@common_mount)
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
       robinhood_stale?: false,
       launch_failed?: false
     )
     |> LabMarket.subscribe_auction(id, feed)
     |> assign_base_snapshot()
     |> LiveListings.subscribe()}
  end

  def handle_params(%{"auction" => addr}, _uri, %{assigns: %{chain: :robinhood}} = s),
    do: {:noreply, s |> assign(:auction, addr) |> load_rh_launch() |> load_rh_snapshot(true)}

  def handle_params(%{"auction_id" => id}, _uri, s),
    do:
      {:noreply,
       s
       |> assign(:record_id, id)
       |> assign_positions()
       |> load_initial_page()
       |> load_receipts()
       |> load_history(reset: true)
       |> load_usd_rate()}

  def handle_event("retry", _, %{assigns: %{chain: :robinhood}} = s),
    do: {:noreply, s |> load_rh_launch() |> load_rh_snapshot(true)}

  def handle_event("retry", _, s), do: {:noreply, load_page(s, reset: true)}
  def handle_event("retry_history", _, s), do: {:noreply, load_history(s, reset: false)}
  def handle_event("retry_snapshot", _, s), do: {:noreply, load_rh_snapshot(s, false)}
  def handle_event("scrub_now", _, s), do: {:noreply, assign(s, :scrub_at, nil)}

  def handle_event("scrub", %{"checkpoint" => at}, s) do
    case Integer.parse(at) do
      {n, ""} when n >= 0 -> {:noreply, assign(s, :scrub_at, n)}
      _ -> {:noreply, s}
    end
  end

  def handle_event("price_handle", %{"step" => step}, s) do
    {snap, id} =
      if s.assigns.chain == :robinhood,
        do:
          {if(s.assigns.snapshot.ok?, do: s.assigns.snapshot.result),
           bid_form_id(:robinhood, s.assigns.auction)},
        else: {s.assigns.snapshot, bid_form_id(:base, s.assigns.record_id)}

    with %{} <- snap,
         {:ok, price} <- handle_price(snap, step),
         do: send_update(BidComponent, id: id, use_price: price)

    {:noreply, s}
  end

  def handle_event("check_bid", %{"bid" => num}, s) do
    s = assign(s, :check_number, num)

    case spend_page_read(s) do
      :ok ->
        {:noreply, assign_async(s, :checked_bid, check_bid_reader(s.assigns, num), reset: true)}

      :limited ->
        {:noreply,
         assign(s, :checked_bid, AsyncResult.failed(AsyncResult.loading(), {:error, :limited}))}
    end
  end

  def handle_info(
        {:shared_reading, {:chain_head, "robinhood"}},
        %{assigns: %{chain: :robinhood}} = s
      ) do
    s = LabMarket.robinhood_stale(s)
    clock = ChainHead.block("robinhood")

    if clock == s.assigns.clock,
      do: {:noreply, s},
      else:
        {:noreply,
         s
         |> assign(:clock, clock)
         |> reload_rh_launch()
         |> load_history(reset: false)
         |> load_rh_book(false)
         |> load_rh_snapshot(false)}
  end

  def handle_info({:shared_reading, {:chain_head, feed}}, s),
    do:
      {:noreply,
       if(finished?(s.assigns.snapshot),
         do: s,
         else: s |> assign(:clock, ChainHead.block(feed)) |> clock_snapshot() |> load_receipts()
       )}

  def handle_info(%{topic: "public:auction_page:" <> _, payload: page}, s),
    do:
      {:noreply,
       s
       |> assign(:page_reading, LabMarket.newer(s.assigns.page_reading, page))
       |> assign_base_snapshot()
       |> load_receipts()}

  def handle_info(
        %{topic: "public:auction_market:" <> _, payload: r},
        %{assigns: %{chain: :robinhood}} = s
      ),
      do: {:noreply, assign(s, :reading, LabMarket.newer(s.assigns.reading, r))}

  def handle_info(%{topic: "public:auction_market:" <> _, payload: r}, s),
    do:
      {:noreply,
       s
       |> assign(:reading, LabMarket.newer(s.assigns.reading, r))
       |> assign_base_snapshot()
       |> reload_base()}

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

  def handle_info(:reread_listings, s), do: {:noreply, s |> LiveListings.taken() |> reload_base()}

  def handle_info({:bid_settlement_changed, _}, s),
    do: {:noreply, s |> assign_positions() |> load_receipts()}

  def handle_info({:robinhood_outbid, o}, s), do: {:noreply, assign(s, :outbid, o)}
  def handle_info({:bid_draft_price, p}, s), do: {:noreply, assign(s, :draft_price, p)}

  defp reload_base(s),
    do:
      s
      |> assign_positions()
      |> load_page(reset: false)
      |> load_history(reset: false)
      |> load_receipts()

  def render(assigns) do
    assigns = assign(assigns, :v, build_view(assigns))

    ~H"""
    <article :if={@v.ready?} id={@v.dom_id} class="autolaunch-page auction-page auction-next">
      <header class="autolaunch-heading">
        <.link navigate={@list_path} class="market-back">← Auctions</.link>
        <Regent.Structure.section_bar>
          <h1 class="rg-section-bar__label">
            {@v.rec.title}<span :if={
              @chain == :robinhood && !same_name?(@v.rec.title, @v.rec.token_symbol)
            }> · {@v.rec.token_symbol}</span>
          </h1>
        </Regent.Structure.section_bar>
        <MarketCard.creator :if={@v.show_creator?} auction={@v.rec} connections={@v.conns} />
        <ShareDialog.share_launch
          id="share-launch"
          auction={@v.rec}
          account_control={@account_control}
        />
        <p :if={@chain == :robinhood}>{rh_network_copy(RobinhoodLab.test_chain?())}</p>
      </header>
      <.finished_auction
        :if={@v.rec.state == :graduated && @v.grad}
        auction={@v.rec}
        market_cap={@v.grad.market_cap}
        connections={@v.conns}
        rate={@v.rate}
      />
      <.outbid_banner :if={@v.ob} bid_form={@v.bid_id} return_to={@v.ob_ret} />
      <p :if={@chain == :robinhood && @robinhood_stale?} class="autolaunch-live-market" role="status">
        Robinhood could not be read just now, so this auction shows what was last read.
      </p>
      <p :if={@chain == :robinhood && @launch_failed?} class="autolaunch-live-market" role="status">
        This auction could not be read again just now, so it shows what was last read.
      </p>
      <section class="auction-next-overview" aria-label="Where this auction is">
        <.placeholder
          :if={@v.snap_loading?}
          shape={:figures}
          label="Reading the auction from the chain"
        />
        <p :if={@v.snap_failed?} class="auction-next-note" role="status">
          {if @v.snap,
            do: "The auction could not be read again just now, so this is the last reading.",
            else: "The auction could not be read from the chain just now."}
          <button
            :if={@chain == :robinhood}
            type="button"
            class="auction-next-link"
            phx-click="retry_snapshot"
          >Try again</button>
        </p>
        <.stage_rail :if={@v.snap} stage={@v.snap.stage.stage} facts={@v.snap.stage.facts} />
        <.figures
          :if={@v.snap}
          snapshot={@v.snap}
          auction={@v.rec}
          raised={if @chain == :base && @v.rec.kind == :agent, do: @v.snap.raised}
          symbol={@v.rec.quote_token_symbol}
          token_symbol={@v.rec.token_symbol}
          chain={@chain}
        />
      </section>
      <div class="auction-layout">
        <section class="auction-layout__chart" aria-label="Price and schedule">
          <.history_note history={@history} />
          <.filmstrip
            :if={@v.snap && @history.ok? && @history.result}
            id={"#{@v.pfx}film"}
            snapshot={@v.snap}
            points={@history.result.points}
            bids={@history.result.bids}
            draft={@draft_price}
            at={@scrub_at}
            symbol={@v.rec.quote_token_symbol}
            token_symbol={@v.rec.token_symbol}
          />
        </section>
        <aside class="auction-layout__bid" aria-label="Bid on this auction">
          <.bid_aside v={@v} />
          <.how_to_bid :if={@v.show_how?} id={"#{@v.pfx}how-to-bid"} />
        </aside>
        <div class="auction-layout__rest">
          <.ladder
            :if={@v.show_ladder?}
            id={"#{@v.pfx}ladder"}
            snapshot={@v.snap}
            draft={@draft_price}
            symbol={@v.rec.quote_token_symbol}
            token_symbol={@v.rec.token_symbol}
            bid_form={@v.bid_id}
          />
          <section
            :if={@chain == :base && @v.snap && @my_receipts.ok? && @my_receipts.result != []}
            id="auction-my-receipts"
            class="auction-next-card"
            aria-labelledby="auction-my-receipts-title"
          >
            <header class="auction-next-card__head">
              <h2 id="auction-my-receipts-title">Bid details</h2>
            </header>
            <.receipt
              :for={r <- @my_receipts.result}
              id={"auction-receipt-#{r.id}"}
              receipt={r}
              wallet={@wallet}
              symbol={@v.rec.quote_token_symbol}
              token_symbol={@v.rec.token_symbol}
              claim_block={@v.snap.blocks.claim}
            />
            <p :if={@v.left_out > 0} class="auction-next-note">
              Your {@v.reads_max} newest bids. Look up an older one by its number below.
            </p>
          </section>
          <.check_bid
            :if={@v.snap}
            id={"#{@v.pfx}check-bid"}
            checked={@checked_bid}
            number={@check_number}
            wallet={@wallet}
            symbol={@v.rec.quote_token_symbol}
            token_symbol={@v.rec.token_symbol}
            claim_block={@v.snap.blocks.claim}
          />
          <.auction_activity
            :if={@v.show_act?}
            id={"#{@v.pfx}activity"}
            bids={@history.result.bids}
            symbol={@v.rec.quote_token_symbol}
            block={@clock}
            start_block={@v.act_s}
            end_block={@v.act_e}
            chain={@chain}
            test_chain={@v.test_chain?}
          />
          <.about v={@v} />
        </div>
      </div>
      <.details v={@v} reading={@reading} />
    </article>
    <.page_states v={@v} open?={@open?} launch_failed?={@launch_failed?} />
    """
  end

  defp bid_aside(%{v: %{chain: :robinhood, rec: r} = v} = assigns) do
    w = v.w

    bid_c =
      Map.merge(w, %{
        module: BidComponent,
        chain: :robinhood,
        id: v.bid_id,
        page: :auction,
        outbid_banner: true,
        draft_marker: true,
        auction: v.addr,
        launch: r,
        ended: BidComponent.ended_copy(r),
        token_symbol: r.token_symbol,
        stake_path: if(r.state == :graduated, do: Paths.token_stake(r)),
        book: v.book,
        supply: AsyncResult.ok(r.token_supply),
        observed: v.clock
      })

    fin_c = %{
      module: RegentsWeb.Autolaunch.FinishAuctionComponent,
      id: "autolaunch-robinhood-finish",
      auction: r,
      observed: v.clock,
      current_human_id: w.current_human_id,
      session_lease: w.session_lease
    }

    assigns = assign(assigns, bid_c: bid_c, fin_c: fin_c)

    ~H"""
    <.live_component {@bid_c} />
    <.live_component :if={@v.rec.state == :ended} {@fin_c} />
    """
  end

  defp bid_aside(%{v: %{rec: r} = v} = assigns) do
    w = v.w
    ro? = Regents.Autolaunch.Prelaunch.read_only?()

    bid_c =
      Map.merge(w, %{
        module: BidComponent,
        id: v.bid_id,
        page: :auction,
        draft_marker: true,
        auction: r,
        book: v.book
      })

    fin_c = %{
      module: RegentsWeb.Autolaunch.FinishAuctionComponent,
      id: "autolaunch-finish",
      auction: r,
      observed: v.clock,
      current_human_id: w.current_human_id,
      session_lease: w.session_lease
    }

    faucet_c = %{
      module: RegentsWeb.Autolaunch.TestFundsComponent,
      id: "autolaunch-test-funds",
      current_human_id: w.current_human_id,
      session_lease: w.session_lease
    }

    assigns =
      assign(assigns,
        ro?: ro?,
        bid_c: bid_c,
        fin_c: fin_c,
        faucet_c: faucet_c,
        signed?: w.authenticated
      )

    ~H"""
    <section :if={@ro? && !@v.ended?} class="prelaunch-actions" aria-label="Bidding unavailable">
      <h2>New bid</h2><p>Bidding opens soon.</p><Regent.Primitives.button disabled>Place a bid</Regent.Primitives.button>
    </section>
    <.live_component :if={!@ro? && !@v.ended?} {@bid_c} />
    <section
      :if={bidding_open?(@v.ended?) && @v.book.ok? && @v.my_pos != []}
      id="autolaunch-my-bids"
      class="bid-panel"
      aria-label="Your bids"
    >
      <h3>Your bids</h3>
      <ul role="list" class="bid-positions">
        <li :for={p <- @v.my_pos}>
          <.live_component {Map.merge(@v.w, %{module: RegentsWeb.Autolaunch.OutbidComponent, id: "autolaunch-position-#{p.id}", position: p, book: @v.book})} />
        </li>
      </ul>
    </section>
    <section
      :if={@v.ended?}
      id="autolaunch-settlement"
      class="bid-panel"
      aria-label="Bidding has ended"
    >
      <RegentsWeb.Autolaunch.Components.BidForm.title
        id="autolaunch-settlement"
        title="Bidding ended"
      />
      <p class="bid-ended">{BidComponent.ended_copy(@v.rec, true)}</p>
      <.live_component :if={!@ro? && @v.rec.state not in [:graduated, :failed]} {@fin_c} />
      <p :if={!@signed?} class="bid-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">Sign in to see your bids</Regent.Primitives.button>
      </p>
      <p :if={@signed? && @v.my_pos == [] && !@v.pos_unread?} class="bid-empty">
        You placed no bids on this auction from your wallets.
      </p>
      <p :if={@signed? && @v.pos_unread?} class="bid-empty">
        Your bids could not be read just now. Reload the page to try again.
      </p>
      <.live_component
        :for={p <- @v.my_pos}
        {Map.merge(@v.w, %{module: RegentsWeb.Autolaunch.BidSettlementComponent, id: "autolaunch-settlement-#{p.id}", position: p})}
      />
    </section>
    <div :if={@v.lab?} id="autolaunch-lab-position"></div>
    <.live_component :if={Regents.Autolaunch.Stocks.Faucet.available?() && @signed?} {@faucet_c} />
    """
  end

  defp about(assigns) do
    ~H"""
    <section class="auction-info" aria-labelledby={"#{@v.pfx}info-title"}>
      <h2 id={"#{@v.pfx}info-title"} class="auction-info__title">About this token</h2>
      <.detail_card
        record={@v.rec}
        trade_path={@v.chain == :base && @v.grad && Paths.token(@v.rec)}
        status={if @v.chain == :base, do: settling_status(@v.rec, @v.ended?)}
      >
        <:price_note>
          <UsdValue.usd amount={@v.rec.current_clearing_price} rate={@v.rate} per="per token" />
        </:price_note>
      </.detail_card>
      <.launch_trust
        auction={@v.rec}
        connections={@v.conns}
        token_path={
          if @v.chain == :robinhood,
            do: @v.rec.state == :graduated && Paths.token(@v.rec),
            else: @v.grad && Paths.token(@v.rec)
        }
        locked={@v.snap && @v.snap.stage.facts.liquidity_locked}
      />
      <p
        :if={@v.chain == :robinhood && @v.rec.state == :graduated}
        id="robinhood-token-link"
        class="autolaunch-live-market"
      >
        This auction launched.
        <.link navigate={Paths.token(@v.rec)}>Open {@v.rec.token_symbol}, its token, to trade and stake it</.link>
      </p>
      <.treasury_security
        :if={@v.chain == :base && @v.rec.kind == :agent && !@v.lab?}
        report={report(@v.rec)}
        surface="auction-detail"
      />
      <aside
        :if={@v.chain == :base && @v.rec.kind == :agent && @v.lab?}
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

  defp details(%{v: %{chain: :robinhood, rec: r}} = assigns) do
    assigns = assign(assigns, :r, r)

    ~H"""
    <.details_window id="robinhood-auction-details">
      <dl class="autolaunch-live-market" aria-label="Auction facts">
        <div>
          <dt>Bids are paid in</dt><dd>
            <span class="ticker">USDG</span>, converted into
            <span class="ticker">{@r.quote_token_symbol}</span>
            inside each bid
          </dd>
        </div>
        <div :if={@reading}>
          <dt>{raised_label(@r)}</dt>
          <dd>
            <RegentsWeb.Autolaunch.TokenDisplay.price
              amount={@reading.market.currency_raised}
              unit={@r.quote_token_symbol}
            />
            <UsdValue.usd amount={@reading.market.currency_raised} rate={@v.rate} />
          </dd>
        </div>
        <div>
          <dt>Auction address</dt>
          <dd>
            <Regent.Primitives.address
              id="robinhood-auction-address"
              address={@r.auction_address}
              chain={if RobinhoodLab.test_chain?(), do: "test", else: "robinhood"}
            />
          </dd>
        </div>
      </dl>
    </.details_window>
    """
  end

  defp details(%{v: %{rec: r}} = assigns) do
    assigns = assign(assigns, :r, r)

    ~H"""
    <.details_window id="auction-details">
      <.exact_price
        id="auction-exact-price"
        summary="Exact clearing price"
        amount={@r.current_clearing_price}
        unit={@r.quote_token_symbol}
      />
      <dl class="autolaunch-live-market" aria-label="Auction terms">
        <div>
          <dt>Bids are paid in</dt>
          <dd>
            <span class="ticker">{@r.quote_token_symbol}</span><span :if={@r.quote_token_decimals}> · {@r.quote_token_decimals} decimal places</span>
          </dd>
        </div>
        <div :if={@r.quote_token_address}>
          <dt>Currency address</dt>
          <dd>
            <Regent.Primitives.address
              id="auction-currency-address"
              address={@r.quote_token_address}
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
          <dt>{raised_label(@r)}</dt>
          <dd>
            <RegentsWeb.Autolaunch.TokenDisplay.price
              amount={@reading.market.currency_raised}
              fallback="—"
            />
            <UsdValue.usd amount={@reading.market.currency_raised} rate={@v.rate} />
          </dd>
        </div>
        <div>
          <dt>Tokens remaining</dt><dd>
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
            <dt>{raised_label(@r)}</dt><dd class="autolaunch-exact-value">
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

  defp page_states(%{v: v} = assigns) do
    rh? = v.chain == :robinhood

    nf? =
      if rh?,
        do: !assigns.open? || (!v.rec && !assigns.launch_failed?),
        else: v.page_status == :empty

    err? =
      if rh?, do: assigns.open? && !v.rec && assigns.launch_failed?, else: v.page_status == :error

    assigns = assign(assigns, rh?: rh?, nf?: nf?, err?: err?)

    ~H"""
    <.placeholder :if={!@rh? && @v.page_status == :loading} label="Reading the auction" />
    <section :if={@nf?} id={@v.dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction not found</h1>
      </Regent.Structure.section_bar>
      <p :if={@rh? && !@open?}>Robinhood auctions are not open on this site yet.</p>
      <p :if={@rh? && @open?}>No Robinhood auction exists at {@v.addr}.</p>
      <p :if={!@rh?}>This auction is no longer listed.</p>
      <.link navigate="/autolaunch/auctions" class={if !@rh?, do: "rg-button rg-button--primary"}>
        <span :if={!@rh?} class="rg-button__label">Return to Auctions</span><span :if={@rh?}>Return to Auctions</span>
      </.link>
    </section>
    <section :if={@err?} id={@v.dom_id} class="autolaunch-page autolaunch-empty" role="alert">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Auction unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This auction could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/auctions">Return to Auctions</.link>
    </section>
    """
  end

  defp wallet_ctx(a),
    do: %{
      authenticated: a.account_control.kind == :signed_in,
      current_human_id: current_human_id(a.access_context),
      session_lease: a.session_lease
    }

  defp build_view(%{chain: :robinhood} = a) do
    l = a[:launch]
    snap = if a.snapshot.ok?, do: a.snapshot.result
    st = snap && snap.stage.stage
    {show_act?, act_s, act_e} = rh_activity(a, l)

    %{
      chain: :robinhood,
      w: wallet_ctx(a),
      book: a.book,
      clock: a.clock,
      ready?: a.open? && not is_nil(l),
      dom_id: "autolaunch-robinhood-auction",
      pfx: "robinhood-auction-",
      rec: l,
      grad: a.launched_token,
      rate: rh_usd_rate(a.usd_prices, l),
      show_creator?: a.creator_connections.ok?,
      conns: a.creator_connections.ok? && a.creator_connections.result,
      bid_id: bid_form_id(:robinhood, a.auction),
      addr: a.auction,
      ob: a.outbid,
      ob_ret: if(match?(%{graduated?: true}, a.outbid), do: a.outbid.bid),
      snap: snap,
      snap_loading?: !a.snapshot.ok? && a.snapshot.loading,
      snap_failed?: !!a.snapshot.failed,
      ended?: false,
      show_how?: st in [:created, :open],
      show_ladder?: st == :open,
      test_chain?: RobinhoodLab.test_chain?(),
      lab?: false,
      my_pos: [],
      pos_unread?: false,
      page_status: nil,
      reads_max: @receipts_read,
      left_out: 0,
      show_act?: show_act?,
      act_s: act_s,
      act_e: act_e
    }
  end

  defp build_view(a) do
    rec = page_record(a.page)
    ended? = bidding_ended?(rec, a.clock, a.reading)
    ob = if bidding_open?(ended?), do: base_outbid(a.my_positions, a.book)
    lab? = Lab.test_chain?()
    status = page_status(a.page, :error)
    {show_act?, act_s, act_e} = base_activity(a)

    %{
      chain: :base,
      w: wallet_ctx(a),
      book: a.book,
      clock: a.clock,
      ready?: status == :ready && not is_nil(rec),
      dom_id: "autolaunch-auction-detail",
      pfx: "auction-",
      rec: rec,
      grad: page_token(a.page),
      rate: a.usd_rate.result,
      show_creator?: true,
      conns: page_connections(a.page),
      bid_id: rec && bid_form_id(:base, rec.id),
      addr: nil,
      ob: ob,
      ob_ret: if(ob && rec && rec.minimum_reached, do: "autolaunch-position-#{ob.id}"),
      snap: a.snapshot,
      snap_loading?: !a.snapshot && !a.snapshot_unread?,
      snap_failed?: a.snapshot_unread?,
      ended?: ended?,
      show_how?: !ended?,
      show_ladder?: bidding_open?(ended?) && !!a.snapshot,
      test_chain?: lab?,
      lab?: lab?,
      my_pos: a.my_positions,
      pos_unread?: a.positions_unread,
      page_status: status,
      reads_max: @receipts_read,
      left_out: max(length(onchain_bids(a.my_positions)) - @receipts_read, 0),
      show_act?: show_act?,
      act_s: act_s,
      act_e: act_e
    }
  end

  defp rh_activity(%{clock: c, history: %{ok?: true, result: r}}, %{start_block: s, end_block: e})
       when not is_nil(c) and not is_nil(s) and not is_nil(e) and not is_nil(r),
       do: {true, s, e}

  defp rh_activity(_, l), do: {false, l && l.start_block, l && l.end_block}

  defp base_activity(%{
         clock: c,
         reading: %{market: %{start_block: s, end_block: e}},
         history: %{ok?: true}
       })
       when not is_nil(c),
       do: {true, s, e}

  defp base_activity(_), do: {false, nil, nil}
  defp bid_form_id(:robinhood, a), do: "autolaunch-robinhood-bid-#{a}"
  defp bid_form_id(:base, id), do: "autolaunch-bid-#{id}"

  defp check_bid_reader(%{chain: :robinhood, auction: addr, launch: l}, num) do
    fn ->
      with {:ok, id} <- bid_number(num),
           {:ok, r} <- BidReceipt.robinhood(addr, l.quote_token_decimals, id),
           do: {:ok, %{checked_bid: r}}
    end
  end

  defp check_bid_reader(%{record_id: id}, num) do
    fn ->
      with {:ok, bid_id} <- bid_number(num),
           {:ok, %Regents.Autolaunch.Auction{} = a} <- Regents.Autolaunch.get_public_auction(id),
           {:ok, r} <- BidReceipt.base(a, bid_id),
           do: {:ok, %{checked_bid: r}}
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

  defp load_receipts(s) do
    bids = s.assigns.my_positions |> onchain_bids() |> Enum.take(@receipts_read)
    key = {Enum.map(bids, &{&1.onchain_bid_id, &1.status, &1.exited_at, &1.claimed_at}), stage(s)}
    s = assign(s, :wallet, signed_in_wallet(s.assigns.access_context))

    if key == s.assigns.receipts_for and !s.assigns.my_receipts.failed,
      do: s,
      else: s |> assign(:receipts_for, key) |> fetch_receipts(Enum.map(bids, & &1.onchain_bid_id))
  end

  defp fetch_receipts(s, []), do: assign(s, :my_receipts, AsyncResult.ok([]))

  defp fetch_receipts(s, bids) do
    id = s.assigns.record_id

    assign_async(s, :my_receipts, fn ->
      with {:ok, %Regents.Autolaunch.Auction{} = a} <- Regents.Autolaunch.get_public_auction(id),
           {:ok, rs} <- read_receipts(a, bids),
           do: {:ok, %{my_receipts: rs}}
    end)
  end

  defp read_receipts(a, bids) do
    Enum.reduce_while(bids, {:ok, []}, fn bid, {:ok, found} ->
      with {:ok, id} <- bid_number(bid), {:ok, r} <- BidReceipt.base(a, id) do
        {:cont, {:ok, found ++ [r]}}
      else
        err -> {:halt, err}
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

  defp load_history(%{assigns: %{chain: :robinhood, launch: l}} = s, reset: reset),
    do:
      assign_async(
        s,
        :history,
        fn -> if l, do: read_history(l.id), else: {:ok, %{history: nil}} end,
        reset: reset
      )

  defp load_history(s, reset: reset) do
    id = s.assigns.record_id
    read = fn -> read_history(id) end

    if reset,
      do: LiveListings.assign_initial(s, :history, read),
      else: assign_async(s, :history, read)
  end

  defp read_history(id) do
    with {:ok, bids} <- Regents.Autolaunch.auction_bids(id, actor: nil),
         {:ok, pts} <- Regents.Autolaunch.auction_price_points(id, actor: nil),
         do: {:ok, %{history: %{bids: bids, points: pts}}}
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
      fn -> with {:ok, b} <- AuctionBook.robinhood(a), do: {:ok, %{book: b}} end,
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
    with {:ok, %{page: p}} <- load_auction_page(a_or_id),
         {:ok, rec} <-
           if(p.record,
             do: Ash.load(p.record, [:fdv], actor: nil, reuse_values?: true),
             else: {:ok, nil}
           ) do
      {:ok, %{page: %{p | record: rec} |> Map.put(:token, base_grad_token(rec))}}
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

defmodule RegentsWeb.Autolaunch.FinishAuctionComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.FinishActions
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.OnchainSteps

  @impl true
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        signer: nil,
        mismatch: nil,
        launch: nil,
        unread: false
      )

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    seen = Map.fetch(socket.assigns, :observed)
    s = socket |> assign(assigns) |> OnchainSteps.adopt() |> followed()
    {:ok, if(read_again?(seen, s.assigns), do: read(s), else: s)}
  end

  defp read_again?(:error, _), do: true
  defp read_again?({:ok, seen}, %{observed: seen}), do: false
  defp read_again?(_, %{unread: true}), do: true
  defp read_again?(_, %{launch: l}), do: match?(%{blocked: :finish_not_open}, l)
  defp take_account(s, acc), do: OnchainSteps.take_account(s, acc, &followed/1)

  defp followed(s) do
    signer = OnchainSteps.signer(s)
    s = OnchainSteps.assign_mismatch(s)
    if signer == s.assigns.signer, do: s, else: s |> assign(signer: signer) |> reviewed()
  end

  @impl true
  def render(assigns) do
    step = step(assigns)
    blocked = blocked(assigns.launch)
    chain = chain_name(assigns)
    steps = if step && !blocked, do: [step], else: []

    assigns =
      assign(assigns,
        steps: steps,
        next: next_step(step, blocked),
        blocked: blocked,
        chain: chain,
        prog: progress(step, chain)
      )

    ~H"""
    <section
      id={@id}
      class="finish-auction"
      phx-hook="OnchainSteps"
      data-onchain-prepare
      aria-label="Finish this auction"
    >
      <h3>Finish this auction</h3>
      <p class="finish-auction__about">
        Finishing opens the pool, or opens refunds if the minimum wasn't met. Anyone can do it for the network fee.
      </p>
      <p class="finish-auction__line" role="status" aria-live="polite">
        {line(@blocked, @prog, @unread, @launch)}
      </p>
      <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
      <SwapForm.wallet_step
        id={@id <> "-sender"}
        next_step={@next}
        steps={@steps}
        reverted={reverted(@steps)}
        signer={@review && @review.signer}
        chain_name={@chain}
        mismatch={@mismatch}
        check_event="check_again"
        target={@myself}
      />
      <Regent.Primitives.button type="button" class="token-swap__submit" disabled hidden={!@blocked}>Finish auction</Regent.Primitives.button>
    </section>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", p, s),
    do: {:noreply, s |> OnchainSteps.take_active(p) |> followed()}

  def handle_event("prepare_and_send", %{"form" => _}, s) do
    s = read_now(s)

    if match?(%{review: %{}, launch: %{blocked: nil}}, s.assigns),
      do: {:reply, %{review: s.assigns.review, send: "finish"}, s},
      else: {:reply, %{}, s}
  end

  def handle_event("step_sent", p, s), do: {:noreply, OnchainSteps.sent(s, p)}

  def handle_event("step_failed", p, s),
    do: {:noreply, OnchainSteps.failed(s, p, :finish_auction, chain_name(s.assigns))}

  def handle_event("check_again", %{"hash" => h}, s) when is_binary(h),
    do: {:noreply, OnchainSteps.check_again(s, h)}

  @impl true
  def handle_async(:launch, {:ok, r}, s), do: {:noreply, took(s, r)}
  def handle_async(:launch, {:exit, _}, s), do: {:noreply, assign(s, unread: true)}

  def handle_async({:onchain_step, h}, r, s),
    do: {:noreply, OnchainSteps.checked(s, h, r, &reread/2, &reread/2)}

  defp read(s) do
    a = s.assigns.auction
    start_async(s, :launch, fn -> FinishActions.read(a) end)
  end

  defp reread(s, _), do: read(s)

  defp read_now(%{assigns: %{launch: %{blocked: :finish_not_open}}} = s),
    do: took(s, FinishActions.read(s.assigns.auction))

  defp read_now(%{assigns: %{launch: l}} = s) when is_map(l) or l == :no_launch, do: s
  defp read_now(s), do: took(s, FinishActions.read(s.assigns.auction))
  defp took(s, {:ok, l}), do: s |> assign(launch: l, unread: false) |> reviewed()

  defp took(s, {:error, :launch_not_found}),
    do: s |> assign(launch: :no_launch, unread: false) |> reviewed()

  defp took(s, {:error, :chain_unavailable}), do: assign(s, unread: true)

  defp reviewed(%{assigns: %{signer: sig, launch: %{chain: c, steps: st}}} = s)
       when is_binary(sig),
       do: OnchainSteps.put_review(s, Review.new(s.assigns.id, sig, c, st))

  defp reviewed(s), do: OnchainSteps.put_review(s, nil)

  defp step(%{review: %{} = r, presses: p}),
    do: OnchainSteps.step(p, r, "finish", "Finish auction")

  defp step(_), do: nil
  defp next_step(_, b) when is_binary(b), do: nil
  defp next_step(nil, nil), do: %{name: "finish", label: "Finish auction"}
  defp next_step(%{state: s} = st, nil) when s in [:ready, :reverted, :other], do: st
  defp next_step(_, nil), do: nil

  defp blocked(%{blocked: :finish_not_open, migration_block: b}),
    do: "Finishing opens at block #{b}."

  defp blocked(%{blocked: :auction_finished}),
    do: "This auction is finished. The page shows the result shortly."

  defp blocked(:no_launch), do: "This auction has no launch to finish."
  defp blocked(_), do: nil
  defp progress(%{state: :sent}, _), do: "Finishing the auction…"

  defp progress(%{state: :stalled}, c),
    do: "#{c} has not confirmed this yet. Check again, or look in your wallet activity."

  defp progress(%{state: :other}, _),
    do:
      "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

  defp progress(%{state: :done}, _), do: "Finished. The page shows the result shortly."
  defp progress(_, _), do: nil
  defp line(b, _, _, _) when is_binary(b), do: b
  defp line(nil, p, _, _) when is_binary(p), do: p
  defp line(nil, nil, true, _), do: "The auction could not be read just now."
  defp line(nil, nil, false, nil), do: "Reading the auction…"
  defp line(nil, nil, false, _), do: "Ready to finish."

  defp reverted(steps),
    do:
      if(Enum.any?(steps, &(&1.state == :reverted)),
        do: "That did not go through. Only the network fee was spent. Press again."
      )

  defp chain_name(%{launch: %{chain: %{name: n}}}), do: n
  defp chain_name(%{auction: %{chain_id: cid}}), do: Client.network_name(cid)
end

defmodule RegentsWeb.Autolaunch.OutbidComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  import RegentsWeb.Autolaunch.Components.AuctionBook, only: [outbid_status: 1, standing_label: 1]
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [display_status: 1]
  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.AuctionBook
  alias RegentsWeb.Autolaunch.TokenDisplay

  @impl true
  def update(assigns, s),
    do: {:ok, s |> assign(assigns) |> assign_new(:open, fn -> nil end) |> assign_book()}

  @impl true
  def render(assigns) do
    a = assigns.position.auction
    st = standing(assigns.position, a, assigns.book)

    w = %{
      authenticated: assigns.authenticated,
      current_human_id: assigns.current_human_id,
      session_lease: assigns.session_lease
    }

    early_c =
      if st in [:outbid, :sharing],
        do:
          Map.merge(w, %{
            module: RegentsWeb.Autolaunch.BidSettlementComponent,
            id: "#{assigns.id}-early",
            position: assigns.position,
            early: true,
            recheck: assigns.book.result.block
          })

    bid_c =
      if assigns.open,
        do:
          Map.merge(w, %{
            module: RegentsWeb.Autolaunch.BidComponent,
            id: "#{assigns.id}-bid",
            page: :auction,
            auction: a,
            book: assigns.book,
            heading: if(assigns.open == :raise, do: "Higher bid", else: "Extra bid"),
            preset_amount: if(assigns.open == :raise, do: assigns.position.amount),
            preset_limit: if(assigns.open == :add, do: assigns.position.max_price)
          })

    assigns = assign(assigns, a: a, st: st, early_c: early_c, bid_c: bid_c)

    ~H"""
    <article id={@id} class="bid-position">
      <p class="bid-position__terms">
        Bid #{@position.onchain_bid_id} ·
        <TokenDisplay.price amount={@position.amount} unit={@a.quote_token_symbol} /> up to
        <TokenDisplay.price amount={@position.max_price} unit={"#{@a.quote_token_symbol} per token"} />
      </p>
      <p :if={@st == :settled} class="bid-position__status">
        <Regent.Primitives.status tone="neutral">
          {settled_label(@position.status)}
        </Regent.Primitives.status>
      </p>
      <p :if={@st in [:in, :sharing]} class="bid-position__status">
        <Regent.Primitives.status tone={if @st == :in, do: "success", else: "warning"}>
          {standing_label(@st)}
        </Regent.Primitives.status>
      </p>
      <.outbid_status :if={@st == :outbid} price={@book.result.clearing} unit={@a.quote_token_symbol} />
      <.live_component :if={@early_c} {@early_c} />
      <Regent.Primitives.button
        :if={!@open && @st in [:outbid, :in, :sharing]}
        type="button"
        phx-click="open_bid"
        phx-value-kind={if @st == :outbid, do: "raise", else: "add"}
        phx-target={@myself}
        variant="secondary"
      >
        {if @st == :outbid, do: "Raise my bid to keep buying", else: "Add to this bid"}
      </Regent.Primitives.button>
      <div :if={@bid_c} class="bid-position__new">
        <p class="bid-form__note">
          This places a new bid with new money. Your first bid stays as it is.
        </p>
        <.live_component {@bid_c} />
      </div>
    </article>
    """
  end

  @impl true
  def handle_event("open_bid", %{"kind" => k}, s) when k in ~w(raise add),
    do: {:noreply, assign(s, :open, String.to_existing_atom(k))}

  defp standing(%{status: s}, _, _) when s != :active, do: :settled
  defp standing(_, _, %AsyncResult{ok?: false}), do: :reading
  defp standing(pos, a, %AsyncResult{result: book}), do: AuctionBook.bid_standing(pos, a, book)
  defp settled_label(:awaiting_claim), do: "Claim opens soon"
  defp settled_label(s), do: display_status(s)
  defp assign_book(%{assigns: %{book: %AsyncResult{}}} = s), do: s

  defp assign_book(%{assigns: %{position: %{auction: a}}} = s),
    do:
      assign_async(s, :book, fn -> with {:ok, b} <- AuctionBook.base(a), do: {:ok, %{book: b}} end)
end
