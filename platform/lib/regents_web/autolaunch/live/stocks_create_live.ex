defmodule RegentsWeb.Autolaunch.StocksCreateLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.CreateForm
  import RegentsWeb.Autolaunch.Components.CreateNext

  import RegentsWeb.Autolaunch.Components.DraftCarryOver,
    only: [draft_carry_over: 1, keep_draft: 2]

  import RegentsWeb.Autolaunch.Components.ImagePicker
  import RegentsWeb.Autolaunch.Components.LaunchKindChoice
  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_select: 1]

  import RegentsWeb.Autolaunch.CreateDraft,
    only: [draft_error_state: 1, draft_field: 1, socials_fold: 1, token_folds: 1]

  alias RegentChain.Address
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.Human

  alias Regents.Autolaunch.{
    AgentDrafts,
    ChainHead,
    ImageColor,
    LaunchChain,
    Listings,
    ReadFailure,
    Stocks
  }

  alias Regents.Autolaunch.Stocks.{Assets, LaunchActions, LaunchDraft, LaunchDraftImageStorage}
  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.Components.{MarketCard, StockIdentity, StockSelect}
  alias RegentsWeb.Autolaunch.{CreateDraft, DraftMarks, UsdValue}
  alias RegentsWeb.Live.Session

  @link_params CreateDraft.link_params()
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

  def mount(params, _session, socket) do
    socket =
      socket
      |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/create"))
      |> assign(
        launch_chain: :base,
        linked_token: params["token"],
        linked_pair: linked_pair(params),
        suggested_stock: nil,
        draft: nil,
        draft_values: Map.new(@stored_params, &{&1, ""}),
        draft_errors: %{},
        draft_notice: nil,
        image_notice: nil,
        image_color: nil,
        current_human_id: nil,
        creator_connections: %{},
        market: %{prices: %{}, venues: []},
        market_loading?: false,
        stock_sort: "alphabetical",
        reviewing?: false,
        launched?: false,
        listings: 0,
        ticker_taken?: false,
        launches_paused?: false,
        status: :loading
      )
      |> assign_stocks()
      |> watch_launches_paused()

    mount_for_actor(socket, CreateDraft.human_actor(socket))
  end

  defp mount_for_actor(socket, nil) do
    socket = assign_sketch(socket, %LaunchDraft{})

    {:ok,
     if(connected?(socket), do: socket |> choose_linked_stock() |> assign_market(), else: socket)}
  end

  defp mount_for_actor(socket, actor) do
    socket =
      socket
      |> allow_upload(:stocks_image,
        accept: ~w(.png .jpg .jpeg .webp),
        max_entries: 1,
        max_file_size: 2_097_152,
        auto_upload: true,
        progress: &handle_image_progress/3
      )
      |> assign(current_human_id: actor.human_account_id)

    if connected?(socket) do
      Listings.subscribe()
      AgentDrafts.subscribe("memestock", actor.human_account_id)
      Accounts.subscribe_linked_identities(actor.human_account_id)

      {:ok,
       socket
       |> load_draft(actor)
       |> assign_connections()
       |> choose_linked_stock()
       |> assign_market()
       |> CreateDraft.assign_ticker_taken()}
    else
      {:ok, socket}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  def handle_event(event, params, socket) when event in @autosave_events do
    values = Map.take(params["stock_draft"] || %{}, Map.fetch!(@sections, event))
    {:noreply, autosaved(socket, event, values)}
  end

  def handle_event("type_stocks_token_details", params, socket) do
    values = Map.take(params["stock_draft"] || %{}, @token_detail_params)
    {:noreply, assign(socket, draft_values: Map.merge(socket.assigns.draft_values, values))}
  end

  def handle_event("autosave_stocks_field", %{"field" => field, "value" => value}, socket)
      when field in @token_detail_params and is_binary(value) do
    if value == saved_value(socket, field) and not is_map_key(socket.assigns.draft_errors, field),
      do: {:noreply, socket},
      else: {:noreply, autosaved(socket, "autosave_stocks_token_details", %{field => value})}
  end

  def handle_event("use_linked_stock", _, %{assigns: %{suggested_stock: stock}} = socket)
      when not is_nil(stock),
      do: {:noreply, socket |> select_linked_pair(stock) |> assign_market()}

  def handle_event("read_stocks", _, socket),
    do: {:noreply, socket |> assign_stocks() |> assign_market()}

  def handle_event("sort_stocks", %{"by" => by}, socket),
    do:
      {:noreply, if(by in StockSelect.sorts(), do: assign(socket, :stock_sort, by), else: socket)}

  def handle_event("choose_chain", %{"chain" => chain}, socket) when is_map_key(@chains, chain) do
    case chosen_chain(socket, Map.fetch!(@chains, chain)) do
      {:ok, socket} ->
        {:noreply, socket}

      :error ->
        {:noreply,
         assign(socket,
           draft_notice: %{tone: :error, message: "The chain could not be changed. Try again."}
         )}
    end
  end

  def handle_event("restore_draft", %{"values" => values}, socket) when is_map(values) do
    if socket.assigns.status == :error,
      do: {:reply, %{taken: false}, socket},
      else: {:reply, %{taken: true}, restore(socket, values)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_info({:launch_review, :open}, socket),
    do: {:noreply, assign(socket, reviewing?: true, draft_notice: nil)}

  def handle_info({:launch_review, news}, socket) when news in [:closed, :launched] do
    socket = assign(socket, reviewing?: false, launched?: news == :launched)

    case CreateDraft.human_actor(socket) do
      nil -> {:noreply, socket}
      actor -> {:noreply, socket |> load_draft(actor) |> CreateDraft.assign_ticker_taken()}
    end
  end

  def handle_info({:autolaunch_listings_changed, _}, socket),
    do: {:noreply, update(socket, :listings, &(&1 + 1))}

  def handle_info({:creator_connections, :changed}, socket),
    do: {:noreply, assign_connections(socket)}

  def handle_info({:linked_identities_changed, _, _}, socket),
    do: {:noreply, CreateDraft.refresh_linked_identities(socket, &assign_connections/1)}

  def handle_info({:shared_reading, {:chain_head, "stocks"}}, socket),
    do: {:noreply, read_launches_paused(socket)}

  def handle_info({:agent_draft_saved, "memestock"}, %{assigns: %{reviewing?: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:agent_draft_saved, "memestock"}, socket) do
    unsaved = Map.take(socket.assigns.draft_values, Map.keys(socket.assigns.draft_errors))

    case saved_draft(CreateDraft.human_actor(socket)) do
      {:ok, draft} ->
        socket = assign_draft(socket, draft)

        {:noreply,
         socket
         |> assign(draft_values: Map.merge(socket.assigns.draft_values, unsaved))
         |> CreateDraft.assign_ticker_taken()}

      {:error, _} ->
        {:noreply, socket}
    end
  end

  def handle_async(:market, {:ok, market}, socket),
    do: {:noreply, assign(socket, market: market, market_loading?: false)}

  def handle_async(:market, _, socket),
    do: {:noreply, assign(socket, market: %{prices: %{}, venues: []}, market_loading?: false)}

  def handle_async(:launches_paused, {:ok, {:ok, paused}}, socket),
    do: {:noreply, assign(socket, launches_paused?: paused)}

  def handle_async(:launches_paused, _, socket), do: {:noreply, socket}

  def render(assigns) do
    draft =
      assigns.draft && DraftMarks.typed(assigns.draft, assigns.draft_values, @token_detail_params)

    stock = stock_for(assigns.stocks, assigns.draft_values["stock_address"])

    assigns =
      assign(assigns,
        stocks_image_upload: assigns[:uploads][:stocks_image],
        launch_ready?: draft && LaunchDraft.launch_ready?(draft),
        missing: LaunchDraft.missing(draft || %{}),
        detail_errors: DraftMarks.marked(assigns.draft_errors, assigns.draft_values),
        links_given?: Enum.any?(@link_params, &(assigns.draft_values[&1] != "")),
        robinhood_open?: Regents.Autolaunch.Robinhood.Lab.configured?(),
        stock: stock,
        opening: opening(stock, assigns.market.prices),
        fixed_terms:
          LaunchActions.terms(
            assigns.launch_chain,
            CreateDraft.present(assigns.draft_values["symbol"], "tokens")
          )
      )

    ~H"""
    <div class="create-page">
      <header class="create-page__header">
        <h1>Create Memestock</h1>
        <.launch_kind_choice current={:memestock} />
      </header>
      <.draft_error_state :if={@status == :error} href="/autolaunch/create" />
      <div :if={@status != :error} class="create-page__layout">
        <div class="create-page__main">
          <section
            id="memestock-form"
            class="create-page__form memestock rg-panel rg-panel--surface"
            data-chain={@launch_chain}
            aria-label="Your memestock"
          >
            <RegentsWeb.Autolaunch.Components.AgentSetFields.agent_set_fields
              :if={@draft}
              draft={@draft}
            />
            <form
              id="stocks-token-details"
              class="create-page__fields"
              phx-change="type_stocks_token_details"
              phx-submit="autosave_stocks_token_details"
            >
              <div class="create-page__identity">
                <.image_upload
                  upload={@stocks_image_upload}
                  image={@draft_values["image"]}
                  notice={@image_notice}
                />
                <div class="create-page__stack">
                  <.draft_field
                    form_id="stocks-token-details"
                    prefix="stock_draft"
                    blur_event="autosave_stocks_field"
                    param="name"
                    label="Name"
                    value={@draft_values["name"]}
                    error={@detail_errors["name"]}
                    attach_form
                  />
                  <.draft_field
                    form_id="stocks-token-details"
                    prefix="stock_draft"
                    blur_event="autosave_stocks_field"
                    param="symbol"
                    label="Ticker"
                    hint={@ticker_taken? && "Another launch already uses this ticker."}
                    value={@draft_values["symbol"]}
                    error={@detail_errors["symbol"]}
                    attach_form
                  />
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
                        |> JS.transition("memestock__form--to-#{chain}",
                          to: "#memestock-form",
                          time: 700
                        )
                      }
                    >
                      <span class={"create-chain create-chain--#{chain}"} aria-hidden="true"></span>
                      <span class="create-menu__name">{LaunchChain.label(chain)}</span>
                      <Regent.Icons.icon name="check" class="create-menu__check" />
                    </button>
                  </.menu>
                </div>
              </div>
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
                    is_list(@stocks) and is_nil(@stock) and
                      @draft_values["stock_address"] not in [nil, ""] and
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
                <p
                  :if={@stock && @market.venues != []}
                  id="stocks-terms-buy-at"
                  class="create-page__hint"
                >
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
              <.token_folds
                fold_prefix="stocks"
                form_id="stocks-token-details"
                prefix="stock_draft"
                blur_event="autosave_stocks_field"
                values={@draft_values}
                errors={@detail_errors}
                links_given?={@links_given?}
                description_placeholder="What is this token about?"
                attach_form
              />
            </form>
            <.socials_fold
              id="stocks-socials"
              current_human_id={@current_human_id}
              session_lease={@session_lease}
            />
            <form
              id="stocks-terms"
              hidden
              phx-change="autosave_stocks_terms"
              phx-submit="autosave_stocks_terms"
            >
            </form>
          </section>
          <.live_component
            :if={
              @launch_chain == :robinhood && @robinhood_open? &&
                (@launch_ready? || @reviewing? || @launched?)
            }
            module={RegentsWeb.Autolaunch.LaunchWalletComponent}
            kind={:robinhood_stocks}
            id={"autolaunch-robinhood-stocks-launch-#{@draft.id}"}
            draft={@draft}
            listings={@listings}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
            side="#stocks-launch-side"
          />
          <.live_component
            :if={@launch_chain == :base && (@launch_ready? || @reviewing? || @launched?)}
            module={RegentsWeb.Autolaunch.LaunchWalletComponent}
            kind={:base_stocks}
            id={"autolaunch-stocks-launch-wallet-#{@draft.id}"}
            draft={@draft}
            authenticated
            launches_paused?={@launches_paused?}
            listings={@listings}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
            side="#stocks-launch-side"
          />
        </div>
        <aside id="create-preview" class="create-page__side" aria-label="Your launch">
          <.summary_card
            id="memestock-summary"
            name={@draft_values["name"]}
            symbol={@draft_values["symbol"]}
            image={@draft_values["image"]}
            color={@image_color}
            pair={if @stock, do: @stock.symbol, else: "stock"}
            chain={@launch_chain}
            sold="49.75%"
            connections={@creator_connections}
            terms={@fixed_terms}
          >
            <:row label="Opening price">
              <MarketCard.price_figure
                :if={@stock}
                amount={@opening.price}
                unit={@stock.symbol}
                rate={@opening.rate}
              />
              <span :if={!@stock}>Choose a stock</span>
            </:row>
            <:row label="FDV">
              {MarketCard.money(@opening.fdv, @opening.rate, @stock && @stock.symbol) ||
                "Choose a stock"}
            </:row>
            <:row label="Paired stock">
              <span :if={@stock}>
                {@stock.symbol}
                <StockIdentity.stock_identity
                  id="memestock-summary-stock"
                  chain={@launch_chain}
                  address={@stock.address}
                />
              </span>
              <span :if={!@stock}>Choose one</span>
            </:row>
            <:row label="Creator share">0.5%</:row>
          </.summary_card>
          <div id="stocks-transactions" class="create-page__launch">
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
            <p
              :if={@launch_chain == :base && @launches_paused?}
              class="create-page__notice"
              role="status"
            >
              New launches are paused right now.
            </p>
            <Regent.Primitives.button
              :if={!@current_human_id}
              type="button"
              class="create-page__launch-button"
              data-account-target="sign-in"
            >
              Sign in to save and launch
            </Regent.Primitives.button>
            <div id="stocks-launch-side" class="create-page__launch-card"></div>
            <%= if @current_human_id && (@launch_chain == :base || @robinhood_open?) && !@launch_ready? && !@reviewing? && !@launched? do %>
              <Regent.Primitives.button type="button" class="create-page__launch-button" disabled>Review launch</Regent.Primitives.button>
              <p class="create-page__need">Still needed: {DraftMarks.still_needed(@missing)}</p>
            <% end %>
            <p
              :if={@draft_notice}
              class={"create-page__notice create-page__notice--#{@draft_notice.tone}"}
              role={if @draft_notice.tone == :error, do: "alert", else: "status"}
            >
              {@draft_notice.message}
            </p>
          </div>
          <.live_component
            :if={@current_human_id && @launch_chain == :base && Stocks.Faucet.available?()}
            module={RegentsWeb.Autolaunch.TestFundsComponent}
            id="autolaunch-test-funds"
            current_human_id={@current_human_id}
            session_lease={@session_lease}
          />
        </aside>
      </div>
      <section :if={@status != :error} class="create-page__info" aria-labelledby="create-info-title">
        <h2 id="create-info-title" class="create-page__info-title">Details</h2>
        <.launch_plan
          id="memestock-plan"
          kind={:memestock}
          chain={@launch_chain}
          ticker={CreateDraft.present(@draft_values["symbol"], "tokens")}
          currency={@stock && @stock.symbol}
          minimum={minimum_raise(@stock)}
          chosen={[
            {"Chain", LaunchChain.label(@launch_chain)},
            {"Paired stock",
             if(@stock,
               do: "#{@stock.symbol} · #{StockIdentity.words(@launch_chain)}",
               else: "Choose a stock"
             )}
          ]}
        />
      </section>
      <.draft_carry_over
        id="memestock-carry-over"
        key="autolaunch:create:memestock"
        signed_in={@current_human_id != nil}
      />
    </div>
    """
  end

  defp assign_connections(%{assigns: %{current_human_id: id}} = socket),
    do: assign(socket, creator_connections: CreateDraft.creator_connections(id))

  defp watch_launches_paused(socket) do
    if connected?(socket) do
      SharedReading.subscribe(ChainHead.key("stocks"))
      read_launches_paused(socket)
    else
      socket
    end
  end

  defp read_launches_paused(socket),
    do: start_async(socket, :launches_paused, &LaunchActions.launches_paused/0)

  defp assign_market(socket) do
    chain = socket.assigns.launch_chain
    stock = stock_for(socket.assigns.stocks, socket.assigns.draft_values["stock_address"])

    socket
    |> assign(market_loading?: true)
    |> start_async(:market, fn -> Stocks.MarketData.overview(chain, stock) end)
  end

  defp assign_stocks(socket) do
    stocks =
      case Assets.read(socket.assigns.launch_chain) do
        {:ok, list} ->
          list

        {:error, error} ->
          ReadFailure.log("stock list read", error)
          :unread
      end

    assign(socket, stocks: stocks)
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
          |> assign(draft_errors: %{}, draft_notice: CreateDraft.saved_notice(sock, "Saved"))

        {:error, errors} ->
          assign(socket,
            draft_values: Map.merge(socket.assigns.draft_values, values),
            draft_errors: errors,
            draft_notice: CreateDraft.unsaved_notice(socket, errors)
          )
      end

    socket |> CreateDraft.assign_ticker_taken() |> keep()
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
    case CreateDraft.human_actor(socket) do
      nil ->
        case Regents.Autolaunch.sketch_stocks_launch_draft(
               socket.assigns.sketch,
               Map.fetch!(@actions, event),
               values
             ) do
          {:ok, sketch} -> {:ok, assign_sketch(socket, sketch)}
          error -> {:error, CreateDraft.field_errors(error, @stored_params)}
        end

      actor ->
        case save_draft(socket, actor, &autosave(event, &1, values, actor)) do
          {:ok, saved} -> {:ok, assign_draft(socket, saved)}
          error -> {:error, CreateDraft.field_errors(error, @stored_params)}
        end
    end
  end

  defp switch_chain(socket, chain) do
    result =
      case CreateDraft.human_actor(socket) do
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

    with {:error, _} <- result, do: :error
  end

  defp restore(socket, values) do
    values = Map.filter(values, fn {_, v} -> is_binary(v) end)

    values =
      if socket.assigns.linked_pair, do: Map.drop(values, ~w(chain stock_address)), else: values

    {socket, values} = restore_chain(socket, values)

    {socket, unsaved, errors} =
      CreateDraft.restore_sections(socket, @autosave_events, @sections, values, &save_section/3)

    socket
    |> assign(
      draft_values: Map.merge(socket.assigns.draft_values, unsaved),
      draft_errors: errors,
      draft_notice:
        if(unsaved == %{},
          do: CreateDraft.saved_notice(socket, "Saved"),
          else: CreateDraft.unsaved_notice(socket, errors)
        )
    )
    |> choose_linked_stock()
    |> assign_market()
    |> CreateDraft.assign_ticker_taken()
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

  defp keep(%{assigns: %{current_human_id: nil}} = socket) do
    fresh = CreateDraft.draft_values(%LaunchDraft{}, @stored_params)
    values = Map.reject(socket.assigns.draft_values, fn {k, v} -> fresh[k] == v end)

    values =
      if socket.assigns.launch_chain != :base or Map.has_key?(values, "stock_address"),
        do: Map.put(values, "chain", socket.assigns.launch_chain),
        else: values

    keep_draft(socket, values)
  end

  defp keep(socket), do: socket

  defp assign_sketch(socket, sketch) do
    socket
    |> assign(
      sketch: sketch,
      draft_values: CreateDraft.draft_values(sketch, @stored_params),
      launch_chain: sketch.chain,
      status: :ready
    )
    |> assign_stocks()
  end

  defp autosave("autosave_stocks_token_details", d, v, a),
    do: Regents.Autolaunch.autosave_stocks_token_details(d, v, actor: a)

  defp autosave("autosave_stocks_terms", d, v, a),
    do: Regents.Autolaunch.autosave_stocks_terms(d, v, actor: a)

  defp handle_image_progress(:stocks_image, %{done?: true} = entry, socket) do
    CreateDraft.finish_image(entry, socket, &attach_image/4, fn s, stored, _actor ->
      s |> assign_draft(stored.draft) |> assign(draft_errors: %{}, image_notice: nil)
    end)
  end

  defp handle_image_progress(:stocks_image, _, socket), do: {:noreply, socket}

  defp load_draft(socket, %Human{} = actor) do
    case current_or_new_draft(socket, actor) do
      {:ok, draft} -> assign_draft(socket, draft)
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
      current = socket.assigns.draft_values["stock_address"]

      cond do
        socket.assigns.launch_chain == chain and Address.equal?(current, stock.address) ->
          assign(socket, suggested_stock: nil)

        current in [nil, ""] ->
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

  defp choose_linked_stock(socket), do: socket

  defp select_linked_pair(socket, stock) do
    {chain, _} = socket.assigns.linked_pair
    values = %{chain: chain, stock_address: stock.address}

    result =
      case CreateDraft.human_actor(socket) do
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
      {:ok, selected} ->
        assign(selected, suggested_stock: nil, market: %{prices: %{}, venues: []})

      {:error, {:selection_changed, draft}} ->
        socket |> assign_draft(draft) |> assign(suggested_stock: stock)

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

  defp assign_draft(socket, draft) do
    socket
    |> assign_image_color(draft.image)
    |> assign(
      draft: draft,
      draft_values: CreateDraft.draft_values(draft, @stored_params),
      launch_chain: draft.chain,
      status: :ready
    )
    |> assign_stocks()
  end

  defp assign_image_color(%{assigns: %{draft: %{image: img}}} = s, img), do: s
  defp assign_image_color(s, img), do: assign(s, image_color: ImageColor.for_url(img))

  defp save_draft(socket, actor, write),
    do:
      Session.transact(socket, fn -> with {:ok, d} <- found_or_new_draft(actor), do: write.(d) end)

  defp attach_image(socket, actor, bytes, entry),
    do:
      save_draft(
        socket,
        actor,
        &LaunchDraftImageStorage.store_and_attach(
          &1,
          bytes,
          entry.client_type,
          entry.client_name,
          actor
        )
      )

  defp current_or_new_draft(socket, actor) do
    case Regents.Autolaunch.get_my_stocks_launch_draft(actor: actor) do
      {:ok, nil} -> Session.transact(socket, fn -> found_or_new_draft(actor) end)
      read -> read
    end
  end

  defp found_or_new_draft(actor) do
    case Regents.Autolaunch.get_my_stocks_launch_draft(actor: actor) do
      {:ok, nil} -> Regents.Autolaunch.create_stocks_launch_draft(%{}, actor: actor)
      read -> read
    end
  end

  defp saved_draft(actor) do
    case Regents.Autolaunch.get_my_stocks_launch_draft(actor: actor) do
      {:ok, nil} -> {:error, :draft_missing}
      read -> read
    end
  end

  defp saved_value(socket, field),
    do:
      Map.get(socket.assigns.draft || socket.assigns.sketch, String.to_existing_atom(field)) || ""

  defp stock_for(:unread, _), do: nil
  defp stock_for(_, addr) when addr in [nil, ""], do: nil

  defp stock_for(stocks, addr) do
    case Assets.named(stocks, addr) do
      {:ok, stock} -> stock
      :error -> nil
    end
  end

  defp opening(nil, _), do: %{price: nil, fdv: nil, rate: nil}

  defp opening(stock, prices),
    do: Map.put(LaunchActions.opening(stock.decimals), :rate, prices[Assets.ticker(stock.symbol)])

  defp minimum_raise(nil), do: "Choose a stock"

  defp minimum_raise(stock),
    do:
      "#{RegentFormat.token_amount(LaunchActions.minimum_raise(), stock.decimals)} #{stock.symbol}"
end
