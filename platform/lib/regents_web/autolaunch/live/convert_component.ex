defmodule RegentsWeb.Autolaunch.ConvertComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.Stocks.StakeActions
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent, TokenDisplay}

  @copy %{
    authentication_required: "Sign in to convert from your wallet.",
    chain_unavailable: "The fee contract could not be read just now. Try again in a moment.",
    invalid_chain_response: "The fee contract gave an incomplete answer. Try again in a moment.",
    stake_unavailable: "This launch cannot be read right now.",
    amount_not_representable: "That amount has more decimal places than this stock supports.",
    not_converter: "Only the wallet chosen to sell REGENT's share can do this.",
    amount_above_share: "Less than that is waiting in REGENT's share.",
    no_route: "This stock has no conversion route yet.",
    price_unavailable:
      "The stock's Chainlink price is not answering right now. Turn off the 95% floor to sell with no minimum, or try again later."
  }
  @reverted "The conversion did not go through and nothing moved. Only the network fee was spent."

  @impl true
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        scope: nil,
        wallet: nil,
        signer: nil,
        mismatch: nil,
        revision: 0
      )

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, socket) do
    socket =
      socket
      |> assign(assigns)
      |> OnchainSteps.defaults(
        title: "REGENT's share",
        authenticated: false,
        current_human_id: nil,
        session_lease: nil
      )
      |> scoped()
      |> OnchainSteps.adopt()

    {:ok, followed(socket)}
  end

  defp scoped(%{assigns: %{launch: %{chain: ch, auction: %{id: id}}}} = s) do
    if s.assigns.scope == {ch, id},
      do: s,
      else:
        s
        |> assign(scope: {ch, id}, amount: "", floor: true, error: nil, notice: nil, done: nil)
        |> closed()
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &followed/1)
  defp followed(s), do: OnchainSteps.follow_wallet(s, &closed/1, &assign(&1, wallet: &2))

  @impl true
  def render(assigns) do
    steps = steps(assigns)
    assigns = assign(assigns, steps: steps, next_step: OnchainSteps.next_step(steps))

    ~H"""
    <section
      id={@id}
      class="token-swap token-stake token-convert"
      phx-hook="OnchainSteps"
      aria-label={@title}
      hidden={!converter?(assigns) && is_nil(@done)}
    >
      <SwapForm.toast
        :if={@done}
        id={"#{@id}-done"}
        title="REGENT's share converted"
        dismiss_event="dismiss_done"
        target={@myself}
      >
        <p :if={@done["converted_units"]}>
          <TokenDisplay.marked
            text={sold_copy(@done)}
            tickers={[@done["currency_symbol"], @done["dollar_symbol"], "REGENT"]}
          />
        </p>
      </SwapForm.toast>

      <div :if={converter?(assigns)} class="token-swap__stack">
        <form
          id={"#{@id}-form-#{@revision}"}
          class="token-swap__form token-stake__form"
          aria-label={"Convert #{@title}"}
          phx-change={"form-#{@revision}"}
          phx-submit="review"
          phx-target={@myself}
          inert={!is_nil(@review)}
        >
          <h2 class="token-stake__title">{@title}</h2>
          <p class="token-stake__lead">
            Sell REGENT's share of this launch's trading fees for {@pool.fees.splitter.dollar.symbol} and send it to REGENT's revenue.
          </p>
          <div class="token-swap__leg">
            <div class="token-swap__leg-head">
              <label for={@id <> "-amount"}>Amount to convert</label>
              <div class="token-swap__portions" role="group" aria-label="Part of REGENT's share">
                <button
                  type="button"
                  phx-click={
                    JS.dispatch("autolaunch:fill",
                      to: "##{@id}-amount",
                      detail: %{value: @pool.fees.regent.accrued}
                    )
                  }
                >Max</button>
              </div>
            </div>
            <div class="token-swap__amount-row">
              <input
                id={@id <> "-amount"}
                name="amount"
                type="text"
                value={@amount}
                inputmode="decimal"
                autocomplete="off"
                spellcheck="false"
                placeholder="0"
                aria-label={"Amount of #{@pool.currency.symbol}"}
                aria-invalid={to_string(!is_nil(@error))}
                phx-debounce="300"
              />
              <span class="token-swap__currency" title={@pool.currency.symbol}><span>{@pool.currency.symbol}</span></span>
            </div>
            <p class="token-swap__leg-foot">
              <span><TokenDisplay.tokens
                amount={@pool.fees.regent.accrued}
                unit={@pool.currency.symbol}
              /> waiting</span>
            </p>
          </div>
          <label class="token-convert__floor">
            <input type="hidden" name="floor" value="false" />
            <input type="checkbox" name="floor" value="true" checked={@floor} />
            <span>Refuse less than 95% of the Chainlink price. Leave this off to sell with no minimum, for instance while Chainlink is not answering.</span>
          </label>
          <Regent.Primitives.button type="submit" class="token-swap__submit">Convert</Regent.Primitives.button>
          <SwapForm.refusal_line id={"#{@id}-refusal"} text={@error || (is_nil(@review) && @notice)} />
        </form>

        <StakeComponent.stake_review {OnchainSteps.review_assigns(assigns, id: "#{@id}-review", title: "Converting REGENT's share", facts: (@review && @prepared.facts) || [])} />
      </div>
    </section>
    """
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again close_review) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &followed/1,
      clear_notice: true,
      flow: :convert,
      on_close: &(&1 |> assign(notice: nil) |> closed())
    )
  end

  def handle_event("form-" <> rev, p, s),
    do: {:noreply, if(rev == Integer.to_string(s.assigns.revision), do: entered(s, p), else: s)}

  def handle_event("review", p, s), do: {:noreply, s |> entered(p) |> reviewed()}
  def handle_event("dismiss_done", _, s), do: {:noreply, assign(s, done: nil)}
  def handle_event(_, _, s), do: {:noreply, s}

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, h}, res, %{assigns: %{review: %{id: id}}} = s),
    do: {:noreply, finished(s, id, h, OnchainSteps.receipt_logs(res))}

  def handle_async({:result, _}, _, s), do: {:noreply, s}

  defp reviewed(s) do
    req = %{
      kind: :convert,
      launch: s.assigns.launch,
      amount: s.assigns.amount,
      floor: s.assigns.floor
    }

    case if(s.assigns.signer,
           do: StakeActions.prepare(req, s.assigns.signer, OnchainSteps.opts(s)),
           else: {:error, :no_signer}
         ) do
      {:ok, p} ->
        review = Review.new(s.assigns.id, s.assigns.signer, p.chain, p.steps)

        s
        |> assign(prepared: p, notice: nil, press_note: nil, done: nil)
        |> OnchainSteps.put_review(review)

      {:error, :no_signer} ->
        assign(s,
          notice: OnchainSteps.no_signer(s.assigns, @copy.authentication_required, "this network")
        )

      {:error, err} ->
        assign(s, notice: OnchainSteps.refusal_copy(err, @copy))
    end
  end

  defp entered(s, p) do
    amt = p |> Map.get("amount", s.assigns.amount) |> OnchainSteps.limited()
    floor = Map.get(p, "floor", to_string(s.assigns.floor)) == "true"
    assign(s, amount: amt, floor: floor, error: OnchainSteps.decimal_error(amt), notice: nil)
  end

  defp confirmed(s, e) do
    send(self(), :reload_pool)
    OnchainSteps.read_receipt(s, e)
  end

  defp step_reverted(s, e) do
    OnchainSteps.rebuild_reverted(s, e, @reverted, fn s ->
      send(self(), :reload_pool)
      s |> closed() |> reviewed() |> OnchainSteps.rebuilt(@reverted)
    end)
  end

  defp finished(s, id, h, logs) do
    case OnchainSteps.find_press(s.assigns.presses, h) do
      %{review: %{id: ^id}, name: n} ->
        done = if logs, do: StakeActions.result(s.assigns.prepared.context, n, logs)
        s |> assign(amount: "", notice: nil, done: done || %{}) |> closed()

      _ ->
        s
    end
  end

  defp closed(s),
    do:
      s
      |> assign(prepared: nil, press_note: nil, revision: s.assigns.revision + 1)
      |> OnchainSteps.put_review(nil)

  defp converter?(%{
         authenticated: true,
         wallet: w,
         pool: %{kind: :stocks, fees: %{regent: %{converter: c}}}
       })
       when is_binary(w),
       do: not Regents.Autolaunch.Prelaunch.read_only?() and Address.equal?(w, c)

  defp converter?(_), do: false
  defp steps(%{review: nil}), do: []

  defp steps(%{review: r, presses: ps}),
    do: Enum.map(r.steps, &OnchainSteps.step(ps, r, &1.step, "Confirm conversion"))

  defp sold_copy(d),
    do:
      "#{d["converted_units"]} #{d["currency_symbol"]} sold for #{d["dollar_units"]} #{d["dollar_symbol"]}, sent to REGENT's revenue"
end
