defmodule RegentsWeb.Autolaunch.EarnLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [
      compact_amount: 1,
      current_human_id: 1,
      grouped_decimal_str: 1,
      grouped_int: 1,
      pluralize: 3,
      valid_datetime: 1,
      valid_timestamp?: 1
    ]

  alias Phoenix.LiveView.AsyncResult
  alias Regent.Primitives, as: P
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Answer, Catalog, SharedTerms}
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, EarnComponent}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.NotFoundError

  @chains [{"all", "All chains"}, {"base", "Base"}, {"robinhood", "Robinhood Chain"}]
  @status_words %{open: "Open", frozen: "Frozen", paused: "Paused", inactive: "Closed"}
  @page_size 25
  @max_inline_assets 8

  def mount(params, _, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    cond do
      BreakUiFixtures.active?(break_mode) ->
        {:ok,
         socket
         |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/earn"))
         |> assign(
           chain_filter: "all",
           asset_filter: "all",
           kind: :deposit,
           visible_limit: @page_size,
           break_ui_mode: break_mode
         )
         |> assign(BreakUiFixtures.earn(break_mode))}

      Catalog.enabled?() ->
        products = Catalog.available_products()
        ids = Enum.map(products, & &1.id)
        if connected?(socket), do: Enum.each(ids, &SharedTerms.subscribe/1)

        {:ok,
         socket
         |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/earn"))
         |> assign(
           products: products,
           assets: products |> Enum.map(& &1.asset) |> Enum.uniq(),
           terms: Map.new(ids, &{&1, AsyncResult.loading()}),
           reads: Map.new(ids, &{&1, 0}),
           chain_filter: "all",
           asset_filter: "all",
           kind: :deposit,
           done: nil,
           visible_limit: @page_size,
           break_ui_mode: :demo
         )
         |> read(ids)}

      true ->
        raise NotFoundError
    end
  end

  def handle_params(params, _, socket) do
    socket = maybe_apply_earn_break_mode(socket, params)

    {:noreply,
     assign(socket,
       kind: if(params["tab"] == "withdraw", do: :withdraw, else: :deposit),
       chain_filter: resolve_earn_chain_filter(params["chain"]),
       asset_filter: resolve_earn_asset_filter(params, socket.assigns),
       visible_limit: @page_size
     )}
  end

  defp maybe_apply_earn_break_mode(socket, params) do
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) and break_mode != socket.assigns[:break_ui_mode] do
      socket
      |> assign(break_ui_mode: break_mode)
      |> assign(BreakUiFixtures.earn(break_mode))
    else
      socket
    end
  end

  defp resolve_earn_chain_filter(chain) do
    if List.keymember?(@chains, chain, 0), do: chain, else: "all"
  end

  defp resolve_earn_asset_filter(params, assigns) do
    product_asset =
      case Enum.find(assigns.products, &(&1.id == params["product"])) do
        %{asset: asset} -> asset
        nil -> nil
      end

    cond do
      params["asset"] in assigns.assets -> params["asset"]
      product_asset in assigns.assets -> product_asset
      true -> "all"
    end
  end

  def handle_event("refresh", _, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]) do
      {:noreply, socket}
    else
      idle = for %{id: id} <- socket.assigns.products, !socket.assigns.terms[id].loading, do: id
      {:noreply, read(socket, idle)}
    end
  end

  def handle_event("sort_apy", _, socket) do
    terms = socket.assigns.terms

    {:noreply,
     assign(
       socket,
       :products,
       Enum.sort_by(socket.assigns.products, &rank_product(terms[&1.id].result))
     )}
  end

  def handle_event("dismiss_done", _, s), do: {:noreply, assign(s, done: nil)}

  def handle_event("show_more_markets", _, s) do
    limit = Map.get(s.assigns, :visible_limit, @page_size)
    {:noreply, assign(s, :visible_limit, limit + @page_size)}
  end

  def handle_info({:earn_changed, id, hash}, socket) do
    :ok = SharedTerms.heard(id, hash)
    {:noreply, socket |> read([id]) |> RegentsWeb.TabBadge.notify(reason: "earn_changed")}
  end

  def handle_info({:earn_done, done}, s),
    do: {:noreply, s |> assign(done: done) |> RegentsWeb.TabBadge.notify(reason: "earn_done")}

  def handle_async({:terms, id}, {:ok, {:ok, %{terms: t}}}, s),
    do: {:noreply, put_terms(s, id, AsyncResult.ok(t))}

  def handle_async({:terms, id}, {:ok, {:error, e}}, s),
    do: {:noreply, failed(s, id, Earn.reason(e))}

  def handle_async({:terms, id}, {:exit, r}, s), do: {:noreply, failed(s, id, r)}

  defp read(socket, ids) do
    Enum.reduce(ids, socket, fn id, s ->
      s
      |> update(:terms, &Map.put(&1, id, AsyncResult.loading()))
      |> update(:reads, &Map.update!(&1, id, fn n -> n + 1 end))
      |> cancel_async({:terms, id})
      |> start_async({:terms, id}, fn -> Earn.read_earn_terms(id) end)
    end)
  end

  defp failed(s, id, r), do: put_terms(s, id, AsyncResult.failed(s.assigns.terms[id], r))
  defp put_terms(s, id, r), do: update(s, :terms, &Map.put(&1, id, r))
  defp earn_path(:deposit, "all", "all"), do: ~p"/autolaunch/earn"

  defp earn_path(kind, chain, asset) do
    filters =
      Enum.reject(
        [tab: to_string(kind), chain: chain, asset: asset],
        &(elem(&1, 1) in ["deposit", "all"])
      )

    ~p"/autolaunch/earn?#{filters}"
  end

  def render(assigns) do
    visible =
      Enum.filter(
        assigns.products,
        &(matches_chain?(&1, assigns.chain_filter) and matches_asset?(&1, assigns.asset_filter))
      )

    limit = Map.get(assigns, :visible_limit, @page_size)
    shown = Enum.take(visible, limit)
    total_visible = length(visible)
    {inline_assets, overflow_assets} = split_asset_pills(assigns.assets, assigns.asset_filter)

    assigns =
      assign(assigns,
        connected: connected?(assigns.socket),
        chains: @chains,
        human_id: current_human_id(assigns.access_context),
        inline_assets: inline_assets,
        overflow_assets: overflow_assets,
        visible_products: shown,
        total_visible_products: total_visible,
        has_more_products?: total_visible > length(shown)
      )

    ~H"""
    <article class="earn">
      <SwapForm.toast :if={@done} id="earn-done" done={@done} portfolio />
      <header class="earn__header">
        <h1>Earn</h1>
        <P.last_read
          id="earn-read"
          at={read_at(@terms)}
          phx-click="refresh"
          label="Read all markets again"
        />
      </header>
      <div class="earn__filters" role="region" aria-label="Filter and sort yield markets">
        <div class="earn__filter-group" role="group" aria-label="Network">
          <.link
            :for={{val, label} <- @chains}
            {RegentsWeb.patch_link(@connected, earn_path(@kind, val, @asset_filter))}
            class="earn__pill"
            aria-current={@chain_filter == val && "true"}
          >
            {label}
          </.link>
        </div>
        <div class="earn__filter-group" role="group" aria-label="Asset">
          <.link
            :for={asset <- ["all" | @inline_assets]}
            {RegentsWeb.patch_link(@connected, earn_path(@kind, @chain_filter, asset))}
            class="earn__pill"
            title={if asset == "all", do: "All assets", else: asset}
            aria-current={@asset_filter == asset && "true"}
          >
            {if asset == "all", do: "All assets", else: asset}
          </.link>
          <details
            :if={@overflow_assets != []}
            id="earn-all-assets"
            class="earn__more-assets"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary class="earn__pill">
              All assets ({grouped_int(length(@assets))})
            </summary>
            <div class="earn__more-assets-list">
              <.link
                :for={asset <- @overflow_assets}
                {RegentsWeb.patch_link(@connected, earn_path(@kind, @chain_filter, asset))}
                class="earn__pill"
                title={asset}
                aria-current={@asset_filter == asset && "true"}
              >
                {asset}
              </.link>
            </div>
          </details>
        </div>
        <button type="button" id="earn-sort" class="earn__pill" phx-click="sort_apy">Sort by rate</button>
      </div>
      <p :if={@visible_products == []} class="earn__note">
        No markets match that chain and asset combination.
      </p>
      <section
        :for={p <- @visible_products}
        :key={p.id}
        id={"earn-#{p.id}"}
        class="earn__product"
        aria-labelledby={"earn-#{p.id}-title"}
      >
        <div class="earn__card">
          <div class="earn__card-head">
            <h2 id={"earn-#{p.id}-title"} title={p.asset}>{p.asset}</h2>
            <span class="earn__market" title={p.market}>{p.market}</span>
            <% term = Map.get(@terms, p.id, AsyncResult.loading()) %>
            <span class="earn__badges">
              <span class="earn__chain">{Catalog.chain_name(p)}</span>
              <span
                :if={term.ok?}
                class="earn__status"
                data-status={term.result.status}
              >
                {status_word(term.result.status)}
              </span>
            </span>
          </div>
          <.terms id={"earn-#{p.id}-terms"} product={p} read={term} />
        </div>
        <div class="earn__act">
          <nav class="earn__tabs" aria-label="Deposit or withdraw">
            <.link
              :for={{k, label} <- [{:deposit, "Deposit"}, {:withdraw, "Withdraw"}]}
              {RegentsWeb.patch_link(@connected, earn_path(k, @chain_filter, @asset_filter))}
              aria-current={@kind == k && "page"}
            >
              {label}
            </.link>
          </nav>
          <section class="earn__risks" aria-labelledby={"earn-#{p.id}-risks"}>
            <h3 id={"earn-#{p.id}-risks"}>Risks</h3>
            <ul>
              <li :for={risk <- Catalog.risks(p)}>{risk}</li>
            </ul>
          </section>
          <.live_component
            module={EarnComponent}
            id={"earn-#{p.id}-panel"}
            product={p}
            decimals={p.decimals}
            kind={@kind}
            reads={@reads[p.id]}
            session_lease={@session_lease}
            current_human_id={@human_id}
          />
        </div>
        <.market_details
          id={"earn-#{p.id}-market-details"}
          product={p}
          terms={Map.get(@terms, p.id, AsyncResult.loading()).result}
        />
      </section>
      <div :if={@has_more_products?} class="market-list__more">
        <p class="earn__note">
          Showing 1–{grouped_int(length(@visible_products))} of {grouped_int(@total_visible_products)} {pluralize(
            @total_visible_products,
            "market",
            "markets"
          )}.
        </p>
        <P.button type="button" variant="secondary" phx-click="show_more_markets">
          Show more markets
        </P.button>
      </div>
    </article>
    """
  end

  defp terms(assigns) do
    assigns = assign(assigns, :terms, assigns.read.result)

    ~H"""
    <dl id={@id} class="earn__terms" aria-busy={to_string(not is_nil(@read.loading))}>
      <div class="earn__rate">
        <dt>Rate</dt>
        <dd>
          <strong>{if @terms,
            do: "#{grouped_decimal_str(Answer.yearly_percent(@terms.rate))}%",
            else: "—"}</strong>
          <small :if={@terms && Map.get(@terms, :reward_rate, 0) > 0}>
            Base {grouped_decimal_str(Answer.yearly_percent(Map.get(@terms, :base_rate, @terms.rate)))}% + {grouped_decimal_str(
              Answer.yearly_percent(@terms.reward_rate)
            )}% rewards · variable
          </small>
          <small :if={!@terms || Map.get(@terms, :reward_rate, 0) == 0}>
            Per year · variable · before compounding
          </small>
        </dd>
      </div>
      <div>
        <dt>Available to withdraw</dt>
        <dd title={
          if @terms, do: EarnComponent.amount(@terms.available, @product.decimals, @product.asset)
        }>
          {if @terms,
            do: compact_earn_amount(@terms.available, @product.decimals, @product.asset),
            else: "—"}
        </dd>
      </div>
      <div>
        <dt>Deposit capacity</dt>
        <dd title={if @terms, do: capacity_exact(@terms, @product)}>
          {if @terms, do: capacity(@terms, @product), else: "—"}
        </dd>
      </div>
    </dl>
    <p
      class={["earn__block", @read.failed && "earn__note"]}
      role={if @read.failed, do: "alert", else: "status"}
    >
      {cond do
        @read.failed -> "Couldn't read this market. Try again."
        @read.loading -> "Reading the market…"
        true -> ""
      end}
    </p>
    """
  end

  defp market_details(assigns) do
    ts = assigns.terms && valid_datetime(assigns.terms.block.timestamp)
    assigns = assign(assigns, :block_time, ts)

    ~H"""
    <P.disclosure id={@id} summary="Market details" class="earn__details">
      <div class="earn__details-body">
        <p class="earn__line">{protocol_line(@product)}</p>
        <p
          :if={@terms}
          class="earn__line"
          title={EarnComponent.amount(@terms.supplied, @product.decimals, @product.asset)}
        >
          Total supplied: {compact_earn_amount(@terms.supplied, @product.decimals, @product.asset)}.
        </p>
        <p :if={@terms} class="earn__line">
          Read at block {grouped_int(@terms.block.number)}<span :if={@block_time}>, <time datetime={
            DateTime.to_iso8601(@block_time)
          }>
            {Calendar.strftime(@block_time, "%-d %b %Y, %H:%M:%S UTC")}
          </time></span>.
        </p>
      </div>
    </P.disclosure>
    """
  end

  defp capacity(%{capacity: :uncapped}, _), do: "No cap"

  defp capacity(%{capacity: {:left, left}}, p),
    do: compact_earn_amount(left, p.decimals, p.asset)

  defp capacity(%{capacity: :full}, _), do: "Full"

  defp capacity_exact(%{capacity: {:left, left}}, p),
    do: EarnComponent.amount(left, p.decimals, p.asset)

  defp capacity_exact(_, _), do: nil

  defp compact_earn_amount(units, decimals, asset) do
    raw = Regents.Autolaunch.Earn.Amount.text(units, decimals)
    "#{compact_amount(raw)} #{asset}"
  end

  defp status_word(st), do: Map.fetch!(@status_words, st)
  defp matches_chain?(_, "all"), do: true
  defp matches_chain?(%{chain_id: 4663}, "robinhood"), do: true
  defp matches_chain?(%{chain_id: id}, "base") when id != 4663, do: true
  defp matches_chain?(_, _), do: false
  defp matches_asset?(_, "all"), do: true
  defp matches_asset?(%{asset: a}, a), do: true
  defp matches_asset?(_, _), do: false
  defp rank_product(%{status: :open, rate: r}), do: {0, -r}
  defp rank_product(%{rate: r}), do: {1, -r}
  defp rank_product(_), do: {2, 0}

  defp protocol_line(%{protocol: "Morpho", asset: a}),
    do: "Curated ERC-4626 vault on Morpho allocating #{a} across isolated lending markets."

  defp protocol_line(%{protocol: "Spark", asset: a}),
    do: "Sky Savings Rate ERC-4626 vault earning live yield on #{a}."

  defp protocol_line(%{protocol: p, asset: a}),
    do: "Borrowers on #{p} pay interest on the #{a} you lend."

  defp read_at(terms) do
    case for(
           %{ok?: true, result: r} <- Map.values(terms),
           valid_timestamp?(r.block.timestamp),
           do: r.block.timestamp
         )
         |> Enum.max(fn -> nil end) do
      nil -> nil
      at -> valid_datetime(at)
    end
  end

  defp split_asset_pills(assets, _active) when length(assets) <= @max_inline_assets,
    do: {assets, []}

  defp split_asset_pills(assets, active) do
    inline =
      if active != "all" and active in assets do
        head = Enum.take(assets, @max_inline_assets)
        if active in head, do: head, else: Enum.take(assets, @max_inline_assets - 1) ++ [active]
      else
        Enum.take(assets, @max_inline_assets)
      end

    {inline, Enum.reject(assets, &(&1 in inline))}
  end
end
