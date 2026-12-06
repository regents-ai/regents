defmodule RegentsWeb.Autolaunch.StakeComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias RegentChain.{Presses, Review}
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.Stocks.StakeActions
  alias RegentsWeb.Autolaunch.Components.{PortfolioLink, ShareDialog, SwapForm, TokenTrade}
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps, ShareVideo, TokenDetails, TokenDisplay}
  alias RegentsWeb.Live.Session

  @copy %{
    authentication_required: "Sign in to use your wallet here.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the review, so nothing was prepared. Review again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then review again.",
    chain_unavailable: "The staking contract could not be read just now. Try again in a moment.",
    invalid_chain_response:
      "The staking contract gave an incomplete answer. Try again in a moment.",
    lab_config_changed: "The network changed while this was prepared. Try again.",
    stake_unavailable: "Staking is not available for this token yet.",
    nothing_to_stake: "This wallet holds none of this token.",
    amount_required: "Enter an amount above zero.",
    invalid_amount: "Enter an amount above zero.",
    invalid_decimal: "Enter an amount above zero.",
    amount_not_representable: "That amount has more decimal places than this token supports.",
    amount_too_large: "That amount is too large to move at once.",
    amount_above_stake: "You have less than that staked."
  }
  @generic "That did not go through. Try again in a moment."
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
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> OnchainCalls.init()
     |> assign(scope: nil, wallet: nil, signer: nil, mismatch: nil, revision: 0, told: nil)}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(%{recheck_onchain_calls: calls_id}, socket),
    do: {:ok, OnchainCalls.recheck(socket, calls_id)}

  def update(assigns, socket) do
    mode = socket.assigns[:mode]

    socket =
      socket
      |> assign(assigns)
      |> assign_new(:mode, fn -> nil end)
      |> assign_new(:details, fn -> nil end)
      |> assign_new(:authenticated, fn -> false end)
      |> assign_new(:current_human_id, fn -> nil end)
      |> assign_new(:session_lease, fn -> nil end)
      |> assign_new(:share_url, fn -> nil end)
      |> assign_new(:share_image, fn -> nil end)
      |> assign_new(:balances_read, fn -> 0 end)
      |> assign_new(:fee_asset, fn -> nil end)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> scoped()
      |> OnchainSteps.adopt()

    socket =
      if mode && mode != socket.assigns.mode && socket.assigns.review,
        do: socket |> assign(notice: nil) |> closed(),
        else: socket

    {:ok, followed(socket)}
  end

  defp scoped(%{assigns: assigns} = socket) do
    scope =
      {assigns.launch.chain, assigns.launch.auction.id, assigns.current_human_id,
       assigns.session_lease}

    if assigns.scope == scope do
      socket
    else
      socket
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
  end

  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &followed/1)

  defp followed(socket) do
    %{linked: linked, active: active, signed_in: signed_in} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    wallet = signer || signed_in

    socket =
      socket
      |> assign(signer: signer, mismatch: OnchainSteps.mismatch_note(linked, active))
      |> OnchainSteps.reviewed_for_signer(signer, &closed/1)

    socket =
      if wallet == socket.assigns.wallet,
        do: socket,
        else: socket |> assign(wallet: wallet) |> positioned_as(nil)

    read_for = {socket.assigns.pool.block, wallet, socket.assigns.balances_read}

    if socket.assigns.read_for == read_for,
      do: socket,
      else: socket |> assign(read_for: read_for) |> positioned()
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
              >
                {big(balance(@position))}
              </output>
              <span class="token-swap__currency" title={@pool.token.symbol}><span>{@pool.token.symbol}</span></span>
            </div>
            <p class="token-swap__leg-foot">{stake_foot(@position)}</p>
          </div>

          <Regent.Primitives.button
            :if={action(assigns) == :act}
            type="button"
            class="token-swap__submit"
            phx-click="review"
            phx-value-kind="stake"
            phx-target={@myself}
            disabled={nothing_to_stake?(@position)}
            data-press="motion"
            data-stake-button
            phx-mounted={JS.ignore_attributes("style")}
          >
            <span class="site-glint" aria-hidden="true"></span>Stake {@pool.token.symbol}
          </Regent.Primitives.button>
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
                  :for={{label, percent} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}]}
                  type="button"
                  phx-click={
                    JS.dispatch("autolaunch:fill",
                      to: "##{@id}-amount",
                      detail: %{value: StakeActions.portion(@position.staked, percent)}
                    )
                  }
                >
                  {label}
                </button>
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

          <Regent.Primitives.button
            :if={action(assigns) == :act}
            type="submit"
            class="token-swap__submit"
            data-press="motion"
            phx-mounted={JS.ignore_attributes("style")}
          >
            <span class="site-glint" aria-hidden="true"></span>Unstake {@pool.token.symbol}
          </Regent.Primitives.button>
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

            <Regent.Primitives.button
              :if={action(assigns) == :act}
              id={@id <> "-claim"}
              type="button"
              class="token-swap__submit"
              phx-click="review"
              phx-value-kind="claim"
              phx-target={@myself}
              data-press="motion"
              phx-mounted={JS.ignore_attributes("style")}
            >
              <span class="site-glint" aria-hidden="true"></span>Claim rewards
            </Regent.Primitives.button>
            <.idle_button action={action(assigns)} />

            <div :if={action(assigns) == :act} class="token-claim__more">
              <span class="token-claim__settle">
                <Regent.Primitives.button
                  type="button"
                  variant="secondary"
                  phx-click="review"
                  phx-value-kind="settle"
                  phx-target={@myself}
                  data-press="motion"
                  phx-mounted={JS.ignore_attributes("style")}
                >
                  <span class="site-glint" aria-hidden="true"></span>Settle contract
                </Regent.Primitives.button>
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
              >
                Release creator tokens
              </Regent.Primitives.button>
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

  attr :action, :atom, required: true

  defp idle_button(%{action: :sign_in} = assigns) do
    ~H"""
    <Regent.Primitives.button type="button" class="token-swap__submit" data-account-target="sign-in">Sign in</Regent.Primitives.button>
    """
  end

  defp idle_button(%{action: :closed} = assigns) do
    ~H"""
    <Regent.Primitives.button
      type="button"
      variant="secondary"
      class="token-swap__submit token-swap__submit--idle"
      disabled
    >
      Staking opens after launch
    </Regent.Primitives.button>
    """
  end

  defp idle_button(assigns), do: ~H""

  defp review_assigns(assigns) do
    steps = steps(assigns)

    %{
      id: "#{assigns.id}-review",
      open: !!assigns.review,
      title: assigns.review && Map.fetch!(@titles, assigns.prepared.kind),
      facts: (assigns.review && assigns.prepared.facts) || [],
      steps: steps,
      next_step: next_step(assigns, steps),
      notice: assigns.press_note,
      target: assigns.myself,
      signer: assigns.review && assigns.review.signer,
      chain_name: assigns.review && assigns.review.chain.name,
      mismatch: assigns.mismatch,
      bundle: OnchainCalls.offered?(assigns)
    }
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed()}

  def handle_event("form-" <> revision, params, socket) do
    if revision == Integer.to_string(socket.assigns.revision),
      do: {:noreply, entered(socket, params)},
      else: {:noreply, socket}
  end

  def handle_event("review", %{"kind" => name} = params, socket) do
    case Map.fetch(@kinds[socket.assigns.part], name) do
      {:ok, kind} -> {:noreply, reviewed(socket, kind, params)}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("step_sent", params, socket),
    do: {:noreply, socket |> OnchainSteps.sent(params) |> assign(notice: nil)}

  def handle_event("onchain_atomic", params, socket),
    do: {:noreply, OnchainCalls.atomic(socket, params)}

  def handle_event("calls_sent", params, socket),
    do:
      {:noreply,
       socket |> OnchainCalls.sent(params, claim_proof(socket.assigns)) |> assign(notice: nil)}

  def handle_event("calls_landed", params, socket),
    do: {:noreply, OnchainCalls.landed(socket, params)}

  def handle_event("calls_failed", params, socket) do
    RegentsWeb.Telemetry.wallet_failed(:stake, "calls_failed")

    {:noreply,
     socket
     |> OnchainCalls.failed(params)
     |> assign(press_note: "Your wallet didn't send these, so nothing moved. Press again.")}
  end

  def handle_event("calls_unconfirmed", params, socket) do
    chain_name =
      if socket.assigns.review, do: socket.assigns.review.chain.name, else: "The network"

    {:noreply,
     socket
     |> OnchainCalls.unconfirmed(params)
     |> assign(
       press_note:
         "#{chain_name} has not confirmed this yet. Look in your wallet activity, then press Refresh balances."
     )}
  end

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :stake, "this network")}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash) do
    if OnchainCalls.follows?(socket.assigns.batches, hash),
      do: {:noreply, OnchainCalls.check_again(socket, hash)},
      else: {:noreply, OnchainSteps.check_again(socket, hash)}
  end

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  def handle_event("dismiss_done", _params, socket), do: {:noreply, assign(socket, done: nil)}
  def handle_event(_other, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async(:position, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case {read, socket.assigns.position} do
      {{:ok, position}, _shown} -> {:noreply, positioned_as(socket, position)}
      {{:error, _reason}, %{} = _last_read} -> {:noreply, socket}
      {{:error, _reason}, _none} -> {:noreply, positioned_as(socket, :unread)}
    end
  end

  def handle_async(:position, {:ok, _other_wallet}, socket), do: {:noreply, socket}

  def handle_async(:position, {:exit, _reason}, socket),
    do:
      {:noreply,
       if(is_map(socket.assigns.position), do: socket, else: positioned_as(socket, :unread))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:onchain_calls, calls_id}, result, socket),
    do:
      {:noreply,
       OnchainCalls.checked(socket, calls_id, result, &batch_confirmed/2, &step_reverted/2)}

  def handle_async({:batch_result, calls_id}, result, socket),
    do: {:noreply, batch_resulted(socket, calls_id, OnchainSteps.receipt_logs(result))}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, resulted(socket, hash, OnchainSteps.receipt_logs(result))}

  defp reviewed(%{assigns: %{signer: nil}} = socket, _kind, params) do
    socket = entered(socket, params)

    assign(socket,
      notice:
        OnchainSteps.no_signer(socket.assigns, @copy.authentication_required, "this network")
    )
  end

  defp reviewed(socket, kind, params) do
    socket = entered(socket, params)
    request = %{kind: kind, launch: socket.assigns.launch, amount: socket.assigns.amount}

    case StakeActions.prepare(request, socket.assigns.signer, OnchainSteps.opts(socket)) do
      {:ok, prepared} ->
        review =
          Review.new(socket.assigns.id, socket.assigns.signer, prepared.chain, prepared.steps)

        socket
        |> assign(prepared: prepared, results: %{}, notice: nil, press_note: nil, done: nil)
        |> OnchainSteps.put_review(review)

      {:error, error} ->
        assign(socket, notice: Map.get(@copy, OnchainSteps.refusal(error), @generic))
    end
  end

  defp entered(socket, params) do
    amount = params |> Map.get("amount", socket.assigns.amount) |> OnchainSteps.limited()
    assign(socket, amount: amount, error: OnchainSteps.decimal_error(amount), notice: nil)
  end

  defp positioned(%{assigns: %{wallet: wallet, pool: pool}} = socket) when is_binary(wallet),
    do: start_async(socket, :position, fn -> {wallet, StakeActions.position(pool, wallet)} end)

  defp positioned(socket), do: positioned_as(socket, nil)

  defp positioned_as(socket, position) do
    socket = assign(socket, position: position)
    staked? = match?(%{staked: %{atomic: atomic}} when atomic > 0, position)

    if socket.assigns.part == :stake and socket.assigns.told != staked? do
      send(self(), {:staked, staked?})
      assign(socket, told: staked?)
    else
      socket
    end
  end

  defp confirmed(socket, %{hash: hash, name: name} = entry) do
    socket = socket |> assign(read_for: nil) |> followed()

    if name == "token_approval",
      do: resulted(socket, hash, []),
      else: OnchainSteps.read_receipt(socket, entry)
  end

  defp step_reverted(%{assigns: %{prepared: %{kind: kind}}} = socket, entry) do
    note = reverted_copy(kind)

    OnchainSteps.rebuild_reverted(socket, entry, note, fn socket ->
      socket |> closed() |> reviewed(kind, %{}) |> OnchainSteps.rebuilt(note)
    end)
  end

  defp step_reverted(socket, _closed_review), do: socket

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do:
      start_async(socket, {:batch_result, entry.id}, fn ->
        Client.receipt(entry.review.chain, entry.hash)
      end)

  defp batch_confirmed(socket, _earlier_review) do
    send(self(), :refresh_balances)
    socket
  end

  defp batch_resulted(
         %{assigns: %{review: %{} = review, prepared: prepared}} = socket,
         calls_id,
         logs
       ) do
    case OnchainCalls.newest(socket.assigns.batches, review) do
      %{id: ^calls_id, outcome: outcome} ->
        names = Enum.map(review.steps, & &1.step)
        results = Map.new(Enum.zip(names, batch_results(prepared.context, names, logs)))
        socket |> assign(results: unpaid(results, outcome)) |> finished()

      _other ->
        socket
    end
  end

  defp batch_resulted(socket, _calls_id, _logs), do: socket

  defp unpaid(results, :nothing),
    do: Map.put(results, "claim", %{"kind" => "claim", "paid" => false})

  defp unpaid(results, :confirmed), do: results

  defp claim_proof(%{prepared: %{context: context}}),
    do: %{emitter: context.splitter, event: context.venue.abi.claimed_signature()}

  defp claim_proof(_assigns), do: nil

  defp batch_results(_context, names, nil), do: Enum.map(names, fn _name -> nil end)
  defp batch_results(context, names, logs), do: StakeActions.results(context, names, logs)

  defp resulted(%{assigns: %{review: %{} = review, prepared: prepared}} = socket, hash, logs) do
    case Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)) do
      %{review: %{id: id}, name: name} when id == review.id ->
        result = if logs, do: StakeActions.result(prepared.context, name, logs)
        results = Map.put(socket.assigns.results, name, result)
        socket = assign(socket, results: results)

        if Enum.all?(review.steps, &Map.has_key?(results, &1.step)),
          do: finished(socket),
          else: socket

      _other_review ->
        socket
    end
  end

  defp resulted(socket, _hash, _logs), do: socket

  defp finished(%{assigns: %{review: review, prepared: prepared, results: results}} = socket) do
    send(self(), :refresh_balances)

    kind =
      if match?({:claim, %{"paid" => false}}, {prepared.kind, results["claim"]}),
        do: :nothing_claimed,
        else: prepared.kind

    if kind == :claim, do: send(self(), {:claimed, socket.assigns.id <> "-claim"})

    socket
    |> assign(
      amount: "",
      notice: nil,
      done: %{kind: kind, results: Enum.map(review.steps, &results[&1.step])}
    )
    |> closed()
  end

  defp closed(socket) do
    socket
    |> assign(prepared: nil, results: %{}, press_note: nil, revision: socket.assigns.revision + 1)
    |> OnchainSteps.put_review(nil)
  end

  defp action(%{read_only?: true}), do: :closed
  defp action(%{authenticated: false}), do: :sign_in
  defp action(_assigns), do: :act

  defp balance(%{balance: balance}), do: balance
  defp balance(_unread), do: nil
  defp big(nil), do: "0"
  defp big(%{shown: shown}), do: TokenDisplay.short(shown)
  defp stake_foot(:unread), do: "Your balance can't be read right now"
  defp stake_foot(_position), do: "All of it, in one step"
  defp nothing_to_stake?(%{balance: %{atomic: 0}}), do: true
  defp nothing_to_stake?(_position), do: false
  defp missing(:unread, _authenticated), do: "Your rewards can't be read right now."
  defp missing(_no_wallet, true), do: TokenTrade.wallet_note()
  defp missing(_signed_out, _authenticated), do: "Sign in to see your rewards."

  defp claim_rows(pool, position) do
    for {key, label, symbol} <- [
          {:token, "Token rewards", pool.token.symbol},
          {:stock, "Trading fees", pool.currency.symbol},
          {:dollar, "Revenue", pool.fees.splitter.dollar.symbol}
        ],
        key in TokenDetails.paid_assets(pool) or
          match?(%{claimable: %{^key => %{atomic: a}}} when a > 0, position) do
      %{
        label: label,
        symbol: symbol,
        amount: if(is_map(position), do: Map.fetch!(position.claimable, key).shown)
      }
    end
  end

  defp steps(%{review: nil}), do: []

  defp steps(%{review: review, prepared: prepared, presses: presses} = assigns) do
    batched? = OnchainCalls.offered?(assigns)
    batch = OnchainCalls.newest(assigns.batches, review)

    Enum.map(review.steps, fn %{step: name} ->
      label =
        if name == "token_approval",
          do: "Approve #{prepared.context.token_symbol}",
          else: Map.fetch!(@step_labels, name)

      if batched?,
        do: %{name: name, label: label, state: OnchainCalls.state(batch), entry: batch},
        else: OnchainSteps.step(presses, review, name, label)
    end)
  end

  defp next_step(assigns, steps),
    do:
      OnchainSteps.next_step(
        if(OnchainCalls.offered?(assigns), do: Enum.take(steps, -1), else: steps)
      )

  defp reverted_copy(:stake), do: "The stake did not go through and nothing moved."

  defp reverted_copy(:unstake),
    do:
      "That did not go through and nothing moved. Staking and leaving in the same block is not allowed, so wait a moment."

  defp reverted_copy(_other), do: "That did not go through and nothing moved."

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
        check_event="check_again"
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
        <PortfolioLink.portfolio_link :if={@done.kind != :nothing_claimed} />
      </div>
    </SwapForm.toast>
    """
  end

  defp share(%{share_url: url, share_image: image, pool: pool, launch: launch, wallet: wallet})
       when is_binary(url) and is_binary(image) and is_binary(wallet) do
    chain = if launch.chain == :robinhood, do: "Robinhood", else: "Base"

    %{
      message: "I just staked $#{pool.token.symbol} on Autolaunch (#{chain}). #{url}",
      image: image,
      video: ShareVideo.wallet_url(launch.auction, wallet, DateTime.utc_now()),
      video_name: "#{pool.token.symbol}-autolaunch.mp4"
    }
  end

  defp share(_assigns), do: nil

  defp done_title(kind), do: Map.fetch!(@done_titles, kind)

  defp done_lines(%{results: results}),
    do: for(%{} = result <- results, result["paid"] != false, do: done_line(result))

  defp done_line(%{"kind" => kind, "amount_units" => amount, "token_symbol" => symbol})
       when kind in ["stake", "unstake"],
       do: "#{amount} #{symbol}"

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
