defmodule RegentsWeb.Account.AgentStartLive do
  @moduledoc """
  The public start page. Its top section holds how to pair an agent beside the ways
  to connect one, under a row of tabs (`?connect=`, and `?agent=` for the coding
  agent's instructions); then the setup steps as a scroll journey, Methods, Browse
  and More. Signed in, the top section says how many agents the person has paired
  and the last step reads Paired once there is one; both follow pairing and
  unpairing live (`RegentsWeb.Account.Pages`).
  """
  use RegentsWeb, :html

  alias RegentsWeb.Account.{AgentStart, StartJourney}
  alias RegentsWeb.Components.{AppHero, ValueCards}
  alias RegentsWeb.Read

  attr :connect, :string, default: nil, doc: "the chosen way to connect from `?connect=`"
  attr :agent, :string, default: nil, doc: "the chosen coding agent's id from `?agent=`"

  attr :paired, Read,
    required: true,
    doc: "how many agents the signed-in person has paired; idle when signed out"

  def page(assigns) do
    agent = AgentStart.agent(assigns.agent)
    way = AgentStart.way(assigns.connect)

    assigns =
      assign(assigns,
        agent: agent,
        agents: AgentStart.agents(),
        way: way.id,
        tabs:
          Enum.map(AgentStart.ways(), fn tab ->
            %{
              label: tab.label,
              current: tab.id == way.id,
              patch: ~p"/start?#{[connect: tab.id]}"
            }
          end),
        paired?: assigns.paired.state in [:ready, :stale] and assigns.paired.value > 0
      )

    ~H"""
    <article id="agent-start-page" class="agent-start">
      <AppHero.hero id="agent-start-hero" title_id="agent-start-title">
        <:title>Get started</:title>
        <:lede>
          Paired agents read your account and use product tools, but can’t spend from your wallet or change your account.
        </:lede>
        <:actions>
          <.link id="agent-start-pair" navigate={~p"/pair"} class="rg-button rg-button--primary">
            <span class="rg-button__label">Pair New Agent</span>
          </.link>
          <a href="#try-an-app" class="rg-button rg-button--secondary">
            <span class="rg-button__label">Try an app</span>
          </a>
        </:actions>
        <:note :if={@paired.state in [:ready, :stale]}>
          <.link
            id="agent-start-paired-count"
            navigate={~p"/account/agents"}
            phx-hook="MotionCount"
            data-variant={RegentsWeb.Motion.standard("count")}
          >
            <span data-count>{@paired.value}</span>
            {if @paired.value == 1, do: "paired agent", else: "paired agents"}
          </.link>
        </:note>
        <:side>
          <section id="connect-agent" class="agent-start__connect" aria-label="Connect">
            <Regent.Primitives.tabs id="agent-start-ways" label="Ways to connect" tabs={@tabs} />
            <div class="agent-start__panels">
              <div id="agent-start-chat" class="agent-start__panel" data-current={@way == "chat"}>
                <p>
                  Add the Regents connector in Claude or ChatGPT. It asks you to sign in before it shows your account tools.
                </p>
                <div class="agent-start__address">
                  <code id="agent-start-connector-url">https://regents.sh/mcp</code>
                  <Regent.Primitives.copy_button
                    id="agent-start-copy-connector"
                    target="agent-start-connector-url"
                    title="Copy the Regents connector address"
                  >Copy address</Regent.Primitives.copy_button>
                </div>
                <p>
                  To read public docs without signing in, use <code>https://regents.sh/mcp/docs</code>.
                </p>
                <a href={~p"/docs/mcp"}>See connector setup and permissions</a>
              </div>

              <div id="agent-start-coding" class="agent-start__panel" data-current={@way == "coding"}>
                <nav class="agent-start__agents" aria-label="Coding agents">
                  <.link
                    :for={agent <- @agents}
                    patch={~p"/start?#{[connect: "coding", agent: agent.id]}"}
                    aria-current={if agent.id == @agent.id, do: "page"}
                  >{agent.label}</.link>
                </nav>
                <Regent.Primitives.copy_button
                  id="agent-start-copy"
                  target="agent-start-text"
                  title={"Copy the steps for #{@agent.label}"}
                >Copy instructions</Regent.Primitives.copy_button>
                <Regent.Primitives.disclosure
                  id="agent-start-instructions"
                  summary="Instructions"
                  class="agent-start__instructions"
                  phx-mounted={JS.ignore_attributes(["open"])}
                >
                  <textarea
                    id="agent-start-text"
                    aria-label={"Setup instructions for #{@agent.label}"}
                    readonly
                    rows="12"
                  >{AgentStart.instruction(@agent)}</textarea>
                </Regent.Primitives.disclosure>
                <p>Your agent appears in your account menu once it’s paired.</p>
              </div>

              <div
                id="agent-start-browser"
                class="agent-start__panel"
                data-current={@way == "browser"}
              >
                <p>Open any Regents product in a browser that supports WebMCP to use its tools.</p>
                <a href={~p"/docs/webmcp"}>See supported browsers and setup</a>
              </div>
            </div>
          </section>
        </:side>
      </AppHero.hero>

      <StartJourney.story paired={@paired?} />

      <section class="agent-start__section" aria-labelledby="agent-start-methods-title">
        <Regent.Structure.section_bar class="rg-support-band">
          <h2 id="agent-start-methods-title" class="rg-section-bar__label">Methods</h2>
        </Regent.Structure.section_bar>
        <ValueCards.value_cards
          id="agent-start-value-cards"
          label="Agent pairing and browser tools"
          layout="compact"
          cards={AgentStart.methods()}
        />
      </section>

      <section id="try-an-app" class="agent-start__section" aria-labelledby="try-an-app-title">
        <Regent.Structure.section_bar class="rg-support-band">
          <h2 id="try-an-app-title" class="rg-section-bar__label">Browse</h2>
        </Regent.Structure.section_bar>
        <ul
          id="agent-start-explore"
          class="agent-start__browse"
          phx-hook="MotionCascade"
          data-variant={RegentsWeb.Motion.standard("grid")}
        >
          <li :for={{label, path, detail} <- AgentStart.public_starts()}>
            <.tile href={path} label={label} detail={detail} />
          </li>
          <li>
            <.tile
              href={~p"/docs/iphone"}
              label="Install the iPhone beta"
              detail="Invitation required."
            />
          </li>
        </ul>
      </section>

      <section class="agent-start__section" aria-labelledby="agent-start-more-title">
        <Regent.Structure.section_bar class="rg-support-band">
          <h2 id="agent-start-more-title" class="rg-section-bar__label">More</h2>
        </Regent.Structure.section_bar>
        <div class="agent-start__more">
          <Regent.Primitives.disclosure id="agent-start-public" summary="Public reads">
            <p>
              Give your agent the <a href={~p"/llms.txt"}>site summary</a>
              to look up what Regents does.
            </p>
            <p>Use <code>https://regents.sh/mcp/docs</code> to read public docs.</p>
            <p>
              Use <code>https://regents.sh/patchbay/chatgpt/mcp</code>
              to look up Patchbay fixes and threads.
            </p>
          </Regent.Primitives.disclosure>
          <Regent.Primitives.disclosure id="agent-start-paired-more" summary="Already paired">
            <p>
              <a href={~p"/keyfleet/activate"}>Activate Keyfleet Keys</a>
              or <a href={~p"/keyfleet/automations"}>browse automations</a>.
            </p>
            <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:overview} />
          </Regent.Primitives.disclosure>
        </div>
      </section>
    </article>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true
  attr :detail, :string, required: true

  defp tile(assigns) do
    ~H"""
    <a href={@href} class="agent-start__tile">
      <span class="agent-start__tile-label">{@label}</span>
      <Regent.Icons.icon name="arrow-right" class="agent-start__tile-arrow" />
      <span class="agent-start__tile-detail">{@detail}</span>
    </a>
    """
  end
end
