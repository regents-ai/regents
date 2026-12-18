defmodule RegentsWeb.Autolaunch.CoveredCallsLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [
      current_human_id: 1,
      grouped_decimal_str: 1,
      grouped_int: 1,
      pluralize: 3,
      valid_datetime: 1,
      valid_timestamp?: 1
    ]

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regent.Primitives, as: P
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Book, Chain, Deployment, PriceLine, Quote, Terms}
  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, CoveredCallComponent}
  alias RegentsWeb.Autolaunch.Components.{BidPlaced, PriceChart, ShareDialog, SwapForm}
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F
  alias RegentsWeb.{NotFoundError, Read}

  @ticket %{"amount" => "", "expiry" => nil, "strike" => "1", "custom" => "", "premium" => nil}
  @presets ~w(0 1 2)
  @max_offer_id 2 ** 256 - 1
  @offers_page_size 25
  @chain_unreadable ~w(chain_unavailable invalid_chain_response invalid_block_header wrong_chain)a
  @base_spec %{
    seller?: false,
    balance: nil,
    strike_label: "Strike",
    break_even: nil,
    follow: nil,
    receipt_tag: :h4,
    tip: nil,
    refused: nil,
    note: nil,
    buyer_first: nil,
    max: nil,
    too_many: false,
    unlisted: nil
  }

  def mount(params, _session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stock/covered-call"))
       |> assign(
         share: nil,
         tab: :sell,
         selected: nil,
         bid: nil,
         linked: nil,
         done: nil,
         due: nil,
         fields: %{sell: @ticket, bid: @ticket},
         balance: nil,
         exercise_by: nil,
         buy: nil,
         sale: "",
         listings_limit: @offers_page_size,
         bids_limit: @offers_page_size,
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.covered_calls(break_mode))}
    else
      mount_live_covered_calls(socket)
    end
  end

  defp mount_live_covered_calls(socket) do
    with true <- Deployment.enabled?(),
         {:ok, %{chain_id: cid, markets: [m | _]}} <- Deployment.current() do
      if connected?(socket) do
        Phoenix.PubSub.subscribe(Regents.PubSub, "covered_calls:" <> m.symbol)
        SharedReading.subscribe(PriceLine.key(m.symbol))
      end

      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stock/covered-call"))
       |> assign(
         share:
           if(!connected?(socket),
             do: RegentsWeb.Autolaunch.ShareCard.market_meta(:covered_calls, m.symbol)
           ),
         market: m,
         chain_id: cid,
         book: AsyncResult.loading(),
         quote: %Read{},
         tab: :sell,
         selected: nil,
         bid: nil,
         linked: nil,
         done: nil,
         due: nil,
         fields: %{sell: @ticket, bid: @ticket},
         balance: nil,
         exercise_by: nil,
         buy: nil,
         sale: "",
         line: PriceLine.line(m.symbol),
         listings_limit: @offers_page_size,
         bids_limit: @offers_page_size,
         break_ui_mode: :demo
       )
       |> read_book()}
    else
      _ -> raise NotFoundError
    end
  end

  def handle_params(params, _uri, socket) do
    sel = chosen(params["listing"])
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) do
      socket =
        if break_mode != socket.assigns[:break_ui_mode] do
          socket
          |> assign(
            fields: %{sell: @ticket, bid: @ticket},
            listings_limit: @offers_page_size,
            bids_limit: @offers_page_size,
            break_ui_mode: break_mode
          )
          |> assign(BreakUiFixtures.covered_calls(break_mode))
        else
          socket
        end

      {:noreply,
       socket
       |> assign(tab: tab(params["tab"], sel), selected: sel, bid: chosen(params["bid"]))
       |> opened(socket.assigns)
       |> forget_balance()}
    else
      {:noreply,
       socket
       |> assign(tab: tab(params["tab"], sel), selected: sel, bid: chosen(params["bid"]))
       |> opened(socket.assigns)
       |> forget_balance()
       |> read_quote()
       |> reread()}
    end
  end

  def handle_event("refresh", _, s) do
    if BreakUiFixtures.active?(s.assigns[:break_ui_mode]) do
      {:noreply, s}
    else
      Regents.Chain.Refresh.request(:autolaunch, s.assigns.chain_id)

      s =
        if match?(%{result: {:error, r}} when r in @chain_unreadable, s.assigns.linked),
          do: assign(s, linked: nil),
          else: s

      {:noreply, read_book(s)}
    end
  end

  def handle_event("dismiss_done", _, s), do: {:noreply, assign(s, done: nil)}
  def handle_event("sell" <> ev, p, s), do: {:noreply, edit(s, :sell, ev, p)}
  def handle_event("bid" <> ev, p, s), do: {:noreply, edit(s, :bid, ev, p)}
  def handle_event("buy", %{"amount" => a}, s), do: {:noreply, assign(s, buy: a)}
  def handle_event("sale", %{"amount" => a}, s), do: {:noreply, assign(s, sale: a)}

  def handle_event("mode", %{"mode" => m}, s) when m in ~w(buy bid),
    do: {:noreply, push_patch(s, to: calls_path(s.assigns) <> "?tab=" <> m)}

  def handle_event("show_more_offers", %{"kind" => "listing"}, s) do
    limit = Map.get(s.assigns, :listings_limit, @offers_page_size)
    {:noreply, assign(s, :listings_limit, limit + @offers_page_size)}
  end

  def handle_event("show_more_offers", %{"kind" => "bid"}, s) do
    limit = Map.get(s.assigns, :bids_limit, @offers_page_size)
    {:noreply, assign(s, :bids_limit, limit + @offers_page_size)}
  end

  def handle_info({:covered_calls_changed, sym, press}, s) do
    CoveredCallComponent.broadcast_changed(sym, press)
    {:noreply, RegentsWeb.TabBadge.notify(s, reason: "covered_calls_changed")}
  end

  def handle_info({:covered_call_pressed, _}, s), do: {:noreply, read_book(s)}

  def handle_info({:covered_call_wallet, _, nil}, s),
    do: {:noreply, assign(s, balance: nil, exercise_by: nil)}

  def handle_info({:covered_call_wallet, _, w}, s),
    do: {:noreply, assign(s, balance: w.balance, exercise_by: w.exercise_by)}

  def handle_info({:shared_reading, _}, s),
    do: {:noreply, assign(s, line: PriceLine.line(s.assigns.market.symbol))}

  def handle_info({:timeout, ref, :covered_calls_due}, %{assigns: %{due: ref}} = s) do
    Book.refresh(s.assigns.chain_id)

    s =
      if match?(%{result: {:ok, _}}, s.assigns.linked),
        do: update(s, :linked, &%{&1 | read_at: nil}),
        else: s

    {:noreply, read_book(assign(s, due: nil))}
  end

  def handle_info({:timeout, _, :covered_calls_due}, s), do: {:noreply, s}

  def handle_info({:covered_call_done, done}, s) do
    s =
      case Map.get(done, :kind) do
        :list -> put_field(s, :sell, "amount", "")
        :bid -> put_field(s, :bid, "amount", "")
        :fill -> assign(s, buy: nil)
        :sell_to_bid -> assign(s, sale: "")
        _ -> s
      end

    {:noreply, assign(s, done: done)}
  end

  def handle_async(:book, {:ok, {:ok, book}}, s),
    do:
      {:noreply,
       s
       |> assign(book: AsyncResult.ok(s.assigns.book, book))
       |> read_quote()
       |> read_linked()
       |> schedule_due()}

  def handle_async(:book, {:ok, {:error, err}}, s),
    do: {:noreply, assign(s, book: AsyncResult.failed(s.assigns.book, CoveredCalls.reason(err)))}

  def handle_async(:book, {:exit, reason}, s),
    do: {:noreply, assign(s, book: AsyncResult.failed(s.assigns.book, reason))}

  def handle_async(:linked, {:ok, {kind, id, res}}, s) do
    ans = if match?({:ok, _}, res), do: res, else: {:error, CoveredCalls.reason(elem(res, 1))}
    {:noreply, s |> linked(kind, id, ans) |> schedule_due()}
  end

  def handle_async(:linked, {:exit, _}, %{assigns: %{linked: %{} = l}} = s),
    do: {:noreply, linked(s, l.kind, l.id, {:error, :chain_unavailable})}

  def handle_async(:linked, {:exit, _}, s), do: {:noreply, s}

  def handle_async({Read, :quote, _} = name, result, socket) do
    s = Read.settle(socket, name, result)
    %{quote: q, fields: fs, book: b, tab: t} = s.assigns

    if t in [:sell, :bid] and q.state == :ready and
         !answers?(q.value, request(ticket(fs[t], b.result, q.value))),
       do: {:noreply, read_quote(s)},
       else: {:noreply, s}
  end

  defp edit(s, key, "", params) do
    fs = s.assigns.fields[key]
    prem = if params["_target"] == ["premium"], do: params["premium"], else: fs["premium"]

    put_fields(
      s,
      key,
      fs |> Map.merge(Map.take(params, ~w(amount custom))) |> Map.put("premium", prem)
    )
  end

  defp edit(s, key, "_expiry", %{"expiry" => e}), do: put_field(s, key, "expiry", e)

  defp edit(s, key, "_strike", %{"strike" => choice}) when choice in ["custom" | @presets] do
    %{fields: %{^key => fs}, book: b, quote: q} = s.assigns
    t = ticket(fs, b.result, q.value)

    custom =
      if choice == "custom" and fs["custom"] == "" and t.strike,
        do: F.plain_usd(t.strike),
        else: fs["custom"]

    put_fields(s, key, %{fs | "strike" => choice, "custom" => custom})
  end

  defp edit(s, key, "_suggested", _), do: put_field(s, key, "premium", nil)

  defp put_field(s, key, name, val),
    do: put_fields(s, key, Map.put(s.assigns.fields[key], name, val))

  defp put_fields(s, key, fs), do: s |> update(:fields, &Map.put(&1, key, fs)) |> read_quote()
  defp chosen(nil), do: nil

  defp chosen(text) when is_binary(text) and byte_size(text) <= 79 do
    case Integer.parse(text) do
      {id, ""} when id in 1..@max_offer_id -> id
      _ -> :unknown
    end
  end

  defp chosen(_), do: :unknown
  defp tab("buy", _), do: :buy
  defp tab("bid", _), do: :bid
  defp tab(_, nil), do: :sell
  defp tab(_, _), do: :buy

  defp opened(s, %{selected: sel, bid: bid}) do
    %{selected: ns, bid: nb, buy: buy, sale: sale} = s.assigns
    assign(s, buy: if(ns == sel, do: buy), sale: if(nb == bid, do: sale, else: ""))
  end

  defp forget_balance(%{assigns: %{tab: :sell}} = s), do: s
  defp forget_balance(s), do: assign(s, balance: nil)

  defp reread(%{assigns: %{selected: s, bid: b}} = sock)
       when not is_integer(s) and not is_integer(b), do: sock

  defp reread(s) do
    if connected?(s) do
      Book.refresh(s.assigns.chain_id)
      read_book(s)
    else
      s
    end
  end

  defp read_book(s),
    do:
      start_async(s, :book, fn -> CoveredCalls.read_covered_call_book(s.assigns.market.symbol) end)

  defp read_linked(%{assigns: %{book: %AsyncResult{ok?: true, result: book}}} = s) do
    case {unlisted_link(s.assigns, book), s.assigns.linked} do
      {nil, _} ->
        s |> cancel_async(:linked) |> assign(linked: nil)

      {{k, id}, %{kind: k, id: id, read_at: at}} when at == book.read_at ->
        s

      {{k, id}, l} ->
        sym = s.assigns.market.symbol

        s
        |> assign(linked: reading_link(l, k, id, book.read_at))
        |> cancel_async(:linked)
        |> start_async(:linked, fn ->
          {k, id, CoveredCalls.read_covered_call_offer(sym, k, id)}
        end)
    end
  end

  defp read_linked(s), do: s

  defp schedule_due(%{assigns: %{book: %AsyncResult{ok?: true, result: book}}} = s) do
    if s.assigns.due, do: Process.cancel_timer(s.assigns.due)

    dls = [
      deadline([book.effective_at | Enum.map(book.listings ++ book.bids, & &1.expiry)], book)
    ]

    dls =
      case s.assigns.linked do
        %{kind: k, result: {:ok, %{record: r, now: now} = rd}} ->
          if open?(k, r, now), do: [deadline([r.expiry], rd) | dls], else: dls

        _ ->
          dls
      end

    next = dls |> Enum.reject(&is_nil/1) |> Enum.min(fn -> nil end)

    due =
      next &&
        :erlang.start_timer(
          max(1_000, next - System.os_time(:millisecond)),
          self(),
          :covered_calls_due
        )

    assign(s, due: due)
  end

  defp schedule_due(s), do: s

  defp deadline(times, %{now: now, read_at: at}),
    do:
      if(w = Terms.next_wait(times, now),
        do: DateTime.to_unix(at, :millisecond) + (w + 5) * 1_000
      )

  defp unlisted_link(%{tab: :sell, bid: id}, b) when is_integer(id),
    do: unlisted_link(:bid, id, b.bids)

  defp unlisted_link(%{tab: :buy, selected: id}, b) when is_integer(id),
    do: unlisted_link(:listing, id, b.listings)

  defp unlisted_link(_, _), do: nil
  defp unlisted_link(k, id, offered), do: if(!Enum.any?(offered, &(&1.id == id)), do: {k, id})
  defp reading_link(%{kind: k, id: id} = l, k, id, at), do: %{l | read_at: at}
  defp reading_link(_, k, id, at), do: %{kind: k, id: id, read_at: at, result: :reading}

  defp linked(s, k, id, ans) do
    case s.assigns.linked do
      %{kind: ^k, id: ^id} = l -> assign(s, linked: %{l | result: ans})
      _ -> s
    end
  end

  defp read_quote(%{assigns: %{tab: tab, book: %AsyncResult{ok?: true, result: book}}} = s)
       when tab in [:sell, :bid] do
    %{market: %{symbol: sym}, fields: %{^tab => fs}, quote: q} = s.assigns
    asked = request(ticket(fs, book, q.value))

    Read.start(s, :quote, sym, fn ->
      case CoveredCalls.covered_call_quote(sym, asked, actor: nil) do
        {:ok, ans} -> {:ok, ans}
        {:error, err} -> {:error, CoveredCalls.reason(err)}
      end
    end)
  end

  defp read_quote(s), do: s

  defp ticket(fs, book, q) do
    exps = Terms.expiries(book.now)
    exp = Enum.find(exps, List.first(exps), &(Integer.to_string(&1) == fs["expiry"]))
    presets = if is_map(q), do: q.presets, else: []
    amt = F.parse_tokens(fs["amount"], book.unit)
    {st, sug} = strike(fs, presets, priced_for(q, exp))
    {typed, prem} = premium(fs["premium"], sug)
    ord = build_order(amt, st, prem, exp)
    rec = if ord && answers?(q, ord), do: q.receipt

    %{
      expiries: exps,
      expiry: exp,
      presets: presets,
      amount: amt,
      strike: st,
      suggested: sug,
      edited?: fs["premium"] != nil,
      typed: typed,
      premium: prem,
      order: ord,
      value: ticket_value(amt, q),
      receipt: rec,
      lead: ticket_lead(rec)
    }
  end

  defp priced_for(%{expiry: e} = q, e), do: q
  defp priced_for(_, _), do: nil

  defp build_order(a, s, p, e) when not is_nil(a) and not is_nil(s) and not is_nil(p),
    do: %{amount: a, strike_per_token: s, premium_per_token: p, expiry: e}

  defp build_order(_, _, _, _), do: nil
  defp ticket_value(a, %{amount: a, receipt: %{reference_value: v}}) when is_integer(a), do: v
  defp ticket_value(_, _), do: nil
  defp ticket_lead(nil), do: nil

  defp ticket_lead(r) when is_number(r.net_premium_yield),
    do:
      "#{grouped_decimal_str(:erlang.float_to_binary(r.net_premium_yield * 100.0, decimals: 2))}% of the stock's value, if all sells"

  defp ticket_lead(_), do: nil

  defp premium(nil, sug), do: {nil, sug}
  defp premium(f, _), do: with(t <- F.parse_usd(f), do: {t, t})

  defp strike(%{"strike" => "custom", "custom" => c}, _, priced) do
    s = F.parse_usd(c)
    {s, if(priced && priced.strike_per_token == s, do: priced.suggested_premium_per_token)}
  end

  defp strike(%{"strike" => choice}, presets, priced) do
    i = String.to_integer(choice)

    case Enum.at(presets, i) do
      nil -> {nil, nil}
      p -> {p.strike_per_token, priced && Enum.at(priced.presets, i).suggested_premium_per_token}
    end
  end

  defp request(t),
    do:
      [expiry: t.expiry, amount: t.amount, strike_per_token: t.strike, premium_per_token: t.typed]
      |> Enum.reject(&is_nil(elem(&1, 1)))
      |> Map.new()

  defp answers?(nil, _), do: false
  defp answers?(q, asked), do: Enum.all?(asked, fn {k, v} -> q[k] == v end)

  defp calls_path(%{live_action: :home_calls}), do: "/autolaunch/app/covered-calls"
  defp calls_path(_), do: "/autolaunch/stock/covered-call"

  def render(assigns) do
    assigns =
      assigns
      |> assign(render_assigns(assigns))
      |> assign(
        calls_path: calls_path(assigns),
        in_home?: assigns[:live_action] == :home_calls,
        listings_limit: Map.get(assigns, :listings_limit, @offers_page_size),
        bids_limit: Map.get(assigns, :bids_limit, @offers_page_size)
      )

    ~H"""
    <article class="covered-calls">
      <SwapForm.toast :if={@done} id="covered-call-done" done={@done} portfolio />
      <header class="covered-calls__header">
        <div class="covered-calls__intro">
          <h2 :if={@in_home?}>Covered calls</h2>
          <h1 :if={!@in_home?}>Covered calls</h1>
          <p>
            List stock you own at a strike price and expiry you choose. If a buyer takes the call, you receive a premium. If they exercise, you sell the stock at the strike price.
          </p>
          <.link navigate={~p"/autolaunch/stocks/#{@market.symbol}"} class="standalone-link">Review {@market.symbol} before writing a call</.link>
          <p id="covered-calls-eligibility" class="covered-calls__eligibility">
            Available to
            <a href="https://www.coinbase.com/tokenize" target="_blank" rel="noopener">eligible people</a>
            outside the US.
          </p>
        </div>
        <div class="covered-calls__header-actions">
          <ShareDialog.share_market
            id="covered-calls-share"
            kind={:covered_calls}
            subject={@market.symbol}
            account_control={@account_control}
          />
          <P.last_read
            id="covered-calls-read"
            at={@reading && valid_datetime(@reading.read_at)}
            phx-click="refresh"
            label="Read the listings again"
          />
        </div>
      </header>
      <nav
        id="covered-calls-tabs"
        class="covered-calls__tabs"
        aria-label="Covered calls"
        phx-hook="MotionTabs"
        data-active={if @tab == :sell, do: "sell", else: "buy"}
        data-variant={RegentsWeb.Motion.standard("tabs")}
      >
        <span
          id="covered-calls-tabs-ink"
          class="covered-calls__ink"
          data-ink
          aria-hidden="true"
          phx-mounted={JS.ignore_attributes(["style"])}
        ></span>
        <.link
          patch={@calls_path}
          data-tab="sell"
          aria-current={@tab == :sell && "page"}
        >Sell</.link>
        <.link
          patch={@calls_path <> "?tab=buy"}
          data-tab="buy"
          aria-current={@tab in [:buy, :bid] && "page"}
        >
          Buy <span :if={@reading} class="covered-calls__count">{grouped_int(length(@open))}</span>
        </.link>
        <span
          :if={@human_id && @exercise_by}
          id="covered-calls-deadline"
          class="covered-calls__deadline"
          role="status"
        >
          Exercise by
          <CoveredCallComponent.local_time id="covered-calls-deadline-at" at={@exercise_by} />
        </span>
        <.link
          :if={@human_id}
          navigate={~p"/autolaunch/portfolio#portfolio-covered-calls"}
          class="covered-calls__mine"
        >My calls</.link>
      </nav>
      <p :if={@book.failed} class="covered-calls__note" role="alert">
        The order book couldn't be refreshed.
        <%= if @reading do %>
          <% last_read = valid_datetime(@reading.read_at) %>
          <%= if last_read do %>
            Showing the last reading from <time datetime={DateTime.to_iso8601(last_read)}>{Calendar.strftime(last_read, "%-d %b, %H:%M UTC")}</time>.
          <% else %>
            Showing the last reading.
          <% end %>
        <% else %>
          Try again in a moment.
        <% end %>
      </p>
      <section :if={@tab in [:buy, :bid]} class="covered-calls__section" aria-label="Buy">
        <.pills
          id="covered-calls-buy-mode"
          class="covered-calls__switch"
          active={@tab}
          aria-label="Buy or bid"
        >
          <:pill value="buy" event="mode" name="mode">Buy</:pill>
          <:pill value="bid" event="mode" name="mode">Bid</:pill>
        </.pills>
        <h2 :if={@tab == :buy} id="covered-calls-buy-title" class="covered-calls__title">For sale</h2>
        <.offer_table
          :if={@tab == :buy && @open != []}
          calls_path={@calls_path}
          offers={@open}
          kind={:listing}
          selected={@selected}
          limit={@listings_limit}
          ctx={@ctx}
        />
        <p
          :if={@tab == :buy && @reading && @listing_note}
          id="covered-calls-listing-note"
          class="covered-calls__note"
          role="status"
        >
          {@listing_note}
        </p>
        <p
          :if={@tab == :buy && @reading && @reading.listings_total > length(@open)}
          id="covered-calls-listings-more"
          class="covered-calls__note"
        >
          The best {grouped_int(length(@open))} of {grouped_int(@reading.listings_total)} {pluralize(
            @reading.listings_total,
            "listing",
            "listings"
          )}
        </p>
        <.ticket_panel :if={@buy_spec} s={@buy_spec} />
        <div
          :if={@tab == :buy && @reading && !@book.failed && @open == []}
          class="market-list__scroll market-list__empty"
        >
          <h2>No listings</h2>
          <.link patch={@calls_path} class="rg-button rg-button--secondary">Sell calls</.link>
        </div>
        <.waiting :if={@tab == :buy && !@reading && !@book.failed} class="market-list__scroll" />
        <.ticket_panel :if={@bid_spec} s={@bid_spec} />
        <.waiting :if={@tab == :bid && !@reading && !@book.failed} class="covered-calls__waiting" />
      </section>
      <section :if={@tab == :sell} class="covered-calls__section" aria-label="Sell">
        <.ticket_panel :if={@sell_spec} s={@sell_spec} />
        <.waiting :if={!@reading && !@book.failed} class="covered-calls__waiting" />
        <p
          :if={@reading && @bid_note}
          id="covered-calls-bid-note"
          class="covered-calls__note"
          role="status"
        >
          {@bid_note}
        </p>
      </section>
      <section
        :if={@tab == :sell && @reading && (@bids != [] or @tb)}
        class="covered-calls__section"
        aria-labelledby="covered-calls-bids-title"
      >
        <h2 id="covered-calls-bids-title" class="covered-calls__title">Bids</h2>
        <.offer_table
          :if={@bids != []}
          calls_path={@calls_path}
          offers={@bids}
          kind={:bid}
          selected={@bid}
          limit={@bids_limit}
          ctx={@ctx}
        />
        <p
          :if={@reading.bids_total > length(@bids)}
          id="covered-calls-bids-more"
          class="covered-calls__note"
        >
          The best {grouped_int(length(@bids))} of {grouped_int(@reading.bids_total)} {pluralize(
            @reading.bids_total,
            "bid",
            "bids"
          )}
        </p>
        <.ticket_panel :if={@sale_spec} s={@sale_spec} />
      </section>
      <section class="covered-calls__section" aria-labelledby="covered-calls-contract-title">
        <h2 id="covered-calls-contract-title" class="covered-calls__title">Contract</h2>
        <dl class="covered-calls__facts covered-calls__contract">
          <%= for {lbl, id, addr} <- [{"Covered calls", "contract", @market.contract}, {@market.symbol, "stock", @market.stock}, {"Price feed", "feed", @market.feed}] do %>
            <dt>{lbl}</dt><dd><P.address id={"covered-calls-#{id}"} address={addr} /></dd>
          <% end %>
          <dt>Code</dt>
          <dd>
            <a
              href={BidPlaced.address_url(:base, @market.contract) <> "#code"}
              target="_blank"
              rel="noopener"
            >Verified on Basescan</a>
          </dd>
          <%= for {dt, dd} <- [{"Owner", "None"}, {"Upgrades", "None"}, {"Issuer", "Coinbase can pause or seize #{@market.symbol}"}, {"Staking", "Buying and selling into bids stop while REGENT staking is paused"}] do %>
            <dt>{dt}</dt><dd>{dd}</dd>
          <% end %>
        </dl>
      </section>
    </article>
    """
  end

  defp waiting(assigns),
    do: ~H'<div class={@class} aria-busy="true"><span class="loading-block"></span></div>'

  defp offer_table(assigns) do
    l? = assigns.kind == :listing
    sym = assigns.ctx.market.symbol
    limit = Map.get(assigns, :limit, @offers_page_size)
    visible_offers = Enum.take(assigns.offers, limit)
    total_offers = length(assigns.offers)

    assigns =
      assign(assigns,
        sym: sym,
        r: assigns.ctx.reading,
        visible_offers: visible_offers,
        total_offers: total_offers,
        noun_singular: if(l?, do: "listing", else: "bid"),
        noun_plural: if(l?, do: "listings", else: "bids"),
        cap: "#{if l?, do: "Calls for sale", else: "Bids for calls"} on #{sym}",
        scol: if(l?, do: "Available", else: "Wanted"),
        act: if(l?, do: "Buy", else: "Sell"),
        pfx: if(l?, do: "covered-call-", else: "covered-call-bids-"),
        param: if(l?, do: "listing", else: "bid")
      )

    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table covered-calls__table">
        <caption class="visually-hidden">{@cap}</caption>
        <thead>
          <tr>
            <th :for={h <- ["Strike", "Premium", "Exercise window", @scol]} scope="col">{h}</th>
            <th scope="col"><span class="visually-hidden">{@act}</span></th>
          </tr>
        </thead>
        <tbody :for={item <- @visible_offers} id={"#{@pfx}#{item.id}"}>
          <tr class={@selected == item.id && "covered-calls__chosen"}>
            <td data-label="Strike">{F.unit_price(item.strike_per_token)}</td>
            <td data-label="Premium">
              {F.unit_price(item.premium_per_token)} <small>per {@sym}</small>
            </td>
            <td data-label="Exercise window">{F.window(item.expiry)}</td>
            <td data-label={@scol}>
              {F.tokens(Terms.available(item), @r.unit)} {@sym}
              <small>{shares(Terms.available(item), @r)}</small>
              <small :if={@kind == :bid && Terms.least_sale(item) != @r.unit}>Min {F.tokens(
                Terms.least_sale(item),
                @r.unit
              )} {@sym}</small>
            </td>
            <td class="covered-calls__row-action">
              <.link
                patch={"#{@calls_path}?#{@param}=#{item.id}"}
                class="rg-button rg-button--secondary"
                aria-label={F.offer_label(@act, @sym, item)}
                aria-expanded={to_string(@selected == item.id)}
              >{@act}</.link>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <div :if={@total_offers > length(@visible_offers)} class="market-list__more">
      <p class="covered-calls__note">
        Showing 1–{grouped_int(length(@visible_offers))} of {grouped_int(@total_offers)} {pluralize(
          @total_offers,
          @noun_singular,
          @noun_plural
        )}.
      </p>
      <P.button
        type="button"
        variant="secondary"
        phx-click="show_more_offers"
        phx-value-kind={@kind}
      >
        Show more
      </P.button>
    </div>
    """
  end

  defp render_assigns(a) do
    %{book: %{result: book}, linked: linked, selected: sel, bid: bid} = a
    {open, bids} = if book, do: {book.listings, book.bids}, else: {[], []}
    hid = current_human_id(a.access_context)

    ctx = %{
      market: a.market,
      reading: book,
      line: a.line,
      session_lease: a.session_lease,
      human_id: hid
    }

    {tl, tb} = {offer(open, linked, :listing, sel), offer(bids, linked, :bid, bid)}

    [
      ctx: ctx,
      reading: book,
      open: open,
      bids: bids,
      tl: tl,
      tb: tb,
      listing_note: shut(:listing, sel, linked),
      bid_note: shut(:bid, bid, linked),
      human_id: hid
    ] ++ tab_specs(a.tab, book, %{tl: tl, tb: tb, open: open, bids: bids, a: a, ctx: ctx})
  end

  @empty_specs [buy_spec: nil, sale_spec: nil, bid_spec: nil, sell_spec: nil]
  defp tab_specs(_, nil, _), do: @empty_specs

  defp tab_specs(tab, _, %{tl: tl, tb: tb, open: open, bids: bids, a: a, ctx: ctx}) do
    Keyword.merge(
      @empty_specs,
      case tab do
        :buy ->
          [buy_spec: tl && buy_spec(tl, open, a.buy, ctx)]

        :bid ->
          [bid_spec: write_spec(:bid, a.fields.bid, a.quote, nil, ctx)]

        :sell ->
          [
            sale_spec: tb && sale_spec(tb, bids, a.sale, a.balance, ctx),
            sell_spec: write_spec(:sell, a.fields.sell, a.quote, a.balance, ctx)
          ]
      end
    )
  end

  defp cc_comp(id, kind, ord, ctx, extra \\ %{}),
    do:
      Map.merge(
        %{
          module: CoveredCallComponent,
          id: id,
          kind: kind,
          symbol: ctx.market.symbol,
          unit: ctx.reading.unit,
          order: ord,
          session_lease: ctx.session_lease,
          current_human_id: ctx.human_id
        },
        extra
      )

  defp spec(ctx, attrs),
    do:
      @base_spec
      |> Map.merge(%{ctx: ctx, sym: ctx.market.symbol, unit: ctx.reading.unit})
      |> Map.merge(attrs)

  defp write_spec(mode, fs, q, bal, %{reading: r} = ctx) do
    t = ticket(fs, r, q.value)
    name = Atom.to_string(mode)
    id = "covered-calls-#{name}"

    spec(
      ctx,
      Map.merge(
        %{
          kind: :write,
          mode: mode,
          id: id,
          name: name,
          t: t,
          fields: fs,
          balance: bal,
          strike: t.strike,
          follow: "#{id}-form",
          receipt_tag: :h3,
          refused: refused(q),
          expiry: t.expiry
        },
        write_mode_spec(mode, id, t, ctx)
      )
    )
  end

  defp write_mode_spec(:sell, id, %{receipt: rec} = t, ctx) do
    %{
      seller?: true,
      strike_label: nil,
      comp: cc_comp("covered-call-list", :list, t.order, ctx),
      tip:
        "If all of it sells. Buyers can buy part, and you can stop selling the rest at any time. 1% of each premium goes to REGENT stakers. Strike payments wait in the contract until you collect them.",
      rows: [
        {:lead, "You receive", "#{id}-net", F.usd(rec && rec.net_premium), "#{id}-yield", t.lead},
        {:row, "Fee", "#{id}-fee", F.usd(rec && rec.fee), true},
        {:row, "If exercised", "#{id}-exercised", F.usd(rec && rec.strike), true}
      ],
      note:
        {"#{id}-paid",
         "Paid to your wallet each time a buyer buys. Nothing is paid until someone buys."},
      outcomes: %{
        prefix: "#{id}-",
        net: rec && rec.net_premium,
        exercised: rec && rec.strike + rec.net_premium,
        amount: t.amount,
        unsold?: true,
        under: nil
      }
    }
  end

  defp write_mode_spec(:bid, id, t, %{market: %{symbol: sym}, reading: %{unit: u}} = ctx) do
    pay = t.order && Terms.usdc_for(t.amount, t.premium, u)
    ex = t.amount && t.strike && Terms.usdc_for(t.amount, t.strike, u)
    be = t.strike && t.premium && t.strike + t.premium
    min_s = Terms.min_sale(t.amount || u, u)

    %{
      break_even: be,
      comp: cc_comp("covered-call-bid", :bid, t.order, ctx),
      tip:
        "The premium waits in the contract until sellers sell into the bid, each sale at least #{F.tokens(min_s, u)} #{sym} or all that is left. Stop the bid at any time, or wait for the expiry, and refund what isn't spent.",
      rows: buyer_rows(id, %{pay: pay, ex: ex, amt: t.amount, strike: nil, be: be}, ctx),
      note:
        {"#{id}-held",
         "Held by the contract until a seller sells to you. Not guaranteed to fill. Stop and refund the rest at any time. Each sale arrives as its own position to exercise."},
      buyer_first: "Approve USDC and place the bid now.",
      outcomes: %{strike: t.strike, break_even: be}
    }
  end

  defp sale_spec(
         offer,
         offered,
         typed,
         bal,
         %{market: %{symbol: sym}, reading: %{unit: u} = r} = ctx
       ) do
    {left, amt} = {Terms.available(offer), F.parse_tokens(typed, u)}
    {sale, ex} = sale_amounts(offer, amt, u)
    id = "covered-call-sell-#{offer.id}"
    un = unlisted(offer, offered, r, &Terms.for_sellers(&1, spot(r)))

    spec(ctx, %{
      kind: :fill,
      mode: :sale,
      seller?: true,
      id: id,
      title: "Sell now",
      event: "sale",
      value: typed,
      left: F.tokens(left, u),
      max: bal && min(bal, left),
      balance: bal,
      unlisted: un && unlisted_words(un, :bid, sym),
      strike: offer.strike_per_token,
      comp:
        cc_comp(
          "covered-call-sale-#{offer.id}",
          :sell_to_bid,
          amt && %{bid_id: offer.id, amount: amt},
          ctx,
          %{bid: offer}
        ),
      tip:
        "1% of the premium goes to REGENT stakers. If the calls are exercised, the strike waits in the contract until you collect it.",
      rows: sale_rows(id, sale, ex, left, Terms.least_sale(offer), u, sym),
      expiry: offer.expiry,
      outcomes: %{
        prefix: nil,
        net: sale && sale.receive,
        exercised: sale && ex + sale.receive,
        amount: amt,
        unsold?: false,
        under: under_price(offer, amt || u, r)
      }
    })
  end

  defp sale_amounts(_, nil, _), do: {nil, nil}

  defp sale_amounts(offer, amt, u),
    do: {Terms.sale(offer, amt, u), Terms.usdc_for(amt, offer.strike_per_token, u)}

  defp sale_rows(id, sale, ex, left, least, u, sym) do
    base = [
      {:lead, "You receive", "#{id}-receive", F.usd(sale && sale.receive), nil, "Paid now"},
      {:row, "Premium", "#{id}-premium", F.usd(sale && sale.premium), true},
      {:row, "Fee", "#{id}-fee", F.usd(sale && sale.fee), true},
      {:row, "If exercised", "#{id}-exercised", F.usd(ex), true},
      {:row, "Wanted", "#{id}-wanted", "#{F.tokens(left, u)} #{sym}", false}
    ]

    if least == u,
      do: base,
      else: base ++ [{:row, "Minimum", "#{id}-minimum", "#{F.tokens(least, u)} #{sym}", false}]
  end

  defp buy_spec(offer, offered, typed, %{market: %{symbol: sym}, reading: %{unit: u} = r} = ctx) do
    left = Terms.available(offer)
    ent = if typed, do: F.parse_tokens(typed, u), else: left
    too = is_integer(ent) and ent > left
    amt = unless too, do: ent
    pay = amt && Terms.usdc_for(amt, offer.premium_per_token, u)
    ex = amt && Terms.usdc_for(amt, offer.strike_per_token, u)
    be = offer.strike_per_token + offer.premium_per_token
    id = "covered-call-buy-#{offer.id}"
    un = unlisted(offer, offered, r, &Terms.for_buyers/1)

    spec(ctx, %{
      kind: :fill,
      mode: :buy,
      id: id,
      title: "Buy calls",
      event: "buy",
      value: typed || F.tokens(left, u),
      too_many: too,
      left: F.tokens(left, u),
      unlisted: un && unlisted_words(un, :listing, sym),
      strike: offer.strike_per_token,
      break_even: be,
      comp:
        cc_comp(
          "covered-call-fill-#{offer.id}",
          :fill,
          ent && %{listing_id: offer.id, amount: ent},
          ctx,
          %{listing: offer}
        ),
      rows:
        buyer_rows(id, %{pay: pay, ex: ex, amt: amt, strike: offer.strike_per_token, be: be}, ctx),
      expiry: offer.expiry,
      buyer_first: "Approve USDC and buy now.",
      outcomes: %{strike: offer.strike_per_token, break_even: be}
    })
  end

  defp buyer_rows(id, b, %{market: %{symbol: sym}, reading: %{unit: u} = r}) do
    [
      {:row, "You pay", "#{id}-pay", if(b.pay, do: F.usd_due(b.pay), else: F.usd(nil)), true},
      {:small, "Fee", nil, "None on top", "1% comes out of the seller's side"},
      {:row, "To exercise", "#{id}-exercise", if(b.ex, do: F.usd_due(b.ex), else: F.usd(nil)),
       true},
      {:get, "On exercise", "#{id}-get", held(b.amt, u, sym),
       if(b.amt && shares?(r), do: shares(b.amt, r))}
    ] ++
      if(b.strike,
        do: [{:small, "Strike", "#{id}-strike", F.unit_price(b.strike), "per #{sym}"}],
        else: []
      ) ++
      [{:small, "Break-even", "#{id}-break-even", F.usd_due(b.be), "per #{sym}"}]
  end

  defp ticket_panel(assigns) do
    ~H"""
    <Regent.Structure.panel
      id={@s.id}
      class="covered-calls__ticket"
      aria-labelledby={@s.kind == :fill && "#{@s.id}-title"}
    >
      <div class="covered-calls__fields">
        <.stock_price
          :if={@s.kind == :write}
          name={@s.name}
          reading={@s.ctx.reading}
          market={@s.ctx.market}
        />
        <div :if={@s.kind == :fill} class="covered-calls__market">
          <h3 id={"#{@s.id}-title"} class="covered-calls__title">{@s.title}</h3>
        </div>
        <CoveredCallComponent.stock
          :if={@s.kind == :fill}
          id={"#{@s.id}-stock"}
          market={@s.ctx.market}
        />
        <p :if={@s[:unlisted]} id={"#{@s.id}-unlisted"} class="covered-calls__note">{@s.unlisted}</p>
        <PriceChart.price_line id={"#{@s.id}-price"} points={@s.ctx.line} follow={@s.follow}>
          <:level price={dollars(@s.strike)} name={@s.strike_label} />
          <:level :if={!@s.seller?} price={dollars(@s.break_even)} name="Break-even" dotted />
        </PriceChart.price_line>
        <.terms :if={@s.kind == :write} s={@s} />
        <form :if={@s.kind == :fill} id={"#{@s.id}-form"} phx-change={@s.event} phx-submit={@s.event}>
          <div class="covered-calls__field">
            <div class="covered-calls__label">
              <label for={"#{@s.id}-amount"}>Amount</label>
              <.balance_max
                :if={@s.mode == :sale && @s.max}
                id={@s.id}
                balance={@s.balance}
                max={@s.max}
                unit={@s.unit}
                symbol={@s.sym}
              />
              <small
                :if={@s.mode == :buy}
                id={"#{@s.id}-available"}
                class="covered-calls__hint"
                aria-live="polite"
              >{if @s.too_many, do: "Only #{@s.left} available", else: "of #{@s.left}"}</small>
            </div>
            <.amount_input
              id={"#{@s.id}-amount"}
              name="amount"
              value={@s.value}
              unit={@s.sym}
              invalid={@s.too_many && "true"}
              described_by={@s.mode == :buy && "#{@s.id}-available"}
            />
          </div>
        </form>
        <.live_component {@s.comp} />
      </div>
      <div
        id={"#{@s.id}-result"}
        class="covered-calls__result"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <section class="covered-calls__receipt" aria-labelledby={"#{@s.id}-receipt-title"}>
          <div class="covered-calls__label">
            <h3 :if={@s.receipt_tag == :h3} id={"#{@s.id}-receipt-title"}>Receipt</h3>
            <h4 :if={@s.receipt_tag == :h4} id={"#{@s.id}-receipt-title"}>Receipt</h4>
            <P.tip :if={@s.tip} id={"#{@s.id}-receipt-tip"} label="About the receipt">{@s.tip}</P.tip>
            <span :if={@s.kind == :write} class="covered-calls__status" role="status">{@s.refused}</span>
          </div>
          <dl id={"#{@s.id}-receipt"} class="covered-calls__lines">
            <.receipt_row :for={r <- @s.rows} r={r} />
            <div :for={
              {dt, suf, at} <- [
                {"Opens", "opens", @s.expiry},
                {"Closes", "closes", @s.expiry + Terms.exercise_window()}
              ]
            }>
              <dt>{dt}</dt><dd><CoveredCallComponent.local_time id={"#{@s.id}-#{suf}"} at={at} /></dd>
            </div>
          </dl>
          <p :if={@s.note} id={elem(@s.note, 0)} class="covered-calls__note">{elem(@s.note, 1)}</p>
          <p :if={@s.buyer_first} id={"#{@s.id}-steps"} class="covered-calls__note">
            You must exercise yourself between Opens and Closes. Calls not exercised by then end, and
            the premium is not returned. {@s.buyer_first} In the window: approve USDC and exercise, then
            collect the stock.
          </p>
        </section>
        <.outcomes
          id={"#{@s.id}-outcomes"}
          seller?={@s.seller?}
          o={@s.outcomes}
          unit={@s.unit}
          sym={@s.sym}
        />
        <.seller_risks
          :if={@s.seller?}
          id={"#{@s.id}-risks"}
          sym={@s.sym}
          expiry={@s.expiry}
          under={@s.outcomes.under}
        />
      </div>
    </Regent.Structure.panel>
    """
  end

  defp receipt_row(assigns) do
    ~H"""
    <div>
      <dt>{elem(@r, 1)}</dt>
      <dd :if={elem(@r, 0) == :lead} class="covered-calls__lead">
        <span id={elem(@r, 2)} data-count>{elem(@r, 3)}</span><small id={elem(@r, 4)}>{elem(@r, 5)}</small>
      </dd>
      <dd :if={elem(@r, 0) == :row} id={elem(@r, 2)} data-count={elem(@r, 4)}>{elem(@r, 3)}</dd>
      <dd :if={elem(@r, 0) == :small} id={elem(@r, 2)}>{elem(@r, 3)} <small>{elem(@r, 4)}</small></dd>
      <dd :if={elem(@r, 0) == :get} id={elem(@r, 2)}>
        <span data-count>{elem(@r, 3)}</span><small :if={elem(@r, 4)}>{elem(@r, 4)}</small>
      </dd>
    </div>
    """
  end

  defp balance_max(assigns) do
    ~H"""
    <span id={"#{@id}-balance"} class="covered-calls__balance">
      <span class="visually-hidden">Balance</span>{F.tokens(@balance, @unit)} {@symbol}
      <button
        id={"#{@id}-max"}
        type="button"
        class="covered-calls__max"
        phx-click={
          JS.dispatch("autolaunch:fill",
            to: "##{@id}-amount",
            detail: %{value: F.tokens(@max, @unit)}
          )
        }
        disabled={@max == 0}
      >Max</button>
    </span>
    """
  end

  defp stock_price(assigns) do
    ~H"""
    <div class="covered-calls__market">
      <h2 class="covered-calls__title">{@market.symbol}</h2>
      <span class="covered-calls__reference">
        <small id={"covered-calls-#{@name}-reference"}>{reference(@reading)}</small>
        <P.tip id={"covered-calls-#{@name}-price-tip"} class="covered-calls__spot">
          <:figure>{F.usd(spot(@reading))}</:figure>{price_words(@reading, @market.symbol)}
        </P.tip>
      </span>
    </div>
    <CoveredCallComponent.stock id={"covered-calls-#{@name}-stock"} market={@market} />
    """
  end

  defp terms(%{s: s} = assigns) do
    assigns =
      assign(assigns,
        name: s.name,
        fs: s.fields,
        t: s.t,
        r: s.ctx.reading,
        sym: s.sym,
        u: s.unit,
        bal: s.balance,
        custom?: s.fields["strike"] == "custom"
      )

    ~H"""
    <form id={"covered-calls-#{@name}-form"} phx-change={@name} phx-submit={@name}>
      <div class="covered-calls__field">
        <div class="covered-calls__label">
          <label for={"covered-calls-#{@name}-amount"}>Amount</label>
          <P.tip id={"covered-calls-#{@name}-amount-tip"} label="About the amount">
            Dividends during the week stay with the tokens: they raise each token's share count ({multiplier(
              @r.multiplier
            )} shares per {@sym} now), so they go to whoever ends up with the {@sym}.
          </P.tip>
          <.balance_max
            :if={@bal}
            id={"covered-calls-#{@name}"}
            balance={@bal}
            max={@bal}
            unit={@u}
            symbol={@sym}
          />
        </div>
        <.amount_input
          id={"covered-calls-#{@name}-amount"}
          name="amount"
          value={@fs["amount"]}
          unit={@sym}
        />
        <small id={"covered-calls-#{@name}-value"} class="covered-calls__hint covered-calls__value">{amount_hint(
          @t,
          @r
        )}</small>
      </div>
      <fieldset class="covered-calls__field">
        <legend class="covered-calls__label">
          <span id={"covered-calls-#{@name}-expiry-label"}>Expiry</span>
          <P.tip id={"covered-calls-#{@name}-expiry-tip"} label="About the expiry">
            Calls expire on a Friday at 21:00 UTC. {if @name == "sell",
              do: "The buyer can exercise",
              else: "You can exercise"} for the 24 hours after.
          </P.tip>
        </legend>
        <.pills id={"covered-calls-#{@name}-expiry"} active={@t.expiry}>
          <:pill
            :for={e <- @t.expiries}
            value={e}
            event={"#{@name}_expiry"}
            name="expiry"
            label={F.window(e)}
          >
            {F.date(e)}
          </:pill>
        </.pills>
      </fieldset>
      <fieldset class="covered-calls__field">
        <legend class="covered-calls__label">
          <span>Strike</span>
          <P.tip id={"covered-calls-#{@name}-strike-tip"} label="About the strike">
            {strike_words(@name, @sym)}
          </P.tip>
        </legend>
        <.pills id={"covered-calls-#{@name}-strike"} active={@fs["strike"]}>
          <:pill
            :for={{c, p} <- presets(@t.presets)}
            value={c}
            event={"#{@name}_strike"}
            name="strike"
            disabled={is_nil(p)}
            strike={p && F.plain_usd(p.strike_per_token)}
          >
            <span>{F.unit_price(p && p.strike_per_token)}</span><small>{above(p)}</small>
          </:pill>
          <:pill value="custom" event={"#{@name}_strike"} name="strike" strike="custom">Custom</:pill>
        </.pills>
        <.amount_input
          id={"covered-calls-#{@name}-custom"}
          name="custom"
          value={@fs["custom"]}
          unit="USDC"
          placeholder="0.00"
          label="Custom strike"
          class="covered-calls__custom"
          inert={!@custom?}
        />
      </fieldset>
      <div class="covered-calls__field">
        <div class="covered-calls__label">
          <label for={"covered-calls-#{@name}-premium"}>Premium</label>
          <P.tip id={"covered-calls-#{@name}-premium-tip"} label="About the premium">
            A model estimate, not a market price. It assumes the stock moves about {round(
              Quote.volatility() * 100
            )}% a year. You choose the premium.
          </P.tip>
          <button
            id={"covered-calls-#{@name}-suggested"}
            type="button"
            class="covered-calls__suggested"
            phx-click={"#{@name}_suggested"}
            inert={!suggest?(@t)}
          >Model {F.usd(@t.suggested)}</button>
        </div>
        <.amount_input
          id={"covered-calls-#{@name}-premium"}
          name="premium"
          value={@fs["premium"] || (@t.suggested && F.plain_usd(@t.suggested))}
          unit={"per #{@sym}"}
          placeholder="0.00"
        />
        <small id={"covered-calls-#{@name}-live"} class="covered-calls__hint covered-calls__live">{live_price(
          @name,
          @t,
          @r,
          @sym
        )}</small>
      </div>
    </form>
    """
  end

  defp amount_input(assigns) do
    a = assigns

    attrs = [
      id: a.id,
      name: a.name,
      type: "text",
      value: a.value,
      inputmode: "decimal",
      maxlength: a[:maxlength] || "64",
      autocomplete: "off",
      spellcheck: "false",
      placeholder: a[:placeholder] || "0",
      "aria-label": a[:label],
      "aria-invalid": a[:invalid],
      "aria-describedby": a[:described_by]
    ]

    assigns = assign(a, attrs: attrs, wrap_class: a[:class], wrap_inert: a[:inert] || false)

    ~H"""
    <span class={["covered-calls__input", @wrap_class]} inert={@wrap_inert}><input {@attrs} /><span aria-hidden="true">{@unit}</span></span>
    """
  end

  defp outcomes(%{o: o, sym: s} = assigns) do
    items =
      if assigns.seller? do
        [
          {o.prefix && "#{o.prefix}kept", "Not exercised", F.usd(o.net),
           "You keep the premium and collect your #{yours(o.amount, assigns.unit, s)} after the window closes"},
          {o.prefix && "#{o.prefix}taken", "Exercised", F.usd(o.exercised),
           "You keep the premium and collect the strike; the #{s} goes to the buyer"}
        ] ++
          if(o.unsold?,
            do: [
              {o.prefix && "#{o.prefix}unsold", "Unsold", held(o.amount, assigns.unit, s),
               "Take it back at any time. Sold calls stay locked until the window closes."}
            ],
            else: []
          )
      else
        [
          {nil, "Above break-even", "#{s}'s price over #{F.usd_due(o.break_even)}",
           "Exercising costs less than the price"},
          {nil, "In between", "#{s}'s price #{F.usd(o.strike)} – #{F.usd_due(o.break_even)}",
           "Exercise to win back part of the premium"},
          {nil, "Below strike", "#{s}'s price under #{F.usd(o.strike)}",
           "Let it lapse; the premium is spent"}
        ]
      end

    assigns = assign(assigns, :items, items)

    ~H"""
    <ul id={@id} class="covered-calls__outcomes" aria-label="Outcomes">
      <li :for={{id, h, v, note} <- @items} id={id}>
        <strong>{h}</strong><span data-count={@seller?}>{v}</span><small>{note}</small>
      </li>
    </ul>
    """
  end

  defp seller_risks(assigns) do
    ~H"""
    <p id={@id} class="covered-calls__risks">
      <strong>Risks</strong>
      <span :if={@under} id={"#{@id}-under"}>This bid is under the price: if exercised you receive {F.usd(
        @under.receive
      )} for {@under.tokens} {@sym} priced at {F.usd(@under.worth)}.</span>
      Once sold, your {@sym} is locked until the window closes on {F.window_closes(@expiry)}.
      If the price falls you cannot sell it before then. If the price rises above the strike,
      the gain above it goes to the buyer. The buyer chooses. Nothing is exercised automatically.
    </p>
    """
  end

  attr :id, :string, required: true
  attr :active, :any, required: true
  attr :class, :string, default: nil
  attr :rest, :global

  slot :pill, required: true do
    attr :value, :any, required: true
    attr :event, :string, required: true
    attr :name, :string, required: true
    attr :label, :string
    attr :disabled, :boolean
    attr :strike, :string
  end

  defp pills(assigns) do
    ~H"""
    <div
      id={@id}
      class={["covered-calls__pills", @class]}
      role="group"
      phx-hook="MotionTabs"
      data-active={@active}
      data-variant={RegentsWeb.Motion.standard("tabs")}
      style={"--pills: #{length(@pill)}"}
      {@rest}
    >
      <RegentsWeb.Autolaunch.Components.AutolaunchHelpers.tab_ink
        id={"#{@id}-ink"}
        class="covered-calls__pill-ink"
      />
      <button
        :for={p <- @pill}
        type="button"
        data-tab={p.value}
        aria-pressed={to_string(to_string(p.value) == to_string(@active))}
        aria-label={p[:label]}
        disabled={p[:disabled]}
        data-strike={p[:strike]}
        phx-click={p.event}
        {%{"phx-value-#{p.name}" => p.value}}
      >{render_slot(p)}</button>
    </div>
    """
  end

  defp presets([_, _, _] = ps), do: Enum.zip(@presets, ps)
  defp presets(_), do: Enum.map(@presets, &{&1, nil})
  defp above(nil), do: "—"

  defp above(p) when is_number(p.above_reference) do
    pct = p.above_reference * 100.0
    prefix = if(pct >= 0, do: "+", else: "")
    "#{prefix}#{grouped_decimal_str(:erlang.float_to_binary(pct, decimals: 1))}%"
  end

  defp above(_), do: "—"
  defp suggest?(%{edited?: e, typed: t, suggested: s}), do: e and is_integer(s) and t != s
  defp dollars(nil), do: nil
  defp dollars(m), do: m / 1_000_000
  defp held(nil, _, _), do: "—"
  defp held(a, u, s), do: "#{F.tokens(a, u)} #{s}"
  defp yours(nil, _, s), do: s
  defp yours(a, u, s), do: held(a, u, s)

  defp refused(%Read{state: s, error: :price_unavailable}) when s in [:error, :stale],
    do: "No reference price right now"

  defp refused(%Read{state: s}) when s in [:error, :stale], do: "The price couldn't be read"
  defp refused(_), do: nil

  defp strike_words("sell", s),
    do: "The price per #{s} the buyer pays if they exercise. Any rise above it goes to the buyer."

  defp strike_words("bid", s),
    do: "The price per #{s} you pay if you exercise. Any rise above it is yours."

  defp under_price(bid, amt, r) do
    if sp = spot(r) do
      rec =
        Terms.usdc_for(amt, bid.strike_per_token, r.unit) + Terms.sale(bid, amt, r.unit).receive

      worth = div(amt * sp, r.unit)
      if rec < worth, do: %{tokens: F.tokens(amt, r.unit), receive: rec, worth: worth}
    end
  end

  defp offer(_, _, _, id) when not is_integer(id), do: nil

  defp offer(offered, linked, kind, id) do
    Enum.find(offered, &(&1.id == id)) ||
      case linked do
        %{kind: ^kind, id: ^id, result: {:ok, %{record: r, now: now}}} ->
          if open?(kind, r, now), do: r

        _ ->
          nil
      end
  end

  defp open?(:listing, l, now), do: Terms.stage(l, now) == :open
  defp open?(:bid, b, now), do: Terms.bid_stage(b, now) == :open
  defp shut(k, :unknown, _), do: "There is no #{k} by that number."

  defp shut(k, id, %{kind: k, id: id, result: res}) do
    case res do
      {:ok, %{record: r, now: now}} ->
        stage_words(k, id, r, now)

      {:error, u} when u in [:unknown_listing, :unknown_bid] ->
        shut(k, :unknown, nil)

      {:error, _} ->
        "#{if k == :listing, do: "Listing", else: "Bid"} #{id} couldn't be read just now. Try again in a moment."

      :reading ->
        nil
    end
  end

  defp shut(_, _, _), do: nil

  defp stage_words(kind, id, rec, now) do
    st = if kind == :listing, do: Terms.stage(rec, now), else: Terms.bid_stage(rec, now)
    noun = if kind == :listing, do: "Listing", else: "Bid"

    case st do
      :open -> nil
      s when s in [:stopped, :cancelled] -> "#{noun} #{id} was stopped."
      :sold when kind == :listing -> "Listing #{id} has sold out."
      :sold -> "Bid #{id} has nothing left to sell into."
      _ -> "#{noun} #{id} has passed its expiry."
    end
  end

  defp unlisted(offer, offered, r, rank) do
    same = Enum.filter(offered, &(&1.expiry == offer.expiry))

    cond do
      Enum.any?(offered, &(&1.id == offer.id)) -> nil
      offer.expiry not in Terms.expiries(r.now) -> :expiry
      Terms.dust?(offer, r.unit) -> :dust
      length(same) == Book.shown() and rank.(offer) > rank.(List.last(same)) -> :ranked
      true -> nil
    end
  end

  defp unlisted_words(:expiry, _, _), do: "Not in the list: its expiry isn't one the site lists."
  defp unlisted_words(:dust, _, s), do: "Not in the list: less than 1 #{s} is left."

  defp unlisted_words(:ranked, :bid, _),
    do: "Not in the list: #{Book.shown()} bids on its Friday pay a seller more."

  defp unlisted_words(:ranked, :listing, _),
    do: "Not in the list: #{Book.shown()} listings on its Friday cost less."

  defp spot(r) do
    case Quote.spot(r) do
      {:ok, s} -> s
      {:error, :price_unavailable} -> nil
    end
  end

  def price_freshness(at, now) when is_integer(at) and is_integer(now) do
    cond do
      not valid_timestamp?(at) -> nil
      at > now -> "scheduled for #{F.expiry(at)}"
      true -> age(now - at)
    end
  end

  def price_freshness(_, _), do: nil

  def reference_freshness(at, now) when is_integer(at) and is_integer(now) do
    cond do
      not valid_timestamp?(at) -> nil
      at > now -> "Scheduled #{F.date(at)}"
      true -> old(now - at)
    end
  end

  def reference_freshness(_, _), do: nil

  defp price_words(%{price: %{updated_at: at}, now: now} = r, s) do
    if spot(r) do
      case price_freshness(at, now) do
        nil ->
          "Chainlink's price for #{s} on Base. A reference, not a price you can trade at."

        fresh ->
          "Chainlink's price for #{s} on Base, #{fresh}. A reference, not a price you can trade at."
      end
    else
      "Chainlink's price for #{s} on Base is more than four days old."
    end
  end

  defp price_words(_, s), do: "Chainlink's price for #{s} on Base couldn't be read just now."

  defp reference(%{price: %{updated_at: at}, now: now} = r) do
    if spot(r) do
      case reference_freshness(at, now) do
        nil -> "Reference"
        label -> "Reference · #{label}"
      end
    else
      "Reference"
    end
  end

  defp reference(_), do: "Reference"
  defp old(s), do: age_span(s, "old", "under 2 hours old")
  defp age(s), do: "updated " <> age_span(s, "ago", "in the last two hours")
  defp age_span(s, suf, _) when s >= 2 * 86_400, do: "#{grouped_int(div(s, 86_400))} days #{suf}"
  defp age_span(s, suf, _) when s >= 2 * 3_600, do: "#{grouped_int(div(s, 3_600))} hours #{suf}"
  defp age_span(_, _, short), do: short

  defp live_price(side, t, r, s) do
    {list, pick, label} =
      if side == "sell",
        do: {r.bids, &Enum.max_by/3, "Best bid"},
        else: {r.listings, &Enum.min_by/3, "Lowest ask"}

    list
    |> Enum.filter(&(&1.expiry == t.expiry and &1.strike_per_token == t.strike))
    |> pick.(& &1.premium_per_token, fn -> nil end)
    |> live_words(label, r, s)
  end

  defp live_words(nil, _, _, _), do: nil

  defp live_words(o, n, r, s),
    do: "#{n} #{F.unit_price(o.premium_per_token)} · #{F.tokens(Terms.available(o), r.unit)} #{s}"

  defp multiplier(wad),
    do:
      wad
      |> Decimal.new()
      |> Decimal.div(Decimal.new(1_000_000_000_000_000_000))
      |> Decimal.round(4)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
      |> grouped_decimal_str()

  defp shares?(%{multiplier: wad}), do: wad != 1_000_000_000_000_000_000
  defp amount_hint(%{amount: nil}, _), do: nil

  defp amount_hint(%{amount: a, value: v}, r),
    do: Enum.join(Enum.reject([if(v, do: "≈ #{F.usd(v)}"), shares(a, r)], &is_nil/1), " · ")

  defp shares(raw, %{multiplier: wad, unit: u} = r) do
    if shares?(r) do
      shown =
        Chain.shares(raw, wad)
        |> F.tokens(u)
        |> String.replace(",", "")
        |> RegentsWeb.Autolaunch.Components.AutolaunchHelpers.round_decimal(4)

      "#{shown} #{if shown == "1", do: "share", else: "shares"}"
    end
  end
end
