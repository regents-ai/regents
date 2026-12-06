defmodule RegentsWeb.Autolaunch.ExposurePortfolioComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Exposure
  alias Regents.Autolaunch.Exposure.Deployment
  alias RegentsWeb.Autolaunch.ExposureFormat, as: F

  @impl true
  def mount(socket), do: {:ok, assign(socket, holdings: AsyncResult.loading(), read_for: nil)}

  @impl true
  def update(assigns, socket) do
    socket = assign(socket, assigns)

    if socket.assigns.read_for == socket.assigns.current_human_id,
      do: {:ok, socket},
      else:
        {:ok,
         socket
         |> assign(read_for: socket.assigns.current_human_id, holdings: AsyncResult.loading())
         |> read()}
  end

  @impl true
  def handle_event("retry_holdings", _, socket), do: {:noreply, read(socket)}

  @impl true
  def handle_async(:holdings, {:ok, read}, socket),
    do: {:noreply, assign(socket, holdings: AsyncResult.ok(socket.assigns.holdings, read))}

  def handle_async(:holdings, {:exit, reason}, socket),
    do: {:noreply, assign(socket, holdings: AsyncResult.failed(socket.assigns.holdings, reason))}

  defp read(socket) do
    actor = %Human{human_account_id: socket.assigns.current_human_id}

    socket
    |> assign(holdings: AsyncResult.loading(socket.assigns.holdings, true))
    |> start_async(:holdings, fn -> read_positions(actor) end)
  end

  defp read_positions(actor) do
    with {:ok, %{series: all}} <- Deployment.current() do
      {kept, unread} = Enum.reduce(all, {[], 0}, &count_holding(&1, actor, &2))
      {:ok, kept, unread, length(all)}
    end
  end

  defp count_holding(addr, actor, {kept, unread}) do
    case Exposure.exposure_holdings(addr, %{}, actor: actor) do
      {:ok, h} when h.overnight + h.session > 0 -> {[h | kept], unread}
      {:ok, _} -> {kept, unread}
      {:error, _} -> {kept, unread + 1}
    end
  end

  @impl true
  def render(assigns) do
    {positions, unread, total} =
      case assigns.holdings.result do
        {:ok, p, u, t} -> {p, u, t}
        _ -> {[], 0, 0}
      end

    assigns = assign(assigns, positions: positions, unread: unread, total: total)

    ~H"""
    <section id={@id} class="portfolio__section" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="portfolio__title">Isolated Exposure to After-hours Stocks</h2>
      <div
        :if={@holdings.failed || match?({:error, _}, @holdings.result) || @unread > 0}
        class="portfolio__hint"
      >
        <span role="alert">
          {if @unread > 0 && @unread < @total && !@holdings.failed,
            do: "Some series couldn't be read. Showing the positions that loaded.",
            else: "Your After-hours and Market-hours tokens couldn't be read just now."}
        </span>
        <button
          type="button"
          class="rg-button rg-button--secondary"
          phx-click="retry_holdings"
          phx-target={@myself}
          disabled={!!@holdings.loading}
        >
          Retry
        </button>
      </div>
      <div :if={@holdings.loading} class="market-list__scroll" aria-busy="true">
        <span class="loading-block"></span>
      </div>
      <div :if={@positions != []} class="market-list__scroll">
        <table class="market-list__table exposure__table">
          <caption class="visually-hidden">Your After-hours and Market-hours tokens</caption>
          <thead>
            <tr>
              <th scope="col">Series</th>
              <th scope="col">After-hours</th>
              <th scope="col">Market-hours</th>
              <th scope="col">Value</th>
              <th scope="col"><span class="visually-hidden">Action</span></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={h <- @positions} id={"#{@id}-#{h.series.address}"}>
              <td data-label="Series">
                {h.series.stock.symbol} to {F.moment(List.last(h.series.boundaries))}
              </td>
              <td data-label="After-hours">{F.tokens(h.overnight, h.series.stock.decimals)}</td>
              <td data-label="Market-hours">{F.tokens(h.session, h.series.stock.decimals)}</td>
              <td data-label="Value">{value(h)}</td>
              <td class="exposure__row-action">
                <.link navigate={series_path(h)} class="rg-button rg-button--secondary">
                  {if redeemable?(h), do: "Redeem", else: "View series"}
                </.link>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div
        :if={match?({:ok, [], 0, _}, @holdings.result)}
        class="market-list__scroll market-list__empty"
      >
        <h2>No tokens yet</h2>
        <p>After-hours and Market-hours tokens you mint or buy appear here.</p>
        <.link navigate={~p"/autolaunch/stock/isolated-afters"} class="rg-button rg-button--secondary">Mint tokens</.link>
      </div>
    </section>
    """
  end

  defp redeemable?(%{redeemable: %{overnight: o, session: s}}), do: o > 0 or s > 0

  defp series_path(h) do
    q = [series: h.series.address] ++ if(redeemable?(h), do: [tab: "redeem"], else: [])
    ~p"/autolaunch/stock/isolated-afters?#{q}"
  end

  defp value(%{series: %{settled: 0}}), do: "—"

  defp value(%{series: %{status: :ended} = s, redeemable: %{paid: p}}),
    do: "#{F.tokens(p, s.stock.decimals)} #{s.stock.symbol}"

  defp value(%{series: s} = h) do
    unit = Integer.pow(10, s.stock.decimals)
    F.usd(div(h.overnight * s.night + h.session * s.day, unit))
  end
end
