defmodule RegentsWeb.Autolaunch.Components.TokenTrade do
  @moduledoc false
  use Phoenix.Component
  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.StoredImage
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, LaunchTrust, MarketCard, PriceChart}
  alias RegentsWeb.Autolaunch.TokenDisplay

  def tabs(swap?, staked?),
    do: if(swap?, do: [:swap], else: []) ++ [:stake] ++ if(staked?, do: [:unstake], else: [])

  def pick(name, tabs), do: Enum.find(tabs, List.first(tabs), &(Atom.to_string(&1) == name))

  attr :id, :string, required: true
  attr :tab, :atom, required: true
  attr :swap, :boolean, required: true
  attr :staked, :boolean, required: true

  slot :pane, required: true do
    attr :tab, :atom, required: true
  end

  def trade_widget(assigns) do
    ~H"""
    <section
      id={@id}
      class="token-trade"
      aria-label="Trade"
      phx-hook="MotionTabs"
      data-active={@tab}
      data-variant={RegentsWeb.Motion.standard("tabs")}
    >
      <div class="token-trade__tabs" role="tablist" aria-label="Trade">
        <AutolaunchHelpers.tab_ink id={"#{@id}-ink"} class="token-trade__ink" />
        <button
          :for={tab <- tabs(@swap, true)}
          type="button"
          role="tab"
          id={"#{@id}-tab-#{tab}"}
          data-tab={tab}
          hidden={tab not in tabs(@swap, @staked)}
          aria-selected={to_string(tab == @tab)}
          aria-controls={"#{@id}-panel"}
          phx-click="trade"
          phx-value-tab={tab}
        >{label(tab)}</button>
      </div>
      <Regent.Primitives.button
        type="button"
        variant="quiet"
        class="token-trade__refresh"
        phx-click={
          JS.push("refresh_balances") |> JS.transition("token-trade__refresh--turn", time: 260)
        }
        aria-label="Refresh balances"
        title="Refresh balances"
      ><Regent.Icons.icon name="rotate-cw" /></Regent.Primitives.button>
      <div
        id={"#{@id}-panel"}
        class="token-trade__panes"
        role="tabpanel"
        aria-labelledby={"#{@id}-tab-#{@tab}"}
      >
        <div
          id={"#{@id}-views"}
          class="token-trade__views"
          phx-hook="TradeViews"
          phx-mounted={JS.ignore_attributes(["style", "data-resizing"])}
          data-active={@tab}
        >
          <div
            :for={pane <- @pane}
            class="token-trade__pane"
            data-pane={pane.tab}
            hidden={!showing?(pane.tab, @tab)}
          >
            {render_slot(pane)}
          </div>
        </div>
      </div>
    </section>
    """
  end

  attr :pool, :map, required: true

  def pool_status(assigns) do
    ~H"""
    <p :if={@pool.loading} class="token-trade__status" role="status">Reading the pool…</p>
    <p :if={@pool.failed == {:error, :not_graduated}} class="token-trade__status">
      Staking opens once this token is in its pool.
    </p>
    <div :if={unreadable?(@pool)} class="token-trade__status" role="alert">
      <p>The pool could not be read just now.</p>
      <Regent.Primitives.button phx-click="reload_pool" variant="secondary">Read again</Regent.Primitives.button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :note, :string, default: nil
  attr :wallet_note, :boolean, default: false

  def claim_figures(assigns) do
    ~H"""
    <h2 id={@id <> "-title"} class="token-claim__title">Claim Rewards</h2>
    <ul
      id={@id <> "-rows"}
      class="token-claim__rows"
      phx-hook="MotionCount"
      data-variant={RegentsWeb.Motion.standard("count")}
    >
      <li :for={row <- @rows}>
        <span class="token-claim__what">{row.label}</span>
        <span :if={row.amount} class="token-claim__amount">
          <RegentsWeb.Autolaunch.TokenDisplay.tokens amount={row.amount} unit={row.symbol} />
        </span>
        <span :if={!row.amount} class="token-claim__amount token-claim__amount--missing">{row.symbol}</span>
      </li>
    </ul>
    <p :if={@note} class="token-claim__note" data-reserve={@wallet_note && wallet_note()}>
      <span>{@note}</span>
    </p>
    """
  end

  def wallet_note, do: "Link a wallet on your account to see your rewards."

  attr :id, :string, required: true
  attr :text, :string, default: nil

  def claim_copy(assigns) do
    ~H"""
    <Regent.Primitives.copy_button
      id={@id}
      text={@text || ""}
      inert={is_nil(@text)}
      aria-disabled={is_nil(@text) && "true"}
      variant="quiet"
      class="token-claim__copy"
    >
      <span class="token-claim__copy-icon" aria-hidden="true"><Regent.Icons.icon name="copy" /></span>Copy Full Token Details to Agent
    </Regent.Primitives.copy_button>
    """
  end

  def claim_rows(paid_src, symbols, pos \\ nil) do
    for {k, l, s} <- [
          {:token, "Token rewards", symbols.token},
          {:stock, "Trading fees", symbols.stock},
          {:dollar, "Revenue", symbols.dollar}
        ],
        k in RegentsWeb.Autolaunch.TokenDetails.paid_assets(paid_src) or
          match?(%{claimable: %{^k => %{atomic: a}}} when a > 0, pos),
        do: %{
          label: l,
          symbol: s,
          amount: if(is_map(pos), do: Map.fetch!(pos.claimable, k).shown)
        }
  end

  attr :pool, :map, required: true
  attr :auction, :map, required: true
  attr :symbol, :string, required: true
  attr :currency, :string, required: true
  attr :authenticated, :boolean, required: true

  def claim_reading(assigns) do
    rows =
      claim_rows(assigns.auction, %{token: assigns.symbol, stock: assigns.currency, dollar: "—"})

    assigns =
      assign(assigns,
        rows: rows,
        actions?: assigns.authenticated && !Regents.Autolaunch.Prelaunch.read_only?()
      )

    ~H"""
    <div
      :if={@auction.state == :graduated && !@pool.ok? && (@pool.loading || unreadable?(@pool))}
      class="token-claim"
    >
      <section class="token-claim__card token-claim__body" aria-labelledby="token-claim-pending-title">
        <.claim_figures
          id="token-claim-pending"
          rows={@rows}
          note={if @pool.loading, do: "Reading the pool…", else: "The pool could not be read."}
          wallet_note={@authenticated}
        />
        <Regent.Primitives.button
          type="button"
          class="token-swap__submit"
          disabled={!!@pool.loading}
          phx-click="reload_pool"
        >
          {if @pool.loading, do: "Claim rewards", else: "Read again"}
        </Regent.Primitives.button>
        <div :if={@actions? && @pool.loading} class="token-claim__more" inert>
          <Regent.Primitives.button type="button" variant="secondary" disabled>Settle contract</Regent.Primitives.button>
        </div>
      </section>
      <.claim_copy id="token-claim-pending-copy" />
    </div>
    """
  end

  defp label(tab), do: tab |> Atom.to_string() |> String.capitalize()
  defp showing?(:stake, tab), do: tab in [:stake, :unstake]
  defp showing?(pane, tab), do: pane == tab
  defp unreadable?(%{failed: f}), do: f not in [nil, {:error, :not_graduated}]

  attr :name, :string, required: true
  attr :symbol, :string, required: true
  attr :image, :string, default: nil
  attr :currency, :string, default: nil
  attr :chain_id, :integer, required: true
  attr :address, :string, required: true
  attr :pool, :map, default: nil
  attr :own_chart, :string, default: nil
  slot :tags
  slot :actions

  def token_heading(assigns) do
    assigns = assign(assigns, :network, pool_network(assigns.chain_id))

    ~H"""
    <div class="token-heading">
      <div class="token-heading__picture">
        <% has_img? = RegentsWeb.Autolaunch.Components.AutolaunchHelpers.present?(@image) %>
        <img
          :if={has_img?}
          src={StoredImage.sized(@image, 160)}
          alt=""
          width="64"
          height="64"
          fetchpriority="high"
          decoding="async"
          data-img-fallback="monogram"
        />
        <span hidden={has_img?} data-img-fallback-target aria-hidden="true">
          {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.monogram(@symbol || @name)}
        </span>
      </div>
      <div class="token-heading__title">
        <h1>
          {@name}
          <span class="token-heading__pair">{@symbol}<span :if={@currency}> / {@currency}</span></span>
        </h1>
        <div class="token-heading__tags">{render_slot(@tags)}</div>
      </div>
      <div class="token-heading__links">
        {render_slot(@actions)}
        <Regent.Primitives.address
          id="token-heading-address"
          address={@address}
          chain={@network || "test"}
        />
        <a
          :if={@network && @pool}
          class="rg-button rg-button--secondary token-heading__link"
          href={"https://app.uniswap.org/explore/pools/#{@network}/#{@pool.pool_id}"}
          target="_blank"
          rel="noopener noreferrer"
        >
          <.uniswap_icon /> Uniswap Pool
        </a>
        <.live_component
          :if={@network && @pool}
          module={RegentsWeb.Autolaunch.ChartLinkComponent}
          id={"token-chart-#{@network}-#{@pool.pool_id}"}
          network={@network}
          pool_id={@pool.pool_id}
          own_chart={@own_chart}
        />
        <Regent.Primitives.button
          :if={@network && !@pool}
          variant="secondary"
          disabled
          class="token-heading__link"
        >
          <.uniswap_icon /> Uniswap Pool
        </Regent.Primitives.button>
        <span :if={@network && !@pool} class="token-heading__chart">
          <Regent.Primitives.button variant="secondary" disabled class="token-heading__link">View Chart</Regent.Primitives.button>
        </span>
      </div>
    </div>
    """
  end

  defp pool_network(8453), do: "base"

  defp pool_network(cid),
    do: if(RobinhoodLab.chain?(cid) and not RobinhoodLab.test_chain?(cid), do: "robinhood")

  defp uniswap_icon(assigns) do
    ~H"""
    <svg class="token-heading__icon" viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path
        fill="currentColor"
        d="M17.206 5.72c.024-.425.082-.705.198-.962.046-.101.09-.184.096-.184a.6.6 0 0 1-.044.166c-.085.249-.099.59-.04.985.073.502.115.575.648 1.117.25.255.54.575.646.713l.191.25-.191-.178c-.234-.22-.773-.646-.892-.707-.08-.041-.092-.04-.141.008-.045.045-.055.113-.061.432-.01.498-.078.818-.242 1.138-.09.172-.104.136-.023-.06.06-.145.066-.21.066-.691-.001-.969-.117-1.202-.793-1.6a7 7 0 0 0-.628-.325 2.4 2.4 0 0 1-.307-.149c.02-.019.68.173.945.275.395.151.46.171.508.153.032-.013.048-.106.064-.38"
      />
      <path
        fill="currentColor"
        d="M8.857 4.312c-.235-.037-.245-.04-.134-.058.211-.032.71.012 1.054.093.803.19 1.534.677 2.314 1.54l.207.23.297-.048c1.249-.2 2.519-.04 3.582.448.292.134.753.401.81.47.019.022.053.163.075.313.08.52.04.92-.12 1.217-.087.163-.092.214-.034.353.047.11.177.192.306.192.264 0 .549-.425.68-1.015l.053-.235.103.117c.569.64 1.015 1.514 1.092 2.136l.02.162-.096-.148a1.8 1.8 0 0 0-.54-.565c-.382-.251-.786-.337-1.854-.393-.964-.05-1.51-.132-2.051-.308-.921-.298-1.386-.696-2.48-2.124-.486-.634-.786-.985-1.085-1.267-.678-.642-1.346-.979-2.2-1.11m.456 3.07c-.476-.651-.77-1.65-.707-2.397l.02-.232.108.02c.204.037.555.167.719.266.45.272.646.63.844 1.551.058.27.135.575.17.678.056.166.27.555.443.807.125.181.042.268-.234.243-.422-.038-.994-.43-1.363-.936m7.316 4.85c-2.224-.89-3.008-1.664-3.008-2.968 0-.192.007-.35.015-.35s.094.064.191.142c.451.36.956.513 2.354.716.823.12 1.286.216 1.713.357 1.358.447 2.197 1.356 2.398 2.594.058.36.024 1.034-.07 1.389-.075.28-.302.787-.363.806-.016.006-.033-.058-.037-.145-.023-.465-.259-.917-.655-1.256-.451-.385-1.057-.692-2.538-1.285m-1.561.37a4 4 0 0 0-.108-.468l-.057-.168.106.117c.146.163.26.371.359.649.074.212.082.275.082.619 0 .338-.01.409-.079.6-.108.3-.243.513-.47.742-.405.411-.928.639-1.681.733-.131.017-.513.044-.849.062-.846.043-1.403.134-1.903.309a.4.4 0 0 1-.143.034c-.02-.02.32-.222.602-.357.397-.19.792-.294 1.676-.44.438-.073.889-.16 1.004-.196 1.082-.33 1.639-1.182 1.46-2.236"
      />
      <path
        fill="currentColor"
        d="M16.086 14.403c-.295-.632-.363-1.242-.201-1.811.017-.06.045-.11.061-.11a.6.6 0 0 1 .155.083c.137.091.41.245 1.137.639.908.492 1.426.874 1.778 1.31.308.38.499.815.59 1.345.053.3.022 1.022-.055 1.324-.244.953-.812 1.701-1.62 2.138a2 2 0 0 1-.237.116c-.012 0 .031-.109.096-.242.272-.566.303-1.117.097-1.73-.126-.375-.383-.832-.902-1.606-.603-.9-.75-1.14-.899-1.456m-8.353 3.408c.825-.693 1.852-1.185 2.787-1.336.403-.065 1.075-.04 1.448.055.598.153 1.134.494 1.412.9.272.398.389.744.51 1.514.048.304.1.609.116.678.091.399.269.718.49.878.349.255.95.27 1.542.04a.8.8 0 0 1 .194-.06c.022.022-.276.22-.487.325-.283.14-.508.195-.807.195-.542 0-.992-.274-1.368-.834-.074-.11-.24-.44-.37-.733-.396-.9-.591-1.173-1.052-1.473-.4-.261-.918-.308-1.306-.119-.511.25-.654.899-.288 1.31.145.164.416.305.638.332a.68.68 0 0 0 .771-.679c0-.27-.104-.425-.367-.543-.36-.161-.746.027-.744.363 0 .143.064.233.208.298.092.042.095.045.02.03-.33-.068-.408-.464-.143-.726.319-.315.977-.176 1.203.254.095.18.106.54.023.757-.185.487-.726.742-1.274.603-.373-.095-.524-.197-.974-.658-.782-.8-1.085-.956-2.212-1.13l-.216-.034z"
      />
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M4.065 3.479c2.61 3.15 4.408 4.45 4.608 4.726.165.226.103.43-.18.59-.157.089-.48.179-.642.179-.183 0-.246-.07-.246-.07-.106-.1-.165-.083-.71-1.045a166 166 0 0 0-1.407-2.151c-.04-.038-.039-.037 1.33 2.399.22.508.044.694.044.766 0 .147-.04.225-.223.427-.304.338-.44.717-.538 1.501-.11.88-.42 1.501-1.277 2.565-.502.622-.584.736-.71.987-.16.316-.204.493-.222.892-.019.422.018.695.148 1.098.113.353.231.586.534 1.052.261.403.412.702.412.819 0 .093.018.093.423.002.968-.217 1.755-.6 2.197-1.069.274-.29.338-.45.34-.848.002-.26-.007-.315-.078-.465-.115-.243-.325-.446-.787-.76-.605-.411-.863-.743-.935-1.198-.058-.374.01-.638.345-1.336.346-.722.432-1.03.49-1.758.038-.47.09-.656.225-.805.142-.155.27-.208.62-.255.572-.078.936-.225 1.236-.5.26-.237.368-.467.385-.812l.012-.261-.145-.169C8.79 7.371 3.714 3 3.681 3c-.007 0 .166.216.384.479m1.216 12.244a.46.46 0 0 0-.143-.61c-.188-.124-.48-.066-.48.096 0 .05.028.085.09.117.104.053.111.113.03.236-.084.124-.077.233.018.307.154.12.371.054.485-.146M9.82 9.859c-.268.082-.53.365-.61.662-.05.18-.021.498.053.596.119.159.234.2.546.198.612-.004 1.143-.265 1.205-.59.05-.268-.183-.638-.504-.801-.166-.084-.52-.117-.69-.065m.715.556c.094-.133.053-.277-.107-.375-.306-.185-.768-.032-.768.255 0 .143.241.299.462.299.147 0 .348-.087.413-.18"
        clip-rule="evenodd"
      />
    </svg>
    """
  end

  attr :id, :string, required: true
  attr :price, :string, default: nil
  attr :unit, :string, default: nil
  attr :rate, AsyncResult, required: true
  attr :pool, AsyncResult, required: true

  def token_figures(assigns) do
    rate = dollar_rate(assigns.rate)

    assigns =
      assign(assigns,
        rate: rate,
        move: direction(assigns.pool),
        length: MarketCard.price_length(assigns.price, assigns.unit, rate)
      )

    ~H"""
    <div
      id={@id}
      class="token-figures"
      data-priced={to_string(not is_nil(@price))}
    >
      <p class="token-figures__price">
        <strong style={@length && "--figure-length: #{@length}"}>
          <MarketCard.price_figure amount={@price} unit={@unit} rate={@rate} />
          <span :if={!@price}>No price yet</span>
        </strong>
        <.move move={@move} />
      </p>
      <p :if={@price} class="token-figures__unit">
        <TokenDisplay.price :if={@rate} amount={@price} unit={@unit} />
      </p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :auction, :map, required: true
  attr :price, :string, default: nil
  attr :market_cap, :any, default: nil
  attr :unit, :string, default: nil
  attr :rate, AsyncResult, required: true
  attr :pool, AsyncResult, required: true

  def market_stats(assigns) do
    rate = dollar_rate(assigns.rate)
    supply = assigns.auction.token_supply && RegentFormat.amount(assigns.auction.token_supply)

    assigns =
      assign(assigns, :rows, [
        {"Market cap", MarketCard.money(assigns.market_cap, rate, assigns.unit) || "No price yet",
         "rg-figure"},
        {"Price in #{assigns.unit}", :price, "rg-figure"},
        {"Change", change(assigns.pool), "rg-figure"},
        {"Total supply", supply || "Not read yet", "rg-figure"},
        {"Trades", trades(assigns.pool), "rg-figure"},
        {"Launch type", LaunchTrust.launch_type(assigns.auction), nil}
      ])

    ~H"""
    <section class="token-market" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="token-page__title">Market</h2>
      <dl id={@id} class="token-market__stats">
        <div :for={{dt, val, cls} <- @rows}>
          <dt>{dt}</dt>
          <dd class={cls}>
            <TokenDisplay.price :if={val == :price} amount={@price} />
            <span :if={val != :price}>{val}</span>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  defp move(%{move: {dir, pct}} = assigns) when dir in [:up, :down] do
    assigns = assign(assigns, direction: dir, percent: pct)

    ~H"""
    <span class={["token-figures__move", "token-figures__move--#{@direction}"]}>
      <Regent.Icons.icon name={if @direction == :up, do: "trending-up", else: "trending-down"} />
      <span class="visually-hidden">{if @direction == :up, do: "Up", else: "Down"}</span>
      {@percent}%
    </span>
    """
  end

  defp move(assigns), do: ~H""

  defp direction(%AsyncResult{ok?: true, result: %{prices: %{points: pts}}}),
    do: PriceChart.move(pts)

  defp direction(_), do: nil

  defp change(%AsyncResult{ok?: true, result: %{prices: %{points: pts}}}),
    do: PriceChart.change(pts)

  defp change(%AsyncResult{ok?: true}), do: "No trades yet"
  defp change(_), do: "…"
  defp trades(%AsyncResult{ok?: true, result: %{prices: %{trades: t}}}), do: t
  defp trades(%AsyncResult{ok?: true}), do: 0
  defp trades(_), do: "…"
  defp dollar_rate(%AsyncResult{ok?: true, result: %Decimal{} = r}), do: r
  defp dollar_rate(_), do: nil
end

defmodule RegentsWeb.Autolaunch.ChartLinkComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  @impl true
  def mount(socket), do: {:ok, assign(socket, asked?: false)}

  @impl true
  def update(assigns, socket) do
    socket = assign(socket, assigns)

    if socket.assigns.asked? do
      {:ok, socket}
    else
      %{network: net, pool_id: pid} = assigns

      {:ok,
       socket
       |> assign(:asked?, true)
       |> assign_async(:listed, fn ->
         {:ok, %{listed: Regents.Autolaunch.DexScreener.listed?(net, pid)}}
       end)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <span id={@id} class="token-heading__chart">
      <a
        :if={@listed.ok? && @listed.result == true}
        class="rg-button rg-button--secondary token-heading__link"
        href={"https://dexscreener.com/#{@network}/#{@pool_id}"}
        target="_blank"
        rel="noopener noreferrer"
      ><span class="token-heading__dexscreener" aria-hidden="true"></span> View Chart</a>
      <a
        :if={(!@listed.ok? || @listed.result != true) && @own_chart}
        class="rg-button rg-button--secondary token-heading__link"
        href={"#" <> @own_chart}
      >
        View Chart
      </a>
    </span>
    """
  end
end
