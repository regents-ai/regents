defmodule RegentsWeb.Autolaunch.Components.CreateForm do
  @moduledoc false
  use RegentsWeb, :html

  import RegentsWeb.Autolaunch.Components.XConnections, only: [connection: 1]

  alias Regents.Autolaunch.StoredImage
  alias RegentsWeb.Autolaunch.Components.MarketCard

  attr :id, :string, required: true
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :open, :boolean, default: false
  slot :inner_block, required: true

  def fold(assigns) do
    ~H"""
    <details id={@id} class="create-fold" open={@open} phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="create-fold__head">
        <span class="create-fold__icon"><Regent.Icons.icon name={@icon} /></span>
        <span class="create-fold__title">{@title}</span>
        <Regent.Icons.icon name="chevron-down" class="create-fold__chevron" />
      </summary>
      <div class="create-fold__body">{render_slot(@inner_block)}</div>
    </details>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  slot :current, required: true
  slot :inner_block, required: true

  def menu(assigns) do
    ~H"""
    <div
      id={@id}
      class="create-menu"
      phx-hook="MotionPanels"
      phx-click-away={close_menu(@id)}
      phx-window-keydown={close_menu(@id)}
      phx-key="Escape"
    >
      <span id={"#{@id}-label"} class="create-page__label">{@label}</span>
      <button
        type="button"
        id={"#{@id}-button"}
        class="create-menu__button"
        aria-haspopup="true"
        aria-expanded="false"
        aria-controls={"#{@id}-list"}
        aria-labelledby={"#{@id}-label #{@id}-button"}
        phx-mounted={JS.ignore_attributes(["aria-expanded"])}
        phx-click={toggle_menu(@id)}
      >
        {render_slot(@current)}
        <Regent.Icons.icon name="chevron-down" class="create-menu__chevron" />
      </button>
      <div
        id={"#{@id}-list"}
        class="create-menu__list"
        hidden
        phx-hook=".CreateMenu"
        data-close={close_menu(@id)}
        data-button={"#{@id}-button"}
        {RegentsWeb.Motion.panel("menu", ["hidden"])}
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".CreateMenu">
      export default {
        mounted() {
          const container = this.el.closest(".create-menu")
          const button = document.getElementById(this.el.dataset.button)
          this.close = () => { if (!this.el.hidden) this.js().exec(this.el.dataset.close) }
          this.onPointerDown = e => { if (!this.el.hidden && container && !container.contains(e.target)) this.close() }
          this.onFocusOut = e => { if (!this.el.hidden && container && (!(e.relatedTarget instanceof Node) || !container.contains(e.relatedTarget))) this.close() }
          document.addEventListener("pointerdown", this.onPointerDown, true)
          container?.addEventListener("focusout", this.onFocusOut)
          this.el.addEventListener("click", e => { if (e.detail > 0 && e.target.closest("label")) this.close() })
          this.el.addEventListener("keydown", e => { if (e.key === "Enter" && e.target.type === "radio") { e.preventDefault(); this.close(); button?.focus() } })
        },
        destroyed() {
          document.removeEventListener("pointerdown", this.onPointerDown, true)
          this.el.closest(".create-menu")?.removeEventListener("focusout", this.onFocusOut)
        }
      }
    </script>
    """
  end

  def close_menu(js \\ %JS{}, id) do
    js
    |> JS.set_attribute({"hidden", "hidden"}, to: "##{id}-list")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id}-button")
  end

  defp toggle_menu(id) do
    JS.toggle_attribute({"hidden", "hidden"}, to: "##{id}-list")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "##{id}-button")
    |> JS.focus_first(to: "##{id}-list")
  end

  def signed_out_socials(assigns) do
    ~H"""
    <ul class="connections__list">
      <.connection
        :for={{label, icon} <- [{"X", :x}, {"GitHub", :github}, {"ENS", :ens}]}
        label={label}
        icon={icon}
      >
        <:actions>
          <Regent.Primitives.button type="button" variant="secondary" data-account-target="sign-in">Sign in</Regent.Primitives.button>
        </:actions>
      </.connection>
    </ul>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :symbol, :string, required: true
  attr :image, :string, default: nil
  attr :color, :string, default: nil
  attr :pair, :string, required: true
  attr :chain, :atom, required: true, values: [:base, :robinhood]
  attr :sold, :string, required: true
  attr :connections, :map, default: %{}
  attr :terms, :list, required: true

  slot :row, required: true do
    attr :label, :string, required: true
  end

  def summary_card(assigns) do
    assigns =
      assign(assigns,
        name: present(assigns.name, "Your token"),
        symbol: present(String.upcase(assigns.symbol), "TICKER"),
        creator: List.first(MarketCard.connection_list(assigns.connections))
      )

    ~H"""
    <article id={@id} class="create-card rg-panel rg-panel--surface">
      <div class="create-card__top">
        <span class="create-card__tile" style={@color && "--image-color: #{@color}"}>
          <img
            :if={@image not in [nil, ""]}
            src={StoredImage.sized(@image, 160)}
            alt=""
            width="56"
            height="56"
            decoding="async"
          />
          <span :if={@image in [nil, ""]} aria-hidden="true">{String.first(@name)}</span>
        </span>
        <div class="create-card__names">
          <strong>{@name}</strong>
          <span>{@symbol} / {@pair}</span>
          <span :if={@creator}>by {@creator.handle}</span>
        </div>
      </div>
      <span class="create-card__chain">
        <span class={"create-chain create-chain--#{@chain}"} aria-hidden="true"></span>
        {Regents.Autolaunch.LaunchChain.label(@chain)}
      </span>
      <div class="create-card__sold">
        <span class="create-card__meter" aria-hidden="true"><i style={"width: #{@sold}"}></i></span>
        <p><span>Auction</span><span>{@sold}</span></p>
      </div>
      <dl class="create-card__rows">
        <div :for={row <- @row}>
          <dt>{row.label}</dt><dd>{render_slot(row)}</dd>
        </div>
      </dl>
      <Regent.Primitives.disclosure
        id={"#{@id}-terms"}
        summary="Every term"
        class="create-card__terms"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <dl class="create-card__rows create-card__rows--terms">
          <div :for={{label, value} <- @terms}>
            <dt>{label}</dt><dd>{value}</dd>
          </div>
        </dl>
      </Regent.Primitives.disclosure>
    </article>
    """
  end

  defp present(value, placeholder) do
    case String.trim(value || "") do
      "" -> placeholder
      v -> v
    end
  end
end
