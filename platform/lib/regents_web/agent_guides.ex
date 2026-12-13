defmodule RegentsWeb.AgentGuides do
  @moduledoc """
  A page for each agent people pair with Regents Labs, at `/agents/SLUG`, and the
  list of them at `/agents`. Each agent is one committed Markdown file in
  `priv/public/agents/`, named by its slug: its harness value with `-` for `_`
  (`grok_bot` is `grok-bot`). Every file has one shape:

    * `# NAME`, then one line on how it pairs, which is also the page's search
      description and its line on `/agents`;
    * `## Set up`: what this agent needs beyond the agent guide. The agent guide
      with this section added is the agent's own skill, at `/agents/SLUG/skill.md`;
    * `## Questions`, then `## Troubleshooting`, ending with its Patchbay link,
      `/patchbay/SLUG/troubleshooting`, or Patchbay's page for any
      agent, `/patchbay/other/troubleshooting`, until Patchbay has one
      for it (IronClaw).

  Adding an agent is adding its file. Nothing here reads the database.
  """

  alias RegentsWeb.AgentGuide
  alias RegentsWeb.PublicDocuments

  @directory Application.app_dir(:regents, "priv/public/agents")
  @files AgentGuide.files(@directory)
  for file <- @files, do: @external_resource(file)

  @guides Map.new(@files, &AgentGuide.parse!(&1, File.read!(&1)))
  @slugs AgentGuide.featured!(@guides)

  def __mix_recompile__?, do: AgentGuide.files(@directory) != @files

  @doc "The list of agents, then every agent's page."
  def paths, do: ["/agents" | Enum.map(@slugs, &("/agents/" <> &1))]

  @doc "The page at `path` as Markdown, or nil when it names no agent."
  def document("/agents"), do: %{title: "Agents", markdown: fill_origin(index())}

  def document("/agents/" <> slug) do
    if guide = @guides[slug],
      do: %{title: guide.name, markdown: fill_origin(guide.source)}
  end

  def document(_path), do: nil

  @doc "The page's title and search description."
  def page("/agents"),
    do:
      {"Agents", "Each agent's pairing with Regents Labs: its setup, common questions and help."}

  def page("/agents/" <> slug) do
    guide = Map.fetch!(@guides, slug)
    {guide.name, guide.summary}
  end

  @doc "The agent's skill: the agent guide with its Set up section added, or nil."
  def skill(slug) do
    if guide = @guides[slug] do
      PublicDocuments.skill() <>
        "\n## #{guide.name}\n\n" <> fill_origin(guide.setup) <> "\n"
    end
  end

  defp index do
    """
    # Agents

    Your agent pairs with your Regents account and works for you: it reads your account, name claims, staking position and Points. It can never use your wallet, change your account or pair other agents.

    1. Sign in, open [Pair New Agent]({{origin}}/pair) and choose your agent. Its pairing code works once, for ten minutes.
    2. Paste the message to your agent wherever you chat with it.
    3. It shows in your account menu under its name.

    Each page below is one agent's: how to set it up, answers to common questions and where to get help.

    #{AgentGuide.links("/agents", @slugs, @guides)}
    """
  end

  defp fill_origin(markdown),
    do: String.replace(markdown, "{{origin}}", RegentsWeb.Endpoint.url())
end
