defmodule RegentsWeb.Autolaunch.EarnPortfolioComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.Catalog
  alias RegentsWeb.Autolaunch.EarnComponent

  @impl true
  def mount(socket), do: {:ok, assign(socket, positions: AsyncResult.loading(), read_for: nil)}

  @impl true
  def update(%{read: true}, socket), do: {:ok, read(socket)}

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    if socket.assigns.read_for == socket.assigns.current_human_id,
      do: {:ok, socket},
      else: {:ok, socket |> assign(read_for: socket.assigns.current_human_id) |> read()}
  end

  @impl true
  def handle_async(:positions, {:ok, read}, socket),
    do: {:noreply, assign(socket, positions: AsyncResult.ok(read))}

  def handle_async(:positions, {:exit, reason}, socket),
    do: {:noreply, assign(socket, positions: AsyncResult.failed(AsyncResult.loading(), reason))}

  defp read(socket) do
    actor = %Human{human_account_id: socket.assigns.current_human_id}

    socket
    |> assign(positions: AsyncResult.loading())
    |> cancel_async(:positions)
    |> start_async(:positions, fn ->
      Catalog.available_products()
      |> Task.async_stream(&{&1, Earn.read_earn_position(&1.id, %{}, actor: actor)},
        max_concurrency: 8,
        timeout: 15_000,
        on_timeout: :kill_task
      )
      |> Enum.flat_map(fn
        {:ok, item} -> [item]
        {:exit, _} -> []
      end)
    end)
  end

  @impl true
  def render(assigns) do
    rows =
      if assigns.positions.loading,
        do: Enum.map(Catalog.available_products(), &{&1, :loading}),
        else: assigns.positions.result || []

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <section id={@id} class="portfolio__section" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="portfolio__title">Earn</h2>
      <p :if={@positions.failed} class="portfolio__hint" role="alert">
        Your Earn balances couldn't be read just now.
      </p>
      <ul
        :if={@rows != []}
        class="earn-portfolio__rows"
        aria-busy={to_string(not is_nil(@positions.loading))}
      >
        <li :for={{product, read} <- @rows} id={"#{@id}-#{product.id}"} class="earn-portfolio__row">
          <div>
            <strong>{product.asset}</strong>
            <p class="earn-portfolio__muted">{product.market} · {Catalog.chain_name(product)}</p>
          </div>
          <.held id={"#{@id}-#{product.id}"} product={product} read={read} />
        </li>
      </ul>
    </section>
    """
  end

  defp held(%{read: :loading} = assigns) do
    ~H"""
    <span class="earn-portfolio__muted">Reading balance…</span>
    """
  end

  defp held(%{read: {:ok, %{holding: %{position: {:held, balance}}, terms: terms}}} = assigns) do
    assigns = assign(assigns, balance: balance, terms: terms)

    ~H"""
    <div class="earn-portfolio__held">
      <strong id={"#{@id}-balance"}>{EarnComponent.amount(@balance, @product.decimals, @product.asset)}</strong>
      <p class="earn-portfolio__muted">Read at block {Integer.to_string(@terms.block.number)}</p>
    </div>
    <.link navigate={~p"/autolaunch/earn?tab=withdraw"} class="rg-button rg-button--secondary">Withdraw</.link>
    """
  end

  defp held(%{read: {:ok, %{holding: %{position: :none}}}} = assigns) do
    ~H"""
    <p id={"#{@id}-balance"} class="earn-portfolio__muted">Nothing lent yet.</p>
    <.link navigate={~p"/autolaunch/earn"} class="rg-button rg-button--secondary">Deposit</.link>
    """
  end

  defp held(%{read: {:error, _}} = assigns) do
    ~H"""
    <p id={"#{@id}-balance"} class="earn-portfolio__muted" role="alert">Couldn't be read just now.</p>
    """
  end
end
