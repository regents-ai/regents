defmodule RegentsWeb.Stake.StakeActions do
  @moduledoc """
  The Stake page's actions: the amount form, the wallet buttons and what
  happened to each press.

  Every step is built on the server and pushed to the page before anyone
  presses; the browser sends only what the review holds and reports what the
  wallet said. `skills/onchain-buttons` has the rules and
  `RegentsWeb.Chain.OnchainSteps` the shared half.

  The page passes the readings (`staking`, for `wallet`) and `account`, the
  signed-in account (`nil` signed out). The component reviews steps for the
  account's signing wallet and tells the page when the active wallet changes
  or a step lands, so it can refresh the figures.
  """
  use RegentsWeb, :live_component

  alias Regents.Chain.Client
  alias Regents.Stake
  alias Regents.Stake.{Actions, Steps}

  alias RegentsWeb.Chain.{OnchainButton, SubmittedTransactions, TransactionReceipt}
  alias RegentsWeb.Components.Loading

  alias Phoenix.LiveView.JS
  alias RegentChain.{Presses, Review}
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Chain.{OnchainSteps, TokenDisplay}
  alias RegentsWeb.EventInput
  alias RegentsWeb.Stake.StakeLive

  import RegentsWeb.EventInput, only: [failure_reason: 1]

  @blank_form %{for_other: false, receiver: "", acknowledged: nil}
  @warning_before "Warning: the wallet"
  @warning_after "will accrue the USDC revenue and REGENT rewards, and only that wallet may withdraw the tokens."
  # Longer than any amount or address a person types; the inputs stop there too.
  @form_limits %{
    "action" => 16,
    "amount" => 64,
    "for_other" => 16,
    "receiver" => 64,
    "acknowledged" => 16
  }
  @claims [
    {"claim_usdc", "Claim USDC"},
    {"claim_regent", "Claim REGENT"},
    {"claim_and_restake_regent", "Claim and restake"}
  ]
  @claim_steps Enum.map(@claims, &elem(&1, 0))
  @usdc_rewards_short "USDC rewards wait on a treasury top-up."

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> RegentsWeb.Live.Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       active: nil,
       action: "stake",
       amount: "",
       form: @blank_form,
       wallet: nil,
       refusals: %{},
       sent: [],
       receipt: nil
     )}
  end

  # A different wallet's figures are not this one's: what was typed for the
  # last one is cleared.
  @impl true
  def update(%{recheck_onchain_step: hash}, socket),
    do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    socket =
      if Map.has_key?(assigns, :wallet) and assigns.wallet != socket.assigns.wallet,
        do: assign(socket, amount: "", form: %{socket.assigns.form | acknowledged: nil}),
        else: socket

    {:ok,
     socket
     |> assign(
       Map.take(assigns, [
         :id,
         :lease,
         :staking,
         :status,
         :wallet,
         :notice,
         :reading
       ])
     )
     |> take_account(assigns.account)}
  end

  # The account as the page gave it, or as it reads now before each event and
  # each background result (`RegentsWeb.Live.Session.check_component_lease/2`):
  # the wallet that acts and the review follow it.
  defp take_account(socket, account),
    do:
      socket
      |> assign(account: account, main: Identity.signing_wallet(account, socket.assigns.active))
      |> sync()

  @impl true
  def handle_event("onchain_active_wallet", params, socket) do
    active = OnchainSteps.active_wallet(params)
    send(self(), {:stake_active_wallet, active})

    socket =
      if active == socket.assigns.active, do: socket, else: assign(socket, press_note: nil)

    {:noreply, socket |> assign(active: active) |> take_account(socket.assigns.account)}
  end

  def handle_event("select_staking_action", %{"mode" => mode}, socket)
      when mode in ["stake", "unstake"] do
    if mode == socket.assigns.action do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> assign(action: mode, amount: "", form: %{socket.assigns.form | acknowledged: nil})
       |> sync()}
    end
  end

  def handle_event("fill_staking_amount", %{"portion" => portion}, socket)
      when portion in ["half", "max"] do
    case Stake.spendable(socket.assigns.staking, socket.assigns.action) do
      :unavailable ->
        {:noreply, socket}

      amount ->
        {:noreply,
         socket |> assign(amount: StakeLive.token_amount(portioned(amount, portion))) |> sync()}
    end
  end

  def handle_event("change", params, socket) do
    case EventInput.texts(params, @form_limits) do
      {:ok, %{"amount" => amount} = fields} ->
        {:noreply,
         socket
         |> assign(amount: amount, form: change_form(socket.assigns.form, fields, params))
         |> sync()}

      _unreadable ->
        {:noreply, assign(socket, press_note: OnchainSteps.unreadable_note())}
    end
  end

  # A press made before the review caught up with the form: the form is taken
  # as the page's own, and the reply carries the review for it and the step the
  # pressed button now stands for.
  def handle_event("prepare_and_send", %{"form" => form, "step" => name}, socket)
      when is_binary(name) do
    case EventInput.texts(form, @form_limits) do
      {:ok, fields} -> prepare(socket |> apply_form(fields) |> sync(), name)
      :error -> {:reply, %{}, assign(socket, press_note: OnchainSteps.unreadable_note())}
    end
  end

  # A signed step will move this wallet's figures, so the page starts following
  # them on Base.
  def handle_event("step_sent", params, socket) do
    send(self(), :stake_step_sent)
    {:noreply, socket |> OnchainSteps.sent(params) |> assign_sent()}
  end

  def handle_event("step_failed", %{"step" => name, "reason" => reason}, socket)
      when is_binary(name) and failure_reason(reason) do
    note = OnchainSteps.press_note(reason, failure_note(reason, name, socket.assigns))
    {:noreply, assign(socket, press_note: note)}
  end

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, socket |> OnchainSteps.check_again(hash) |> assign_sent()}

  def handle_event("close_receipt", _params, socket),
    do: {:noreply, assign(socket, receipt: nil)}

  # Anything else the page sent is not in a shape this panel takes.
  def handle_event(_event, _params, socket),
    do: {:noreply, assign(socket, press_note: OnchainSteps.unreadable_note())}

  # A step that landed moved this wallet's figures and the contract's, so the
  # page reads both again, and the steps follow what the new reading says. A
  # step Base turned down keeps the reason the reading gave when it answered.
  @impl true
  def handle_async({:onchain_step, hash}, result, socket) do
    socket = OnchainSteps.checked(socket, hash, result)

    socket =
      case entry(socket, hash) do
        %{outcome: :confirmed} = entry ->
          send(self(), :stake_step_landed)
          open_receipt(socket, entry)

        %{outcome: :reverted} = entry ->
          refusal = contract_limit(entry, socket.assigns.staking)
          update(socket, :refusals, &Map.put(&1, hash, refusal))

        _entry ->
          socket
      end

    {:noreply, assign_sent(socket)}
  end

  # Only the latest receipt's reading is shown; an earlier one's answer is dropped.
  def handle_async(
        {:receipt_position, hash},
        result,
        %{assigns: %{receipt: %{hash: hash}}} = socket
      ),
      do: {:noreply, update(socket, :receipt, &%{&1 | position: position(result)})}

  def handle_async({:receipt_position, _hash}, _result, socket), do: {:noreply, socket}

  # A stake or unstake that landed opens its receipt, with the wallet's position
  # read again after it. The amount it was for is cleared from the form, unless
  # a new one was typed while it was on its way.
  defp open_receipt(socket, %{name: name, hash: hash, review: review})
       when name in ~w(stake unstake) do
    signer = review.signer

    socket =
      if String.trim(socket.assigns.amount) == amount(review),
        do: socket |> assign(amount: "") |> sync(),
        else: socket

    socket
    |> assign(receipt: %{hash: hash, name: name, review: review, position: :reading})
    |> start_async({:receipt_position, hash}, fn -> Stake.account_for_wallet(signer) end)
  end

  defp open_receipt(socket, _entry), do: socket

  defp position({:ok, {:ok, facts}}),
    do: %{staked: facts.wallet_stake_balance, claimable_usdc: facts.wallet_claimable_usdc}

  defp position(_failed), do: :unavailable

  defp prepare(%{assigns: %{review: nil}} = socket, _name), do: {:reply, %{}, socket}

  # An approval the form no longer needs is not in its review, so that press
  # sends the step the primary button now stands for.
  defp prepare(%{assigns: %{review: review}} = socket, name) do
    send =
      if name in @claim_steps or (name == "approve" and Review.find(review, "approve")),
        do: name,
        else: next_step(socket.assigns)

    {:reply, %{review: review, send: send}, socket}
  end

  # The review is for the signing wallet and follows the form. Signed
  # out there is no review, and every press says to sign in.
  defp sync(socket) do
    %{main: signer, staking: staking} = socket.assigns

    review =
      if signer && signer == socket.assigns.wallet,
        do:
          Review.new(
            socket.assigns.id,
            signer,
            Client.base(),
            Steps.steps(signer, staking, staking_form(socket.assigns)),
            inputs(socket.assigns)
          )

    OnchainSteps.put_review(socket, review)
  end

  defp staking_form(assigns),
    do: Map.merge(assigns.form, %{action: assigns.action, amount: assigns.amount})

  # The form as the page shows it, field for field: the warning box is only
  # there once a receiving address is.
  defp inputs(assigns) do
    %{
      "action" => assigns.action,
      "amount" => assigns.amount,
      "for_other" => to_string(assigns.form.for_other),
      "receiver" => assigns.form.receiver
    }
    |> Map.merge(
      if receiver(assigns.form),
        do: %{"acknowledged" => to_string(Steps.acknowledged?(assigns.form))},
        else: %{}
    )
  end

  # Ticking the warning acknowledges exactly the address shown; any change to
  # the address or to the choice to stake for someone else takes it back.
  defp change_form(form, fields, params) do
    receiver = Map.get(fields, "receiver", form.receiver)
    for_other = fields["for_other"] == "true"

    acknowledged =
      cond do
        params["_target"] == ["acknowledged"] -> acknowledge(fields["acknowledged"], receiver)
        receiver != form.receiver or for_other != form.for_other -> nil
        true -> form.acknowledged
      end

    %{for_other: for_other, receiver: receiver, acknowledged: acknowledged}
  end

  defp apply_form(socket, form) do
    current = socket.assigns.form
    receiver = text(form["receiver"])

    acknowledged =
      if form["acknowledged"] == "true" and receiver == current.receiver,
        do: current.acknowledged

    assign(socket,
      action:
        if(form["action"] in ~w(stake unstake), do: form["action"], else: socket.assigns.action),
      amount: text(form["amount"]),
      form: %{
        for_other: form["for_other"] == "true",
        receiver: receiver,
        acknowledged: acknowledged
      }
    )
  end

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""

  defp acknowledge("true", receiver) do
    case Steps.other_address(receiver) do
      :error -> nil
      address -> address
    end
  end

  defp acknowledge(_unticked, _receiver), do: nil

  # The step the primary button sends: the approval while the last reading
  # proves the allowance short and none from this wallet is on its way to Base
  # or has landed there, then the action itself. An allowance nobody could read
  # leaves the action on the primary button, with the approval offered beside
  # it. The approval is unlimited, so one that landed is enough even before the
  # wallet's figures catch up with it.
  defp next_step(%{review: nil, action: action}), do: action

  defp next_step(%{review: review, action: action, presses: presses} = assigns) do
    if allowance(assigns) == :short && not Presses.on_its_way?(presses, review, "approve") &&
         not approval_landed?(presses, review),
       do: "approve",
       else: action
  end

  defp allowance(%{review: review, staking: staking}) do
    with step when not is_nil(step) <- Review.find(review, "approve"),
         {:ok, amount} <- Actions.parse_amount(review.inputs["amount"]) do
      Steps.allowance(staking, review.signer, amount)
    else
      _no_approval -> :enough
    end
  end

  defp approval_landed?(presses, review) do
    step = Review.find(review, "approve")

    Enum.any?(
      Presses.shown(presses),
      &(&1.outcome == :confirmed and &1.step == step and &1.review.signer == review.signer and
          &1.review.chain.chain_id == review.chain.chain_id)
    )
  end

  defp approval_note(%{review: nil}), do: nil

  defp approval_note(%{review: review, presses: presses} = assigns) do
    cond do
      is_nil(Review.find(review, "approve")) ->
        nil

      next_step(assigns) == "approve" ->
        "One approval covers any amount you stake."

      approval_landed?(presses, review) ->
        "Approved. You can stake now."

      not Presses.on_its_way?(presses, review, "approve") ->
        "Could not read your approval. Approve if a stake fails."

      true ->
        "Approval sent. A stake fails until it lands."
    end
  end

  # The approval is its own button whenever it is a step the primary button is
  # not sending, so it can always be pressed.
  defp approval_offered?(%{review: nil}), do: false

  defp approval_offered?(%{review: review} = assigns),
    do: Review.find(review, "approve") != nil and next_step(assigns) != "approve"

  # Approve turns grey with a green edge once its approval landed; it stays
  # pressable.
  defp approved?(%{review: nil}), do: false
  defp approved?(%{review: review, presses: presses}), do: approval_landed?(presses, review)

  defp amount(%{inputs: %{"amount" => amount}}), do: String.trim(amount)

  defp entry(socket, hash), do: Enum.find(socket.assigns.presses.sent, &(&1.hash == hash))

  # A press with no step behind it says what on the form is missing; every other
  # reason has the shared words.
  defp failure_note("step_unknown", name, %{main: main, active: main} = assigns)
       when name in ~w(approve stake unstake) and is_binary(main) do
    missing(name, staking_form(assigns)) ||
      OnchainSteps.failure_note("step_unknown", main, main, "Base")
  end

  defp failure_note(reason, _name, %{main: main, active: active}),
    do: OnchainSteps.failure_note(reason, main, active, "Base")

  defp missing(name, form) do
    cond do
      match?({:error, _}, Stake.parse_amount(form.amount)) ->
        ["Enter an amount above zero. Nothing was sent."]

      name != "unstake" and Steps.receiver(form) == {:error, :receiver_invalid} ->
        ["Enter a valid receiving address. Nothing was sent."]

      name != "unstake" and Steps.receiver(form) == {:error, :receiver_unacknowledged} ->
        ["Tick the warning about the receiving address first. Nothing was sent."]

      true ->
        nil
    end
  end

  # The sent list is kept beside the presses it shows, so the page is sent it
  # again only when a step in it changed, not on every read of a pending step.
  defp assign_sent(socket),
    do: assign(socket, sent: shown(socket.assigns.presses, socket.assigns.refusals))

  # Each sent step as the page shows it, newest first. A stake Base turned down
  # says so when the reading at the time showed staking paused or full.
  defp shown(presses, refusals) do
    for entry <- Presses.shown(presses) do
      shown = OnchainSteps.describe(entry, "Base")

      %{
        hash: entry.hash,
        title: title(entry.name, entry.review),
        state: shown.state,
        words: step_words(shown.state, entry, refusals) || shown.words,
        href: "https://basescan.org/tx/#{entry.hash}"
      }
    end
  end

  defp step_words(:confirmed, entry, _refusals), do: confirmed(entry.name, entry.review)

  defp step_words(:reverted, entry, refusals),
    do: turned_down(refusals[entry.hash]) || reverted(entry.name)

  defp step_words(_state, _entry, _refusals), do: nil

  # Only a stake, or a claim that restakes, is refused while staking is paused
  # or would take the contract past what it can hold. A USDC claim is refused
  # when the contract holds too little USDC to pay it.
  defp contract_limit(%{name: "claim_usdc"}, %{} = staking),
    do: Stake.limit_refusal(staking, "claim_usdc", nil)

  defp contract_limit(%{name: "claim_and_restake_regent"}, %{} = staking),
    do: Stake.limit_refusal(staking, "claim_and_restake_regent", nil)

  defp contract_limit(%{name: "stake", review: %{} = review}, %{} = staking) do
    {:ok, raw} = Stake.parse_amount(amount(review))
    Stake.limit_refusal(staking, "stake", raw)
  end

  defp contract_limit(_entry, _staking), do: nil

  defp turned_down(:staking_paused),
    do: "Staking is paused on Base right now, so this did not go through and nothing moved."

  defp turned_down(:amount_above_capacity),
    do:
      "The staking contract cannot take that much more REGENT, so this did not go through and nothing moved."

  defp turned_down(:usdc_rewards_short), do: "#{@usdc_rewards_short} Nothing moved."

  defp turned_down(_limit), do: nil

  # Each title is parts for `OnchainSteps.note/1`, so the address a stake goes to
  # opens and copies in full.
  defp title("approve", _review), do: ["REGENT approval"]

  defp title("stake", %{inputs: %{"for_other" => "true", "receiver" => receiver}} = review),
    do: ["Stake #{amount(review)} REGENT for ", {:address, String.trim(receiver)}]

  defp title("stake", %{} = review), do: ["Stake #{amount(review)} REGENT"]
  defp title("unstake", %{} = review), do: ["Unstake #{amount(review)} REGENT"]
  defp title("claim_usdc", _review), do: ["USDC claim"]
  defp title("claim_regent", _review), do: ["REGENT claim"]
  defp title("claim_and_restake_regent", _review), do: ["Claim and restake"]
  defp title(_name, _review), do: ["Transaction"]

  defp confirmed("approve", _review), do: "Approved. You can stake now."

  defp confirmed("stake", %{inputs: %{"for_other" => "true"}}),
    do: "Done. The receiving address owns this stake."

  defp confirmed("stake", _review), do: "Done. Your position is updating."
  defp confirmed("unstake", _review), do: "Done. The REGENT is back in your wallet."
  # A claim with nothing waiting also lands, having moved nothing, so the words
  # hold either way.
  defp confirmed("claim_usdc", _review),
    do: "Done. Any USDC you had waiting is now in your wallet."

  defp confirmed("claim_regent", _review),
    do: "Done. Any REGENT rewards you had waiting are now in your wallet."

  defp confirmed("claim_and_restake_regent", _review),
    do: "Done. Any REGENT rewards you had waiting were added to your stake."

  defp reverted("approve"),
    do: "The approval did not go through and nothing moved. Press Approve REGENT again."

  defp reverted("stake"),
    do:
      "The stake did not go through and nothing moved. This usually means the approval had not landed yet, or the amount is more than the wallet holds. Check both, then press Stake REGENT again."

  defp reverted("unstake"),
    do:
      "The unstake did not go through and nothing moved. Check the amount is not more than you have staked, then try again."

  defp reverted("claim_usdc"),
    do: "The claim did not go through and nothing moved. Try again in a little while."

  defp reverted("claim_regent"),
    do:
      "The claim did not go through and nothing moved. The reward pool may not hold enough REGENT right now."

  defp reverted("claim_and_restake_regent"),
    do:
      "The claim did not go through and nothing moved. Staking may be paused or full, or the reward pool may not hold enough REGENT right now."

  defp portioned(balance, "half"), do: div(balance, 2)
  defp portioned(balance, "max"), do: balance

  @impl true
  def render(assigns) do
    available = Stake.available_claims(assigns.staking)

    assigns =
      assign(assigns,
        signed_in: is_binary(assigns.main),
        wallet_ready: wallet_ready?(assigns.staking, assigns.wallet),
        preview: position_preview(assigns),
        claims: claims(available),
        claim_note: claim_note(available),
        receiver: receiver(assigns.form),
        receiver_invalid: receiver_invalid?(assigns.form),
        spendable: Stake.spendable(assigns.staking, assigns.action),
        funding: Steps.funding_review(assigns.review, assigns.staking),
        amount_notice: amount_notice(assigns),
        next_step: next_step(assigns),
        approval_note: approval_note(assigns),
        approval_offered: approval_offered?(assigns),
        approved: approved?(assigns),
        mismatch_note: OnchainSteps.mismatch_note(assigns.main, assigns.active)
      )

    ~H"""
    <section
      id={@id}
      phx-hook="OnchainSteps"
      data-onchain-prepare
      class="stake-actions rg-panel rg-panel--surface rg-panel__body"
      aria-labelledby="staking-actions-heading"
      data-staking-mode={@action}
    >
      <h2 id="staking-actions-heading" class={@wallet && "visually-hidden"}>Stake</h2>

      <div :if={!@wallet} class="stake-connect">
        <p>Connect a wallet to stake REGENT.</p>
        <Regent.Primitives.button
          type="button"
          class="stake-submit"
          data-tour-clear
          data-account-target={if @signed_in, do: "connect-wallet", else: "sign-in"}
        >
          Connect wallet
        </Regent.Primitives.button>
      </div>

      <StakeLive.notice :if={@wallet && @notice} notice={@notice} />

      <Loading.panel
        :if={@wallet && !@wallet_ready}
        id={
          if @reading || @status == :loading,
            do: "staking-wallet-skeleton",
            else: "staking-wallet-unavailable"
        }
        label="Position"
        labels={["Staked", "Available", "Claimable USDC", "Claimable REGENT"]}
        loading={@reading || @status == :loading}
      />

      <div :if={@wallet_ready} id="staking-wallet-controls" class="stake-widget">
        <div
          id="staking-modes"
          class="stake-trade"
          phx-hook="MotionTabs"
          data-active={@action}
          data-variant={RegentsWeb.Motion.standard("tabs")}
        >
          <%!-- The chosen mode's fill comes first, so the two words paint over it
               without a stacking number. --%>
          <div class="stake-switch" role="tablist" aria-label="Stake or unstake">
            <span
              class="stake-switch__ink"
              data-ink
              aria-hidden="true"
            ></span>
            <Regent.Primitives.button
              :for={mode <- modes()}
              variant="quiet"
              type="button"
              phx-click="select_staking_action"
              phx-target={@myself}
              phx-value-mode={mode}
              role="tab"
              id={"staking-tab-#{mode}"}
              data-tab={mode}
              aria-selected={to_string(@action == mode)}
              aria-controls="staking-tabpanel"
            >{mode_label(mode)}</Regent.Primitives.button>
          </div>

          <div id="staking-tabpanel" role="tabpanel" aria-labelledby={"staking-tab-#{@action}"}>
            <form id="staking-amount-form" phx-change="change" phx-target={@myself}>
              <input type="hidden" name="action" value={@action} data-onchain-input="action" />
              <div class="stake-amount">
                <label for="staking-amount" class="visually-hidden">Amount</label>
                <div class="stake-amount__entry">
                  <input
                    id="staking-amount"
                    name="amount"
                    value={@amount}
                    maxlength="64"
                    inputmode="decimal"
                    autocomplete="off"
                    placeholder="0"
                    phx-debounce="200"
                    data-onchain-input="amount"
                    aria-describedby="staking-available staking-amount-feedback"
                  />
                  <span aria-hidden="true">REGENT</span>
                </div>
                <div class="stake-amount__tools">
                  <p id="staking-available">
                    Available
                    <TokenDisplay.amount amount={spendable_figure(@spendable)} unit="REGENT" />
                  </p>
                  <Regent.Primitives.button
                    variant="secondary"
                    type="button"
                    class="stake-chip"
                    arrow={false}
                    phx-click="fill_staking_amount"
                    phx-target={@myself}
                    phx-value-portion="half"
                    disabled={not fillable?(@spendable, "half")}
                  >50%</Regent.Primitives.button>
                  <Regent.Primitives.button
                    variant="secondary"
                    type="button"
                    class="stake-chip"
                    arrow={false}
                    phx-click="fill_staking_amount"
                    phx-target={@myself}
                    phx-value-portion="max"
                    disabled={not fillable?(@spendable, "max")}
                  >Max</Regent.Primitives.button>
                </div>
              </div>

              <%!-- Unstake keeps this choice's row, unseen, at the end of the form,
                   so the button keeps its place in both modes. --%>
              <div
                class="stake-for-other"
                data-room-only={@action != "stake"}
                inert={@action != "stake"}
              >
                <label for="staking-for-other">
                  <input
                    id="staking-for-other"
                    name="for_other"
                    type="checkbox"
                    value="true"
                    checked={@form.for_other}
                    data-onchain-input="for_other"
                    aria-controls="staking-recipient-dialog"
                    phx-click={!@form.for_other && open_recipient()}
                  />
                  <span id="staking-for-other-text">{for_other_text(@form)}</span>
                </label>
                <Regent.Primitives.address
                  :if={ready_receiver(@form)}
                  id="staking-for-other-address"
                  address={ready_receiver(@form)}
                  variant="compact"
                />
                <button
                  :if={@form.for_other}
                  id="staking-recipient-change"
                  type="button"
                  class="stake-for-other__change"
                  phx-click={open_recipient()}
                >
                  {if ready_receiver(@form), do: "Change", else: "Add"}
                </button>
              </div>

              <%!-- The address and its warning, in a window the box opens. It stays in
                   the form, so the steps are built from what it holds. --%>
              <Regent.Structure.dialog
                id="staking-recipient-dialog"
                class="stake-supply-dialog stake-recipient-dialog"
                aria-labelledby="staking-recipient-heading"
                phx-hook="InfoDialog"
              >
                <h2 id="staking-recipient-heading">Receiving address</h2>
                <Regent.Primitives.field id="staking-recipient" label="Address">
                  <input
                    id="staking-recipient"
                    name="receiver"
                    type="text"
                    maxlength="64"
                    value={@form.receiver}
                    autocomplete="off"
                    spellcheck="false"
                    autocapitalize="none"
                    placeholder="0x… address"
                    phx-debounce="200"
                    data-onchain-input="receiver"
                    aria-describedby="staking-recipient-error"
                    aria-invalid={to_string(@receiver_invalid)}
                  />
                </Regent.Primitives.field>

                <%!-- The error and the warning take turns in one slot the size of the
                     warning, so the window keeps one height. --%>
                <div class="stake-recipient-note">
                  <p class="stake-check" aria-hidden="true" inert>
                    <input type="checkbox" />
                    <span>
                      <.recipient_warning
                        id="staking-recipient-room-address"
                        address={"0x" <> String.duplicate("0", 40)}
                      />
                    </span>
                  </p>
                  <p
                    id="staking-recipient-error"
                    role="status"
                    data-visible={to_string(@receiver_invalid)}
                  >
                    Enter a valid Ethereum wallet address. ENS names, the zero address and the staking contract are not accepted.
                  </p>
                  <%!-- The words before and after the address each tick the box; the
                       address and its icons sit between them, outside both, and the box
                       is named by the sentence with the address read once. --%>
                  <div :if={@receiver} id="staking-recipient-warning" class="stake-check">
                    <input
                      id="staking-recipient-acknowledged"
                      name="acknowledged"
                      type="checkbox"
                      value="true"
                      checked={Steps.acknowledged?(@form)}
                      data-onchain-input="acknowledged"
                      aria-label={recipient_sentence(@receiver)}
                    />
                    <span id="staking-recipient-warning-text">
                      <.recipient_warning
                        id="staking-recipient-address"
                        address={@receiver}
                        for="staking-recipient-acknowledged"
                      />
                    </span>
                  </div>
                </div>

                <div class="stake-recipient-done">
                  <Regent.Primitives.button
                    id="staking-recipient-done"
                    variant="secondary"
                    type="button"
                    phx-click={JS.dispatch("regents:close", to: "#staking-recipient-dialog")}
                  >Done</Regent.Primitives.button>
                </div>
              </Regent.Structure.dialog>

              <%!-- Each line below keeps its room while it has nothing to say. --%>
              <p id="staking-amount-feedback" class="stake-line" role="status">
                {@amount_notice}
              </p>

              <%!-- Approve, when it is offered beside the next step, shares its row and
                   its size. A press that was not sent says why just under them. --%>
              <div class="stake-submit-row">
                <Regent.Primitives.button
                  :if={@signed_in && @approval_offered}
                  id="staking-approve"
                  variant="secondary"
                  class="stake-submit"
                  type="button"
                  data-approved={@approved}
                  data-onchain-step="approve"
                  data-confirming={OnchainSteps.confirming?(@presses, ~w(approve))}
                ><OnchainButton.label label="Approve REGENT" /></Regent.Primitives.button>
                <Regent.Primitives.button
                  id="staking-primary"
                  class="stake-submit"
                  type="button"
                  data-onchain-step={@signed_in && @next_step}
                  data-account-target={!@signed_in && "sign-in"}
                  data-confirming={OnchainSteps.confirming?(@presses, [@next_step])}
                ><OnchainButton.label label={primary_label(@next_step, @action)} /></Regent.Primitives.button>
                <OnchainSteps.notes id="staking-press-notice" press={@press_note} lost />
              </div>

              <p id="staking-approval-note" class="stake-line stake-approval-note">
                {@signed_in && @approval_note}
              </p>
              <.mismatch :if={@signed_in} id="staking-form-mismatch" note={@mismatch_note} />

              <div
                :if={@funding && @active == @funding.signer}
                id="staking-funding"
                phx-hook="StakeFunding"
                phx-update="ignore"
                data-review={Jason.encode!(@funding)}
                class="stake-funding"
              >
                <Regent.Primitives.button
                  type="button"
                  variant="secondary"
                  aria-expanded="false"
                  aria-controls="staking-funding-review"
                >Fund with another token</Regent.Primitives.button>
                <div id="staking-funding-review"></div>
              </div>

              <dl
                class="stake-preview"
                aria-label="Estimated position after action"
                data-room-only={is_nil(@preview)}
                inert={is_nil(@preview)}
              >
                <div>
                  <dt>Position after</dt><dd>
                    <TokenDisplay.amount amount={@preview && @preview.position} unit="REGENT" />
                  </dd>
                </div>
                <div>
                  <dt>Revenue share</dt><dd>{@preview && @preview.revenue_share}</dd>
                </div>
              </dl>
            </form>
          </div>
        </div>

        <.activity sent={@sent} myself={@myself} />
        <TransactionReceipt.receipt
          :if={@receipt}
          id="staking-receipt-dialog"
          title={receipt_title(@receipt)}
          summary={receipt_summary(@receipt)}
          hash={@receipt.hash}
          close_event="close_receipt"
          position={@receipt.position}
          figures={[
            %{label: "Your stake now", key: :staked, unit: "REGENT"},
            %{label: "USDC ready to claim", key: :claimable_usdc, unit: "USDC"}
          ]}
        />

        <dl
          id="staking-position"
          class="stake-position"
          phx-hook="MotionCount"
          data-variant={RegentsWeb.Motion.standard("count")}
        >
          <div>
            <dt>
              Wallet
              <Regent.Primitives.tip
                :if={is_integer(@staking.wallet_block_number)}
                id="staking-wallet-block"
                label="Base block"
              >
                Read at Base block #{TokenDisplay.count(@staking.wallet_block_number)}.
              </Regent.Primitives.tip>
            </dt>
            <dd>
              <Regent.Primitives.address
                id="staking-signer-wallet"
                address={@wallet}
                variant="compact"
              />
            </dd>
          </div>
          <div>
            <dt>Staked</dt><dd>
              <TokenDisplay.amount amount={@staking.wallet_stake_balance} unit="REGENT" />
            </dd>
          </div>
          <div>
            <dt>Available</dt><dd>
              <TokenDisplay.amount amount={@staking.wallet_token_balance} unit="REGENT" />
            </dd>
          </div>
        </dl>
        <p
          :if={@staking.wallet_block_number == :unavailable}
          id="staking-wallet-unread"
          class="stake-notice"
          role="status"
        >
          Your position could not be read. Every action still goes to your wallet.
        </p>

        <section class="stake-rewards" aria-labelledby="staking-rewards-heading">
          <div class="stake-rewards__head">
            <h3 id="staking-rewards-heading">Rewards</h3>
            <dl
              id="staking-rewards-figures"
              phx-hook="MotionCount"
              data-variant={RegentsWeb.Motion.standard("count")}
            >
              <div>
                <dt class="visually-hidden">Claimable USDC</dt><dd>
                  <TokenDisplay.amount amount={@staking.wallet_claimable_usdc} unit="USDC" />
                </dd>
              </div>
              <div>
                <dt class="visually-hidden">Claimable REGENT</dt><dd>
                  <TokenDisplay.amount amount={@staking.wallet_claimable_regent} unit="REGENT" />
                </dd>
              </div>
            </dl>
          </div>
          <div class="stake-claims">
            <Regent.Primitives.button
              :for={claim <- @claims}
              id={"staking-#{claim.action}"}
              variant="secondary"
              type="button"
              class={["stake-claim", is_nil(claim.reason) && "stake-claim-ready"]}
              data-claim={claim.action}
              data-onchain-step={@signed_in && claim.action}
              data-account-target={!@signed_in && "sign-in"}
              data-confirming={OnchainSteps.confirming?(@presses, [claim.action])}
            ><OnchainButton.label label={claim.label} /><span class="visually-hidden">{claim_state(
              claim.reason
            )}</span></Regent.Primitives.button>
          </div>
          <p id="staking-claim-note" class="stake-line" role="note">{@claim_note}</p>
          <.mismatch :if={@signed_in} id="staking-claims-mismatch" note={@mismatch_note} />
        </section>

        <div class="stake-footer">
          <Regent.Primitives.last_read
            id="stake-read"
            at={@staking.read_at}
            label="Read Base again"
            phx-click="refresh_data"
          />
        </div>
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :address, :string, required: true
  attr :for, :string, default: nil, doc: "the box the words tick"

  # Every character of the address, for the person to check, in fixed-width
  # letters, so every address takes the same room.
  defp recipient_warning(assigns) do
    assigns = assign(assigns, opening: @warning_before, closing: @warning_after)

    ~H"""
    <label for={@for}>{@opening}</label>
    <Regent.Primitives.address id={@id} address={@address} variant="full" />
    <label for={@for}>{@closing}</label>
    """
  end

  defp recipient_sentence(address), do: "#{@warning_before} #{address} #{@warning_after}"

  attr :id, :string, required: true
  attr :note, :list, default: nil

  defp mismatch(assigns) do
    ~H"""
    <p :if={@note} class="shell-sending-wallet" role="note">
      <OnchainSteps.note id={@id} parts={@note} />
    </p>
    """
  end

  attr :sent, :list, required: true
  attr :myself, :any, required: true

  # What happened to each press, newest first, read on Base by the server.
  defp activity(assigns) do
    ~H"""
    <section id="staking-activity" class="stake-activity">
      <SubmittedTransactions.list id="staking-activity" sent={@sent} myself={@myself} />
    </section>
    """
  end

  # The receipt's words for what Base confirmed.
  defp receipt_title(%{
         name: "stake",
         review: %{inputs: %{"for_other" => "true", "receiver" => receiver}} = review
       }),
       do: ["You staked #{amount(review)} REGENT for ", {:address, String.trim(receiver)}]

  defp receipt_title(%{name: "stake", review: review}),
    do: ["You staked #{amount(review)} REGENT"]

  defp receipt_title(%{name: "unstake", review: review}),
    do: ["You unstaked #{amount(review)} REGENT"]

  defp receipt_summary(%{name: "stake", review: %{inputs: %{"for_other" => "true"}}}),
    do:
      "Base confirmed it. The REGENT left your wallet, and the receiving address now owns this stake and earns its rewards."

  defp receipt_summary(%{name: "stake"}),
    do: "Base confirmed it. The REGENT left your wallet and is now staked, earning USDC revenue."

  defp receipt_summary(%{name: "unstake"}),
    do: "Base confirmed it. The REGENT is back in your wallet."

  defp amount_notice(%{staking: nil}), do: nil

  defp amount_notice(%{staking: staking, action: action, amount: amount}) do
    case amount |> String.trim() |> Stake.parse_amount() do
      {:ok, requested} -> staking |> Stake.limit_refusal(action, requested) |> limit_copy()
      {:error, _} -> blank_or_invalid(amount)
    end
  end

  defp blank_or_invalid(amount),
    do: if(String.trim(amount) == "", do: nil, else: "Enter an amount above zero.")

  defp limit_copy(nil), do: nil

  # Nothing here refuses the amount: the figure it would be checked against is
  # missing, and the wallet still decides.
  defp limit_copy(:chain_unavailable),
    do: "Not checked: your position could not be read."

  defp limit_copy(:staking_paused), do: "Staking is paused on Base right now."
  defp limit_copy(:amount_above_balance), do: "More REGENT than this wallet holds."

  defp limit_copy(:amount_above_capacity),
    do: "More than the staking contract can still take."

  defp limit_copy(:amount_above_stake), do: "More REGENT than this wallet has staked."

  defp position_preview(%{staking: nil}), do: nil

  defp position_preview(%{staking: staking, action: action, amount: amount}) do
    with {:ok, requested} <- Stake.parse_amount(amount),
         {:ok, current_position} <- atomic(staking.wallet_stake_balance_raw) do
      position =
        if action == "stake",
          do: current_position + requested,
          else: max(current_position - requested, 0)

      %{
        position: StakeLive.token_amount(position),
        revenue_share: revenue_share(position, staking.regent_total_supply_raw)
      }
    else
      _ -> nil
    end
  end

  # Revenue is accounted against the whole supply, so a staker's share of it is
  # their position over the total supply. Four decimals are always shown, the
  # fifth dropped rather than rounded up, as every other share on this page is.
  defp revenue_share(position, total_supply_raw) do
    case atomic(total_supply_raw) do
      {:ok, total_supply} when total_supply > 0 ->
        basis_hundredths = div(position * 1_000_000, total_supply)
        whole = div(basis_hundredths, 10_000)

        frac =
          basis_hundredths
          |> rem(10_000)
          |> Integer.to_string()
          |> String.pad_leading(4, "0")

        "#{whole}.#{frac}%"

      _unavailable ->
        "0.0000%"
    end
  end

  defp atomic(value) when is_binary(value) do
    case Integer.parse(value) do
      {amount, ""} -> {:ok, amount}
      _ -> :error
    end
  end

  defp atomic(_), do: :error

  # Every claim control is offered. The last reading from Base decides which of
  # them is lit, so a reward that is actually waiting stands out before the
  # contract answers for itself.
  defp claims(available) do
    for {action, label} <- @claims do
      %{action: action, label: label, reason: Map.get(available, action)}
    end
  end

  # A USDC claim the contract cannot pay yet is still offered and still reaches
  # the wallet; the reading says why it would come back.
  defp claim_note(%{"claim_usdc" => :usdc_rewards_short}), do: @usdc_rewards_short
  defp claim_note(_available), do: nil

  # The glow is a colour, so the same news is carried in the control's name for
  # anyone who does not see it.
  defp claim_state(nil), do: "(available)"
  defp claim_state(:no_claimable_usdc), do: "(nothing to claim)"
  defp claim_state(:no_regent_rewards), do: "(nothing to claim)"
  defp claim_state(:usdc_rewards_short), do: "(waiting on a treasury top-up)"
  defp claim_state(:regent_rewards_not_funded), do: "(waiting on a reward pool top-up)"
  defp claim_state(:staking_paused), do: "(staking paused)"
  defp claim_state(:amount_above_capacity), do: "(staking full)"
  defp claim_state(:chain_unavailable), do: "(couldn’t read Base)"

  # What the amount controls may fill in, or nothing at all when the figure they
  # would count from could not be read. Filling a box is not a wallet request,
  # so these two are the only controls on this page a reading ever quiets.
  defp spendable_figure(:unavailable), do: :unavailable
  defp spendable_figure(spendable), do: StakeLive.token_amount(spendable)

  defp fillable?(:unavailable, _portion), do: false
  defp fillable?(spendable, "half"), do: div(spendable, 2) > 0
  defp fillable?(spendable, "max"), do: spendable > 0

  defp wallet_ready?(staking, wallet) when is_map(staking) and is_binary(wallet),
    do: Map.get(staking, :wallet_address) == wallet

  defp wallet_ready?(_, _), do: false

  # The address the warning names: one a stake may go to, typed in while staking
  # for someone else.
  defp receiver(%{for_other: true, receiver: input}) do
    case Steps.other_address(input) do
      :error -> nil
      address -> address
    end
  end

  defp receiver(_form), do: nil

  # The other address a stake goes to once it is valid and its warning ticked.
  defp ready_receiver(form) do
    case Steps.receiver(form) do
      {:ok, address} when is_binary(address) -> address
      _signer_or_unready -> nil
    end
  end

  defp for_other_text(%{for_other: false}), do: "For a different address"

  defp for_other_text(form) do
    if ready_receiver(form), do: "For", else: "No address yet"
  end

  defp open_recipient, do: JS.dispatch("regents:open", to: "#staking-recipient-dialog")

  defp receiver_invalid?(%{for_other: true, receiver: input}),
    do: String.trim(input) != "" and Steps.other_address(input) == :error

  defp receiver_invalid?(_form), do: false

  defp primary_label("approve", _action), do: "Approve REGENT"
  defp primary_label(_step, action), do: "#{mode_label(action)} REGENT"

  defp modes, do: ~w(stake unstake)

  defp mode_label("stake"), do: "Stake"
  defp mode_label("unstake"), do: "Unstake"
end
