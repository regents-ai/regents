defmodule RegentsWeb.Autolaunch.SwapComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.SwapForm

  alias RegentChain.{Presses, Review}
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.SwapActions
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths}
  alias RegentsWeb.Live.Session

  @copy %{
    authentication_required: "Sign in to swap from your wallet.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the review, so nothing was prepared. Review again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then review again.",
    chain_unavailable: "The pool could not be read just now. Try again in a moment.",
    invalid_chain_response: "The pool gave an incomplete answer. Try again in a moment.",
    lab_config_changed: "The network changed while this was prepared. Try again.",
    lab_contract_missing: "Swapping is not available for this token yet.",
    swap_unavailable: "Swapping is not available for this token yet.",
    quote_unavailable: "The pool cannot fill this amount right now. Try a smaller amount.",
    amount_required: "Enter an amount above zero.",
    invalid_amount: "Enter an amount above zero.",
    invalid_decimal: "Enter an amount above zero.",
    amount_not_representable: "That amount has more decimal places than this token supports.",
    amount_too_large: "That amount is too large to swap at once.",
    amount_above_balance: "This wallet holds less than that.",
    protection_out_of_range: "Max slippage is a number from 1 to 10."
  }
  @generic "That did not go through. Try again in a moment."

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(scope: nil, wallet: nil, signer: nil, mismatch: nil, revision: 0, portfolio: true)}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(%{refresh_review: review_id}, socket) do
    case socket.assigns.review do
      %{id: ^review_id} -> {:ok, rebuilt(socket, nil)}
      _other -> {:ok, socket}
    end
  end

  def update(assigns, socket) do
    asked = socket.assigns[:balances_read]

    socket =
      socket
      |> assign(assigns)
      |> assign_new(:balances_read, fn -> 0 end)
      |> assign_new(:authenticated, fn -> false end)
      |> assign_new(:current_human_id, fn -> nil end)
      |> assign_new(:session_lease, fn -> nil end)
      |> assign_new(:image, fn -> nil end)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> OnchainSteps.adopt()

    scope = {assigns.launch.chain, assigns.launch.auction.id, assigns.currency}

    if socket.assigns.scope == scope,
      do: {:ok, socket |> followed() |> reread(asked)},
      else: {:ok, socket |> fresh(scope) |> followed() |> estimated()}
  end

  defp reread(%{assigns: %{balances_read: asked}} = socket, asked), do: socket
  defp reread(socket, _before), do: balanced(socket)

  defp fresh(socket, scope) do
    socket
    |> assign(
      scope: scope,
      direction: Map.get(socket.assigns, :start_direction, :buy),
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

  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &followed/1)

  defp followed(socket) do
    %{linked: linked, active: active, signed_in: signed_in} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    wallet = signer || signed_in

    socket =
      socket
      |> assign(signer: signer, mismatch: OnchainSteps.mismatch_note(linked, active))
      |> OnchainSteps.reviewed_for_signer(signer, &closed/1)

    if wallet == socket.assigns.wallet,
      do: socket,
      else: socket |> assign(wallet: wallet, balances: nil) |> balanced()
  end

  @impl true
  def render(assigns) do
    steps = steps(assigns)

    assigns =
      assign(assigns,
        steps: steps,
        next_step: if(assigns.review, do: OnchainSteps.next_step(steps))
      )

    ~H"""
    <div id={@id} class="token-swap" phx-hook="OnchainSteps">
      <.swap_done
        :if={@swapped}
        id={"#{@id}-swapped"}
        swapped={@swapped}
        stake_href={@swapped["stake_href"]}
        portfolio={@portfolio}
        dismiss_event="dismiss_swapped"
        target={@myself}
      />

      <div :if={@currency} class="token-swap__stack">
        <.swap_form
          id={"#{@id}-form-#{@revision}"}
          sell_symbol={if @direction == :buy, do: @currency, else: @symbol}
          buy_symbol={if @direction == :buy, do: @symbol, else: @currency}
          sell_image={if @direction == :sell, do: @image}
          buy_image={if @direction == :buy, do: @image}
          amount={@amount}
          estimated_output={estimate(@estimate, :received)}
          rate={estimate(@estimate, :rate)}
          sell_balance={held(@balances, if(@direction == :buy, do: :currency, else: :token))}
          buy_balance={held(@balances, if(@direction == :buy, do: :token, else: :currency))}
          balances_unread={@balances == :unread}
          error={@error || if(is_nil(@review), do: @notice)}
          protection={@protection}
          protection_error={@protection_error}
          options_open={@options_open}
          inert={!is_nil(@review)}
          action={action(assigns)}
          change_event={"form-#{@revision}"}
          submit_event="review_swap"
          reverse_event="reverse"
          options_event="toggle_options"
          close_options_event="close_options"
          portions={portions(@balances, if(@direction == :buy, do: :currency, else: :token))}
          target={@myself}
        />

        <.swap_review
          id={"#{@id}-review"}
          review={@review && @prepared.facts}
          sell_image={if @direction == :sell, do: @image}
          buy_image={if @direction == :buy, do: @image}
          steps={@steps}
          next_step={@next_step}
          reverted={reverted(@steps)}
          notice={@press_note}
          close_event="close_review"
          check_event="check_again"
          target={@myself}
          signer={@review && @review.signer}
          chain_name={@review && @review.chain.name}
          mismatch={@mismatch}
        />
      </div>

      <p :if={!@currency} class="token-swap__rate" role="status">
        Swapping is not available for this token yet.
      </p>
    </div>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed()}

  def handle_event("form-" <> revision, params, socket) do
    if revision == Integer.to_string(socket.assigns.revision),
      do: {:noreply, socket |> entered(params) |> estimated()},
      else: {:noreply, socket}
  end

  def handle_event("toggle_options", _params, socket),
    do: {:noreply, assign(socket, options_open: !socket.assigns.options_open)}

  def handle_event("close_options", _params, socket),
    do: {:noreply, assign(socket, options_open: false)}

  def handle_event("reverse", _params, socket) do
    {:noreply,
     assign(socket,
       direction: if(socket.assigns.direction == :buy, do: :sell, else: :buy),
       amount: "",
       error: nil,
       estimate: nil,
       notice: nil,
       revision: socket.assigns.revision + 1
     )}
  end

  def handle_event("review_swap", params, socket) do
    {_status, socket} = reviewed(socket, params)
    {:noreply, socket}
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :swap, "this network")}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  def handle_event("dismiss_swapped", _params, socket),
    do: {:noreply, assign(socket, swapped: nil)}

  def handle_event(_other, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async(:estimate, {:ok, {asked, result}}, socket) do
    if asked == asked(socket) do
      {:noreply,
       assign(socket, estimate: if(match?({:ok, _}, result), do: elem(result, 1), else: :unread))}
    else
      {:noreply, socket}
    end
  end

  def handle_async(:estimate, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, estimate: :unread)}

  def handle_async(:balances, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case {read, socket.assigns.balances} do
      {{:ok, balances}, _shown} -> {:noreply, assign(socket, balances: balances)}
      {{:error, _reason}, %{} = _last_read} -> {:noreply, socket}
      {{:error, _reason}, _none} -> {:noreply, assign(socket, balances: :unread)}
    end
  end

  def handle_async(:balances, {:ok, _other_wallet}, socket), do: {:noreply, socket}

  def handle_async(:balances, {:exit, _reason}, socket),
    do:
      {:noreply,
       if(is_map(socket.assigns.balances), do: socket, else: assign(socket, balances: :unread))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, swapped(socket, hash, OnchainSteps.receipt_logs(result))}

  defp reviewed(socket, params) do
    socket = entered(socket, params)

    request = %{
      launch: socket.assigns.launch,
      direction: socket.assigns.direction,
      amount: socket.assigns.amount,
      protection: socket.assigns.protection
    }

    with {:ok, socket} <- built(socket, request, nil),
         do: {:ok, assign(socket, swapped: nil, options_open: false)}
  end

  defp built(socket, request, note) do
    case prepare(socket, request) do
      {:ok, prepared} ->
        {steps, socket} =
          OnchainSteps.with_approved(socket, approves(socket, request), prepared.steps)

        review = Review.new(socket.assigns.id, socket.assigns.signer, prepared.chain, steps)

        socket =
          socket
          |> assign(prepared: prepared, request: request, notice: nil, press_note: note)
          |> OnchainSteps.put_review(review)
          |> OnchainSteps.refresh_later()

        {:ok, socket}

      {:error, :no_signer} ->
        {:error,
         assign(socket,
           notice:
             OnchainSteps.no_signer(socket.assigns, @copy.authentication_required, "this network")
         )}

      {:error, error} ->
        {:error, assign(socket, notice: Map.get(@copy, OnchainSteps.refusal(error), @generic))}
    end
  end

  defp approves(socket, %{launch: launch, direction: direction, amount: amount}),
    do: {socket.assigns.signer, launch.chain, launch.auction.id, direction, amount}

  defp rebuilt(%{assigns: %{review: review, presses: presses}} = socket, note) do
    if OnchainSteps.pending?(presses, review) do
      OnchainSteps.refresh_later(socket)
    else
      {_built, socket} = built(socket, socket.assigns.request, note)
      socket
    end
  end

  defp prepare(%{assigns: %{signer: nil}}, _request), do: {:error, :no_signer}

  defp prepare(socket, request),
    do: SwapActions.prepare(request, socket.assigns.signer, OnchainSteps.opts(socket))

  defp entered(socket, params) do
    amount = params |> Map.get("amount", socket.assigns.amount) |> OnchainSteps.limited()

    protection =
      params |> Map.get("protection", socket.assigns.protection) |> OnchainSteps.limited()

    socket
    |> assign(amount: amount, error: OnchainSteps.decimal_error(amount), notice: nil)
    |> protected(String.trim(protection))
  end

  defp protected(socket, typed) do
    case SwapActions.protection(typed) do
      {:ok, bps} ->
        assign(socket, protection: SwapActions.protection_percent(bps), protection_error: nil)

      {:error, _} ->
        assign(socket,
          protection: typed,
          protection_error: @copy.protection_out_of_range,
          options_open: true
        )
    end
  end

  defp estimated(%{assigns: %{error: nil, amount: amount}} = socket) when amount != "" do
    asked = asked(socket)
    request = %{launch: socket.assigns.launch, direction: asked.direction, amount: amount}

    socket
    |> assign(estimate: nil)
    |> start_async(:estimate, fn -> {asked, SwapActions.estimate(request)} end)
  end

  defp estimated(socket), do: assign(socket, estimate: nil)

  defp estimate(%{} = estimate, field), do: Map.fetch!(estimate, field)
  defp estimate(:unread, :received), do: :unread
  defp estimate(_none, _field), do: nil

  defp asked(socket),
    do: %{
      direction: socket.assigns.direction,
      amount: socket.assigns.amount,
      revision: socket.assigns.revision
    }

  defp balanced(%{assigns: %{wallet: wallet, currency: currency}} = socket)
       when is_binary(wallet) and is_binary(currency) do
    %{launch: launch, current_human_id: human_id, balances: balances} = socket.assigns

    case Limits.spend(:wallet_read, {:human, human_id}) do
      :ok ->
        start_async(socket, :balances, fn -> {wallet, SwapActions.balances(launch, wallet)} end)

      :limited ->
        assign(socket, balances: balances || :unread)
    end
  end

  defp balanced(socket), do: assign(socket, balances: nil)

  defp confirmed(socket, %{name: "swap", hash: hash, review: review}),
    do: start_async(socket, {:result, hash}, fn -> Client.receipt(review.chain, hash) end)

  defp confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do: socket |> OnchainSteps.approval_landed(entry) |> rebuilt(nil)

  defp confirmed(socket, entry),
    do:
      if(OnchainSteps.asked_again?(socket.assigns, entry), do: rebuilt(socket, nil), else: socket)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = socket, %{name: name, review: %{id: id}}),
    do: rebuilt(socket, rebuilt_copy(name))

  defp step_reverted(socket, _earlier_review), do: socket

  defp swapped(%{assigns: %{review: %{id: id}, prepared: prepared}} = socket, hash, logs) do
    case Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)) do
      %{review: %{id: ^id, signer: signer}} ->
        send(self(), :reload_pool)

        socket
        |> assign(
          amount: "",
          estimate: nil,
          notice: nil,
          swapped: logs && swap_result(socket, prepared.context, signer, logs)
        )
        |> closed()
        |> balanced()

      _other_review ->
        socket
    end
  end

  defp swapped(socket, _hash, _logs), do: socket

  defp swap_result(socket, %{direction: direction} = context, signer, logs) do
    result = SwapActions.result(context, signer, logs)

    if direction == :buy,
      do: Map.put(result, "stake_href", purchased_stake_path(socket.assigns.launch)),
      else: result
  end

  defp closed(socket) do
    socket
    |> assign(prepared: nil, request: nil, press_note: nil, revision: socket.assigns.revision + 1)
    |> OnchainSteps.put_review(nil)
  end

  defp action(%{read_only?: true}), do: :closed
  defp action(%{authenticated: false}), do: :sign_in
  defp action(%{amount: amount, error: nil}) when amount != "", do: :review
  defp action(_assigns), do: :enter_amount

  defp purchased_stake_path(%{chain: :base, auction: auction}) do
    case Regents.Autolaunch.get_public_token_by_auction(auction.id, load: [:auction]) do
      {:ok, %{auction: auction}} -> Paths.token_stake(auction)
      _ -> nil
    end
  end

  defp purchased_stake_path(%{chain: :robinhood, auction: auction}) do
    case Regents.Autolaunch.get_robinhood_auction(auction.auction_address) do
      {:ok, %{token_address: token} = auction} when is_binary(token) -> Paths.token_stake(auction)
      _ -> nil
    end
  end

  defp held(%{} = balances, side), do: Map.fetch!(balances, side).shown
  defp held(_unread, _side), do: nil

  defp portions(%{} = balances, side) do
    balance = Map.fetch!(balances, side)

    for {label, percent} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}],
        do: {label, SwapActions.portion(balance, percent)}
  end

  defp portions(_unread, _side), do: []

  defp steps(%{review: nil}), do: []

  defp steps(%{review: review, prepared: prepared, presses: presses} = assigns) do
    Enum.map(review.steps, fn %{step: name} ->
      entry = OnchainSteps.entry(presses, review, name)

      state =
        if OnchainSteps.approved?(assigns, name), do: :done, else: OnchainSteps.step_state(entry)

      %{name: name, label: step_label(name, prepared), state: state, entry: entry}
    end)
  end

  defp reverted(steps) do
    case Enum.find(steps, &(&1.state == :reverted)) do
      %{name: name} -> reverted_copy(name)
      nil -> nil
    end
  end

  defp step_label("token_approval", p), do: "Approve #{p.facts.sell_symbol}"
  defp step_label("permit2_approval", p), do: "Allow #{p.facts.sell_symbol} for this swap"
  defp step_label("swap", _p), do: "Confirm swap"

  defp reverted_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. The price may have moved: close this and review again."

  defp reverted_copy(_approval), do: "That step did not go through. Press again."

  defp rebuilt_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. This review now uses the current price: press again to send it."

  defp rebuilt_copy(approval), do: reverted_copy(approval)

  def entry_symbol(%{kind: :agent, chain_id: chain_id, quote_token_symbol: "REGENT"}) do
    if base_chain?(chain_id), do: "REGENT"
  end

  def entry_symbol(%{
        kind: :stocks,
        chain_id: chain_id,
        quote_token_address: address,
        quote_token_symbol: symbol
      })
      when is_binary(address) and address != "" and is_binary(symbol) do
    if base_chain?(chain_id) and String.trim(symbol) != "", do: symbol
  end

  def entry_symbol(_auction), do: nil

  defp base_chain?(chain_id), do: chain_id in [8453, Regents.Autolaunch.Lab.chain_id()]
end
