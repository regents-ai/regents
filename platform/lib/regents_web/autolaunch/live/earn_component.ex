defmodule RegentsWeb.Autolaunch.EarnComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.JS
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Amount, Answer, Catalog, SharedTerms}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, SwapForm}
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}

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
    OnchainSteps.mount(socket, &take_account/2,
      text: "",
      max: false,
      quote: nil,
      quoted_for: nil,
      refusal: nil,
      reviewed: nil,
      landed: MapSet.new(),
      openings: 0,
      notice: nil,
      mismatch: nil,
      wallet: nil,
      held: nil,
      held_for: nil,
      held_reads: 0
    )
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, socket) do
    changed? = socket.assigns[:kind] not in [nil, assigns.kind]

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> then(
        &if(changed?,
          do: OnchainSteps.close_review(&1, text: "", max: false, notice: nil),
          else: &1
        )
      )

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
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

  def handle_event("max", _, %{assigns: %{kind: :deposit, held: %{usdc: u}, decimals: d}} = s),
    do: {:noreply, s |> assign(text: Amount.text(u, d), max: false) |> sync()}

  def handle_event(
        "max",
        _,
        %{assigns: %{kind: :withdraw, held: %{balance: b}, decimals: d}} = s
      ),
      do: {:noreply, s |> assign(text: Amount.text(b, d), max: true) |> sync()}

  def handle_event("max", _, s), do: {:noreply, s}

  def handle_event("review", p, s) do
    if Regents.Autolaunch.Prelaunch.read_only?() do
      {:noreply, assign(s, read_only?: true, notice: "Autolaunch opens soon.")}
    else
      s = if is_map_key(p, "amount"), do: typed(s, p["amount"]), else: s
      {:noreply, reviewed(s)}
    end
  end

  @impl true
  def handle_async(
        :quote,
        {:ok, {{{:ok, req}, sig, _, _} = key, res}},
        %{assigns: %{quoted_for: key}} = s
      ) do
    case res do
      {:ok, p} -> {:noreply, assign(s, quote: {req, sig, p}, refusal: nil)}
      {:error, r} -> {:noreply, assign(s, quote: nil, refusal: r)}
    end
  end

  def handle_async(:quote, {:ok, _}, s), do: {:noreply, s}
  def handle_async(:quote, {:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}

  def handle_async(:quote, {:exit, _}, s),
    do: {:noreply, assign(s, quote: nil, refusal: :chain_unavailable)}

  def handle_async(:held, {:ok, {key, held}}, s),
    do: {:noreply, if(key == s.assigns.held_for, do: assign(s, held: held), else: s)}

  def handle_async(:held, {:exit, _}, s), do: {:noreply, s}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  defp typed(s, t) when is_binary(t),
    do: if(t == s.assigns.text, do: s, else: assign(s, text: t, max: false))

  defp typed(s, _), do: s

  defp sync(s) do
    signer = OnchainSteps.signer(s)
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
        id = s.assigns.current_human_id
        start_async(s, :quote, fn -> {key, prepare(id, req, sig)} end)

      _ ->
        s
    end
  end

  defp follow(%{assigns: %{wallet: sig}} = s, sig), do: s
  defp follow(%{assigns: %{wallet: nil}} = s, sig), do: assign(s, wallet: sig)

  defp follow(s, sig),
    do: OnchainSteps.close_review(s, wallet: sig, text: "", max: false, notice: nil)

  defp read_held(%{assigns: a} = s) do
    w = OnchainSteps.linked_wallet(a)
    key = {w, a.held_reads, a.reads}
    %{product: p, current_human_id: id} = a

    cond do
      key == a.held_for ->
        s

      is_nil(w) ->
        s |> cancel_async(:held) |> assign(held_for: key, held: nil)

      true ->
        s
        |> assign(held_for: key, held: if(match?({^w, _, _}, a.held_for), do: a.held))
        |> cancel_async(:held)
        |> start_async(:held, fn -> {key, held(p.id, id, w)} end)
    end
  end

  defp held(prod, id, w) do
    case Earn.read_earn_position(prod, %{wallet: w}, actor: %Human{human_account_id: id}) do
      {:ok, %{holding: h}} -> h
      _ -> nil
    end
  end

  defp reviewed(s) do
    case {OnchainSteps.signer(s), request(s.assigns)} do
      {nil, _} ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Sign in to use your wallet here.",
              Catalog.chain_name(s.assigns.product)
            )
        )

      {_, {:error, e}} ->
        assign(s,
          notice:
            entry_words(e, s.assigns.product, s.assigns.decimals) || "Enter an amount above zero."
        )

      {sig, {:ok, req}} ->
        open_review(s, sig, req)
    end
  end

  defp open_review(s, sig, req) do
    case prepare(s.assigns.current_human_id, req, sig) do
      {:ok, %{blocked: nil} = p} ->
        OnchainSteps.start_review(s, sig, p, quote: {req, sig, p})

      {:ok, p} ->
        assign(s,
          quote: {req, sig, p},
          notice: blocked_words(p.blocked, s.assigns.product) <> "."
        )

      {:error, r} ->
        assign(s, notice: refusal_words(r, s.assigns.product))
    end
  end

  defp confirmed(s, %{review: %{id: id}, name: n, hash: h}) do
    SharedTerms.changed(s.assigns.product.id, h)
    OnchainSteps.land_step(s, id, n, &steps/1, &finished/1)
  end

  defp step_reverted(s, e) do
    note = "The step did not go through and nothing moved."

    OnchainSteps.rebuild_reverted(
      s,
      e,
      note,
      &(&1 |> OnchainSteps.close_review() |> reviewed() |> OnchainSteps.rebuilt(note))
    )
  end

  defp finished(%{assigns: %{reviewed: p, decimals: d}} = s) do
    send(self(), {:earn_done, %{kind: p.kind, lines: [done_line(p, d)]}})
    OnchainSteps.close_review(s, text: "", max: false)
  end

  defp prepare(id, req, sig) do
    case Earn.prepare_earn_steps(
           req.product,
           req.kind,
           req |> Map.drop([:product, :kind]) |> Map.put(:signer, sig),
           actor: %Human{human_account_id: id}
         ) do
      {:ok, p} -> {:ok, p}
      {:error, err} -> {:error, Earn.reason(err)}
    end
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync/1)

  defp request(%{kind: :withdraw, max: true, product: p}),
    do: {:ok, %{product: p.id, kind: :withdraw, everything: true}}

  defp request(%{kind: k, text: t, decimals: d, product: p}) do
    case Amount.entry(t, d) do
      {:valid, u} -> {:ok, %{product: p.id, kind: k, amount: u}}
      :empty -> {:error, :empty}
      {:invalid, r} -> {:error, {:invalid, r}}
    end
  end

  @impl true
  def render(assigns) do
    prep = OnchainSteps.current_quote(assigns, request(assigns))
    entry = if assigns.max, do: :empty, else: Amount.entry(assigns.text, assigns.decimals)
    steps = steps(assigns)

    assigns =
      assign(assigns,
        blocked: prep && prep.blocked && blocked_words(prep.blocked, assigns.product),
        refused: assigns.refusal && refusal_words(assigns.refusal, assigns.product),
        entry_problem: entry_words(entry, assigns.product, assigns.decimals),
        steps: steps,
        next_step: if(assigns.review, do: OnchainSteps.next_step(steps))
      )

    ~H"""
    <section id={@id} class="earn-panel" phx-hook="OnchainSteps" data-refresh-funds>
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="earn-panel__body" inert={!is_nil(@review)}>
          <dl :if={@linked != nil} id={"#{@id}-balance"} class="earn-panel__balance">
            <div>
              <dt>Balance</dt><dd>
                {(@held && amount(@held.balance, @decimals, @product.asset)) || "—"}
              </dd>
            </div>
            <div>
              <dt>Wallet</dt><dd>
                {(@held && amount(@held.usdc, @decimals, @product.asset)) || "—"}
              </dd>
            </div>
          </dl>
          <p :if={@held && @held.position == :none} class="earn-panel__muted">
            No balance yet. Deposit {@product.asset} to start earning.
          </p>
          <p :if={@linked == nil} class="earn-panel__muted">
            Sign in to see your balance and deposit.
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
                <input
                  id={"#{@id}-amount"}
                  name="amount"
                  type="text"
                  value={@text}
                  inputmode="decimal"
                  maxlength="32"
                  phx-debounce="300"
                  autocomplete="off"
                  spellcheck="false"
                  placeholder="0"
                  aria-describedby={"#{@id}-entry"}
                />
                <span aria-hidden="true">{@product.asset}</span>
                <button
                  :if={@held}
                  id={"#{@id}-max"}
                  type="button"
                  class="earn-panel__max"
                  phx-click="max"
                  phx-target={@myself}
                  aria-pressed={to_string(@max)}
                >Max</button>
              </span>
            </div>
            <p :if={@max} class="earn-panel__muted">
              Withdraws your whole balance as it stands when the step lands, interest included.
            </p>
            <p id={"#{@id}-entry"} class="earn-panel__problem" role="status">{@entry_problem}</p>
            <p :if={@refused} class="earn-panel__problem" role="alert">{@refused}</p>
            <SwapForm.idle_button :if={@read_only?} label={"#{action_label(@kind)} opens soon"} />
            <SwapForm.glint_button
              :if={!@read_only? and @linked != nil}
              id={"#{@id}-review"}
              type="submit"
              disabled={@blocked != nil}
              aria-describedby={@blocked && "#{@id}-why"}
            >{action_label(@kind)}</SwapForm.glint_button>
            <SwapForm.sign_in_button :if={!@read_only? and @linked == nil} />
            <p id={"#{@id}-why"} class="earn-panel__reason">{@blocked}</p>
            <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
            <SwapForm.refusal_line id={"#{@id}-notice"} text={@notice && is_nil(@review) && @notice} />
          </form>
        </div>

        <StakeComponent.stake_review {OnchainSteps.review_assigns(assigns, title: @reviewed && action_label(@reviewed.kind), facts: (@reviewed && facts(@reviewed, @decimals)) || [])} />
      </div>

      <SwapForm.lost_note class="earn-panel__problem" />
    </section>
    """
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :dismiss, :string, required: true

  def toast(assigns) do
    ~H"""
    <SwapForm.toast
      id={@id}
      title={if @done.kind == :deposit, do: "Deposited", else: "Withdrawn"}
      dismiss_event={@dismiss}
    >
      <p :for={line <- @done.lines}>{line}</p>
      <AutolaunchHelpers.portfolio_link />
    </SwapForm.toast>
    """
  end

  def amount(u, d, a), do: RegentFormat.token_amount(u, d) <> " " <> a
  defp exact(u, d, a), do: Amount.text(u, d) <> " " <> a

  defp facts(%{kind: :deposit} = p, d),
    do: [
      ["Amount", exact(p.units, d, p.product.asset)],
      ["Market", p.product.market],
      [
        "Rate",
        "#{Answer.yearly_percent(p.terms.rate)}% a year at today's rate, before compounding. It changes."
      ]
    ]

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

  defp steps(a), do: OnchainSteps.tracked_steps(a, @approvals, &step_label(&1, a.product))
  defp step_label(n, p) when n in @approvals, do: "Approve #{p.asset}"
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
  defp blocked_words(:not_enough_usdc, p), do: "Not enough #{p.asset} on #{Catalog.chain_name(p)}"
  defp blocked_words(r, _), do: Map.fetch!(@blocked_copy, r)
  defp refusal_words(:wrong_signer, _), do: "Use one of your account's own wallets."
  defp refusal_words(:authentication_required, _), do: "Sign in again to use your wallet here."

  defp refusal_words(:earn_unavailable, _),
    do: "Earn is not available right now. Try again later."

  defp refusal_words(:chain_unavailable, p),
    do: "We couldn't reach #{Catalog.chain_name(p)} just now. Try again in a moment."

  defp refusal_words(:invalid_chain_response, p),
    do: "#{Catalog.chain_name(p)} sent an answer we couldn't read. Try again in a moment."

  defp refusal_words(:invalid_block_header, p),
    do: "#{Catalog.chain_name(p)} sent a block we couldn't read. Try again in a moment."

  defp refusal_words(:wrong_chain, p),
    do:
      "Our connection to #{Catalog.chain_name(p)} answered for another network. Try again in a moment."
end
