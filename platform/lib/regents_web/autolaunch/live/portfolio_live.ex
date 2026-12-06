defmodule RegentsWeb.Autolaunch.PortfolioLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [human_actor: 1, current_human_id: 1, linked_wallets: 1, signed_in_wallet: 1]

  import RegentsWeb.Autolaunch.Components.MarketCard,
    only: [
      assign_figure_rates: 1,
      auction_status: 1,
      bid_modal: 1,
      figure_rate: 2,
      list_token: 1,
      robinhood_bid_modal: 1,
      settlement_modal: 1,
      swap_modal: 1,
      tradable?: 2
    ]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Autolaunch.{AuctionBook, ChainHead, Earn, StoredImage, Token, TokenHoldings}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Positions, as: RobinhoodPositions
  alias RegentsWeb.Autolaunch.Components.AuctionBook, as: AuctionBookComponent
  alias RegentsWeb.Autolaunch.Components.ShareDialog

  alias RegentsWeb.Autolaunch.{
    BidComponent,
    BidSettlementComponent,
    EarnComponent,
    LabMarket,
    Paths,
    TokenDisplay,
    UsdValue
  }

  alias RegentsWeb.Read

  @history [:claimed, :returned]
  @robinhood_history [:returned, :claimed]
  @chain_reads [:token_holdings, :robinhood_positions, :books]
  @launch_reads [:created_auctions, :agent_drafts, :stocks_draft]

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/portfolio"))
     |> assign(
       robinhood_swap?: RobinhoodLab.swap_configured?(),
       robinhood_clock: ChainHead.block("robinhood")
     )
     |> LabMarket.subscribe_heads()
     |> LabMarket.subscribe_wallet_bids()
     |> subscribe_covered_calls()
     |> clear_wallet_state()
     |> assign_figure_rates()
     |> read_holdings()
     |> read_earn()}
  end

  def handle_params(_, _, socket), do: {:noreply, socket}

  def handle_event("refresh", _, socket) do
    read_covered_calls(socket, [])
    read_exposure(socket)
    {:noreply, socket |> request_reads() |> read_earn()}
  end

  def handle_event("open_bid", %{"id" => id}, s),
    do: {:noreply, assign(s, :dialog, %{kind: :bid, id: id})}

  def handle_event("open_settlement", %{"id" => id}, s),
    do: {:noreply, assign(s, :dialog, %{kind: :settle, id: id})}

  def handle_event("open_robinhood", %{"id" => id, "mode" => m}, s) when m in ~w(bid settle),
    do: {:noreply, assign(s, :dialog, %{kind: :robinhood, id: id, mode: m})}

  def handle_event("open_trade", %{"id" => id, "direction" => d}, s) when d in ~w(buy sell),
    do:
      {:noreply,
       assign(s, :dialog, %{kind: :trade, id: id, direction: String.to_existing_atom(d)})}

  def handle_event("close_trade", %{"id" => id}, s),
    do: {:noreply, if(match?(%{id: ^id}, s.assigns.dialog), do: assign(s, :dialog, nil), else: s)}

  def handle_info({:shared_reading, {:chain_head, _}}, s),
    do: {:noreply, s |> assign(:robinhood_clock, ChainHead.block("robinhood")) |> request_reads()}

  def handle_info({msg, _}, s) when msg in [:autolaunch_bid_changed, :bid_settlement_changed],
    do: {:noreply, request_reads(s)}

  def handle_info({:covered_calls_changed, sym, press}, s) do
    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      "covered_calls:" <> sym,
      {:covered_call_pressed, press}
    )

    {:noreply, s}
  end

  def handle_info({:covered_call_pressed, press}, s) do
    read_covered_calls(s, pressed: press)
    {:noreply, s}
  end

  def handle_info(:covered_calls_due, s) do
    read_covered_calls(s, [])
    {:noreply, s}
  end

  def handle_info({:covered_call_done, done}, s) do
    send_update(RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent,
      id: "portfolio-covered-calls",
      done: done
    )

    {:noreply, s}
  end

  def handle_info(:reload_pool, s), do: {:noreply, request_reads(s)}

  def handle_async(k, {:ok, {:ok, rows}}, s) when k in [:token_holdings, :robinhood_positions],
    do: {:noreply, s |> read_ok(k, rows) |> read_queued()}

  def handle_async(k, failed, s) when k in [:token_holdings, :robinhood_positions],
    do: {:noreply, s |> read_failed(k, failed) |> read_queued()}

  def handle_async(:books, {:ok, reads}, s),
    do:
      {:noreply,
       s |> read_ok(:books, merge_books(s.assigns.books.result, reads)) |> read_queued()}

  def handle_async(:books, failed, s) do
    books = s.assigns.books

    {:noreply,
     s
     |> assign(:books, AsyncResult.failed(%{books | result: stale_books(books.result)}, failed))
     |> read_queued()}
  end

  def render(assigns) do
    pos = assigns.bids.result || []
    {hist, cur} = Enum.split_with(pos, &(&1.status in @history))
    rh = assigns.robinhood_positions.result || []
    {rh_hist, rh_cur} = Enum.split_with(rh, &(&1.standing in @robinhood_history))
    rh? = RobinhoodLab.configured?()
    reads = [:bids, :token_holdings, :books] ++ if(rh?, do: [:robinhood_positions], else: [])

    assigns =
      assigns
      |> assign_new(:earn_positions, fn -> %AsyncResult{} end)
      |> assign_portfolio_reads(reads)
      |> assign(
        positions: pos,
        history: hist,
        current: Enum.sort_by(cur, &(&1.status == :active)),
        rh_hist: rh_hist,
        rh_cur: Enum.sort_by(rh_cur, &(rh_action(&1) == nil)),
        rh?: rh?,
        holdings: assigns.token_holdings.result || [],
        opens: if(Regents.Autolaunch.Prelaunch.read_only?(), do: "soon"),
        signed_in?: assigns.account_control.kind == :signed_in,
        human_id: current_human_id(assigns.access_context)
      )

    ~H"""
    <section id="autolaunch-holdings" class="portfolio">
      <header class="portfolio__header">
        <div class="portfolio__intro">
          <h1>Portfolio</h1>
          <p :if={@opens && @account_control.kind != :sign_in} class="portfolio__hint">
            Bidding and trading open {@opens}.
          </p>
        </div>
        <div :if={@account_control.kind != :sign_in} class="portfolio__refresh">
          <Regent.Primitives.last_read
            id="portfolio-read"
            at={@updated_at}
            phx-click="refresh"
            disabled={@refreshing?}
            label="Read your portfolio again"
          />
          <p class="portfolio__hint portfolio__updated" role="status">
            <span :if={@refreshing?} class="visually-hidden">Reading again.</span>
            <span :if={@incomplete? && !@refreshing?}>Some of it could not be read just now.</span>
          </p>
        </div>
      </header>
      <.summary
        :if={@account_control.kind != :sign_in}
        holdings={@token_holdings}
        rates={@rates}
        earn={@earn_positions}
      />
      <section
        :if={@account_control.kind == :sign_in}
        class="rg-panel rg-panel--surface portfolio__sign-in"
      >
        <h2>Sign in to see your portfolio</h2>
        <p class="portfolio__hint">
          Track your wallet’s auction bids, token holdings and available claims. When enabled, this page also shows Earn positions, covered calls and after-hours exposure.
        </p>
        <Regent.Primitives.button
          type="button"
          class="account-control__sign-in"
          data-account-target="sign-in"
        >Sign in</Regent.Primitives.button>
        <.link navigate="/autolaunch/app" class="standalone-link">Keep exploring</.link>
      </section>
      <section
        :if={
          @account_control.kind != :sign_in and
            (@launch_rows != [] or @launch_drafts != [] or @launches_unavailable? or @launches_stale?)
        }
        id="autolaunch-launches"
        class="portfolio__section"
        aria-labelledby="portfolio-launches-title"
      >
        <h2 id="portfolio-launches-title" class="portfolio__title">Your launches &amp; drafts</h2>
        <p :if={@launches_unavailable?} class="portfolio__hint" role="alert">
          Some saved launches or drafts are unavailable right now.
        </p>
        <p :if={@launches_stale?} class="portfolio__hint" role="alert">
          Some launches or drafts could not be updated. The last successful reads are shown.
        </p>
        <div :if={@launch_rows != []} class="market-list__scroll">
          <table class="market-list__table portfolio__table portfolio__table--launches">
            <caption class="visually-hidden">Your launches</caption>
            <thead>
              <tr>
                <th scope="col">Launch</th><th scope="col">Kind</th><th scope="col">Status</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={a <- @launch_rows} class="market-list__row">
                <.list_token
                  name={
                    present_or_nil(a.title) || present_or_nil(a.token_symbol) || "Untitled launch"
                  }
                  symbol={present_or_nil(a.token_symbol) || ""}
                  unit={present_or_nil(a.quote_token_symbol)}
                  image={a.image}
                  chain={if RobinhoodLab.chain?(a.chain_id), do: "Robinhood", else: "Base"}
                  path={if a.state == :graduated, do: Paths.token(a), else: Paths.auction(a)}
                />
                <td>{launch_kind_label(a.kind)}</td>
                <td><.auction_status id={"portfolio-launch-status-#{a.id}"} auction={a} /></td>
              </tr>
            </tbody>
          </table>
        </div>
        <div :if={@launch_drafts != []} class="portfolio__drafts">
          <p class="portfolio__hint">
            {if length(@launch_drafts) == 1,
              do: "1 saved launch draft",
              else: "#{length(@launch_drafts)} saved launch drafts"}
          </p>
          <ul class="portfolio__draft-list">
            <li :for={d <- @launch_drafts} class="portfolio__draft-item">
              <% e = draft_entry(d) %>
              <span class="portfolio__draft-meta">
                <span class="market-list__art portfolio__draft-art">
                  <img
                    :if={e.image}
                    src={StoredImage.sized(e.image, 96)}
                    alt=""
                    loading="lazy"
                    decoding="async"
                    width="32"
                    height="32"
                  />
                  <span :if={!e.image} aria-hidden="true">{String.first(e.name)}</span>
                </span>
                <span class="portfolio__draft-label">
                  <strong>{e.name}</strong><small>{if e.symbol,
                    do: "#{e.symbol} · #{e.kind}",
                    else: e.kind}</small>
                </span>
              </span>
              <.link navigate={e.path} class="rg-button rg-button--quiet">Continue creating</.link>
            </li>
          </ul>
        </div>
      </section>
      <section
        :if={@account_control.kind != :sign_in}
        id="autolaunch-bid-positions"
        class="portfolio__section"
        aria-labelledby="portfolio-bids-title"
      >
        <h2 id="portfolio-bids-title" class="portfolio__title">Your bids</h2>
        <.read_note read={@bids} read_at={@read_at[:bids]} subject="Your bids" />
        <div
          :if={@current != [] || @rh_cur != [] || unread?(@rh?, @robinhood_positions)}
          class="market-list__scroll"
        >
          <table class="market-list__table portfolio__table">
            <caption class="visually-hidden">Your bids</caption>
            <.bid_head />
            <.bid_row
              :for={p <- @current}
              row={base_bid_row(p, @books.result[p.auction.id], @rates)}
              opens={@opens}
              signed_in?={@signed_in?}
              human_id={@human_id}
              session_lease={@session_lease}
              account_control={@account_control}
            />
            <.bid_row
              :for={p <- @rh_cur}
              row={rh_bid_row(p, @rates)}
              opens={@opens}
              signed_in?={@signed_in?}
              human_id={@human_id}
              session_lease={@session_lease}
              account_control={@account_control}
            />
            <tbody :if={@current == [] && unread?(@rh?, @robinhood_positions)}>
              <tr class="market-list__skeleton" aria-hidden="true">
                <td colspan="5"><span class="loading-block"></span></td>
              </tr>
            </tbody>
          </table>
        </div>
        <div
          :if={@rh? && (@current != [] || @robinhood_positions.failed)}
          class={["portfolio__hint", @current != [] && "portfolio__additional-bids"]}
        >
          <span :if={@current != [] && unread?(true, @robinhood_positions)}>Reading your Robinhood bids…</span>
          <.read_note
            read={@robinhood_positions}
            read_at={@read_at[:robinhood_positions]}
            subject="Your Robinhood bids"
          />
        </div>
        <div
          :if={
            read?(@bids) && @current == [] &&
              (!@rh? || (read?(@robinhood_positions) && @rh_cur == []))
          }
          class="market-list__scroll market-list__empty"
        >
          <h2>No open bids</h2><p>Your bids will appear here.</p>
          <.link navigate="/autolaunch/auctions" class="rg-button rg-button--secondary">Explore auctions</.link>
        </div>
        <Regent.Primitives.disclosure
          :if={@history != [] || @rh_hist != []}
          id="portfolio-history"
          class="portfolio__history"
          summary={"Past bids · #{length(@history) + length(@rh_hist)}"}
        >
          <div class="market-list__scroll">
            <table class="market-list__table portfolio__table">
              <caption class="visually-hidden">Past bids</caption>
              <.bid_head />
              <.bid_row
                :for={p <- @history}
                row={base_bid_row(p, nil, @rates)}
                opens={@opens}
                signed_in?={@signed_in?}
                human_id={@human_id}
                session_lease={@session_lease}
                account_control={@account_control}
              />
              <.bid_row
                :for={p <- @rh_hist}
                row={rh_bid_row(p, @rates)}
                opens={@opens}
                signed_in?={@signed_in?}
                human_id={@human_id}
                session_lease={@session_lease}
                account_control={@account_control}
              />
            </table>
          </div>
        </Regent.Primitives.disclosure>
      </section>
      <.live_component
        :if={
          @account_control.kind != :sign_in and Regents.Autolaunch.CoveredCalls.Deployment.enabled?()
        }
        module={RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent}
        id="portfolio-covered-calls"
        session_lease={@session_lease}
        current_human_id={@human_id}
      />
      <.live_component
        :if={@account_control.kind != :sign_in and Regents.Autolaunch.Exposure.Deployment.enabled?()}
        module={RegentsWeb.Autolaunch.ExposurePortfolioComponent}
        id="portfolio-exposure"
        current_human_id={@human_id}
      />
      <.earn_section
        :if={@account_control.kind != :sign_in and Earn.Catalog.enabled?()}
        id="portfolio-earn"
        positions={@earn_positions}
      />
      <section
        :if={@account_control.kind != :sign_in}
        id="autolaunch-held-tokens"
        class="portfolio__section"
        aria-labelledby="portfolio-tokens-title"
      >
        <h2 id="portfolio-tokens-title" class="portfolio__title">Your tokens</h2>
        <.read_note
          read={@token_holdings}
          read_at={@read_at[:token_holdings]}
          subject="Your token balances"
        />
        <div :if={@holdings != [] || unread?(true, @token_holdings)} class="market-list__scroll">
          <table class="market-list__table portfolio__table portfolio__table--tokens">
            <caption class="visually-hidden">Your tokens</caption>
            <thead>
              <tr>
                <th scope="col">Token</th><th scope="col">Held</th><th scope="col">Staked</th><th scope="col">
                  Rewards
                </th>
              </tr>
            </thead>
            <.holding
              :for={h <- @holdings}
              id={"portfolio-token-#{h.chain}-#{h.address}"}
              holding={h}
              rh_swap?={@robinhood_swap?}
              opens={@opens}
              account_control={@account_control}
            />
            <tbody :if={unread?(true, @token_holdings)}>
              <tr class="market-list__skeleton" aria-hidden="true">
                <td colspan="4"><span class="loading-block"></span></td>
              </tr>
            </tbody>
          </table>
        </div>
        <div
          :if={read?(@token_holdings) && @holdings == []}
          class="market-list__scroll market-list__empty"
        >
          <h2>No tokens yet</h2>
          <p>Tokens held or staked by the wallet you signed in with will appear here.</p>
          <.link navigate="/autolaunch/tokens" class="rg-button rg-button--secondary">Explore tokens</.link>
        </div>
      </section>
      <.dialog
        dialog={@dialog}
        positions={@positions}
        robinhood={@rh_cur ++ @rh_hist}
        holdings={@holdings}
        observed={@robinhood_clock}
        signed_in?={@signed_in?}
        human_id={@human_id}
        session_lease={@session_lease}
      />
    </section>
    """
  end

  defp bid_head(assigns) do
    ~H"""
    <thead>
      <tr>
        <th scope="col">Token</th><th scope="col">Your bid</th><th scope="col">Max price</th><th scope="col">
          Action
        </th><th scope="col">Status</th>
      </tr>
    </thead>
    """
  end

  defp base_bid_row(pos, price, rates) do
    a = pos.auction
    live? = a.state == :active
    book = price && price.book
    st = if live? && book, do: AuctionBook.bid_standing(pos, a, book)
    settle = BidSettlementComponent.settle_label(pos)

    %{
      dom_id: "autolaunch-bid-#{pos.id}",
      key: pos.id,
      name: a.title,
      symbol: a.token_symbol,
      unit: a.quote_token_symbol,
      image: a.image,
      chain: "Base",
      path: base_bid_path(pos, a),
      amount: pos.amount,
      max_price: pos.max_price,
      rate: figure_rate(rates, a),
      settle: settle && %{label: settle, event: "open_settlement", id: pos.id, mode: nil},
      standing: unless(settle, do: base_standing(pos, st, price)),
      rh_early_id: nil,
      bid_more: if(live?, do: %{event: "open_bid", id: a.id, mode: nil}),
      details_path: Paths.bid(pos.bid_id),
      auction: a,
      early: base_early(pos, st, book)
    }
  end

  defp base_bid_path(%{token: %Token{}}, a), do: Paths.token(a)
  defp base_bid_path(_, a), do: Paths.auction(a)

  defp base_early(%{status: :active} = pos, st, book) when st in [:outbid, :sharing],
    do: %{pos: pos, block: book.block}

  defp base_early(_, _, _), do: nil

  defp rh_bid_row(pos, rates) do
    l = pos.listing
    act = l && rh_action(pos)
    key = "#{pos.auction}-#{pos.bid_id}"

    %{
      dom_id: "autolaunch-robinhood-bid-#{key}",
      key: key,
      name: pos.name,
      symbol: pos.symbol,
      unit: pos.stock_symbol,
      image: pos.image,
      chain: "Robinhood",
      path: Paths.robinhood_bid_page(pos),
      amount: pos.committed,
      max_price: pos.max_price,
      rate: l && figure_rate(rates, l),
      settle:
        if(act in [:withdraw, :claim],
          do: %{
            label: rh_settle_label(act, pos),
            event: "open_robinhood",
            id: l.id,
            mode: "settle"
          }
        ),
      standing: if(act not in [:withdraw, :claim], do: rh_standing(pos)),
      rh_early_id: if(act == :early, do: l.id),
      bid_more:
        if(l && l.state == :active && !l.hidden,
          do: %{event: "open_robinhood", id: l.id, mode: "bid"}
        ),
      details_path: Paths.bid(String.downcase("#{pos.auction}:#{pos.bid_id}")),
      auction: l,
      early: nil
    }
  end

  defp bid_row(assigns) do
    ~H"""
    <tbody id={@row.dom_id}>
      <tr class="market-list__row">
        <.list_token
          name={@row.name}
          symbol={@row.symbol}
          unit={@row.unit}
          image={@row.image}
          chain={@row.chain}
          path={@row.path}
        />
        <td>
          <TokenDisplay.price amount={@row.amount} unit={@row.unit} /><small :if={@row.rate}><UsdValue.usd
            amount={@row.amount}
            rate={@row.rate}
          /></small>
        </td>
        <td><TokenDisplay.price amount={@row.max_price} unit={@row.unit} /></td>
        <td>
          <div class="portfolio__action">
            <Regent.Primitives.button
              :if={@row.settle}
              phx-click={@row.settle.event}
              phx-value-id={@row.settle.id}
              phx-value-mode={@row.settle.mode}
            >{@row.settle.label}</Regent.Primitives.button>
            <.standing :if={@row.standing} is={@row.standing} />
            <Regent.Primitives.button
              :if={@row.rh_early_id}
              phx-click="open_robinhood"
              phx-value-id={@row.rh_early_id}
              phx-value-mode="bid"
            >Withdraw</Regent.Primitives.button>
            <Regent.Primitives.button
              :if={@row.bid_more}
              variant="secondary"
              phx-click={@row.bid_more.event}
              phx-value-id={@row.bid_more.id}
              phx-value-mode={@row.bid_more.mode}
              disabled={!!@opens}
            >Bid more</Regent.Primitives.button>
            <.link navigate={@row.details_path} class="rg-button rg-button--quiet">Details</.link>
            <ShareDialog.share_launch
              :if={@row.auction}
              id={"portfolio-share-#{@row.key}"}
              auction={@row.auction}
              account_control={@account_control}
            />
          </div>
        </td>
        <td>
          <.auction_status
            :if={@row.auction}
            id={"portfolio-time-#{@row.key}"}
            auction={@row.auction}
          />
          <span :if={!@row.auction}>-</span>
        </td>
      </tr>
      <tr :if={@row.early} class="portfolio__actions">
        <td colspan="5">
          <.live_component
            module={BidSettlementComponent}
            id={"portfolio-early-#{@row.key}"}
            early
            position={@row.early.pos}
            recheck={@row.early.block}
            authenticated={@signed_in?}
            current_human_id={@human_id}
            session_lease={@session_lease}
          />
        </td>
      </tr>
    </tbody>
    """
  end

  defp holding(%{holding: h} = assigns) do
    t = h.token

    assigns =
      assign(assigns,
        token: t,
        path: t && Paths.token(t.auction),
        stake_path: t && Paths.token_stake(t.auction),
        image: t && Token.presentation(t).image,
        tradable?: t && tradable?(t, assigns.rh_swap?)
      )

    ~H"""
    <tbody id={@id} phx-hook="MotionCount" data-variant="flash">
      <tr class="market-list__row">
        <.list_token
          name={@holding.name}
          symbol={@holding.symbol}
          unit={@holding.unit}
          image={@image}
          chain={if @holding.chain == :robinhood, do: "Robinhood", else: "Base"}
          path={@path}
        />
        <td><TokenDisplay.amount amount={@holding.held} unit={@holding.symbol} /></td>
        <td><TokenDisplay.amount amount={@holding.staked} unit={@holding.symbol} /></td>
        <td>
          <span :if={@holding.claimable == []}>-</span>
          <span :for={{r, i} <- Enum.with_index(@holding.claimable)}>{if i > 0, do: " + "}<TokenDisplay.tokens
            amount={r.amount}
            unit={r.symbol}
          /></span>
        </td>
      </tr>
      <tr :if={@token} class="portfolio__actions">
        <td colspan="4">
          <div class="portfolio__buttons">
            <Regent.Primitives.button
              :if={@tradable?}
              phx-click="open_trade"
              phx-value-id={@token.id}
              phx-value-direction="buy"
              disabled={!!@opens}
            >Buy</Regent.Primitives.button>
            <Regent.Primitives.button
              :if={@tradable?}
              variant="secondary"
              phx-click="open_trade"
              phx-value-id={@token.id}
              phx-value-direction="sell"
              disabled={!!@opens}
            >Sell</Regent.Primitives.button>
            <.link navigate={@stake_path} class="rg-button rg-button--secondary">
              {if @holding.claimable != [], do: "Stake or claim rewards", else: "Stake"}
            </.link>
            <ShareDialog.share_launch
              id={"portfolio-share-#{@id}"}
              auction={@token.auction}
              account_control={@account_control}
            />
          </div>
        </td>
      </tr>
    </tbody>
    """
  end

  defp dialog(%{dialog: %{kind: :bid, id: id}} = assigns) do
    assigns =
      assign(
        assigns,
        :a,
        Enum.find_value(assigns.positions, &(&1.auction.id == id && &1.auction))
      )

    ~H'<.bid_modal
  :if={@a}
  id={"portfolio-bid-#{@a.id}"}
  auction={@a}
  page={:portfolio}
  authenticated={@signed_in?}
  current_human_id={@human_id}
  session_lease={@session_lease}
