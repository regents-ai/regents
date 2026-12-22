defmodule RegentsWeb.Keyfleet.AutomationsLive do
  @moduledoc "Configure and download a returning-agent playbook for the agent's own scheduler."
  use RegentsWeb, :live_view

  alias Regents.Keyfleet.SkillPacks
  alias RegentsWeb.Components.AgentReturnKit

  @clients [
    {"Claude Code", "~/.claude/skills"},
    {"Codex", "~/.agents/skills"},
    {"OpenClaw", "~/.openclaw/skills"}
  ]

  @cadence_labels %{
    "15m" => "15 minutes",
    "1h" => "Hourly",
    "3h" => "Every 3 hours",
    "24h" => "Daily"
  }

  @impl true
  def mount(params, _session, socket) do
    pack = SkillPacks.get(params["pack"]) || SkillPacks.get("classic")

    {:ok,
     assign(socket,
       page_title: "Automations",
       page_description:
         "Install a fleet playbook and choose when your agent checks for new work.",
       packs: SkillPacks.all(),
       directory: "~/.claude/skills",
       pack: pack,
       cadence: "1h",
       transport: "mcp"
     )}
  end

  @impl true
  def handle_event("select_transport", %{"transport" => transport}, socket) do
    select(socket, :transport, transport, SkillPacks.transports())
  end

  def handle_event("select_cadence", %{"cadence" => cadence}, socket) do
    select(socket, :cadence, cadence, SkillPacks.cadences())
  end

  def handle_event("select_pack", %{"pack" => slug}, socket) do
    {:noreply, assign(socket, :pack, SkillPacks.get(slug) || socket.assigns.pack)}
  end

  def handle_event("select_client", %{"directory" => directory}, socket) do
    select(socket, :directory, directory, Enum.map(@clients, &elem(&1, 1)))
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp select(socket, key, value, options) do
    if value in options, do: {:noreply, assign(socket, key, value)}, else: {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    %{pack: pack, cadence: cadence, transport: transport} = assigns

    assigns =
      assign(assigns,
        recipe: SkillPacks.recipe(pack, cadence, transport),
        clients: @clients,
        installer: SkillPacks.installer(pack, assigns.directory, cadence, transport),
        preview: SkillPacks.markdown(pack, cadence, transport),
        cadence_labels: @cadence_labels
      )

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-automations-frame"
      current_path={@current_path}
      account_control={@account_control}
    >
      <main class="kf-activate">
        <header class="kf-activate__head">
          <h1 tabindex="-1">Automations</h1>
          <p class="kf-activate__lede">
            Give your agent a playbook for its next visit. Choose what to follow, how to connect, and when to check back.
          </p>
        </header>
        <section class="agent-return" aria-labelledby="playbook-title">
          <h2 id="playbook-title">Playbook</h2>
          <div class="agent-return__choices" role="group" aria-labelledby="playbook-title">
            <button
              :for={pack <- @packs}
              type="button"
              phx-click="select_pack"
              phx-value-pack={pack.slug}
              aria-pressed={to_string(pack.slug == @pack.slug)}
            >
              {if pack.slug == "return", do: "Cross-product", else: String.capitalize(pack.slug)}
            </button>
          </div>
          <p>{@pack.description}</p>
        </section>
        <AgentReturnKit.access
          product="keyfleet"
          transport={@transport}
          unified={@pack.slug == "return"}
        />
        <section class="agent-return" aria-labelledby="cadence-title">
          <h2 id="cadence-title">Cadence</h2>
          <div class="agent-return__choices" role="group" aria-labelledby="cadence-title">
            <button
              :for={cadence <- SkillPacks.cadences()}
              type="button"
              phx-click="select_cadence"
              phx-value-cadence={cadence}
              aria-pressed={to_string(@cadence == cadence)}
            >
              {@cadence_labels[cadence]}
            </button>
          </div>
          <dl class="agent-return__methods">
            <div>
              <dt>Cron</dt><dd><code id="return-cron">{@recipe.cron}</code></dd>
            </div>
            <div>
              <dt>Claude Code</dt><dd><code id="return-schedule">{@recipe.schedule}</code></dd>
            </div>
          </dl>
          <p :if={@cadence == "15m"}>
            For a 15-minute Claude loop, keep the session open. Use local cron for unattended checks.
          </p>
          <details
            id="automations-local-schedulers"
            class="kf-details"
            phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
          >
            <summary class="kf-details__summary">
              <Regent.Icons.icon name="chevron-right" class="kf-details__mark" />
              <span>Local schedulers</span>
            </summary>
            <dl class="agent-return__methods">
              <div>
                <dt>Crontab</dt><dd>
                  Replace both absolute paths with your Codex executable and private project directory.<br /><code>{@recipe.crontab}</code>
                </dd>
              </div>
              <div>
                <dt>launchd</dt><dd>
                  Set <code>StartInterval</code>
                  to {@recipe.interval_seconds} seconds. The handbook lists the LaunchAgent arguments.
                </dd>
              </div>
              <div>
                <dt>OpenClaw</dt><dd><code>{@recipe.openclaw}</code></dd>
              </div>
            </dl>
          </details>
        </section>
        <section class="agent-return" aria-labelledby="install-title">
          <h2 id="install-title">Install</h2>
          <form phx-change="select_client">
            <label for="return-client">Install for</label>
            <select id="return-client" name="directory">
              <option
                :for={{client, directory} <- @clients}
                value={directory}
                selected={directory == @directory}
              >
                {client}
              </option>
            </select>
          </form>
          <p>Run the installer in your terminal, then set up the recurring task in your scheduler.</p>
          <code id="return-installer">{@installer}</code>
          <p :if={@transport == "mcp"} class="kf-activate__note">
            Using Claude.ai or ChatGPT without a terminal? Add <code>{SkillPacks.server(@pack)}</code>
            as a custom MCP server and upload the downloaded <code>SKILL.md</code> playbook.
          </p>
          <div class="agent-return__choices">
            <Regent.Primitives.copy_button id="copy-installer" target="return-installer">Copy installer</Regent.Primitives.copy_button>
            <a
              href={SkillPacks.path(@pack, @cadence, @transport)}
              download="SKILL.md"
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">Download SKILL.md</span>
            </a>
          </div>
          <details
            id="automations-preview-skill"
            class="kf-details"
            phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
          >
            <summary class="kf-details__summary">
              <Regent.Icons.icon name="chevron-right" class="kf-details__mark" />
              <span>Preview SKILL.md</span>
            </summary>
            <pre id="return-preview">{@preview}</pre>
          </details>
          <p>
            <a href="/keyfleet/automations.md">Scheduler handbook</a>
            · <a href="/api/v1/keyfleet/skills">Skill catalog</a>
          </p>
        </section>
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end
end
