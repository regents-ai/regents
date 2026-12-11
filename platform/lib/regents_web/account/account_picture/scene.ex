defmodule RegentsWeb.Account.AccountPicture.Scene do
  @moduledoc """
  The Account picture's scene, from what the page knows about the account.

  The account is one cube in the middle. Each agent it has paired is a smaller
  cube on a ring round it, and each wallet its sign-in verified a small cube on
  a ring nearer in. Its Points balance lights the middle cube and the ground
  under it: more Points, more light, easing toward a most it never passes. A
  ring and its cubes are drawn only once their count is known, so nothing on
  the picture is a guess; a known count of none is an empty ring.

  A ring holds twelve places at most. Past that the last place is a pile, so the
  picture still says "more"; the page's sentence gives the true count.

  The camera looks down on the scene from one side without perspective, so the
  still picture (`AccountPicture.Still`) and the GPU picture
  (`assets/js/account_picture/scene.ts`) place every point by the same few
  sums and agree to the pixel.
  """

  # The camera: turned so a cube shows its left, front and top faces, all lit;
  # how far up it looks down; the stage's width over its height; half the
  # stage's height in scene units; and the point at the middle of the stage.
  @azimuth -35.0
  @elevation 24.0
  @aspect 2.0
  @half_height 1.5
  @target {0.0, 0.24, 0.0}
  @light {-0.55, 0.72, 0.42}

  @core_half 0.5
  # Each ring: its radius, half the size of a cube on it, and where on the stage
  # its first place sits, in degrees round from the stage's right, upward
  # (the rest follow it clockwise).
  @rings %{
    agent: %{radius: 2.45, half: 0.22, first: -40.0},
    wallet: %{radius: 1.3, half: 0.11, first: -150.0}
  }
  @places 12
  @pile 3

  # Points light the middle cube by `points / (points + @half_light)`, so 250
  # Points light it halfway; at full light it is this much brighter and the
  # ground under it takes this much of its colour, out to the pool's edge.
  @half_light 250
  @brightest 0.25
  @pool_radius 2.2
  @pool_most 0.6

  @type facts :: %{
          agents: non_neg_integer() | nil,
          wallets: non_neg_integer() | nil,
          points: String.t() | nil
        }

  @doc """
  The scene for these facts: the `:camera`, the `:light`, each ring's radius
  (`:rings`, `nil` while its count is unknown), how lit the middle is
  (`:glow`, 0 to 1) and the `:pool` under it (`{radius, strength}`), and every
  cube (`:blocks`). A cube is its `:key` (its place, kept from one count to
  the next), its `:kind`, the `:ring` it stands on, its `:angle` round that
  ring in radians, its `:level` in a pile, its `:half` size and its
  `:exposure`.
  """
  def new(facts) do
    glow = glow(facts.points)

    %{
      camera: %{
        azimuth: @azimuth,
        elevation: @elevation,
        aspect: @aspect,
        half_height: @half_height,
        target: @target
      },
      light: normalize(@light),
      rings: %{
        agent: facts.agents && @rings.agent.radius,
        wallet: facts.wallets && @rings.wallet.radius
      },
      glow: glow,
      pool: {@pool_radius, @pool_most * glow},
      blocks: [core(glow) | ring(:agent, facts.agents) ++ ring(:wallet, facts.wallets)]
    }
  end

  defp core(glow) do
    %{
      key: "core",
      kind: :core,
      ring: 0.0,
      angle: 0.0,
      level: 0,
      half: @core_half,
      exposure: 1 + @brightest * glow
    }
  end

  defp ring(_kind, nil), do: []
  defp ring(_kind, 0), do: []

  defp ring(kind, count) do
    %{radius: radius, half: half, first: first} = Map.fetch!(@rings, kind)
    shown = min(count, @places)
    step = 360 / shown

    for place <- 0..(shown - 1),
        level <- 0..(height(place, count) - 1) do
      %{
        key: "#{kind}-#{place}-#{level}",
        kind: kind,
        ring: radius,
        angle: world_angle(first - place * step),
        level: level,
        half: half,
        exposure: 1.0
      }
    end
  end

  # The last place holds a pile once the count passes the places.
  defp height(place, count) when count > @places and place == @places - 1, do: @pile
  defp height(_place, _count), do: 1

  # A point `u` degrees round the ring as the stage shows it lies at this angle
  # round the scene's own y axis, measured from x toward z.
  defp world_angle(u), do: Float.round(-(u + @azimuth) * :math.pi() / 180, 5)

  # Points light the middle by a share that only grows and never reaches one.
  # The balance is the overview's own figure ("1,250.5"), read back as a number.
  defp glow(nil), do: 0.0

  defp glow(balance) do
    {points, ""} = balance |> String.replace(",", "") |> Float.parse()
    points = max(points, 0.0)
    Float.round(points / (points + @half_light), 4)
  end

  @doc "A cube's middle in the scene."
  def center(block) do
    {block.ring * :math.cos(block.angle), block.half * (2 * block.level + 1),
     block.ring * :math.sin(block.angle)}
  end

  @doc """
  The camera's directions in the scene: to the stage's `:right`, `:up` it, and
  `:back` toward the camera.
  """
  def basis(%{azimuth: azimuth, elevation: elevation}) do
    {sa, ca} = {sin_deg(azimuth), cos_deg(azimuth)}
    {se, ce} = {sin_deg(elevation), cos_deg(elevation)}

    %{
      right: {ca, 0.0, -sa},
      up: {-sa * se, ce, -ca * se},
      back: {sa * ce, se, ca * ce}
    }
  end

  @doc "The stage's size in its own units, 100 high."
  def stage(camera), do: {100 * camera.aspect, 100.0}

  @doc """
  Where a scene point lands on the stage, `{x, y, nearness}`: x and y in the
  stage's units, 100 high, and how near the camera it is.
  """
  def project(camera, point) do
    %{right: right, up: up, back: back} = basis(camera)
    d = sub(point, camera.target)
    {width, height} = stage(camera)
    k = height / 2 / camera.half_height
    {width / 2 + dot(d, right) * k, height / 2 - dot(d, up) * k, dot(d, back)}
  end

  @doc "A length on the ground in the stage's units, across and up the stage."
  def ground_radii(camera, radius) do
    k = 50 / camera.half_height
    {radius * k, radius * sin_deg(camera.elevation) * k}
  end

  @doc "What the GPU picture needs to draw the same scene, as plain lists."
  def to_json(scene) do
    {pool_radius, pool_strength} = scene.pool

    %{
      camera: %{
        azimuth: scene.camera.azimuth,
        elevation: scene.camera.elevation,
        aspect: scene.camera.aspect,
        halfHeight: scene.camera.half_height,
        target: Tuple.to_list(scene.camera.target)
      },
      light: scene.light |> Tuple.to_list() |> Enum.map(&Float.round(&1, 5)),
      rings: scene.rings,
      pool: [pool_radius, Float.round(pool_strength, 4)],
      blocks:
        Enum.map(scene.blocks, fn block ->
          block
          |> Map.take([:key, :kind, :ring, :angle, :level, :half])
          |> Map.put(:exposure, Float.round(block.exposure * 1.0, 4))
        end)
    }
  end

  defp sin_deg(degrees), do: :math.sin(degrees * :math.pi() / 180)
  defp cos_deg(degrees), do: :math.cos(degrees * :math.pi() / 180)

  def add({a, b, c}, {x, y, z}), do: {a + x, b + y, c + z}
  def sub({a, b, c}, {x, y, z}), do: {a - x, b - y, c - z}
  def scale({a, b, c}, s), do: {a * s, b * s, c * s}
  def dot({a, b, c}, {x, y, z}), do: a * x + b * y + c * z
  def normalize(v), do: scale(v, 1 / :math.sqrt(dot(v, v)))
end