/>'
  end

  defp dialog(%{dialog: %{kind: :settle, id: id}} = assigns) do
    assigns = assign(assigns, :p, Enum.find(assigns.positions, &(&1.id == id)))

    ~H'<.settlement_modal
  :if={@p}
  id={"portfolio-settle-#{@p.id}"}
  position={@p}
  authenticated={@signed_in?}
  current_human_id={@human_id}
  session_lease={@session_lease}
/>'
  end

  defp dialog(%{dialog: %{kind: :robinhood, id: id, mode: mode}} = assigns) do
    pos = Enum.find(assigns.robinhood, &(&1.listing && &1.listing.id == id))
    l = pos && pos.listing
    ended = if l && mode == "settle", do: BidComponent.ended_copy(l)
    stake = if l && pos.token, do: Paths.token_stake(l)
    assigns = assign(assigns, l: l, mode: mode, ended: ended, stake: stake)

    ~H'<.robinhood_bid_modal
  :if={@l}
  id={"portfolio-robinhood-#{@mode}-#{@l.id}"}
  auction={@l}
  ended={@ended}
  stake_path={@stake}
  page={:portfolio}
  observed={@observed}
  authenticated={@signed_in?}
  current_human_id={@human_id}
  session_lease={@session_lease}
/>'
  end

  defp dialog(%{dialog: %{kind: :trade, id: id, direction: dir}} = assigns) do
    tok = Enum.find_value(assigns.holdings, &(&1.token && &1.token.id == id && &1.token))
    assigns = assign(assigns, tok: tok, dir: dir)

    ~H'<.swap_modal
  :if={@tok}
  id={"portfolio-trade-#{@dir}-#{@tok.id}"}
  token={@tok}
  direction={@dir}
  authenticated={@signed_in?}
  current_human_id={@human_id}
  session_lease={@session_lease}
  portfolio={false}
