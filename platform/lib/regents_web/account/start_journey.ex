defmodule RegentsWeb.Account.StartJourney do
  @moduledoc """
  The five setup steps on `/start` as a scroll journey (`#agent-start-steps`): the
  person's agent reaches Regents, checks its own key, pairs with a one-time code,
  reads once and checks in. The words are `RegentsWeb.Account.AgentStart.steps/0`,
  the same the page's Markdown lists.

  The picture is built from the shared journey pieces: the agent and Regents as
  cubes on two cards, the wire between them, the person with the code, and the two
  check-in beats. `assets/js/start/journey.ts` plays it as the reader scrolls,
  `assets/js/start/journey/shader.ts` lights it, and
  `assets/css/pages/start_journey.css` places it and draws each step's still.

  `paired` marks the last step as reached: the person has a paired agent.
  """

  use Phoenix.Component

  alias RegentsWeb.Account.AgentStart
  alias RegentsWeb.Components.Journey

  @wires [
    wide: %{
      view: "0 0 768 576",
      link: "M256 172 L512 172",
      back: "M512 236 L256 236",
      issue: "M560 328 C560 420, 528 474, 452 474",
      hand: "M316 474 C240 474, 208 420, 208 328"
    },
    narrow: %{
      view: "0 0 360 360",
      link: "M152 96 L208 96",
      back: "M208 150 L152 150",
      issue: "M276 224 C276 296, 262 330, 226 330",
      hand: "M134 330 C98 330, 84 296, 84 224"
    }
  ]

  @reads ~w(Account Points Staking)

  attr :paired, :boolean, required: true, doc: "The person has at least one paired agent."

  def story(assigns) do
    assigns = assign(assigns, steps: Enum.with_index(AgentStart.steps(), 1))

    ~H"""
    <Journey.story id="agent-start-steps" hook="StartJourney" title="Steps" class="stj">
      <:chapter
        :for={{step, n} <- @steps}
        index={String.pad_leading(Integer.to_string(n), 2, "0")}
        title={step.title}
      >
        <Regent.Primitives.status
          :if={n == length(@steps) and @paired}
          id="agent-start-paired"
          tone="success"
          class="stj-paired"
        >
          Paired
        </Regent.Primitives.status>
        <.words text={step.body} />
      </:chapter>
      <:stage><.picture /></:stage>
    </Journey.story>
    """
  end

  # A step's words, with what sits between backticks set as code.
  attr :text, :string, required: true

  defp words(assigns) do
    assigns = assign(assigns, parts: assigns.text |> String.split("`") |> Enum.with_index())

    ~H"""
    <p phx-no-format><%= for {part, i} <- @parts do %><%= if rem(i, 2) == 1 do %><code>{part}</code><% else %>{part}<% end %><% end %></p>
    """
  end

  defp picture(assigns) do
    assigns = assign(assigns, wires: @wires, reads: @reads)

    ~H"""
    <div class="stj-pic">
      <Journey.gpu_stage id="agent-start-steps-gpu" scene="start" class="stj-gpu" />

      <svg
        :for={{layout, w} <- @wires}
        class={"stj-wires stj-wires--#{layout}"}
        viewBox={w.view}
        aria-hidden="true"
      >
        <g class="stj-w-link" data-tone="regents">
          <Journey.wire name="link" d={w.link} comet />
        </g>
        <g class="stj-w-back" data-tone="agent">
          <Journey.wire name="back" d={w.back} comet />
        </g>
        <g class="stj-w-pair" data-tone="person">
          <Journey.wire name="issue" d={w.issue} comet />
          <Journey.wire name="hand" d={w.hand} comet />
        </g>
      </svg>

      <header class="stj-head">
        <span class="stj-label">Setup</span>
        <span class="stj-pips">
          <span :for={n <- 1..5} class={"stj-pip stj-pip--#{n}"}>
            <span class="stj-pip__on"></span>
          </span>
        </span>
      </header>

      <div class="stj-node stj-agent" data-tone="agent">
        <Journey.lit />
        <Journey.cube class="stj-node__cube" />
        <span class="stj-node__name">Your agent</span>
        <span class="stj-key"><span class="stj-key__dot"></span>Own key</span>
        <ul class="stj-reads">
          <li :for={read <- @reads} class="stj-read">
            <span>{read}</span><span class="stj-read__tick"></span>
          </li>
        </ul>
      </div>

      <div class="stj-node stj-regents" data-tone="regents">
        <Journey.lit />
        <Journey.cube class="stj-node__cube" />
        <span class="stj-node__name">Regents</span>
        <span class="stj-chip">regents.sh/mcp</span>
        <span class="stj-beats">
          <span class="stj-label">Check-ins</span>
          <span class="stj-beat stj-beat--1"></span>
          <span class="stj-beat stj-beat--2"></span>
        </span>
      </div>

      <div class="stj-code" data-tone="person">
        <Journey.lit />
        <svg class="stj-code__ring" viewBox="0 0 36 36" aria-hidden="true">
          <circle class="stj-code__track" cx="18" cy="18" r="15" />
          <circle class="stj-code__time" cx="18" cy="18" r="15" pathLength="100" />
        </svg>
        <span class="stj-code__words">
          <span class="stj-label">Code</span>
          <strong class="stj-code__value">7QK-4M2</strong>
        </span>
      </div>

      <div class="stj-you" data-tone="person">
        <Journey.lit />
        <span class="stj-you__dot"></span>
        <span class="stj-you__name">You</span>
      </div>
    </div>
    """
  end
end
