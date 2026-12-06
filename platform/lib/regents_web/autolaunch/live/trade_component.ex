defmodule RegentsWeb.Autolaunch.TradeComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regent.Primitives, as: P
  alias RegentChain.Review
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Trade.{Answer, Catalog, Steps}
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}
  alias RegentsWeb.Live.Session

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(reviewed: nil, landed: MapSet.new(), openings: 0, notice: nil, mismatch: nil)}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    pair? = pair_changed?(socket.assigns, assigns)
    inputs? = pair? or quote_inputs_changed?(socket.assigns, assigns)

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> reset_on_change(pair?, inputs?)

    {:ok, socket |> OnchainSteps.adopt() |> sync_signer()}
  end

  defp pair_changed?(c, i),
    do:
      c[:chain] not in [nil, i.chain] or c[:sell] not in [nil, i.sell] or
        c[:buy] not in [nil, i.buy]

  defp quote_inputs_changed?(c, i) do
    c[:amount] not in [nil, i.amount] or c[:slippage_bps] not in [nil, i.slippage_bps] or
      (not is_nil(c[:review]) and i[:quote_ready?] == false)
  end

  defp reset_on_change(socket, true, _), do: socket |> closed() |> assign(notice: nil)

  defp reset_on_change(socket, false, true),
    do: socket |> closed(socket.assigns.landed) |> assign(notice: nil)

  defp reset_on_change(socket, false, false), do: socket

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> sync_signer()}

  def handle_event("refresh_funds", _params, socket) do
    if socket.assigns[:balance_wallet],
      do: send(self(), {:trade_wallet, socket.assigns.balance_wallet})

    {:noreply, socket}
  end

  def handle_event("review", _params, socket) do
    cond do
      MapSet.member?(socket.assigns.landed, "swap_hop_1") ->
        {:noreply, socket}

      Regents.Autolaunch.Prelaunch.read_only?() ->
        {:noreply, assign(socket, read_only?: true, notice: "Autolaunch opens soon.")}

      true ->
        {:noreply, open_review(socket)}
    end
  end

  def handle_event("step_sent", params, socket) do
    if OnchainSteps.followed?(socket.assigns.presses, params["transaction_hash"]),
      do: {:noreply, socket},
      else: {:noreply, OnchainSteps.sent(socket, params)}
  end

  def handle_event("step_failed", params, socket),
    do:
      {:noreply,
       OnchainSteps.failed(socket, params, nil, Catalog.chain_name(socket.assigns.chain))}

  def handle_event("check_again", params, socket) do
    if OnchainSteps.stalled?(socket.assigns.presses, params["hash"]),
      do: {:noreply, OnchainSteps.check_again(socket, params["hash"])},
      else: {:noreply, socket}
  end

  def handle_event("close_review", _params, %{assigns: %{review: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  @impl true
  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  defp open_review(socket) do
    case OnchainSteps.signer(socket.assigns.linked, socket.assigns.active) do
      nil ->
        assign(socket,
          notice:
            OnchainSteps.no_signer(
              socket.assigns,
              "Sign in to review and sign swaps from your wallet.",
              Catalog.chain_name(socket.assigns.chain)
            )
        )

      signer ->
        prepare_and_open(socket, signer)
    end
  end

  defp prepare_and_open(socket, signer) do
    %{chain: chain, current_human_id: human_id} = socket.assigns

    request =
      socket.assigns
      |> Map.take([:chain, :sell, :buy, :amount, :slippage_bps])
      |> Map.put(:signer, signer)

    case Steps.prepare_for_actor(request, %Human{human_account_id: human_id}) do
      {:ok, %{blocked: nil} = prepared} ->
        start_review(socket, signer, prepared)

      {:ok, %{blocked: :not_enough_balance} = prepared} ->
        assign(socket,
          notice:
            "Not enough #{prepared.quote.sell.symbol} on #{Catalog.chain_name(chain)} (wallet holds #{Steps.formatted_balance(prepared)})."
        )

      {:error, reason} ->
        {_status, message} = Answer.refusal(reason)
        assign(socket, notice: message)
    end
  end

  defp start_review(socket, signer, prepared) do
    openings = socket.assigns.openings + 1

    review =
      Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps, %{
        "opening" => Integer.to_string(openings)
      })

    send(self(), {:trade_review, true})

    socket
    |> assign(
      reviewed: prepared,
      landed: MapSet.new(),
      openings: openings,
      notice: nil,
      press_note: nil
    )
    |> OnchainSteps.put_review(review)
  end

  defp confirmed(socket, %{review: %{id: id}, name: name}) do
    case socket.assigns.review do
      %{id: ^id} ->
        socket = assign(socket, landed: MapSet.put(socket.assigns.landed, name))

        if Enum.all?(steps(socket.assigns), &(&1.state == :done)),
          do: finished(socket),
          else: socket

      _other ->
        socket
    end
  end

  defp step_reverted(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry) do
    if MapSet.member?(socket.assigns.landed, "swap_hop_1") do
      buy = socket.assigns.reviewed.quote.buy.symbol

      failed =
        case entry.name do
          "usdg_approval" -> "The USDG approval reverted."
          "swap_hop_2" -> "The second swap reverted."
          _ -> "A repeat transaction reverted."
        end

      notice =
        "The first swap settled into USDG. #{failed} Check your USDG balance and any pending transactions, then request a fresh USDG → #{buy} quote to resume."

      socket |> closed(socket.assigns.landed) |> assign(notice: notice)
    else
      note = "This step reverted."

      OnchainSteps.rebuild_reverted(socket, entry, note, fn socket ->
        socket |> closed() |> open_review() |> OnchainSteps.rebuilt(note)
      end)
    end
  end

  defp step_reverted(socket, _earlier_review), do: socket

  defp finished(socket) do
    q = socket.assigns.reviewed.quote

    send(
      self(),
      {:trade_done,
       %{
         title: "Swapped #{q.sell.symbol} → #{q.buy.symbol}",
         line:
           "Routed #{q.formatted_in} #{q.sell.symbol} → ~#{q.best.formatted_out} #{q.buy.symbol} via #{q.best.label}."
       }}
    )

    closed(socket)
  end

  defp closed(socket, landed \\ MapSet.new()) do
    if socket.assigns[:review] != nil or socket.assigns[:reviewed] != nil,
      do: send(self(), {:trade_review, false})

    socket
    |> assign(reviewed: nil, landed: landed, press_note: nil)
    |> OnchainSteps.put_review(nil)
  end

  defp take_account(socket, account),
    do: OnchainSteps.take_account(socket, account, &sync_signer/1)

  defp sync_signer(socket) do
    signer = OnchainSteps.signer(socket.assigns.linked, socket.assigns.active)

    socket
    |> assign(mismatch: OnchainSteps.mismatch_note(socket.assigns.linked, socket.assigns.active))
    |> OnchainSteps.reviewed_for_signer(signer, &closed(&1, &1.assigns.landed))
    |> sync_balance_wallet()
  end

  defp sync_balance_wallet(socket) do
    %{linked: linked, signed_in: primary, active: active} = socket.assigns
    wallet = if is_list(linked), do: OnchainSteps.shown_wallet(linked, primary, active)

    if connected?(socket) and socket.assigns[:balance_wallet] != wallet,
      do: send(self(), {:trade_wallet, wallet})

    assign(socket, balance_wallet: wallet)
  end

  defp steps(assigns),
    do:
      OnchainSteps.tracked_steps(
        assigns,
        ["token_approval"],
        &step_label(&1, assigns.reviewed.quote)
      )

  defp step_label("token_approval", q), do: "Approve #{q.sell.symbol}"
  defp step_label("usdg_approval", _q), do: "Approve USDG"
  defp step_label("swap", q), do: "Swap via #{q.best.protocol}"
  defp step_label("swap_hop_1", q), do: "Swap #{q.sell.symbol} → USDG"
  defp step_label("swap_hop_2", q), do: "Swap USDG → #{q.buy.symbol}"
  defp step_label(name, _q), do: name

  defp facts(%{quote: q}) do
    [
      ["Sell", "#{q.formatted_in} #{q.sell.symbol}"],
      ["Estimated receive", "#{q.best.formatted_out} #{q.buy.symbol}"],
      ["Minimum receive", "#{q.formatted_min_out} #{q.buy.symbol}"],
      ["Route", q.best.label],
      ["Network", Catalog.chain_name(q.chain)]
    ]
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
    <section id={@id} class="trade-panel" phx-hook="OnchainSteps">
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="trade-panel__cta" inert={!is_nil(@review)}>
          <P.button
            :if={@read_only?}
            type="button"
            variant="secondary"
            class="token-swap__submit token-swap__submit--idle"
            disabled
          >
            Swapping opens soon
          </P.button>
          <P.button
            :if={!@read_only? and @linked != nil}
            id={"#{@id}-review"}
            type="button"
            class="token-swap__submit"
            disabled={!@quote_ready? or MapSet.member?(@landed, "swap_hop_1")}
            phx-click="review"
            phx-target={@myself}
            data-press="motion"
            phx-mounted={JS.ignore_attributes("style")}
          >
            <span class="site-glint" aria-hidden="true"></span>Review swap steps
          </P.button>
          <P.button
            :if={!@read_only? and @linked == nil}
            type="button"
            class="token-swap__submit"
            data-account-target="sign-in"
          >
            Sign in to swap
          </P.button>
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice && is_nil(@review)} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <StakeComponent.stake_review
          id={"#{@id}-review-panel"}
          open={!!@review}
          title={@reviewed && "Swap #{@reviewed.quote.sell.symbol} → #{@reviewed.quote.buy.symbol}"}
          facts={(@reviewed && facts(@reviewed)) || []}
          steps={@steps}
          next_step={@next_step}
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
end
