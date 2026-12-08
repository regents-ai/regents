defmodule RegentsWeb.Autolaunch.RebalanceComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Amount, Answer, Catalog, SharedTerms}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps}

  @approvals ~w(rebalance_approval)

  @impl true
  def mount(socket) do
    {:ok, socket} =
      OnchainSteps.mount(socket, &take_account/2,
        to_product: nil,
        everything: true,
        text: ""
      )

    {:ok, OnchainCalls.init(socket)}
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{recheck_onchain_calls: cid}, s), do: {:ok, OnchainCalls.recheck(s, cid)}

  def update(assigns, socket) do
    changed? =
      socket.assigns[:source_position] != assigns[:source_position]

    destinations = destination_options(assigns.source_position)
    default_to = List.first(destinations) && List.first(destinations).id

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: false, destinations: destinations)
      |> then(fn s ->
        if changed? or is_nil(s.assigns.to_product) do
          OnchainSteps.close_review(s,
            to_product: default_to,
            everything: true,
            text: "",
            notice: nil
          )
        else
          s
        end
      end)

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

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
       |> assign(press_note: "That bundled rebalance did not go through. Nothing was sent.")}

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
        on_active: &sync/1,
        sent_if_new: true,
        clear_notice: true,
        stalled_only: true,
        network: "Base"
      )
    end
  end

  def handle_event(ev, p, s) when ev in ~w(onchain_active_wallet step_sent step_failed) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &sync/1,
      sent_if_new: true,
      clear_notice: true,
      stalled_only: true,
      network: "Base"
    )
  end

  def handle_event("change", p, s) do
    to_id = p["to_product"] || s.assigns.to_product
    text = Map.get(p, "amount", s.assigns.text)
    everything = p["mode"] != "custom"
    {:noreply, assign(s, to_product: to_id, text: text, everything: everything, notice: nil)}
  end

  def handle_event("prepare_rebalance", _, s), do: {:noreply, open_review(s)}

  def handle_event("close_review", _, s) do
    send(self(), :close_rebalance)
    {:noreply, OnchainSteps.close_review(s, notice: nil)}
  end

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &reverted/2)}

  def handle_async({:onchain_calls, cid}, res, s),
    do: {:noreply, OnchainCalls.checked(s, cid, res, &batch_confirmed/2, &reverted/2)}

  defp open_review(s) do
    case {OnchainSteps.direct_signer(s), s.assigns.to_product, build_params(s.assigns)} do
      {nil, _, _} ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Connect a wallet to rebalance your Base Earn position.",
              "Base"
            )
        )

      {_, nil, _} ->
        assign(s, notice: "No alternate Base vault is open for this asset.")

      {_, _, {:error, msg}} ->
        assign(s, notice: msg)

      {sig, to_id, {:ok, params}} ->
        from_id = s.assigns.source_position.product_id
        input = Map.put(params, :signer, sig)

        case Earn.prepare_earn_rebalance(from_id, to_id, input,
               actor: OnchainSteps.direct_actor(s)
             ) do
          {:ok, %{blocked: %{message: msg}}} ->
            assign(s, notice: msg)

          {:ok, prepared} ->
            OnchainSteps.start_review(s, sig, prepared)

          {:error, err} ->
            assign(s, notice: refusal_copy(Earn.reason(err)))
        end
    end
  end

  defp build_params(%{everything: true}), do: {:ok, %{everything: true}}

  defp build_params(%{text: t, source_position: %{decimals: d, asset: a}}) do
    case Amount.entry(t, d) do
      {:valid, u} -> {:ok, %{amount: u}}
      :empty -> {:error, "Enter an amount above zero or choose Full balance."}
      {:invalid, :too_precise} -> {:error, "#{a} goes to #{d} decimal places."}
      {:invalid, _} -> {:error, "Enter a valid positive #{a} amount."}
    end
  end

  defp confirmed(s, %{review: %{id: id}, name: n, hash: h}) do
    SharedTerms.changed(s.assigns.source_position.product_id, h)
    if s.assigns.to_product, do: SharedTerms.changed(s.assigns.to_product, h)
    OnchainSteps.land_step(s, id, n, &base_steps/1, &finished/1)
  end

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}, hash: h}) do
    SharedTerms.changed(s.assigns.source_position.product_id, h)
    if s.assigns.to_product, do: SharedTerms.changed(s.assigns.to_product, h)
    finished(s)
  end

  defp batch_confirmed(s, _), do: s

  defp reverted(s, e),
    do:
      OnchainSteps.reverted_rebuild(
        s,
        e,
        "The rebalance step reverted.",
        &OnchainSteps.close_review/1,
        &open_review/1
      )

  defp finished(s) do
    rev = s.assigns.reviewed
    dest = (rev && rev.to_product.market) || "the new vault"

    send(
      self(),
      {:rebalance_done,
       %{
         title: "Yield switched",
         line:
           "Moved #{s.assigns.source_position.asset} from #{s.assigns.source_position.market} to #{dest}."
       }}
    )

    OnchainSteps.close_review(s, notice: nil)
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync/1)

  defp sync(s) do
    sig = OnchainSteps.direct_signer(s)

    s
    |> OnchainSteps.assign_mismatch()
    |> OnchainSteps.reviewed_for_signer(sig, &OnchainSteps.close_review(&1, notice: nil))
  end

  defp base_steps(a), do: OnchainSteps.tracked_steps(a, @approvals, &step_label(&1, a))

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

  defp step_label("withdraw", a), do: "Withdraw from #{a.source_position.market}"
  defp step_label("rebalance_approval", a), do: "Approve #{a.source_position.asset}"
  defp step_label("supply", a), do: "Deposit into #{destination_name(a)}"
  defp step_label(other, _), do: other

  defp destination_name(%{reviewed: %{to_product: %{market: m}}}), do: m
  defp destination_name(_), do: "new vault"

  defp facts(%{reviewed: %{from_product: from_p, to_product: to_p, rates: rates} = rev} = a) do
    dec = a.source_position.decimals
    amt = "#{Amount.text(rev.amount, dec)} #{from_p.asset}"

    [
      ["From", "#{from_p.market} (#{rates.from_yearly_percent}% APY)"],
      ["To", "#{to_p.market} (#{rates.to_yearly_percent}% APY)"],
      ["Amount", if(rev.everything, do: "All (#{amt})", else: amt)],
      ["Network", "Base"]
    ]
  end

  defp facts(_), do: []

  defp destination_options(%{product_id: from_id, asset: asset}) do
    Catalog.available_products()
    |> Enum.filter(&(&1.chain_id == 8453 and &1.asset == asset and &1.id != from_id))
    |> Enum.map(fn p ->
      apy =
        case SharedTerms.peek(p.id) do
          {:ok, %{rate: r}} when is_integer(r) -> Answer.yearly_percent(r)
          _ -> nil
        end

      %{id: p.id, market: p.market, apy: apy}
    end)
    |> Enum.sort_by(& &1.apy, :desc)
  end

  defp refusal_copy(:rebalance_asset_mismatch),
    do: "Pick a different Base vault that uses the same asset."

  defp refusal_copy(:wrong_signer), do: "Use one of your account's verified wallets."
  defp refusal_copy(_), do: "Could not prepare rebalance steps right now. Try again shortly."

  @impl true
  def render(assigns) do
    {steps, bundle?} = display_steps(assigns)

    next =
      if assigns.review do
        OnchainSteps.next_step(if(bundle?, do: Enum.take(steps, -1), else: steps))
      end

    assigns = assign(assigns, steps: steps, bundle?: bundle?, next_step: next)

    ~H"""
    <section
      id={@id}
      class="portfolio-revoke"
      phx-hook="OnchainSteps"
      data-onchain-bundle
      aria-label="Switch Earn vault"
    >
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div :if={is_nil(@review)} class="portfolio-revoke__head">
          <div>
            <strong>Switch {@source_position.asset} yield from {@source_position.market}</strong>
            <p class="portfolio__hint">
              Prepares withdraw + approve + deposit (1-click EIP-5792 atomic batch on smart wallets).
            </p>
          </div>
          <form
            :if={@destinations != []}
            id={"#{@id}-form"}
            class="portfolio-inline-form"
            phx-change="change"
            phx-submit="prepare_rebalance"
            phx-target={@myself}
          >
            <label class="portfolio-inline-form__field">
              <span>Destination vault</span>
              <select name="to_product">
                <option
                  :for={opt <- @destinations}
                  value={opt.id}
                  selected={opt.id == @to_product}
                >
                  {opt.market}{if opt.apy, do: " (#{opt.apy}% APY)", else: ""}
                </option>
              </select>
            </label>
            <label class="portfolio-inline-form__field">
              <span>Amount</span>
              <select name="mode">
                <option value="all" selected={@everything}>
                  Full balance ({@source_position.balance} {@source_position.asset})
                </option>
                <option value="custom" selected={!@everything}>Custom amount</option>
              </select>
            </label>
            <label :if={!@everything} class="portfolio-inline-form__field">
              <span>{@source_position.asset} to move</span>
              <SwapForm.decimal_input
                id={"#{@id}-amount"}
                name="amount"
                type="text"
                value={@text}
                placeholder="0"
              />
            </label>
            <div class="portfolio__buttons">
              <SwapForm.glint_button
                :if={@linked not in [nil, []] or @active != nil}
                id={"#{@id}-prepare"}
                type="submit"
              >Review switch</SwapForm.glint_button>
              <SwapForm.connect_wallet_button
                :if={@linked in [nil, []] and @active == nil}
                label="Connect wallet to switch"
              />
              <Regent.Primitives.button
                type="button"
                variant="quiet"
                phx-click="close_review"
                phx-target={@myself}
              >Cancel</Regent.Primitives.button>
            </div>
          </form>
          <p :if={@destinations == []} class="portfolio__hint">
            No alternate Base vaults exist for {@source_position.asset}.
          </p>
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <SwapForm.review_panel {OnchainSteps.review_assigns(assigns, title: "Switch #{@source_position.asset} yield", facts: facts(assigns), bundle: @bundle?)} />
      </div>
    </section>
    """
  end
end
