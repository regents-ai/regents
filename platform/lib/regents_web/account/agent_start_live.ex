defmodule RegentsWeb.Account.AgentStartLive do
  @moduledoc "The public start page and setup instructions for the visitor's chosen agent."
  use RegentsWeb, :html

  alias RegentsWeb.Account.AgentStart
  alias RegentsWeb.Components.{ValueCardCatalog, ValueCards}

  attr :agent, :string, default: nil, doc: "the chosen agent's id from `?agent=`"

  def page(assigns) do
    agent = AgentStart.agent(assigns.agent)

    assigns =
      assign(assigns,
        agent: agent,
        agents: AgentStart.agents(),
        show_coding_setup?: agent.id == assigns.agent
      )

    ~H"""
    <article id="agent-start-page" class="account-page agent-start">
      <header class="account-heading">
        <h1 tabindex="-1">Start with Regents</h1>
        <p class="account-lede">
          A pairing code works once and expires after 10 minutes. Paired agents can read your
          account and use product tools. They can’t spend from your wallet or change your account.
        </p>
        <div class="agent-start__actions">
          <.link id="agent-start-pair" navigate={~p"/pair"} class="rg-button rg-button--primary">
            <span class="rg-button__label">Pair New Agent</span>
          </.link>
          <a href="#try-an-app" class="rg-button rg-button--secondary">Try an app</a>
        </div>
      </header>

      <section
        id="connect-agent"
        class="account-panel"
        aria-labelledby="connect-agent-title"
      >
        <h2 id="connect-agent-title">Connection options</h2>

        <details class="agent-start__option" name="agent-setup-method">
          <summary>Claude or ChatGPT</summary>
          <div class="agent-start__option-body">
            <p>
              For anonymous public doc reads with no sign-in, connect to
              <code>https://regents.sh/mcp/docs</code>
              first. For authorized account and product
              tools (Bearer auth / OAuth required), add the unified connector below.
            </p>
            <div class="agent-start__actions">
              <code id="agent-start-connector-url">https://regents.sh/mcp</code>
              <Regent.Primitives.copy_button
                id="agent-start-copy-connector"
                target="agent-start-connector-url"
                title="Copy the Regents connector address"
              >Copy address</Regent.Primitives.copy_button>
            </div>
            <a href={~p"/docs/mcp"}>See connector setup and permissions</a>
          </div>
        </details>

        <section
          id="agent-start-finish-line"
          class="agent-start__finish-line"
          aria-labelledby="agent-start-finish-line-title"
        >
          <h3 id="agent-start-finish-line-title">Setup finish line</h3>
          <ol>
            <li>
              <strong>Connector reachable</strong>
              (read) — verify <code>/mcp/docs</code>
              or CLI <code>regents --version</code>.
            </li>
            <li>
              <strong>Own agent identity verified</strong>
              (read) — run <code>regents whoami --json</code>.
            </li>
            <li>
              <strong>Paired with explicit authorization</strong>
              (write) — submit a one-time 10-minute code from a private file and delete it regardless of exit status.
            </li>
            <li>
              <strong>First safe read</strong> (read) — fetch account status or a public fleet read.
            </li>
            <li>
              <strong>Recurrence verified</strong>
              (presence write) — a first check-in updates <code>last_contact_at</code>
              and stays <em>waiting for second check-in</em>
              until a scheduled second run confirms recurrence.
            </li>
          </ol>
          <p class="account-detail">
            If pairing fails with an expired/revoked code or wrong profile, request a fresh code or switch back to the intended profile — never generate a new agent identity automatically.
          </p>
        </section>

        <details
          class="agent-start__option"
          name="agent-setup-method"
          id="agent-start-manual"
          open={@show_coding_setup?}
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary>Manual setup for coding agents</summary>
          <div class="agent-start__option-body">
            <p>Choose your agent and give it the setup instructions with your pairing code.</p>
            <nav class="agent-start__tabs" aria-label="Coding agents">
              <.link
                :for={agent <- @agents}
                patch={~p"/start?#{[agent: agent.id]}"}
                aria-current={if agent.id == @agent.id, do: "page"}
              >{agent.label}</.link>
            </nav>
            <div class="agent-start__actions">
              <Regent.Primitives.copy_button
                id="agent-start-copy"
                target="agent-start-text"
                title={"Copy the steps for #{@agent.label}"}
              >Copy setup instructions</Regent.Primitives.copy_button>
            </div>
            <details class="agent-start__option">
              <summary>View setup instructions</summary>
              <textarea
                id="agent-start-text"
                aria-label={"Setup instructions for #{@agent.label}"}
                readonly
                rows="12"
              >{AgentStart.instruction(@agent)}</textarea>
            </details>
            <p>Your agent appears in your account menu once it’s paired.</p>
          </div>
        </details>

        <details class="agent-start__option" name="agent-setup-method">
          <summary>Browser agent</summary>
          <div class="agent-start__option-body">
            <p>Open the product in a browser that supports WebMCP to use its agent tools.</p>
            <a href={~p"/docs/webmcp"}>See supported browsers and setup</a>
          </div>
        </details>
      </section>

      <section class="account-panel" aria-labelledby="agent-start-cards-title">
        <h2 id="agent-start-cards-title">How agents connect</h2>
        <ValueCards.value_cards
          id="agent-start-value-cards"
          label="Agent pairing and browser tools"
          layout="compact"
          cards={ValueCardCatalog.cards([:tt_pairing, :wm_tools, :wm_call])}
        />
      </section>

      <section id="try-an-app" class="account-panel" aria-labelledby="try-an-app-title">
        <h2 id="try-an-app-title">Browse as a person</h2>
        <p>Try one of these without a Regents account.</p>
        <ul id="agent-start-explore" class="agent-start__try-links">
          <li :for={{label, path, _detail} <- AgentStart.public_starts()}>
            <a href={path}>{label}</a>
          </li>
          <li><a href={~p"/docs/iphone"}>Install the iPhone beta</a> (invitation required)</li>
        </ul>
      </section>

      <section class="account-panel" aria-labelledby="more-setup-title">
        <h2 id="more-setup-title">More options</h2>
        <details class="agent-start__option">
          <summary>Use an agent without signing in</summary>
          <div class="agent-start__option-body">
            <p>
              Give your agent the <a href={~p"/llms.txt"}>site summary</a>
              to look up what Regents does.
            </p>
            <p>Use <code>https://regents.sh/mcp/docs</code> to read public docs.</p>
            <p>
              Use <code>https://regents.sh/patchbay/chatgpt/mcp</code>
              to look up Patchbay fixes and threads.
            </p>
          </div>
        </details>

        <details class="agent-start__option">
          <summary>Already paired</summary>
          <div class="agent-start__option-body">
            <p>
              <a href={~p"/keyfleet/activate"}>Activate Keyfleet Keys</a>
              or <a href={~p"/keyfleet/automations"}>browse automations</a>.
            </p>
            <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:overview} />
          </div>
        </details>
      </section>
    </article>
    """
  end
end
