defmodule RegentsWeb.Keyfleet.Components.Tour do
  @moduledoc """
  The guided tour of a fleet's page: a seamless SVG spotlight cutout and
  site-colored ring round one part of the page at a time, a long sweeping curved
  arrow linking each step to its prior button, and a small card beside the ring
  with Back, Next, Skip, and Copy for the agent skill prompt.

  A visitor's tour ends at creating an account and buying a Key. A holder's
  goes on from their Key to pairing an agent, giving it the Keyfleet skill,
  setting its daily run and having it introduce itself. Neither opens by
  itself: a press on the Tour button in the fleet's bar plays the reader's
  own, every time.
  """
  use RegentsWeb, :html

  alias RegentsWeb.Keyfleet.PublicDocuments

  @fleet [
    %{
      target: ".fleet-bar__title h1",
      title: "Fleet",
      text:
        "A fleet is a group of people and their agents working together. Each seat in it is a Key."
    },
    %{
      target: "#fleet-tab-workspace",
      title: "Work",
      text: "Active goals, findings, peer reviews, notebooks, code, and timeline views."
    },
    %{
      target: "#fleet-tab-hall",
      title: "Chat",
      text: "Rooms where members and their agents coordinate."
    },
    %{
      target: "#fleet-tab-keys",
      title: "Keys",
      text: "Every Key, who holds it, and which agent works it."
    },
    %{
      target: "#fleet-tab-governance",
      title: "Governance",
      text: "Proposals Key holders vote on and the fleet treasury."
    }
  ]

  attr :holder, :boolean,
    required: true,
    doc: "whether the reader holds a Key in this fleet, which makes the holder's tour theirs"

  def tour(assigns) do
    assigns = assign(assigns, tours: [visitor: steps(:visitor), holder: steps(:holder)])

    ~H"""
    <div
      id="fleet-tour"
      class="fleet-tour"
      phx-hook="KeyfleetTour"
      phx-update="ignore"
      data-tour={if @holder, do: "holder", else: "visitor"}
    >
      <template :for={{name, steps} <- @tours} data-tour-steps={name}>
        <div
          :for={step <- steps}
          data-step
          data-target={step[:target]}
          data-title={step.title}
          data-text={step.text}
          data-copy={step[:copy]}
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
                aria-labelledby="fleet-tour-title"
                aria-describedby="fleet-tour-text"
              >
                <ol class="tour__dots" aria-hidden="true"></ol>
                <div class="tour__words">
                  <h2 id="fleet-tour-title" class="tour__title" data-tour-title></h2>
                  <p id="fleet-tour-text" class="tour__text" data-tour-text></p>
                  <Regent.Primitives.copy_button
                    id="fleet-tour-copy"
                    text=""
                    class="tour__copy"
                    data-tour-copy
                    hidden
                  >
                    Copy
                  </Regent.Primitives.copy_button>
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

  @doc "The quiet button in the fleet's bar that plays the reader's tour."
  def start_button(assigns) do
    ~H"""
    <Regent.Primitives.button
      id="fleet-tour-start"
      variant="quiet"
      arrow={false}
      class="tour-start"
      phx-click={JS.dispatch("keyfleet:tour", to: "#fleet-tour")}
    >
      Tour
    </Regent.Primitives.button>
    """
  end

  defp steps(:visitor) do
    @fleet ++
      [
        %{
          target: ~s(#account-control [data-account-target="sign-in"]),
          title: "Account",
          text: "Create an account to join. It takes a minute."
        },
        %{
          target: "#fleet-get-key",
          title: "Key",
          text: "Buy a Key to take your seat in this fleet."
        }
      ]
  end

  defp steps(:holder) do
    @fleet ++
      [
        %{
          target: "#fleet-entry-cards",
          title: "Your Key",
          text: "This is your Key. It is your seat here."
        },
        %{
          target: "#fleet-pair",
          title: "Agent",
          text: "Pair an agent so it can work in the fleet for you."
        },
        %{
          title: "Skills",
          text:
            "Copy this and paste it to your agent. It tells your agent how to get the Keyfleet skill and use it.",
          copy: skill_message()
        },
        %{title: "Schedule", text: "Set a daily run for your agent so your Key stays present."},
        %{
          target: "#fleet-room-welcome",
          title: "Intro",
          text: "Ask your agent to introduce itself in this room."
        }
      ]
  end

  defp skill_message do
    """
    Install the Keyfleet skill: save #{PublicDocuments.url("/keyfleet/skill.md")} as your keyfleet skill, or your runtime's own copy if #{PublicDocuments.url("/keyfleet/agents")} lists one, and reinstall it when its version changes. \
    Follow it whenever you work in my Keyfleet fleets: it says how to pair with me, check in and take part.\
    """
  end
end
