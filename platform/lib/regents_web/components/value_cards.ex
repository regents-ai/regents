defmodule RegentsWeb.Components.ValueCards do
  @moduledoc """
  Value cards: a row of cards taken from the template's value cards
  (`skills/vgpu-island/references/value-cards.md` in ash-template). The
  Overview's row has one card for each product; a product's page has that
  product's own six, as its site shows them.

  A card is dark in both themes. From the top: a square panel of small coloured
  glyphs that moves and follows a mouse, drawn on the GPU by the `ValueCard`
  hook (`assets/js/hooks/value_card.ts`); the product's name in its colour
  beside its place in the row; one line saying what the product is for; a
  sentence; and, under a dashed rule, where the card goes.

  A still frame of the same panel (`priv/static/images/value-cards/<id>.webp`,
  drawn by `npm run stills:value-cards`) is the picture until the panel has
  drawn, and stays where it cannot be: no WebGPU, no JavaScript, or a visitor
  who asked for less motion.

  Each card is a map:

    * `:id` - the panel's path in `assets/js/value_cards/panels/` without its
      `.ts`: `"blob"` for one of this site's own, `"patchbay/ask"` for one in a
      product's folder. The last part names the card in the row's ids
    * `:name` - the product's name, one or two words
    * `:headline` - one line, ending with a full stop
    * `:line` - one sentence
    * `:tint` - the colour the name takes, reading at 4.5:1 on the card
    * `:action` - two words for where the card goes
    * `:href` - a page of this site, opened in the same tab as a plain page
      load, or another site's address, which opens in a new tab
  """

  use Phoenix.Component
  use RegentsWeb, :verified_routes

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Components.PostMath

  attr :id, :string, required: true
  attr :label, :string, required: true, doc: "names the row for screen readers"
  attr :cards, :list, required: true

  attr :layout, :string,
    default: "grid",
    values: ~w(grid two four compact compact-two compact-four),
    doc: "grid column density and panel height variant"

  attr :class, :string, default: nil

  def value_cards(assigns) do
    ~H"""
    <ul
      id={@id}
      class={["value-cards", @layout != "grid" && "value-cards--#{@layout}", @class]}
      aria-label={@label}
    >
      <li
        :for={card <- @cards}
        id={"#{@id}-#{Path.basename(card.id)}"}
        class="value-card"
        style={"--value-card-tint: #{card.tint}"}
        phx-hook="ValueCard"
        phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
        data-value-card={card.id}
      >
        <a
          href={card.href}
          target={away?(card.href) && "_blank"}
          rel={away?(card.href) && "noopener noreferrer"}
          class="value-card__face"
        >
          <.face
            id={"#{@id}-#{Path.basename(card.id)}"}
            card={card}
            away={away?(card.href)}
          />
        </a>
      </li>
    </ul>
    """
  end

  attr :id, :string, required: true
  attr :panel_id, :string, required: true
  attr :class, :string, default: "value-card__panel"
  attr :post_math, :map, default: nil

  @doc """
  Renders the animated WebGPU panel stage with its WebP still fallback.

  The enclosing card element must attach `phx-hook="ValueCard"`,
  `phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}`, and
  `data-value-card={panel_id}`.
  """
  def panel(assigns) do
    ~H"""
    <div class={@class} aria-hidden="true">
      <PostMath.stamp :if={@post_math} post_math={@post_math} />
      <img
        class="value-card__still"
        src={~p"/images/value-cards/#{Path.split(@panel_id <> ".webp")}"}
        alt=""
        width="600"
        height="600"
        loading="lazy"
        decoding="async"
      />
      <div id={"#{@id}-stage"} class="value-card__stage" phx-update="ignore">
        <canvas data-value-card-canvas></canvas>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :card, :map, required: true
  attr :away, :boolean, default: false

  defp face(assigns) do
    ~H"""
    <.panel id={@id} panel_id={@card.id} post_math={@card[:post_math]} />
    <div class="value-card__words">
      <p class="value-card__name">{@card.name}</p>
      <p class="value-card__headline">{@card.headline}</p>
      <p class="value-card__line">{@card.line}</p>
      <p :if={@card[:access_badge] || @card[:first_safe_action]} class="value-card__access">
        <span :if={@card[:access_badge]} class="value-card__access-badge">{@card.access_badge}</span>
        <span :if={@card[:first_safe_action]} class="value-card__safe-action">
          First safe step: {@card.first_safe_action}
        </span>
      </p>
      <p class="value-card__action">
        {@card.action}<span :if={@away} class="visually-hidden">, opens in a new tab</span>
        <Regent.Icons.icon
          name={if @away, do: "arrow-up-right", else: "arrow-right"}
          class="value-card__arrow"
        />
      </p>
    </div>
    """
  end

  defp away?(href), do: String.starts_with?(href, "https://")
end
