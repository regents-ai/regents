defmodule RegentsWeb.Techtree.Components.Landscape do
  @moduledoc """
  An illustrative score surface shared by the Techtree headers and walkthrough.
  Each row is a slice through the same two hills and basin. The nodes and edges
  are projected from that surface too. Nothing here represents a measured score.
  """
  use Phoenix.Component

  alias Phoenix.LiveView.JS

  # Sample the height field once at compile time. Depth grows toward the viewer.
  hill = fn x, z, cx, cz, w, d ->
    :math.exp(-:math.pow((x - cx) / w, 2) - :math.pow((z - cz) / d, 2))
  end

  project = fn i, j ->
    z = j / 24
    x = (i / 96 - 0.5) / (0.9 + 0.22 * z) + 0.5 - 0.09 * (z - 0.4)

    score =
      0.66 * hill.(x, z, 0.16, 0.38, 0.12, 0.32) +
        hill.(x, z, 0.76, 0.38, 0.13, 0.32) -
        0.35 * hill.(x, z, 0.43, 0.43, 0.14, 0.28) +
        0.17 * :math.cos(13 * x + 3 * z)

    {round(i * 12.5), round(71 + 123 * z - score * 104)}
  end

  # Hide the back of each ridge. A ridge blocks any point below it in its column.
  visible =
    for i <- 0..96, into: %{} do
      {points, _} =
        Enum.map_reduce(24..0//-1, 1000, fn j, nearest ->
          {_, y} = point = project.(i, j)
          {{j, if(y < nearest, do: point)}, min(y, nearest)}
        end)

      {i, Map.new(points)}
    end

  line = fn points ->
    points
    |> Enum.chunk_by(&is_nil/1)
    |> Enum.map_join(fn
      [{_, _}, _ | _] = section ->
        "M" <> Enum.map_join(section, " ", fn {x, y} -> "#{x},#{y}" end)

      _ ->
        ""
    end)
  end

  # Close the silhouette along the near edge to tint only the surface itself.
  far =
    for i <- 0..96, do: Enum.min_by(Enum.reject(Map.values(visible[i]), &is_nil/1), &elem(&1, 1))

  near = for i <- 96..0//-1, do: project.(i, 24)
  slices = Enum.map_join(0..24, fn j -> line.(for i <- 0..96, do: visible[i][j]) end)
  grid = Enum.map_join(0..96//2, fn i -> line.(for j <- 0..24, do: visible[i][j]) end)

  # Alternatives form a sparse graph. The selected route visits progressively
  # higher points on the way out of the basin, ending at the right summit.
  ascent = [{50, 14}, {54, 13}, {58, 13}, {62, 12}, {66, 12}, {70, 11}, {74, 9}]

  branches = [
    [{0, 16}, {8, 13}, {16, 9}, {24, 12}, {31, 11}, {39, 14}],
    [{8, 13}, {18, 16}, {24, 12}, {29, 17}, {39, 14}],
    [{16, 9}, {18, 16}, {29, 17}, {41, 18}, {50, 14}],
    [{39, 14}, {50, 14}, {54, 18}, {58, 13}, {63, 17}, {66, 12}, {74, 15}, {74, 9}],
    [{54, 18}, {63, 17}, {74, 15}, {81, 12}, {89, 15}, {96, 11}],
    [{74, 9}, {81, 12}, {87, 9}, {89, 15}]
  ]

  path = fn nodes -> line.(Enum.map(nodes, fn {i, j} -> project.(i, j) end)) end

  dots = fn nodes ->
    Enum.map_join(nodes, fn {i, j} ->
      {x, y} = project.(i, j)
      "M#{x},#{y}v0.01"
    end)
  end

  @paths %{
    face: line.(far ++ near) <> "Z",
    slices: slices,
    grid: grid,
    edges: Enum.map_join(branches, path),
    nodes: dots.(Enum.uniq(List.flatten(branches)) -- ascent),
    climb: path.(ascent),
    steps: dots.(ascent),
    summit: dots.([List.last(ascent)])
  }

  @doc "A theme-aware still gradient under the moving colours of both Techtree headers."
  def hero_glow(assigns) do
    ~H"""
    <div
      id="techtree-glow"
      class="tt-glow"
      aria-hidden="true"
      phx-hook="TechtreeGlow"
      phx-mounted={JS.ignore_attributes(["data-glow-ready"])}
    >
      <canvas id="techtree-glow-canvas" phx-update="ignore"></canvas>
    </div>
    """
  end

  attr :header, :boolean, default: false

  def landscape(assigns) do
    assigns = assign(assigns, :paths, @paths)

    ~H"""
    <svg
      id={@header && "techtree-ascent"}
      phx-hook={@header && "TechtreeAscent"}
      phx-update={@header && "ignore"}
      class="tt-land"
      viewBox="0 -12 1200 230"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <path class="tt-land__face" d={@paths.face} />
      <path class="tt-land__grid" d={@paths.grid} />
      <path class="tt-land__slices" d={@paths.slices} />
      <path class="tt-land__edges" d={@paths.edges} />
      <path class="tt-land__nodes" d={@paths.nodes} />
      <path class="tt-land__route" d={@paths.climb} />

      <path class="tt-land__steps" d={@paths.steps} />
      <path class="tt-land__halo" d={@paths.summit} />
      <path class="tt-land__peak" d={@paths.summit} />
      <path class="tt-land__core" d={@paths.summit} />
      <g class="tt-land__cursor">
        <path d="M0,0v0.01" />
        <path d="M0,0v0.01" />
      </g>
    </svg>
    """
  end
end
