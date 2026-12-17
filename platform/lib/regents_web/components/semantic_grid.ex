defmodule RegentsWeb.Components.SemanticGrid do
  @moduledoc """
  A stable map of selectable items. Each item has a string id, accessible label,
  x in half-columns and y in rows. Use scripts/semantic_grid.py to place items
  offline. Set muted: true for nonmatches without changing their positions.

  The caller owns selection, the event handler (receives %{"id" => id}) and
  the cell contents. Pass a selected id from the visible results, or nil if empty.
  """

  use Phoenix.Component

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :items, :list, required: true
  attr :selected, :string, required: true
  attr :on_select, :string, required: true
  attr :target, :any, default: nil
  slot :inner_block, required: true

  def semantic_grid(assigns) do
    columns = 1 + Enum.max(Enum.map(assigns.items, & &1.x), fn -> 0 end) / 2
    rows = 1 + Enum.max(Enum.map(assigns.items, & &1.y), fn -> 0 end) * 0.75
    assigns = assign(assigns, columns: columns, rows: rows)

    ~H"""
    <div
      id={@id}
      class="semantic-grid"
      role="group"
      aria-label={@label}
      phx-hook="SemanticGrid"
      style={"--columns: #{@columns}; --rows: #{@rows}"}
    >
      <button
        :for={item <- @items}
        id={"#{@id}-#{item.id}"}
        type="button"
        class="semantic-grid__cell"
        style={"--x: #{item.x}; --y: #{item.y}"}
        title={item.label}
        aria-label={item.label}
        aria-pressed={to_string(@selected == item.id)}
        tabindex={if @selected == item.id, do: 0, else: -1}
        disabled={Map.get(item, :muted, false)}
        phx-click={@on_select}
        phx-target={@target}
        phx-value-id={item.id}
      >
        {render_slot(@inner_block, item)}
      </button>
    </div>
    """
  end
end
