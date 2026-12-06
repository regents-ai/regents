defmodule RegentsWeb.Autolaunch.Components.TokenTrade do
  @moduledoc false
  use Phoenix.Component

  alias Phoenix.LiveView.JS

  def tabs(swap?, staked?),
    do:
      Enum.filter([:swap, :stake, :unstake], fn
        :swap -> swap?
        :stake -> true
        :unstake -> staked?
      end)

  def pick(name, tabs), do: Enum.find(tabs, hd(tabs), &(Atom.to_string(&1) == name))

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
        <span
          id={"#{@id}-ink"}
          class="token-trade__ink"
          data-ink
          aria-hidden="true"
          phx-mounted={JS.ignore_attributes(["style"])}
        ></span>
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
          JS.push("refresh_balances") |> JS.transition("token-trade__refresh--turn", time: 600)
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

  attr :pool, :map, required: true
  attr :auction, :map, required: true
  attr :symbol, :string, required: true
  attr :currency, :string, required: true
  attr :authenticated, :boolean, required: true

  def claim_reading(assigns) do
    rows =
      for {k, l, s} <- [
            {:token, "Token rewards", assigns.symbol},
            {:stock, "Trading fees", assigns.currency},
            {:dollar, "Revenue", "—"}
          ],
          k in RegentsWeb.Autolaunch.TokenDetails.paid_assets(assigns.auction),
          do: %{label: l, symbol: s, amount: nil}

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

  defp label(:swap), do: "Swap"
  defp label(:stake), do: "Stake"
  defp label(:unstake), do: "Unstake"
  defp showing?(:stake, tab), do: tab in [:stake, :unstake]
  defp showing?(pane, tab), do: pane == tab
  defp unreadable?(%{failed: f}), do: f not in [nil, {:error, :not_graduated}]
end
