defmodule RegentsWeb.Autolaunch.Components.SwapForm do
  @moduledoc false
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.StoredImage
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  alias RegentsWeb.Autolaunch.TokenDisplay

  @approvals ~w(approval permit2_approval stock_approval token_approval usdc_approval usdg_approval)

  def quarter_portions(bal, portion_fn) do
    for {l, p} <- [{"25%", 25}, {"50%", 50}, {"75%", 75}, {"Max", 100}],
        do: {l, portion_fn.(bal, p)}
  end

  attr :symbol, :string, required: true
  attr :image, :string, default: nil

  def currency_badge(assigns) do
    ~H"""
    <span class="token-swap__currency" title={@symbol}>
      <img
        :if={AutolaunchHelpers.present?(@image)}
        src={StoredImage.sized(@image, 96)}
        width="28"
        height="28"
        decoding="async"
        alt=""
        data-img-fallback="hide"
      />
      <span>{@symbol}</span>
    </span>
    """
  end

  attr :id, :string, required: true
  attr :done, :map, default: nil
  attr :title, :string, default: nil
  attr :dismiss_event, :string, default: "dismiss_done"
  attr :target, :any, default: nil
  attr :lines, :list, default: []
  attr :portfolio, :boolean, default: false
  slot :inner_block

  def toast(assigns) do
    ~H"""
    <aside
      id={@id}
      class="token-swap__toast"
      role="status"
      phx-hook="Toast"
      data-variant={RegentsWeb.Motion.standard("toast")}
    >
      <div>
        <strong>{@title || (@done && @done.title)}</strong>
        <p :for={line <- (@done && @done.lines) || @lines}>{line}</p>
        {render_slot(@inner_block)}
        <AutolaunchHelpers.portfolio_link :if={@portfolio} />
      </div>
      <Regent.Primitives.button
        type="button"
        variant="quiet"
        phx-click={@dismiss_event}
        phx-target={@target}
        aria-label="Dismiss"
        title="Dismiss"
      >
        <Regent.Icons.icon name="x" class="dismiss-icon" />
      </Regent.Primitives.button>
    </aside>
    """
  end

  attr :rest, :global,
    include:
      ~w(id name type value maxlength placeholder aria-label aria-invalid aria-describedby phx-debounce data-onchain-input)

  def decimal_input(assigns) do
    ~H"""
    <input inputmode="decimal" autocomplete="off" spellcheck="false" {@rest} />
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :portions, :list, default: []
  attr :portions_label, :string, default: nil
  attr :amount, :string, required: true
  attr :symbol, :string, required: true
  attr :image, :string, default: nil
  attr :aria_label, :string, required: true
  attr :invalid, :boolean, default: false
  slot :foot

  def amount_leg(assigns) do
    ~H"""
    <div class="token-swap__leg">
      <div class="token-swap__leg-head">
        <label for={@id}>{@label}</label>
        <div
          :if={@portions != []}
          class="token-swap__portions"
          role="group"
          aria-label={@portions_label}
        >
          <button
            :for={{lbl, val} <- @portions}
            type="button"
            phx-click={JS.dispatch("autolaunch:fill", to: "##{@id}", detail: %{value: val})}
          >{lbl}</button>
        </div>
      </div>
      <div class="token-swap__amount-row">
        <.decimal_input
          id={@id}
          name="amount"
          type="text"
          value={@amount}
          placeholder="0"
          aria-label={@aria_label}
          aria-invalid={to_string(@invalid)}
          phx-debounce="300"
        />
        <.currency_badge symbol={@symbol} image={@image} />
      </div>
      <p class="token-swap__leg-foot">{render_slot(@foot)}</p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :text, :any, required: true

  def refusal_line(assigns) do
    ~H"""
    <p
      :if={@text}
      id={@id}
      class="token-swap__error"
      role="alert"
      phx-hook="MotionRefusal"
      data-refused
    >
      {@text}
    </p>
    """
  end

  attr :class, :string, default: "token-swap__submit"
  attr :rest, :global, include: ~w(id type variant disabled phx-click phx-target aria-describedby)
  slot :inner_block, required: true

  def glint_button(assigns) do
    ~H"""
    <Regent.Primitives.button
      class={@class}
      data-press="motion"
      phx-mounted={JS.ignore_attributes("style")}
      {@rest}
    >
      <span class="site-glint" aria-hidden="true"></span>{render_slot(@inner_block)}
    </Regent.Primitives.button>
    """
  end

  attr :label, :string, default: "Sign in"
  attr :class, :string, default: "token-swap__submit"

  def sign_in_button(assigns) do
    ~H"""
    <Regent.Primitives.button type="button" class={@class} data-account-target="sign-in">{@label}</Regent.Primitives.button>
    """
  end

  attr :label, :string, default: "Connect wallet"
  attr :class, :string, default: "token-swap__submit"

  def connect_wallet_button(assigns) do
    ~H"""
    <Regent.Primitives.button type="button" class={@class} data-account-target="connect-wallet">{@label}</Regent.Primitives.button>
    """
  end

  attr :label, :string, required: true

  def idle_button(assigns) do
    ~H"""
    <Regent.Primitives.button
      type="button"
      variant="secondary"
      class="token-swap__submit token-swap__submit--idle"
      disabled
    >{@label}</Regent.Primitives.button>
    """
  end

  attr :class, :string, required: true

  def lost_note(assigns) do
    ~H"""
    <p class={@class} role="status" data-onchain-lost>
      <span>Connection lost. Nothing was sent.</span>
    </p>
    """
  end

  attr :next_step, :map, default: nil
  attr :steps, :list, required: true
  attr :id, :string, required: true
  attr :reverted, :string, default: nil
  attr :signer, :string, default: nil
  attr :chain_name, :string, default: nil
  attr :mismatch, :string, default: nil
  attr :bundle, :boolean, default: false
  attr :check_event, :string, default: "check_again"
  attr :target, :any, default: nil
  attr :blocked, :string, default: nil

  def wallet_step(assigns) do
    shown = pressable(assigns.next_step, assigns.steps)

    assigns =
      assign(assigns,
        shown: shown,
        held: !!(assigns.blocked && shown && !approval?(shown)),
        approvals: moved_on(assigns.steps, shown, assigns.bundle)
      )

    ~H"""
    <p class="token-swap__review-note" role="status" hidden={!@reverted}>{@reverted}</p>
    <p class="token-swap__review-from" hidden={!(@shown && @signer)}>
      Sending from
      <Regent.Primitives.address :if={@signer} id={@id} address={@signer} variant="compact" />
      on {@chain_name}
    </p>
    <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
    <p id={@id <> "-blocked"} class="onchain-note" role="status" hidden={!@blocked}>{@blocked}</p>
    <Regent.Primitives.button
      type="button"
      class="token-swap__submit token-swap__wallet-step"
      data-onchain-step={!@bundle && !@held && @shown && @shown.name}
      data-onchain-bundle={@bundle && !@held && !!@shown}
      data-state={@shown && Map.get(@shown, :state)}
      disabled={@held}
      aria-describedby={@held && @id <> "-blocked"}
      hidden={!@shown}
      phx-mounted={JS.ignore_attributes(["data-awaiting-wallet"])}
    >
      <.wallet_step_label label={@shown && button_label(@shown, @next_step)} />
    </Regent.Primitives.button>
    <Regent.Primitives.button
      :for={step <- @approvals}
      id={"#{@id}-#{step.name}"}
      type="button"
      variant="secondary"
      class="token-swap__submit token-swap__approval"
      data-onchain-step={step.name}
      data-state={step.state}
      phx-mounted={JS.ignore_attributes(["data-awaiting-wallet"])}
    >
      <.wallet_step_label label={step.label} />
    </Regent.Primitives.button>
    <Regent.Primitives.button
      :for={step <- Enum.uniq_by(Enum.filter(@steps, &(&1.state == :stalled)), & &1.entry.hash)}
      type="button"
      variant="secondary"
      class="token-swap__submit"
      phx-click={@check_event}
      phx-value-hash={step.entry.hash}
      phx-target={@target}
    >
      Check again
    </Regent.Primitives.button>
    """
  end

  defp wallet_step_label(assigns) do
    ~H"""
    <span class="token-swap__wallet-step-text" data-press-label>
      <span class="token-swap__wallet-step-label">{@label}</span>
      <span class="token-swap__wallet-step-wait"><span class="token-swap__spinner" aria-hidden="true"></span>
      Confirm in wallet</span>
    </span>
    """
  end

  defp pressable(nil, steps),
    do: if(Enum.all?(steps, &(&1.state == :done)), do: nil, else: List.last(steps))

  defp pressable(next_step, _), do: next_step
  defp moved_on(_, _, true), do: []

  defp moved_on(steps, shown, false),
    do:
      Enum.filter(
        steps,
        &(&1 != shown and approval?(&1) and &1.state in [:sent, :stalled, :done])
      )

  defp approval?(%{name: name}), do: name in @approvals
  defp button_label(%{label: l}, nil), do: "#{l} again"
  defp button_label(%{label: l}, _), do: l
  def step_note(%{state: :done}, _, _, _), do: "Done"
  def step_note(%{state: :sent}, _, _, _), do: "Waiting for the network"

  def step_note(%{state: :stalled}, _, _, _),
    do: "Not confirmed yet. Check again, or look in your wallet activity"

  def step_note(%{state: :reverted}, _, _, _), do: "Did not go through"

  def step_note(%{state: :other}, _, _, _),
    do: "Sent a different transaction. Check your wallet activity"

  def step_note(%{name: n}, i, c, %{name: n}) when c > 1, do: "Step #{i} of #{c}"
  def step_note(_, _, _, _), do: nil

  attr :id, :string, required: true
  attr :done, :boolean, required: true

  def step_mark(assigns) do
    ~H"""
    <span class="token-swap__step-mark" aria-hidden="true"><RegentsWeb.Motion.tick
      :if={@done}
      id={@id}
    /></span>
    """
  end

  attr :id, :string, required: true
  attr :open, :boolean, required: true
  attr :title, :string, default: nil
  attr :facts, :list, default: []
  attr :steps, :list, required: true
  attr :next_step, :map, default: nil
  attr :notice, :string, default: nil
  attr :target, :any, default: nil
  attr :signer, :string, default: nil
  attr :chain_name, :string, default: nil
  attr :mismatch, :string, default: nil
  attr :bundle, :boolean, default: false
  attr :reverted, :string, default: nil
  attr :tickers, :list, default: nil
  attr :focus, :boolean, default: true
  slot :body

  def review_panel(assigns) do
    ws =
      assigns
      |> Map.take(~w(next_step steps reverted signer chain_name mismatch bundle target)a)
      |> Map.put(:id, assigns.id <> "-sender")

    assigns = assign(assigns, :ws, ws)

    ~H"""
    <section
      id={@id}
      class="token-swap__review"
      aria-labelledby={@id <> "-title"}
      tabindex={@focus && "-1"}
      hidden={!@open}
    >
      <header
        :if={!@focus || @open}
        class="token-swap__review-head"
        phx-mounted={@focus && JS.focus(to: "#" <> @id)}
      >
        <h3 id={@id <> "-title"}>{@title}</h3>
        <Regent.Primitives.button
          type="button"
          variant="quiet"
          phx-click="close_review"
          phx-target={@target}
          aria-label="Close"
          title="Close"
        >
          <Regent.Icons.icon name="x" class="close-icon" />
        </Regent.Primitives.button>
      </header>
      {render_slot(@body)}
      <dl :if={@body == []} class="token-swap__review-facts">
        <div :for={[label, value] <- @facts}>
          <dt>{label}</dt><dd>{value}</dd>
        </div>
      </dl>
      <p class="token-swap__review-rule"><span>Continue in your wallet</span></p>
      <p :if={@focus} class="token-swap__review-from" hidden={!@bundle}>
        Your wallet sends these together, in one go.
      </p>
      <ol class="token-swap__steps" role="list">
        <li
          :for={{step, i} <- Enum.with_index(@steps, 1)}
          id={"#{@id}-#{step.name}"}
          phx-hook="MotionStep"
          data-step={step.name}
          data-state={step.state}
          data-current={@next_step && (@bundle || @next_step.name == step.name)}
        >
          <.step_mark id={"#{@id}-#{step.name}-tick"} done={step.state == :done} />
          <span :if={@tickers}><TokenDisplay.marked text={step.label} tickers={@tickers} /></span>
          <span :if={!@tickers}>{step.label}</span>
          <span class="token-swap__step-note">{step_note(
            step,
            i,
            length(@steps),
            !@bundle && @next_step
          )}</span>
        </li>
      </ol>
      <.wallet_step {@ws} />
      <.refusal_line id={"#{@id}-notice"} text={@notice} />
    </section>
    """
  end
end
