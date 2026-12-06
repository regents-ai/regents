defmodule RegentsWeb.Autolaunch.StocksCreateLive do
  @moduledoc false
  use RegentsWeb, :live_view
  import RegentsWeb.Autolaunch.Components.CreateForm
  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_select: 1]

  alias RegentChain.Address
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{LaunchChain, ReadFailure, Stocks}
  alias Regents.Autolaunch.Stocks.{Assets, LaunchActions, LaunchDraft, LaunchDraftImageStorage}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, CreateForm, MarketCard, StockSelect}
  alias RegentsWeb.Autolaunch.UsdValue
  alias RegentsWeb.Live.Session

  @link_params CreateForm.link_params()
  @token_detail_params ~w(name symbol description website) ++ @link_params
  @sections %{
    "autosave_stocks_token_details" => @token_detail_params,
    "autosave_stocks_terms" => ~w(stock_address)
  }
  @stored_params @token_detail_params ++ ~w(image stock_address)
  @autosave_events ~w(autosave_stocks_token_details autosave_stocks_terms)
  @actions %{
    "autosave_stocks_token_details" => :autosave_token_details,
    "autosave_stocks_terms" => :autosave_terms
  }
  @chains %{"base" => :base, "robinhood" => :robinhood}

  def mount(params, _, socket) do
    socket =
      socket
      |> CreateForm.base_assigns("/autolaunch/create", @stored_params,
        launch_chain: :base,
        linked_token: params["token"],
        linked_pair: linked_pair(params),
        suggested_stock: nil,
        draft: nil,
        market: %{prices: %{}, venues: []},
        market_loading?: false,
        stock_sort: "alphabetical"
      )
      |> assign_stocks()
      |> CreateForm.watch_launches_paused("stocks", &LaunchActions.launches_paused/0)

    mount_for_actor(socket, CreateForm.human_actor(socket))
  end

  defp mount_for_actor(socket, nil) do
    socket = assign_sketch(socket, %LaunchDraft{})

    {:ok,
     if(connected?(socket), do: socket |> choose_linked_stock() |> assign_market(), else: socket)}
  end

  defp mount_for_actor(socket, actor) do
    socket =
      socket
      |> CreateForm.allow_image_upload(:stocks_image, &handle_image_progress/3)
      |> assign(current_human_id: actor.human_account_id)

    if connected?(socket) do
      CreateForm.subscribe_creator(actor, "memestock")

      {:ok,
       socket
       |> load_draft(actor)
       |> assign_connections()
       |> choose_linked_stock()
       |> assign_market()
       |> CreateForm.assign_ticker_taken()}
    else
      {:ok, socket}
    end
  end

  def handle_params(_, _, s), do: {:noreply, s}

  def handle_event(event, params, socket) when event in @autosave_events do
    values = Map.take(params["stock_draft"] || %{}, Map.fetch!(@sections, event))
    {:noreply, autosaved(socket, event, values)}
  end

  def handle_event("type_stocks_token_details", params, s),
    do: {:noreply, CreateForm.merge_typed(s, params, "stock_draft", @token_detail_params)}

  def handle_event("autosave_stocks_field", %{"field" => f, "value" => v}, socket)
      when f in @token_detail_params and is_binary(v) do
    if v == CreateForm.saved_value(socket.assigns.draft || socket.assigns.sketch, f) and
         not is_map_key(socket.assigns.draft_errors, f),
       do: {:noreply, socket},
       else: {:noreply, autosaved(socket, "autosave_stocks_token_details", %{f => v})}
  end

  def handle_event("use_linked_stock", _, %{assigns: %{suggested_stock: stock}} = s)
      when not is_nil(stock),
      do: {:noreply, s |> select_linked_pair(stock) |> assign_market()}

  def handle_event("read_stocks", _, s), do: {:noreply, s |> assign_stocks() |> assign_market()}

  def handle_event("sort_stocks", %{"by" => by}, s),
    do: {:noreply, if(by in StockSelect.sorts(), do: assign(s, :stock_sort, by), else: s)}

  def handle_event("choose_chain", %{"chain" => chain}, socket) when is_map_key(@chains, chain) do
    case chosen_chain(socket, Map.fetch!(@chains, chain)) do
      {:ok, s} ->
        {:noreply, s}

      :error ->
        {:noreply,
         assign(socket,
           draft_notice: %{tone: :error, message: "The chain could not be changed. Try again."}
         )}
    end
  end

  def handle_event("restore_draft", %{"values" => values}, socket) when is_map(values),
    do: CreateForm.restore_event(socket, values, &restore/2)

  def handle_event(_, _, s), do: {:noreply, s}

  def handle_info(msg, socket) do
    CreateForm.handle_common_info(msg, socket, %{
      kind: "memestock",
      head: "stocks",
      paused: &LaunchActions.launches_paused/0,
      reload_view: &load_draft/2,
      reload_draft: fn a -> CreateForm.reload_or_error(&get_draft/1, a, :draft_missing) end,
      assign_loaded: fn s, d, _ -> assign_draft(s, d) end,
      assign_connections: &assign_connections/1
    })
  end

  def handle_async(:market, {:ok, m}, s),
    do: {:noreply, assign(s, market: m, market_loading?: false)}

  def handle_async(:market, _, s),
    do: {:noreply, assign(s, market: %{prices: %{}, venues: []}, market_loading?: false)}

  def handle_async(:launches_paused, {:ok, {:ok, p}}, s),
    do: {:noreply, assign(s, launches_paused?: p)}

  def handle_async(:launches_paused, _, s), do: {:noreply, s}

  def render(assigns) do
    assigns = assign(assigns, render_assigns(assigns))

    ~H"""
    <.create_page page={@page} field_ctx={@field_ctx} card={@card} plan={@plan}>
      <:chain_picker>
        <.menu id="stocks-chain" label="Chain">
          <:current>
            <span class={"create-chain create-chain--#{@launch_chain}"} aria-hidden="true"></span>
            <span class="create-menu__value">{LaunchChain.label(@launch_chain)}</span>
          </:current>
          <button
            :for={chain <- LaunchChain.chains()}
            type="button"
            class="create-menu__option"
            aria-pressed={to_string(@launch_chain == chain)}
            phx-click={
              JS.push("choose_chain", value: %{chain: chain})
              |> close_menu("stocks-chain")
              |> JS.transition("memestock__form--to-#{chain}", to: "#memestock-form", time: 700)
            }
          >
            <span class={"create-chain create-chain--#{chain}"} aria-hidden="true"></span>
            <span class="create-menu__name">{LaunchChain.label(chain)}</span>
            <Regent.Icons.icon name="check" class="create-menu__check" />
          </button>
        </.menu>
      </:chain_picker>
      <:after_identity>
        <div class="memestock__paired">
          <span class="create-page__label">Paired stock</span>
          <.stock_select
            id="stocks-terms-stock_address"
            name="stock_draft[stock_address]"
            value={@draft_values["stock_address"]}
            chain={@launch_chain}
            stocks={@stocks}
            sort={@stock_sort}
            sort_event="sort_stocks"
            retry_event="read_stocks"
            form="stocks-terms"
          />
          <p :if={@draft_errors["stock_address"]} class="autolaunch-draft-error" role="alert">
            {@draft_errors["stock_address"]}
          </p>
          <p
            :if={
              is_list(@stocks) and is_nil(@stock) and @draft_values["stock_address"] not in [nil, ""] and
                is_nil(@draft_errors["stock_address"])
            }
            class="autolaunch-draft-error"
            role="alert"
          >
            The saved stock is no longer available to pair on this network. Choose another stock.
          </p>
          <p :if={@suggested_stock} class="create-page__hint" id="memestock-linked-stock">
            Keep your saved stock or replace it with {@suggested_stock.symbol} on {LaunchChain.label(
              elem(@linked_pair, 0)
            )}.
            <button class="standalone-link" type="button" phx-click="use_linked_stock">Replace paired stock</button>
          </p>
          <p class="create-page__hint">
            <.link navigate="/autolaunch/stocks" class="standalone-link">Onchain Stocks</.link>
          </p>
          <p
            :if={@stock && !@market_loading? && is_nil(@opening.rate)}
            class="create-page__hint"
            id="memestock-quote-unavailable"
            role="status"
          >
            Stock quote unavailable.
            <button class="standalone-link" type="button" phx-click="read_stocks">Retry quote</button>
          </p>
          <p :if={@stock && @market.venues != []} id="stocks-terms-buy-at" class="create-page__hint">
            Buy {@stock.symbol} at
            <span :for={{venue, index} <- Enum.with_index(@market.venues)}>
              <span :if={index > 0}>or</span>
              <a href={venue.url} target="_blank" rel="noopener noreferrer">{venue.name}</a>
              ({UsdValue.dollars(venue.liquidity_usd)} liquidity)
            </span>
          </p>
          <p
            :if={!(@stock && @market.venues != [])}
            class="create-page__hint create-page__held"
            aria-hidden="true"
            inert
          >
            Buy the stock at a market
          </p>
        </div>
      </:after_identity>
      <:after_socials>
        <form
          id="stocks-terms"
          hidden
          phx-change="autosave_stocks_terms"
          phx-submit="autosave_stocks_terms"
        >
        </form>
      </:after_socials>
      <:wallet><.live_component :if={@wallet_comp} {@wallet_comp} /></:wallet>
      <:summary_rows>
        <div>
          <dt>Opening price</dt>
          <dd>
            <MarketCard.price_figure
              :if={@stock}
              amount={@opening.price}
              unit={@stock.symbol}
              rate={@opening.rate}
            />
            <span :if={!@stock}>Choose a stock</span>
          </dd>
        </div>
        <div>
          <dt>FDV</dt><dd>
            {MarketCard.money(@opening.fdv, @opening.rate, @stock && @stock.symbol) ||
              "Choose a stock"}
          </dd>
        </div>
        <div>
          <dt>Paired stock</dt>
          <dd>
            <span :if={@stock}>{@stock.symbol}
            <AutolaunchHelpers.stock_identity
              id="memestock-summary-stock"
              chain={@launch_chain}
              address={@stock.address}
            /></span>
            <span :if={!@stock}>Choose one</span>
          </dd>
        </div>
        <div>
          <dt>Creator share</dt><dd>0.5%</dd>
        </div>
      </:summary_rows>
      <:launch_controls>
        <p
          :if={!@robinhood_open? && !(@launch_chain == :base && @launches_paused?)}
          class={@launch_chain != :robinhood && "create-page__held"}
          role={@launch_chain == :robinhood && "status"}
          aria-hidden={@launch_chain != :robinhood && "true"}
          inert={@launch_chain != :robinhood}
        >
          Robinhood launches are not open yet.
          <span :if={@current_human_id}>Your draft is saved and will be ready to launch here when they open.</span>
        </p>
        <p :if={@launch_chain == :base && @launches_paused?} class="create-page__notice" role="status">
          New launches are paused right now.
        </p>
        <Regent.Primitives.button
          :if={!@current_human_id}
          type="button"
          class="create-page__launch-button"
          data-account-target="sign-in"
        >Sign in to save and launch</Regent.Primitives.button>
        <div id="stocks-launch-side" class="create-page__launch-card"></div>
        <%= if @current_human_id && (@launch_chain == :base || @robinhood_open?) && !@launch_ready? && !@reviewing? && !@launched? do %>
          <Regent.Primitives.button type="button" class="create-page__launch-button" disabled>Review launch</Regent.Primitives.button>
          <p class="create-page__need">Still needed: {CreateForm.still_needed(@missing)}</p>
        <% end %>
      </:launch_controls>
      <:after_launch><.live_component :if={@faucet_comp} {@faucet_comp} /></:after_launch>
    </.create_page>
    """
  end

  defp render_assigns(a) do
    draft = a.draft && CreateForm.typed(a.draft, a.draft_values, @token_detail_params)
    stock = stock_for(a.stocks, a.draft_values["stock_address"])
    ready? = draft && LaunchDraft.launch_ready?(draft)
    rh? = Regents.Autolaunch.Robinhood.Lab.configured?()
    ticker = CreateForm.present(a.draft_values["symbol"], "tokens")

    [
      launch_ready?: ready?,
      missing: LaunchDraft.missing(draft || %{}),
      robinhood_open?: rh?,
      stock: stock,
      opening: opening(stock, a.market.prices),
      field_ctx: %{
        form_id: "stocks-token-details",
        prefix: "stock_draft",
        blur: "autosave_stocks_field",
        values: a.draft_values,
        errors: CreateForm.marked(a.draft_errors, a.draft_values),
        attach?: true
      },
      page: page_spec(a),
      card: card_spec(a, stock, ticker),
      plan: plan_spec(a, stock, ticker),
      wallet_comp: wallet_comp(a, ready?, rh?),
      faucet_comp: faucet_comp(a)
    ]
  end

  defp page_spec(a) do
    %{
      kind: :memestock,
      heading: "Create Memestock",
      href: "/autolaunch/create",
      status: a.status,
      section_id: "memestock-form",
      section_class: "create-page__form memestock rg-panel rg-panel--surface",
      data_chain: a.launch_chain,
      section_label: "Your memestock",
      draft: a.draft,
      change_event: "type_stocks_token_details",
      submit_event: "autosave_stocks_token_details",
      upload: a[:uploads][:stocks_image],
      image_notice: a.image_notice,
      symbol_hint: a.ticker_taken? && "Another launch already uses this ticker.",
      fold_prefix: "stocks",
      links_given?: Enum.any?(@link_params, &(a.draft_values[&1] != "")),
      desc_placeholder: "What is this token about?",
      human_id: a.current_human_id,
      session_lease: a.session_lease,
      tx_id: "stocks-transactions",
      notice: a.draft_notice,
      carry_id: "memestock-carry-over",
      carry_key: "autolaunch:create:memestock"
    }
  end

  defp card_spec(a, stock, ticker) do
    %{
      id: "memestock-summary",
      name: a.draft_values["name"],
      symbol: a.draft_values["symbol"],
      image: a.draft_values["image"],
      color: a.image_color,
      pair: if(stock, do: stock.symbol, else: "stock"),
      chain: a.launch_chain,
      sold: "49.75%",
      connections: a.creator_connections,
      terms: LaunchActions.terms(a.launch_chain, ticker)
    }
  end

  defp plan_spec(a, stock, ticker) do
    %{
      id: "memestock-plan",
      kind: :memestock,
      chain: a.launch_chain,
      ticker: ticker,
      currency: stock && stock.symbol,
      minimum: minimum_raise(stock),
      chosen: [
        {"Chain", LaunchChain.label(a.launch_chain)},
        {"Paired stock",
         if(stock,
           do: "#{stock.symbol} · #{AutolaunchHelpers.stock_words(a.launch_chain)}",
           else: "Choose a stock"
         )}
      ]
    }
  end

  defp faucet_comp(a) do
    if a.current_human_id && a.launch_chain == :base && Stocks.Faucet.available?(),
      do: %{
        module: RegentsWeb.Autolaunch.TestFundsComponent,
        id: "autolaunch-test-funds",
        current_human_id: a.current_human_id,
        session_lease: a.session_lease
      }
  end

  defp wallet_comp(a, ready?, rh?) do
    open? = ready? || a.reviewing? || a.launched?

    base = %{
      module: RegentsWeb.Autolaunch.LaunchWalletComponent,
      draft: a.draft,
      listings: a.listings,
      current_human_id: a.current_human_id,
      session_lease: a.session_lease,
      side: "#stocks-launch-side"
    }

    cond do
      a.launch_chain == :robinhood && rh? && open? ->
        Map.merge(base, %{
          kind: :robinhood_stocks,
          id: "autolaunch-robinhood-stocks-launch-#{a.draft.id}"
        })

      a.launch_chain == :base && open? ->
        Map.merge(base, %{
          kind: :base_stocks,
          id: "autolaunch-stocks-launch-wallet-#{a.draft.id}",
          authenticated: true,
          launches_paused?: a.launches_paused?
        })

      true ->
        nil
    end
  end

  defp assign_connections(%{assigns: %{current_human_id: id}} = s),
    do: assign(s, creator_connections: CreateForm.creator_connections(id))

  defp assign_market(s) do
    chain = s.assigns.launch_chain
    stock = stock_for(s.assigns.stocks, s.assigns.draft_values["stock_address"])

    s
    |> assign(market_loading?: true)
    |> start_async(:market, fn -> Stocks.MarketData.overview(chain, stock) end)
  end

  defp assign_stocks(s) do
    stocks =
      case Assets.read(s.assigns.launch_chain) do
        {:ok, list} ->
          list

        {:error, e} ->
          ReadFailure.log("stock list read", e)
          :unread
      end

    assign(s, stocks: stocks)
  end

  defp refresh_market(%{assigns: %{draft_values: %{"stock_address" => same}}} = s, same), do: s

  defp refresh_market(s, _),
    do: s |> assign(:market, %{s.assigns.market | venues: []}) |> assign_market()

  defp autosaved(socket, event, values) do
    before = socket.assigns.draft_values["stock_address"]

    socket =
      case save_section(socket, event, values) do
        {:ok, sock} ->
          sock
          |> refresh_market(before)
          |> maybe_clear_linked_pair(before)
          |> assign(draft_errors: %{}, draft_notice: CreateForm.saved_notice(sock, "Saved"))

        {:error, errors} ->
          assign(socket,
            draft_values: Map.merge(socket.assigns.draft_values, values),
            draft_errors: errors,
            draft_notice: CreateForm.unsaved_notice(socket, errors)
          )
      end

    socket |> CreateForm.assign_ticker_taken() |> keep()
  end

  defp chosen_chain(%{assigns: %{launch_chain: c}} = s, c), do: {:ok, s}

  defp chosen_chain(socket, chain) do
    with {:ok, sock} <- switch_chain(socket, chain) do
      {:ok,
       sock
       |> assign(draft_errors: %{}, draft_notice: nil, market: %{prices: %{}, venues: []})
       |> clear_linked_pair()
       |> assign_market()
       |> keep()}
    end
  end

  defp save_section(socket, event, values) do
    case CreateForm.human_actor(socket) do
      nil ->
        case Regents.Autolaunch.sketch_stocks_launch_draft(
               socket.assigns.sketch,
               Map.fetch!(@actions, event),
               values
             ) do
          {:ok, sk} -> {:ok, assign_sketch(socket, sk)}
          err -> {:error, CreateForm.field_errors(err, @stored_params)}
        end

      actor ->
        case save_draft(socket, actor, &autosave(event, &1, values, actor)) do
          {:ok, saved} -> {:ok, assign_draft(socket, saved)}
          err -> {:error, CreateForm.field_errors(err, @stored_params)}
        end
    end
  end

  defp switch_chain(socket, chain) do
    res =
      case CreateForm.human_actor(socket) do
        nil ->
          with {:ok, sk} <-
                 Regents.Autolaunch.sketch_stocks_launch_draft(
                   socket.assigns.sketch,
                   :choose_chain,
                   %{chain: chain}
                 ),
               do: {:ok, assign_sketch(socket, sk)}

        actor ->
          with {:ok, saved} <-
                 save_draft(
                   socket,
                   actor,
                   &Regents.Autolaunch.choose_stocks_launch_chain(&1, chain, actor: actor)
                 ),
               do: {:ok, assign_draft(socket, saved)}
      end

    with {:error, _} <- res, do: :error
  end

  defp restore(socket, values) do
    values =
      values
      |> Map.filter(fn {_, v} -> is_binary(v) end)
      |> then(
        &if(socket.assigns.linked_pair, do: Map.drop(&1, ~w(chain stock_address)), else: &1)
      )

    {socket, values} = restore_chain(socket, values)

    socket
    |> CreateForm.finish_restore(@autosave_events, @sections, values, &save_section/3, "Saved")
    |> choose_linked_stock()
    |> assign_market()
    |> keep()
  end

  defp restore_chain(socket, values) do
    case Map.fetch(@chains, values["chain"]) do
      {:ok, chain} when chain != socket.assigns.launch_chain ->
        case switch_chain(socket, chain) do
          {:ok, switched} -> {switched, values}
          :error -> {socket, Map.drop(values, @sections["autosave_stocks_terms"])}
        end

      _ ->
        {socket, values}
    end
  end

  defp keep(s) do
    CreateForm.keep_unsaved(s, %LaunchDraft{}, @stored_params, fn vals ->
      if s.assigns.launch_chain != :base or Map.has_key?(vals, "stock_address"),
        do: Map.put(vals, "chain", s.assigns.launch_chain),
        else: vals
    end)
  end

  defp assign_sketch(s, sk),
    do:
      s
      |> assign(
        sketch: sk,
        draft_values: CreateForm.draft_values(sk, @stored_params),
        launch_chain: sk.chain,
        status: :ready
      )
      |> assign_stocks()

  defp autosave("autosave_stocks_token_details", d, v, a),
    do: Regents.Autolaunch.autosave_stocks_token_details(d, v, actor: a)

  defp autosave("autosave_stocks_terms", d, v, a),
    do: Regents.Autolaunch.autosave_stocks_terms(d, v, actor: a)

  defp handle_image_progress(:stocks_image, %{done?: true} = entry, socket) do
    CreateForm.finish_image(entry, socket, &attach_image/4, fn s, stored, _ ->
      s |> assign_draft(stored.draft) |> assign(draft_errors: %{}, image_notice: nil)
    end)
  end

  defp handle_image_progress(:stocks_image, _, s), do: {:noreply, s}

  defp load_draft(socket, %Human{} = actor) do
    case CreateForm.current_or_new_draft(socket, actor, &get_draft/1, &create_draft/1) do
      {:ok, d} -> assign_draft(socket, d)
      {:error, _} -> assign(socket, status: :error)
    end
  end

  defp maybe_clear_linked_pair(s, prev),
    do: if(s.assigns.draft_values["stock_address"] == prev, do: s, else: clear_linked_pair(s))

  defp clear_linked_pair(%{assigns: %{linked_pair: {_, _}}} = s),
    do:
      s
      |> assign(linked_pair: nil, suggested_stock: nil)
      |> push_patch(to: ~p"/autolaunch/create", replace: true)

  defp clear_linked_pair(s), do: s

  defp linked_pair(%{"stock_chain" => name, "stock" => addr}) when is_binary(addr) do
    with {:ok, chain} <- Map.fetch(@chains, name),
         {:ok, _} <- Address.decode(addr),
         do: {chain, addr},
         else: (_ -> nil)
  end

  defp linked_pair(_), do: nil

  defp choose_linked_stock(%{assigns: %{status: :ready, linked_pair: {chain, addr}}} = socket) do
    with {:ok, stocks} <- Assets.read(chain), %{address: _} = stock <- stock_for(stocks, addr) do
      cur = socket.assigns.draft_values["stock_address"]

      cond do
        socket.assigns.launch_chain == chain and Address.equal?(cur, stock.address) ->
          assign(socket, suggested_stock: nil)

        cur in [nil, ""] ->
          select_linked_pair(socket, stock)

        true ->
          assign(socket, suggested_stock: stock)
      end
    else
      _ ->
        assign(socket,
          suggested_stock: nil,
          draft_notice: %{tone: :error, message: "That stock is unavailable to pair right now."}
        )
    end
  end

  defp choose_linked_stock(%{assigns: %{status: :ready, linked_token: token}} = socket)
       when is_binary(token) do
    with stocks when is_list(stocks) <- socket.assigns.stocks,
         {:ok, stock} <- Assets.named(stocks, token),
         false <- Address.equal?(socket.assigns.draft_values["stock_address"], stock.address),
         {:ok, sock} <-
           save_section(socket, "autosave_stocks_terms", %{"stock_address" => stock.address}) do
      keep(sock)
    else
      _ -> socket
    end
  end

  defp choose_linked_stock(s), do: s

  defp select_linked_pair(socket, stock) do
    {chain, _} = socket.assigns.linked_pair
    values = %{chain: chain, stock_address: stock.address}

    result =
      case CreateForm.human_actor(socket) do
        nil ->
          with {:ok, u} <-
                 Regents.Autolaunch.sketch_stocks_launch_draft(
                   socket.assigns.sketch,
                   :autosave_terms,
                   values
                 ),
               do: {:ok, assign_sketch(socket, u)}

        actor ->
          with {:ok, saved} <- save_linked_draft(socket, actor, values),
               do: {:ok, assign_draft(socket, saved)}
      end

    case result do
      {:ok, sel} ->
        assign(sel, suggested_stock: nil, market: %{prices: %{}, venues: []})

      {:error, {:selection_changed, d}} ->
        socket |> assign_draft(d) |> assign(suggested_stock: stock)

      {:error, _} ->
        assign(socket,
          draft_notice: %{tone: :error, message: "That stock could not be selected. Try again."}
        )
    end
  end

  defp save_linked_draft(socket, actor, values) do
    cur = socket.assigns.draft

    Session.transact(socket, fn ->
      case Regents.Autolaunch.get_my_stocks_launch_draft_for_update(cur.id, actor: actor) do
        {:ok, %LaunchDraft{chain: c, stock_address: a} = saved}
        when c == cur.chain and a == cur.stock_address ->
          Regents.Autolaunch.autosave_stocks_terms(saved, values, actor: actor)

        {:ok, %LaunchDraft{} = saved} ->
          {:error, {:selection_changed, saved}}

        {:ok, nil} ->
          {:error, :draft_changed}

        error ->
          error
      end
    end)
  end

  defp assign_draft(s, d) do
    prev = s.assigns[:draft] && s.assigns.draft.image

    s
    |> CreateForm.update_image_color(prev, d.image)
    |> assign(
      draft: d,
      draft_values: CreateForm.draft_values(d, @stored_params),
      launch_chain: d.chain,
      status: :ready
    )
    |> assign_stocks()
  end

  defp get_draft(a), do: Regents.Autolaunch.get_my_stocks_launch_draft(actor: a)
  defp create_draft(a), do: Regents.Autolaunch.create_stocks_launch_draft(%{}, actor: a)

  defp save_draft(s, a, write),
    do: CreateForm.save_draft(s, a, &get_draft/1, &create_draft/1, write)

  defp attach_image(s, actor, bytes, entry),
    do: CreateForm.attach_image(&save_draft/3, LaunchDraftImageStorage, s, actor, bytes, entry)

  defp stock_for(:unread, _), do: nil
  defp stock_for(_, addr) when addr in [nil, ""], do: nil

  defp stock_for(stocks, addr) do
    case Assets.named(stocks, addr) do
      {:ok, s} -> s
      _ -> nil
    end
  end

  defp opening(nil, _), do: %{price: nil, fdv: nil, rate: nil}

  defp opening(s, ps),
    do: Map.put(LaunchActions.opening(s.decimals), :rate, ps[Assets.ticker(s.symbol)])

  defp minimum_raise(nil), do: "Choose a stock"

  defp minimum_raise(s),
    do: "#{RegentFormat.token_amount(LaunchActions.minimum_raise(), s.decimals)} #{s.symbol}"
end
