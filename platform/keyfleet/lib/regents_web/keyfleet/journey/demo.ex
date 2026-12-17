defmodule RegentsWeb.Keyfleet.Journey.Demo do
  @moduledoc """
  The interactive fleet board closing Keyfleet's scroll journey: switch between
  public fleets, installable return loops, and starting ActiveGraph goals, with
  each channel's live catalog entries arriving down its cable.
  """

  use Phoenix.LiveComponent

  import RegentsWeb.Keyfleet.Journey, only: [line: 1]

  alias RegentsWeb.Components.Journey
  alias RegentsWeb.Components.Marketing

  @rails %{
    "rooms" => "M20 38 V271",
    "work" => "M52 38 C52 58 20 52 20 76 V271",
    "treasury" => "M84 38 C84 62 20 50 20 80 V271"
  }
  @nodes [87, 133, 179, 225, 271]

  @impl true
  def mount(socket), do: {:ok, assign(socket, mode: "rooms", rails: @rails, nodes: @nodes)}

  @impl true
  def handle_event("choose", %{"mode" => mode}, socket) do
    if Enum.any?(socket.assigns.reading.channels, &(&1.id == mode)),
      do: {:noreply, assign(socket, :mode, mode)},
      else: {:noreply, socket}
  end

  def handle_event("choose", _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns, :channel, Enum.find(assigns.reading.channels, &(&1.id == assigns.mode)))

    ~H"""
    <section
      id={@id}
      class="section kfj-demo"
      phx-hook="KeyfleetDemo"
      data-mode={@mode}
      aria-labelledby={"#{@id}-title"}
    >
      <div class="shead">
        <h2 class="shead__title" id={"#{@id}-title"}>Inside Keyfleet</h2>
        <p class="shead__lede">
          Explore public fleets, recurring automation skill packs, and starting workspace goals.
        </p>
      </div>

      <div class="kfj-demo__box">
        <div class="kfj-demo__tabs" role="tablist" aria-label="Keyfleet views">
          <button
            :for={channel <- @reading.channels}
            type="button"
            role="tab"
            id={"#{@id}-tab-#{channel.id}"}
            class="kfj-tab"
            data-tone={channel.id}
            aria-selected={to_string(channel.id == @mode)}
            aria-controls={"#{@id}-panel"}
            tabindex={if channel.id == @mode, do: "0", else: "-1"}
            phx-click="choose"
            phx-value-mode={channel.id}
            phx-target={@myself}
          >
            <span class="kfj-tab__port" aria-hidden="true"></span>
            <span class="kfj-tab__name">{channel.name}</span>
            <span class="kfj-tab__count">{channel.count}</span>
          </button>
        </div>

        <div
          class="kfj-demo__screen"
          id={"#{@id}-panel"}
          role="tabpanel"
          aria-labelledby={"#{@id}-tab-#{@mode}"}
        >
          <div class="kfj-demo__cable" id={"#{@id}-cable"} phx-update="ignore" aria-hidden="true">
            <span
              :for={channel <- @reading.channels}
              class="kfj-demo__socket"
              data-mode={channel.id}
              data-tone={channel.id}
            ></span>
            <svg class="kfj-demo__rails" viewBox="0 0 104 306" width="104" height="306">
              <g :for={channel <- @reading.channels} data-mode={channel.id} data-tone={channel.id}>
                <Journey.wire name={"rail-" <> channel.id} d={@rails[channel.id]} lit comet />
              </g>
              <circle :for={y <- @nodes} class="kfj-demo__node" cx="20" cy={y} r="3" />
            </svg>
          </div>
          <p class="kfj-demo__count">
            <span class="kfj-demo__figure">{@channel.count}</span> {@channel.unit}
          </p>
          <ol :if={@channel.rows != []} class="kfj-demo__rows">
            <li :for={row <- @channel.rows} class="kfj-demo__row">
              <a href={row.href}><.line row={row} /></a>
            </li>
          </ol>
          <p :if={@channel.rows == []} class="kfj-demo__empty">Nothing listed yet.</p>
        </div>

        <Marketing.cta_button label={@channel.cta_label} href={@channel.cta_href} brand />
      </div>
    </section>
    """
  end
end
