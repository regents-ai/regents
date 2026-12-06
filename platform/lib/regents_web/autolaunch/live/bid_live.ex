defmodule RegentsWeb.Autolaunch.BidLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [human_actor: 1, current_human_id: 1, signed_in_wallet: 1, display_time: 1]

  import RegentsWeb.Autolaunch.Components.MarketCard, only: [auction_status: 1]
  import RegentsWeb.Autolaunch.Components.SwapModal

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.{AuctionBook, ChainHead, StoredImage, Token}
  alias Regents.Autolaunch.Robinhood.Positions, as: RobinhoodPositions
  alias RegentsWeb.Autolaunch.Components.AuctionBook, as: AuctionBookComponent
  alias RegentsWeb.Autolaunch.Components.BidPlaced

  alias RegentsWeb.Autolaunch.{
    BidSettlementComponent,
    LabMarket,
    LiveListings,
    Paths,
    RobinhoodStockBidComponent,
    TokenDisplay
  }

  @robinhood_id ~r/\A(0x[0-9a-f]{40}):(\d{1,78})\z/

  def mount(%{"id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign(RegentsWeb.Autolaunch.PublicDocuments.page(:bid))
     |> assign(
       id: id,
       dialog: nil,
       queued?: false,
       bid: %AsyncResult{},
       book: %AsyncResult{},
       robinhood_clock: ChainHead.block("robinhood")
     )
     |> LabMarket.subscribe_heads()
     |> LabMarket.subscribe_wallet_bids()
     |> LiveListings.subscribe()
     |> read()}
  end

  def handle_params(_, _, socket), do: {:noreply, socket}
  def handle_event("open_settlement", _, socket), do: {:noreply, assign(socket, :dialog, :settle)}
  def handle_event("open_early", _, socket), do: {:noreply, assign(socket, :dialog, :early)}
  def handle_event("close_trade", _, socket), do: {:noreply, assign(socket, :dialog, nil)}

  def handle_info({:autolaunch_listings_changed, auction_id}, socket) do
    if match?(%{listing: %{id: ^auction_id}}, socket.assigns.bid.result),
      do: {:noreply, LiveListings.schedule(socket)},
      else: {:noreply, socket}
  end

  def handle_info(:reread_listings, socket),
    do: {:noreply, socket |> LiveListings.taken() |> request_read()}

  def handle_info({:shared_reading, {:chain_head, _}}, socket),
    do:
      {:noreply,
       socket |> assign(:robinhood_clock, ChainHead.block("robinhood")) |> request_read()}

  def handle_info({m, _}, socket) when m in [:autolaunch_bid_changed, :bid_settlement_changed],
    do: {:noreply, request_read(socket)}

  def handle_info({m, _}, socket) when m in [:bid_draft_price, :robinhood_outbid],
    do: {:noreply, socket}

  def handle_async(:robinhood, {:ok, res}, socket),
    do: {:noreply, socket |> shown(res) |> read_queued()}

  def handle_async(:robinhood, {:exit, r}, socket),
    do: {:noreply, socket |> shown({:error, r}) |> read_queued()}

  def handle_async(:book, {:ok, {:ok, b}}, socket),
    do: {:noreply, assign(socket, :book, AsyncResult.ok(socket.assigns.book, b))}

  def handle_async(:book, {:ok, {:error, r}}, socket),
    do: {:noreply, assign(socket, :book, AsyncResult.failed(socket.assigns.book, r))}

  def handle_async(:book, {:exit, r}, socket),
    do: {:noreply, assign(socket, :book, AsyncResult.failed(socket.assigns.book, r))}

  def render(assigns) do
    assigns =
      assign(assigns,
        signed_in?: assigns.account_control.kind == :signed_in,
        human_id: current_human_id(assigns.access_context)
      )

    ~H"""
    <section id="autolaunch-bid" class="bid-page">
      <.link navigate="/autolaunch/portfolio" class="bid-page__back">Portfolio</.link>
      <header :if={!is_map(@bid.result)} class="bid-page__header">
        <h1>{if @bid.result == :missing, do: "We can’t find that bid", else: "Your bid"}</h1>
      </header>
      <section :if={@account_control.kind == :sign_in} class="rg-account rg-account--signed-out">
        <p>Sign in to see your bid.</p>
        <Regent.Primitives.button
          type="button"
          class="account-control__sign-in"
          data-account-target="sign-in"
        >Sign in</Regent.Primitives.button>
      </section>
      <%= if @account_control.kind != :sign_in do %>
        <RegentsWeb.Autolaunch.Components.Loading.placeholder
          :if={@bid.loading && is_nil(@bid.result)}
          label="Reading your bid"
        />
        <p :if={@bid.failed && is_nil(@bid.result)} class="bid-page__note" role="alert">
          Your bid could not be read just now. Try again in a moment.
        </p>
        <div :if={@bid.ok? && @bid.result == :missing} class="autolaunch-empty" role="status">
          <p>The wallet you signed in with has no bid at this address.</p>
          <.link navigate="/autolaunch/portfolio" class="rg-button rg-button--primary"><span class="rg-button__label">See your bids</span></.link>
        </div>
        <.bid
          :if={is_map(@bid.result)}
          bid={@bid.result}
          book={@book}
          dialog={@dialog}
          observed={@robinhood_clock}
          signed_in?={@signed_in?}
          human_id={@human_id}
          session_lease={@session_lease}
        />
      <% end %>
    </section>
    """
  end

  defp bid(assigns) do
    {line, slot} = next(assigns.bid, assigns.book)

    assigns =
      assign(assigns, mine: mine(assigns.bid), line: line, slot: slot, costs: costs(assigns.bid))

    ~H"""
    <header class="bid-page__header">
      <span class="market-list__art">
        <img
          :if={@bid.image}
          src={StoredImage.sized(@bid.image, 96)}
          width="40"
          height="40"
          decoding="async"
          alt=""
        />
        <span :if={!@bid.image}>{String.first(@bid.name)}</span>
      </span>
      <div>
        <h1>Your bid on {@bid.name}</h1>
        <p class="bid-page__note">
          {@bid.chain_name} ·
          <.link :if={@bid.path} navigate={@bid.path}>{@bid.symbol}</.link><span :if={!@bid.path}>{@bid.symbol}</span>
        </p>
      </div>
      <div :if={@bid.listing} class="bid-page__status">
        <.auction_status id="bid-page-time" auction={@bid.listing} />
      </div>
    </header>
    <section class="rg-account" aria-labelledby="bid-mine-title">
      <h2 id="bid-mine-title">What is mine</h2>
      <dl class="rg-account__metrics bid-page__mine">
        <div :for={{label, fig, detail} <- @mine}>
          <dt>{label}</dt><dd>{fig}</dd><dd class="bid-page__detail">{detail}</dd>
        </div>
      </dl>
    </section>
    <section class="rg-account" aria-labelledby="bid-next-title">
      <h2 id="bid-next-title">What may happen next</h2>
      <p class="bid-page__line">{@line}</p>
      <div class="bid-page__slot">
        <Regent.Primitives.button :if={match?({:press, _}, @slot)} phx-click="open_settlement">{elem(
          @slot,
          1
        )}</Regent.Primitives.button>
        <Regent.Primitives.button :if={@slot == :early_dialog} phx-click="open_early">Withdraw</Regent.Primitives.button>
        <.live_component
          :if={@slot == :early_return}
          module={BidSettlementComponent}
          id={"bid-early-#{@bid.position.id}"}
          early
          position={@bid.position}
          authenticated={@signed_in?}
          current_human_id={@human_id}
          session_lease={@session_lease}
        />
        <p :if={match?({:wait, _}, @slot)} class="bid-page__note">{elem(@slot, 1)}</p>
      </div>
    </section>
    <section class="rg-account" aria-labelledby="bid-cost-title">
      <h2 id="bid-cost-title">What it cost</h2>
      <ul class="rg-account__history">
        <li :for={c <- @costs}>
          <p>{c.words}</p>
          <span class="bid-page__link">
            <a
              :if={c.hash}
              href={BidPlaced.transaction_url(@bid.chain, c.hash)}
              target="_blank"
              rel="noopener noreferrer"
            >{BidPlaced.explorer(@bid.chain)}</a>
          </span>
          <span class="rg-account__when">{c.when}</span>
        </li>
      </ul>
    </section>
    <.dialog
      :if={@dialog}
      kind={@dialog}
      bid={@bid}
      observed={@observed}
      signed_in?={@signed_in?}
      human_id={@human_id}
      session_lease={@session_lease}
    />
    """
  end

  defp dialog(%{bid: %{chain: :base}} = assigns) do
    ~H"""
    <.settlement_modal
      id={"bid-settle-#{@bid.position.id}"}
      position={@bid.position}
      authenticated={@signed_in?}
      current_human_id={@human_id}
      session_lease={@session_lease}
    />
    """
  end

  defp dialog(%{bid: %{chain: :robinhood, listing: l}} = assigns) do
    assigns =
      assign(assigns,
        listing: l,
        stake_path: if(assigns.bid.position.token, do: Paths.token_stake(l))
      )

    ~H"""
    <.robinhood_bid_modal
      id={"bid-#{@kind}-#{@listing.id}"}
      auction={@listing}
      ended={if @kind == :settle, do: RobinhoodStockBidComponent.ended_copy(@listing)}
      stake_path={@stake_path}
      observed={@observed}
      authenticated={@signed_in?}
      current_human_id={@human_id}
      session_lease={@session_lease}
    />
    """
  end

  defp mine(bid) do
    exit = Enum.find(bid.settlements, &(&1.kind == :exit))
    used = exit && Decimal.max(Decimal.sub(bid.put_in, exit.currency), Decimal.new(0))

    avg =
      used && Decimal.gt?(exit.tokens, 0) &&
        "#{figure(exit.tokens, bid.symbol)} at #{figure(Decimal.div(used, exit.tokens), bid.unit)} each"

    [
      {"Put in", figure(bid.put_in, bid.unit), nil},
      {"Used", used && figure(used, bid.unit), avg || nil},
      {"Not used", exit && figure(exit.currency, bid.unit), nil},
      {"Your max price", figure(bid.max_price, bid.unit), "per token"},
      {"Tokens", exit && figure(exit.tokens, bid.symbol), nil}
    ]
    |> Enum.map(fn {l, f, d} -> {l, f || "-", d} end)
  end

  defp figure(amt, unit), do: "#{TokenDisplay.short(amt)} #{unit}"

  defp next(%{chain: :base, position: pos, listing: a} = bid, book) do
    case pos.status do
      :active when a.state == :active -> open(pos, a, book)
      :active -> {"Bidding has ended.", {:wait, "Nothing to do until the auction settles"}}
      :returnable -> settle(bid, a.state, BidSettlementComponent.spent?(pos))
      :claimable -> {"Your tokens are ready to claim.", {:press, claim(bid)}}
      :awaiting_claim -> claims_later()
      _ -> settled()
    end
  end

  defp next(%{chain: :robinhood, listing: nil}, _),
    do: {"This auction is not listed on this site.", {:wait, "Nothing to do here"}}

  defp next(%{chain: :robinhood, position: pos, listing: l} = bid, _) do
    case pos.standing do
      :in ->
        buying(l)

      s when s in [:sharing, :outbid] ->
        {AuctionBookComponent.standing_label(s), :early_dialog}

      :ended ->
        {"Bidding has ended.", {:wait, "Nothing to do until the launch finishes"}}

      :refundable ->
        settle(
          %{bid | put_in: Decimal.new(pos.refundable, max_digits: :infinity)},
          :failed,
          false
        )

      :graduated ->
        settle(bid, :graduated, false)

      :filled ->
        claims_later()

      :claimable ->
        {"Your tokens are ready to claim.", {:press, claim(bid)}}

      _ ->
        settled()
    end
  end

  defp open(pos, a, %{ok?: true, result: book}) do
    case AuctionBook.bid_standing(pos, a, book) do
      :in -> buying(a)
      s -> {AuctionBookComponent.standing_label(s), :early_return}
    end
  end

  defp open(_, _, %{failed: f}) when f not in [nil, false],
    do: {"Bidding is open.", :early_return}

  defp open(_, _, _), do: {"Bidding is open.", {:wait, "Reading the auction's price…"}}

  defp buying(a),
    do:
      {AuctionBookComponent.standing_label(:in),
       {:wait, "Nothing to do until #{display_time(a.estimated_end_at)}"}}

  defp settle(bid, :failed, _),
    do:
      {"The auction did not reach its minimum.",
       {:press,
        BidSettlementComponent.refund_label(Decimal.to_string(bid.put_in, :normal), bid.unit)}}

  defp settle(bid, _, true), do: {"The auction has settled.", {:press, claim(bid)}}

  defp settle(bid, _, false),
    do: {"The auction has settled.", {:press, "Withdraw unspent #{bid.unit}"}}

  defp claims_later,
    do: {"Your tokens cannot be claimed yet.", {:wait, "Nothing to do until claims open"}}

  defp settled, do: {"This bid is settled.", {:wait, "Nothing left to do"}}

  defp claim(bid) do
    case Enum.find(bid.settlements, &(&1.kind == :exit)) do
      %{tokens: t} -> "Claim #{figure(t, bid.symbol)}"
      nil -> "Claim #{bid.symbol}"
    end
  end

  defp costs(bid) do
    placed =
      case bid.placed do
        %{} = p ->
          %{
            words: "Bid #{figure(p.display_amount, p.display_symbol)}",
            hash: p.transaction_hash,
            when: display_time(p.occurred_at)
          }

        nil ->
          %{words: "Bid #{figure(bid.put_in, bid.unit)}", hash: nil, when: nil}
      end

    kinds = Enum.map(bid.settlements, & &1.kind)
    exited = if match?(%{listing: %{state: :failed}}, bid), do: "Refunded", else: "Withdrawn"

    unrecorded =
      for {k, w} <- [exit: exited, claim: "Claimed"],
          k in bid.done and k not in kinds,
          do: %{words: w, hash: nil, when: nil}

    [placed | Enum.map(bid.settlements, &settlement(&1, bid, exited)) ++ unrecorded]
  end

  defp settlement(%{kind: :exit} = r, bid, exited) do
    verb = if exited == "Refunded", do: "Refunded", else: "Withdrew"
    filled = if Decimal.gt?(r.tokens, 0), do: ", #{figure(r.tokens, bid.symbol)} filled", else: ""

    %{
      words: "#{verb} #{figure(r.currency, bid.unit)}#{filled}",
      hash: r.transaction_hash,
      when: display_time(r.occurred_at)
    }
  end

  defp settlement(%{kind: :claim} = r, bid, _),
    do: %{
      words: "Claimed #{figure(r.tokens, bid.symbol)}",
      hash: r.transaction_hash,
      when: display_time(r.occurred_at)
    }

  defp read(socket) do
    actor = human_actor(socket.assigns.access_context)
    wallet = signed_in_wallet(socket.assigns.access_context)

    case {actor, parse(socket.assigns.id)} do
      {nil, _} ->
        socket

      {_, :error} ->
        shown(socket, {:ok, :missing})

      {actor, {:base, id}} ->
        socket |> shown(base(id, actor)) |> read_book()

      {_, {:robinhood, a, id}} ->
        load_robinhood(socket, wallet, a, id)
    end
  end

  defp load_robinhood(socket, wallet, a, id) do
    socket = assign(socket, :bid, AsyncResult.loading(socket.assigns.bid))

    if connected?(socket),
      do: start_async(socket, :robinhood, fn -> robinhood(wallet, a, id) end),
      else: socket
  end

  defp read_book(%{assigns: %{bid: %{result: %{position: %{status: :active}, listing: a}}}} = s)
       when a.state == :active do
    if connected?(s),
      do:
        s
        |> assign(:book, AsyncResult.loading(s.assigns.book))
        |> start_async(:book, fn -> AuctionBook.base(a) end),
      else: s
  end

  defp read_book(s), do: s

  defp request_read(s),
    do: if(s.assigns.bid.loading, do: assign(s, :queued?, true), else: read(s))

  defp read_queued(%{assigns: %{queued?: true}} = s), do: s |> assign(:queued?, false) |> read()
  defp read_queued(s), do: s
  defp shown(s, {:ok, b}), do: assign(s, :bid, AsyncResult.ok(s.assigns.bid, b))
  defp shown(s, {:error, r}), do: assign(s, :bid, AsyncResult.failed(s.assigns.bid, r))

  defp parse("lab:" <> _ = id), do: {:base, id}

  defp parse(id) do
    case Regex.run(@robinhood_id, id) do
      [_, a, bid_id] -> {:robinhood, a, bid_id}
      _ -> :error
    end
  end

  defp base(bid_id, actor) do
    case Regents.Autolaunch.get_my_bid_position(bid_id, actor: actor, not_found_error?: false) do
      {:ok, nil} ->
        {:ok, :missing}

      {:error, %Ash.Error.Invalid{}} ->
        {:ok, :missing}

      {:ok, pos} ->
        a = pos.auction

        build_bid(a.id, pos.onchain_bid_id, %{
          chain: :base,
          chain_name: "Base",
          position: pos,
          listing: a,
          name: a.title,
          symbol: a.token_symbol,
          unit: a.quote_token_symbol,
          image: a.image,
          path: if(match?(%Token{}, pos.token), do: Paths.token(a), else: Paths.auction(a)),
          put_in: Decimal.new(pos.amount, max_digits: :infinity),
          max_price: Decimal.new(pos.max_price, max_digits: :infinity),
          done:
            done(
              pos.status in [:awaiting_claim, :claimable, :returned, :claimed],
              pos.status == :claimed
            )
        })

      error ->
        error
    end
  end

  defp robinhood(wallet, auction, bid_id) do
    with {:ok, positions} <- RobinhoodPositions.read_wallet(wallet) do
      case Enum.find(positions, &(&1.auction == auction and &1.bid_id == bid_id)) do
        nil ->
          {:ok, :missing}

        pos ->
          l = pos.listing

          build_bid(l && l.id, pos.bid_id, %{
            chain: :robinhood,
            chain_name: "Robinhood",
            position: pos,
            listing: l,
            name: pos.name,
            symbol: pos.symbol,
            unit: pos.stock_symbol,
            image: pos.image,
            path: Paths.robinhood_bid_page(pos),
            put_in: Decimal.new(pos.committed, max_digits: :infinity),
            max_price: Decimal.new(pos.max_price, max_digits: :infinity),
            done:
              done(
                pos.standing in [:filled, :claimable, :returned, :claimed],
                pos.standing == :claimed
              )
          })
      end
    end
  end

  defp build_bid(auction_id, bid_id, attrs) do
    with {:ok, stored} <- stored(auction_id, bid_id), do: {:ok, Map.merge(stored, attrs)}
  end

  defp done(exited?, claimed?), do: for({k, true} <- [exit: exited?, claim: claimed?], do: k)

  defp stored(a, b) when is_nil(a) or is_nil(b), do: {:ok, %{placed: nil, settlements: []}}

  defp stored(auction_id, bid_id) do
    with {:ok, placed} <- Regents.Autolaunch.auction_bid(auction_id, bid_id),
         {:ok, settlements} <- Regents.Autolaunch.bid_settlements(auction_id, bid_id),
         do: {:ok, %{placed: placed, settlements: settlements}}
  end
end
