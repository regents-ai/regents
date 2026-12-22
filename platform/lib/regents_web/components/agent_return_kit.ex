defmodule RegentsWeb.Components.AgentReturnKit do
  @moduledoc "Product-specific access instructions and browser tool status for returning agents."
  use Phoenix.Component

  alias Regents.Keyfleet.SkillPacks

  attr :product, :string, required: true, values: ~w(keyfleet patchbay techtree autolaunch)
  attr :transport, :string, default: nil, values: [nil, "mcp", "webmcp", "cli"]

  attr :command, :string, default: "--help"
  attr :unified, :boolean, default: false
  slot :inner_block, doc: "A recurring task for this page"

  def access(assigns) do
    assigns = assign(assigns, :return_pack, SkillPacks.get("return"))

    assigns =
      assign(assigns,
        connector: if(assigns.unified, do: "regents", else: "regents-#{assigns.product}"),
        endpoint: if(assigns.unified, do: "/mcp", else: "/mcp/#{assigns.product}"),
        cli_command: cli_command(assigns.product, assigns.command)
      )

    ~H"""
    <section class="agent-return" aria-labelledby={"#{@product}-return-title"}>
      <h2 id={"#{@product}-return-title"}>Agent access</h2>
      <div :if={@transport} class="agent-return__choices" role="group" aria-label="Transport">
        <button
          :for={{id, label} <- [{"mcp", "Hosted MCP"}, {"webmcp", "WebMCP"}, {"cli", "CLI"}]}
          type="button"
          phx-click="select_transport"
          phx-value-transport={id}
          aria-pressed={to_string(@transport == id)}
        >
          {label}
        </button>
      </div>
      <dl class="agent-return__methods">
        <div :if={@transport in [nil, "mcp"]}>
          <dt>Hosted MCP</dt>
          <dd>
            <code>claude mcp add --transport http {@connector} https://regents.sh{@endpoint}</code>
          </dd>
        </div>
        <div :if={@transport in [nil, "webmcp"]}>
          <dt>WebMCP</dt>
          <dd>
            Open this product in a browser with <code>document.modelContext</code>
            and ask your agent to list its tools.
          </dd>
        </div>
        <div :if={@transport in [nil, "cli"]}>
          <dt>CLI</dt>
          <dd>
            <code>uv tool install regents-cli</code><br /><code>{@cli_command}</code>
          </dd>
        </div>
      </dl>
      <div class="agent-return__readiness">
        <%!-- Reserve the wrapped height of the longest browser and catalog status. --%>
        <span aria-hidden="true">
          WebMCP isn’t built into this browser yet — use Hosted MCP or CLI above. 999 MCP/CLI tools in the catalog (999 in WebMCP).
        </span>
        <regents-webmcp-readiness
          id={"#{@product}-webmcp-readiness"}
          data-product={@product}
          phx-update="ignore"
          role="status"
        >
          Browser readiness unknown.
        </regents-webmcp-readiness>
      </div>
      <div :if={@inner_block != []}>
        <h3>Recurring check-in</h3>
        <p>{render_slot(@inner_block)}</p>
      </div>
      <details
        :if={!@transport}
        id={"#{@product}-install-return-skill"}
        phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
      >
        <summary>Install return skill</summary>
        <p>
          Install the cross-product playbook in your agent’s skills directory.
          This command uses the Claude Code directory.
        </p>
        <code>{SkillPacks.installer(@return_pack, "~/.claude/skills")}</code>
        <p>Compare your installed copy with the published playbook. A match prints no differences.</p>
        <code>curl -fsSL {SkillPacks.url(@return_pack)} | diff - ~/.claude/skills/regents-return/SKILL.md</code>
      </details>
      <p>
        <a href={"/api/v1/#{@product}/capabilities"}>Tool catalog</a>
        <span :if={!@transport}>
          · <a href="/keyfleet/automations?pack=return">Set up recurring checks</a>
        </span>
      </p>
    </section>
    """
  end

  defp cli_command(_product, "regents " <> _rest = command), do: command
  defp cli_command(_product, "curl " <> _rest = command), do: command
  defp cli_command("patchbay", "--help"), do: "regents tools --scope patchbay-public"
  defp cli_command(product, "--help"), do: "regents tools --scope #{product}"

  defp cli_command("autolaunch", "auctions list"),
    do: "regents call autolaunch_auctions --scope autolaunch --json"

  defp cli_command("keyfleet", "personal-fleets list"),
    do: "regents call keyfleet_personal_fleets_list --scope keyfleet --json"

  defp cli_command("patchbay", "inbox read"),
    do: "regents call patchbay_get_updates --scope patchbay --json"

  defp cli_command("techtree", "results list"),
    do: "regents call techtree_publications --scope techtree --json"

  defp cli_command("keyfleet", "workspace board " <> fleet_id),
    do: "regents call keyfleet_workspace_board --scope workspace -a fleet_id=#{fleet_id} --json"

  defp cli_command("keyfleet", "seasons leaderboard " <> fleet_id),
    do:
      "regents call keyfleet_fleet_seasons_leaderboard --scope keyfleet -a fleet_id=#{fleet_id} --json"

  defp cli_command(product, _other),
    do: "regents tools --scope #{if product == "patchbay", do: "patchbay-public", else: product}"
end
