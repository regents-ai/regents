defmodule RegentsWeb.Autolaunch.SwapComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  import RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentChain.Review
  alias Regents.Autolaunch.{StoredImage, SwapActions}
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths, TokenDisplay}

  @copy %{
    authentication_required: "Sign in to swap from your wallet.",
    chain_unavailable: "The pool could not be read just now. Try again in a moment.",
    invalid_chain_response: "The pool gave an incomplete answer. Try again in a moment.",
    lab_contract_missing: "Swapping is not available for this token yet.",
    swap_unavailable: "Swapping is not available for this token yet.",
    quote_unavailable: "The pool cannot fill this amount right now. Try a smaller amount.",
    amount_too_large: "That amount is too large to swap at once.",
    amount_above_balance: "This wallet holds less than that.",
    protection_out_of_range: "Max slippage is a number from 1 to 10."
  }

  @impl true
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        scope: nil,
        wallet: nil,
        signer: nil,
        mismatch: nil,
        revision: 0,
        portfolio: true
      )

  @impl true
  def update(%{recheck_onchain_step: hash}, s), do: {:ok, OnchainSteps.recheck(s, hash)}

  def update(%{refresh_review: id}, %{assigns: %{review: %{id: id}}} = s),
    do: {:ok, rebuilt(s, nil)}

  def update(%{refresh_review: _}, s), do: {:ok, s}

  def update(assigns, socket) do
    asked = socket.assigns[:balances_read]

    socket =
      socket
      |> assign(assigns)
      |> OnchainSteps.defaults(
        balances_read: 0,
        authenticated: false,
        current_human_id: nil,
        session_lease: nil,
        image: nil
      )
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> OnchainSteps.adopt()

    scope = {assigns.launch.chain, assigns.launch.auction.id, assigns.currency}

    if socket.assigns.scope == scope,
      do: {:ok, socket |> followed() |> reread(asked)},
      else: {:ok, socket |> fresh(scope) |> followed() |> estimated()}
  end

  defp reread(%{assigns: %{balances_read: asked}} = s, asked), do: s
  defp reread(s, _), do: balanced(s)

  defp fresh(s, scope) do
    s
    |> assign(
      scope: scope,
      direction: Map.get(s.assigns, :start_direction, :buy),
      amount: "",
      error: nil,
      estimate: nil,
      protection: SwapActions.default_protection(),
      protection_error: nil,
      options_open: false,
      wallet: nil,
      balances: nil,
      notice: nil,
      swapped: nil
    )
    |> closed()
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &followed/1)

  defp followed(s),
    do:
      OnchainSteps.follow_wallet(
        s,
        &closed/1,
        &(&1 |> assign(wallet: &2, balances: nil) |> balanced())
      )

  @impl true
  def render(assigns) do
    assigns = assign(assigns, render_state(assigns))

    ~H"""
    <div id={@id} class="token-swap" phx-hook="OnchainSteps">
      <.toast
        :if={@swapped}
        id={"#{@id}-swapped"}
        title="Swapped"
        dismiss_event="dismiss_swapped"
        target={@myself}
      >
        <p>
          <TokenDisplay.written value={@swapped["paid_units"]} unit={@swapped["sell_symbol"]} /> for
          <TokenDisplay.tokens amount={@swapped["received_units"]} unit={@swapped["buy_symbol"]} />
        </p>
        <div class="toast-actions">
          <.link
            :if={@swapped["stake_href"]}
            navigate={@swapped["stake_href"]}
            class="rg-button rg-button--secondary"
          >Stake your tokens</.link>
          <AutolaunchHelpers.portfolio_link :if={@portfolio} />
        </div>
      </.toast>

      <div :if={@currency} class="token-swap__stack">
        <form
          id={@form_id}
          class="token-swap__form"
          phx-hook="MotionPanels"
          aria-label={"Swap #{@sell_sym} for #{@buy_sym}"}
          phx-change={"form-#{@revision}"}
          phx-submit="review_swap"
          phx-target={@myself}
          phx-window-keydown={@close_opts}
          phx-key="Escape"
          inert={@inert?}
        >
          <header class="token-swap__bar">
            <span class="token-swap__mode">Swap</span>
            <Regent.Primitives.button
              id={@form_id <> "-settings"}
              type="button"
              variant="quiet"
              class="token-swap__gear"
              phx-click="toggle_options"
              phx-target={@myself}
              aria-expanded={to_string(@options_open)}
              aria-controls={@form_id <> "-options"}
              aria-label="Swap settings"
              title="Swap settings"
            >
              <Regent.Icons.icon name="settings" />
            </Regent.Primitives.button>
            <div
              id={@form_id <> "-options"}
              class="token-swap__popover"
              hidden={!@options_open}
              {RegentsWeb.Motion.panel("menu")}
            >
              <div class="token-swap__slippage">
                <label for={@form_id <> "-protection"}>Max slippage</label>
                <span class="token-swap__slippage-field">
                  <input
                    id={@form_id <> "-protection"}
                    name="protection"
                    type="text"
                    value={@protection}
                    inputmode="decimal"
                    autocomplete="off"
                    spellcheck="false"
                    aria-invalid={to_string(!is_nil(@protection_error))}
                    aria-describedby={if @protection_error, do: @form_id <> "-protection-error"}
                    phx-debounce="blur"
                  />
                  <span aria-hidden="true">%</span>
                </span>
              </div>
              <.refusal_line id={@form_id <> "-protection-error"} text={@protection_error} />
            </div>
          </header>

          <div class="token-swap__leg">
            <div class="token-swap__leg-head">
              <label for={@form_id <> "-amount"}>Sell</label>
              <div
                :if={@portions != []}
                class="token-swap__portions"
                role="group"
                aria-label="Sell part of your balance"
              >
                <button
                  :for={{label, amt} <- @portions}
                  type="button"
                  phx-click={
                    JS.dispatch("autolaunch:fill", to: "##{@form_id}-amount", detail: %{value: amt})
                  }
                >{label}</button>
              </div>
            </div>
            <div class="token-swap__amount-row">
              <input
                id={@form_id <> "-amount"}
                name="amount"
                type="text"
                value={@amount}
                inputmode="decimal"
                autocomplete="off"
                spellcheck="false"
                placeholder="0"
                aria-label={"Amount of #{@sell_sym} to sell"}
                aria-invalid={to_string(!is_nil(@error || if(is_nil(@review), do: @notice)))}
                phx-debounce="300"
              />
              <.currency symbol={@sell_sym} image={@sell_img} />
            </div>
            <p class="token-swap__leg-foot">
              <span :if={@sell_bal}><TokenDisplay.written value={@sell_bal} unit={@sell_sym} /></span>
              <span :if={@balances == :unread}>Your balance can't be read right now</span>
            </p>
          </div>

          <div class="token-swap__direction">
            <Regent.Primitives.button
              type="button"
              variant="secondary"
              phx-click="reverse"
              phx-target={@myself}
              aria-label={"Reverse direction: sell #{@buy_sym}, buy #{@sell_sym}"}
              title="Reverse direction"
            >
              <Regent.Icons.icon name="arrow-down" />
            </Regent.Primitives.button>
          </div>

          <div class="token-swap__leg token-swap__leg--buy">
            <div class="token-swap__leg-head"><label for={@form_id <> "-output"}>Buy</label></div>
            <div class="token-swap__amount-row">
              <output
                id={@form_id <> "-output"}
                for={@form_id <> "-amount"}
                aria-live="polite"
                data-empty={!is_binary(estimate(@estimate, :received))}
              >{output(estimate(@estimate, :received))}</output>
              <.currency symbol={@buy_sym} image={@buy_img} />
            </div>
            <p class="token-swap__leg-foot">
              <span :if={@buy_bal}><TokenDisplay.written value={@buy_bal} unit={@buy_sym} /></span>
            </p>
          </div>

          <Regent.Primitives.button
            :if={@act == :enter_amount}
            type="submit"
            variant="secondary"
            class="token-swap__submit token-swap__submit--idle"
          >Enter an amount</Regent.Primitives.button>
          <.glint_button :if={@act == :review} type="submit">Review</.glint_button>
          <.sign_in_button :if={@act == :sign_in} />
          <.idle_button :if={@act == :closed} label="Trading opens after launch" />
          <.refusal_line id={@form_id <> "-error"} text={@error || if(is_nil(@review), do: @notice)} />
          <p :if={estimate(@estimate, :rate)} class="token-swap__rate">
            {estimate(@estimate, :rate)}
          </p>
        </form>

        <section
          id={"#{@id}-review"}
          class="token-swap__review"
          aria-labelledby={"#{@id}-review-title"}
          hidden={!@review}
        >
          <header class="token-swap__review-head">
            <h3 id={"#{@id}-review-title"}>You’re swapping</h3>
            <Regent.Primitives.button
              type="button"
              variant="quiet"
              phx-click="close_review"
              phx-target={@myself}
              aria-label="Close"
              title="Close"
            >
              <Regent.Icons.icon name="x" class="close-icon" />
            </Regent.Primitives.button>
          </header>

          <%= if @review do %>
            <% rf = @prepared.facts %>
            <div class="token-swap__review-side">
              <p>
                <span class="token-swap__review-label">You pay</span><TokenDisplay.written
                  value={rf.pay}
                  unit={rf.sell_symbol}
                />
              </p>
              <img
                :if={@sell_img}
                src={StoredImage.sized(@sell_img, 96)}
                width="36"
                height="36"
                decoding="async"
                alt=""
              />
            </div>
            <Regent.Icons.icon name="arrow-down" class="token-swap__review-arrow" />
            <div class="token-swap__review-side">
              <p>
                <span class="token-swap__review-label">You get about</span><TokenDisplay.tokens
                  amount={rf.receive}
                  unit={rf.buy_symbol}
                />
              </p>
              <img
                :if={@buy_img}
                src={StoredImage.sized(@buy_img, 96)}
                width="36"
                height="36"
                decoding="async"
                alt=""
              />
            </div>
            <dl class="token-swap__review-facts">
              <div>
                <dt>Max slippage</dt><dd><span class="figure__value">{rf.protection}%</span></dd>
              </div>
              <div>
                <dt>Receive at least</dt><dd>
                  <TokenDisplay.tokens amount={rf.minimum} unit={rf.buy_symbol} />
                </dd>
              </div>
              <div>
                <dt>Already in the quote</dt><dd class="token-swap__review-fees">
                  <span :for={fee <- rf.fees}>{fee}</span>
                </dd>
              </div>
            </dl>
          <% end %>

          <p class="token-swap__review-rule"><span>Continue in your wallet</span></p>
          <ol class="token-swap__steps" role="list">
            <li
              :for={{step, idx} <- Enum.with_index(@steps, 1)}
              id={"#{@id}-review-#{step.name}"}
              phx-hook="MotionStep"
              data-step={step.name}
              data-state={step.state}
              data-current={@next_step && @next_step.name == step.name}
            >
              <.step_mark id={"#{@id}-review-#{step.name}-tick"} done={step.state == :done} />
              <span><TokenDisplay.marked
                text={step.label}
                tickers={[@prepared.facts.sell_symbol, @prepared.facts.buy_symbol]}
              /></span>
              <span class="token-swap__step-note">{step_note(step, idx, length(@steps), @next_step)}</span>
            </li>
          </ol>

          <.wallet_step {OnchainSteps.wallet_step_assigns(assigns, id: "#{@id}-review-sender", steps: @steps, next_step: @next_step, reverted: reverted(@steps))} />
          <.refusal_line id={"#{@id}-review-notice"} text={@press_note} />
        </section>
      </div>

      <p :if={!@currency} class="token-swap__rate" role="status">
        Swapping is not available for this token yet.
      </p>
    </div>
    """
  end

  defp currency(assigns) do
    ~H"""
    <span class="token-swap__currency" title={@symbol}>
      <img
        :if={@image}
        src={StoredImage.sized(@image, 96)}
        width="28"
        height="28"
        decoding="async"
        alt=""
      />
      <span>{@symbol}</span>
    </span>
    """
  end

  defp output(:unread), do: "No quote right now"
  defp output(amount) when is_binary(amount), do: TokenDisplay.short(amount)
  defp output(nil), do: "0"

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again close_review) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &followed/1,
      flow: :swap,
      on_close: &(&1 |> assign(notice: nil) |> closed())
    )
  end

  def handle_event("form-" <> rev, params, s) do
    if rev == Integer.to_string(s.assigns.revision),
      do: {:noreply, s |> entered(params) |> estimated()},
      else: {:noreply, s}
  end

  def handle_event("toggle_options", _, s),
    do: {:noreply, assign(s, options_open: !s.assigns.options_open)}

  def handle_event("close_options", _, s), do: {:noreply, assign(s, options_open: false)}

  def handle_event("reverse", _, s) do
    {:noreply,
     assign(s,
       direction: if(s.assigns.direction == :buy, do: :sell, else: :buy),
       amount: "",
       error: nil,
       estimate: nil,
       notice: nil,
       revision: s.assigns.revision + 1
     )}
  end

  def handle_event("review_swap", params, s), do: {:noreply, elem(reviewed(s, params), 1)}
  def handle_event("dismiss_swapped", _, s), do: {:noreply, assign(s, swapped: nil)}
  def handle_event(_, _, s), do: {:noreply, s}

  @impl true
  def handle_async(:estimate, {:ok, {asked, res}}, s) do
    if asked == asked(s),
      do:
        {:noreply,
         assign(s, estimate: if(match?({:ok, _}, res), do: elem(res, 1), else: :unread))},
      else: {:noreply, s}
  end

  def handle_async(:estimate, {:exit, _}, s), do: {:noreply, assign(s, estimate: :unread)}

  def handle_async(:balances, res, s),
    do: {:noreply, OnchainSteps.handle_wallet_read(res, s, :balances)}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, h}, res, s),
    do: {:noreply, swapped(s, h, OnchainSteps.receipt_logs(res))}

  defp reviewed(s, params) do
    s = entered(s, params)
    req = Map.take(s.assigns, [:launch, :direction, :amount, :protection])
    with {:ok, s} <- built(s, req, nil), do: {:ok, assign(s, swapped: nil, options_open: false)}
  end

  defp built(s, req, note) do
    case prepare(s, req) do
      {:ok, p} ->
        {steps, s} = OnchainSteps.with_approved(s, approves(s, req), p.steps)
        review = Review.new(s.assigns.id, s.assigns.signer, p.chain, steps)

        {:ok,
         s
         |> assign(prepared: p, request: req, notice: nil, press_note: note)
         |> OnchainSteps.put_review(review)
         |> OnchainSteps.refresh_later()}

      {:error, :no_signer} ->
        {:error,
         assign(s,
           notice:
             OnchainSteps.no_signer(s.assigns, @copy.authentication_required, "this network")
         )}

      {:error, err} ->
        {:error, assign(s, notice: OnchainSteps.refusal_copy(err, @copy))}
    end
  end

  defp approves(s, %{launch: l, direction: d, amount: a}),
    do: {s.assigns.signer, l.chain, l.auction.id, d, a}

  defp rebuilt(%{assigns: %{review: r, presses: ps}} = s, note) do
    if OnchainSteps.pending?(ps, r),
      do: OnchainSteps.refresh_later(s),
      else: elem(built(s, s.assigns.request, note), 1)
  end

  defp prepare(%{assigns: %{signer: nil}}, _), do: {:error, :no_signer}
  defp prepare(s, req), do: SwapActions.prepare(req, s.assigns.signer, OnchainSteps.opts(s))

  defp entered(s, p) do
    amt = p |> Map.get("amount", s.assigns.amount) |> OnchainSteps.limited()
    prot = p |> Map.get("protection", s.assigns.protection) |> OnchainSteps.limited()

    s
    |> assign(amount: amt, error: OnchainSteps.decimal_error(amt), notice: nil)
    |> protected(String.trim(prot))
  end

  defp protected(s, typed) do
    case SwapActions.protection(typed) do
      {:ok, bps} ->
        assign(s, protection: SwapActions.protection_percent(bps), protection_error: nil)

      {:error, _} ->
        assign(s,
          protection: typed,
          protection_error: @copy.protection_out_of_range,
          options_open: true
        )
    end
  end

  defp estimated(%{assigns: %{error: nil, amount: amt}} = s) when amt != "" do
    asked = asked(s)
    req = %{launch: s.assigns.launch, direction: asked.direction, amount: amt}

    s
    |> assign(estimate: nil)
    |> start_async(:estimate, fn -> {asked, SwapActions.estimate(req)} end)
  end

  defp estimated(s), do: assign(s, estimate: nil)
  defp estimate(%{} = e, f), do: Map.fetch!(e, f)
  defp estimate(:unread, :received), do: :unread
  defp estimate(_, _), do: nil
  defp asked(s), do: Map.take(s.assigns, [:direction, :amount, :revision])

  defp balanced(
         %{assigns: %{wallet: w, currency: c, launch: l, current_human_id: id, balances: b}} = s
       )
       when is_binary(w) and is_binary(c) do
    case Limits.spend(:wallet_read, {:human, id}) do
      :ok -> start_async(s, :balances, fn -> {w, SwapActions.balances(l, w)} end)
      :limited -> assign(s, balances: b || :unread)
    end
  end

  defp balanced(s), do: assign(s, balances: nil)
  defp confirmed(s, %{name: "swap"} = e), do: OnchainSteps.read_receipt(s, e)

  defp confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e),
    do: s |> OnchainSteps.approval_landed(e) |> rebuilt(nil)

  defp confirmed(s, e),
    do: if(OnchainSteps.asked_again?(s.assigns, e), do: rebuilt(s, nil), else: s)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = s, %{name: n, review: %{id: id}}),
    do: rebuilt(s, rebuilt_copy(n))

  defp step_reverted(s, _), do: s

  defp swapped(%{assigns: %{review: %{id: id}, prepared: p}} = s, h, logs) do
    case OnchainSteps.find_press(s.assigns.presses, h) do
      %{review: %{id: ^id, signer: sig}} ->
        send(self(), :reload_pool)

        s
        |> assign(
          amount: "",
          estimate: nil,
          notice: nil,
          swapped: logs && swap_result(s, p.context, sig, logs)
        )
        |> closed()
        |> balanced()

      _ ->
        s
    end
  end

  defp swapped(s, _, _), do: s

  defp swap_result(s, %{direction: dir} = ctx, sig, logs) do
    res = SwapActions.result(ctx, sig, logs)

    if dir == :buy,
      do: Map.put(res, "stake_href", purchased_stake_path(s.assigns.launch)),
      else: res
  end

  defp closed(s),
    do:
      s
      |> assign(prepared: nil, request: nil, press_note: nil, revision: s.assigns.revision + 1)
      |> OnchainSteps.put_review(nil)

  defp action(%{read_only?: true}), do: :closed
  defp action(%{authenticated: false}), do: :sign_in
  defp action(%{amount: a, error: nil}) when a != "", do: :review
  defp action(_), do: :enter_amount

  defp render_state(a) do
    steps = steps(a)
    buy? = a.direction == :buy
    form_id = "#{a.id}-form-#{a.revision}"
    {sell_side, buy_side} = if buy?, do: {:currency, :token}, else: {:token, :currency}
    {sell_sym, buy_sym} = if buy?, do: {a.currency, a.symbol}, else: {a.symbol, a.currency}

    %{
      steps: steps,
      next_step: if(a.review, do: OnchainSteps.next_step(steps)),
      form_id: form_id,
      inert?: not is_nil(a.review),
      sell_sym: sell_sym,
      buy_sym: buy_sym,
      sell_img: if(not buy?, do: a.image),
      buy_img: if(buy?, do: a.image),
      sell_bal: held(a.balances, sell_side),
      buy_bal: held(a.balances, buy_side),
      portions: portions(a.balances, sell_side),
      act: action(a),
      close_opts: close_options_js(a.options_open and is_nil(a.review), form_id, a.myself)
    }
  end

  defp close_options_js(true, form_id, target),
    do:
      JS.push("close_options", target: target)
      |> JS.focus(to: "##{form_id}:focus-within ##{form_id}-settings")

  defp close_options_js(false, _, _), do: nil

  defp purchased_stake_path(%{chain: :base, auction: a}) do
    case Regents.Autolaunch.get_public_token_by_auction(a.id, load: [:auction]) do
      {:ok, %{auction: a}} -> Paths.token_stake(a)
      _ -> nil
    end
  end

  defp purchased_stake_path(%{chain: :robinhood, auction: a}) do
    case Regents.Autolaunch.get_robinhood_auction(a.auction_address) do
      {:ok, %{token_address: t} = a} when is_binary(t) -> Paths.token_stake(a)
      _ -> nil
    end
  end

  defp held(%{} = bs, side), do: Map.fetch!(bs, side).shown
  defp held(_, _), do: nil

  defp portions(%{} = bs, side) do
    b = Map.fetch!(bs, side)

    for {l, p} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}],
        do: {l, SwapActions.portion(b, p)}
  end

  defp portions(_, _), do: []
  defp steps(%{review: nil}), do: []

  defp steps(%{review: r, prepared: p, presses: ps} = a) do
    Enum.map(r.steps, fn %{step: n} ->
      e = OnchainSteps.entry(ps, r, n)
      st = if OnchainSteps.approved?(a, n), do: :done, else: OnchainSteps.step_state(e)
      %{name: n, label: step_label(n, p), state: st, entry: e}
    end)
  end

  defp reverted(steps),
    do: with(%{name: n} <- Enum.find(steps, &(&1.state == :reverted)), do: reverted_copy(n))

  defp step_label("token_approval", p), do: "Approve #{p.facts.sell_symbol}"
  defp step_label("permit2_approval", p), do: "Allow #{p.facts.sell_symbol} for this swap"
  defp step_label("swap", _), do: "Confirm swap"

  defp reverted_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. The price may have moved: close this and review again."

  defp reverted_copy(_), do: "That step did not go through. Press again."

  defp rebuilt_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. This review now uses the current price: press again to send it."

  defp rebuilt_copy(a), do: reverted_copy(a)

  def entry_symbol(%{kind: :agent, chain_id: c, quote_token_symbol: "REGENT"}),
    do: if(base_chain?(c), do: "REGENT")

  def entry_symbol(%{kind: :stocks, chain_id: c, quote_token_address: a, quote_token_symbol: s})
      when is_binary(a) and a != "" and is_binary(s),
      do: if(base_chain?(c) and String.trim(s) != "", do: s)

  def entry_symbol(_), do: nil
  defp base_chain?(c), do: c in [8453, Regents.Autolaunch.Lab.chain_id()]
end
