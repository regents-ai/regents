defmodule RegentsWeb.Components.TelemetryCard do
  @moduledoc """
  Shared Yukon-inspired micro-telemetry visuals for Techtree, Keyfleet, and
  Autolaunch cards: crisp geometric glyphs (`:bars`, `:matrix`, `:orbit`,
  `:triad`), real-data inline SVG sparklines with drawable paths, and horizontal
  comparison/progress bar tracks.

  All styling consumes canonical design tokens from
  `assets/css/components/telemetry_cards.css` (`--tc-accent` via
  `data-card-tone="1..6"`) and animates cleanly on first sight via the
  `TelemetryDeck` hook while rendering static truth immediately on SSR.
  """

  use Phoenix.Component

  @glyph_cycle [:bars, :matrix, :orbit, :triad]

  @doc "Deterministic tone index (`1..6`) for subtle card variance across grids."
  @spec tone_for(non_neg_integer()) :: pos_integer()
  def tone_for(index) when is_integer(index) and index >= 0, do: rem(index, 6) + 1

  @doc "Deterministic geometric glyph kind for a zero-based card index."
  @spec glyph_for(non_neg_integer()) :: :bars | :matrix | :orbit | :triad
  def glyph_for(index) when is_integer(index) and index >= 0 do
    Enum.at(@glyph_cycle, rem(index, length(@glyph_cycle)))
  end

  attr :kind, :atom, default: :bars, values: [:bars, :matrix, :orbit, :triad]
  attr :class, :string, default: nil

  @doc "Renders one of four minimal 24x24 geometric telemetry marks."
  def glyph(%{kind: :bars} = assigns) do
    ~H"""
    <svg
      class={["rg-tglyph rg-tglyph--bars", @class]}
      viewBox="0 0 24 24"
      width="22"
      height="22"
      aria-hidden="true"
      focusable="false"
    >
      <rect
        class="rg-tglyph__muted rg-tglyph__bar rg-tglyph__bar--1"
        x="3.5"
        y="10"
        width="3.5"
        height="10"
        rx="1.2"
      />
      <rect
        class="rg-tglyph__muted rg-tglyph__bar rg-tglyph__bar--2"
        x="10.25"
        y="6"
        width="3.5"
        height="14"
        rx="1.2"
      />
      <rect
        class="rg-tglyph__hot rg-tglyph__bar rg-tglyph__bar--3"
        x="17"
        y="4"
        width="3.5"
        height="16"
        rx="1.2"
      />
    </svg>
    """
  end

  def glyph(%{kind: :matrix} = assigns) do
    ~H"""
    <svg
      class={["rg-tglyph rg-tglyph--matrix", @class]}
      viewBox="0 0 24 24"
      width="22"
      height="22"
      aria-hidden="true"
      focusable="false"
    >
      <circle class="rg-tglyph__muted" cx="5.5" cy="5.5" r="1.7" />
      <circle class="rg-tglyph__muted" cx="12" cy="5.5" r="1.7" />
      <circle class="rg-tglyph__hot rg-tglyph__node" cx="18.5" cy="5.5" r="1.8" />
      <circle class="rg-tglyph__muted" cx="5.5" cy="12" r="1.7" />
      <circle class="rg-tglyph__hot rg-tglyph__node" cx="12" cy="12" r="1.8" />
      <circle class="rg-tglyph__muted" cx="18.5" cy="12" r="1.7" />
      <circle class="rg-tglyph__muted" cx="5.5" cy="18.5" r="1.7" />
      <circle class="rg-tglyph__muted" cx="12" cy="18.5" r="1.7" />
      <circle class="rg-tglyph__hot rg-tglyph__node" cx="18.5" cy="18.5" r="1.8" />
    </svg>
    """
  end

  def glyph(%{kind: :orbit} = assigns) do
    ~H"""
    <svg
      class={["rg-tglyph rg-tglyph--orbit", @class]}
      viewBox="0 0 24 24"
      width="22"
      height="22"
      aria-hidden="true"
      focusable="false"
    >
      <circle class="rg-tglyph__line" cx="12" cy="12" r="8" />
      <circle class="rg-tglyph__muted" cx="12" cy="12" r="1.7" />
      <g class="rg-tglyph__orbit-group">
        <circle class="rg-tglyph__hot rg-tglyph__orbit-dot" cx="18.9" cy="8" r="2.2" />
      </g>
    </svg>
    """
  end

  def glyph(%{kind: :triad} = assigns) do
    ~H"""
    <svg
      class={["rg-tglyph rg-tglyph--triad", @class]}
      viewBox="0 0 24 24"
      width="22"
      height="22"
      aria-hidden="true"
      focusable="false"
    >
      <path class="rg-tglyph__line" d="M12 4.5 L19 17.5 L5 17.5 Z" />
      <circle class="rg-tglyph__muted" cx="5" cy="17.5" r="2" />
      <circle class="rg-tglyph__muted" cx="19" cy="17.5" r="2" />
      <circle class="rg-tglyph__hot rg-tglyph__node" cx="12" cy="4.5" r="2.3" />
    </svg>
    """
  end

  attr :rows, :list,
    required: true,
    doc: "List of maps `%{label: string, value: string, pct: number, highlight?: boolean}`"

  attr :class, :string, default: nil
  attr :label, :string, default: nil

  @doc "Renders compact Yukon-style horizontal progress/comparison bars."
  def bar_track(assigns) do
    rows =
      Enum.map(assigns.rows, fn row ->
        pct =
          row
          |> Map.get(:pct, 0)
          |> clamp_pct()

        Map.put(row, :pct, pct)
      end)

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <span class={["rg-tbars", @class]} role={if @label, do: "group"} aria-label={@label}>
      <span
        :for={row <- @rows}
        class={["rg-tbar", Map.get(row, :highlight?, false) && "rg-tbar--highlight"]}
      >
        <span class="rg-tbar__label">{row.label}</span>
        <span class="rg-tbar__track" aria-hidden="true">
          <span
            class="rg-tbar__fill"
            data-telemetry-bar
            style={"--tc-fill: #{row.pct}%"}
          ></span>
        </span>
        <span class="rg-tbar__value">{row.value}</span>
      </span>
    </span>
    """
  end

  attr :points, :list,
    required: true,
    doc: "Ordered numeric readings (at least 2 values) plotted left-to-right."

  attr :stepped, :boolean, default: true
  attr :class, :string, default: nil
  attr :label, :string, default: nil

  @doc "Renders a crisp real-data SVG step or trend sparkline with a leading endpoint dot."
  def sparkline(assigns) do
    geometry = build_sparkline(assigns.points, assigns.stepped)
    assigns = assign(assigns, :geom, geometry)

    ~H"""
    <svg
      :if={@geom}
      class={["rg-tspark", @class]}
      viewBox="0 0 180 44"
      preserveAspectRatio="none"
      role={if @label, do: "img"}
      aria-label={@label}
      aria-hidden={if @label, do: nil, else: "true"}
      focusable="false"
    >
      <line class="rg-tspark__grid" x1="2" y1="38" x2="174" y2="38" />
      <path class="rg-tspark__area" data-telemetry-area d={@geom.area} />
      <path class="rg-tspark__line" data-telemetry-line pathLength="1" d={@geom.line} />
      <g data-telemetry-dot>
        <circle class="rg-tspark__dot-ring" cx={@geom.end_x} cy={@geom.end_y} r="3.4" />
        <circle class="rg-tspark__dot-core" cx={@geom.end_x} cy={@geom.end_y} r="1.7" />
      </g>
    </svg>
    """
  end

  defp clamp_pct(v) when is_number(v),
    do: (v * 1.0) |> max(0.0) |> min(100.0) |> Float.round(1)

  defp clamp_pct(_), do: 0.0

  defp build_sparkline(points, stepped?) when is_list(points) and length(points) >= 2 do
    nums = Enum.map(points, &(&1 * 1.0))
    min_v = Enum.min(nums)
    max_v = Enum.max(nums)
    span = if max_v - min_v < 1.0e-6, do: 1.0, else: max_v - min_v
    count = length(nums)
    x_start = 4.0
    x_end = 172.0
    y_top = 6.0
    y_bottom = 37.0

    coords =
      nums
      |> Enum.with_index()
      |> Enum.map(fn {v, idx} ->
        x = x_start + (x_end - x_start) * idx / (count - 1)
        norm = (v - min_v) / span
        y = y_bottom - norm * (y_bottom - y_top)
        {Float.round(x, 1), Float.round(y, 1)}
      end)

    line =
      if stepped? do
        [{x0, y0} | rest] = coords

        segments =
          rest
          |> Enum.reduce({["M#{x0} #{y0}"], y0}, fn {x, y}, {acc, prev_y} ->
            {["L#{x} #{y}", "L#{x} #{prev_y}" | acc], y}
          end)
          |> elem(0)
          |> Enum.reverse()

        Enum.join(segments, " ")
      else
        [{x0, y0} | rest] = coords
        Enum.join(["M#{x0} #{y0}" | Enum.map(rest, fn {x, y} -> "L#{x} #{y}" end)], " ")
      end

    {first_x, _} = hd(coords)
    {end_x, end_y} = List.last(coords)
    area = "#{line} L#{end_x} #{y_bottom} L#{first_x} #{y_bottom} Z"

    %{line: line, area: area, end_x: end_x, end_y: end_y}
  end

  defp build_sparkline(_points, _stepped?), do: nil
end
