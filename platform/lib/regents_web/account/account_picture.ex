defmodule RegentsWeb.Account.AccountPicture do
  @moduledoc """
  The account's picture, in the top section of the Account page and of its
  Agents and Wallets pages: the account as a cube in the middle, each agent it
  has paired as a cube on a ring round it, each wallet its sign-in verified as a
  small cube on a ring nearer in, and its Points lighting the middle
  (`AccountPicture.Scene`). It draws only the facts the page gives it: a fact
  left nil, because the page has not read it, could not read it or does not
  show it, leaves its part out, so with no facts the middle cube stands alone.

  The server draws the whole picture as SVG (`AccountPicture.Still`), and the
  `AccountPicture` hook draws it again on the GPU
  (`assets/js/account_picture/renderer.ts`) once a frame of that has really
  landed. When the page reads a fact again (an agent pairs, checks in or leaves,
  or Points change) the still picture is drawn afresh and the GPU picture moves
  to it: a new agent's cube rises from the ground, a gone one sinks, the rest
  glide round their ring and the light eases to its new strength. Styles are in
  `assets/css/components/account_picture.css`.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Account.AccountPicture.{Scene, Still}
  alias RegentsWeb.Chain.TokenDisplay

  attr :id, :string, required: true
  attr :class, :any, default: nil

  attr :agents, :integer,
    default: nil,
    doc: "how many agents the account has paired; nil when not known"

  attr :wallets, :integer,
    default: nil,
    doc: "how many wallets its sign-in verified; nil when not known"

  attr :points, :string,
    default: nil,
    doc: "its Points balance as the page writes it; nil when not known"

  def picture(assigns) do
    facts = Map.take(assigns, [:agents, :wallets, :points])
    scene = Scene.new(facts)
    shapes = Still.shapes(scene)

    assigns =
      assign(assigns,
        sentence: sentence(facts),
        shapes: shapes,
        aspect: Still.num(scene.camera.aspect),
        data: Jason.encode!(Scene.to_json(scene))
      )

    ~H"""
    <div
      id={@id}
      class={["account-picture", @class]}
      role="img"
      aria-label={@sentence}
      phx-hook="AccountPicture"
      phx-mounted={JS.ignore_attributes(["data-account-picture-ready"])}
      data-scene={@data}
      style={"--account-picture-aspect:#{@aspect}"}
    >
      <svg
        class="account-picture__still"
        viewBox={"0 0 #{elem(@shapes.size, 0)} #{elem(@shapes.size, 1)}"}
        aria-hidden="true"
      >
        <defs>
          <radialGradient :if={@shapes.pool} id={"#{@id}-pool"}>
            <stop
              :for={{offset, opacity} <- @shapes.pool.stops}
              class="account-picture__glow"
              offset={offset}
              stop-opacity={opacity}
            />
          </radialGradient>
          <linearGradient
            :for={{name, shade} <- @shapes.shades}
            id={"#{@id}-#{name}"}
            x1={elem(shade.from, 0)}
            y1={elem(shade.from, 1)}
            x2={elem(shade.to, 0)}
            y2={elem(shade.to, 1)}
          >
            <stop
              :for={{offset, {colour, opacity}} <- shade.stops}
              offset={offset}
              stop-color={colour}
              stop-opacity={opacity}
            />
          </linearGradient>
        </defs>
        <ellipse
          :if={@shapes.pool}
          cx={elem(@shapes.pool.center, 0)}
          cy={elem(@shapes.pool.center, 1)}
          rx={elem(@shapes.pool.radii, 0)}
          ry={elem(@shapes.pool.radii, 1)}
          fill={"url(##{@id}-pool)"}
        />
        <ellipse
          :for={ring <- @shapes.rings}
          class="account-picture__ring"
          cx={elem(ring.center, 0)}
          cy={elem(ring.center, 1)}
          rx={elem(ring.radii, 0)}
          ry={elem(ring.radii, 1)}
          vector-effect="non-scaling-stroke"
        />
        <g :for={solid <- @shapes.solids} class={"account-picture__#{solid.kind}"}>
          <path d={solid.outline} />
          <path :for={face <- solid.faces} d={face.d} fill={"url(##{@id}-#{face.shade})"} />
        </g>
      </svg>
      <div id={"#{@id}-stage"} class="account-picture__stage" phx-update="ignore">
        <canvas class="account-picture__canvas" data-account-picture-canvas aria-hidden="true"></canvas>
      </div>
    </div>
    """
  end

  # The picture in words, with the true counts, never the picture's twelve.
  defp sentence(facts) do
    parts =
      Enum.reject(
        [
          counted(facts.agents, "agent"),
          counted(facts.wallets, "wallet"),
          points(facts.points)
        ],
        &is_nil/1
      )

    case parts do
      [] ->
        "Your account"

      [only] ->
        "Your account, with #{only}"

      parts ->
        "Your account, with #{Enum.join(Enum.drop(parts, -1), ", ")} and #{List.last(parts)}"
    end
  end

  defp counted(nil, _noun), do: nil
  defp counted(1, noun), do: "1 #{noun}"
  defp counted(count, noun), do: "#{TokenDisplay.count(count)} #{noun}s"

  defp points(nil), do: nil
  defp points("1"), do: "1 Point"
  defp points(balance), do: "#{balance} Points"
end
