defmodule RegentsWeb.Autolaunch.AaveRepayComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Amount, Catalog}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.{OnchainCalls, OnchainSteps}

  @approvals ~w(repay_approval)

  @impl true
  def mount(socket) do
    {:ok, socket} =
      OnchainSteps.mount(socket, &take_account/2,
        asset: "USDC",
        text: ""
      )

    {:ok, OnchainCalls.init(socket)}
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{recheck_onchain_calls: cid}, s), do: {:ok, OnchainCalls.recheck(s, cid)}

  def update(assigns, socket) do
    assets = base_aave_assets()

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: false, assets: assets)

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
       |> assign(press_note: "That bundled repay did not go through. Nothing was sent.")}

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
    asset = p["asset"] || s.assigns.asset
    text = Map.get(p, "amount", s.assigns.text)
    {:noreply, assign(s, asset: asset, text: text, notice: nil)}
  end

  def handle_event("prepare_repay", _, s), do: {:noreply, open_review(s)}

  def handle_event("close_review", _, s) do
    send(self(), :close_repay)
    {:noreply, OnchainSteps.close_review(s, notice: nil)}
  end

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &reverted/2)}

  def handle_async({:onchain_calls, cid}, res, s),
    do: {:noreply, OnchainCalls.checked(s, cid, res, &batch_confirmed/2, &reverted/2)}

  defp open_review(s) do
    case {OnchainSteps.direct_signer(s), parse_units(s.assigns)} do
      {nil, _} ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Connect a wallet to repay Aave V3 debt on Base.",
              "Base"
            )
        )

      {_, {:error, msg}} ->
        assign(s, notice: msg)

      {sig, {:ok, asset, units}} ->
        case Earn.prepare_aave_repay(asset, units, %{signer: sig},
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

  defp parse_units(%{asset: asset, text: text, assets: assets}) do
    dec =
      Enum.find_value(assets, 6, fn a -> if a.symbol == asset, do: a.decimals end)

    case Amount.entry(text, dec) do
      {:valid, u} -> {:ok, asset, u}
      :empty -> {:error, "Enter an amount above zero to repay."}
      {:invalid, :too_precise} -> {:error, "#{asset} goes to #{dec} decimal places."}
      {:invalid, _} -> {:error, "Enter a valid positive #{asset} amount."}
    end
  end

  defp confirmed(s, %{review: %{id: id}, name: n}),
    do: OnchainSteps.land_step(s, id, n, &base_steps/1, &finished/1)

  defp batch_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}}),
    do: finished(s)

  defp batch_confirmed(s, _), do: s

  defp reverted(s, e),
    do:
      OnchainSteps.reverted_rebuild(
        s,
        e,
        "The Aave V3 repay step reverted.",
        &OnchainSteps.close_review/1,
        &open_review/1
      )

  defp finished(s) do
    rev = s.assigns.reviewed
    label = if rev, do: "#{rev.formatted_amount} #{rev.asset}", else: s.assigns.asset

    send(
      self(),
      {:aave_repay_done,
       %{
         title: "Aave V3 debt repaid",
         line: "Repaid #{label} on Base Aave V3. Refreshing Health Factor."
       }}
    )

    OnchainSteps.close_review(s, text: "", notice: nil)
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

  defp step_label("repay_approval", a), do: "Approve #{a.asset}"
  defp step_label("repay", a), do: "Repay #{a.asset} on Aave V3"
  defp step_label(other, _), do: other

  defp facts(%{reviewed: %{asset: sym, formatted_amount: amt, pool: pool}}) do
    [
      ["Protocol", "Aave V3 (Base)"],
      ["Debt asset", "#{amt} #{sym}"],
      ["Rate mode", "Variable (2)"],
      ["Pool", RegentFormat.short_address(pool)]
    ]
  end

  defp facts(_), do: []

  defp base_aave_assets do
    Catalog.products()
    |> Enum.filter(&(&1.chain_id == 8453 and Catalog.kind(&1) == :aave_v3))
    |> Enum.map(&%{symbol: &1.asset, decimals: &1.decimals})
    |> Enum.uniq_by(& &1.symbol)
  end

  defp refusal_copy(:wrong_signer), do: "Use one of your account's verified wallets."
  defp refusal_copy(_), do: "Could not prepare Aave V3 repay steps right now. Try again shortly."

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
      aria-label="Repay Aave V3 debt"
    >
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div :if={is_nil(@review)} class="portfolio-revoke__head">
          <div>
            <strong>Repay Aave V3 variable debt on Base</strong>
            <p class="portfolio__hint">
              Total debt {RegentsWeb.Chain.TokenDisplay.usd(@aave.debt_usd)} · Current Health Factor {if @aave.health_factor,
                do:
                  RegentsWeb.Autolaunch.Components.AutolaunchHelpers.round_decimal(
                    @aave.health_factor,
                    2
                  ),
                else: "—"}. Prepares approve + <code>IPool.repay</code>
              (1-click EIP-5792 batch on smart wallets).
            </p>
          </div>
          <form
            id={"#{@id}-form"}
            class="portfolio-inline-form"
            phx-change="change"
            phx-submit="prepare_repay"
            phx-target={@myself}
          >
            <label class="portfolio-inline-form__field">
              <span>Debt asset</span>
              <select name="asset">
                <option :for={a <- @assets} value={a.symbol} selected={a.symbol == @asset}>
                  {a.symbol}
                </option>
              </select>
            </label>
            <label class="portfolio-inline-form__field">
              <span>Amount ({@asset})</span>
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
              >Review repay</SwapForm.glint_button>
              <SwapForm.connect_wallet_button
                :if={@linked in [nil, []] and @active == nil}
                label="Connect wallet to repay"
              />
              <Regent.Primitives.button
                type="button"
                variant="quiet"
                phx-click="close_review"
                phx-target={@myself}
              >Cancel</Regent.Primitives.button>
            </div>
          </form>
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <SwapForm.review_panel {OnchainSteps.review_assigns(assigns, title: "Repay #{@asset} on Aave V3", facts: facts(assigns), bundle: @bundle?)} />
      </div>
    </section>
    """
  end
end
