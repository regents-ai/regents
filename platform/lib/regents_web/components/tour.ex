defmodule RegentsWeb.Components.Tour do
  @moduledoc """
  A guided tour of a page: a seamless SVG spotlight cutout and site-colored ring
  round one part of the page at a time, a long sweeping curved arrow connecting
  each step to the prior button or step of the tour, and a compact card beside
  the ring with Skip, Back, Next and step dots.

  By default the tour opens on demand from `start_button/1`. Passing `auto={true}`
  also plays it once per browser on first visit (never over an open dialog). It
  only points: the scrim, ring and arrow take no presses, so every button on the
  page stays reachable while it shows. Escape and Skip end it.
  """
  use RegentsWeb, :html

  # The browser remembers each auto-playing tour that was seen under this prefix and name.
  @seen_prefix "regent:tour:"

  attr :id, :string, required: true
  attr :name, :string, required: true, doc: "names the tour in the browser's memory"

  attr :auto, :boolean,
    default: false,
    doc: "when true, plays once automatically per browser on first visit"

  attr :steps, :list,
    required: true,
    doc: "maps of `title`, `text` and, for a step that points at a part, `target`"

  def tour(assigns) do
    assigns = assign(assigns, key: @seen_prefix <> assigns.name)

    ~H"""
    <div
      id={@id}
      phx-hook="Tour"
      phx-update="ignore"
      data-tour-key={@key}
      data-tour-auto={to_string(@auto)}
      hidden
    >
      <template data-tour-steps>
        <div
          :for={step <- @steps}
          data-step
          data-target={step[:target]}
          data-title={step.title}
          data-text={step.text}
        >
        </div>
      </template>
      <template data-tour-layer>
        <div class="tour">
          <p class="visually-hidden" role="status" data-tour-say></p>
          <div class="tour__stage" data-tour-stage hidden>
            <svg class="tour__overlay" data-tour-svg aria-hidden="true">
              <path class="tour__shade-path" data-tour-shade />
              <rect class="tour__prior-ghost" data-tour-prior />
              <rect class="tour__ring-halo" data-tour-halo />
              <rect class="tour__ring-stroke" data-tour-ring />
              <g class="tour__arrow" data-tour-arrow hidden>
                <path class="tour__arrow-casing" data-tour-arrow-casing />
                <path class="tour__arrow-line" data-tour-arrow-line />
                <path class="tour__arrow-head-casing" data-tour-arrow-head-casing />
                <path class="tour__arrow-head" data-tour-arrow-head />
                <circle class="tour__arrow-origin" data-tour-arrow-origin r="4" />
              </g>
            </svg>
            <canvas class="tour__light" data-tour-canvas aria-hidden="true"></canvas>
            <div class="tour__spot">
              <section
                class="tour__card"
                role="dialog"
                aria-labelledby={"#{@id}-title"}
                aria-describedby={"#{@id}-text"}
              >
                <ol class="tour__dots" aria-hidden="true"></ol>
                <div class="tour__words">
                  <h2 id={"#{@id}-title"} class="tour__title" data-tour-title></h2>
                  <p id={"#{@id}-text"} class="tour__text" data-tour-text></p>
                </div>
                <div class="tour__actions">
                  <Regent.Primitives.button variant="quiet" arrow={false} data-tour-skip>
                    Skip
                  </Regent.Primitives.button>
                  <Regent.Primitives.button variant="secondary" arrow={false} data-tour-back>
                    Back
                  </Regent.Primitives.button>
                  <Regent.Primitives.button arrow={false} data-tour-next>
                    Next
                  </Regent.Primitives.button>
                </div>
              </section>
            </div>
          </div>
        </div>
      </template>
    </div>
    """
  end

  attr :for, :string, required: true, doc: "the id of the tour the button plays"
  attr :class, :string, default: nil, doc: "optional extra classes for layout alignment"

  @doc "The quiet in-app Tour button that starts or replays a guided tour."
  def start_button(assigns) do
    ~H"""
    <Regent.Primitives.button
      id={"#{@for}-start"}
      variant="quiet"
      arrow={false}
      class={["tour-start", @class]}
      phx-click={JS.dispatch("tour:play", to: "#" <> @for)}
    >
      Tour
    </Regent.Primitives.button>
    """
  end
end