/>'
  end

  defp dialog(assigns), do: ~H""

  defp rh_settle_label(:claim, _), do: "Claim"

  defp rh_settle_label(:withdraw, %{standing: :refundable} = p),
    do: BidSettlementComponent.refund_label(p.refundable, p.stock_symbol)

  defp rh_settle_label(:withdraw, _), do: "Withdraw"
  defp rh_action(%{standing: s}) when s in [:refundable, :graduated], do: :withdraw
  defp rh_action(%{standing: :claimable}), do: :claim
  defp rh_action(%{standing: s}) when s in [:sharing, :outbid], do: :early
  defp rh_action(_), do: nil

  defp base_standing(%{status: :active}, s, %{fresh?: true}) when s != nil, do: book_standing(s)

  defp base_standing(%{status: :active}, s, _) when s != nil do
    {w, tone} = book_standing(s)
    {w <> " · may be out of date", tone}
  end

  defp base_standing(%{status: :active, auction: %{state: :active}}, nil, %{book: nil}),
    do: {"Price unavailable", "neutral"}

  defp base_standing(%{status: :active, auction: %{state: :active}}, nil, _),
    do: {"In the auction", "info"}

  defp base_standing(%{status: :active}, nil, _), do: {"Bidding ended", "neutral"}
  defp base_standing(%{status: :awaiting_claim}, _, _), do: {"Tokens claimable soon", "info"}

  defp base_standing(%{status: s}, _, _) when s in [:claimed, :returned],
    do: {"Completed", "success"}

  defp rh_standing(%{standing: s}) when s in [:in, :sharing, :outbid], do: book_standing(s)
  defp rh_standing(%{standing: :ended}), do: {"Bidding ended", "neutral"}

  defp rh_standing(%{standing: :refundable, refundable: a, stock_symbol: s}),
    do: {"#{a} #{s} to withdraw", "info"}

  defp rh_standing(%{standing: :graduated, stock_symbol: s}),
    do: {"Unspent #{s} to withdraw", "info"}

  defp rh_standing(%{standing: :filled}), do: {"Tokens claimable soon", "info"}
  defp rh_standing(%{standing: :claimable}), do: {"Tokens ready to claim", "info"}
  defp rh_standing(%{standing: s}) when s in [:returned, :claimed], do: {"Completed", "success"}

  defp book_standing(s),
    do:
      {AuctionBookComponent.standing_label(s),
       %{in: "success", sharing: "warning", outbid: "error"}[s]}

  defp standing(%{is: {words, tone}} = assigns) do
    assigns = assign(assigns, words: words, tone: tone)
    ~H"<Regent.Primitives.status tone={@tone}>{@words}</Regent.Primitives.status>"
  end

  defp read_note(assigns) do
    ~H"""
    <p :if={@read.failed && is_nil(@read.result)} class="portfolio__hint" role="alert">
      {@subject} are unavailable right now.
    </p>
    <p :if={@read.failed && @read.result} class="portfolio__hint" role="alert">
      {@subject} could not be updated just now. These are from {Calendar.strftime(
        @read_at,
        "%H:%M UTC"
      )}.
    </p>
    """
  end

  defp read?(r), do: r.ok? and is_nil(r.failed)

  defp assign_portfolio_reads(assigns, reads) do
    lreads = Enum.map(@launch_reads, &assigns[&1])
    unavail? = Enum.any?(lreads, &(&1.state == :error))
    stale? = Enum.any?(lreads, &(&1.state == :stale))

    done? =
      Enum.all?(reads, &read?(assigns[&1])) && Enum.all?(lreads, &(&1.state in [:ready, :empty]))

    times = Enum.map(lreads, & &1.read_at) ++ Map.values(Map.take(assigns.read_at, reads))

    assign(assigns,
      refreshing?: Enum.any?(reads, &assigns[&1].loading),
      incomplete?: Enum.any?(reads, &assigns[&1].failed) || unavail? || stale?,
      launch_rows: assigns.created_auctions.value || [],
      launch_drafts: (assigns.agent_drafts.value || []) ++ (assigns.stocks_draft.value || []),
      launches_unavailable?: unavail?,
      launches_stale?: stale?,
      updated_at: if(done?, do: Enum.min(times, DateTime))
    )
  end

  defp unread?(shown?, r), do: shown? and r.loading != nil and is_nil(r.result)

  defp clear_wallet_state(socket) do
    [[:earn_positions] | @chain_reads]
    |> Enum.reduce(socket, &cancel_async(&2, &1))
    |> assign(
      bids: %AsyncResult{},
      earn_positions: %AsyncResult{},
      token_holdings: %AsyncResult{},
      robinhood_positions: %AsyncResult{},
      books: %AsyncResult{},
      created_auctions: %Read{},
      agent_drafts: %Read{},
      stocks_draft: %Read{},
      read_at: %{},
      queued?: false,
      dialog: nil
    )
  end

  defp read_holdings(socket) do
    ctx = socket.assigns.access_context
    actor = human_actor(ctx)

    cond do
      is_nil(actor) ->
        clear_wallet_state(socket)

      connected?(socket) and lapsed?(socket.assigns) ->
        socket |> clear_wallet_state() |> push_navigate(to: "/autolaunch/portfolio")

      true ->
        socket
        |> read_launches(actor)
        |> read_bids(actor, linked_wallets(ctx))
        |> read_chain(actor, signed_in_wallet(ctx))
    end
  end

  defp launch_kind_label(:stocks), do: "Memestock"
  defp launch_kind_label(:agent), do: "Revstake"
  defp launch_kind_label(k) when is_atom(k), do: k |> Atom.to_string() |> String.capitalize()
  defp launch_kind_label(k) when is_binary(k), do: String.capitalize(k)
  defp launch_kind_label(_), do: "Launch"

  defp draft_entry(d) do
    stocks? =
      match?(%Regents.Autolaunch.Stocks.LaunchDraft{}, d) or Map.has_key?(d, :stock_address)

    kind = if stocks?, do: "Memestock draft", else: "Revstake draft"
    {name, sym} = {present_or_nil(Map.get(d, :name)), present_or_nil(Map.get(d, :symbol))}

    %{
      name: name || sym || "Untitled #{kind}",
      symbol: if(name && sym, do: sym),
      kind: kind,
      image: present_or_nil(Map.get(d, :image)),
      path: if(stocks?, do: "/autolaunch/create", else: "/autolaunch/agent-business")
    }
  end

  defp present_or_nil(v) when is_binary(v) do
    t = String.trim(v)
    if t == "", do: nil, else: t
  end

  defp present_or_nil(_), do: nil

  defp read_launches(socket, actor) do
    owner = actor.human_account_id

    socket
    |> Read.now(:created_auctions, owner, fn ->
      Regents.Autolaunch.list_my_auctions(actor: actor)
    end)
    |> Read.now(:agent_drafts, owner, fn ->
      Regents.Autolaunch.list_my_launch_drafts(actor: actor)
    end)
    |> Read.now(:stocks_draft, owner, fn ->
      with {:ok, d} <- Regents.Autolaunch.get_my_stocks_launch_draft(actor: actor),
           do: {:ok, List.wrap(d)}
    end)
  end

  defp lapsed?(%{session_lease: %{lineage: l, account_id: id}}),
    do: is_nil(SessionAuthority.leased_account(l, id))

  defp lapsed?(_), do: true
  defp read_bids(socket, _, []), do: socket |> read_ok(:bids, []) |> read_ok(:books, %{})

  defp read_bids(socket, actor, wallets) do
    case Regents.Autolaunch.list_wallet_bid_positions(wallets, actor: actor) do
      {:ok, pos} -> socket |> read_ok(:bids, pos) |> read_books(pos)
      {:error, r} -> read_failed(socket, :bids, r)
    end
  end

  defp read_books(socket, positions) do
    auctions =
      for %{status: :active, auction: %{state: :active} = a} <- positions, uniq: true, do: a

    cond do
      not connected?(socket) ->
        socket

      auctions == [] ->
        read_ok(socket, :books, %{})

      true ->
        socket
        |> assign(:books, AsyncResult.loading(socket.assigns.books))
        |> start_async(:books, fn -> Map.new(auctions, &{&1.id, AuctionBook.base(&1)}) end)
    end
  end

  defp read_chain(socket, _, w) when not is_binary(w) or w == "",
    do: socket |> read_ok(:token_holdings, []) |> read_ok(:robinhood_positions, [])

  defp read_chain(socket, actor, w) do
    s =
      socket
      |> assign(:token_holdings, AsyncResult.loading(socket.assigns.token_holdings))
      |> assign(:robinhood_positions, AsyncResult.loading(socket.assigns.robinhood_positions))

    if connected?(s),
      do:
        s
        |> start_async(:token_holdings, fn -> TokenHoldings.read_wallet(actor, w) end)
        |> start_async(:robinhood_positions, fn -> RobinhoodPositions.read_wallet(w) end),
      else: s
  end

  defp request_reads(s),
    do:
      if(Enum.any?(@chain_reads, &s.assigns[&1].loading),
        do: assign(s, :queued?, true),
        else: read_holdings(s)
      )

  defp read_queued(%{assigns: %{queued?: true}} = s),
    do:
      if(Enum.any?(@chain_reads, &s.assigns[&1].loading),
        do: s,
        else: s |> assign(:queued?, false) |> read_holdings()
      )

  defp read_queued(s), do: s

  defp read_ok(s, k, v),
    do:
      s
      |> assign(k, AsyncResult.ok(s.assigns[k], v))
      |> assign(:read_at, Map.put(s.assigns.read_at, k, DateTime.utc_now()))

  defp read_failed(s, k, r), do: assign(s, k, AsyncResult.failed(s.assigns[k], r))

  defp merge_books(prev, reads) do
    Map.new(reads, fn
      {id, {:ok, book}} -> {id, %{book: book, fresh?: true}}
      {id, _} -> {id, %{book: prev && get_in(prev, [id, :book]), fresh?: false}}
    end)
  end

  defp stale_books(nil), do: nil
  defp stale_books(books), do: Map.new(books, fn {id, e} -> {id, %{e | fresh?: false}} end)

  defp subscribe_covered_calls(socket) do
    with true <- connected?(socket),
         {:ok, %{markets: ms}} <- Regents.Autolaunch.CoveredCalls.Deployment.current(),
         do:
           Enum.each(ms, &Phoenix.PubSub.subscribe(Regents.PubSub, "covered_calls:" <> &1.symbol))

    socket
  end

  defp read_covered_calls(s, only) do
    if s.assigns.account_control.kind != :sign_in and
         Regents.Autolaunch.CoveredCalls.Deployment.enabled?(),
       do:
         send_update(
           RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent,
           Keyword.merge([id: "portfolio-covered-calls", read: true], only)
         )
  end

  defp read_exposure(s) do
    if s.assigns.account_control.kind != :sign_in and
         Regents.Autolaunch.Exposure.Deployment.enabled?(),
       do:
         send_update(RegentsWeb.Autolaunch.ExposurePortfolioComponent,
           id: "portfolio-exposure",
           read: true
         )
  end

  defp read_earn(socket) do
    actor = human_actor(socket.assigns.access_context)

    if actor && socket.assigns.account_control.kind != :sign_in && Earn.Catalog.enabled?() &&
         !socket.redirected do
      socket
      |> cancel_async([:earn_positions])
      |> assign_async(
        :earn_positions,
        fn ->
          ps = Earn.Catalog.available_products()

          {:ok,
           %{
             earn_positions:
               Enum.zip(
                 ps,
                 Earn.Product.read_concurrently(
                   ps,
                   &Earn.read_earn_position(&1.id, %{}, actor: actor)
                 )
               )
           }}
        end,
        reset: true
      )
    else
      socket
    end
  end

  defp earn_section(assigns) do
    rows =
      if assigns.positions.loading,
        do: Enum.map(Earn.Catalog.available_products(), &{&1, :loading}),
        else: assigns.positions.result || []

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <section id={@id} class="portfolio__section" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="portfolio__title">Earn</h2>
      <p :if={@positions.failed} class="portfolio__hint" role="alert">
        Your Earn balances couldn't be read just now.
      </p>
      <ul
        :if={@rows != []}
        class="earn-portfolio__rows"
        aria-busy={to_string(not is_nil(@positions.loading))}
      >
        <li :for={{p, r} <- @rows} id={"#{@id}-#{p.id}"} class="earn-portfolio__row">
          <div>
            <strong>{p.asset}</strong>
            <p class="earn-portfolio__muted">{p.market} · {Earn.Catalog.chain_name(p)}</p>
          </div>
          <.earn_held id={"#{@id}-#{p.id}"} product={p} read={r} />
        </li>
      </ul>
    </section>
    """
  end

  defp earn_held(%{read: :loading} = assigns),
    do: ~H'<span class="earn-portfolio__muted">Reading balance…</span>'

  defp earn_held(%{read: {:ok, %{holding: %{position: {:held, bal}}, terms: t}}} = assigns) do
    assigns = assign(assigns, bal: bal, blk: t.block.number)

    ~H"""
    <div class="earn-portfolio__held">
      <strong id={"#{@id}-balance"}>{EarnComponent.amount(@bal, @product.decimals, @product.asset)}</strong>
      <p class="earn-portfolio__muted">Read at block {Integer.to_string(@blk)}</p>
    </div>
    <.link navigate={~p"/autolaunch/earn?tab=withdraw"} class="rg-button rg-button--secondary">Withdraw</.link>
    """
  end

  defp earn_held(%{read: {:ok, %{holding: %{position: :none}}}} = assigns) do
    ~H"""
    <p id={"#{@id}-balance"} class="earn-portfolio__muted">Nothing lent yet.</p>
    <.link navigate={~p"/autolaunch/earn"} class="rg-button rg-button--secondary">Deposit</.link>
    """
  end

  defp earn_held(%{read: {:error, _}} = assigns) do
    ~H"""
    <p id={"#{@id}-balance"} class="earn-portfolio__muted" role="alert">Couldn't be read just now.</p>
    """
  end

  attr :holdings, :any, required: true
  attr :rates, :any, required: true
  attr :earn, :any, required: true

  def summary(assigns) do
    {deposits, cash} = stablecoin_values(assigns.earn.result || [])

    assigns =
      assign(assigns,
        value: priced_holdings(assigns.holdings, assigns.rates, assigns.earn, deposits ++ cash),
        activate?: cash != [] or no_deposits?(assigns.earn)
      )

    ~H"""
    <section class="portfolio__summary" aria-label="Portfolio summary">
      <div>
        <h2
          class="portfolio__hint"
          title="Uses available token prices and estimates USDC and USDG at $1 each."
        >
          Estimated priced holdings in USD
        </h2>
        <strong>{@value}</strong>
      </div>
      <nav aria-label="Portfolio shortcuts">
        <.link navigate="/autolaunch/trade">Trade</.link>
        <.link navigate="/autolaunch/earn">Earn</.link>
        <.link navigate="/autolaunch/stocks">Stocks</.link>
      </nav>
    </section>
    <p inert={!@activate?} class="portfolio__activation">
      Put idle USDC or USDG to work in <.link navigate="/autolaunch/earn">Earn vaults</.link>
      or <.link navigate="/autolaunch/trade?chain=robinhood&sell=USDG&buy=SGOV&amount=100">SGOV T-bills</.link>.
    </p>
    """
  end

  defp priced_holdings(holdings, rates, earn, stables) do
    tokens =
      for %{token: %{price_quote: q, auction: a}, held: h, staked: st} <- holdings.result || [],
          is_binary(q),
          %Decimal{} = rate <- [figure_rate(rates, a)],
          {price, ""} <- [Decimal.parse(q, max_digits: :infinity)],
          v = Decimal.mult(Decimal.add(h, st), Decimal.mult(price, rate)),
          Decimal.gt?(v, 0),
          do: v

    case tokens ++ stables do
      [] -> empty_value(holdings, rates, earn)
      vals -> vals |> Enum.reduce(&Decimal.add/2) |> UsdValue.dollars()
    end
  end

  defp stablecoin_values(rows) do
    bals =
      for {p, {:ok, %{holding: h, terms: t}}} <- rows,
          dollar_asset?(p),
          do: {p, h, t.block.number}

    deposits = for {p, %{position: {:held, u}}, _} <- bals, do: Decimal.new(1, u, -p.decimals)

    cash =
      bals
      |> Enum.sort_by(&elem(&1, 2), :desc)
      |> Enum.uniq_by(fn {p, _, _} -> {p.chain_id, p.asset} end)
      |> Enum.flat_map(fn
        {p, %{usdc: u}, _} when u > 0 -> [Decimal.new(1, u, -p.decimals)]
        _ -> []
      end)

    {deposits, cash}
  end

  defp empty_value(holdings, rates, earn) do
    reads = if holdings.result in [nil, []], do: [holdings, earn], else: [holdings, earn, rates]

    cond do
      Enum.any?(reads, &Map.get(&1, :loading)) ->
        "Reading balances…"

      Enum.any?(reads, &Map.get(&1, :failed)) ||
          Enum.any?(earn.result || [], &match?({_, {:error, _}}, &1)) ->
        "—"

      true ->
        "No priced holdings yet"
    end
  end

  defp no_deposits?(%{ok?: true, result: [_ | _] = rows}),
    do: Enum.all?(rows, &match?({_, {:ok, %{holding: %{position: :none}}}}, &1))

  defp no_deposits?(_), do: false
  defp dollar_asset?(%{asset: "USDC", chain_id: 8453}), do: !Regents.Autolaunch.Lab.test_chain?()
  defp dollar_asset?(%{asset: "USDG", chain_id: 4663}), do: !RobinhoodLab.test_chain?()
  defp dollar_asset?(_), do: false
end

defmodule RegentsWeb.Autolaunch.ExposurePortfolioComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.AsyncResult
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Exposure
  alias Regents.Autolaunch.Exposure.Deployment
  alias RegentsWeb.Autolaunch.ExposureFormat, as: F

  @impl true
  def mount(socket), do: {:ok, assign(socket, holdings: AsyncResult.loading(), read_for: nil)}

  @impl true
  def update(assigns, socket) do
    s = assign(socket, assigns)
    hid = s.assigns.current_human_id

    if s.assigns.read_for == hid,
      do: {:ok, s},
      else: {:ok, s |> assign(read_for: hid, holdings: AsyncResult.loading()) |> read()}
  end

  @impl true
  def handle_event("retry_holdings", _, s), do: {:noreply, read(s)}

  @impl true
  def handle_async(:holdings, {:ok, r}, s),
    do: {:noreply, assign(s, holdings: AsyncResult.ok(s.assigns.holdings, r))}

  def handle_async(:holdings, {:exit, r}, s),
    do: {:noreply, assign(s, holdings: AsyncResult.failed(s.assigns.holdings, r))}

  defp read(s) do
    actor = %Human{human_account_id: s.assigns.current_human_id}

    s
    |> assign(holdings: AsyncResult.loading(s.assigns.holdings, true))
    |> start_async(:holdings, fn -> read_positions(actor) end)
  end

  defp read_positions(actor) do
    with {:ok, %{series: all}} <- Deployment.current() do
      {kept, unread} = Enum.reduce(all, {[], 0}, &count_holding(&1, actor, &2))
      {:ok, kept, unread, length(all)}
    end
  end

  defp count_holding(addr, actor, {kept, unread}) do
    case Exposure.exposure_holdings(addr, %{}, actor: actor) do
      {:ok, h} when h.overnight + h.session > 0 -> {[h | kept], unread}
      {:ok, _} -> {kept, unread}
      {:error, _} -> {kept, unread + 1}
    end
  end

  @impl true
  def render(assigns) do
    {pos, unread, total} =
      case assigns.holdings.result do
        {:ok, p, u, t} -> {p, u, t}
        _ -> {[], 0, 0}
      end

    assigns = assign(assigns, positions: pos, unread: unread, total: total)

    ~H"""
    <section id={@id} class="portfolio__section" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="portfolio__title">Isolated Exposure to After-hours Stocks</h2>
      <div
        :if={@holdings.failed || match?({:error, _}, @holdings.result) || @unread > 0}
        class="portfolio__hint"
      >
        <span role="alert">
          {if @unread > 0 && @unread < @total && !@holdings.failed,
            do: "Some series couldn't be read. Showing the positions that loaded.",
            else: "Your After-hours and Market-hours tokens couldn't be read just now."}
        </span>
        <button
          type="button"
          class="rg-button rg-button--secondary"
          phx-click="retry_holdings"
          phx-target={@myself}
          disabled={!!@holdings.loading}
        >Retry</button>
      </div>
      <div :if={@holdings.loading} class="market-list__scroll" aria-busy="true">
        <span class="loading-block"></span>
      </div>
      <div :if={@positions != []} class="market-list__scroll">
        <table class="market-list__table exposure__table">
          <caption class="visually-hidden">Your After-hours and Market-hours tokens</caption>
          <thead>
            <tr>
              <th scope="col">Series</th><th scope="col">After-hours</th><th scope="col">
                Market-hours
              </th><th scope="col">Value</th>
              <th scope="col"><span class="visually-hidden">Action</span></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={h <- @positions} id={"#{@id}-#{h.series.address}"}>
              <td data-label="Series">
                {h.series.stock.symbol} to {F.moment(List.last(h.series.boundaries))}
              </td>
              <td data-label="After-hours">{F.tokens(h.overnight, h.series.stock.decimals)}</td>
              <td data-label="Market-hours">{F.tokens(h.session, h.series.stock.decimals)}</td>
              <td data-label="Value">{value(h)}</td>
              <td class="exposure__row-action">
                <.link navigate={series_path(h)} class="rg-button rg-button--secondary">{if redeemable?(
                                                                                              h
                                                                                            ),
                                                                                            do:
                                                                                              "Redeem",
                                                                                            else:
                                                                                              "View series"}</.link>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div
        :if={match?({:ok, [], 0, _}, @holdings.result)}
        class="market-list__scroll market-list__empty"
      >
        <h2>No tokens yet</h2>
        <p>After-hours and Market-hours tokens you mint or buy appear here.</p>
        <.link navigate={~p"/autolaunch/stock/isolated-afters"} class="rg-button rg-button--secondary">Mint tokens</.link>
      </div>
    </section>
    """
  end

  defp redeemable?(%{redeemable: %{overnight: o, session: s}}), do: o > 0 or s > 0

  defp series_path(h) do
    q = [series: h.series.address] ++ if(redeemable?(h), do: [tab: "redeem"], else: [])
    ~p"/autolaunch/stock/isolated-afters?#{q}"
  end

  defp value(%{series: %{settled: 0}}), do: "—"

  defp value(%{series: %{status: :ended} = s, redeemable: %{paid: p}}),
    do: "#{F.tokens(p, s.stock.decimals)} #{s.stock.symbol}"

  defp value(%{series: s} = h) do
    F.usd(div(h.overnight * s.night + h.session * s.day, Integer.pow(10, s.stock.decimals)))
  end
end
