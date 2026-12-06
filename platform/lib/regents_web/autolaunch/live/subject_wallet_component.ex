defmodule RegentsWeb.Autolaunch.SubjectWalletComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [step_state: 1]
  alias RegentChain.Review
  alias Regents.Autolaunch.{Lab, SubjectWalletActions}
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainSteps, TokenDisplay}

  @assets [
    %{id: "usdc", key: :usdc},
    %{id: "regent", key: :regent},
    %{id: "subject", key: :subject}
  ]
  @copy %{
    wallet_read_limited: "Balances could not be read just now. Try again in a minute.",
    chain_unavailable: "Base could not be read just now. Try again in a moment.",
    subject_unavailable: "This token could not be read just now.",
    subject_not_on_base: "This token is not on Base.",
    review_network_mismatch: "Payments for this token are not open on this site's network.",
    subject_splitter_unavailable: "This token is not sharing revenue yet.",
    subject_treasury_unavailable: "This token has no treasury yet.",
    canonical_receiver_unavailable: "This token has no payment address yet.",
    receiver_not_canonical: "This payment address is not the launch's own. Nothing was prepared.",
    splitter_treasury_mismatch: "This token's revenue split does not match its treasury.",
    amount_above_balance: "That is more than this wallet holds.",
    nothing_to_sweep: "There is nothing waiting at the payment address right now.",
    invalid_amount: "Enter an amount using this asset's decimal places.",
    unsupported_asset: "Choose one of the listed assets."
  }

  @impl true
  def mount(socket) do
    OnchainSteps.mount(socket, &take_account/2,
      signer: nil,
      mismatch: nil,
      prepared: nil,
      reviews: %{},
      state: nil,
      state_for: nil,
      asset: "usdc",
      amount: "",
      notice: nil,
      routed: nil,
      assets: @assets
    )
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, s),
    do: {:ok, s |> assign(assigns) |> OnchainSteps.adopt() |> followed() |> read_state()}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, steps: steps(assigns))

    ~H"""
    <section
      id={@id}
      class="subject-wallet rg-panel rg-panel--surface"
      phx-hook="OnchainSteps"
      aria-labelledby={@id <> "-title"}
    >
      <header class="subject-wallet-heading">
        <Regent.Structure.section_bar>
          <h2 class="rg-section-bar__label" id={@id <> "-title"}>Make a payment</h2>
        </Regent.Structure.section_bar>
        <p>
          Pay into <span class="ticker">{@symbol}</span>'s revenue split. Part goes to everyone staking
          <span class="ticker">{@symbol}</span>
          and the rest to its treasury. Your wallet confirms every step.
        </p>
      </header>

      <p class="subject-wallet-notice" role="status" hidden={!@notice}>{@notice}</p>

      <div :if={@state} class="subject-wallet-body">
        <dl class="subject-wallet-balances" hidden={!!@review}>
          <div>
            <dt>Wallet</dt><dd>
              <Regent.Primitives.address
                id={"#{@id}-wallet"}
                address={@state.signer}
                variant="compact"
              />
            </dd>
          </div>
          <div :for={asset <- @assets}>
            <dt>{asset_label(asset.key, @symbol)}</dt><dd>{@state.balances[asset.key]}</dd>
          </div>
        </dl>

        <form
          :if={@authenticated}
          id={"#{@id}-form"}
          hidden={!!@review}
          class="subject-wallet-choose"
          phx-change="subject_form_changed"
          phx-submit="review_subject_action"
          phx-target={@myself}
        >
          <div class="subject-wallet-field rg-field">
            <label for={"#{@id}-asset"}>Asset</label>
            <select id={"#{@id}-asset"} name="asset">
              <option :for={asset <- @assets} value={asset.id} selected={asset.id == @asset}>
                {asset_label(asset.key, @symbol)}
              </option>
            </select>
          </div>

          <div class="subject-wallet-field rg-field">
            <label for={"#{@id}-amount"}>Amount</label>
            <div class="subject-wallet-amount">
              <input
                id={"#{@id}-amount"}
                name="amount"
                value={@amount}
                inputmode="decimal"
                autocomplete="off"
                placeholder="0.0"
              />
              <Regent.Primitives.button
                type="button"
                phx-click={
                  JS.dispatch("autolaunch:fill",
                    to: "##{@id}-amount",
                    detail: %{value: maximum(@asset, @state)}
                  )
                }
                variant="secondary"
              >Max</Regent.Primitives.button>
            </div>
          </div>

          <p :if={@state.receiver} class="subject-wallet-hint">
            Payment address
            <Regent.Primitives.address
              id={"#{@id}-receiver"}
              address={@state.receiver.address}
              variant="compact"
            />
          </p>
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <Regent.Primitives.button
            class="subject-wallet-primary"
            type="submit"
            name="kind"
            value="pay"
            disabled={@amount == ""}
          >Review payment</Regent.Primitives.button>

          <div :if={@state.receiver} class="subject-wallet-waiting">
            <p class="subject-wallet-hint">
              Waiting at the payment address: {Map.get(@state.receiver.balances, asset_key(@asset))} {asset_label(
                asset_key(@asset),
                @symbol
              )}.
              Anyone can route it into the revenue split. You pay only the network fee, and nothing is sent to your wallet.
            </p>
            <Regent.Primitives.button type="submit" name="kind" value="sweep" variant="secondary">Route waiting {asset_label(
              asset_key(@asset),
              @symbol
            )}</Regent.Primitives.button>
          </div>
        </form>

        <section
          id={"#{@id}-review"}
          class="subject-wallet-review"
          aria-label="Payment review"
          hidden={!@review}
        >
          <%= if @review do %>
            <h3>{title(@prepared.facts.kind)}</h3>
            <dl>
              <div>
                <dt>You pay</dt><dd>
                  <TokenDisplay.written
                    value={@routed || @prepared.facts.amount}
                    unit={asset_label(@prepared.facts.asset, @symbol)}
                  />
                </dd>
              </div>
              <div>
                <dt>You get</dt><dd>Nothing back. This goes into the revenue split.</dd>
              </div>
              <div>
                <dt>Wallet</dt><dd>
                  <Regent.Primitives.address
                    id={"#{@id}-signer"}
                    address={@review.signer}
                    variant="compact"
                  />
                </dd>
              </div>
              <div>
                <dt>Network</dt><dd>{@review.chain.name}</dd>
              </div>
            </dl>
            <p class="subject-wallet-share" hidden={!!@routed}>
              <TokenDisplay.marked
                text={share_copy(@prepared.facts, @symbol)}
                tickers={[@symbol, "USDC", "REGENT"]}
              />
            </p>
            <p :if={@prepared.facts.kind == :sweep} class="subject-wallet-share">
              This pays the network fee to move that balance on. Nothing is sent to your wallet, and someone else routing it first can make this fail.
            </p>
          <% end %>

          <ol class="subject-wallet-steps" role="list" aria-label="Payment progress">
            <li :for={step <- @steps} data-step={step.name}>
              <span><TokenDisplay.marked text={step.label} tickers={[@symbol, "USDC", "REGENT"]} /></span>
              <.step_state state={OnchainSteps.chip(step)} />
              <span hidden={!step.entry}>
                <Regent.Primitives.address
                  :if={step.entry}
                  id={"#{@id}-#{step.name}-hash"}
                  address={step.entry.hash}
                  kind="tx"
                  chain={if Lab.test_chain?(), do: "test", else: "base"}
                />
              </span>
            </li>
          </ol>

          <p class="subject-wallet-settled" role="status" hidden={!@routed}>
            {@routed && @prepared &&
              "Routed #{@routed} #{asset_label(@prepared.facts.asset, @symbol)} into the revenue split."}
          </p>
          <p
            class="subject-wallet-settled"
            role="status"
            aria-live="polite"
            hidden={!progress_copy(@steps, @review)}
          >
            {progress_copy(@steps, @review)}
          </p>
          <p class="subject-wallet-notice" role="status" hidden={!@press_note}>{@press_note}</p>
          <SwapForm.wallet_step {OnchainSteps.wallet_step_assigns(assigns, next_step: OnchainSteps.next_step(@steps))} />
          <Regent.Primitives.button
            type="button"
            phx-click="cancel_subject_wallet_review"
            phx-target={@myself}
            variant="secondary"
            hidden={!cancellable?(@steps)}
          >Cancel</Regent.Primitives.button>
          <Regent.Primitives.button
            type="button"
            phx-click="clear_subject_wallet_action"
            phx-target={@myself}
            variant="secondary"
            hidden={!OnchainSteps.finished?(@steps)}
          >Make another payment</Regent.Primitives.button>
        </section>
      </div>

      <p :if={!@authenticated} class="subject-wallet-empty">
        <SwapForm.sign_in_button class="" label="Sign in to pay" />
      </p>
    </section>
    """
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &(&1 |> followed() |> read_state()),
      flow: :subject,
      network: Lab.network_name(Lab.chain_id())
    )
  end

  def handle_event("subject_form_changed", p, s),
    do:
      {:noreply,
       assign(s,
         amount: Map.get(p, "amount", s.assigns.amount),
         asset: Map.get(p, "asset", s.assigns.asset),
         notice: nil
       )}

  def handle_event("review_subject_action", p, s) do
    case %{"pay" => :pay, "sweep" => :sweep}[p["kind"]] do
      nil ->
        {:noreply, s}

      k ->
        {:noreply,
         review(s, k, %{
           "asset" => Map.get(p, "asset", s.assigns.asset),
           "amount" => Map.get(p, "amount", s.assigns.amount)
         })}
    end
  end

  def handle_event("cancel_subject_wallet_review", _, s), do: {:noreply, withdrawn(s)}

  def handle_event("clear_subject_wallet_action", _, s),
    do: {:noreply, s |> assign(amount: "", routed: nil) |> withdrawn() |> reread()}

  @impl true
  def handle_async(:state, {:ok, {w, res}}, s) do
    cond do
      w != OnchainSteps.shown_wallet(s.assigns) -> {:noreply, s}
      match?({:ok, _}, res) -> {:noreply, assign(s, state: elem(res, 1))}
      true -> {:noreply, assign(s, state: nil, notice: copy(OnchainSteps.refusal(elem(res, 1))))}
    end
  end

  def handle_async(:state, {:exit, _}, s),
    do: {:noreply, assign(s, notice: OnchainSteps.copy(:unavailable))}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, h}, res, s),
    do: {:noreply, routed(s, h, OnchainSteps.receipt_logs(res))}

  defp take_account(s, acct),
    do: OnchainSteps.take_account(s, acct, &(&1 |> followed() |> read_state()))

  defp followed(s) do
    %{presses: ps, review: r} = s.assigns
    sig = OnchainSteps.signer(s)
    s = s |> assign(signer: sig) |> OnchainSteps.assign_mismatch()
    if r && r.signer != sig && not OnchainSteps.started?(ps, r), do: withdrawn(s), else: s
  end

  defp read_state(s) do
    w = OnchainSteps.shown_wallet(s.assigns)

    cond do
      is_nil(w) -> assign(s, state: nil, state_for: nil)
      w == s.assigns.state_for -> s
      true -> start_state(s, w)
    end
  end

  defp reread(s), do: if(w = OnchainSteps.shown_wallet(s.assigns), do: start_state(s, w), else: s)

  defp start_state(s, w) do
    aid = s.assigns.auction_id

    case Limits.spend(:wallet_read, reader(s.assigns)) do
      :ok ->
        s
        |> assign(state_for: w)
        |> start_async(:state, fn -> {w, SubjectWalletActions.wallet_state(aid, w)} end)

      :limited when is_nil(s.assigns.state) ->
        assign(s, notice: copy(:wallet_read_limited))

      :limited ->
        s
    end
  end

  defp reader(%{current_human_id: id}) when is_integer(id), do: {:human, id}
  defp reader(%{client_key: k}), do: {:client, k}

  defp review(%{assigns: %{signer: nil}} = s, _, _),
    do:
      assign(s,
        notice:
          OnchainSteps.no_signer(s.assigns, OnchainSteps.copy(:authentication_required), nil)
      )

  defp review(%{assigns: %{signer: sig}} = s, k, p) do
    case SubjectWalletActions.prepare(s.assigns.auction_id, sig, k, p, OnchainSteps.opts(s)) do
      {:ok, prep} ->
        review = Review.new(s.assigns.id, sig, prep.chain, prep.steps)

        s
        |> assign(routed: nil, notice: nil, press_note: nil)
        |> OnchainSteps.track_review(review, prep)

      {:error, err} ->
        assign(s, notice: copy(OnchainSteps.refusal(err)))
    end
  end

  defp withdrawn(s), do: s |> assign(prepared: nil) |> OnchainSteps.put_review(nil)
  defp confirmed(s, %{name: "action"} = e), do: OnchainSteps.read_receipt(s, e)
  defp confirmed(s, _), do: s

  defp step_reverted(%{assigns: %{prepared: %{facts: f}}} = s, %{name: n} = e) do
    note = reverted_copy(n)
    p = %{"asset" => asset_id(f.asset), "amount" => f.amount}

    OnchainSteps.rebuild_reverted(
      s,
      e,
      note,
      &(&1 |> withdrawn() |> review(f.kind, p) |> OnchainSteps.rebuilt(note))
    )
  end

  defp step_reverted(s, _), do: s

  defp routed(s, h, logs) do
    with %{review: %{id: id}} <- OnchainSteps.find_press(s.assigns.presses, h),
         %{facts: f} <- Map.get(s.assigns.reviews, id) do
      s |> assign(routed: logs && SubjectWalletActions.result(f, logs)) |> reread()
    else
      _ -> s
    end
  end

  defp steps(%{review: %{} = r, prepared: p, presses: ps, symbol: sym}),
    do: Enum.map(r.steps, &OnchainSteps.step(ps, r, &1.step, step_label(&1.step, p.facts, sym)))

  defp steps(_), do: []
  defp cancellable?([]), do: false

  defp cancellable?(steps),
    do:
      not OnchainSteps.finished?(steps) and not Enum.any?(steps, &(&1.state in [:sent, :stalled]))

  defp progress_copy(steps, r),
    do:
      OnchainSteps.step_progress(
        steps,
        r && r.chain.name,
        &if(&1.name == "approval",
          do: "Allowing the spend…",
          else: "Paying into the revenue split…"
        )
      )

  defp reverted_copy("approval"),
    do: "That approval did not go through. Only the network fee was spent."

  defp reverted_copy(_),
    do: "That did not go through, so nothing moved. Only the network fee was spent."

  defp step_label("approval", f, sym), do: "Allow #{asset_label(f.asset, sym)} to be spent"
  defp step_label("action", f, _), do: title(f.kind)
  defp title(:pay), do: "Pay"
  defp title(:sweep), do: "Route the waiting balance"

  defp share_copy(
         %{allocation: %{gross: g, skim: s, net: n, stakers: st, treasury: tr}, asset: a},
         sym
       ) do
    sh = &"#{SubjectWalletActions.units(&1, a)} #{asset_label(a, sym)}"

    "Of this #{sh.(g)}, #{sh.(s)} goes to the protocol. As things stand right now, the remaining #{sh.(n)} divides into #{sh.(st)} for everyone staking #{sym} and #{sh.(tr)} for its treasury. If staking changes before this goes through, those last two amounts change with it."
  end

  defp asset_key(id), do: Enum.find_value(@assets, &(&1.id == id && &1.key))
  defp asset_id(k), do: Enum.find_value(@assets, &(&1.key == k && &1.id))
  defp asset_label(:subject, sym), do: sym
  defp asset_label(:usdc, _), do: "USDC"
  defp asset_label(:regent, _), do: "REGENT"
  defp maximum(a, %{balances: b}), do: Map.get(b, asset_key(a), "")
  defp maximum(_, _), do: ""

  defp copy(r)
       when r in [
              :subject_not_found,
              :subject_token_unavailable,
              :subject_wallet_preparation_unavailable
            ],
       do: "Payments are not open on this token yet."

  defp copy(r)
       when r in [:splitter_subject_mismatch, :splitter_usdc_mismatch, :splitter_regent_mismatch],
       do: "This token's revenue split does not match it."

  defp copy(r)
       when r in [
              :receiver_splitter_mismatch,
              :receiver_subject_mismatch,
              :receiver_usdc_mismatch,
              :receiver_regent_mismatch,
              :receiver_treasury_mismatch
            ],
       do: "This payment address does not belong to this token."

  defp copy(r), do: OnchainSteps.copy(r, Map.merge(OnchainSteps.press_copy(), @copy))
end
