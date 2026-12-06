defmodule RegentsWeb.Autolaunch.ConvertComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias RegentChain.{Address, Presses, Review}
  alias Regents.Autolaunch.Stocks.StakeActions
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent, TokenDisplay}
  alias RegentsWeb.Live.Session

  @copy %{
    authentication_required: "Sign in to convert from your wallet.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the review, so nothing was prepared. Review again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then review again.",
    chain_unavailable: "The fee contract could not be read just now. Try again in a moment.",
    invalid_chain_response: "The fee contract gave an incomplete answer. Try again in a moment.",
    lab_config_changed: "The network changed while this was prepared. Try again.",
    stake_unavailable: "This launch cannot be read right now.",
    amount_required: "Enter an amount above zero.",
    invalid_amount: "Enter an amount above zero.",
    invalid_decimal: "Enter an amount above zero.",
    amount_not_representable: "That amount has more decimal places than this stock supports.",
    amount_too_large: "That amount is too large to move at once.",
    not_converter: "Only the wallet chosen to sell REGENT's share can do this.",
    amount_above_share: "Less than that is waiting in REGENT's share.",
    no_route: "This stock has no conversion route yet.",
    price_unavailable:
      "The stock's Chainlink price is not answering right now. Turn off the 95% floor to sell with no minimum, or try again later."
  }
  @generic "That did not go through. Try again in a moment."
  @reverted "The conversion did not go through and nothing moved. Only the network fee was spent."

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(scope: nil, wallet: nil, signer: nil, mismatch: nil, revision: 0)}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    socket =
      socket
      |> assign(assigns)
      |> assign_new(:title, fn -> "REGENT's share" end)
      |> assign_new(:authenticated, fn -> false end)
      |> assign_new(:current_human_id, fn -> nil end)
      |> assign_new(:session_lease, fn -> nil end)
      |> scoped()
      |> OnchainSteps.adopt()

    {:ok, followed(socket)}
  end

  defp scoped(%{assigns: %{launch: %{chain: chain, auction: %{id: id}}}} = socket) do
    if socket.assigns.scope == {chain, id},
      do: socket,
      else:
        socket
        |> assign(scope: {chain, id}, amount: "", floor: true, error: nil, notice: nil, done: nil)
        |> closed()
  end

  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &followed/1)

  defp followed(socket) do
    %{linked: linked, active: active, signed_in: signed_in} = socket.assigns
    signer = OnchainSteps.signer(linked, active)

    socket
    |> assign(
      signer: signer,
      wallet: signer || signed_in,
      mismatch: OnchainSteps.mismatch_note(linked, active)
    )
    |> OnchainSteps.reviewed_for_signer(signer, &closed/1)
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :steps, steps(assigns))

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
                >
                  Max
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

        <StakeComponent.stake_review
          id={"#{@id}-review"}
          open={!!@review}
          title="Converting REGENT's share"
          facts={(@review && @prepared.facts) || []}
          steps={@steps}
          next_step={OnchainSteps.next_step(@steps)}
          notice={@press_note}
          target={@myself}
          signer={@review && @review.signer}
          chain_name={@review && @review.chain.name}
          mismatch={@mismatch}
        />
      </div>
    </section>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed()}

  def handle_event("form-" <> revision, params, socket) do
    if revision == Integer.to_string(socket.assigns.revision),
      do: {:noreply, entered(socket, params)},
      else: {:noreply, socket}
  end

  def handle_event("review", params, socket),
    do: {:noreply, socket |> entered(params) |> reviewed()}

  def handle_event("step_sent", params, socket),
    do: {:noreply, socket |> OnchainSteps.sent(params) |> assign(notice: nil)}

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :convert, "this network")}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  def handle_event("dismiss_done", _params, socket), do: {:noreply, assign(socket, done: nil)}
  def handle_event(_other, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket) do
    case socket.assigns.review do
      %{id: id} -> {:noreply, finished(socket, id, hash, OnchainSteps.receipt_logs(result))}
      nil -> {:noreply, socket}
    end
  end

  defp reviewed(socket) do
    request = %{
      kind: :convert,
      launch: socket.assigns.launch,
      amount: socket.assigns.amount,
      floor: socket.assigns.floor
    }

    case prepare(socket, request) do
      {:ok, prepared} ->
        review =
          Review.new(socket.assigns.id, socket.assigns.signer, prepared.chain, prepared.steps)

        socket
        |> assign(prepared: prepared, notice: nil, press_note: nil, done: nil)
        |> OnchainSteps.put_review(review)

      {:error, :no_signer} ->
        assign(socket,
          notice:
            OnchainSteps.no_signer(socket.assigns, @copy.authentication_required, "this network")
        )

      {:error, error} ->
        assign(socket, notice: Map.get(@copy, OnchainSteps.refusal(error), @generic))
    end
  end

  defp prepare(%{assigns: %{signer: nil}}, _request), do: {:error, :no_signer}

  defp prepare(socket, request),
    do: StakeActions.prepare(request, socket.assigns.signer, OnchainSteps.opts(socket))

  defp entered(socket, params) do
    amount = params |> Map.get("amount", socket.assigns.amount) |> OnchainSteps.limited()
    floor = Map.get(params, "floor", to_string(socket.assigns.floor)) == "true"

    assign(socket,
      amount: amount,
      floor: floor,
      error: OnchainSteps.decimal_error(amount),
      notice: nil
    )
  end

  defp confirmed(socket, entry) do
    send(self(), :reload_pool)
    OnchainSteps.read_receipt(socket, entry)
  end

  defp step_reverted(socket, entry) do
    OnchainSteps.rebuild_reverted(socket, entry, @reverted, fn socket ->
      send(self(), :reload_pool)
      socket |> closed() |> reviewed() |> OnchainSteps.rebuilt(@reverted)
    end)
  end

  defp finished(socket, id, hash, logs) do
    case Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)) do
      %{review: %{id: ^id}, name: name} ->
        done = if logs, do: StakeActions.result(socket.assigns.prepared.context, name, logs)
        socket |> assign(amount: "", notice: nil, done: done || %{}) |> closed()

      _other_review ->
        socket
    end
  end

  defp closed(socket),
    do:
      socket
      |> assign(prepared: nil, press_note: nil, revision: socket.assigns.revision + 1)
      |> OnchainSteps.put_review(nil)

  defp converter?(%{
         authenticated: true,
         wallet: wallet,
         pool: %{kind: :stocks, fees: %{regent: %{converter: converter}}}
       })
       when is_binary(wallet),
       do:
         Regents.Autolaunch.Prelaunch.read_only?() == false and Address.equal?(wallet, converter)

  defp converter?(_assigns), do: false

  defp steps(%{review: nil}), do: []

  defp steps(%{review: review, presses: presses}),
    do: Enum.map(review.steps, &OnchainSteps.step(presses, review, &1.step, "Confirm conversion"))

  defp sold_copy(d),
    do:
      "#{d["converted_units"]} #{d["currency_symbol"]} sold for #{d["dollar_units"]} #{d["dollar_symbol"]}, sent to REGENT's revenue"
end
