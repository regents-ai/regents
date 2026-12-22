defmodule RegentsWeb.Autolaunch.PortfolioLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [
      compact_amount: 1,
      grouped_decimal_str: 1,
      grouped_int: 1,
      human_actor: 1,
      linked_wallets: 1,
      middle_truncate_name: 1,
      monogram: 1,
      pluralize: 3,
      round_decimal: 2,
      signed_in_wallet: 1,
      valid_datetime: 1,
      valid_timestamp?: 1,
      wallet_auth: 1
    ]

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

  alias Regents.Autolaunch.{
    AuctionBook,
    ChainHead,
    Earn,
    StoredImage,
    Token,
    TokenHoldings,
    WalletXray
  }

  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Positions, as: RobinhoodPositions
  alias RegentsWeb.Autolaunch.Components.AuctionBook, as: AuctionBookComponent
  alias RegentsWeb.Autolaunch.Components.{ShareDialog, SwapForm}

  alias RegentsWeb.Autolaunch.{
    AaveRepayComponent,
    BidComponent,
    BidSettlementComponent,
    BreakUiFixtures,
    LabMarket,
    Paths,
    RebalanceComponent,
    RevokeComponent,
    TokenDisplay,
    UsdValue
  }

  alias RegentsWeb.Chain.TokenDisplay, as: ChainDisplay
  alias RegentsWeb.Read

  @history [:claimed, :returned]
  @robinhood_history [:returned, :claimed]
  @chain_reads [:token_holdings, :robinhood_positions, :books]
  @launch_reads [:created_auctions, :agent_drafts, :stocks_draft]
  @page_size 10
  @page_step 25

  def mount(params, _session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/portfolio"))
       |> assign(
         active_tab: normalize_tab(params["tab"]),
         robinhood_swap?: RobinhoodLab.swap_configured?(),
         robinhood_clock: ChainHead.block("robinhood"),
         revoke_target: nil,
         rebalance_target: nil,
         repay_open?: false,
         queued?: false,
         dialog: nil,
         section_limits: %{},
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.portfolio(break_mode))}
    else
      initial_wallet =
        case params["wallet"] do
          w when is_binary(w) and w != "" -> String.trim(w)
          _ -> signed_in_wallet(socket.assigns.access_context)
        end

      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/portfolio"))
       |> assign(
         active_tab: normalize_tab(params["tab"]),
         robinhood_swap?: RobinhoodLab.swap_configured?(),
         robinhood_clock: ChainHead.block("robinhood"),
         xray_query: initial_wallet || "",
         xray: AsyncResult.ok(nil),
         xray_error: nil,
         revoke_target: nil,
         rebalance_target: nil,
         repay_open?: false,
         revoke_done: nil,
         section_limits: %{},
         break_ui_mode: :demo
       )
       |> LabMarket.subscribe_heads()
       |> LabMarket.subscribe_wallet_bids()
       |> subscribe_covered_calls()
       |> clear_wallet_state()
       |> assign_figure_rates()
       |> read_holdings()
       |> read_option_deadlines()
       |> maybe_scan_xray(initial_wallet)}
    end
  end

  def handle_params(params, _uri, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)
    socket = assign(socket, active_tab: normalize_tab(params["tab"]))

    if BreakUiFixtures.active?(break_mode) do
      {:noreply, maybe_apply_portfolio_break_mode(socket, break_mode)}
    else
      {:noreply, maybe_apply_wallet_param(socket, params["wallet"])}
    end
  end

  defp maybe_apply_portfolio_break_mode(socket, break_mode) do
    if break_mode != socket.assigns[:break_ui_mode] do
      socket
      |> assign(break_ui_mode: break_mode, section_limits: %{})
      |> assign(BreakUiFixtures.portfolio(break_mode))
    else
      socket
    end
  end

  defp maybe_apply_wallet_param(socket, w) when is_binary(w) and w != "" do
    trimmed = String.trim(w)

    if xray_already_loaded?(socket.assigns, trimmed) do
      socket
    else
      socket |> assign(xray_query: trimmed) |> maybe_scan_xray(trimmed)
    end
  end

  defp maybe_apply_wallet_param(socket, _w), do: socket

  defp xray_already_loaded?(assigns, trimmed) do
    trimmed == assigns[:xray_query] and
      (assigns.xray.loading != nil or
         (assigns.xray.ok? and not is_nil(assigns.xray.result)))
  end

  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    target_tab = normalize_tab(tab)

    if connected?(socket) do
      {:noreply, push_patch(socket, to: portfolio_path(target_tab, socket.assigns[:xray_query]))}
    else
      {:noreply, assign(socket, active_tab: target_tab)}
    end
  end

  def handle_event("scan_wallet", %{"wallet" => w}, socket) when is_binary(w) do
    trimmed = String.slice(String.trim(w), 0, 128)

    socket =
      socket
      |> assign(
        active_tab: :xray,
        xray_query: trimmed,
        revoke_target: nil,
        rebalance_target: nil,
        repay_open?: false
      )
      |> maybe_scan_xray(trimmed, true)

    socket =
      if connected?(socket) do
        push_patch(socket, to: portfolio_path(:xray, trimmed))
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_event("open_revoke", %{"token" => tok, "spender" => sp}, socket) do
    target =
      case socket.assigns.xray do
        %AsyncResult{ok?: true, result: %{approvals: list}} when is_list(list) ->
          Enum.find(list, &(&1.token_address == tok and &1.spender_address == sp))

        _ ->
          nil
      end

    {:noreply, assign(socket, revoke_target: target)}
  end

  def handle_event("close_revoke", _, socket), do: {:noreply, assign(socket, revoke_target: nil)}

  def handle_event("open_rebalance", %{"product" => pid}, socket) do
    target =
      case socket.assigns.xray do
        %AsyncResult{ok?: true, result: %{earn_positions: list}} when is_list(list) ->
          Enum.find(list, &(&1.product_id == pid))

        _ ->
          nil
      end

    {:noreply, assign(socket, rebalance_target: target, repay_open?: false)}
  end

  def handle_event("close_rebalance", _, socket),
    do: {:noreply, assign(socket, rebalance_target: nil)}

  def handle_event("open_repay", _, socket),
    do: {:noreply, assign(socket, repay_open?: true, rebalance_target: nil)}

  def handle_event("close_repay", _, socket),
    do: {:noreply, assign(socket, repay_open?: false)}

  def handle_event("dismiss_done", _, socket), do: {:noreply, assign(socket, revoke_done: nil)}

  def handle_event("refresh", _, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]) do
      {:noreply, socket}
    else
      read_covered_calls(socket, [])
      read_exposure(socket)

      {:noreply,
       socket
       |> request_reads()
       |> read_option_deadlines()
       |> maybe_scan_xray(socket.assigns.xray_query, true)}
    end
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

  def handle_event("show_more_portfolio", %{"section" => section}, s) when is_binary(section) do
    limits =
      Map.update(
        s.assigns[:section_limits] || %{},
        section,
        @page_size + @page_step,
        &(&1 + @page_step)
      )

    {:noreply, assign(s, :section_limits, limits)}
  end

  def handle_info({:shared_reading, {:chain_head, _}}, s),
    do: {:noreply, s |> assign(:robinhood_clock, ChainHead.block("robinhood")) |> request_reads()}

  def handle_info({msg, _}, s) when msg in [:autolaunch_bid_changed, :bid_settlement_changed],
    do: {:noreply, s |> request_reads() |> RegentsWeb.TabBadge.notify(reason: "portfolio_bid")}

  def handle_info({:covered_calls_changed, sym, press}, s) do
    RegentsWeb.Autolaunch.CoveredCallComponent.broadcast_changed(sym, press)
    {:noreply, RegentsWeb.TabBadge.notify(s, reason: "covered_calls_changed")}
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

  def handle_info(:close_revoke, s), do: {:noreply, assign(s, revoke_target: nil)}
  def handle_info(:close_rebalance, s), do: {:noreply, assign(s, rebalance_target: nil)}
  def handle_info(:close_repay, s), do: {:noreply, assign(s, repay_open?: false)}

  def handle_info({msg, done}, s) when msg in [:revoke_done, :rebalance_done, :aave_repay_done] do
    {:noreply,
     s
     |> assign(revoke_target: nil, rebalance_target: nil, repay_open?: false, revoke_done: done)
     |> maybe_scan_xray(s.assigns.xray_query, true)}
  end

  def handle_async(:wallet_xray, {:ok, {:ok, snapshot}}, s),
    do: {:noreply, assign(s, xray: AsyncResult.ok(snapshot), xray_error: nil)}

  def handle_async(:wallet_xray, {:ok, {:error, reason}}, s) do
    {_, msg} = WalletXray.refusal(reason)

    {:noreply,
     assign(s, xray: AsyncResult.failed(AsyncResult.loading(), reason), xray_error: msg)}
  end

  def handle_async(:wallet_xray, {:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}

  def handle_async(:wallet_xray, {:exit, _}, s),
    do:
      {:noreply,
       assign(s,
         xray: AsyncResult.failed(AsyncResult.loading(), :chain_unavailable),
         xray_error: "Could not scan that Base wallet right now. Try again shortly."
       )}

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
    opens = if(Regents.Autolaunch.Prelaunch.read_only?(), do: "soon")
    auth = wallet_auth(assigns)

    cur_rows =
      Enum.map(
        Enum.sort_by(cur, &(&1.status == :active)),
        &base_bid_row(&1, assigns.books.result[&1.auction.id], assigns.rates)
      ) ++ Enum.map(Enum.sort_by(rh_cur, &(rh_action(&1) == nil)), &rh_bid_row(&1, assigns.rates))

    hist_rows =
      Enum.map(hist, &base_bid_row(&1, nil, assigns.rates)) ++
        Enum.map(rh_hist, &rh_bid_row(&1, assigns.rates))

    assigns =
      assigns
      |> assign_new(:active_tab, fn -> :xray end)
      |> assign_new(:earn_positions, fn -> %AsyncResult{} end)
      |> assign_new(:xray_query, fn -> "" end)
      |> assign_new(:xray, fn -> AsyncResult.ok(nil) end)
      |> assign_new(:xray_error, fn -> nil end)
      |> assign_new(:revoke_target, fn -> nil end)
      |> assign_new(:rebalance_target, fn -> nil end)
      |> assign_new(:repay_open?, fn -> false end)
      |> assign_new(:revoke_done, fn -> nil end)
      |> assign_new(:section_limits, fn -> %{} end)
      |> assign_portfolio_reads(reads)
      |> assign(
        positions: pos,
        current: cur,
        rh_all: rh_cur ++ rh_hist,
        cur_rows: cur_rows,
        hist_rows: hist_rows,
        rh?: rh?,
        holdings: assigns.token_holdings.result || [],
        opens: opens,
        human_id: auth.current_human_id,
        bid_ctx: %{opens: opens, auth: auth, account_control: assigns.account_control},
        auth: auth
      )

    ~H"""
    <section id="autolaunch-holdings" class="portfolio">
      <SwapForm.toast
        :if={@revoke_done}
        id="portfolio-revoke-done"
        title={@revoke_done.title}
        lines={[@revoke_done.line]}
      />
      <header class="portfolio__header">
        <div class="portfolio__intro">
          <h1>Wallet &amp; Portfolio</h1>
          <p class="portfolio__hint">
            Inspect any Base wallet’s spot balances, lending yields, Aave health factor, and token approvals — no sign-in required.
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
      <div :if={
        @human_id && assigns[:option_deadlines] && Regents.Autolaunch.Options.Config.enabled?()
      }>
        <.async_result :let={result} assign={@option_deadlines}>
          <:failed :let={_reason}>Unable to verify option deadlines. Refresh to try again.</:failed>
          <p :if={result.partial}>
            Some option deadlines could not be verified. Refresh to try again.
          </p>
          <RegentsWeb.Autolaunch.OptionsLive.deadline_summary warnings={result.deadline_warnings} />
        </.async_result>
      </div>
      <.summary
        :if={@account_control.kind != :sign_in}
        holdings={@token_holdings}
        rates={@rates}
        earn={@earn_positions}
      />
      <div id="portfolio-tabs" class="autolaunch-tabs" role="tablist" aria-label="Wallet views">
        <button
          type="button"
          role="tab"
          id="portfolio-tab-xray"
          aria-selected={to_string(@active_tab == :xray)}
          aria-controls="portfolio-panel-xray"
          phx-click="switch_tab"
          phx-value-tab="xray"
        >
          Wallet X-Ray
        </button>
        <button
          type="button"
          role="tab"
          id="portfolio-tab-positions"
          aria-selected={to_string(@active_tab == :positions)}
          aria-controls="portfolio-panel-positions"
          phx-click="switch_tab"
          phx-value-tab="positions"
        >
          Positions &amp; Launches
        </button>
      </div>
      <div
        :if={@active_tab == :xray}
        id="portfolio-panel-xray"
        class="portfolio__section"
        role="tabpanel"
        aria-labelledby="portfolio-tab-xray"
      >
        <.wallet_xray_panel
          query={@xray_query}
          xray={@xray}
          error={@xray_error}
          revoke_target={@revoke_target}
          rebalance_target={@rebalance_target}
          repay_open?={@repay_open?}
          section_limits={@section_limits}
          auth={@auth}
        />
        <.sign_in_prompt :if={@account_control.kind == :sign_in} />
      </div>
      <div
        :if={@active_tab == :positions}
        id="portfolio-panel-positions"
        class="portfolio__section"
        role="tabpanel"
        aria-labelledby="portfolio-tab-positions"
      >
        <%= if @account_control.kind == :sign_in do %>
          <.sign_in_prompt />
        <% else %>
          <section
            :if={
              @launch_rows != [] or @launch_drafts != [] or @launches_unavailable? or @launches_stale?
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
              <% visible_launches =
                Enum.take(@launch_rows, section_limit(@section_limits, "launches")) %>
              <table class="market-list__table portfolio__table portfolio__table--launches">
                <caption class="visually-hidden">Your launches</caption>
                <thead>
                  <tr>
                    <th :for={h <- ~w(Launch Kind Status)} scope="col">{h}</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={a <- visible_launches} class="market-list__row">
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
              <.section_pager
                shown={length(visible_launches)}
                total={length(@launch_rows)}
                singular="launch"
                plural="launches"
                section="launches"
              />
            </div>
            <div :if={@launch_drafts != []} class="portfolio__drafts">
              <% visible_drafts = Enum.take(@launch_drafts, section_limit(@section_limits, "drafts")) %>
              <p class="portfolio__hint">
                {if length(@launch_drafts) == 1,
                  do: "1 saved launch draft",
                  else: "#{grouped_int(length(@launch_drafts))} saved launch drafts"}
              </p>
              <ul class="portfolio__draft-list">
                <li :for={d <- visible_drafts} class="portfolio__draft-item">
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
                        data-img-fallback="monogram"
                      />
                      <span hidden={not is_nil(e.image)} data-img-fallback-target aria-hidden="true">{monogram(
                        e.name
                      )}</span>
                    </span>
                    <span class="portfolio__draft-label">
                      <strong title={e.name}>{e.name}</strong>
                      <small title={if e.symbol, do: "#{e.symbol} · #{e.kind}", else: e.kind}>{if e.symbol,
                        do: "#{e.symbol} · #{e.kind}",
                        else: e.kind}</small>
                    </span>
                  </span>
                  <.link navigate={e.path} class="rg-button rg-button--quiet">Continue creating</.link>
                </li>
              </ul>
              <.section_pager
                shown={length(visible_drafts)}
                total={length(@launch_drafts)}
                singular="saved launch draft"
                plural="saved launch drafts"
                section="drafts"
              />
            </div>
          </section>
          <section
            id="autolaunch-bid-positions"
            class="portfolio__section"
            aria-labelledby="portfolio-bids-title"
          >
            <h2 id="portfolio-bids-title" class="portfolio__title">Your bids</h2>
            <.read_note read={@bids} read_at={@read_at[:bids]} subject="Your bids" />
            <% visible_cur_rows = Enum.take(@cur_rows, section_limit(@section_limits, "open_bids")) %>
            <.bid_table
              :if={@cur_rows != [] || unread?(@rh?, @robinhood_positions)}
              caption="Your bids"
              rows={visible_cur_rows}
              ctx={@bid_ctx}
              skeleton?={@current == [] && unread?(@rh?, @robinhood_positions)}
            />
            <.section_pager
              shown={length(visible_cur_rows)}
              total={length(@cur_rows)}
              singular="open bid"
              plural="open bids"
              section="open_bids"
            />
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
              :if={read?(@bids) && @cur_rows == [] && (!@rh? || read?(@robinhood_positions))}
              class="market-list__scroll market-list__empty"
            >
              <h2>No open bids</h2><p>Your bids will appear here.</p>
              <.link navigate="/autolaunch/auctions" class="rg-button rg-button--secondary">Explore auctions</.link>
            </div>
            <Regent.Primitives.disclosure
              :if={@hist_rows != []}
              id="portfolio-history"
              class="portfolio__history"
              summary={"Past bids · #{ChainDisplay.count(length(@hist_rows))}"}
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <% visible_hist_rows =
                Enum.take(@hist_rows, section_limit(@section_limits, "past_bids")) %>
              <.bid_table
                caption="Past bids"
                rows={visible_hist_rows}
                ctx={@bid_ctx}
                skeleton?={false}
              />
              <.section_pager
                shown={length(visible_hist_rows)}
                total={length(@hist_rows)}
                singular="past bid"
                plural="past bids"
                section="past_bids"
              />
            </Regent.Primitives.disclosure>
          </section>
          <.live_component
            :if={Regents.Autolaunch.CoveredCalls.Deployment.enabled?()}
            module={RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent}
            id="portfolio-covered-calls"
            session_lease={@session_lease}
            current_human_id={@human_id}
          />
          <section
            :if={Regents.Autolaunch.Options.Config.enabled?()}
            id="portfolio-options-link"
            class="portfolio__section"
            aria-labelledby="portfolio-options-title"
          >
            <h2 id="portfolio-options-title" class="portfolio__title">Options &amp; deadlines</h2>
            <p class="portfolio__hint">
              Track options positions and exercise deadlines across venues. Covered Calls V2
              balances stay listed above and are never double-counted.
            </p>
            <div class="portfolio__buttons">
              <.link
                navigate="/autolaunch/options?tab=positions"
                class="rg-button rg-button--secondary"
              >
                Open Options positions
              </.link>
            </div>
          </section>
          <.live_component
            :if={Regents.Autolaunch.Exposure.Deployment.enabled?()}
            module={RegentsWeb.Autolaunch.ExposurePortfolioComponent}
            id="portfolio-exposure"
            current_human_id={@human_id}
          />
          <section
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
              <% visible_holdings = Enum.take(@holdings, section_limit(@section_limits, "holdings")) %>
              <table class="market-list__table portfolio__table portfolio__table--tokens">
                <caption class="visually-hidden">Your tokens</caption>
                <thead>
                  <tr>
                    <th :for={h <- ~w(Token Held Staked Rewards)} scope="col">{h}</th>
                  </tr>
                </thead>
                <.holding
                  :for={h <- visible_holdings}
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
              <.section_pager
                shown={length(visible_holdings)}
                total={length(@holdings)}
                singular="token"
                plural="tokens"
                section="holdings"
              />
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
        <% end %>
      </div>
      <.dialog
        dialog={@dialog}
        positions={@positions}
        robinhood={@rh_all}
        holdings={@holdings}
        observed={@robinhood_clock}
        auth={@auth}
      />
    </section>
    """
  end

  defp sign_in_prompt(assigns) do
    ~H"""
    <section class="rg-panel rg-panel--surface portfolio__sign-in">
      <h2>Sign in to see your portfolio</h2>
      <p class="portfolio__hint">
        Track your wallet’s auction bids, token holdings, launch drafts, and available claims. Live Base Earn and borrow positions appear directly inside Wallet X-Ray.
      </p>
      <Regent.Primitives.button
        type="button"
        class="account-control__sign-in"
        data-account-target="sign-in"
      >Sign in</Regent.Primitives.button>
      <.link navigate="/autolaunch/app" class="standalone-link">Keep exploring</.link>
    </section>
    """
  end

  defp bid_table(assigns) do
    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table portfolio__table">
        <caption class="visually-hidden">{@caption}</caption>
        <thead>
          <tr>
            <th :for={h <- ["Token", "Your bid", "Max price", "Action", "Status"]} scope="col">
              {h}
            </th>
          </tr>
        </thead>
        <.bid_row :for={r <- @rows} row={r} ctx={@ctx} />
        <tbody :if={@skeleton?}>
          <tr class="market-list__skeleton" aria-hidden="true">
            <td colspan="5"><span class="loading-block"></span></td>
          </tr>
        </tbody>
      </table>
    </div>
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
              disabled={!!@ctx.opens}
            >Bid more</Regent.Primitives.button>
            <.link navigate={@row.details_path} class="rg-button rg-button--quiet">Details</.link>
            <ShareDialog.share_launch
              :if={@row.auction}
              id={"portfolio-share-#{@row.key}"}
              auction={@row.auction}
              account_control={@ctx.account_control}
            />
          </div>
        </td>
        <td>
          <.auction_status
            :if={@row.auction}
            id={"portfolio-time-#{@row.key}"}
            auction={@row.auction}
          /><span :if={!@row.auction}>—</span>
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
            {@ctx.auth}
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
    <tbody id={@id}>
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
          <span :if={@holding.claimable == []}>—</span>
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
              :for={{dir, lbl, var} <- [{"buy", "Buy", "primary"}, {"sell", "Sell", "secondary"}]}
              :if={@tradable?}
              variant={var}
              phx-click="open_trade"
              phx-value-id={@token.id}
              phx-value-direction={dir}
              disabled={!!@opens}
            >{lbl}</Regent.Primitives.button>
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

    ~H'<.bid_modal :if={@a} id={"portfolio-bid-#{@a.id}"} auction={@a} page={:portfolio} {@auth} />'
  end

  defp dialog(%{dialog: %{kind: :settle, id: id}} = assigns) do
    assigns = assign(assigns, :p, Enum.find(assigns.positions, &(&1.id == id)))
    ~H'<.settlement_modal :if={@p} id={"portfolio-settle-#{@p.id}"} position={@p} {@auth} />'
  end

  defp dialog(%{dialog: %{kind: :robinhood, id: id, mode: mode}} = assigns) do
    pos = Enum.find(assigns.robinhood, &(&1.listing && &1.listing.id == id))
    l = pos && pos.listing

    assigns =
      assign(assigns,
        l: l,
        mode: mode,
        ended: if(l && mode == "settle", do: BidComponent.ended_copy(l)),
        stake: if(l && pos.token, do: Paths.token_stake(l))
      )

    ~H'<.robinhood_bid_modal
  :if={@l}
  id={"portfolio-robinhood-#{@mode}-#{@l.id}"}
  auction={@l}
  ended={@ended}
  stake_path={@stake}
  page={:portfolio}
  observed={@observed}
  {@auth}
/>'
  end

  defp dialog(%{dialog: %{kind: :trade, id: id, direction: dir}} = assigns) do
    assigns =
      assign(assigns,
        tok: Enum.find_value(assigns.holdings, &(&1.token && &1.token.id == id && &1.token)),
        dir: dir
      )

    ~H'<.swap_modal
  :if={@tok}
  id={"portfolio-trade-#{@dir}-#{@tok.id}"}
  token={@tok}
  direction={@dir}
  portfolio={false}
  {@auth}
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

  defp base_standing(%{status: :active}, nil, _), do: terminal_standing(:ended)
  defp base_standing(%{status: s}, _, _), do: terminal_standing(s)

  defp rh_standing(%{standing: s}) when s in [:in, :sharing, :outbid], do: book_standing(s)

  defp rh_standing(%{standing: :refundable, refundable: a, stock_symbol: s}),
    do: {"#{a} #{s} to withdraw", "info"}

  defp rh_standing(%{standing: :graduated, stock_symbol: s}),
    do: {"Unspent #{s} to withdraw", "info"}

  defp rh_standing(%{standing: :claimable}), do: {"Tokens ready to claim", "info"}
  defp rh_standing(%{standing: s}), do: terminal_standing(s)

  defp terminal_standing(:ended), do: {"Bidding ended", "neutral"}

  defp terminal_standing(s) when s in [:awaiting_claim, :filled],
    do: {"Tokens claimable soon", "info"}

  defp terminal_standing(s) when s in [:claimed, :returned], do: {"Completed", "success"}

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
      <% read_dt = valid_datetime(@read_at) %>
      {@subject} could not be updated just now.{if read_dt,
        do: " These are from #{Calendar.strftime(read_dt, "%H:%M UTC")}."}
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

    times =
      (Enum.map(lreads, & &1.read_at) ++ Map.values(Map.take(assigns.read_at, reads)))
      |> Enum.filter(&valid_timestamp?/1)

    assign(assigns,
      refreshing?: Enum.any?(reads, &assigns[&1].loading),
      incomplete?: Enum.any?(reads, &assigns[&1].failed) || unavail? || stale?,
      launch_rows: assigns.created_auctions.value || [],
      launch_drafts: (assigns.agent_drafts.value || []) ++ (assigns.stocks_draft.value || []),
      launches_unavailable?: unavail?,
      launches_stale?: stale?,
      updated_at: if(done? and times != [], do: Enum.min(times, DateTime))
    )
  end

  defp unread?(shown?, r), do: shown? and r.loading != nil and is_nil(r.result)

  defp clear_wallet_state(socket) do
    @chain_reads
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

  defp read_option_deadlines(socket) do
    actor = human_actor(socket.assigns.access_context)

    if actor && Regents.Autolaunch.Options.Config.enabled?() do
      assign_async(socket, :option_deadlines, fn -> option_deadlines(actor) end)
    else
      socket
    end
  end

  defp option_deadlines(actor) do
    with {:ok, data} <- Regents.Autolaunch.Options.options_positions(%{}, actor: actor) do
      {:ok, %{option_deadlines: Map.take(data, [:deadline_warnings, :partial])}}
    end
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

  defp present_or_nil(v), do: if(is_binary(v) and String.trim(v) != "", do: String.trim(v))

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
         Regents.Autolaunch.CoveredCalls.Deployment.enabled?() do
      send_update(
        RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent,
        Keyword.merge([id: "portfolio-covered-calls", read: true], only)
      )
    end
  end

  defp read_exposure(s) do
    if s.assigns.account_control.kind != :sign_in and
         Regents.Autolaunch.Exposure.Deployment.enabled?() do
      send_update(RegentsWeb.Autolaunch.ExposurePortfolioComponent,
        id: "portfolio-exposure",
        read: true
      )
    end
  end

  defp normalize_tab("positions"), do: :positions
  defp normalize_tab(_), do: :xray

  defp portfolio_path(tab, wallet) do
    params =
      []
      |> then(&if(tab == :positions, do: [{"tab", "positions"} | &1], else: &1))
      |> then(fn acc ->
        case String.trim(to_string(wallet || "")) do
          "" -> acc
          w -> [{"wallet", w} | acc]
        end
      end)
      |> Enum.reverse()

    case params do
      [] -> "/autolaunch/portfolio"
      list -> "/autolaunch/portfolio?" <> URI.encode_query(list)
    end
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

  defp maybe_scan_xray(socket, query, fresh? \\ false)

  defp maybe_scan_xray(socket, query, fresh?) when is_binary(query) do
    trimmed = String.trim(query)

    if trimmed == "" do
      socket
      |> cancel_async(:wallet_xray)
      |> assign(xray: AsyncResult.ok(nil), xray_error: nil)
    else
      socket
      |> cancel_async(:wallet_xray)
      |> assign(xray: AsyncResult.loading(), xray_error: nil)
      |> start_async(:wallet_xray, fn -> WalletXray.scan(trimmed, fresh: fresh?) end)
    end
  end

  defp maybe_scan_xray(socket, _, _), do: socket

  defp wallet_xray_panel(assigns) do
    ~H"""
    <section
      id="wallet-xray"
      class="rg-panel rg-panel--surface portfolio__xray"
      aria-labelledby="wallet-xray-title"
    >
      <div class="portfolio__xray-head">
        <div>
          <h2 id="wallet-xray-title" class="portfolio__title">Base Wallet X-Ray</h2>
          <p class="portfolio__hint">
            One Base block read for spot tokens, Earn yield, Aave V3 Health Factor, and ERC-20 approvals.
          </p>
        </div>
        <form id="wallet-xray-form" class="portfolio__xray-form" phx-submit="scan_wallet">
          <label for="wallet-xray-input" class="visually-hidden">Base wallet address or ENS name</label>
          <input
            id="wallet-xray-input"
            name="wallet"
            type="text"
            value={@query}
            placeholder="0x…, name.base.eth, or name.eth"
            maxlength="128"
            autocomplete="off"
            spellcheck="false"
          />
          <Regent.Primitives.button type="submit" id="wallet-xray-submit">
            Scan Base wallet
          </Regent.Primitives.button>
        </form>
      </div>

      <p :if={@xray.loading} class="portfolio__hint" role="status" aria-busy="true">
        Reading Base spot balances, lending vaults, Aave health, and token approvals…
      </p>
      <p :if={@error} class="token-swap__error" role="alert">{@error}</p>

      <div :if={@xray.ok? and is_map(@xray.result)} class="portfolio__xray-body">
        <% data = @xray.result %>
        <% {primary_spot, dust_spot} = split_dust_balances(data.spot_balances) %>
        <div class="portfolio__xray-identity">
          <div class="portfolio__xray-who">
            <strong
              :if={data.input_name}
              class="portfolio__xray-name"
              title={data.input_name}
            >
              {middle_truncate_name(data.input_name)}
            </strong>
            <code class="portfolio__xray-addr" title={data.address}>{RegentFormat.short_address(
              data.address
            )}</code>
            <Regent.Primitives.copy_icon
              id="wallet-xray-copy-addr"
              text={data.address}
              label="Copy resolved Base address"
            />
            <a
              href={"https://basescan.org/address/#{data.address}"}
              target="_blank"
              rel="noopener noreferrer"
              class="portfolio__xray-link"
            >Basescan ↗</a>
          </div>
          <span :if={data[:block]} class="portfolio__hint portfolio__num">
            Base block {ChainDisplay.count(data.block.number)}
          </span>
        </div>
        <p :if={data.summary.warning} class="token-swap__error" role="alert">
          {data.summary.warning}
        </p>
        <dl class="portfolio__xray-metrics">
          <div>
            <dt>Base net worth</dt>
            <dd>
              {if data.summary.net_worth_usd,
                do: ChainDisplay.usd(data.summary.net_worth_usd),
                else: "Incomplete"}
            </dd>
          </div>
          <div>
            <dt title="Spot USDC, EURC, DAI, USDT, USDS, ETH, WETH, and cbBTC not earning yield in Base vaults.">
              Idle yieldable
            </dt>
            <dd>
              {if data.summary.idle_cash_usd,
                do: ChainDisplay.usd(data.summary.idle_cash_usd),
                else: "Incomplete"}
            </dd>
          </div>
          <div>
            <dt>Earn supplied</dt>
            <dd>
              {if data.summary.earn_usd,
                do: ChainDisplay.usd(data.summary.earn_usd),
                else: "Incomplete"}
            </dd>
          </div>
          <div>
            <dt>Aave health factor</dt>
            <dd class={"portfolio__hf portfolio__hf--#{data.summary.health_status}"}>
              {health_factor_label(data.summary)}
            </dd>
          </div>
          <div>
            <dt>Active approvals</dt>
            <dd>
              {approvals_metric_label(data.summary, data.approvals)}
              <span
                :if={
                  is_integer(data.summary.unlimited_approvals) and
                    data.summary.unlimited_approvals > 0
                }
                class="portfolio__hint"
              >
                ({ChainDisplay.count(data.summary.unlimited_approvals)} unlimited)
              </span>
            </dd>
          </div>
        </dl>

        <div
          :if={data.recommendations != []}
          class="portfolio__xray-recs"
          aria-label="Recommendations"
        >
          <% visible_recs = Enum.take(data.recommendations, section_limit(@section_limits, "recs")) %>
          <article
            :for={rec <- visible_recs}
            class={"portfolio__rec portfolio__rec--#{rec.severity}"}
          >
            <div>
              <strong title={rec.title}>{rec.title}</strong>
              <p class="portfolio__hint" title={rec.detail}>{rec.detail}</p>
            </div>
            <.link
              :if={String.starts_with?(rec.action_url, "/")}
              navigate={rec.action_url}
              class="rg-button rg-button--secondary"
            >{rec.action_label}</.link>
            <a
              :if={String.starts_with?(rec.action_url, "#")}
              href={rec.action_url}
              class="rg-button rg-button--secondary"
            >{rec.action_label}</a>
          </article>
          <.section_pager
            shown={length(visible_recs)}
            total={length(data.recommendations)}
            singular="recommendation"
            plural="recommendations"
            section="recs"
          />
        </div>

        <div :if={data.spot_balances != []} class="portfolio__section">
          <h3 class="portfolio__subtitle">Spot balances</h3>
          <div :if={primary_spot != []} class="market-list__scroll">
            <% visible_spot = Enum.take(primary_spot, section_limit(@section_limits, "spot")) %>
            <.xray_spot_table rows={visible_spot} />
            <.section_pager
              shown={length(visible_spot)}
              total={length(primary_spot)}
              singular="spot balance"
              plural="spot balances"
              section="spot"
            />
          </div>
          <Regent.Primitives.disclosure
            :if={dust_spot != []}
            id="wallet-xray-dust"
            class="portfolio__dust"
            summary={"#{ChainDisplay.count(length(dust_spot))} dust #{pluralize(length(dust_spot), "balance", "balances")} (< $0.01)"}
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <div class="market-list__scroll">
              <% visible_dust = Enum.take(dust_spot, section_limit(@section_limits, "dust")) %>
              <.xray_spot_table rows={visible_dust} />
              <.section_pager
                shown={length(visible_dust)}
                total={length(dust_spot)}
                singular="dust balance"
                plural="dust balances"
                section="dust"
              />
            </div>
          </Regent.Primitives.disclosure>
        </div>

        <div
          :if={
            data.earn_positions != [] or data.borrow_positions.aave_v3.status != "no_debt" or
              data.borrow_positions.compound_v3 != [] or
              "compound_v3" in data.summary.incomplete_reads
          }
          class="portfolio__section"
        >
          <div class="portfolio__xray-identity">
            <h3 class="portfolio__subtitle">Earn &amp; borrow positions</h3>
            <.link :if={Earn.Catalog.enabled?()} navigate="/autolaunch/earn" class="standalone-link">
              Explore all Earn vaults
            </.link>
          </div>
          <.live_component
            :if={@rebalance_target}
            module={RebalanceComponent}
            id="portfolio-rebalance-panel"
            source_position={@rebalance_target}
            session_lease={@auth.session_lease}
            current_human_id={@auth.current_human_id}
          />
          <.live_component
            :if={
              @repay_open? and
                data.borrow_positions.aave_v3.status in ["safe", "watch", "at_risk"]
            }
            module={AaveRepayComponent}
            id="portfolio-aave-repay-panel"
            aave={data.borrow_positions.aave_v3}
            session_lease={@auth.session_lease}
            current_human_id={@auth.current_human_id}
          />
          <div class="market-list__scroll">
            <table class="market-list__table portfolio__table portfolio__table--xray">
              <thead>
                <tr>
                  <th scope="col">Protocol</th>
                  <th scope="col">Position</th>
                  <th scope="col">Value</th>
                  <th scope="col">Action</th>
                </tr>
              </thead>
              <tbody>
                <% visible_earn =
                  Enum.take(data.earn_positions, section_limit(@section_limits, "earn")) %>
                <tr :for={pos <- visible_earn} class="market-list__row">
                  <th scope="row"><strong title={pos.market}>{pos.market}</strong></th>
                  <td class="portfolio__num" title={pos.balance}>
                    {ChainDisplay.compact_decimal(pos.balance)} {pos.asset}
                    <small :if={pos.apy_percent} class="portfolio__hint">
                      ({grouped_decimal_str(:erlang.float_to_binary(pos.apy_percent / 1, decimals: 2))}% APY)
                    </small>
                  </td>
                  <td class="portfolio__num">
                    {if pos.usd_value, do: ChainDisplay.usd(pos.usd_value), else: "—"}
                  </td>
                  <td class="portfolio__action">
                    <Regent.Primitives.button
                      type="button"
                      variant="secondary"
                      phx-click="open_rebalance"
                      phx-value-product={pos.product_id}
                    >Switch yield</Regent.Primitives.button>
                    <.link navigate={pos.manage_url} class="rg-button rg-button--quiet">Manage</.link>
                  </td>
                </tr>
                <tr
                  :if={data.borrow_positions.aave_v3.status in ["safe", "watch", "at_risk"]}
                  class="market-list__row"
                >
                  <th scope="row"><strong>Aave V3 Borrow (Base)</strong></th>
                  <td class="portfolio__num" title={data.borrow_positions.aave_v3.health_factor}>
                    Debt {ChainDisplay.usd(data.borrow_positions.aave_v3.debt_usd)} · HF {format_health_factor(
                      data.borrow_positions.aave_v3.health_factor
                    )}
                  </td>
                  <td class="portfolio__num">
                    Collateral {ChainDisplay.usd(data.borrow_positions.aave_v3.collateral_usd)}
                  </td>
                  <td class="portfolio__action">
                    <Regent.Primitives.button
                      type="button"
                      variant="secondary"
                      phx-click="open_repay"
                    >Repay debt</Regent.Primitives.button>
                  </td>
                </tr>
                <tr
                  :if={data.borrow_positions.aave_v3.status == "unknown"}
                  class="market-list__row"
                >
                  <th scope="row"><strong>Aave V3 Borrow (Base)</strong></th>
                  <td class="portfolio__num">Debt &amp; health unknown</td>
                  <td class="portfolio__num">—</td>
                  <td class="portfolio__action">
                    <span class="portfolio__hint">Read failed — rescan to retry</span>
                  </td>
                </tr>
                <% visible_compound =
                  Enum.take(
                    data.borrow_positions.compound_v3,
                    section_limit(@section_limits, "compound")
                  ) %>
                <tr :for={cb <- visible_compound} class="market-list__row">
                  <th scope="row">
                    <strong title={"#{cb.market} Borrow"}>{cb.market} Borrow</strong>
                  </th>
                  <td class="portfolio__num" title={cb.debt}>
                    {ChainDisplay.compact_decimal(cb.debt)} {cb.asset}
                  </td>
                  <td class="portfolio__num">
                    {if cb.usd_value, do: ChainDisplay.usd(cb.usd_value), else: "—"}
                  </td>
                  <td class="portfolio__action">
                    <.link navigate="/autolaunch/earn" class="rg-button rg-button--secondary">Manage</.link>
                  </td>
                </tr>
                <tr
                  :if={"compound_v3" in data.summary.incomplete_reads}
                  class="market-list__row"
                >
                  <th scope="row"><strong>Compound III Borrow (Base)</strong></th>
                  <td class="portfolio__num">Debt unknown</td>
                  <td class="portfolio__num">—</td>
                  <td class="portfolio__action">
                    <span class="portfolio__hint">Read failed — rescan to retry</span>
                  </td>
                </tr>
              </tbody>
            </table>
            <.section_pager
              shown={length(visible_earn)}
              total={length(data.earn_positions)}
              singular="Earn position"
              plural="Earn positions"
              section="earn"
            />
            <.section_pager
              shown={length(visible_compound)}
              total={length(data.borrow_positions.compound_v3)}
              singular="Compound III borrow position"
              plural="Compound III borrow positions"
              section="compound"
            />
          </div>
        </div>
        <p
          :if={
            Earn.Catalog.enabled?() and data.earn_positions == [] and
              data.borrow_positions.aave_v3.status == "no_debt" and
              data.borrow_positions.compound_v3 == [] and
              "compound_v3" not in data.summary.incomplete_reads
          }
          class="portfolio__hint"
        >
          No active Base Earn or borrow positions found for this wallet.
          <.link navigate="/autolaunch/earn" class="standalone-link">Compare live Earn vaults</.link>
        </p>

        <div id="wallet-xray-approvals" class="portfolio__section">
          <h3 class="portfolio__subtitle">Base token approvals</h3>
          <p :if={data.summary.approvals_status == "unknown"} class="portfolio__hint">
            Base token allowance reads failed. Active approvals are unknown — rescan to retry.
          </p>
          <p :if={data.summary.approvals_status == "incomplete"} class="portfolio__hint">
            Some Base token allowance reads failed; active approvals shown below are incomplete.
          </p>
          <p
            :if={data.summary.approvals_status == "ok" and data.approvals == []}
            class="portfolio__hint"
          >
            No active allowances found across known Base routers and lending pools.
          </p>
          <.live_component
            :if={@revoke_target}
            module={RevokeComponent}
            id="portfolio-revoke-panel"
            token_symbol={@revoke_target.token_symbol}
            token_address={@revoke_target.token_address}
            spender_label={@revoke_target.spender_label}
            spender_address={@revoke_target.spender_address}
            allowance={@revoke_target.allowance}
            session_lease={@auth.session_lease}
            current_human_id={@auth.current_human_id}
          />
          <div :if={data.approvals != []} class="market-list__scroll">
            <table class="market-list__table portfolio__table portfolio__table--xray">
              <thead>
                <tr>
                  <th scope="col">Token</th>
                  <th scope="col">Spender</th>
                  <th scope="col">Allowance</th>
                  <th scope="col">Action</th>
                </tr>
              </thead>
              <tbody>
                <% visible_approvals =
                  Enum.take(data.approvals, section_limit(@section_limits, "approvals")) %>
                <tr :for={row <- visible_approvals} class="market-list__row">
                  <th scope="row"><strong title={row.token_symbol}>{row.token_symbol}</strong></th>
                  <td class="portfolio__spender" title={row.spender_label}>{row.spender_label}</td>
                  <td class="portfolio__num" title={row.allowance}>
                    <span class={
                      if row.unlimited?,
                        do: "portfolio__tag portfolio__tag--warn",
                        else: "portfolio__tag"
                    }>
                      {if row.unlimited?, do: row.allowance, else: compact_amount(row.allowance)}
                    </span>
                  </td>
                  <td class="portfolio__action">
                    <Regent.Primitives.button
                      type="button"
                      variant="secondary"
                      phx-click="open_revoke"
                      phx-value-token={row.token_address}
                      phx-value-spender={row.spender_address}
                    >Revoke</Regent.Primitives.button>
                  </td>
                </tr>
              </tbody>
            </table>
            <.section_pager
              shown={length(visible_approvals)}
              total={length(data.approvals)}
              singular="active approval"
              plural="active approvals"
              section="approvals"
            />
          </div>
        </div>
      </div>
    </section>
    """
  end

  defp section_limit(limits, key) when is_map(limits), do: Map.get(limits, key, @page_size)
  defp section_limit(_, _), do: @page_size

  defp section_pager(assigns) do
    ~H"""
    <div :if={@total > @shown} class="market-list__more">
      <p class="portfolio__hint">
        Showing 1–{grouped_int(@shown)} of {grouped_int(@total)} {pluralize(
          @total,
          @singular,
          @plural
        )}.
      </p>
      <Regent.Primitives.button
        type="button"
        variant="secondary"
        phx-click="show_more_portfolio"
        phx-value-section={@section}
      >
        Show more
      </Regent.Primitives.button>
    </div>
    """
  end

  defp health_factor_label(%{health_status: "unknown"}), do: "Unknown"
  defp health_factor_label(%{health_status: "no_debt"}), do: "No debt"
  defp health_factor_label(%{health_factor: hf}) when not is_nil(hf), do: format_health_factor(hf)
  defp health_factor_label(_), do: "Unknown"

  defp format_health_factor(hf) when is_binary(hf) do
    trimmed = String.trim(hf)
    if trimmed == "", do: "—", else: round_decimal(trimmed, 2)
  end

  defp format_health_factor(hf) when is_number(hf) or is_struct(hf, Decimal),
    do: round_decimal(hf, 2)

  defp format_health_factor(_), do: "—"

  defp approvals_metric_label(%{active_approvals: count}, _approvals) when is_integer(count),
    do: ChainDisplay.count(count)

  defp approvals_metric_label(%{approvals_status: "incomplete"}, approvals) when approvals != [],
    do: "Incomplete (#{ChainDisplay.count(length(approvals))}+)"

  defp approvals_metric_label(_, _), do: "Unknown"

  defp xray_spot_table(assigns) do
    ~H"""
    <table class="market-list__table portfolio__table portfolio__table--xray">
      <thead>
        <tr>
          <th scope="col">Asset</th>
          <th scope="col">Balance</th>
          <th scope="col">Value</th>
          <th scope="col">Actions</th>
        </tr>
      </thead>
      <tbody>
        <tr :for={row <- @rows} class="market-list__row">
          <th scope="row">
            <strong title={row.symbol}>{row.symbol}</strong>
            <small class="portfolio__hint" title={row.name}>{row.name}</small>
          </th>
          <td class="portfolio__num" title={row.balance}>
            {ChainDisplay.compact_decimal(row.balance)}
          </td>
          <td class="portfolio__num">
            {if row.usd_value, do: ChainDisplay.usd(row.usd_value), else: "—"}
          </td>
          <td class="portfolio__action portfolio__action--spot">
            <.link navigate={row.trade_url} class="rg-button rg-button--secondary">Swap</.link>
            <.link
              :if={row.earn_url}
              navigate={row.earn_url}
              class="rg-button rg-button--quiet portfolio__action-secondary"
            >Earn</.link>
            <span :if={!row.earn_url} class="portfolio__action-spacer" aria-hidden="true"></span>
          </td>
        </tr>
      </tbody>
    </table>
    """
  end

  defp split_dust_balances(rows) when is_list(rows) do
    Enum.split_with(rows, &(&1.usd_value != "0.00"))
  end

  defp split_dust_balances(_), do: {[], []}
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
  def update(%{read: true}, socket), do: {:ok, read(socket)}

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
        <span role="alert">{if @unread > 0 && @unread < @total && !@holdings.failed,
          do: "Some series couldn't be read. Showing the positions that loaded.",
          else: "Your After-hours and Market-hours tokens couldn't be read just now."}</span>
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
              <th :for={h <- ["Series", "After-hours", "Market-hours", "Value"]} scope="col">{h}</th>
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
                <.link navigate={series_path(h)} class="rg-button rg-button--secondary">{action_word(
                  h
                )}</.link>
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

  defp action_word(h), do: if(redeemable?(h), do: "Redeem", else: "View series")
  defp redeemable?(%{redeemable: %{overnight: o, session: s}}), do: o > 0 or s > 0

  defp series_path(h),
    do:
      ~p"/autolaunch/stock/isolated-afters?#{[series: h.series.address] ++ if(redeemable?(h), do: [tab: "redeem"], else: [])}"

  defp value(%{series: %{settled: 0}}), do: "—"

  defp value(%{series: %{status: :ended} = s, redeemable: %{paid: p}}),
    do: "#{F.tokens(p, s.stock.decimals)} #{s.stock.symbol}"

  defp value(%{series: s} = h),
    do: F.usd(div(h.overnight * s.night + h.session * s.day, Integer.pow(10, s.stock.decimals)))
end
