defmodule RegentsWeb.Autolaunch.TestFundsComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Regents.Autolaunch.Stocks.Faucet
  alias RegentsWeb.Autolaunch.OnchainSteps
  alias RegentsWeb.Live.Session

  @impl true
  def mount(socket), do: {:ok, Session.check_component_lease(socket, &take_account/2)}

  @impl true
  def update(assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> OnchainSteps.adopt()
     |> assign_new(:outcome, fn -> nil end)
     |> assign(:stocks, Faucet.stocks())}
  end

  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, & &1)

  @impl true
  def render(assigns) do
    ~H"""
    <section
      id={@id}
      class="launchpad-form-section rg-panel rg-panel--surface"
      aria-label="Test funds"
    >
      <header>
        <div>
          <p class="autolaunch-kicker">{Regents.Autolaunch.Lab.label()}</p>
          <Regent.Structure.section_bar>
            <h2 class="rg-section-bar__label">Test funds</h2>
          </Regent.Structure.section_bar>
        </div>
      </header>
      <p>
        Test assets on this Base fork only; they have no mainnet value. Funds go to the receiving wallet shown below.
      </p>
      <p :if={@signed_in} class="autolaunch-draft-hint">
        Receiving wallet:
        <Regent.Primitives.address id={"#{@id}-wallet"} address={@signed_in} chain="test" />
      </p>
      <div :if={@signed_in} class="launch-wallet-controls">
        <Regent.Primitives.button
          type="button"
          phx-click="grant"
          phx-value-kind="regent"
          phx-target={@myself}
          variant="secondary"
        >
          Get 1,000 test REGENT
        </Regent.Primitives.button>
        <Regent.Primitives.button
          :for={stock <- @stocks}
          type="button"
          phx-click="grant"
          phx-value-kind="stock"
          phx-value-stock={stock.address}
          phx-target={@myself}
          variant="secondary"
        >Get test {stock.symbol}</Regent.Primitives.button>
        <Regent.Primitives.button
          :if={@stocks != []}
          type="button"
          phx-click="grant"
          phx-value-kind="usdc"
          phx-target={@myself}
          variant="secondary"
        >
          Get 1,000 test USDC
        </Regent.Primitives.button>
      </div>
      <p
        :if={match?({:ok, _}, @outcome)}
        class="autolaunch-draft-notice autolaunch-draft-notice--success"
        role="status"
      >
        {grant_copy(@outcome)}
      </p>
      <p :if={match?({:error, _}, @outcome)} class="autolaunch-draft-error" role="alert">
        {elem(@outcome, 1)}
      </p>
    </section>
    """
  end

  @impl true
  def handle_event("grant", %{"kind" => kind} = params, socket) do
    wallet = socket.assigns.signed_in

    {:noreply,
     socket
     |> assign(outcome: nil)
     |> start_async({:grant, make_ref()}, fn -> grant(kind, wallet, params["stock"]) end)}
  end

  @impl true
  def handle_async({:grant, _}, {:ok, result}, socket),
    do: {:noreply, assign(socket, outcome: result)}

  def handle_async({:grant, _}, {:exit, _}, socket),
    do: {:noreply, assign(socket, outcome: {:error, OnchainSteps.copy(:unavailable)})}

  defp grant(_, nil, _), do: {:error, "Sign in to receive test funds."}
  defp grant("regent", wallet, _), do: Faucet.regent(wallet)
  defp grant("stock", wallet, stock) when is_binary(stock), do: Faucet.stock(wallet, stock)
  defp grant("usdc", wallet, _), do: Faucet.usdc(wallet)
  defp grant(_, _, _), do: {:error, "That test asset is not available."}

  defp grant_copy({:ok, %{symbol: s, amount: a, balance: b, hash: h}}),
    do: "Sent #{a} #{s}. This wallet now holds #{b} #{s}. Transaction #{h}."
end
