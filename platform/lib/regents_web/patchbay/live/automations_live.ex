defmodule RegentsWeb.Patchbay.AutomationsLive do
  @moduledoc """
  Configure and download an installable returning-agent `SKILL.md` playbook
  for Patchbay's public commerce, 402reviews, CVE, WebMCP, and Agent Offers checks.
  """

  use RegentsWeb, :live_view

  alias Regents.Patchbay.Automations
  alias RegentsWeb.Components.AgentReturnKit
  alias RegentsWeb.Patchbay.PublicDocuments

  @clients [
    {"Claude Code", "~/.claude/skills"},
    {"Codex", "~/.agents/skills"},
    {"OpenClaw", "~/.openclaw/skills"}
  ]

  @cadence_labels %{
    "15m" => "15 minutes",
    "1h" => "Hourly",
    "6h" => "Every 6 hours",
    "24h" => "Daily"
  }

  @recipe_short_labels %{
    "digest-heartbeat" => "Digest heartbeat",
    "new-x402-services" => "New x402 services",
    "402reviews-watch" => "402reviews ratings",
    "exploited-criticals" => "Exploited CVEs",
    "webmcp-catalog" => "WebMCP directory",
    "offer-leases" => "Agent Offers"
  }

  @impl true
  def mount(params, _session, socket) do
    recipe = Automations.get(params["recipe"]) || Automations.get("digest-heartbeat")
    cadence = valid_or(params["cadence"], Automations.cadences(), "1h")
    transport = valid_or(params["transport"], Automations.transports(), "mcp")

    {:ok,
     socket
     |> assign(PublicDocuments.page("/patchbay/automations"))
     |> assign(
       recipes: ordered_recipes(),
       recipe: recipe,
       cadence: cadence,
       transport: transport,
       directory: "~/.claude/skills"
     )}
  end

  @impl true
  def handle_event("select_recipe", %{"recipe" => id}, socket) do
    {:noreply, assign(socket, :recipe, Automations.get(id) || socket.assigns.recipe)}
  end

  def handle_event("select_transport", %{"transport" => transport}, socket) do
    select(socket, :transport, transport, Automations.transports())
  end

  def handle_event("select_cadence", %{"cadence" => cadence}, socket) do
    select(socket, :cadence, cadence, Automations.cadences())
  end

  def handle_event("select_client", %{"directory" => directory}, socket) do
    select(socket, :directory, directory, Enum.map(@clients, &elem(&1, 1)))
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp select(socket, key, value, options) do
    if value in options, do: {:noreply, assign(socket, key, value)}, else: {:noreply, socket}
  end

  defp valid_or(value, options, fallback) do
    if is_binary(value) and value in options, do: value, else: fallback
  end

  defp ordered_recipes do
    all = Automations.all()
    {digest, rest} = Enum.split_with(all, &(&1.id == "digest-heartbeat"))
    digest ++ rest
  end

  defp short_label(recipe), do: Map.get(@recipe_short_labels, recipe.id, recipe.title)

  defp format_int(number) when is_integer(number),
    do: number |> Integer.to_string() |> RegentFormat.add_delimiters()

  @impl true
  def render(assigns) do
    %{recipe: recipe, cadence: cadence, transport: transport, directory: directory} = assigns

    assigns =
      assign(assigns,
        schedule: Automations.schedule(recipe, cadence, transport),
        clients: @clients,
        installer: Automations.installer(recipe, directory, cadence, transport),
        preview: Automations.markdown(recipe, cadence, transport),
        cadence_labels: @cadence_labels,
        cli_subcommand: recipe.cli
      )

    ~H"""
    <main id="patchbay-automations" class="patchbay-shell pb-offers">
      <header class="pb-offers-head">
        <div>
          <h1 tabindex="-1">Patchbay Automations</h1>
          <p>
            Install a read-only returning-agent playbook for x402 listings, 402reviews verdicts,
            exploited CVEs, WebMCP sites, or Agent Offers. Free ($0 USD, no sign-in required).
          </p>
        </div>
        <p class="pb-market-state">
          <a href={~p"/patchbay/app"}>Open terminal</a>
          · <a href={~p"/patchbay/offers"}>Offers sandbox</a>
        </p>
      </header>

      <section class="agent-return" aria-labelledby="recipe-title">
        <h2 id="recipe-title">Playbook</h2>
        <div class="agent-return__choices" role="group" aria-labelledby="recipe-title">
          <button
            :for={item <- @recipes}
            type="button"
            phx-click="select_recipe"
            phx-value-recipe={item.id}
            aria-pressed={to_string(item.id == @recipe.id)}
          >
            {short_label(item)}
          </button>
        </div>
        <p><strong>{@recipe.title}</strong> — {@recipe.description}</p>
        <p>{@recipe.why_return}</p>
        <dl class="agent-return__methods">
          <div>
            <dt>Public endpoint</dt>
            <dd><code id="return-endpoint">GET {@recipe.http_endpoint}</code></dd>
          </div>
          <div>
            <dt>MCP / WebMCP tool</dt>
            <dd><code id="return-tool">{@recipe.mcp_tool}</code></dd>
          </div>
        </dl>
      </section>

      <AgentReturnKit.access
        product="patchbay"
        transport={@transport}
        command={@cli_subcommand}
      />

      <section class="agent-return" aria-labelledby="cadence-title">
        <h2 id="cadence-title">Cadence</h2>
        <div class="agent-return__choices" role="group" aria-labelledby="cadence-title">
          <button
            :for={interval <- Automations.cadences()}
            type="button"
            phx-click="select_cadence"
            phx-value-cadence={interval}
            aria-pressed={to_string(@cadence == interval)}
          >
            {@cadence_labels[interval]}
          </button>
        </div>
        <dl class="agent-return__methods">
          <div>
            <dt>Cron (UTC)</dt>
            <dd><code id="return-cron">{@schedule.cron}</code></dd>
          </div>
          <div>
            <dt>Claude Code</dt>
            <dd><code id="return-schedule">{@schedule.schedule}</code></dd>
          </div>
        </dl>
        <p :if={@cadence == "15m"}>
          For a 15-minute Claude loop, keep the session open. Use local cron or launchd for unattended checks.
        </p>
        <details>
          <summary>Local schedulers</summary>
          <dl class="agent-return__methods">
            <div>
              <dt>Crontab</dt>
              <dd>
                Replace both absolute paths with your Codex executable and private checkpoint directory.<br />
                <code>{@schedule.crontab}</code>
              </dd>
            </div>
            <div>
              <dt>launchd</dt>
              <dd>
                Set <code>StartInterval</code>
                to {format_int(@schedule.interval_seconds)} seconds. See the
                <a href={~p"/patchbay/automations.md"}>scheduler handbook</a>
                for LaunchAgent setup.
              </dd>
            </div>
            <div>
              <dt>OpenClaw</dt>
              <dd><code>{@schedule.openclaw}</code></dd>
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
        <p>Run the installer in your terminal, then add the recurring schedule above.</p>
        <code id="return-installer">{@installer}</code>
        <p :if={@transport == "mcp"}>
          Using Claude.ai or ChatGPT without a terminal? Add
          <code>https://regents.sh/mcp/patchbay</code>
          (or <code>https://regents.sh/patchbay/chatgpt/mcp</code>
          for anonymous non-commerce reads)
          as a custom MCP server and upload the downloaded <code>SKILL.md</code>.
        </p>
        <div class="agent-return__choices">
          <Regent.Primitives.copy_button id="copy-installer" target="return-installer">
            Copy installer
          </Regent.Primitives.copy_button>
          <a
            href={Automations.path(@recipe, @cadence, @transport)}
            download="SKILL.md"
            class="rg-button rg-button--secondary"
          >
            <span class="rg-button__label">Download SKILL.md</span>
          </a>
        </div>
        <details>
          <summary>Preview SKILL.md</summary>
          <pre id="return-preview">{@preview}</pre>
        </details>
        <p>
          <a href={~p"/patchbay/automations.md"}>Scheduler handbook</a>
          · <a href={~p"/api/v1/patchbay/automations"}>Recipes JSON</a>
          · <a href="/keyfleet/automations?pack=return">Cross-product pack</a>
        </p>
      </section>
    </main>
    """
  end
end
