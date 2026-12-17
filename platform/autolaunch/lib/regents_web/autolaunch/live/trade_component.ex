defmodule RegentsWeb.Autolaunch.TradeComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.Trade.{Answer, Catalog, Steps}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps}

  @impl true
  def mount(socket) do
    {:ok, socket} = OnchainSteps.mount(socket, &take_account/2)
    {:ok, OnchainCalls.init(socket)}
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{recheck_onchain_calls: cid}, s), do: {:ok, OnchainCalls.recheck(s, cid)}

  def update(assigns, socket) do
    pair? = Enum.any?([:chain, :sell, :buy], &(socket.assigns[&1] not in [nil, assigns[&1]]))

    inputs? =
      pair? or
        Enum.any?([:amount, :slippage_bps], &(socket.assigns[&1] not in [nil, assigns[&1]])) or
        (not is_nil(socket.assigns[:review]) and assigns[:quote_ready?] == false)

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: false)
      |> reset_on_change(pair?, inputs?)

    {:ok, socket |> OnchainSteps.adopt() |> sync_signer()}
  end

  defp reset_on_change(s, true, _), do: closed(s) |> assign(notice: nil)
  defp reset_on_change(s, false, true), do: closed(s, s.assigns.landed) |> assign(notice: nil)
  defp reset_on_change(s, false, false), do: s

  @impl true
  def handle_event("onchain_atomic", p, s), do: {:noreply, OnchainCalls.atomic(s, p)}

  def handle_event("calls_sent", p, s),
    do: {:noreply, s |> OnchainCalls.sent(p, %{status_only: true}) |> assign(notice: nil)}

  def handle_event("calls_landed", p, s), do: {:noreply, OnchainCalls.landed(s, p)}

  def handle_event("calls_failed", p, s),
    do:
      {:noreply,
       s
       |> OnchainCalls.failed(p)
       |> assign(press_note: "That bundled swap did not go through. Nothing was sent.")}

  def handle_event("calls_unconfirmed", p, s),
    do:
      {:noreply,
       s
       |> OnchainCalls.unconfirmed(p)
       |> assign(press_note: "Your wallet may have sent this bundle. Check your wallet activity.")}

  def handle_event("check_again", %{"hash" => h} = p, s) do
    if OnchainCalls.follows?(s.assigns.batches, h) do
      {:noreply, OnchainCalls.check_again(s, h)}
    else
      OnchainSteps.step_event("check_again", p, s,
        on_active: &sync_signer/1,
        sent_if_new: true,
        stalled_only: true,
        network: if(c = s.assigns[:chain], do: Catalog.chain_name(c), else: "Base")
      )
    end
  end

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
    if MapSet.member?(s.assigns.landed, "swap_hop_1"),
      do: {:noreply, s},
      else: {:noreply, open_review(s)}
  end

  def handle_event("close_review", _, %{assigns: %{review: nil}} = s), do: {:noreply, s}
  def handle_event("close_review", _, s), do: {:noreply, closed(s) |> assign(notice: nil)}

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:onchain_calls, cid}, res, s),
    do: {:noreply, OnchainCalls.checked(s, cid, res, &batch_confirmed/2, &step_reverted/2)}

  defp open_review(s) do
    case OnchainSteps.direct_signer(s) do
      nil ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Connect a wallet or sign in to review and sign swaps.",
              Catalog.chain_name(s.assigns.chain)
            )
        )

      sig ->
        prepare_and_open(s, sig)
    end
  end

  defp prepare_and_open(s, sig) do
    %{chain: ch} = s.assigns

    req =
      s.assigns
      |> Map.take([:chain, :sell, :buy, :amount, :slippage_bps])
      |> Map.put(:signer, sig)

    case Steps.prepare_for_actor(req, OnchainSteps.direct_actor(s)) do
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
    do: OnchainSteps.land_step(s, id, n, &base_steps/1, &finished/1)

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}}),
    do: finished(s)

  defp batch_confirmed(s, _), do: s

  defp step_reverted(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e) do
    if MapSet.member?(s.assigns.landed, "swap_hop_1") do
      q = s.assigns.reviewed.quote
      mid = get_in(q, [:best, :params, :mid_symbol]) || "USDG"
      buy = q.buy.symbol

      failed =
        Map.get(
          %{
            "usdg_approval" => "The USDG approval reverted.",
            "usdc_approval" => "The USDC approval reverted.",
            "swap_hop_2" => "The second swap reverted."
          },
          Map.get(e, :name),
          "A repeat transaction reverted."
        )

      notice =
        "The first swap settled into #{mid}. #{failed} Check your #{mid} balance and any pending transactions, then request a fresh #{mid} → #{buy} quote to resume."

      s |> closed(s.assigns.landed) |> assign(notice: notice)
    else
      OnchainSteps.reverted_rebuild(s, e, "This step reverted.", &closed/1, &open_review/1)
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
    sig = OnchainSteps.direct_signer(s)
    w = OnchainSteps.direct_wallet(s.assigns)
    if connected?(s) and s.assigns[:balance_wallet] != w, do: send(self(), {:trade_wallet, w})

    s
    |> OnchainSteps.assign_mismatch()
    |> OnchainSteps.reviewed_for_signer(sig, &closed(&1, &1.assigns.landed))
    |> assign(balance_wallet: w)
  end

  defp base_steps(a),
    do: OnchainSteps.tracked_steps(a, ["token_approval"], &step_label(&1, a.reviewed.quote))

  defp bundle?(a, [_, _ | _] = steps) do
    OnchainCalls.offered?(a) and
      (Enum.all?(steps, &(&1.state != :done)) or
         not is_nil(OnchainCalls.newest(a.batches, a.review)))
  end

  defp bundle?(_, _), do: false

  defp display_steps(a) do
    raw = base_steps(a)

    if bundle?(a, raw) do
      batch = OnchainCalls.newest(a.batches, a.review)
      state = OnchainCalls.state(batch)
      {Enum.map(raw, &%{&1 | state: state, entry: batch}), true}
    else
      {raw, false}
    end
  end

  defp step_label("token_approval", q), do: "Approve #{q.sell.symbol}"
  defp step_label("usdg_approval", _), do: "Approve USDG"
  defp step_label("usdc_approval", _), do: "Approve USDC"
  defp step_label("wrap", _), do: "Wrap ETH → WETH"
  defp step_label("unwrap", _), do: "Unwrap WETH → ETH"
  defp step_label("swap", q), do: "Swap via #{q.best.protocol}"

  defp step_label("swap_hop_1", q),
    do: "Swap #{q.sell.symbol} → #{Map.get(q.best.params, :mid_symbol, "USDG")}"

  defp step_label("swap_hop_2", q),
    do: "Swap #{Map.get(q.best.params, :mid_symbol, "USDG")} → #{q.buy.symbol}"

  defp step_label(n, _), do: n

  defp facts(%{quote: q} = p) do
    base = [
      ["Sell", "#{q.formatted_in} #{q.sell.symbol}"],
      ["Estimated receive", "#{q.best.formatted_out} #{q.buy.symbol}"],
      ["Minimum receive", "#{q.formatted_min_out} #{q.buy.symbol}"],
      ["Route", route_fact(q.best)],
      ["Network", Catalog.chain_name(q.chain)]
    ]

    case simulation_fact(Map.get(p, :simulation)) do
      nil -> base
      row -> base ++ [row]
    end
  end

  defp route_fact(best) do
    case Map.get(best.params, :path_symbols) do
      [_, _, _ | _] = path -> "#{best.label} (#{Enum.join(path, " → ")})"
      _ -> best.label
    end
  end

  defp simulation_fact(%{status: "ok", gas_estimate: gas}) when is_integer(gas),
    do: ["Preflight", "Passed (~#{RegentFormat.amount(gas)} gas)"]

  defp simulation_fact(%{status: "reverted", reason: msg}) when is_binary(msg),
    do: ["Preflight", "Warning: #{msg}"]

  defp simulation_fact(_), do: nil

  @impl true
  def render(assigns) do
    {steps, bundle?} = display_steps(assigns)

    next =
      if assigns.review do
        OnchainSteps.next_step(if(bundle?, do: Enum.take(steps, -1), else: steps))
      end

    assigns =
      assign(assigns,
        steps: steps,
        bundle?: bundle?,
        next_step: next
      )

    ~H"""
    <section id={@id} class="trade-panel" phx-hook="OnchainSteps" data-onchain-bundle>
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="trade-panel__cta" inert={!is_nil(@review)}>
          <SwapForm.glint_button
            :if={@linked not in [nil, []] or @active != nil}
            id={"#{@id}-review"}
            type="button"
            disabled={!@quote_ready? or MapSet.member?(@landed, "swap_hop_1")}
            phx-click="review"
            phx-target={@myself}
          >Review swap steps</SwapForm.glint_button>
          <SwapForm.connect_wallet_button
            :if={@linked in [nil, []] and @active == nil}
            label="Connect wallet to swap"
          />
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice && is_nil(@review)} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <SwapForm.review_panel {OnchainSteps.review_assigns(assigns, title: @reviewed && "Swap #{@reviewed.quote.sell.symbol} → #{@reviewed.quote.buy.symbol}", facts: (@reviewed && facts(@reviewed)) || [], bundle: @bundle?)} />
      </div>
    </section>
    """
  end
end
