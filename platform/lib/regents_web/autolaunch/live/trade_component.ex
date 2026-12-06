defmodule RegentsWeb.Autolaunch.TradeComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.JS
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Trade.{Answer, Catalog, Steps}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}

  @impl true
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        reviewed: nil,
        landed: MapSet.new(),
        openings: 0,
        notice: nil,
        mismatch: nil
      )

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, socket) do
    pair? = Enum.any?([:chain, :sell, :buy], &(socket.assigns[&1] not in [nil, assigns[&1]]))

    inputs? =
      pair? or
        Enum.any?([:amount, :slippage_bps], &(socket.assigns[&1] not in [nil, assigns[&1]])) or
        (not is_nil(socket.assigns[:review]) and assigns[:quote_ready?] == false)

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> reset_on_change(pair?, inputs?)

    {:ok, socket |> OnchainSteps.adopt() |> sync_signer()}
  end

  defp reset_on_change(s, true, _), do: closed(s) |> assign(notice: nil)
  defp reset_on_change(s, false, true), do: closed(s, s.assigns.landed) |> assign(notice: nil)
  defp reset_on_change(s, false, false), do: s

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &sync_signer/1,
      sent_if_new: true,
      stalled_only: true,
      network: if(c = s.assigns[:chain], do: Catalog.chain_name(c), else: "Base")
    )
  end

  def handle_event("refresh_funds", _, s) do
    if s.assigns[:balance_wallet], do: send(self(), {:trade_wallet, s.assigns.balance_wallet})
    {:noreply, s}
  end

  def handle_event("review", _, s) do
    cond do
      MapSet.member?(s.assigns.landed, "swap_hop_1") ->
        {:noreply, s}

      Regents.Autolaunch.Prelaunch.read_only?() ->
        {:noreply, assign(s, read_only?: true, notice: "Autolaunch opens soon.")}

      true ->
        {:noreply, open_review(s)}
    end
  end

  def handle_event("close_review", _, %{assigns: %{review: nil}} = s), do: {:noreply, s}
  def handle_event("close_review", _, s), do: {:noreply, closed(s) |> assign(notice: nil)}

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  defp open_review(s) do
    case OnchainSteps.signer(s) do
      nil ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Sign in to review and sign swaps from your wallet.",
              Catalog.chain_name(s.assigns.chain)
            )
        )

      sig ->
        prepare_and_open(s, sig)
    end
  end

  defp prepare_and_open(s, sig) do
    %{chain: ch, current_human_id: id} = s.assigns

    req =
      s.assigns
      |> Map.take([:chain, :sell, :buy, :amount, :slippage_bps])
      |> Map.put(:signer, sig)

    case Steps.prepare_for_actor(req, %Human{human_account_id: id}) do
      {:ok, %{blocked: nil} = p} ->
        send(self(), {:trade_review, true})
        OnchainSteps.start_review(s, sig, p)

      {:ok, %{blocked: :not_enough_balance} = p} ->
        assign(s,
          notice:
            "Not enough #{p.quote.sell.symbol} on #{Catalog.chain_name(ch)} (wallet holds #{Steps.formatted_balance(p)})."
        )

      {:error, r} ->
        assign(s, notice: elem(Answer.refusal(r), 1))
    end
  end

  defp confirmed(s, %{review: %{id: id}, name: n}),
    do: OnchainSteps.land_step(s, id, n, &steps/1, &finished/1)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e) do
    if MapSet.member?(s.assigns.landed, "swap_hop_1") do
      buy = s.assigns.reviewed.quote.buy.symbol

      failed =
        Map.get(
          %{
            "usdg_approval" => "The USDG approval reverted.",
            "swap_hop_2" => "The second swap reverted."
          },
          e.name,
          "A repeat transaction reverted."
        )

      notice =
        "The first swap settled into USDG. #{failed} Check your USDG balance and any pending transactions, then request a fresh USDG → #{buy} quote to resume."

      s |> closed(s.assigns.landed) |> assign(notice: notice)
    else
      note = "This step reverted."

      OnchainSteps.rebuild_reverted(
        s,
        e,
        note,
        &(&1 |> closed() |> open_review() |> OnchainSteps.rebuilt(note))
      )
    end
  end

  defp step_reverted(s, _), do: s

  defp finished(s) do
    q = s.assigns.reviewed.quote

    send(
      self(),
      {:trade_done,
       %{
         title: "Swapped #{q.sell.symbol} → #{q.buy.symbol}",
         line:
           "Routed #{q.formatted_in} #{q.sell.symbol} → ~#{q.best.formatted_out} #{q.buy.symbol} via #{q.best.label}."
       }}
    )

    closed(s)
  end

  defp closed(s, landed \\ MapSet.new()) do
    if s.assigns[:review] != nil or s.assigns[:reviewed] != nil,
      do: send(self(), {:trade_review, false})

    OnchainSteps.close_review(s, landed: landed)
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync_signer/1)

  defp sync_signer(s) do
    sig = OnchainSteps.signer(s)
    w = OnchainSteps.linked_wallet(s.assigns)
    if connected?(s) and s.assigns[:balance_wallet] != w, do: send(self(), {:trade_wallet, w})

    s
    |> OnchainSteps.assign_mismatch()
    |> OnchainSteps.reviewed_for_signer(sig, &closed(&1, &1.assigns.landed))
    |> assign(balance_wallet: w)
  end

  defp steps(a),
    do: OnchainSteps.tracked_steps(a, ["token_approval"], &step_label(&1, a.reviewed.quote))

  defp step_label("token_approval", q), do: "Approve #{q.sell.symbol}"
  defp step_label("usdg_approval", _), do: "Approve USDG"
  defp step_label("swap", q), do: "Swap via #{q.best.protocol}"
  defp step_label("swap_hop_1", q), do: "Swap #{q.sell.symbol} → USDG"
  defp step_label("swap_hop_2", q), do: "Swap USDG → #{q.buy.symbol}"
  defp step_label(n, _), do: n

  defp facts(%{quote: q}),
    do: [
      ["Sell", "#{q.formatted_in} #{q.sell.symbol}"],
      ["Estimated receive", "#{q.best.formatted_out} #{q.buy.symbol}"],
      ["Minimum receive", "#{q.formatted_min_out} #{q.buy.symbol}"],
      ["Route", q.best.label],
      ["Network", Catalog.chain_name(q.chain)]
    ]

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
          <SwapForm.idle_button :if={@read_only?} label="Swapping opens soon" />
          <SwapForm.glint_button
            :if={!@read_only? and @linked != nil}
            id={"#{@id}-review"}
            type="button"
            disabled={!@quote_ready? or MapSet.member?(@landed, "swap_hop_1")}
            phx-click="review"
            phx-target={@myself}
          >Review swap steps</SwapForm.glint_button>
          <SwapForm.sign_in_button :if={!@read_only? and @linked == nil} label="Sign in to swap" />
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice && is_nil(@review)} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <StakeComponent.stake_review {OnchainSteps.review_assigns(assigns, title: @reviewed && "Swap #{@reviewed.quote.sell.symbol} → #{@reviewed.quote.buy.symbol}", facts: (@reviewed && facts(@reviewed)) || [])} />
      </div>
    </section>
    """
  end
end
