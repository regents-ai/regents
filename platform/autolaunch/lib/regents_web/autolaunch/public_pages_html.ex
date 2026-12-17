defmodule RegentsWeb.Autolaunch.PublicPagesHTML do
  @moduledoc false
  use RegentsWeb, :html
  alias RegentsWeb.Components.AgentReturnKit

  @mcp "https://regents.sh/mcp/autolaunch"
  @setup_cards [
    {"Claude Desktop / Claude Code",
     [
       {"claude-desktop", "Desktop · Settings → Connectors → Add custom connector", @mcp},
       {"claude-command", "Claude Code · terminal",
        "claude mcp add --transport http autolaunch #{@mcp}"},
       {"claude-config", "Claude Code · .mcp.json",
        ~s({"mcpServers":{"autolaunch":{"type":"http","url":"#{@mcp}"}}})}
     ]},
    {"Codex",
     [
       {"codex-command", "Terminal", "codex mcp add autolaunch --url #{@mcp}"},
       {"codex-config", "~/.codex/config.toml", "[mcp_servers.autolaunch]\nurl = \"#{@mcp}\""}
     ]},
    {"Cursor",
     [
       {"cursor-config", ".cursor/mcp.json", ~s({"mcpServers":{"autolaunch":{"url":"#{@mcp}"}}})}
     ]},
    {"OpenClaw / Agent Skill",
     [
       {"openclaw-skill", "Read the agent skill",
        "curl -fsSL https://regents.sh/autolaunch/skill.md"},
       {"openclaw-bundle", "Recurring spread watch · UTC cron and instructions",
        "https://regents.sh/autolaunch/automations/cross-chain-stock-spread-watch.md"},
       {"live-event-stream", "Live Event Stream (SSE)",
        ~s(curl -N "https://regents.sh/api/v1/autolaunch/stream?topics=spreads,earn&min_spread_bps=25")}
     ]},
    {"regents-cli",
     [
       {"regents-command", "Install, sign in with your agent’s signer and list opportunities",
        "uv tool install --python 3.14 'regents-cli[browser,mcp]' && regents auth login --site regents && regents call autolaunch_opportunities --scope autolaunch --json"}
     ]}
  ]

  attr :current_path, :string, required: true
  attr :document, :any, required: true

  def show(assigns) do
    ~H"""
    <div class="fact-page document-page">
      <.agent_setup :if={@current_path == "/autolaunch/agents"} />
      {@document}
      <AgentReturnKit.access
        :if={@current_path == "/autolaunch/agents"}
        product="autolaunch"
        command="regents call autolaunch_auctions --scope autolaunch --json"
      >
        Schedule an hourly auction read. Report changes to the auctions you follow.
      </AgentReturnKit.access>
    </div>
    """
  end

  def unavailable(assigns) do
    ~H"""
    <section id="unavailable" class="autolaunch-error rg-inset" aria-labelledby="unavailable-title">
      <Regent.Structure.section_bar>
        <h1 id="unavailable-title" class="rg-section-bar__label">Not available in your region</h1>
      </Regent.Structure.section_bar>
      <p>This page isn’t offered where you are. The rest of Autolaunch is open to you.</p>
      <a href={~p"/autolaunch/app"} class="rg-button rg-button--primary">
        <span class="rg-button__label">Return to Autolaunch</span>
      </a>
    </section>
    """
  end

  defp agent_setup(assigns) do
    assigns = assign(assigns, :cards, @setup_cards)

    ~H"""
    <section class="agent-setup" aria-labelledby="agent-setup-title">
      <h2 id="agent-setup-title">Connect Your Agent in 1 Click</h2>
      <div class="agent-setup__cards">
        <article :for={{client, snippets} <- @cards} class="agent-setup__card">
          <h3>{client}</h3>
          <div :for={{id, label, snippet} <- snippets} class="agent-setup__snippet">
            <div class="agent-setup__label">
              <span>{label}</span>
              <Regent.Primitives.copy_button
                id={"copy-#{id}"}
                target={"snippet-#{id}"}
                aria-label={"Copy #{client} · #{label}"}
                variant="quiet"
              >
                Copy
              </Regent.Primitives.copy_button>
            </div>
            <pre><code id={"snippet-#{id}"}>{snippet}</code></pre>
          </div>
        </article>
      </div>
    </section>
    """
  end
end
