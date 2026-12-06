defmodule RegentsWeb.Autolaunch.SubjectWalletComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.StepState

  alias RegentChain.{Presses, Review}
  alias Regents.Autolaunch.{Lab, SubjectWalletActions}
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainSteps, TokenDisplay}
  alias RegentsWeb.Live.Session

  @assets [
    %{id: "usdc", key: :usdc},
    %{id: "regent", key: :regent},
    %{id: "subject", key: :subject}
  ]
  @copy %{
    authentication_required: "Sign in to use your wallet here.",
    wallet_read_limited: "Balances could not be read just now. Try again in a minute.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    chain_unavailable: "Base could not be read just now. Try again in a moment.",
    subject_not_found: "Payments are not open on this token yet.",
    subject_unavailable: "This token could not be read just now.",
    subject_not_on_base: "This token is not on Base.",
    review_network_mismatch: "Payments for this token are not open on this site's network.",
    subject_token_unavailable: "Payments are not open on this token yet.",
    subject_splitter_unavailable: "This token is not sharing revenue yet.",
    subject_treasury_unavailable: "This token has no treasury yet.",
    canonical_receiver_unavailable: "This token has no payment address yet.",
    receiver_not_canonical: "This payment address is not the launch's own. Nothing was prepared.",
    splitter_subject_mismatch: "This token's revenue split does not match it.",
    splitter_usdc_mismatch: "This token's revenue split does not match it.",
    splitter_regent_mismatch: "This token's revenue split does not match it.",
    splitter_treasury_mismatch: "This token's revenue split does not match its treasury.",
    receiver_splitter_mismatch: "This payment address does not belong to this token.",
    receiver_subject_mismatch: "This payment address does not belong to this token.",
    receiver_usdc_mismatch: "This payment address does not belong to this token.",
    receiver_regent_mismatch: "This payment address does not belong to this token.",
    receiver_treasury_mismatch: "This payment address does not belong to this token.",
    subject_wallet_preparation_unavailable: "Payments are not open on this token yet.",
    amount_above_balance: "That is more than this wallet holds.",
    nothing_to_sweep: "There is nothing waiting at the payment address right now.",
    invalid_amount: "Enter an amount using this asset's decimal places.",
    unsupported_asset: "Choose one of the listed assets."
  }
  @generic "That did not go through. Try again in a moment."
  @chips %{
    ready: "Ready",
    sent: "Sent",
    stalled: "Sent",
    done: "Confirmed",
    reverted: "Reverted",
    other: "Unresolved"
  }

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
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
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket),
    do: {:ok, socket |> assign(assigns) |> OnchainSteps.adopt() |> followed() |> read_state()}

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
              >
                Max
              </Regent.Primitives.button>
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
          >
            Review payment
          </Regent.Primitives.button>

          <div :if={@state.receiver} class="subject-wallet-waiting">
            <p class="subject-wallet-hint">
              Waiting at the payment address: {Map.get(@state.receiver.balances, asset_key(@asset))} {asset_label(
                asset_key(@asset),
                @symbol
              )}.
              Anyone can route it into the revenue split. You pay only the network fee, and nothing is sent to your wallet.
            </p>
            <Regent.Primitives.button type="submit" name="kind" value="sweep" variant="secondary">
              Route waiting {asset_label(asset_key(@asset), @symbol)}
            </Regent.Primitives.button>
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
              <.step_state state={chip(step)} />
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
          <SwapForm.wallet_step
            id={@id <> "-sender"}
            next_step={OnchainSteps.next_step(@steps)}
            steps={@steps}
            signer={@review && @review.signer}
            chain_name={@review && @review.chain.name}
            mismatch={@mismatch}
            check_event="check_again"
            target={@myself}
          />
          <Regent.Primitives.button
            type="button"
            phx-click="cancel_subject_wallet_review"
            phx-target={@myself}
            variant="secondary"
            hidden={!cancellable?(@steps)}
          >
            Cancel
          </Regent.Primitives.button>
          <Regent.Primitives.button
            type="button"
            phx-click="clear_subject_wallet_action"
            phx-target={@myself}
            variant="secondary"
            hidden={!finished?(@steps)}
          >
            Make another payment
          </Regent.Primitives.button>
        </section>
      </div>

      <p :if={!@authenticated} class="subject-wallet-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">Sign in to pay</Regent.Primitives.button>
      </p>
    </section>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed() |> read_state()}

  def handle_event("subject_form_changed", params, socket),
    do:
      {:noreply,
       assign(socket,
         amount: Map.get(params, "amount", socket.assigns.amount),
         asset: Map.get(params, "asset", socket.assigns.asset),
         notice: nil
       )}

  def handle_event("review_subject_action", params, socket) do
    case %{"pay" => :pay, "sweep" => :sweep}[params["kind"]] do
      nil -> {:noreply, socket}
      kind -> {:noreply, review(socket, kind, form_params(socket.assigns, params))}
    end
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket),
    do:
      {:noreply, OnchainSteps.failed(socket, params, :subject, Lab.network_name(Lab.chain_id()))}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("cancel_subject_wallet_review", _params, socket),
    do: {:noreply, withdrawn(socket)}

  def handle_event("clear_subject_wallet_action", _params, socket),
    do: {:noreply, socket |> assign(amount: "", routed: nil) |> withdrawn() |> reread()}

  @impl true
  def handle_async(:state, {:ok, {wallet, result}}, socket) do
    cond do
      wallet != shown_wallet(socket.assigns) ->
        {:noreply, socket}

      match?({:ok, _}, result) ->
        {:noreply, assign(socket, state: elem(result, 1))}

      true ->
        {:noreply,
         assign(socket, state: nil, notice: copy(OnchainSteps.refusal(elem(result, 1))))}
    end
  end

  def handle_async(:state, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, notice: @generic)}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, routed(socket, hash, OnchainSteps.receipt_logs(result))}

  defp take_account(socket, account),
    do: OnchainSteps.take_account(socket, account, &(&1 |> followed() |> read_state()))

  defp followed(socket) do
    %{linked: linked, active: active, presses: presses, review: review} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    socket = assign(socket, signer: signer, mismatch: OnchainSteps.mismatch_note(linked, active))

    if review && review.signer != signer && not started?(presses, review),
      do: withdrawn(socket),
      else: socket
  end

  defp shown_wallet(%{linked: linked, signed_in: own, active: active}),
    do: OnchainSteps.shown_wallet(linked, own, active)

  defp read_state(socket) do
    wallet = shown_wallet(socket.assigns)

    cond do
      is_nil(wallet) -> assign(socket, state: nil, state_for: nil)
      wallet == socket.assigns.state_for -> socket
      true -> start_state(socket, wallet)
    end
  end

  defp reread(socket) do
    case shown_wallet(socket.assigns) do
      nil -> socket
      wallet -> start_state(socket, wallet)
    end
  end

  defp start_state(socket, wallet) do
    auction_id = socket.assigns.auction_id

    case Limits.spend(:wallet_read, reader(socket.assigns)) do
      :ok ->
        socket
        |> assign(state_for: wallet)
        |> start_async(:state, fn ->
          {wallet, SubjectWalletActions.wallet_state(auction_id, wallet)}
        end)

      :limited when is_nil(socket.assigns.state) ->
        assign(socket, notice: copy(:wallet_read_limited))

      :limited ->
        socket
    end
  end

  defp reader(%{current_human_id: id}) when is_integer(id), do: {:human, id}
  defp reader(%{client_key: key}), do: {:client, key}

  defp review(%{assigns: %{signer: nil}} = socket, _kind, _params),
    do:
      assign(socket,
        notice: OnchainSteps.no_signer(socket.assigns, @copy.authentication_required, nil)
      )

  defp review(%{assigns: %{signer: signer}} = socket, kind, params) do
    case SubjectWalletActions.prepare(
           socket.assigns.auction_id,
           signer,
           kind,
           params,
           OnchainSteps.opts(socket)
         ) do
      {:ok, prepared} ->
        review = Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps)

        socket
        |> assign(
          prepared: prepared,
          routed: nil,
          notice: nil,
          press_note: nil,
          reviews: Map.put(socket.assigns.reviews, review.id, prepared)
        )
        |> OnchainSteps.put_review(review)

      {:error, error} ->
        assign(socket, notice: copy(OnchainSteps.refusal(error)))
    end
  end

  defp withdrawn(socket), do: socket |> assign(prepared: nil) |> OnchainSteps.put_review(nil)

  defp confirmed(socket, %{name: "action"} = entry), do: OnchainSteps.read_receipt(socket, entry)
  defp confirmed(socket, _approval), do: socket

  defp step_reverted(%{assigns: %{prepared: %{facts: facts}}} = socket, %{name: name} = entry) do
    note = reverted_copy(name)
    params = %{"asset" => asset_id(facts.asset), "amount" => facts.amount}

    OnchainSteps.rebuild_reverted(socket, entry, note, fn socket ->
      socket |> withdrawn() |> review(facts.kind, params) |> OnchainSteps.rebuilt(note)
    end)
  end

  defp step_reverted(socket, _closed_review), do: socket

  defp routed(socket, hash, logs) do
    with %{review: %{id: id}} <-
           Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)),
         %{facts: facts} <- Map.get(socket.assigns.reviews, id) do
      socket |> assign(routed: logs && SubjectWalletActions.result(facts, logs)) |> reread()
    else
      _other -> socket
    end
  end

  defp steps(%{review: %{} = review, prepared: prepared, presses: presses, symbol: symbol}) do
    Enum.map(review.steps, fn %{step: name} ->
      OnchainSteps.step(presses, review, name, step_label(name, prepared.facts, symbol))
    end)
  end

  defp steps(_assigns), do: []

  defp started?(presses, review),
    do: Enum.any?(review.steps, &OnchainSteps.entry(presses, review, &1.step))

  defp chip(%{state: state}), do: Map.fetch!(@chips, state)
  defp finished?([]), do: false
  defp finished?(steps), do: Enum.all?(steps, &(&1.state == :done))
  defp cancellable?([]), do: false

  defp cancellable?(steps),
    do: not finished?(steps) and not Enum.any?(steps, &(&1.state in [:sent, :stalled]))

  defp progress_copy(steps, review) do
    case steps |> Enum.filter(&(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{review.chain.name} has not confirmed this yet. Check again, or look in your wallet activity."

      %{name: "approval"} ->
        "Allowing the spend…"

      %{name: _action} ->
        "Paying into the revenue split…"

      nil ->
        nil
    end
  end

  defp reverted_copy("approval"),
    do: "That approval did not go through. Only the network fee was spent."

  defp reverted_copy(_action),
    do: "That did not go through, so nothing moved. Only the network fee was spent."

  defp step_label("approval", facts, symbol),
    do: "Allow #{asset_label(facts.asset, symbol)} to be spent"

  defp step_label("action", facts, _symbol), do: title(facts.kind)
  defp title(:pay), do: "Pay"
  defp title(:sweep), do: "Route the waiting balance"

  defp share_copy(
         %{allocation: %{gross: g, skim: s, net: n, stakers: st, treasury: tr}, asset: asset},
         symbol
       ) do
    shown = &"#{SubjectWalletActions.units(&1, asset)} #{asset_label(asset, symbol)}"

    "Of this #{shown.(g)}, #{shown.(s)} goes to the protocol. As things stand right now, the remaining #{shown.(n)} divides into #{shown.(st)} for everyone staking #{symbol} and #{shown.(tr)} for its treasury. If staking changes before this goes through, those last two amounts change with it."
  end

  defp asset_key(id), do: Enum.find_value(@assets, &(&1.id == id && &1.key))
  defp asset_id(key), do: Enum.find_value(@assets, &(&1.key == key && &1.id))
  defp asset_label(:subject, symbol), do: symbol
  defp asset_label(:usdc, _symbol), do: "USDC"
  defp asset_label(:regent, _symbol), do: "REGENT"

  defp form_params(assigns, params),
    do: %{
      "asset" => Map.get(params, "asset", assigns.asset),
      "amount" => Map.get(params, "amount", assigns.amount)
    }

  defp maximum(asset, %{balances: balances}), do: Map.get(balances, asset_key(asset), "")
  defp maximum(_asset, _unread), do: ""
  defp copy(reason), do: Map.get(@copy, reason, @generic)
end
