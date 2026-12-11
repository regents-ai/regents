defmodule RegentsWeb.Account.AccountPicture.Still do
  @moduledoc """
  The Account picture as SVG shapes: what a visitor sees before the GPU picture
  lands, without WebGPU, and when they asked for less motion, so it is the
  whole picture in its own right.

  It shades by the rules the `/app` product map uses
  (`RegentsWeb.Components.LabBlocks.Still`), and the GPU picture
  (`assets/js/account_picture/shaders.ts`) by the same ones, so the two meet
  when one fades over the other. A face is lit by how squarely it meets the
  light, times its cube's exposure, then shaded along itself: a side from its
  top edge down, a top from its back edge forward. A cube is drawn in its own
  colour and each face it shows takes its shading as white or black laid over
  that colour, the same sRGB mix the GPU picture makes. The camera has no
  perspective, so every cube of a kind shades alike and each shade is drawn
  once for all of them.
  """

  alias RegentsWeb.Account.AccountPicture.Scene

  # How bright a face is with no light on it, and how much the light adds.
  @ambient 0.46
  @diffuse 0.54
  # How much lighter a face's first edge is than its second.
  @side_grade {1.08, 0.84}
  @top_grade {1.16, 0.98}
  # A face turned this nearly edge on would draw only a sliver, so it is left out.
  @edge_on 0.1
  # The light pool fades out from the middle in this many steps.
  @pool_steps 8

  @doc """
  Everything the still picture draws, back to front: the light `:pool` on the
  ground (or `nil` with no light), the known `:rings`, and the `:solids`, the
  farthest first. Each solid is its `:kind`, its `:outline` and each face it
  shows as a path with the name of the shade laid over it. `:shades` holds
  every shade those faces name.
  """
  def shapes(scene) do
    camera = scene.camera
    {x, y, _near} = Scene.project(camera, {0.0, 0.0, 0.0})
    middle = {num(x), num(y)}

    %{
      size: Scene.stage(camera) |> then(fn {w, h} -> {num(w), num(h)} end),
      pool: pool(scene, middle),
      rings:
        for {kind, radius} <- [agent: scene.rings.agent, wallet: scene.rings.wallet],
            radius != nil do
          {rx, ry} = Scene.ground_radii(camera, radius)
          %{kind: kind, center: middle, radii: {num(rx), num(ry)}}
        end,
      solids: solids(scene),
      shades: shades(scene)
    }
  end

  defp pool(%{pool: {_radius, strength}}, _middle) when strength <= 0, do: nil

  defp pool(%{pool: {radius, strength}, camera: camera}, middle) do
    {rx, ry} = Scene.ground_radii(camera, radius)

    %{
      center: middle,
      radii: {num(rx), num(ry)},
      # The light falls off as the square of the way to the pool's edge.
      stops:
        for step <- 0..@pool_steps do
          share = step / @pool_steps
          {num(share), Float.round(strength * (1 - share) * (1 - share), 3)}
        end
    }
  end

  defp solids(scene) do
    camera = scene.camera
    %{back: back} = Scene.basis(camera)

    scene.blocks
    |> Enum.map(&Map.put(&1, :center, Scene.center(&1)))
    |> Enum.sort_by(fn block -> camera |> Scene.project(block.center) |> elem(2) end)
    |> Enum.map(fn block ->
      %{
        kind: block.kind,
        outline: polygon(hull(camera, block)),
        faces:
          for face <- faces(block), Scene.dot(face.normal, back) > @edge_on do
            %{
              d: polygon(Enum.map(face.corners, &at(camera, &1))),
              shade: shade(block.kind, face)
            }
          end
      }
    end)
  end

  # Every shade a face can take, by name: the white or black laid over the
  # face's colour at its first edge and at its second (`:stops`), and where
  # those edges run across the box round the face (`:from` and `:to`, as shares
  # of that box), the same for every cube of a kind.
  defp shades(scene) do
    camera = scene.camera
    %{back: back} = Scene.basis(camera)

    for block <- Enum.uniq_by(scene.blocks, & &1.kind),
        face <- faces(%{block | ring: 0.0, level: 0, half: 1.0}),
        Scene.dot(face.normal, back) > @edge_on,
        into: %{} do
      {first, second} = grade(face.kind)
      k = block.exposure * lighting(face.normal, scene.light)

      {from, to} =
        face.corners
        |> Enum.map(fn corner ->
          {x, y, _near} = Scene.project(camera, corner)
          {x, y}
        end)
        |> across_box()

      {shade(block.kind, face),
       %{from: from, to: to, stops: [{0, over(k * first)}, {1, over(k * second)}]}}
    end
  end

  defp lighting(normal, light), do: @ambient + @diffuse * max(Scene.dot(normal, light), 0.0)

  defp shade(kind, face), do: "#{kind}#{face.key}"

  defp grade(:side), do: @side_grade
  defp grade(:top), do: @top_grade

  # A cube's faces that can show from above: each one's outward normal, its
  # kind and key, and its corners, round from its first edge's two ends to its
  # second's.
  defp faces(block) do
    center = Map.get_lazy(block, :center, fn -> Scene.center(block) end)
    h = block.half

    for {normal, up, across, kind, key} <- [
          {{1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}, :side, "x+"},
          {{-1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}, :side, "x-"},
          {{0.0, 0.0, 1.0}, {0.0, 1.0, 0.0}, {1.0, 0.0, 0.0}, :side, "z+"},
          {{0.0, 0.0, -1.0}, {0.0, 1.0, 0.0}, {1.0, 0.0, 0.0}, :side, "z-"},
          {{0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}, {1.0, 0.0, 0.0}, :top, "y+"}
        ] do
      middle = Scene.add(center, Scene.scale(normal, h))

      corner = fn u, a ->
        middle |> Scene.add(Scene.scale(up, u * h)) |> Scene.add(Scene.scale(across, a * h))
      end

      # A side runs from its top edge down; a top from its back edge forward.
      {first, second} = if kind == :top, do: {-1, 1}, else: {1, -1}

      %{
        normal: normal,
        kind: kind,
        key: key,
        corners: [corner.(first, 1), corner.(first, -1), corner.(second, -1), corner.(second, 1)]
      }
    end
  end

  # Where a face's first and second edges run across the box round it: from the
  # first edge's middle, square to the two edges, to the second's line.
  defp across_box(points) do
    {xs, ys} = Enum.unzip(points)
    {left, top} = {Enum.min(xs), Enum.min(ys)}
    {width, height} = {Enum.max(xs) - left, Enum.max(ys) - top}

    [{ax, ay}, {bx, by}, {cx, cy}, {dx, dy}] =
      Enum.map(points, fn {x, y} -> {(x - left) / width, (y - top) / height} end)

    {ex, ey} = {bx - ax + cx - dx, by - ay + cy - dy}
    length = :math.sqrt(ex * ex + ey * ey)
    {nx, ny} = {-ey / length, ex / length}
    {fx, fy} = {(ax + bx) / 2, (ay + by) / 2}
    reach = ((cx + dx) / 2 - fx) * nx + ((cy + dy) / 2 - fy) * ny

    {{Float.round(fx, 3), Float.round(fy, 3)},
     {Float.round(fx + nx * reach, 3), Float.round(fy + ny * reach, 3)}}
  end

  # Brightness `k` as black or white laid over a colour, `{colour, opacity}`:
  # the same as mixing the colour toward black or white in sRGB.
  defp over(k) when k <= 1, do: {"#000", Float.round(1 - k, 3)}
  defp over(k), do: {"#fff", Float.round(min(k, 2) - 1, 3)}

  defp at(camera, point) do
    {x, y, _near} = Scene.project(camera, point)
    {Float.round(x, 2), Float.round(y, 2)}
  end

  # The outline of a cube on the stage: the convex hull of its corners.
  defp hull(camera, block) do
    {cx, cy, cz} = block.center
    h = block.half

    for(sx <- [-h, h], sy <- [-h, h], sz <- [-h, h], do: at(camera, {cx + sx, cy + sy, cz + sz}))
    |> convex_hull()
  end

  # A closed shape through these stage points, each step taken from the last.
  defp polygon([{x, y} | _] = points) do
    steps =
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map_join(" ", fn [{x0, y0}, {x1, y1}] -> "#{num(x1 - x0)} #{num(y1 - y0)}" end)

    String.replace("M#{num(x)} #{num(y)}l#{steps}z", " -", "-")
  end

  @doc "A number as the page writes it: to two places, and a whole one without them."
  def num(value) do
    rounded = Float.round(value * 1.0, 2)
    whole = trunc(rounded)
    if rounded == whole, do: Integer.to_string(whole), else: Float.to_string(rounded)
  end

  # The convex hull of points on the stage (Andrew's monotone chain).
  defp convex_hull(points) do
    sorted = points |> Enum.uniq() |> Enum.sort()
    Enum.drop(chain(sorted), -1) ++ Enum.drop(chain(Enum.reverse(sorted)), -1)
  end

  defp chain(points) do
    points
    |> Enum.reduce([], fn point, hull -> [point | pop(hull, point)] end)
    |> Enum.reverse()
  end

  defp pop([b, a | rest] = hull, point) do
    if turn(a, b, point) <= 0, do: pop([a | rest], point), else: hull
  end

  defp pop(hull, _point), do: hull

  defp turn({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
end
