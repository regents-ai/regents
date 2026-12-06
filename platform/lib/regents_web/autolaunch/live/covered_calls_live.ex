defmodule RegentsWeb.Autolaunch.CoveredCallsLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [current_human_id: 1]

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regent.Primitives, as: P
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Book, Chain, Deployment, PriceLine, Quote, Terms}
  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.Components.{BidPlaced, PriceChart, ShareMarket}
  alias RegentsWeb.Autolaunch.CoveredCallComponent
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F
  alias RegentsWeb.{NotFoundError, Read}

  @ticket %{"amount" => "", "expiry" => nil, "strike" => "1", "custom" => "", "premium" => nil}
  @presets ~w(0 1 2)
  @max_offer_id 2 ** 256 - 1
  @chain_unreadable [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :wrong_chain
  ]

  def mount(_params, _session, socket) do
    with true <- Deployment.enabled?(),
         {:ok, %{chain_id: chain_id, markets: [market | _]}} <- Deployment.current() do
      if connected?(socket) do
        Phoenix.PubSub.subscribe(Regents.PubSub, "covered_calls:" <> market.symbol)
        SharedReading.subscribe(PriceLine.key(market.symbol))
      end

      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stock/covered-call"))
       |> assign(
         share:
           if(!connected?(socket),
             do: RegentsWeb.Autolaunch.ShareCard.market_meta(:covered_calls, market.symbol)
           ),
         market: market,
         chain_id: chain_id,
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
         line: PriceLine.line(market.symbol)
       )
       |> read_book()}
    else
      _off -> raise NotFoundError
    end
  end

  def handle_params(params, _uri, socket) do
    selected = chosen(params["listing"])

    {:noreply,
     socket
     |> assign(tab: tab(params["tab"], selected), selected: selected, bid: chosen(params["bid"]))
     |> opened(socket.assigns)
     |> forget_balance()
     |> read_quote()
     |> reread()}
  end

  def handle_event("refresh", _params, socket) do
    Regents.Chain.Refresh.request(:autolaunch, socket.assigns.chain_id)

    socket =
      case socket.assigns.linked do
        %{result: {:error, reason}} when reason in @chain_unreadable ->
          assign(socket, linked: nil)

        _ ->
          socket
      end

    {:noreply, read_book(socket)}
  end

  def handle_event("dismiss_done", _params, socket), do: {:noreply, assign(socket, done: nil)}

  def handle_event("sell" <> event, params, socket),
    do: {:noreply, edit(socket, :sell, event, params)}

  def handle_event("bid" <> event, params, socket),
    do: {:noreply, edit(socket, :bid, event, params)}

  def handle_event("buy", %{"amount" => amount}, socket),
    do: {:noreply, assign(socket, buy: amount)}

  def handle_event("sale", %{"amount" => amount}, socket),
    do: {:noreply, assign(socket, sale: amount)}

  def handle_event("mode", %{"mode" => mode}, socket) when mode in ~w(buy bid),
    do: {:noreply, push_patch(socket, to: ~p"/autolaunch/stock/covered-call?tab=#{mode}")}

  def handle_info({:covered_calls_changed, symbol, press}, socket) do
    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      "covered_calls:" <> symbol,
      {:covered_call_pressed, press}
    )

    {:noreply, socket}
  end

  def handle_info({:covered_call_pressed, _press}, socket), do: {:noreply, read_book(socket)}

  def handle_info({:covered_call_wallet, _symbol, nil}, socket),
    do: {:noreply, assign(socket, balance: nil, exercise_by: nil)}

  def handle_info({:covered_call_wallet, _symbol, wallet}, socket),
    do: {:noreply, assign(socket, balance: wallet.balance, exercise_by: wallet.exercise_by)}

  def handle_info({:shared_reading, _price_history}, socket),
    do: {:noreply, assign(socket, line: PriceLine.line(socket.assigns.market.symbol))}

  def handle_info({:timeout, ref, :covered_calls_due}, %{assigns: %{due: ref}} = socket) do
    Book.refresh(socket.assigns.chain_id)

    socket =
      case socket.assigns.linked do
        %{result: {:ok, _}} = linked -> assign(socket, linked: %{linked | read_at: nil})
        _ -> socket
      end

    {:noreply, read_book(assign(socket, due: nil))}
  end

  def handle_info({:timeout, _old_ref, :covered_calls_due}, socket), do: {:noreply, socket}

  def handle_info({:covered_call_done, done}, socket) do
    socket =
      case done.kind do
        :list -> put_field(socket, :sell, "amount", "")
        :bid -> put_field(socket, :bid, "amount", "")
        :fill -> assign(socket, buy: nil)
        :sell_to_bid -> assign(socket, sale: "")
        _ -> socket
      end

    {:noreply, assign(socket, done: done)}
  end

  def handle_async(:book, {:ok, {:ok, book}}, socket) do
    {:noreply,
     socket
     |> assign(book: AsyncResult.ok(socket.assigns.book, book))
     |> read_quote()
     |> read_linked()
     |> schedule_due()}
  end

  def handle_async(:book, {:ok, {:error, error}}, socket),
    do:
      {:noreply,
       assign(socket, book: AsyncResult.failed(socket.assigns.book, CoveredCalls.reason(error)))}

  def handle_async(:book, {:exit, reason}, socket),
    do: {:noreply, assign(socket, book: AsyncResult.failed(socket.assigns.book, reason))}

  def handle_async(:linked, {:ok, {kind, id, result}}, socket) do
    answer =
      case result,
        do: (
          {:ok, offer} -> {:ok, offer}
          {:error, error} -> {:error, CoveredCalls.reason(error)}
        )

    {:noreply, socket |> linked(kind, id, answer) |> schedule_due()}
  end

  def handle_async(:linked, {:exit, _reason}, %{assigns: %{linked: %{} = linked}} = socket),
    do: {:noreply, linked(socket, linked.kind, linked.id, {:error, :chain_unavailable})}

  def handle_async(:linked, {:exit, _reason}, socket), do: {:noreply, socket}

  def handle_async({Read, :quote, _generation} = name, result, socket) do
    socket = Read.settle(socket, name, result)
    %{quote: quote, fields: fields, book: book, tab: tab} = socket.assigns

    if tab in [:sell, :bid] and quote.state == :ready and
         !answers?(quote.value, request(ticket(fields[tab], book.result, quote.value))),
       do: {:noreply, read_quote(socket)},
       else: {:noreply, socket}
  end

  defp edit(socket, key, "", params) do
    fields = socket.assigns.fields[key]
    premium = if params["_target"] == ["premium"], do: params["premium"], else: fields["premium"]

    put_fields(
      socket,
      key,
      fields |> Map.merge(Map.take(params, ~w(amount custom))) |> Map.put("premium", premium)
    )
  end

  defp edit(socket, key, "_expiry", %{"expiry" => expiry}),
    do: put_field(socket, key, "expiry", expiry)

  defp edit(socket, key, "_strike", %{"strike" => choice}) when choice in ["custom" | @presets] do
    %{fields: %{^key => fields}, book: book, quote: quote} = socket.assigns
    ticket = ticket(fields, book.result, quote.value)

    custom =
      if choice == "custom" and fields["custom"] == "" and ticket.strike,
        do: F.plain_usd(ticket.strike),
        else: fields["custom"]

    put_fields(socket, key, %{fields | "strike" => choice, "custom" => custom})
  end

  defp edit(socket, key, "_suggested", _params), do: put_field(socket, key, "premium", nil)

  defp put_field(socket, key, name, value),
    do: put_fields(socket, key, Map.put(socket.assigns.fields[key], name, value))

  defp put_fields(socket, key, fields),
    do: socket |> update(:fields, &Map.put(&1, key, fields)) |> read_quote()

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

  defp opened(socket, %{selected: selected, bid: bid}) do
    %{selected: now_s, bid: now_b, buy: buy, sale: sale} = socket.assigns

    assign(socket,
      buy: if(now_s == selected, do: buy),
      sale: if(now_b == bid, do: sale, else: "")
    )
  end

  defp forget_balance(%{assigns: %{tab: :sell}} = socket), do: socket
  defp forget_balance(socket), do: assign(socket, balance: nil)

  defp reread(%{assigns: %{selected: s, bid: b}} = socket)
       when not is_integer(s) and not is_integer(b), do: socket

  defp reread(socket) do
    if connected?(socket) do
      Book.refresh(socket.assigns.chain_id)
      read_book(socket)
    else
      socket
    end
  end

  defp read_book(socket) do
    symbol = socket.assigns.market.symbol
    start_async(socket, :book, fn -> CoveredCalls.read_covered_call_book(symbol) end)
  end

  defp read_linked(%{assigns: %{book: %AsyncResult{ok?: true, result: book}}} = socket) do
    case {unlisted_link(socket.assigns, book), socket.assigns.linked} do
      {nil, _} ->
        socket |> cancel_async(:linked) |> assign(linked: nil)

      {{kind, id}, %{kind: kind, id: id, read_at: read_at}} when read_at == book.read_at ->
        socket

      {{kind, id}, linked} ->
        symbol = socket.assigns.market.symbol

        socket
        |> assign(linked: reading_link(linked, kind, id, book.read_at))
        |> cancel_async(:linked)
        |> start_async(:linked, fn ->
          {kind, id, CoveredCalls.read_covered_call_offer(symbol, kind, id)}
        end)
    end
  end

  defp read_linked(socket), do: socket

  defp schedule_due(%{assigns: %{book: %AsyncResult{ok?: true, result: book}}} = socket) do
    if socket.assigns.due, do: Process.cancel_timer(socket.assigns.due)

    deadlines = [
      deadline([book.effective_at | Enum.map(book.listings ++ book.bids, & &1.expiry)], book)
    ]

    deadlines =
      case socket.assigns.linked do
        %{kind: k, result: {:ok, %{record: r, now: now} = reading}} ->
          if open?(k, r, now), do: [deadline([r.expiry], reading) | deadlines], else: deadlines

        _ ->
          deadlines
      end

    next = deadlines |> Enum.reject(&is_nil/1) |> Enum.min(fn -> nil end)

    assign(socket,
      due:
        next &&
          :erlang.start_timer(
            max(1_000, next - System.os_time(:millisecond)),
            self(),
            :covered_calls_due
          )
    )
  end

  defp schedule_due(socket), do: socket

  defp deadline(times, %{now: now, read_at: read_at}) do
    if wait = Terms.next_wait(times, now),
      do: DateTime.to_unix(read_at, :millisecond) + (wait + 5) * 1_000
  end

  defp unlisted_link(%{tab: :sell, bid: id}, book) when is_integer(id),
    do: unlisted_link(:bid, id, book.bids)

  defp unlisted_link(%{tab: :buy, selected: id}, book) when is_integer(id),
    do: unlisted_link(:listing, id, book.listings)

  defp unlisted_link(_, _), do: nil

  defp unlisted_link(kind, id, offered),
    do: if(!Enum.any?(offered, &(&1.id == id)), do: {kind, id})

  defp reading_link(%{kind: k, id: id} = l, k, id, read_at), do: %{l | read_at: read_at}
  defp reading_link(_, k, id, read_at), do: %{kind: k, id: id, read_at: read_at, result: :reading}

  defp linked(socket, kind, id, answer) do
    case socket.assigns.linked do
      %{kind: ^kind, id: ^id} = l -> assign(socket, linked: %{l | result: answer})
      _ -> socket
    end
  end

  defp read_quote(%{assigns: %{tab: tab, book: %AsyncResult{ok?: true, result: book}}} = socket)
       when tab in [:sell, :bid] do
    %{market: %{symbol: symbol}, fields: %{^tab => fields}, quote: quote} = socket.assigns
    asked = request(ticket(fields, book, quote.value))

    Read.start(socket, :quote, symbol, fn ->
      case CoveredCalls.covered_call_quote(symbol, asked, actor: nil) do
        {:ok, answer} -> {:ok, answer}
        {:error, error} -> {:error, CoveredCalls.reason(error)}
      end
    end)
  end

  defp read_quote(socket), do: socket

  defp ticket(fields, book, quote) do
    expiries = Terms.expiries(book.now)

    expiry =
      Enum.find(expiries, List.first(expiries), &(Integer.to_string(&1) == fields["expiry"]))

    presets = if(is_map(quote), do: quote.presets, else: [])
    amount = F.parse_tokens(fields["amount"], book.unit)
    {strike, suggested} = strike(fields, presets, priced_for(quote, expiry))
    {typed, premium} = premium(fields["premium"], suggested)
    order = build_order(amount, strike, premium, expiry)
    rec = if(order && answers?(quote, order), do: quote.receipt)

    %{
      expiries: expiries,
      expiry: expiry,
      presets: presets,
      amount: amount,
      strike: strike,
      suggested: suggested,
      edited?: fields["premium"] != nil,
      typed: typed,
      premium: premium,
      order: order,
      value: ticket_value(amount, quote),
      receipt: rec,
      lead: ticket_lead(rec)
    }
  end

  defp priced_for(%{expiry: expiry} = quote, expiry), do: quote
  defp priced_for(_, _), do: nil

  defp build_order(a, s, p, e) when not is_nil(a) and not is_nil(s) and not is_nil(p),
    do: %{amount: a, strike_per_token: s, premium_per_token: p, expiry: e}

  defp build_order(_, _, _, _), do: nil

  defp ticket_value(amount, %{amount: amount, receipt: %{reference_value: value}})
       when is_integer(amount),
       do: value

  defp ticket_value(_, _), do: nil

  defp ticket_lead(nil), do: nil

  defp ticket_lead(rec),
    do:
      "#{:erlang.float_to_binary(rec.net_premium_yield * 100, decimals: 2)}% of the stock's value, if all sells"

  defp premium(nil, suggested), do: {nil, suggested}

  defp premium(field, _suggested) do
    typed = F.parse_usd(field)
    {typed, typed}
  end

  defp strike(%{"strike" => "custom", "custom" => custom}, _presets, priced) do
    strike = F.parse_usd(custom)

    {strike,
     if(priced && priced.strike_per_token == strike, do: priced.suggested_premium_per_token)}
  end

  defp strike(%{"strike" => choice}, presets, priced) do
    index = String.to_integer(choice)

    case Enum.at(presets, index) do
      nil ->
        {nil, nil}

      preset ->
        {preset.strike_per_token,
         if(priced, do: Enum.at(priced.presets, index).suggested_premium_per_token)}
    end
  end

  defp request(t) do
    [expiry: t.expiry, amount: t.amount, strike_per_token: t.strike, premium_per_token: t.typed]
    |> Enum.reject(fn {_, v} -> is_nil(v) end)
    |> Map.new()
  end

  defp answers?(nil, _asked), do: false
  defp answers?(quote, asked), do: Enum.all?(asked, fn {k, v} -> quote[k] == v end)

  def render(assigns) do
    %{book: %{result: book}, linked: linked, selected: selected, bid: bid} = assigns
    open = if(book, do: book.listings, else: [])
    bids = if(book, do: book.bids, else: [])

    assigns =
      assign(assigns,
        reading: book,
        open: open,
        bids: bids,
        ticket_listing: offer(open, linked, :listing, selected),
        ticket_bid: offer(bids, linked, :bid, bid),
        listing_note: shut(:listing, selected, linked),
        bid_note: shut(:bid, bid, linked),
        human_id: current_human_id(assigns.access_context)
      )

    ~H"""
    <article class="covered-calls">
      <CoveredCallComponent.toast
        :if={@done}
        id="covered-call-done"
        done={@done}
        dismiss="dismiss_done"
      />
      <header class="covered-calls__header">
        <div class="covered-calls__intro">
          <h1>Covered calls</h1>
          <p>
            List stock you own at a strike price and expiry you choose. If a buyer takes the call,
            you receive a premium. If they exercise, you sell the stock at the strike price.
          </p>
          <.link navigate={~p"/autolaunch/stocks/#{@market.symbol}"} class="standalone-link">
            Review {@market.symbol} before writing a call
          </.link>
          <p id="covered-calls-eligibility" class="covered-calls__eligibility">
            Available to
            <a href="https://www.coinbase.com/tokenize" target="_blank" rel="noopener">eligible people</a>
            outside the US.
          </p>
        </div>
        <div class="covered-calls__header-actions">
          <ShareMarket.share_market
            id="covered-calls-share"
            kind={:covered_calls}
            subject={@market.symbol}
            account_control={@account_control}
          />
          <P.last_read
            id="covered-calls-read"
            at={@reading && @reading.read_at}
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
          patch={~p"/autolaunch/stock/covered-call"}
          data-tab="sell"
          aria-current={@tab == :sell && "page"}
        >Sell</.link>
        <.link
          patch={~p"/autolaunch/stock/covered-call?tab=buy"}
          data-tab="buy"
          aria-current={@tab in [:buy, :bid] && "page"}
        >
          Buy <span :if={@reading} class="covered-calls__count">{length(@open)}</span>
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
          Showing the last reading from <time datetime={DateTime.to_iso8601(@reading.read_at)}>{Calendar.strftime(@reading.read_at, "%-d %b, %H:%M UTC")}</time>.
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
          offers={@open}
          kind={:listing}
          selected={@selected}
          market={@market}
          reading={@reading}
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
          The best {length(@open)} of {@reading.listings_total} listings
        </p>
        <.buy_ticket
          :if={@tab == :buy && @reading && @ticket_listing}
          listing={@ticket_listing}
          unlisted={unlisted(@ticket_listing, @open, @reading, &Terms.for_buyers/1)}
          market={@market}
          reading={@reading}
          line={@line}
          typed={@buy}
          session_lease={@session_lease}
          human_id={@human_id}
        />
        <div
          :if={@tab == :buy && @reading && !@book.failed && @open == []}
          class="market-list__scroll market-list__empty"
        >
          <h2>No listings</h2>
          <.link patch={~p"/autolaunch/stock/covered-call"} class="rg-button rg-button--secondary">Sell calls</.link>
        </div>
        <div
          :if={@tab == :buy && !@reading && !@book.failed}
          class="market-list__scroll"
          aria-busy="true"
        >
          <span class="loading-block"></span>
        </div>
        <.bid_ticket
          :if={@tab == :bid && @reading}
          market={@market}
          reading={@reading}
          line={@line}
          fields={@fields.bid}
          quote={@quote}
          session_lease={@session_lease}
          human_id={@human_id}
        />
        <div
          :if={@tab == :bid && !@reading && !@book.failed}
          class="covered-calls__waiting"
          aria-busy="true"
        >
          <span class="loading-block"></span>
        </div>
      </section>

      <section :if={@tab == :sell} class="covered-calls__section" aria-label="Sell">
        <.sell_ticket
          :if={@reading}
          market={@market}
          reading={@reading}
          line={@line}
          fields={@fields.sell}
          quote={@quote}
          balance={@balance}
          session_lease={@session_lease}
          human_id={@human_id}
        />
        <div :if={!@reading && !@book.failed} class="covered-calls__waiting" aria-busy="true">
          <span class="loading-block"></span>
        </div>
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
        :if={@tab == :sell && @reading && (@bids != [] or @ticket_bid)}
        class="covered-calls__section"
        aria-labelledby="covered-calls-bids-title"
      >
        <h2 id="covered-calls-bids-title" class="covered-calls__title">Bids</h2>
        <.offer_table
          :if={@bids != []}
          offers={@bids}
          kind={:bid}
          selected={@bid}
          market={@market}
          reading={@reading}
        />
        <p
          :if={@reading.bids_total > length(@bids)}
          id="covered-calls-bids-more"
          class="covered-calls__note"
        >
          The best {length(@bids)} of {@reading.bids_total} bids
        </p>
        <.sale_ticket
          :if={@ticket_bid}
          bid={@ticket_bid}
          unlisted={unlisted(@ticket_bid, @bids, @reading, &Terms.for_sellers(&1, spot(@reading)))}
          market={@market}
          reading={@reading}
          line={@line}
          typed={@sale}
          balance={@balance}
          session_lease={@session_lease}
          human_id={@human_id}
        />
      </section>

      <section class="covered-calls__section" aria-labelledby="covered-calls-contract-title">
        <h2 id="covered-calls-contract-title" class="covered-calls__title">Contract</h2>
        <dl class="covered-calls__facts covered-calls__contract">
          <dt>Covered calls</dt><dd>
            <P.address id="covered-calls-contract" address={@market.contract} />
          </dd>
          <dt>{@market.symbol}</dt><dd>
            <P.address id="covered-calls-stock" address={@market.stock} />
          </dd>
          <dt>Price feed</dt><dd><P.address id="covered-calls-feed" address={@market.feed} /></dd>
          <dt>Code</dt><dd>
            <a
              href={BidPlaced.address_url(:base, @market.contract) <> "#code"}
              target="_blank"
              rel="noopener"
            >Verified on Basescan</a>
          </dd>
          <dt>Owner</dt><dd>None</dd>
          <dt>Upgrades</dt><dd>None</dd>
          <dt>Issuer</dt><dd>Coinbase can pause or seize {@market.symbol}</dd>
          <dt>Staking</dt><dd>Buying and selling into bids stop while REGENT staking is paused</dd>
        </dl>
      </section>
    </article>
    """
  end

  attr :offers, :list, required: true
  attr :kind, :atom, required: true
  attr :selected, :any, default: nil
  attr :market, :map, required: true
  attr :reading, :map, required: true

  defp offer_table(assigns) do
    assigns =
      assign(assigns,
        caption:
          if(assigns.kind == :listing,
            do: "Calls for sale on #{assigns.market.symbol}",
            else: "Bids for calls on #{assigns.market.symbol}"
          ),
        size_col: if(assigns.kind == :listing, do: "Available", else: "Wanted"),
        action: if(assigns.kind == :listing, do: "Buy", else: "Sell"),
        row_prefix: if(assigns.kind == :listing, do: "covered-call-", else: "covered-call-bids-"),
        param: if(assigns.kind == :listing, do: "listing", else: "bid")
      )

    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table covered-calls__table">
        <caption class="visually-hidden">{@caption}</caption>
        <thead>
          <tr>
            <th scope="col">Strike</th>
            <th scope="col">Premium</th>
            <th scope="col">Exercise window</th>
            <th scope="col">{@size_col}</th>
            <th scope="col"><span class="visually-hidden">{@action}</span></th>
          </tr>
        </thead>
        <tbody :for={item <- @offers} id={"#{@row_prefix}#{item.id}"}>
          <tr class={@selected == item.id && "covered-calls__chosen"}>
            <td data-label="Strike">{F.unit_price(item.strike_per_token)}</td>
            <td data-label="Premium">
              {F.unit_price(item.premium_per_token)} <small>per {@market.symbol}</small>
            </td>
            <td data-label="Exercise window">{F.window(item.expiry)}</td>
            <td data-label={@size_col}>
              {F.tokens(Terms.available(item), @reading.unit)} {@market.symbol}
              <small>{shares(Terms.available(item), @reading)}</small>
              <small :if={@kind == :bid && Terms.least_sale(item) != @reading.unit}>
                Min {F.tokens(Terms.least_sale(item), @reading.unit)} {@market.symbol}
              </small>
            </td>
            <td class="covered-calls__row-action">
              <.link
                patch={"/autolaunch/stock/covered-call?#{@param}=#{item.id}"}
                class="rg-button rg-button--secondary"
                aria-label={F.offer_label(@action, @market.symbol, item)}
                aria-expanded={to_string(@selected == item.id)}
              >
                {@action}
              </.link>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  defp sell_ticket(%{fields: fields, reading: reading, quote: quote} = assigns) do
    assigns =
      assign(assigns,
        t: ticket(fields, reading, quote.value),
        symbol: assigns.market.symbol,
        unit: reading.unit,
        refused: refused(quote)
      )

    ~H"""
    <Regent.Structure.panel id="covered-calls-sell" class="covered-calls__ticket">
      <div class="covered-calls__fields">
        <.stock_price name="sell" reading={@reading} market={@market} />
        <PriceChart.price_line
          id="covered-calls-sell-price"
          points={@line}
          follow="covered-calls-sell-form"
        >
          <:level price={dollars(@t.strike)} />
        </PriceChart.price_line>
        <.terms
          name="sell"
          fields={@fields}
          t={@t}
          reading={@reading}
          symbol={@symbol}
          balance={@balance}
        />
        <.live_component
          module={CoveredCallComponent}
          id="covered-call-list"
          kind={:list}
          symbol={@symbol}
          unit={@unit}
          order={@t.order}
          session_lease={@session_lease}
          current_human_id={@human_id}
        />
      </div>

      <div
        id="covered-calls-sell-result"
        class="covered-calls__result"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <section class="covered-calls__receipt" aria-labelledby="covered-calls-sell-receipt-title">
          <div class="covered-calls__label">
            <h3 id="covered-calls-sell-receipt-title">Receipt</h3>
            <P.tip id="covered-calls-sell-receipt-tip" label="About the receipt">
              If all of it sells. Buyers can buy part, and you can stop selling the rest at any time. 1% of each premium goes to REGENT stakers. Strike payments wait in the contract until you collect them.
            </P.tip>
            <span class="covered-calls__status" role="status">{@refused}</span>
          </div>
          <dl id="covered-calls-sell-receipt" class="covered-calls__lines">
            <div>
              <dt>You receive</dt>
              <dd class="covered-calls__lead">
                <span id="covered-calls-sell-net" data-count>{F.usd(
                  @t.receipt && @t.receipt.net_premium
                )}</span>
                <small id="covered-calls-sell-yield">{@t.lead}</small>
              </dd>
            </div>
            <div>
              <dt>Fee</dt><dd id="covered-calls-sell-fee" data-count>
                {F.usd(@t.receipt && @t.receipt.fee)}
              </dd>
            </div>
            <div>
              <dt>If exercised</dt><dd id="covered-calls-sell-exercised" data-count>
                {F.usd(@t.receipt && @t.receipt.strike)}
              </dd>
            </div>
            <.window id="covered-calls-sell" expiry={@t.expiry} />
          </dl>
          <p id="covered-calls-sell-paid" class="covered-calls__note">
            Paid to your wallet each time a buyer buys. Nothing is paid until someone buys.
          </p>
        </section>

        <ul id="covered-calls-sell-outcomes" class="covered-calls__outcomes" aria-label="Outcomes">
          <li id="covered-calls-sell-kept">
            <strong>Not exercised</strong>
            <span data-count>{F.usd(@t.receipt && @t.receipt.net_premium)}</span>
            <small>You keep the premium and collect your {yours(@t.amount, @unit, @symbol)} after the window closes</small>
          </li>
          <li id="covered-calls-sell-taken">
            <strong>Exercised</strong>
            <span data-count>{F.usd(@t.receipt && @t.receipt.strike + @t.receipt.net_premium)}</span>
            <small>You keep the premium and collect the strike; the {@symbol} goes to the buyer</small>
          </li>
          <li id="covered-calls-sell-unsold">
            <strong>Unsold</strong>
            <span data-count>{held(@t.amount, @unit, @symbol)}</span>
            <small>Take it back at any time. Sold calls stay locked until the window closes.</small>
          </li>
        </ul>
        <.seller_risks id="covered-calls-sell-risks" symbol={@symbol} expiry={@t.expiry} />
      </div>
    </Regent.Structure.panel>
    """
  end

  defp bid_ticket(%{fields: fields, reading: reading, quote: quote} = assigns) do
    t = ticket(fields, reading, quote.value)
    unit = reading.unit

    assigns =
      assign(assigns,
        t: t,
        symbol: assigns.market.symbol,
        unit: unit,
        pay: t.order && Terms.usdc_for(t.amount, t.premium, unit),
        exercise: t.amount && t.strike && Terms.usdc_for(t.amount, t.strike, unit),
        break_even: t.strike && t.premium && t.strike + t.premium,
        min_sale: Terms.min_sale(t.amount || unit, unit),
        refused: refused(quote)
      )

    ~H"""
    <Regent.Structure.panel id="covered-calls-bid" class="covered-calls__ticket">
      <div class="covered-calls__fields">
        <.stock_price name="bid" reading={@reading} market={@market} />
        <PriceChart.price_line
          id="covered-calls-bid-price"
          points={@line}
          follow="covered-calls-bid-form"
        >
          <:level price={dollars(@t.strike)} name="Strike" />
          <:level price={dollars(@break_even)} name="Break-even" dotted />
        </PriceChart.price_line>
        <.terms name="bid" fields={@fields} t={@t} reading={@reading} symbol={@symbol} />
        <.live_component
          module={CoveredCallComponent}
          id="covered-call-bid"
          kind={:bid}
          symbol={@symbol}
          unit={@unit}
          order={@t.order}
          session_lease={@session_lease}
          current_human_id={@human_id}
        />
      </div>

      <div
        id="covered-calls-bid-result"
        class="covered-calls__result"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <section class="covered-calls__receipt" aria-labelledby="covered-calls-bid-receipt-title">
          <div class="covered-calls__label">
            <h3 id="covered-calls-bid-receipt-title">Receipt</h3>
            <P.tip id="covered-calls-bid-receipt-tip" label="About the receipt">
              The premium waits in the contract until sellers sell into the bid, each sale at least {F.tokens(
                @min_sale,
                @unit
              )} {@symbol} or all that is left. Stop the bid at any time, or wait for the expiry, and refund what isn't spent.
            </P.tip>
            <span class="covered-calls__status" role="status">{@refused}</span>
          </div>
          <dl id="covered-calls-bid-receipt" class="covered-calls__lines">
            <div>
              <dt>You pay</dt><dd id="covered-calls-bid-pay" data-count>
                {if @pay, do: F.usd_due(@pay), else: F.usd(nil)}
              </dd>
            </div>
            <.buyer_fee />
            <div>
              <dt>To exercise</dt><dd id="covered-calls-bid-exercise" data-count>
                {if @exercise, do: F.usd_due(@exercise), else: F.usd(nil)}
              </dd>
            </div>
            <div>
              <dt>On exercise</dt>
              <dd id="covered-calls-bid-get">
                <span data-count>{held(@t.amount, @unit, @symbol)}</span>
                <small :if={@t.amount && shares?(@reading)}>{shares(@t.amount, @reading)}</small>
              </dd>
            </div>
            <div>
              <dt>Break-even</dt><dd id="covered-calls-bid-break-even">
                {F.usd_due(@break_even)} <small>per {@symbol}</small>
              </dd>
            </div>
            <.window id="covered-calls-bid" expiry={@t.expiry} />
          </dl>
          <p id="covered-calls-bid-held" class="covered-calls__note">
            Held by the contract until a seller sells to you. Not guaranteed to fill. Stop and refund the rest at any time. Each sale arrives as its own position to exercise.
          </p>
          <.buyer_steps id="covered-calls-bid-steps" first="Approve USDC and place the bid now." />
        </section>
        <.buyer_outcomes
          id="covered-calls-bid-outcomes"
          symbol={@symbol}
          strike={@t.strike}
          break_even={@break_even}
        />
      </div>
    </Regent.Structure.panel>
    """
  end

  defp sale_ticket(%{bid: bid, reading: reading, typed: typed} = assigns) do
    unit = reading.unit
    amount = F.parse_tokens(typed, unit)

    assigns =
      assign(assigns,
        id: "covered-call-sell-#{bid.id}",
        symbol: assigns.market.symbol,
        unit: unit,
        amount: amount,
        order: amount && %{bid_id: bid.id, amount: amount},
        sale: amount && Terms.sale(bid, amount, unit),
        exercise: amount && Terms.usdc_for(amount, bid.strike_per_token, unit),
        least: Terms.least_sale(bid),
        max: assigns.balance && min(assigns.balance, Terms.available(bid)),
        under: under_price(bid, amount || unit, reading)
      )

    ~H"""
    <Regent.Structure.panel id={@id} class="covered-calls__ticket" aria-labelledby={"#{@id}-title"}>
      <div class="covered-calls__fields">
        <div class="covered-calls__market">
          <h3 id={"#{@id}-title"} class="covered-calls__title">Sell now</h3>
        </div>
        <CoveredCallComponent.stock id={"#{@id}-stock"} market={@market} />
        <p :if={@unlisted} id={"#{@id}-unlisted"} class="covered-calls__note">
          {unlisted_words(@unlisted, :bid, @symbol)}
        </p>
        <PriceChart.price_line id={"#{@id}-price"} points={@line}>
          <:level price={dollars(@bid.strike_per_token)} name="Strike" />
        </PriceChart.price_line>
        <form id={"#{@id}-form"} phx-change="sale" phx-submit="sale">
          <div class="covered-calls__field">
            <div class="covered-calls__label">
              <label for={"#{@id}-amount"}>Amount</label>
              <.balance_max
                :if={@max}
                id={@id}
                balance={@balance}
                max={@max}
                unit={@unit}
                symbol={@symbol}
              />
            </div>
            <span class="covered-calls__input">
              <input
                id={"#{@id}-amount"}
                name="amount"
                type="text"
                value={@typed}
                inputmode="decimal"
                autocomplete="off"
                spellcheck="false"
                placeholder="0"
              />
              <span aria-hidden="true">{@symbol}</span>
            </span>
          </div>
        </form>
        <.live_component
          module={CoveredCallComponent}
          id={"covered-call-sale-#{@bid.id}"}
          kind={:sell_to_bid}
          symbol={@symbol}
          unit={@unit}
          bid={@bid}
          order={@order}
          session_lease={@session_lease}
          current_human_id={@human_id}
        />
      </div>

      <div
        id={"#{@id}-result"}
        class="covered-calls__result"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <section class="covered-calls__receipt" aria-labelledby={"#{@id}-receipt-title"}>
          <div class="covered-calls__label">
            <h4 id={"#{@id}-receipt-title"}>Receipt</h4>
            <P.tip id={"#{@id}-receipt-tip"} label="About the receipt">
              1% of the premium goes to REGENT stakers. If the calls are exercised, the strike waits in the contract until you collect it.
            </P.tip>
          </div>
          <dl id={"#{@id}-receipt"} class="covered-calls__lines">
            <div>
              <dt>You receive</dt>
              <dd class="covered-calls__lead">
                <span id={"#{@id}-receive"} data-count>{F.usd(@sale && @sale.receive)}</span><small>Paid now</small>
              </dd>
            </div>
            <div>
              <dt>Premium</dt><dd id={"#{@id}-premium"} data-count>
                {F.usd(@sale && @sale.premium)}
              </dd>
            </div>
            <div>
              <dt>Fee</dt><dd id={"#{@id}-fee"} data-count>{F.usd(@sale && @sale.fee)}</dd>
            </div>
            <div>
              <dt>If exercised</dt><dd id={"#{@id}-exercised"} data-count>{F.usd(@exercise)}</dd>
            </div>
            <div>
              <dt>Wanted</dt><dd id={"#{@id}-wanted"}>
                {F.tokens(Terms.available(@bid), @unit)} {@symbol}
              </dd>
            </div>
            <div :if={@least != @unit}>
              <dt>Minimum</dt><dd id={"#{@id}-minimum"}>{F.tokens(@least, @unit)} {@symbol}</dd>
            </div>
            <.window id={@id} expiry={@bid.expiry} />
          </dl>
        </section>

        <ul id={"#{@id}-outcomes"} class="covered-calls__outcomes" aria-label="Outcomes">
          <li>
            <strong>Not exercised</strong>
            <span data-count>{F.usd(@sale && @sale.receive)}</span>
            <small>You keep the premium and collect your {yours(@amount, @unit, @symbol)} after the window closes</small>
          </li>
          <li>
            <strong>Exercised</strong>
            <span data-count>{F.usd(@sale && @exercise + @sale.receive)}</span>
            <small>You keep the premium and collect the strike; the {@symbol} goes to the buyer</small>
          </li>
        </ul>
        <.seller_risks id={"#{@id}-risks"} symbol={@symbol} expiry={@bid.expiry} under={@under} />
      </div>
    </Regent.Structure.panel>
    """
  end

  defp buy_ticket(%{listing: listing, reading: reading, typed: typed} = assigns) do
    unit = reading.unit
    left = Terms.available(listing)
    entered = if typed, do: F.parse_tokens(typed, unit), else: left
    too_many = is_integer(entered) and entered > left
    amount = if too_many, do: nil, else: entered
    break_even = listing.strike_per_token + listing.premium_per_token

    assigns =
      assign(assigns,
        id: "covered-call-buy-#{listing.id}",
        symbol: assigns.market.symbol,
        unit: unit,
        value: typed || F.tokens(left, unit),
        left: F.tokens(left, unit),
        too_many: too_many,
        amount: amount,
        order: entered && %{listing_id: listing.id, amount: entered},
        pay: amount && Terms.usdc_for(amount, listing.premium_per_token, unit),
        exercise: amount && Terms.usdc_for(amount, listing.strike_per_token, unit),
        break_even: break_even
      )

    ~H"""
    <Regent.Structure.panel id={@id} class="covered-calls__ticket" aria-labelledby={"#{@id}-title"}>
      <div class="covered-calls__fields">
        <div class="covered-calls__market">
          <h3 id={"#{@id}-title"} class="covered-calls__title">Buy calls</h3>
        </div>
        <CoveredCallComponent.stock id={"#{@id}-stock"} market={@market} />
        <p :if={@unlisted} id={"#{@id}-unlisted"} class="covered-calls__note">
          {unlisted_words(@unlisted, :listing, @symbol)}
        </p>
        <PriceChart.price_line id={"#{@id}-price"} points={@line}>
          <:level price={dollars(@listing.strike_per_token)} name="Strike" />
          <:level price={dollars(@break_even)} name="Break-even" dotted />
        </PriceChart.price_line>
        <form id={"#{@id}-form"} phx-change="buy" phx-submit="buy">
          <div class="covered-calls__field">
            <div class="covered-calls__label">
              <label for={"#{@id}-amount"}>Amount</label>
              <small id={"#{@id}-available"} class="covered-calls__hint" aria-live="polite">
                {if @too_many, do: "Only #{@left} available", else: "of #{@left}"}
              </small>
            </div>
            <span class="covered-calls__input">
              <input
                id={"#{@id}-amount"}
                name="amount"
                type="text"
                value={@value}
                inputmode="decimal"
                autocomplete="off"
                spellcheck="false"
                placeholder="0"
                aria-invalid={@too_many && "true"}
                aria-describedby={"#{@id}-available"}
              />
              <span aria-hidden="true">{@symbol}</span>
            </span>
          </div>
        </form>
        <.live_component
          module={CoveredCallComponent}
          id={"covered-call-fill-#{@listing.id}"}
          kind={:fill}
          symbol={@symbol}
          unit={@unit}
          listing={@listing}
          order={@order}
          session_lease={@session_lease}
          current_human_id={@human_id}
        />
      </div>

      <div
        id={"#{@id}-result"}
        class="covered-calls__result"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <section class="covered-calls__receipt" aria-labelledby={"#{@id}-receipt-title"}>
          <div class="covered-calls__label">
            <h4 id={"#{@id}-receipt-title"}>Receipt</h4>
          </div>
          <dl id={"#{@id}-receipt"} class="covered-calls__lines">
            <div>
              <dt>You pay</dt><dd id={"#{@id}-pay"} data-count>
                {if @pay, do: F.usd_due(@pay), else: F.usd(nil)}
              </dd>
            </div>
            <.buyer_fee />
            <div>
              <dt>To exercise</dt><dd id={"#{@id}-exercise"} data-count>
                {if @exercise, do: F.usd_due(@exercise), else: F.usd(nil)}
              </dd>
            </div>
            <div>
              <dt>On exercise</dt>
              <dd id={"#{@id}-get"}>
                <span data-count>{if @amount, do: "#{F.tokens(@amount, @unit)} #{@symbol}", else: "—"}</span>
                <small :if={@amount && shares?(@reading)}>{shares(@amount, @reading)}</small>
              </dd>
            </div>
            <div>
              <dt>Strike</dt><dd id={"#{@id}-strike"}>
                {F.unit_price(@listing.strike_per_token)} <small>per {@symbol}</small>
              </dd>
            </div>
            <div>
              <dt>Break-even</dt><dd id={"#{@id}-break-even"}>
                {F.usd_due(@break_even)} <small>per {@symbol}</small>
              </dd>
            </div>
            <.window id={@id} expiry={@listing.expiry} />
          </dl>
          <.buyer_steps id={"#{@id}-steps"} first="Approve USDC and buy now." />
        </section>
        <.buyer_outcomes
          id={"#{@id}-outcomes"}
          symbol={@symbol}
          strike={@listing.strike_per_token}
          break_even={@break_even}
        />
      </div>
    </Regent.Structure.panel>
    """
  end

  defp balance_max(assigns) do
    ~H"""
    <span id={"#{@id}-balance"} class="covered-calls__balance">
      <span class="visually-hidden">Balance</span>
      {F.tokens(@balance, @unit)} {@symbol}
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
      >
        Max
      </button>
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
          <:figure>{F.usd(spot(@reading))}</:figure>
          {price_words(@reading, @market.symbol)}
        </P.tip>
      </span>
    </div>
    <CoveredCallComponent.stock id={"covered-calls-#{@name}-stock"} market={@market} />
    """
  end

  attr :name, :string, required: true
  attr :fields, :map, required: true
  attr :t, :map, required: true
  attr :reading, :map, required: true
  attr :symbol, :string, required: true
  attr :balance, :integer, default: nil

  defp terms(assigns) do
    assigns =
      assign(assigns, unit: assigns.reading.unit, custom?: assigns.fields["strike"] == "custom")

    ~H"""
    <form id={"covered-calls-#{@name}-form"} phx-change={@name} phx-submit={@name}>
      <div class="covered-calls__field">
        <div class="covered-calls__label">
          <label for={"covered-calls-#{@name}-amount"}>Amount</label>
          <P.tip id={"covered-calls-#{@name}-amount-tip"} label="About the amount">
            Dividends during the week stay with the tokens: they raise each token's share count ({multiplier(
              @reading.multiplier
            )} shares per {@symbol} now), so they go to whoever ends up with the {@symbol}.
          </P.tip>
          <.balance_max
            :if={@balance}
            id={"covered-calls-#{@name}"}
            balance={@balance}
            max={@balance}
            unit={@unit}
            symbol={@symbol}
          />
        </div>
        <span class="covered-calls__input">
          <input
            id={"covered-calls-#{@name}-amount"}
            name="amount"
            type="text"
            value={@fields["amount"]}
            inputmode="decimal"
            autocomplete="off"
            spellcheck="false"
            placeholder="0"
          />
          <span aria-hidden="true">{@symbol}</span>
        </span>
        <small id={"covered-calls-#{@name}-value"} class="covered-calls__hint covered-calls__value">{amount_hint(
          @t,
          @reading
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
            :for={expiry <- @t.expiries}
            value={expiry}
            event={"#{@name}_expiry"}
            name="expiry"
            label={F.window(expiry)}
          >
            {F.date(expiry)}
          </:pill>
        </.pills>
      </fieldset>

      <fieldset class="covered-calls__field">
        <legend class="covered-calls__label">
          <span>Strike</span>
          <P.tip id={"covered-calls-#{@name}-strike-tip"} label="About the strike">
            {strike_words(@name, @symbol)}
          </P.tip>
        </legend>
        <.pills id={"covered-calls-#{@name}-strike"} active={@fields["strike"]}>
          <:pill
            :for={{choice, preset} <- presets(@t.presets)}
            value={choice}
            event={"#{@name}_strike"}
            name="strike"
            disabled={is_nil(preset)}
            strike={preset && F.plain_usd(preset.strike_per_token)}
          >
            <span>{F.unit_price(preset && preset.strike_per_token)}</span>
            <small>{above(preset)}</small>
          </:pill>
          <:pill value="custom" event={"#{@name}_strike"} name="strike" strike="custom">Custom</:pill>
        </.pills>
        <span class="covered-calls__input covered-calls__custom" inert={!@custom?}>
          <input
            id={"covered-calls-#{@name}-custom"}
            name="custom"
            type="text"
            value={@fields["custom"]}
            inputmode="decimal"
            autocomplete="off"
            spellcheck="false"
            placeholder="0.00"
            aria-label="Custom strike"
          />
          <span aria-hidden="true">USDC</span>
        </span>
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
          >
            Model {F.usd(@t.suggested)}
          </button>
        </div>
        <span class="covered-calls__input">
          <input
            id={"covered-calls-#{@name}-premium"}
            name="premium"
            type="text"
            value={@fields["premium"] || (@t.suggested && F.plain_usd(@t.suggested))}
            inputmode="decimal"
            autocomplete="off"
            spellcheck="false"
            placeholder="0.00"
          />
          <span aria-hidden="true">per {@symbol}</span>
        </span>
        <small id={"covered-calls-#{@name}-live"} class="covered-calls__hint covered-calls__live">
          {live_price(@name, @t, @reading, @symbol)}
        </small>
      </div>
    </form>
    """
  end

  defp window(assigns) do
    ~H"""
    <div>
      <dt>Opens</dt><dd><CoveredCallComponent.local_time id={"#{@id}-opens"} at={@expiry} /></dd>
    </div>
    <div>
      <dt>Closes</dt><dd>
        <CoveredCallComponent.local_time id={"#{@id}-closes"} at={@expiry + Terms.exercise_window()} />
      </dd>
    </div>
    """
  end

  defp buyer_fee(assigns) do
    ~H"""
    <div>
      <dt>Fee</dt><dd>None on top <small>1% comes out of the seller's side</small></dd>
    </div>
    """
  end

  defp buyer_steps(assigns) do
    ~H"""
    <p id={@id} class="covered-calls__note">
      You must exercise yourself between Opens and Closes. Calls not exercised by then end, and
      the premium is not returned. {@first} In the window: approve USDC and exercise, then
      collect the stock.
    </p>
    """
  end

  attr :id, :string, required: true
  attr :symbol, :string, required: true
  attr :expiry, :integer, required: true
  attr :under, :map, default: nil

  defp seller_risks(assigns) do
    ~H"""
    <p id={@id} class="covered-calls__risks">
      <strong>Risks</strong>
      <span :if={@under} id={"#{@id}-under"}>
        This bid is under the price: if exercised you receive {F.usd(@under.receive)} for {@under.tokens} {@symbol} priced at {F.usd(
          @under.worth
        )}.
      </span>
      Once sold, your {@symbol} is locked until the window closes on {F.window_closes(@expiry)}.
      If the price falls you cannot sell it before then. If the price rises above the strike,
      the gain above it goes to the buyer. The buyer chooses. Nothing is exercised automatically.
    </p>
    """
  end

  defp buyer_outcomes(assigns) do
    ~H"""
    <ul id={@id} class="covered-calls__outcomes" aria-label="Outcomes">
      <li>
        <strong>Above break-even</strong><span>{@symbol}'s price over {F.usd_due(@break_even)}</span><small>Exercising costs less than the price</small>
      </li>
      <li>
        <strong>In between</strong><span>{@symbol}'s price {F.usd(@strike)} – {F.usd_due(@break_even)}</span><small>Exercise to win back part of the premium</small>
      </li>
      <li>
        <strong>Below strike</strong><span>{@symbol}'s price under {F.usd(@strike)}</span><small>Let it lapse; the premium is spent</small>
      </li>
    </ul>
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
      <span
        id={"#{@id}-ink"}
        class="covered-calls__pill-ink"
        data-ink
        aria-hidden="true"
        phx-mounted={JS.ignore_attributes(["style"])}
      ></span>
      <button
        :for={pill <- @pill}
        type="button"
        data-tab={pill.value}
        aria-pressed={to_string(to_string(pill.value) == to_string(@active))}
        aria-label={pill[:label]}
        disabled={pill[:disabled]}
        data-strike={pill[:strike]}
        phx-click={pill.event}
        {%{"phx-value-#{pill.name}" => pill.value}}
      >
        {render_slot(pill)}
      </button>
    </div>
    """
  end

  defp presets([_, _, _] = presets), do: Enum.zip(@presets, presets)
  defp presets(_), do: Enum.map(@presets, &{&1, nil})
  defp above(nil), do: "—"
  defp above(p), do: "+#{:erlang.float_to_binary(p.above_reference * 100, decimals: 1)}%"
  defp suggest?(%{edited?: e, typed: t, suggested: s}), do: e and is_integer(s) and t != s
  defp dollars(nil), do: nil
  defp dollars(micro), do: micro / 1_000_000
  defp held(nil, _, _), do: "—"
  defp held(amount, u, s), do: "#{F.tokens(amount, u)} #{s}"
  defp yours(nil, _, s), do: s
  defp yours(amount, u, s), do: held(amount, u, s)

  defp refused(%Read{state: s, error: :price_unavailable}) when s in [:error, :stale],
    do: "No reference price right now"

  defp refused(%Read{state: s}) when s in [:error, :stale], do: "The price couldn't be read"
  defp refused(_), do: nil

  defp strike_words("sell", s),
    do: "The price per #{s} the buyer pays if they exercise. Any rise above it goes to the buyer."

  defp strike_words("bid", s),
    do: "The price per #{s} you pay if you exercise. Any rise above it is yours."

  defp under_price(bid, amount, reading) do
    if spot = spot(reading) do
      receive =
        Terms.usdc_for(amount, bid.strike_per_token, reading.unit) +
          Terms.sale(bid, amount, reading.unit).receive

      worth = div(amount * spot, reading.unit)

      if receive < worth,
        do: %{tokens: F.tokens(amount, reading.unit), receive: receive, worth: worth}
    end
  end

  defp offer(_, _, _, id) when not is_integer(id), do: nil

  defp offer(offered, linked, kind, id) do
    Enum.find(offered, &(&1.id == id)) ||
      case linked do
        %{kind: ^kind, id: ^id, result: {:ok, %{record: record, now: now}}} ->
          if open?(kind, record, now), do: record

        _ ->
          nil
      end
  end

  defp open?(:listing, l, now), do: Terms.stage(l, now) == :open
  defp open?(:bid, b, now), do: Terms.bid_stage(b, now) == :open

  defp shut(kind, :unknown, _), do: "There is no #{kind} by that number."

  defp shut(kind, id, %{kind: kind, id: id, result: result}) do
    case result do
      {:ok, %{record: r, now: now}} ->
        stage_words(kind, id, r, now)

      {:error, u} when u in [:unknown_listing, :unknown_bid] ->
        shut(kind, :unknown, nil)

      {:error, _} ->
        "#{if(kind == :listing, do: "Listing", else: "Bid")} #{id} couldn't be read just now. Try again in a moment."

      :reading ->
        nil
    end
  end

  defp shut(_, _, _), do: nil

  defp stage_words(:listing, id, l, now) do
    case Terms.stage(l, now) do
      :open -> nil
      :stopped -> "Listing #{id} was stopped."
      :sold -> "Listing #{id} has sold out."
      _ -> "Listing #{id} has passed its expiry."
    end
  end

  defp stage_words(:bid, id, b, now) do
    case Terms.bid_stage(b, now) do
      :open -> nil
      :cancelled -> "Bid #{id} was stopped."
      :sold -> "Bid #{id} has nothing left to sell into."
      :expired -> "Bid #{id} has passed its expiry."
    end
  end

  defp unlisted(offer, offered, reading, rank) do
    same = Enum.filter(offered, &(&1.expiry == offer.expiry))

    cond do
      Enum.any?(offered, &(&1.id == offer.id)) -> nil
      offer.expiry not in Terms.expiries(reading.now) -> :expiry
      Terms.dust?(offer, reading.unit) -> :dust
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

  defp spot(reading) do
    case Quote.spot(reading) do
      {:ok, spot} -> spot
      {:error, :price_unavailable} -> nil
    end
  end

  defp price_words(%{price: %{updated_at: at}, now: now} = reading, s) do
    if spot(reading),
      do:
        "Chainlink's price for #{s} on Base, #{age(now - at)}. A reference, not a price you can trade at.",
      else: "Chainlink's price for #{s} on Base is more than four days old."
  end

  defp price_words(_, s), do: "Chainlink's price for #{s} on Base couldn't be read just now."

  defp reference(%{price: %{updated_at: at}, now: now} = r),
    do: if(spot(r), do: "Reference · #{old(now - at)}", else: "Reference")

  defp reference(_), do: "Reference"
  defp old(s) when s >= 2 * 86_400, do: "#{div(s, 86_400)} days old"
  defp old(s) when s >= 2 * 3_600, do: "#{div(s, 3_600)} hours old"
  defp old(_), do: "under 2 hours old"
  defp age(s) when s >= 2 * 86_400, do: "updated #{div(s, 86_400)} days ago"
  defp age(s) when s >= 2 * 3_600, do: "updated #{div(s, 3_600)} hours ago"
  defp age(_), do: "updated in the last two hours"

  defp live_price("sell", t, r, s),
    do:
      r.bids
      |> Enum.filter(&same_terms?(&1, t))
      |> Enum.max_by(& &1.premium_per_token, fn -> nil end)
      |> live_words("Best bid", r, s)

  defp live_price("bid", t, r, s),
    do:
      r.listings
      |> Enum.filter(&same_terms?(&1, t))
      |> Enum.min_by(& &1.premium_per_token, fn -> nil end)
      |> live_words("Lowest ask", r, s)

  defp same_terms?(o, t), do: o.expiry == t.expiry and o.strike_per_token == t.strike
  defp live_words(nil, _, _, _), do: nil

  defp live_words(o, name, r, s),
    do:
      "#{name} #{F.unit_price(o.premium_per_token)} · #{F.tokens(Terms.available(o), r.unit)} #{s}"

  defp multiplier(wad),
    do:
      wad
      |> Decimal.new()
      |> Decimal.div(Decimal.new(1_000_000_000_000_000_000))
      |> Decimal.round(4)
      |> Decimal.to_string(:normal)

  defp shares?(%{multiplier: wad}), do: wad != 1_000_000_000_000_000_000
  defp amount_hint(%{amount: nil}, _), do: nil

  defp amount_hint(%{amount: amount, value: value}, reading) do
    Enum.join(
      Enum.reject([if(value, do: "≈ #{F.usd(value)}"), shares(amount, reading)], &is_nil/1),
      " · "
    )
  end

  defp shares(raw, %{multiplier: wad, unit: unit} = r),
    do: if(shares?(r), do: "#{F.tokens(Chain.shares(raw, wad), unit)} shares")
end
