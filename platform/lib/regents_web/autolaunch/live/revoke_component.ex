defmodule RegentsWeb.Autolaunch.RevokeComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.WalletXray
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.OnchainSteps

  @impl true
  def mount(socket), do: OnchainSteps.mount(socket, &take_account/2)

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, socket) do
    changed? =
      socket.assigns[:token_address] != assigns[:token_address] or
        socket.assigns[:spender_address] != assigns[:spender_address]

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: false)
      |> then(&if(changed?, do: OnchainSteps.close_review(&1, notice: nil), else: &1))

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &sync/1,
      sent_if_new: true,
      clear_notice: true,
      stalled_only: true,
      network: "Base"
    )
  end

  def handle_event("prepare_revoke", _, s), do: {:noreply, open_review(s)}

  def handle_event("close_review", _, s) do
    send(self(), :close_revoke)
    {:noreply, OnchainSteps.close_review(s, notice: nil)}
  end

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &reverted/2)}

  defp open_review(s) do
    case OnchainSteps.direct_signer(s) do
      nil ->
        assign(s,
          notice:
            OnchainSteps.no_signer(
              s.assigns,
              "Connect a wallet to sign this approval revoke on Base.",
              "Base"
            )
        )

      sig ->
        req = %{
          token: s.assigns.token_address,
          spender: s.assigns.spender_address,
          signer: sig
        }

        case WalletXray.prepare_revoke_for_actor(req, OnchainSteps.direct_actor(s)) do
          {:ok, prepared} ->
            OnchainSteps.start_review(s, sig, prepared)

          {:error, reason} ->
            assign(s, notice: elem(WalletXray.refusal(reason), 1))
        end
    end
  end

  defp confirmed(s, %{review: %{id: id}, name: n}),
    do: OnchainSteps.land_step(s, id, n, &steps/1, &finished/1)

  defp reverted(s, e),
    do:
      OnchainSteps.reverted_rebuild(
        s,
        e,
        "The revoke transaction reverted.",
        &OnchainSteps.close_review/1,
        &open_review/1
      )

  defp finished(s) do
    send(
      self(),
      {:revoke_done,
       %{
         title: "Approval revoked",
         line:
           "Revoked #{s.assigns.token_symbol} allowance for #{s.assigns.spender_label} on Base."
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

  defp steps(a),
    do: OnchainSteps.tracked_steps(a, [], fn _ -> "Revoke #{a.token_symbol} approval" end)

  defp facts(a) do
    [
      ["Token", "#{a.token_symbol} (#{RegentFormat.short_address(a.token_address)})"],
      ["Spender", "#{a.spender_label} (#{RegentFormat.short_address(a.spender_address)})"],
      ["Current allowance", a.allowance],
      ["New allowance", "0 (revoked)"],
      ["Network", "Base"]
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
    <section id={@id} class="portfolio-revoke" phx-hook="OnchainSteps" aria-label="Revoke approval">
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div :if={is_nil(@review)} class="portfolio-revoke__head">
          <div>
            <strong>Revoke {@token_symbol} for {@spender_label}</strong>
            <p class="portfolio__hint">
              Sends <code>approve({RegentFormat.short_address(@spender_address)}, 0)</code> on Base.
            </p>
          </div>
          <div class="portfolio__buttons">
            <SwapForm.glint_button
              :if={@linked not in [nil, []] or @active != nil}
              id={"#{@id}-prepare"}
              type="button"
              phx-click="prepare_revoke"
              phx-target={@myself}
            >Review revoke step</SwapForm.glint_button>
            <SwapForm.connect_wallet_button
              :if={@linked in [nil, []] and @active == nil}
              label="Connect wallet to revoke"
            />
            <Regent.Primitives.button
              type="button"
              variant="quiet"
              phx-click="close_review"
              phx-target={@myself}
            >Cancel</Regent.Primitives.button>
          </div>
          <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
          <p :if={@notice} class="token-swap__error" role="alert">{@notice}</p>
        </div>

        <SwapForm.review_panel {OnchainSteps.review_assigns(assigns, title: "Revoke #{@token_symbol} approval", facts: facts(assigns))} />
      </div>
    </section>
    """
  end
end
