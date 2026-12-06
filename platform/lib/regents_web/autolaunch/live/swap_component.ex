defmodule RegentsWeb.Autolaunch.SwapComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.SwapForm

  alias RegentChain.Review
  alias Regents.Autolaunch.SwapActions
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths}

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
  def mount(socket) do
    OnchainSteps.mount(socket, &take_account/2,
      scope: nil,
      wallet: nil,
      signer: nil,
      mismatch: nil,
      revision: 0,
      portfolio: true
    )
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(%{refresh_review: id}, %{assigns: %{review: %{id: id}}} = socket),
    do: {:ok, rebuilt(socket, nil)}

  def update(%{refresh_review: _}, socket), do: {:ok, socket}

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

  defp reread(%{assigns: %{balances_read: asked}} = socket, asked), do: socket
  defp reread(socket, _), do: balanced(socket)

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
    {signer, socket} = OnchainSteps.follow_signer(socket, &closed/1)
    wallet = signer || socket.assigns.signed_in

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

  def handle_event("form-" <> rev, params, socket) do
    if rev == Integer.to_string(socket.assigns.revision),
      do: {:noreply, socket |> entered(params) |> estimated()},
      else: {:noreply, socket}
  end

  def handle_event("toggle_options", _, socket),
    do: {:noreply, assign(socket, options_open: !socket.assigns.options_open)}

  def handle_event("close_options", _, socket),
    do: {:noreply, assign(socket, options_open: false)}

  def handle_event("reverse", _, socket) do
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

  def handle_event("close_review", _, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  def handle_event("dismiss_swapped", _, socket), do: {:noreply, assign(socket, swapped: nil)}
  def handle_event(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_async(:estimate, {:ok, {asked, result}}, socket) do
    if asked == asked(socket),
      do:
        {:noreply,
         assign(socket,
           estimate: if(match?({:ok, _}, result), do: elem(result, 1), else: :unread)
         )},
      else: {:noreply, socket}
  end

  def handle_async(:estimate, {:exit, _}, socket),
    do: {:noreply, assign(socket, estimate: :unread)}

  def handle_async(:balances, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case {read, socket.assigns.balances} do
      {{:ok, b}, _} -> {:noreply, assign(socket, balances: b)}
      {{:error, _}, %{}} -> {:noreply, socket}
      {{:error, _}, _} -> {:noreply, assign(socket, balances: :unread)}
    end
  end

  def handle_async(:balances, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:balances, {:exit, _}, socket),
    do:
      {:noreply,
       if(is_map(socket.assigns.balances), do: socket, else: assign(socket, balances: :unread))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, swapped(socket, hash, OnchainSteps.receipt_logs(result))}

  defp reviewed(socket, params) do
    socket = entered(socket, params)
    request = Map.take(socket.assigns, [:launch, :direction, :amount, :protection])

    with {:ok, socket} <- built(socket, request, nil),
         do: {:ok, assign(socket, swapped: nil, options_open: false)}
  end

  defp built(socket, request, note) do
    case prepare(socket, request) do
      {:ok, prepared} ->
        {steps, socket} =
          OnchainSteps.with_approved(socket, approves(socket, request), prepared.steps)

        review = Review.new(socket.assigns.id, socket.assigns.signer, prepared.chain, steps)

        {:ok,
         socket
         |> assign(prepared: prepared, request: request, notice: nil, press_note: note)
         |> OnchainSteps.put_review(review)
         |> OnchainSteps.refresh_later()}

      {:error, :no_signer} ->
        {:error,
         assign(socket,
           notice:
             OnchainSteps.no_signer(socket.assigns, @copy.authentication_required, "this network")
         )}

      {:error, error} ->
        {:error, assign(socket, notice: OnchainSteps.refusal_copy(error, @copy))}
    end
  end

  defp approves(socket, %{launch: l, direction: d, amount: a}),
    do: {socket.assigns.signer, l.chain, l.auction.id, d, a}

  defp rebuilt(%{assigns: %{review: review, presses: presses}} = socket, note) do
    if OnchainSteps.pending?(presses, review) do
      OnchainSteps.refresh_later(socket)
    else
      {_built, socket} = built(socket, socket.assigns.request, note)
      socket
    end
  end

  defp prepare(%{assigns: %{signer: nil}}, _), do: {:error, :no_signer}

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
  defp estimate(%{} = e, field), do: Map.fetch!(e, field)
  defp estimate(:unread, :received), do: :unread
  defp estimate(_, _), do: nil
  defp asked(socket), do: Map.take(socket.assigns, [:direction, :amount, :revision])

  defp balanced(%{assigns: %{wallet: w, currency: c}} = socket)
       when is_binary(w) and is_binary(c) do
    %{launch: launch, current_human_id: id, balances: balances} = socket.assigns

    case Limits.spend(:wallet_read, {:human, id}) do
      :ok -> start_async(socket, :balances, fn -> {w, SwapActions.balances(launch, w)} end)
      :limited -> assign(socket, balances: balances || :unread)
    end
  end

  defp balanced(socket), do: assign(socket, balances: nil)

  defp confirmed(socket, %{name: "swap"} = entry), do: OnchainSteps.read_receipt(socket, entry)

  defp confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do: socket |> OnchainSteps.approval_landed(entry) |> rebuilt(nil)

  defp confirmed(socket, entry),
    do:
      if(OnchainSteps.asked_again?(socket.assigns, entry), do: rebuilt(socket, nil), else: socket)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = socket, %{name: name, review: %{id: id}}),
    do: rebuilt(socket, rebuilt_copy(name))

  defp step_reverted(socket, _), do: socket

  defp swapped(%{assigns: %{review: %{id: id}, prepared: prepared}} = socket, hash, logs) do
    case OnchainSteps.find_press(socket.assigns.presses, hash) do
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

      _ ->
        socket
    end
  end

  defp swapped(socket, _, _), do: socket

  defp swap_result(socket, %{direction: dir} = ctx, signer, logs) do
    result = SwapActions.result(ctx, signer, logs)

    if dir == :buy,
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
  defp action(_), do: :enter_amount

  defp purchased_stake_path(%{chain: :base, auction: auction}) do
    case Regents.Autolaunch.get_public_token_by_auction(auction.id, load: [:auction]) do
      {:ok, %{auction: a}} -> Paths.token_stake(a)
      _ -> nil
    end
  end

  defp purchased_stake_path(%{chain: :robinhood, auction: auction}) do
    case Regents.Autolaunch.get_robinhood_auction(auction.auction_address) do
      {:ok, %{token_address: t} = a} when is_binary(t) -> Paths.token_stake(a)
      _ -> nil
    end
  end

  defp held(%{} = balances, side), do: Map.fetch!(balances, side).shown
  defp held(_, _), do: nil

  defp portions(%{} = balances, side) do
    balance = Map.fetch!(balances, side)

    for {l, p} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}],
        do: {l, SwapActions.portion(balance, p)}
  end

  defp portions(_, _), do: []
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
  defp step_label("swap", _), do: "Confirm swap"

  defp reverted_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. The price may have moved: close this and review again."

  defp reverted_copy(_), do: "That step did not go through. Press again."

  defp rebuilt_copy("swap"),
    do:
      "The swap did not go through and nothing was swapped. This review now uses the current price: press again to send it."

  defp rebuilt_copy(approval), do: reverted_copy(approval)

  def entry_symbol(%{kind: :agent, chain_id: c, quote_token_symbol: "REGENT"}),
    do: if(base_chain?(c), do: "REGENT")

  def entry_symbol(%{kind: :stocks, chain_id: c, quote_token_address: a, quote_token_symbol: s})
      when is_binary(a) and a != "" and is_binary(s),
      do: if(base_chain?(c) and String.trim(s) != "", do: s)

  def entry_symbol(_), do: nil
  defp base_chain?(c), do: c in [8453, Regents.Autolaunch.Lab.chain_id()]
end
