defmodule RegentsWeb.Components.AgentReturnLoop do
  @moduledoc "Copy a recurring read-only routine for a paired agent in its own runtime."
  use Phoenix.Component

  @routines %{
    overview:
      {"Daily account brief",
       "Each day, summarize changes across my Regents products and list my next available actions."},
    points:
      {"Daily Points check",
       "Each day, tell me how many Points I can still earn and which daily actions are open."},
    stake:
      {"Staking yield monitor",
       "Every six hours, report the observed emission APR, its block, and my claimable USDC."},
    redeem:
      {"Redemption check",
       "Each day, summarize my redemption status and tell me which steps need my wallet."}
  }

  defp transports(:redeem),
    do:
      transports(
        "regents call regents_redeem_summary --scope unified --json",
        "regents_redeem_summary"
      )

  defp transports(_routine), do: transports("regents brief --json", "regents_return_brief")

  defp transports(cli_command, tool) do
    [
      {"cli", "regents-cli",
       "Run #{cli_command}. If your installed CLI is older than 2.0.1, upgrade or use the hosted /mcp or browser WebMCP tool."},
      {"mcp", "MCP", "Call #{tool} with {} on the Regents /mcp server."},
      {"webmcp", "WebMCP", "On regents.sh, call the #{tool} browser tool with {}."}
    ]
  end

  attr :routine, :atom, required: true, values: Map.keys(@routines)

  def return_loop(assigns) do
    {title, instruction} = Map.fetch!(@routines, assigns.routine)

    assigns =
      assign(assigns,
        title: title,
        instruction: instruction,
        transports: transports(assigns.routine)
      )

    ~H"""
    <section class="account-panel agent-routine" aria-labelledby={"routine-#{@routine}"}>
      <h2 id={"routine-#{@routine}"}>{@title}</h2>
      <fieldset class="agent-routine__choices">
        <legend>Choose your paired agent’s connection</legend>
        <div class="agent-routine__switcher">
          <div
            :for={{id, label, command} <- @transports}
            class="agent-routine__option"
            data-transport={id}
          >
            <label>
              <input
                type="radio"
                name={"routine-#{@routine}-transport"}
                value={id}
                checked={id == "cli"}
              />
              {label}
            </label>
            <div class="agent-routine__prompt">
              <p id={"#{@routine}-#{id}-prompt"}>
                {@instruction} {command} Flag unavailable readings and leave every wallet action to me.
              </p>
              <Regent.Primitives.copy_button
                id={"#{@routine}-#{id}-copy"}
                target={"#{@routine}-#{id}-prompt"}
                data-copy="prompt"
                data-visit-step="skill_copied"
              >Copy prompt</Regent.Primitives.copy_button>
            </div>
          </div>
        </div>
      </fieldset>
    </section>
    """
  end
end
