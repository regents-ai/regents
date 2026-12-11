defmodule RegentsWeb.Components.AppHero do
  @moduledoc """
  The top section the product shell's own pages share (`/app`, `/start`, `/account`
  and its pages): the page's title and its one main action on one side, the page's
  picture or its first choice on the other, and a row of the page's figures under
  both.

  The side slot takes a GPU picture that already draws its own still face (a
  `LabBlocks.hero`, an account picture) or, on `/start`, the ways to connect. The
  section has no frame of its own and sits on the page's ground, so a picture that
  starts in the ground's colour has no edge. Without a side the section is one
  compact column (`app-hero--words`).

  The figures slot takes a plain `<dl>`: each `<div>` in it, one `<dt>` and one `<dd>`,
  becomes a tile of the same height whatever its figure says (a list of rows on a
  phone). Anything else in the slot sits under that row. Styles are in
  `assets/css/components/app_hero.css`.
  """

  use Phoenix.Component

  attr :id, :string, required: true
  attr :title_id, :string, required: true, doc: "The id of the page's `<h1>`."
  attr :class, :any, default: nil
  attr :rest, :global

  slot :title, required: true
  slot :lede
  slot :actions
  slot :note, doc: "One quiet line under the actions."
  slot :figures
  slot :side, doc: "The page's picture, or its first choice, beside the words."

  def hero(assigns) do
    ~H"""
    <header id={@id} class={["app-hero", @side == [] && "app-hero--words", @class]} {@rest}>
      <div class="app-hero__words">
        <h1 id={@title_id} class="app-hero__title">{render_slot(@title)}</h1>
        <p :if={@lede != []} class="app-hero__lede">{render_slot(@lede)}</p>
        <div :if={@actions != []} class="app-hero__actions">{render_slot(@actions)}</div>
        <p :if={@note != []} class="app-hero__note">{render_slot(@note)}</p>
      </div>
      <div :if={@side != []} class="app-hero__side">{render_slot(@side)}</div>
      <div :if={@figures != []} class="app-hero__figures">{render_slot(@figures)}</div>
    </header>
    """
  end
end
