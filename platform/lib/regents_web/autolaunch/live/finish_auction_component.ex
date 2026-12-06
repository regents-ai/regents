defmodule RegentsWeb.Autolaunch.FinishAuctionComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.FinishActions
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.OnchainSteps

  @impl true
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        signer: nil,
        mismatch: nil,
        launch: nil,
        unread: false
      )

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    seen = Map.fetch(socket.assigns, :observed)
    socket = socket |> assign(assigns) |> OnchainSteps.adopt() |> followed()
    {:ok, if(read_again?(seen, socket.assigns), do: read(socket), else: socket)}
  end

  defp read_again?(:error, _), do: true
  defp read_again?({:ok, seen}, %{observed: seen}), do: false
  defp read_again?(_, %{unread: true}), do: true
  defp read_again?(_, %{launch: launch}), do: match?(%{blocked: :finish_not_open}, launch)

  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &followed/1)

  defp followed(socket) do
    signer = OnchainSteps.signer(socket)
    socket = OnchainSteps.assign_mismatch(socket)

    if signer == socket.assigns.signer,
      do: socket,
      else: socket |> assign(signer: signer) |> reviewed()
  end

  @impl true
  def render(assigns) do
    step = step(assigns)
    blocked = blocked(assigns.launch)
    chain = chain_name(assigns)

    assigns =
      assign(assigns,
        steps: if(step && !blocked, do: [step], else: []),
        next_step: next_step(step, blocked),
        blocked: blocked,
        chain_name: chain,
        progress: progress(step, chain)
      )

    ~H"""
    <section
      id={@id}
      class="finish-auction"
      phx-hook="OnchainSteps"
      data-onchain-prepare
      aria-label="Finish this auction"
    >
      <h3>Finish this auction</h3>
      <p class="finish-auction__about">
        Finishing opens the pool, or opens refunds if the minimum wasn't met. Anyone can do it for the network fee.
      </p>
      <p class="finish-auction__line" role="status" aria-live="polite">
        {line(@blocked, @progress, @unread, @launch)}
      </p>
      <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
      <SwapForm.wallet_step
        id={@id <> "-sender"}
        next_step={@next_step}
        steps={@steps}
        reverted={reverted(@steps)}
        signer={@review && @review.signer}
        chain_name={@chain_name}
        mismatch={@mismatch}
        check_event="check_again"
        target={@myself}
      />
      <Regent.Primitives.button type="button" class="token-swap__submit" disabled hidden={!@blocked}>
        Finish auction
      </Regent.Primitives.button>
    </section>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed()}

  def handle_event("prepare_and_send", %{"form" => _}, socket) do
    socket = read_now(socket)

    case socket.assigns do
      %{review: %{} = review, launch: %{blocked: nil}} ->
        {:reply, %{review: review, send: "finish"}, socket}

      _ ->
        {:reply, %{}, socket}
    end
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket),
    do:
      {:noreply, OnchainSteps.failed(socket, params, :finish_auction, chain_name(socket.assigns))}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  @impl true
  def handle_async(:launch, {:ok, read}, socket), do: {:noreply, took(socket, read)}
  def handle_async(:launch, {:exit, _}, socket), do: {:noreply, assign(socket, unread: true)}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &reread/2, &reread/2)}

  defp read(socket) do
    auction = socket.assigns.auction
    start_async(socket, :launch, fn -> FinishActions.read(auction) end)
  end

  defp reread(socket, _entry), do: read(socket)

  defp read_now(%{assigns: %{launch: %{blocked: :finish_not_open}}} = socket),
    do: took(socket, FinishActions.read(socket.assigns.auction))

  defp read_now(%{assigns: %{launch: l}} = socket) when is_map(l) or l == :no_launch, do: socket
  defp read_now(socket), do: took(socket, FinishActions.read(socket.assigns.auction))

  defp took(socket, {:ok, launch}),
    do: socket |> assign(launch: launch, unread: false) |> reviewed()

  defp took(socket, {:error, :launch_not_found}),
    do: socket |> assign(launch: :no_launch, unread: false) |> reviewed()

  defp took(socket, {:error, :chain_unavailable}), do: assign(socket, unread: true)

  defp reviewed(%{assigns: %{signer: signer, launch: %{chain: chain, steps: steps}}} = socket)
       when is_binary(signer),
       do: OnchainSteps.put_review(socket, Review.new(socket.assigns.id, signer, chain, steps))

  defp reviewed(socket), do: OnchainSteps.put_review(socket, nil)

  defp step(%{review: %{} = r, presses: p}),
    do: OnchainSteps.step(p, r, "finish", "Finish auction")

  defp step(_), do: nil

  defp next_step(_, blocked) when is_binary(blocked), do: nil
  defp next_step(nil, nil), do: %{name: "finish", label: "Finish auction"}
  defp next_step(%{state: s} = step, nil) when s in [:ready, :reverted, :other], do: step
  defp next_step(_, nil), do: nil

  defp blocked(%{blocked: :finish_not_open, migration_block: b}),
    do: "Finishing opens at block #{b}."

  defp blocked(%{blocked: :auction_finished}),
    do: "This auction is finished. The page shows the result shortly."

  defp blocked(:no_launch), do: "This auction has no launch to finish."
  defp blocked(_), do: nil

  defp progress(%{state: :sent}, _), do: "Finishing the auction…"

  defp progress(%{state: :stalled}, c),
    do: "#{c} has not confirmed this yet. Check again, or look in your wallet activity."

  defp progress(%{state: :other}, _),
    do:
      "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

  defp progress(%{state: :done}, _), do: "Finished. The page shows the result shortly."
  defp progress(_, _), do: nil

  defp line(b, _, _, _) when is_binary(b), do: b
  defp line(nil, p, _, _) when is_binary(p), do: p
  defp line(nil, nil, true, _), do: "The auction could not be read just now."
  defp line(nil, nil, false, nil), do: "Reading the auction…"
  defp line(nil, nil, false, _), do: "Ready to finish."

  defp reverted(steps) do
    if Enum.any?(steps, &(&1.state == :reverted)),
      do: "That did not go through. Only the network fee was spent. Press again."
  end

  defp chain_name(%{launch: %{chain: %{name: name}}}), do: name
  defp chain_name(%{auction: %{chain_id: chain_id}}), do: Client.network_name(chain_id)
end
