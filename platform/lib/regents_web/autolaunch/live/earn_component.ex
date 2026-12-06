defmodule RegentsWeb.Autolaunch.EarnComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regent.Primitives, as: P
  alias RegentChain.Review
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Amount, Answer, Catalog, SharedTerms}
  alias RegentsWeb.Autolaunch.Components.{PortfolioLink, SwapForm}
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}
  alias RegentsWeb.Live.Session

  @approvals ~w(usdc_approval asset_approval)
  @blocked_copy %{
    market_inactive: "This market is closed",
    market_paused: "This market is paused",
    market_frozen: "This market takes no deposits right now",
    over_supply_cap: "More than the market takes right now",
    over_balance: "More than your balance",
    not_available_now: "Not that much is available to withdraw right now"
  }

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       text: "",
       max: false,
       quote: nil,
       quoted_for: nil,
       refusal: nil,
       reviewed: nil,
       landed: MapSet.new(),
       openings: 0,
       notice: nil,
       mismatch: nil,
       wallet: nil,
       held: nil,
       held_for: nil,
       held_reads: 0
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    changed? = socket.assigns[:kind] not in [nil, assigns.kind]

    socket =
      socket
      |> assign(assigns)
      |> assign(read_only?: Regents.Autolaunch.Prelaunch.read_only?())
      |> then(
        &if changed?, do: &1 |> assign(text: "", max: false, notice: nil) |> closed(), else: &1
      )

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> sync()}

  def handle_event("refresh_funds", _params, socket),
    do: {:noreply, socket |> update(:held_reads, &(&1 + 1)) |> sync()}

  def handle_event("change", params, socket),
    do: {:noreply, socket |> typed(params["amount"]) |> assign(notice: nil) |> sync()}

  def handle_event("max", _params, socket) do
    case {socket.assigns.kind, socket.assigns.held} do
      {:deposit, %{usdc: usdc}} ->
        {:noreply,
         socket |> assign(text: Amount.text(usdc, socket.assigns.decimals), max: false) |> sync()}

      {:withdraw, %{balance: balance}} ->
        {:noreply,
         socket
         |> assign(text: Amount.text(balance, socket.assigns.decimals), max: true)
         |> sync()}

      {_kind, nil} ->
        {:noreply, socket}
    end
  end

  def handle_event("review", params, socket) do
    if Regents.Autolaunch.Prelaunch.read_only?() do
      {:noreply, assign(socket, read_only?: true, notice: "Autolaunch opens soon.")}
    else
      socket = if is_map_key(params, "amount"), do: typed(socket, params["amount"]), else: socket
      {:noreply, reviewed(socket)}
    end
  end

  def handle_event("step_sent", params, socket) do
    if OnchainSteps.followed?(socket.assigns.presses, params["transaction_hash"]),
      do: {:noreply, socket},
      else: {:noreply, socket |> OnchainSteps.sent(params) |> assign(notice: nil)}
  end

  def handle_event("step_failed", params, socket),
    do:
      {:noreply,
       OnchainSteps.failed(socket, params, :earn, Catalog.chain_name(socket.assigns.product))}

  def handle_event("check_again", params, socket) do
    if OnchainSteps.stalled?(socket.assigns.presses, params["hash"]),
      do: {:noreply, OnchainSteps.check_again(socket, params["hash"])},
      else: {:noreply, socket}
  end

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  @impl true
  def handle_async(
        :quote,
        {:ok, {{{:ok, request}, signer, _, _} = key, result}},
        %{assigns: %{quoted_for: key}} = socket
      ) do
    case result do
      {:ok, prepared} ->
        {:noreply, assign(socket, quote: {request, signer, prepared}, refusal: nil)}

      {:error, reason} ->
        {:noreply, assign(socket, quote: nil, refusal: reason)}
    end
  end

  def handle_async(:quote, {:ok, _earlier}, socket), do: {:noreply, socket}
  def handle_async(:quote, {:exit, {:shutdown, :cancel}}, socket), do: {:noreply, socket}

  def handle_async(:quote, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, quote: nil, refusal: :chain_unavailable)}

  def handle_async(:held, {:ok, {key, held}}, socket),
    do:
      {:noreply, if(key == socket.assigns.held_for, do: assign(socket, held: held), else: socket)}

  def handle_async(:held, {:exit, _reason}, socket), do: {:noreply, socket}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  defp typed(socket, text) when is_binary(text),
    do: if(text == socket.assigns.text, do: socket, else: assign(socket, text: text, max: false))

  defp typed(socket, _text), do: socket

  defp sync(socket) do
    signer = signer(socket)
    %{reads: reads, held_reads: held_reads} = socket.assigns

    socket
    |> follow(signer)
    |> preview({request(socket.assigns), signer, reads, held_reads})
    |> assign(mismatch: OnchainSteps.mismatch_note(socket.assigns.linked, socket.assigns.active))
    |> read_held()
  end

  defp preview(%{assigns: %{quoted_for: key}} = socket, key), do: socket

  defp preview(socket, {request, signer, _reads, _held_reads} = key) do
    socket = socket |> cancel_async(:quote) |> assign(quoted_for: key, quote: nil, refusal: nil)

    case request do
      {:ok, request} when is_binary(signer) ->
        id = socket.assigns.current_human_id
        start_async(socket, :quote, fn -> {key, prepare(id, request, signer)} end)

      _no_preview ->
        socket
    end
  end

  defp follow(%{assigns: %{wallet: signer}} = socket, signer), do: socket
  defp follow(%{assigns: %{wallet: nil}} = socket, signer), do: assign(socket, wallet: signer)

  defp follow(socket, signer),
    do: socket |> assign(wallet: signer, text: "", max: false, notice: nil) |> closed()

  defp read_held(%{assigns: assigns} = socket) do
    wallet =
      if is_list(assigns.linked),
        do: OnchainSteps.shown_wallet(assigns.linked, assigns.signed_in, assigns.active)

    key = {wallet, assigns.held_reads, assigns.reads}
    %{product: product, current_human_id: id} = assigns

    cond do
      key == assigns.held_for ->
        socket

      is_nil(wallet) ->
        socket |> cancel_async(:held) |> assign(held_for: key, held: nil)

      true ->
        socket
        |> assign(
          held_for: key,
          held: if(match?({^wallet, _, _}, assigns.held_for), do: assigns.held)
        )
        |> cancel_async(:held)
        |> start_async(:held, fn -> {key, held(product.id, id, wallet)} end)
    end
  end

  defp held(product, id, wallet) do
    case Earn.read_earn_position(product, %{wallet: wallet}, actor: %Human{human_account_id: id}) do
      {:ok, %{holding: holding}} -> holding
      {:error, _error} -> nil
    end
  end

  defp reviewed(socket) do
    case {signer(socket), request(socket.assigns)} do
      {nil, _request} ->
        assign(socket,
          notice:
            OnchainSteps.no_signer(
              socket.assigns,
              "Sign in to use your wallet here.",
              Catalog.chain_name(socket.assigns.product)
            )
        )

      {_signer, {:error, entry}} ->
        assign(socket,
          notice:
            entry_words(entry, socket.assigns.product, socket.assigns.decimals) ||
              "Enter an amount above zero."
        )

      {signer, {:ok, request}} ->
        open_review(socket, signer, request)
    end
  end

  defp open_review(socket, signer, request) do
    case prepare(socket.assigns.current_human_id, request, signer) do
      {:ok, %{blocked: nil} = prepared} ->
        openings = socket.assigns.openings + 1

        review =
          Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps, %{
            "opening" => Integer.to_string(openings)
          })

        socket
        |> assign(reviewed: prepared, landed: MapSet.new(), openings: openings)
        |> assign(notice: nil, press_note: nil, quote: {request, signer, prepared})
        |> OnchainSteps.put_review(review)

      {:ok, prepared} ->
        socket
        |> assign(quote: {request, signer, prepared})
        |> assign(notice: blocked_words(prepared.blocked, socket.assigns.product) <> ".")

      {:error, reason} ->
        assign(socket, notice: refusal_words(reason, socket.assigns.product))
    end
  end

  defp confirmed(socket, %{review: %{id: id}, name: name, hash: hash}) do
    SharedTerms.changed(socket.assigns.product.id, hash)

    case socket.assigns.review do
      %{id: ^id} ->
        socket = assign(socket, landed: MapSet.put(socket.assigns.landed, name))

        if Enum.all?(steps(socket.assigns), &(&1.state == :done)),
          do: finished(socket),
          else: socket

      _other_review ->
        socket
    end
  end

  defp step_reverted(socket, entry) do
    note = "The step did not go through and nothing moved."

    OnchainSteps.rebuild_reverted(socket, entry, note, fn socket ->
      socket |> closed() |> reviewed() |> OnchainSteps.rebuilt(note)
    end)
  end

  defp finished(socket) do
    %{reviewed: prepared, decimals: decimals} = socket.assigns
    send(self(), {:earn_done, %{kind: prepared.kind, lines: [done_line(prepared, decimals)]}})
    socket |> assign(text: "", max: false) |> closed()
  end

  defp closed(socket),
    do:
      socket
      |> assign(reviewed: nil, landed: MapSet.new(), press_note: nil)
      |> OnchainSteps.put_review(nil)

  defp prepare(id, request, signer) do
    case Earn.prepare_earn_steps(
           request.product,
           request.kind,
           request |> Map.drop([:product, :kind]) |> Map.put(:signer, signer),
           actor: %Human{human_account_id: id}
         ) do
      {:ok, prepared} -> {:ok, prepared}
      {:error, error} -> {:error, Earn.reason(error)}
    end
  end

  defp signer(socket), do: OnchainSteps.signer(socket.assigns.linked, socket.assigns.active)
  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &sync/1)

  defp request(%{kind: :withdraw, max: true, product: product}),
    do: {:ok, %{product: product.id, kind: :withdraw, everything: true}}

  defp request(%{kind: kind, text: text, decimals: decimals, product: product}) do
    case Amount.entry(text, decimals) do
      {:valid, units} -> {:ok, %{product: product.id, kind: kind, amount: units}}
      :empty -> {:error, :empty}
      {:invalid, reason} -> {:error, {:invalid, reason}}
    end
  end

  defp current(%{quote: {request, signer, prepared}} = assigns) do
    if {:ok, request} == request(assigns) and
         signer == OnchainSteps.signer(assigns.linked, assigns.active), do: prepared
  end

  defp current(_assigns), do: nil

  @impl true
  def render(assigns) do
    prepared = current(assigns)
    entry = if assigns.max, do: :empty, else: Amount.entry(assigns.text, assigns.decimals)
    steps = steps(assigns)

    assigns =
      assign(assigns,
        blocked: prepared && prepared.blocked && blocked_words(prepared.blocked, assigns.product),
        refused: assigns.refusal && refusal_words(assigns.refusal, assigns.product),
        entry_problem: entry_words(entry, assigns.product, assigns.decimals),
        steps: steps,
        next_step: if(assigns.review, do: OnchainSteps.next_step(steps))
      )

    ~H"""
    <section id={@id} class="earn-panel" phx-hook="OnchainSteps" data-refresh-funds>
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="earn-panel__body" inert={!is_nil(@review)}>
          <dl :if={@linked != nil} id={"#{@id}-balance"} class="earn-panel__balance">
            <div>
              <dt>Balance</dt><dd>
                {(@held && amount(@held.balance, @decimals, @product.asset)) || "—"}
              </dd>
            </div>
            <div>
              <dt>Wallet</dt><dd>
                {(@held && amount(@held.usdc, @decimals, @product.asset)) || "—"}
              </dd>
            </div>
          </dl>
          <p :if={@held && @held.position == :none} class="earn-panel__muted">
            No balance yet. Deposit {@product.asset} to start earning.
          </p>
          <p :if={@linked == nil} class="earn-panel__muted">
            Sign in to see your balance and deposit.
          </p>

          <form
            id={"#{@id}-form"}
            class="earn-panel__form"
            phx-change="change"
            phx-submit="review"
            phx-target={@myself}
          >
            <div class="rg-field">
              <label for={"#{@id}-amount"}>Amount</label>
              <span class="earn-panel__input">
                <input
                  id={"#{@id}-amount"}
                  name="amount"
                  type="text"
                  value={@text}
                  inputmode="decimal"
                  maxlength="32"
                  phx-debounce="300"
                  autocomplete="off"
                  spellcheck="false"
                  placeholder="0"
                  aria-describedby={"#{@id}-entry"}
                />
                <span aria-hidden="true">{@product.asset}</span>
                <button
                  :if={@held}
                  id={"#{@id}-max"}
                  type="button"
                  class="earn-panel__max"
                  phx-click="max"
                  phx-target={@myself}
                  aria-pressed={to_string(@max)}
                >
                  Max
                </button>
              </span>
            </div>
            <p :if={@max} class="earn-panel__muted">
              Withdraws your whole balance as it stands when the step lands, interest included.
            </p>
            <p id={"#{@id}-entry"} class="earn-panel__problem" role="status">{@entry_problem}</p>
            <p :if={@refused} class="earn-panel__problem" role="alert">{@refused}</p>
            <P.button
              :if={@read_only?}
              type="button"
              variant="secondary"
              class="token-swap__submit token-swap__submit--idle"
              disabled
            >
              {action_label(@kind)} opens soon
            </P.button>
            <P.button
              :if={!@read_only? and @linked != nil}
              id={"#{@id}-review"}
              type="submit"
              class="token-swap__submit"
              disabled={@blocked != nil}
              aria-describedby={@blocked && "#{@id}-why"}
              data-press="motion"
              phx-mounted={JS.ignore_attributes("style")}
            >
              <span class="site-glint" aria-hidden="true"></span>{action_label(@kind)}
            </P.button>
            <P.button
              :if={!@read_only? and @linked == nil}
              type="button"
              class="token-swap__submit"
              data-account-target="sign-in"
            >Sign in</P.button>
            <p id={"#{@id}-why"} class="earn-panel__reason">{@blocked}</p>
            <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
            <SwapForm.refusal_line id={"#{@id}-notice"} text={@notice && is_nil(@review) && @notice} />
          </form>
        </div>

        <StakeComponent.stake_review
          id={"#{@id}-review-panel"}
          open={!!@review}
          title={@reviewed && action_label(@reviewed.kind)}
          facts={(@reviewed && facts(@reviewed, @decimals)) || []}
          steps={@steps}
          next_step={@next_step}
          notice={@press_note}
          target={@myself}
          signer={@review && @review.signer}
          chain_name={@review && @review.chain.name}
          mismatch={@mismatch}
        />
      </div>

      <p class="earn-panel__problem" role="status" data-onchain-lost>
        <span>Connection lost. Nothing was sent.</span>
      </p>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :dismiss, :string, required: true

  def toast(assigns) do
    ~H"""
    <SwapForm.toast
      id={@id}
      title={if @done.kind == :deposit, do: "Deposited", else: "Withdrawn"}
      dismiss_event={@dismiss}
    >
      <p :for={line <- @done.lines}>{line}</p>
      <PortfolioLink.portfolio_link />
    </SwapForm.toast>
    """
  end

  def amount(units, decimals, asset),
    do: RegentFormat.token_amount(units, decimals) <> " " <> asset

  defp rate_words(rate),
    do: "#{Answer.yearly_percent(rate)}% a year at today's rate, before compounding. It changes."

  defp exact(units, decimals, asset), do: Amount.text(units, decimals) <> " " <> asset

  defp facts(%{kind: :deposit} = p, d),
    do: [
      ["Amount", exact(p.units, d, p.product.asset)],
      ["Market", p.product.market],
      ["Rate", rate_words(p.terms.rate)]
    ]

  defp facts(%{kind: :withdraw, withdrawal: :everything} = p, d),
    do: [
      ["Amount", "All, #{exact(p.units, d, p.product.asset)} now"],
      ["Market", p.product.market],
      ["To", "This wallet"]
    ]

  defp facts(%{kind: :withdraw} = p, d),
    do: [
      ["Amount", exact(p.units, d, p.product.asset)],
      ["Market", p.product.market],
      ["To", "This wallet"]
    ]

  defp done_line(%{kind: :deposit} = p, d),
    do: "#{exact(p.units, d, p.product.asset)} is earning in #{p.product.market}."

  defp done_line(%{kind: :withdraw, withdrawal: :everything}, _d),
    do: "Your whole balance is back in your wallet."

  defp done_line(%{kind: :withdraw} = p, d),
    do: "#{exact(p.units, d, p.product.asset)} is back in your wallet."

  defp steps(assigns),
    do: OnchainSteps.tracked_steps(assigns, @approvals, &step_label(&1, assigns.product))

  defp step_label(name, product) when name in @approvals, do: "Approve #{product.asset}"
  defp step_label("supply", _product), do: "Confirm deposit"
  defp step_label("withdraw", _product), do: "Confirm withdrawal"

  defp action_label(:deposit), do: "Deposit"
  defp action_label(:withdraw), do: "Withdraw"

  defp entry_words({:invalid, :not_a_number}, _p, _d),
    do: "Enter a number, with a dot for decimals (1.5)."

  defp entry_words({:invalid, :too_precise}, p, d), do: "#{p.asset} goes to #{d} decimal places."
  defp entry_words({:invalid, :zero}, _p, _d), do: "Enter an amount above zero."
  defp entry_words({:invalid, :too_large}, _p, _d), do: "That amount is too large."
  defp entry_words(_other, _p, _d), do: nil

  defp blocked_words(:not_enough_usdc, p), do: "Not enough #{p.asset} on #{Catalog.chain_name(p)}"
  defp blocked_words(reason, _p), do: Map.fetch!(@blocked_copy, reason)

  defp refusal_words(:wrong_signer, _p), do: "Use one of your account's own wallets."
  defp refusal_words(:authentication_required, _p), do: "Sign in again to use your wallet here."

  defp refusal_words(:earn_unavailable, _p),
    do: "Earn is not available right now. Try again later."

  defp refusal_words(:chain_unavailable, p),
    do: "We couldn't reach #{Catalog.chain_name(p)} just now. Try again in a moment."

  defp refusal_words(:invalid_chain_response, p),
    do: "#{Catalog.chain_name(p)} sent an answer we couldn't read. Try again in a moment."

  defp refusal_words(:invalid_block_header, p),
    do: "#{Catalog.chain_name(p)} sent a block we couldn't read. Try again in a moment."

  defp refusal_words(:wrong_chain, p),
    do:
      "Our connection to #{Catalog.chain_name(p)} answered for another network. Try again in a moment."
end
