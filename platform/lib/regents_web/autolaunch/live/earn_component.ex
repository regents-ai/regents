defmodule RegentsWeb.Autolaunch.EarnComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Amount, Answer, Catalog, SharedTerms}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps}

  @approvals ~w(usdc_approval asset_approval)
  @blocked_copy %{
    market_inactive: "This market is closed",
    market_paused: "This market is paused",
    market_frozen: "This market takes no deposits right now",
    over_supply_cap: "More than the market takes right now",
    over_balance: "More than your balance",
    not_available_now: "Not that much is available to withdraw right now"
  }

  @impl true
  def mount(socket) do
    {:ok, socket} =
      OnchainSteps.mount(socket, &take_account/2,
        text: "",
        max: false,
        from_native_eth: false,
        quote: nil,
        quoted_for: nil,
        refusal: nil,
        held: nil,
        held_for: nil,
        held_reads: 0
      )

    {:ok, OnchainCalls.init(socket)}
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{recheck_onchain_calls: cid}, s), do: {:ok, OnchainCalls.recheck(s, cid)}

  def update(assigns, socket) do
    changed? =
      socket.assigns[:kind] not in [nil, assigns.kind] or
        socket.assigns[:product] not in [nil, assigns.product]

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: false)
      |> then(
        &if(changed?,
          do:
            OnchainSteps.close_review(&1,
              text: "",
              max: false,
              from_native_eth: false,
              notice: nil
            ),
          else: &1
        )
      )

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
  def handle_event("onchain_atomic", p, s), do: {:noreply, OnchainCalls.atomic(s, p)}

  def handle_event("calls_sent", p, s),
    do: {:noreply, s |> OnchainCalls.sent(p, %{status_only: true}) |> assign(notice: nil)}

  def handle_event("calls_landed", p, s), do: {:noreply, OnchainCalls.landed(s, p)}

  def handle_event("calls_failed", p, s),
    do:
      {:noreply,
       s
       |> OnchainCalls.failed(p)
       |> assign(press_note: "That bundled action did not go through. Nothing was sent.")}

  def handle_event("calls_unconfirmed", p, s),
    do:
      {:noreply,
       s
       |> OnchainCalls.unconfirmed(p)
       |> assign(press_note: "Your wallet may have sent this bundle. Check your wallet activity.")}

  def handle_event("check_again", %{"hash" => h} = p, s) do
    if OnchainCalls.follows?(s.assigns.batches, h) do
      {:noreply, OnchainCalls.check_again(s, h)}
    else
      OnchainSteps.step_event("check_again", p, s,
        on_active: &sync/1,
        sent_if_new: true,
        clear_notice: true,
        stalled_only: true,
        flow: :earn,
        network: Catalog.chain_name(s.assigns.product)
      )
    end
  end

  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again close_review) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &sync/1,
      sent_if_new: true,
      clear_notice: true,
      stalled_only: true,
      flow: :earn,
      network: Catalog.chain_name(s.assigns.product)
    )
  end

  def handle_event("refresh_funds", _, s),
    do: {:noreply, s |> update(:held_reads, &(&1 + 1)) |> sync()}

  def handle_event("change", p, s),
    do: {:noreply, s |> typed(p["amount"]) |> assign(notice: nil) |> sync()}

  def handle_event("max", _, %{assigns: %{kind: k, held: %{} = h, decimals: d}} = s),
    do:
      {:noreply,
       assign(s,
         text: Amount.text(if(k == :deposit, do: h.usdc, else: h.balance), d),
         max: k == :withdraw
       )
       |> sync()}

  def handle_event("max", _, s), do: {:noreply, s}

  def handle_event("toggle_native_eth", _, s) do
    if native_eth_eligible?(s.assigns) do
      {:noreply,
       s
       |> assign(from_native_eth: not s.assigns.from_native_eth, max: false, notice: nil)
       |> sync()}
    else
      {:noreply, s}
    end
  end

  def handle_event("review", p, s) do
    s = if is_map_key(p, "amount"), do: typed(s, p["amount"]), else: s
    {:noreply, reviewed(s)}
  end

  @impl true
  def handle_async(
        :quote,
        {:ok, {{{:ok, req}, sig, _, _} = key, res}},
        %{assigns: %{quoted_for: key}} = s
      ),
      do: {:noreply, OnchainSteps.apply_quote(s, req, sig, res)}

  def handle_async(:quote, {:ok, _}, s), do: {:noreply, s}
  def handle_async(:quote, {:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}

  def handle_async(:quote, {:exit, _}, s),
    do: {:noreply, assign(s, quote: nil, refusal: :chain_unavailable)}

  def handle_async(:held, {:ok, {key, held}}, s),
    do: {:noreply, if(key == s.assigns.held_for, do: assign(s, held: held), else: s)}

  def handle_async(:held, {:exit, _}, s), do: {:noreply, s}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:onchain_calls, cid}, res, s),
    do: {:noreply, OnchainCalls.checked(s, cid, res, &batch_confirmed/2, &step_reverted/2)}

  defp typed(s, t) when is_binary(t),
    do: if(t == s.assigns.text, do: s, else: assign(s, text: t, max: false))

  defp typed(s, _), do: s

  defp sync(s) do
    signer = OnchainSteps.direct_signer(s)
    %{reads: reads, held_reads: hreads} = s.assigns

    s
    |> follow(signer)
    |> preview({request(s.assigns), signer, reads, hreads})
    |> OnchainSteps.assign_mismatch()
    |> read_held()
  end

  defp preview(%{assigns: %{quoted_for: key}} = s, key), do: s

  defp preview(s, {req, sig, _, _} = key) do
    s = s |> cancel_async(:quote) |> assign(quoted_for: key, quote: nil, refusal: nil)

    case req do
      {:ok, req} when is_binary(sig) ->
        actor = OnchainSteps.direct_actor(s)
        start_async(s, :quote, fn -> {key, prepare(actor, req, sig)} end)

      _ ->
        s
    end
  end

  defp follow(%{assigns: %{wallet: sig}} = s, sig), do: s
  defp follow(%{assigns: %{wallet: nil}} = s, sig), do: assign(s, wallet: sig)

  defp follow(s, sig),
    do: OnchainSteps.close_review(s, wallet: sig, text: "", max: false, notice: nil)

  defp read_held(%{assigns: a} = s) do
    w = OnchainSteps.direct_wallet(a)
    key = {w, a.held_reads, a.reads}
    %{product: p} = a
    actor = OnchainSteps.direct_actor(s)

    cond do
      key == a.held_for ->
        s

      is_nil(w) ->
        s |> cancel_async(:held) |> assign(held_for: key, held: nil)

      true ->
        s
        |> assign(held_for: key, held: if(match?({^w, _, _}, a.held_for), do: a.held))
        |> cancel_async(:held)
        |> start_async(:held, fn -> {key, held(p.id, actor, w)} end)
    end
  end

  defp held(prod, actor, w) do
    case Earn.read_earn_position(prod, %{wallet: w}, actor: actor) do
      {:ok, %{holding: h}} -> h
      _ -> nil
    end
  end

  defp reviewed(s) do
    %{product: prod, decimals: dec, from_native_eth: from_eth?} = s.assigns
    actor = OnchainSteps.direct_actor(s)

    OnchainSteps.open_quoted_review(s,
      signer_fn: &OnchainSteps.direct_signer/1,
      request: &request/1,
      prepare: &prepare(actor, &1, &2),
      network: Catalog.chain_name(prod),
      invalid: &(entry_words(&1, prod, dec) || "Enter an amount above zero."),
      blocked: &blocked_words(&1, prod, from_eth?),
      refused: &refusal_words(&1, prod)
    )
  end

  defp confirmed(s, %{review: %{id: id}, name: n, hash: h}) do
    SharedTerms.changed(s.assigns.product.id, h)
    OnchainSteps.land_step(s, id, n, &base_steps/1, &finished/1)
  end

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}, hash: h}) do
    SharedTerms.changed(s.assigns.product.id, h)
    finished(s)
  end

  defp batch_confirmed(s, _), do: s

  defp step_reverted(s, e),
    do:
      OnchainSteps.reverted_rebuild(
        s,
        e,
        "The step did not go through and nothing moved.",
        &OnchainSteps.close_review/1,
        &reviewed/1
      )

  defp finished(%{assigns: %{reviewed: p, decimals: d}} = s) do
    title = if p.kind == :deposit, do: "Deposited", else: "Withdrawn"
    send(self(), {:earn_done, %{title: title, lines: [done_line(p, d)]}})
    OnchainSteps.close_review(s, text: "", max: false)
  end

  defp prepare(actor, req, sig) do
    Earn.prepare_earn_steps(
      req.product,
      req.kind,
      req |> Map.drop([:product, :kind]) |> Map.put(:signer, sig),
      actor: actor
    )
    |> OnchainSteps.unwrap_prepare(&Earn.reason/1)
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync/1)

  defp request(%{kind: :withdraw, max: true, product: p}),
    do: {:ok, %{product: p.id, kind: :withdraw, everything: true}}

  defp request(%{kind: k, text: t, decimals: d, product: p} = a) do
    case Amount.entry(t, d) do
      {:valid, u} ->
        req = %{product: p.id, kind: k, amount: u}

        if k == :deposit and a[:from_native_eth] == true and native_eth_eligible?(a),
          do: {:ok, Map.put(req, :from_native_eth, true)},
          else: {:ok, req}

      :empty ->
        {:error, :empty}

      {:invalid, r} ->
        {:error, {:invalid, r}}
    end
  end

  defp native_eth_eligible?(%{kind: :deposit, product: %{chain_id: 8453, asset: "WETH"}}),
    do: true

  defp native_eth_eligible?(_), do: false

  @impl true
  def render(assigns) do
    prep = OnchainSteps.current_quote(assigns, request(assigns), &OnchainSteps.direct_signer/1)
    entry = if assigns.max, do: :empty, else: Amount.entry(assigns.text, assigns.decimals)
    {steps, bundle?} = display_steps(assigns)
    native_eth_eligible? = native_eth_eligible?(assigns)
    using_eth? = native_eth_eligible? and assigns.from_native_eth

    next =
      if assigns.review do
        OnchainSteps.next_step(if(bundle?, do: Enum.take(steps, -1), else: steps))
      end

    assigns =
      assign(assigns,
        native_eth_eligible?: native_eth_eligible?,
        using_eth?: using_eth?,
        blocked: prep && prep.blocked && blocked_words(prep.blocked, assigns.product, using_eth?),
        refused: assigns.refusal && refusal_words(assigns.refusal, assigns.product),
        entry_problem: entry_words(entry, assigns.product, assigns.decimals),
        steps: steps,
        bundle?: bundle?,
        next_step: next
      )

    ~H"""
    <section
      id={@id}
      class="earn-panel"
      phx-hook="OnchainSteps"
      data-onchain-bundle
      data-refresh-funds
    >
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="earn-panel__body" inert={!is_nil(@review)}>
          <dl
            :if={@linked not in [nil, []] or @active != nil}
            id={"#{@id}-balance"}
            class="earn-panel__balance"
          >
            <div :for={{label, key} <- [{"Balance", :balance}, {"Wallet", :usdc}]}>
              <dt>{label}</dt><dd>
                {(@held && amount(Map.fetch!(@held, key), @decimals, @product.asset)) || "—"}
              </dd>
            </div>
          </dl>
          <p :if={@held && @held.position == :none} class="earn-panel__muted">
            No balance yet. Deposit {@product.asset} to start earning.
          </p>
          <p :if={@linked == nil and @active == nil} class="earn-panel__muted">
            Connect a wallet or sign in to see your balance and deposit.
          </p>

          <form
            id={"#{@id}-form"}
            class="earn-panel__form"
            phx-change="change"
            phx-submit="review"
            phx-target={@myself}
          >
            <div class="rg-field">
              <label for={"#{@id}-amount"}>Amount</label>
              <span class="earn-panel__input">
                <SwapForm.decimal_input
                  id={"#{@id}-amount"}
                  name="amount"
                  type="text"
                  value={@text}
                  maxlength="32"
                  phx-debounce="300"
                  placeholder="0"
                  aria-describedby={"#{@id}-entry"}
                />
                <span aria-hidden="true">{if @using_eth?, do: "ETH", else: @product.asset}</span>
                <button
                  :if={@held && !@using_eth?}
                  id={"#{@id}-max"}
                  type="button"
                  class="earn-panel__max"
                  phx-click="max"
                  phx-target={@myself}
                  aria-pressed={to_string(@max)}
                >Max</button>
              </span>
            </div>
            <button
              :if={@native_eth_eligible?}
              id={"#{@id}-native-eth"}
              type="button"
              class="earn-panel__toggle"
              phx-click="toggle_native_eth"
              phx-target={@myself}
              aria-pressed={to_string(@from_native_eth)}
            >
              {if @from_native_eth,
                do: "Paying with native ETH (wraps to WETH)",
                else: "Pay with native ETH instead of WETH"}
            </button>
            <p :if={@max} class="earn-panel__muted">
              Withdraws your whole balance as it stands when the step lands, interest included.
            </p>
            <p id={"#{@id}-entry"} class="earn-panel__problem" role="status">{@entry_problem}</p>
            <p :if={@refused} class="earn-panel__problem" role="alert">{@refused}</p>
            <SwapForm.glint_button
              :if={@linked not in [nil, []] or @active != nil}
              id={"#{@id}-review"}
              type="submit"
              disabled={@blocked != nil}
              aria-describedby={@blocked && "#{@id}-why"}
            >{action_label(@kind)}</SwapForm.glint_button>
            <SwapForm.connect_wallet_button
              :if={@linked in [nil, []] and @active == nil}
              label="Connect wallet"
            />
            <p id={"#{@id}-why"} class="earn-panel__reason">{@blocked}</p>
            <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
            <SwapForm.refusal_line id={"#{@id}-notice"} text={@notice && is_nil(@review) && @notice} />
          </form>
        </div>

        <SwapForm.review_panel {OnchainSteps.review_assigns(assigns, title: @reviewed && action_label(@reviewed.kind), facts: (@reviewed && facts(@reviewed, @decimals)) || [], bundle: @bundle?)} />
      </div>

      <SwapForm.lost_note class="earn-panel__problem" />
    </section>
    """
  end

  def amount(u, d, a), do: RegentFormat.token_amount(u, d) <> " " <> a
  defp exact(u, d, a), do: Amount.text(u, d) <> " " <> a

  defp facts(%{kind: :deposit} = p, d) do
    amt =
      if Map.get(p, :from_native_eth) == true,
        do: "#{Amount.text(p.units, d)} ETH → WETH",
        else: exact(p.units, d, p.product.asset)

    [
      ["Amount", amt],
      ["Market", p.product.market],
      [
        "Rate",
        "#{Answer.yearly_percent(p.terms.rate)}% a year at today's rate, before compounding. It changes."
      ]
    ]
  end

  defp facts(%{kind: :withdraw} = p, d) do
    amt =
      if p.withdrawal == :everything,
        do: "All, #{exact(p.units, d, p.product.asset)} now",
        else: exact(p.units, d, p.product.asset)

    [["Amount", amt], ["Market", p.product.market], ["To", "This wallet"]]
  end

  defp done_line(%{kind: :deposit} = p, d),
    do: "#{exact(p.units, d, p.product.asset)} is earning in #{p.product.market}."

  defp done_line(%{kind: :withdraw, withdrawal: :everything}, _),
    do: "Your whole balance is back in your wallet."

  defp done_line(%{kind: :withdraw} = p, d),
    do: "#{exact(p.units, d, p.product.asset)} is back in your wallet."

  defp base_steps(a), do: OnchainSteps.tracked_steps(a, @approvals, &step_label(&1, a.product))

  defp bundle?(a, [_, _ | _] = steps) do
    OnchainCalls.offered?(a) and
      (Enum.all?(steps, &(&1.state != :done)) or
         not is_nil(OnchainCalls.newest(a.batches, a.review)))
  end

  defp bundle?(_, _), do: false

  defp display_steps(a) do
    raw = base_steps(a)

    if bundle?(a, raw) do
      batch = OnchainCalls.newest(a.batches, a.review)
      state = OnchainCalls.state(batch)
      {Enum.map(raw, &%{&1 | state: state, entry: batch}), true}
    else
      {raw, false}
    end
  end

  defp step_label(n, p) when n in @approvals, do: "Approve #{p.asset}"
  defp step_label("wrap_eth", _), do: "Wrap ETH → WETH"
  defp step_label("supply", _), do: "Confirm deposit"
  defp step_label("withdraw", _), do: "Confirm withdrawal"
  defp action_label(:deposit), do: "Deposit"
  defp action_label(:withdraw), do: "Withdraw"

  defp entry_words({:invalid, :not_a_number}, _, _),
    do: "Enter a number, with a dot for decimals (1.5)."

  defp entry_words({:invalid, :too_precise}, p, d), do: "#{p.asset} goes to #{d} decimal places."
  defp entry_words({:invalid, :zero}, _, _), do: "Enter an amount above zero."
  defp entry_words({:invalid, :too_large}, _, _), do: "That amount is too large."
  defp entry_words(_, _, _), do: nil
  defp blocked_words(:not_enough_usdc, _p, true), do: "Not enough ETH on Base"

  defp blocked_words(:not_enough_usdc, p, _),
    do: "Not enough #{p.asset} on #{Catalog.chain_name(p)}"

  defp blocked_words(r, _, _), do: Map.fetch!(@blocked_copy, r)
  defp refusal_words(:wrong_signer, _), do: "Use one of your account's own wallets."
  defp refusal_words(:authentication_required, _), do: "Sign in again to use your wallet here."

  defp refusal_words(:earn_unavailable, _),
    do: "Earn is not available right now. Try again later."

  defp refusal_words(r, p) do
    c = Catalog.chain_name(p)

    %{
      chain_unavailable: "We couldn't reach #{c} just now. Try again in a moment.",
      invalid_chain_response: "#{c} sent an answer we couldn't read. Try again in a moment.",
      invalid_block_header: "#{c} sent a block we couldn't read. Try again in a moment.",
      wrong_chain: "Our connection to #{c} answered for another network. Try again in a moment."
    }
    |> Map.fetch!(r)
  end
end
