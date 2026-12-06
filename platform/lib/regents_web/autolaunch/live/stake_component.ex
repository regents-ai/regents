defmodule RegentsWeb.Autolaunch.StakeComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.Stocks.StakeActions
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, ShareDialog, SwapForm, TokenTrade}
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps, ShareVideo, TokenDetails, TokenDisplay}

  @copy %{
    chain_unavailable: "The staking contract could not be read just now. Try again in a moment.",
    invalid_chain_response:
      "The staking contract gave an incomplete answer. Try again in a moment.",
    stake_unavailable: "Staking is not available for this token yet.",
    nothing_to_stake: "This wallet holds none of this token.",
    amount_above_stake: "You have less than that staked."
  }
  @kinds %{
    stake: %{"stake" => :stake, "unstake" => :unstake},
    claim: %{"claim" => :claim, "settle" => :settle, "release" => :release}
  }
  @step_labels %{
    "stake" => "Confirm stake",
    "unstake" => "Confirm unstake",
    "claim" => "Confirm claim",
    "settle" => "Settle the pool's fees",
    "collect_full_range" => "Collect the full-range fees",
    "collect_stock_only" => "Collect the one-sided fees",
    "collect_new_only" => "Collect the one-sided fees",
    "release" => "Confirm release"
  }
  @titles %{
    stake: "You’re staking",
    unstake: "You’re unstaking",
    claim: "You’re claiming",
    settle: "Settling the contract",
    release: "Releasing the creator's tokens"
  }
  @done_titles %{
    stake: "Staked",
    unstake: "Unstaked",
    claim: "Claimed",
    nothing_claimed: "Nothing was waiting for you, so nothing was claimed.",
    settle: "Contract settled",
    release: "Released to the creator"
  }

  @impl true
  def mount(socket) do
    {:ok, socket} =
      OnchainSteps.mount(socket, &take_account/2,
        scope: nil,
        wallet: nil,
        signer: nil,
        mismatch: nil,
        revision: 0,
        told: nil
      )

    {:ok, OnchainCalls.init(socket)}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, s), do: {:ok, OnchainSteps.recheck(s, hash)}
  def update(%{recheck_onchain_calls: cid}, s), do: {:ok, OnchainCalls.recheck(s, cid)}

  def update(assigns, socket) do
    mode = socket.assigns[:mode]

    socket =
      socket
      |> assign(assigns)
      |> OnchainSteps.defaults(
        mode: nil,
        details: nil,
        authenticated: false,
        current_human_id: nil,
        session_lease: nil,
        share_url: nil,
        share_image: nil,
        balances_read: 0,
        fee_asset: nil
      )
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> scoped()
      |> OnchainSteps.adopt()

    socket =
      if mode && mode != socket.assigns.mode && socket.assigns.review,
        do: socket |> assign(notice: nil) |> closed(),
        else: socket

    {:ok, followed(socket)}
  end

  defp scoped(%{assigns: a} = s) do
    scope = {a.launch.chain, a.launch.auction.id, a.current_human_id, a.session_lease}

    if a.scope == scope,
      do: s,
      else:
        s
        |> assign(
          scope: scope,
          amount: "",
          error: nil,
          position: nil,
          read_for: nil,
          notice: nil,
          done: nil
        )
        |> closed()
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &followed/1)

  defp followed(s) do
    s =
      OnchainSteps.follow_wallet(s, &closed/1, &(&1 |> assign(wallet: &2) |> positioned_as(nil)))

    read_for = {s.assigns.pool.block, s.assigns.wallet, s.assigns.balances_read}

    if s.assigns.read_for == read_for,
      do: s,
      else: s |> assign(read_for: read_for) |> positioned()
  end

  @impl true
  def render(%{part: :stake} = assigns) do
    ~H"""
    <div id={@id} class="token-trade__stake" phx-hook="OnchainSteps" data-stake-panel>
      <.stake_done
        :if={@done}
        id={"#{@id}-done"}
        done={@done}
        share={share(assigns)}
        dismiss_event="dismiss_done"
        target={@myself}
      />

      <div class="token-swap__stack">
        <div :if={@mode != :unstake} class="token-swap__form" inert={!is_nil(@review)}>
          <div class="token-swap__leg">
            <div class="token-swap__leg-head"><span class="token-trade__label">You stake</span></div>
            <div
              id={@id <> "-stake-figure"}
              class="token-swap__amount-row"
              phx-hook="MotionCount"
              data-variant={RegentsWeb.Motion.standard("count")}
            >
              <output
                class="token-trade__figure"
                title={balance(@position) && "#{balance(@position).shown} #{@pool.token.symbol}"}
                data-empty={!balance(@position)}
                data-count
              >{big(balance(@position))}</output>
              <span class="token-swap__currency" title={@pool.token.symbol}><span>{@pool.token.symbol}</span></span>
            </div>
            <p class="token-swap__leg-foot">{stake_foot(@position)}</p>
          </div>

          <SwapForm.glint_button
            :if={action(assigns) == :act}
            type="button"
            phx-click="review"
            phx-value-kind="stake"
            phx-target={@myself}
            disabled={nothing_to_stake?(@position)}
            data-stake-button
          >Stake {@pool.token.symbol}</SwapForm.glint_button>
          <p
            :if={@fee_asset}
            id={@id <> "-fee-note"}
            class="token-trade__fee-note"
            role="status"
            data-fee-note
          >
            Staking is the only way to receive {@fee_asset} from fees.
          </p>
          <p :if={action(assigns) == :act && nothing_to_stake?(@position)} class="token-trade__reason">
            No {@pool.token.symbol} in this wallet
          </p>
          <.idle_button action={action(assigns)} />
          <SwapForm.refusal_line
            id={"#{@id}-stake-refusal"}
            text={@error || (is_nil(@review) && @notice)}
          />
        </div>

        <form
          :if={@mode == :unstake}
          id={"#{@id}-form-#{@revision}"}
          class="token-swap__form"
          aria-label={"Unstake #{@pool.token.symbol}"}
          phx-change={"form-#{@revision}"}
          phx-submit="review"
          phx-target={@myself}
          inert={!is_nil(@review)}
        >
          <input type="hidden" name="kind" value="unstake" />
          <div class="token-swap__leg">
            <div class="token-swap__leg-head">
              <label for={@id <> "-amount"}>You unstake</label>
              <div
                :if={is_map(@position)}
                class="token-swap__portions"
                role="group"
                aria-label="Part of your stake"
              >
                <button
                  :for={{label, pct} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}]}
                  type="button"
                  phx-click={
                    JS.dispatch("autolaunch:fill",
                      to: "##{@id}-amount",
                      detail: %{value: StakeActions.portion(@position.staked, pct)}
                    )
                  }
                >{label}</button>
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
                aria-label={"Amount of #{@pool.token.symbol} to unstake"}
                aria-invalid={to_string(!is_nil(@error))}
                phx-debounce="300"
              />
              <span class="token-swap__currency" title={@pool.token.symbol}><span>{@pool.token.symbol}</span></span>
            </div>
            <p class="token-swap__leg-foot">
              <span :if={is_map(@position)}><TokenDisplay.tokens
                amount={@position.staked.shown}
                unit={@pool.token.symbol}
              /> staked</span>
            </p>
          </div>

          <SwapForm.glint_button :if={action(assigns) == :act} type="submit">Unstake {@pool.token.symbol}</SwapForm.glint_button>
          <.idle_button action={action(assigns)} />
          <SwapForm.refusal_line
            id={"#{@id}-unstake-refusal"}
            text={@error || (is_nil(@review) && @notice)}
          />
        </form>

        <.stake_review {review_assigns(assigns)} />
      </div>
    </div>
    """
  end

  def render(%{part: :claim} = assigns) do
    assigns = assign(assigns, rows: claim_rows(assigns.pool, assigns.position))

    ~H"""
    <div id={@id} class="token-claim" phx-hook="OnchainSteps" data-onchain-bundle>
      <.stake_done
        :if={@done}
        id={"#{@id}-done"}
        done={@done}
        dismiss_event="dismiss_done"
        target={@myself}
      />

      <section class="token-claim__card" aria-labelledby={@id <> "-title"}>
        <div class="token-swap__stack">
          <div class="token-claim__body" inert={!is_nil(@review)}>
            <TokenTrade.claim_figures
              id={@id}
              rows={@rows}
              note={unless is_map(@position), do: missing(@position, @authenticated)}
            />
            <SwapForm.glint_button
              :if={action(assigns) == :act}
              id={@id <> "-claim"}
              type="button"
              phx-click="review"
              phx-value-kind="claim"
              phx-target={@myself}
            >Claim rewards</SwapForm.glint_button>
            <.idle_button action={action(assigns)} />

            <div :if={action(assigns) == :act} class="token-claim__more">
              <span class="token-claim__settle">
                <SwapForm.glint_button
                  class=""
                  type="button"
                  variant="secondary"
                  phx-click="review"
                  phx-value-kind="settle"
                  phx-target={@myself}
                >Settle contract</SwapForm.glint_button>
                <Regent.Primitives.tip id={@id <> "-settle-tip"} label="About settling the contract">
                  Moves the trading fees waiting in the pool into the staking contract, where they become rewards for everyone staked. Anyone can do this.
                </Regent.Primitives.tip>
              </span>
              <Regent.Primitives.button
                :if={@pool.kind == :stocks && @pool.vesting}
                type="button"
                variant="secondary"
                phx-click="review"
                phx-value-kind="release"
                phx-target={@myself}
              >Release creator tokens</Regent.Primitives.button>
            </div>
            <SwapForm.refusal_line id={"#{@id}-refusal"} text={is_nil(@review) && @notice} />
          </div>

          <.stake_review {review_assigns(assigns)} />
        </div>
      </section>

      <TokenTrade.claim_copy
        :if={@details}
        id={@id <> "-copy"}
        text={TokenDetails.text(@details, @wallet, @position)}
      />
    </div>
    """
  end

  defp idle_button(%{action: :sign_in} = assigns), do: ~H"<SwapForm.sign_in_button />"

  defp idle_button(%{action: :closed} = assigns),
    do: ~H'<SwapForm.idle_button label="Staking opens after launch" />'

  defp idle_button(assigns), do: ~H""

  defp review_assigns(a) do
    steps = steps(a)

    OnchainSteps.review_assigns(a,
      id: "#{a.id}-review",
      title: a.review && Map.fetch!(@titles, a.prepared.kind),
      facts: (a.review && a.prepared.facts) || [],
      steps: steps,
      next_step: next_step(a, steps),
      bundle: OnchainCalls.offered?(a)
    )
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed close_review) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &followed/1,
      clear_notice: true,
      flow: :stake,
      on_close: &(&1 |> assign(notice: nil) |> closed())
    )
  end

  def handle_event("form-" <> rev, params, s) do
    if rev == Integer.to_string(s.assigns.revision),
      do: {:noreply, entered(s, params)},
      else: {:noreply, s}
  end

  def handle_event("review", %{"kind" => name} = params, s) do
    case Map.fetch(@kinds[s.assigns.part], name) do
      {:ok, kind} -> {:noreply, reviewed(s, kind, params)}
      :error -> {:noreply, s}
    end
  end

  def handle_event("onchain_atomic", p, s), do: {:noreply, OnchainCalls.atomic(s, p)}

  def handle_event("calls_sent", p, s),
    do: {:noreply, s |> OnchainCalls.sent(p, claim_proof(s.assigns)) |> assign(notice: nil)}

  def handle_event("calls_landed", p, s), do: {:noreply, OnchainCalls.landed(s, p)}

  def handle_event("calls_failed", p, s) do
    RegentsWeb.Telemetry.wallet_failed(:stake, "calls_failed")

    {:noreply,
     s
     |> OnchainCalls.failed(p)
     |> assign(press_note: "Your wallet didn't send these, so nothing moved. Press again.")}
  end

  def handle_event("calls_unconfirmed", p, s) do
    chain = if s.assigns.review, do: s.assigns.review.chain.name, else: "The network"

    {:noreply,
     s
     |> OnchainCalls.unconfirmed(p)
     |> assign(
       press_note:
         "#{chain} has not confirmed this yet. Look in your wallet activity, then press Refresh balances."
     )}
  end

  def handle_event("check_again", %{"hash" => h}, s) when is_binary(h) do
    if OnchainCalls.follows?(s.assigns.batches, h),
      do: {:noreply, OnchainCalls.check_again(s, h)},
      else: {:noreply, OnchainSteps.check_again(s, h)}
  end

  def handle_event("dismiss_done", _, s), do: {:noreply, assign(s, done: nil)}
  def handle_event(_, _, s), do: {:noreply, s}

  @impl true
  def handle_async(:position, res, s),
    do: {:noreply, OnchainSteps.handle_wallet_read(res, s, :position, put: &positioned_as/2)}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:onchain_calls, cid}, res, s),
    do: {:noreply, OnchainCalls.checked(s, cid, res, &batch_confirmed/2, &step_reverted/2)}

  def handle_async({:batch_result, cid}, res, s),
    do: {:noreply, batch_resulted(s, cid, OnchainSteps.receipt_logs(res))}

  def handle_async({:result, h}, res, s),
    do: {:noreply, resulted(s, h, OnchainSteps.receipt_logs(res))}

  defp reviewed(%{assigns: %{signer: nil}} = s, _, params) do
    s = entered(s, params)

    assign(s,
      notice:
        OnchainSteps.no_signer(
          s.assigns,
          OnchainSteps.copy(:authentication_required),
          "this network"
        )
    )
  end

  defp reviewed(s, kind, params) do
    s = entered(s, params)
    req = %{kind: kind, launch: s.assigns.launch, amount: s.assigns.amount}

    case StakeActions.prepare(req, s.assigns.signer, OnchainSteps.opts(s)) do
      {:ok, p} ->
        review = Review.new(s.assigns.id, s.assigns.signer, p.chain, p.steps)

        s
        |> assign(prepared: p, results: %{}, notice: nil, press_note: nil, done: nil)
        |> OnchainSteps.put_review(review)

      {:error, err} ->
        assign(s, notice: OnchainSteps.refusal_copy(err, @copy))
    end
  end

  defp entered(s, p) do
    amt = p |> Map.get("amount", s.assigns.amount) |> OnchainSteps.limited()
    assign(s, amount: amt, error: OnchainSteps.decimal_error(amt), notice: nil)
  end

  defp positioned(%{assigns: %{wallet: w, pool: pool}} = s) when is_binary(w),
    do: start_async(s, :position, fn -> {w, StakeActions.position(pool, w)} end)

  defp positioned(s), do: positioned_as(s, nil)

  defp positioned_as(s, pos) do
    s = assign(s, position: pos)
    staked? = match?(%{staked: %{atomic: a}} when a > 0, pos)

    if s.assigns.part == :stake and s.assigns.told != staked? do
      send(self(), {:staked, staked?})
      assign(s, told: staked?)
    else
      s
    end
  end

  defp confirmed(s, %{hash: h, name: n} = e) do
    s = s |> assign(read_for: nil) |> followed()
    if n == "token_approval", do: resulted(s, h, []), else: OnchainSteps.read_receipt(s, e)
  end

  defp step_reverted(%{assigns: %{prepared: %{kind: k}}} = s, e) do
    note = reverted_copy(k)

    OnchainSteps.rebuild_reverted(
      s,
      e,
      note,
      &(&1 |> closed() |> reviewed(k, %{}) |> OnchainSteps.rebuilt(note))
    )
  end

  defp step_reverted(s, _), do: s

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e),
    do: start_async(s, {:batch_result, e.id}, fn -> Client.receipt(e.review.chain, e.hash) end)

  defp batch_confirmed(s, _) do
    send(self(), :refresh_balances)
    s
  end

  defp batch_resulted(%{assigns: %{review: %{} = r, prepared: p}} = s, cid, logs) do
    case OnchainCalls.newest(s.assigns.batches, r) do
      %{id: ^cid, outcome: out} ->
        names = Enum.map(r.steps, & &1.step)
        res = Map.new(Enum.zip(names, batch_results(p.context, names, logs)))
        s |> assign(results: unpaid(res, out)) |> finished()

      _ ->
        s
    end
  end

  defp batch_resulted(s, _, _), do: s
  defp unpaid(res, :nothing), do: Map.put(res, "claim", %{"kind" => "claim", "paid" => false})
  defp unpaid(res, :confirmed), do: res

  defp claim_proof(%{prepared: %{context: c}}),
    do: %{emitter: c.splitter, event: c.venue.abi.claimed_signature()}

  defp claim_proof(_), do: nil
  defp batch_results(_, names, nil), do: Enum.map(names, fn _ -> nil end)
  defp batch_results(ctx, names, logs), do: StakeActions.results(ctx, names, logs)

  defp resulted(%{assigns: %{review: %{} = r, prepared: p}} = s, h, logs) do
    case OnchainSteps.find_press(s.assigns.presses, h) do
      %{review: %{id: id}, name: n} when id == r.id ->
        res = Map.put(s.assigns.results, n, if(logs, do: StakeActions.result(p.context, n, logs)))
        s = assign(s, results: res)
        if Enum.all?(r.steps, &Map.has_key?(res, &1.step)), do: finished(s), else: s

      _ ->
        s
    end
  end

  defp resulted(s, _, _), do: s

  defp finished(%{assigns: %{review: r, prepared: p, results: res}} = s) do
    send(self(), :refresh_balances)

    kind =
      if match?({:claim, %{"paid" => false}}, {p.kind, res["claim"]}),
        do: :nothing_claimed,
        else: p.kind

    if kind == :claim, do: send(self(), {:claimed, s.assigns.id <> "-claim"})

    s
    |> assign(
      amount: "",
      notice: nil,
      done: %{kind: kind, results: Enum.map(r.steps, &res[&1.step])}
    )
    |> closed()
  end

  defp closed(s),
    do:
      s
      |> assign(prepared: nil, results: %{}, press_note: nil, revision: s.assigns.revision + 1)
      |> OnchainSteps.put_review(nil)

  defp action(%{read_only?: true}), do: :closed
  defp action(%{authenticated: false}), do: :sign_in
  defp action(_), do: :act
  defp balance(%{balance: b}), do: b
  defp balance(_), do: nil
  defp big(nil), do: "0"
  defp big(%{shown: s}), do: TokenDisplay.short(s)
  defp stake_foot(:unread), do: "Your balance can't be read right now"
  defp stake_foot(_), do: "All of it, in one step"
  defp nothing_to_stake?(%{balance: %{atomic: 0}}), do: true
  defp nothing_to_stake?(_), do: false
  defp missing(:unread, _), do: "Your rewards can't be read right now."
  defp missing(_, true), do: TokenTrade.wallet_note()
  defp missing(_, _), do: "Sign in to see your rewards."

  defp claim_rows(pool, pos) do
    for {k, label, sym} <- [
          {:token, "Token rewards", pool.token.symbol},
          {:stock, "Trading fees", pool.currency.symbol},
          {:dollar, "Revenue", pool.fees.splitter.dollar.symbol}
        ],
        k in TokenDetails.paid_assets(pool) or
          match?(%{claimable: %{^k => %{atomic: a}}} when a > 0, pos) do
      %{
        label: label,
        symbol: sym,
        amount: if(is_map(pos), do: Map.fetch!(pos.claimable, k).shown)
      }
    end
  end

  defp steps(%{review: nil}), do: []

  defp steps(%{review: r, prepared: p, presses: ps} = a) do
    batched? = OnchainCalls.offered?(a)
    batch = OnchainCalls.newest(a.batches, r)

    Enum.map(r.steps, fn %{step: n} ->
      label =
        if n == "token_approval",
          do: "Approve #{p.context.token_symbol}",
          else: Map.fetch!(@step_labels, n)

      if batched?,
        do: %{name: n, label: label, state: OnchainCalls.state(batch), entry: batch},
        else: OnchainSteps.step(ps, r, n, label)
    end)
  end

  defp next_step(a, steps),
    do:
      OnchainSteps.next_step(if(OnchainCalls.offered?(a), do: Enum.take(steps, -1), else: steps))

  defp reverted_copy(:stake), do: "The stake did not go through and nothing moved."

  defp reverted_copy(:unstake),
    do:
      "That did not go through and nothing moved. Staking and leaving in the same block is not allowed, so wait a moment."

  defp reverted_copy(_), do: "That did not go through and nothing moved."

  attr :id, :string, required: true
  attr :open, :boolean, required: true
  attr :title, :string, default: nil
  attr :facts, :list, default: []
  attr :steps, :list, required: true
  attr :next_step, :map, default: nil
  attr :notice, :string, default: nil
  attr :target, :any, default: nil
  attr :signer, :string, default: nil
  attr :chain_name, :string, default: nil
  attr :mismatch, :string, default: nil
  attr :bundle, :boolean, default: false

  def stake_review(assigns) do
    ~H"""
    <section
      id={@id}
      class="token-swap__review"
      aria-labelledby={@id <> "-title"}
      tabindex="-1"
      hidden={!@open}
    >
      <header :if={@open} class="token-swap__review-head" phx-mounted={JS.focus(to: "#" <> @id)}>
        <h3 id={@id <> "-title"}>{@title}</h3>
        <Regent.Primitives.button
          type="button"
          variant="quiet"
          phx-click="close_review"
          phx-target={@target}
          aria-label="Close"
          title="Close"
        >
          <Regent.Icons.icon name="x" class="close-icon" />
        </Regent.Primitives.button>
      </header>

      <dl class="token-swap__review-facts">
        <div :for={[label, value] <- @facts}>
          <dt>{label}</dt><dd>{value}</dd>
        </div>
      </dl>

      <p class="token-swap__review-rule"><span>Continue in your wallet</span></p>
      <p class="token-swap__review-from" hidden={!@bundle}>
        Your wallet sends these together, in one go.
      </p>

      <ol class="token-swap__steps" role="list">
        <li
          :for={{step, index} <- Enum.with_index(@steps, 1)}
          id={"#{@id}-#{step.name}"}
          phx-hook="MotionStep"
          data-step={step.name}
          data-state={step.state}
          data-current={@next_step && (@bundle || @next_step.name == step.name)}
        >
          <SwapForm.step_mark id={"#{@id}-#{step.name}-tick"} done={step.state == :done} />
          <span>{step.label}</span>
          <span class="token-swap__step-note">{SwapForm.step_note(
            step,
            index,
            length(@steps),
            !@bundle && @next_step
          )}</span>
        </li>
      </ol>

      <SwapForm.wallet_step
        id={@id <> "-sender"}
        next_step={@next_step}
        steps={@steps}
        signer={@signer}
        chain_name={@chain_name}
        mismatch={@mismatch}
        bundle={@bundle}
        target={@target}
      />
      <SwapForm.refusal_line id={"#{@id}-notice"} text={@notice} />
    </section>
    """
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :share, :map, default: nil
  attr :dismiss_event, :string, required: true
  attr :target, :any, default: nil

  defp stake_done(assigns) do
    ~H"""
    <SwapForm.toast
      id={@id}
      title={done_title(@done.kind)}
      dismiss_event={@dismiss_event}
      target={@target}
    >
      <p :for={line <- done_lines(@done)}>{line}</p>
      <div class="toast-actions">
        <ShareDialog.share_dialog
          :if={@done.kind == :stake && @share}
          id={"#{@id}-share"}
          message={@share.message}
          image={@share.image}
          video={@share.video}
          video_name={@share.video_name}
        />
        <AutolaunchHelpers.portfolio_link :if={@done.kind != :nothing_claimed} />
      </div>
    </SwapForm.toast>
    """
  end

  defp share(%{share_url: u, share_image: i, pool: p, launch: l, wallet: w})
       when is_binary(u) and is_binary(i) and is_binary(w) do
    %{
      message:
        "I just staked $#{p.token.symbol} on Autolaunch (#{if l.chain == :robinhood, do: "Robinhood", else: "Base"}). #{u}",
      image: i,
      video: ShareVideo.wallet_url(l.auction, w, DateTime.utc_now()),
      video_name: "#{p.token.symbol}-autolaunch.mp4"
    }
  end

  defp share(_), do: nil
  defp done_title(k), do: Map.fetch!(@done_titles, k)
  defp done_lines(%{results: rs}), do: for(%{} = r <- rs, r["paid"] != false, do: done_line(r))

  defp done_line(%{"kind" => k, "amount_units" => a, "token_symbol" => s})
       when k in ["stake", "unstake"], do: "#{a} #{s}"

  defp done_line(%{"kind" => "claim"} = r),
    do:
      "#{r["dollar_units"]} #{r["dollar_symbol"]} · #{r["token_units"]} #{r["token_symbol"]} · #{r["stock_units"]} #{r["currency_symbol"]}"

  defp done_line(%{"kind" => "settle"} = r),
    do: "#{r["settled_units"]} #{r["currency_symbol"]} moved to the staking contract"

  defp done_line(%{"kind" => "release"} = r),
    do: "#{r["token_units"]} #{r["token_symbol"]} sent to the creator"

  defp done_line(%{"kind" => "collect"} = r),
    do:
      "#{r["token_units"]} #{r["token_symbol"]} · #{r["currency_units"]} #{r["currency_symbol"]} moved to the staking contract"
end
