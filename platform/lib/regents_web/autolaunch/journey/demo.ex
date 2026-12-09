defmodule RegentsWeb.Autolaunch.Journey.Demo do
  @moduledoc """
  The interactive market desk closing Autolaunch's scroll journey: switch between Base
  tokenized stocks, Robinhood 24/7 stocks, and cross-chain pairs, with each rail's top
  live catalog entries arriving down its cable.
  """

  use Phoenix.LiveComponent

  import RegentsWeb.Autolaunch.Journey, only: [line: 1]

  alias RegentsWeb.Components.Journey
  alias RegentsWeb.Components.Marketing

  @rails %{
    "base" => "M20 38 V271",
    "robinhood" => "M52 38 C52 58 20 52 20 76 V271",
    "auction" => "M84 38 C84 62 20 50 20 80 V271"
  }
  @nodes [87, 133, 179, 225, 271]

  @impl true
  def mount(socket), do: {:ok, assign(socket, mode: "base", rails: @rails, nodes: @nodes)}

  @impl true
  def handle_event("choose", %{"mode" => mode}, socket) do
    if Enum.any?(socket.assigns.reading.rails, &(&1.id == mode)),
      do: {:noreply, assign(socket, :mode, mode)},
      else: {:noreply, socket}
  end

  def handle_event("choose", _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :rail, Enum.find(assigns.reading.rails, &(&1.id == assigns.mode)))

    ~H"""
    <section
      id={@id}
      class="section alj-demo"
      phx-hook="AutolaunchDemo"
      data-mode={@mode}
      aria-labelledby={"#{@id}-title"}
    >
      <div class="shead">
        <h2 class="shead__title" id={"#{@id}-title"}>Live market catalog</h2>
        <p class="shead__lede">
          Inspect routed Base stocks, Robinhood 24/7 stocks, and equal-notional cross-chain pairs.
        </p>
      </div>

      <div class="alj-demo__box">
        <div class="alj-demo__tabs" role="tablist" aria-label="Autolaunch markets">
          <button
            :for={rail <- @reading.rails}
            type="button"
            role="tab"
            id={"#{@id}-tab-#{rail.id}"}
            class="alj-tab"
            data-tone={rail.id}
            aria-selected={to_string(rail.id == @mode)}
            aria-controls={"#{@id}-panel"}
            tabindex={if rail.id == @mode, do: "0", else: "-1"}
            phx-click="choose"
            phx-value-mode={rail.id}
            phx-target={@myself}
          >
            <span class="alj-tab__port" aria-hidden="true"></span>
            <span class="alj-tab__name" title={rail.name}>{rail.name}</span>
            <span class="alj-tab__count">{rail.count}</span>
          </button>
        </div>

        <div
          class="alj-demo__screen"
          id={"#{@id}-panel"}
          role="tabpanel"
          aria-labelledby={"#{@id}-tab-#{@mode}"}
        >
          <div class="alj-demo__cable" id={"#{@id}-cable"} phx-update="ignore" aria-hidden="true">
            <span
              :for={rail <- @reading.rails}
              class="alj-demo__socket"
              data-mode={rail.id}
              data-tone={rail.id}
            ></span>
            <svg class="alj-demo__rails" viewBox="0 0 104 306" width="104" height="306">
              <g :for={rail <- @reading.rails} data-mode={rail.id} data-tone={rail.id}>
                <Journey.wire name={"rail-" <> rail.id} d={@rails[rail.id]} lit comet />
              </g>
              <circle :for={y <- @nodes} class="alj-demo__node" cx="20" cy={y} r="3" />
            </svg>
          </div>
          <p class="alj-demo__count">
            <span class="alj-demo__figure">{@rail.count}</span> {@rail.unit}
          </p>
          <ol :if={@rail.rows != []} class="alj-demo__rows">
            <li :for={row <- @rail.rows} class="alj-demo__row">
              <a href={row.href}><.line row={row} /></a>
            </li>
          </ol>
          <p :if={@rail.rows == []} class="alj-demo__empty">Nothing listed yet.</p>
        </div>

        <Marketing.cta_button label={@rail.cta_label} href={@rail.cta_href} brand />
      </div>
    </section>
    """
  end
end
