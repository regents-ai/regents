defmodule RegentsWeb.Components.Journey do
  @moduledoc """
  The scroll journey a product page tells after its hero: numbered chapters of words
  beside one sticky stage that holds the product's picture.

  The product's hook, made with `journeyHook` in `assets/js/journey/story.ts`, plays
  the picture as the reader scrolls and names the chapter in view on the section.
  `assets/css/marketing/journey.css` lays it out and draws the shared light. The
  product sets the journey's colours and its picture's size on its own class.

  A picture is built from the shared light below: `cube/1`, `wire/1`, `lit/1` and
  `stream/1`. The story moves them with `assets/js/journey/motion.ts`.
  """

  use Phoenix.Component

  alias Phoenix.LiveView.JS

  attr :id, :string,
    required: true,
    doc: "The section's id; the stage and headings take ids from it."

  attr :hook, :string, required: true, doc: "The product's hook, made with `journeyHook`."
  attr :title, :string, required: true, doc: "The section's heading, one or two words."
  attr :lede, :string, default: nil, doc: "The sentence under the heading."
  attr :compact_head, :boolean, default: false, doc: "Render a tight mono kicker header."

  attr :class, :string,
    default: nil,
    doc: "The product's own class, which sets the journey's colours and picture size."

  slot :chapter,
    required: true,
    doc: "One chapter of words, in order. Its inner block is the body: words and any links." do
    attr :index, :string, required: true, doc: ~s(The chapter's number as shown, such as "01".)
    attr :title, :string, required: true, doc: "The chapter's title, one or two words."
  end

  slot :stage,
    required: true,
    doc: """
    The product's picture, drawn at the picture size its class sets and scaled to fit. It
    only shows what the words say, so it is hidden from screen readers and keys.
    """

  @doc "The journey's section: heading, chapters and the sticky stage."
  def story(assigns) do
    ~H"""
    <section
      id={@id}
      class={["section journey", @class]}
      data-chapter="1"
      phx-hook={@hook}
      phx-mounted={JS.ignore_attributes(["data-chapter", "data-scrub"])}
      aria-labelledby={"#{@id}-title"}
    >
      <div class={["shead", @compact_head && "shead--compact"]}>
        <h2 class="shead__title" id={"#{@id}-title"}>{@title}</h2>
        <p :if={@lede} class="shead__lede">{@lede}</p>
      </div>
      <div class="journey__track">
        <ol class="journey__chapters">
          <li
            :for={{chapter, n} <- Enum.with_index(@chapter, 1)}
            id={"#{@id}-#{n}"}
            class="journey__chapter"
            data-chapter={n}
          >
            <div class="journey__copy">
              <span class="step__index" aria-hidden="true">{chapter.index}</span>
              <h3 class="journey__title">{chapter.title}</h3>
              <div class="journey__body">{render_slot(chapter)}</div>
            </div>
          </li>
        </ol>
        <div
          id={"#{@id}-stage"}
          class="journey__stage"
          phx-update="ignore"
          aria-hidden="true"
          inert
        >
          <div class="journey__window">
            <div class="journey__picture">{render_slot(@stage)}</div>
          </div>
        </div>
      </div>
    </section>
    """
  end

  attr :class, :string, default: nil, doc: "The product's class for placing the cube."
  attr :size, :string, default: nil, doc: "The cube's edge, a CSS length; 1.75rem when nil."
  attr :rest, :global

  @doc "A small cube: six faces at a fixed tilt inside a flat box, which is the part that moves."
  def cube(assigns) do
    ~H"""
    <span
      class={["journey-cube", @class]}
      style={@size && "--journey-cube-size: #{@size}"}
      {@rest}
    >
      <span class="journey-cube__box">
        <span
          :for={face <- ~w(front back left right top bottom)}
          class={"journey-cube__face journey-cube__face--#{face}"}
        ></span>
      </span>
    </span>
    """
  end

  attr :name, :string,
    required: true,
    doc: "The wire's name, marked on its path as `data-wire` and on its light as `data-comet`."

  attr :d, :string, required: true, doc: "The path the wire runs."
  attr :lit, :boolean, default: false, doc: "The wire carries the light for good."

  attr :comet, :boolean,
    default: false,
    doc: "The light can run along the wire: its trace and the comet's wake, tail and head."

  @doc """
  A wire, as children of the product's own `<svg>`. Every path has `pathLength="100"`,
  so a dash of 100 is the whole wire. Its light is unseen until the story sends it with
  `sendComet(timeline, cometOf(stage, name), at, duration)`.
  """
  def wire(assigns) do
    ~H"""
    <path
      class={["journey-wire", @lit && "journey-wire--lit"]}
      data-wire={@name}
      d={@d}
      pathLength="100"
    />
    <g :if={@comet}>
      <path class="journey-trace" data-comet={@name} d={@d} pathLength="100" />
      <path
        :for={part <- ~w(wake tail head)}
        class={"journey-comet journey-comet--#{part}"}
        data-comet={@name}
        d={@d}
        pathLength="100"
      />
    </g>
    """
  end

  @doc """
  The light on a thing in the picture, placed inside it: a rim on its border and a
  halo just outside. The thing is positioned and rounded, with `--journey-rim-r` set to
  its corner radius when that is not the medium radius. Unseen until the story lights
  it, or lit at rest when the thing is marked `data-lit`.
  """
  def lit(assigns) do
    ~H"""
    <span class="journey-lit"></span>
    """
  end

  attr :class, :string,
    default: nil,
    doc: "The product's class for placing and sizing the stream."

  attr :rest, :global

  @doc """
  A stream: a still grid of tiny lights over a strip of pulses. The strip,
  `.journey-flow`, is what `stream(strip, pulses, phase)` in motion.ts moves.
  """
  def stream(assigns) do
    ~H"""
    <div class={["journey-stream", @class]} {@rest}>
      <div class="journey-flow"></div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :scene, :string, required: true
  attr :class, :string, default: nil

  @doc """
  A vgpu 0.6.0 WebGPU backdrop canvas paired with its server-drawn still face,
  seated behind a journey picture's architectural SVG and HTML layers. The outer
  `.journey__stage` already carries `phx-update="ignore"`, and CSS keeps the still
  visible until the GPU settles its first frame (`data-journey-gpu-ready="true"`).
  """
  def gpu_stage(assigns) do
    ~H"""
    <div
      id={@id}
      class={["journey-gpu", @class]}
      data-journey-gpu={@scene}
      aria-hidden="true"
    >
      <div class="journey-gpu__still"></div>
      <canvas class="journey-gpu__canvas" data-journey-gpu-canvas></canvas>
    </div>
    """
  end
end
