defmodule RegentsWeb.Autolaunch.AgentGuides do
  @moduledoc false

  alias RegentsWeb.AgentGuide
  alias RegentsWeb.Autolaunch.PublicDocuments

  @directory Application.app_dir(:regents, "priv/autolaunch/public/agents")
  @files AgentGuide.files(@directory)
  for file <- @files, do: @external_resource(file)

  @guides Map.new(@files, &AgentGuide.parse!(&1, File.read!(&1)))
  @slugs AgentGuide.featured!(@guides, ["claude"])

  def __mix_recompile__?, do: AgentGuide.files(@directory) != @files

  def paths, do: ["/agents" | Enum.map(@slugs, &("/agents/" <> &1))]
  def document("/agents"), do: %{markdown: fill_origin(index())}

  def document("/agents/" <> slug) do
    if guide = guide(slug), do: %{markdown: fill_origin(guide.source)}
  end

  def document(_path), do: nil

  def page("/agents"),
    do: {"Agents", "Each agent's pairing with Autolaunch: its setup, common questions and help."}

  def page("/agents/" <> slug) do
    guide = Map.fetch!(@guides, slug)
    {guide.name, guide.summary}
  end

  def skill(slug) do
    if guide = guide(slug) do
      PublicDocuments.skill_guide() <>
        "\n## #{guide.name}\n\n" <> fill_origin(guide.setup) <> "\n"
    end
  end

  defp guide(slug), do: if(slug in @slugs, do: Map.fetch!(@guides, slug))

  defp index do
    """
    # Agents

    Your agent pairs with your Autolaunch account and works for you: it reads your bids, tokens and Points, and fills in your launch drafts for you to review. It can never use your wallet, change your account or pair other agents.

    1. Sign in, open [Pair New Agent]({{origin}}/pair) and choose your agent. Its pairing code works once, for ten minutes.
    2. Paste the message to your agent wherever you chat with it.
    3. It shows in your account menu under its name, and asks you before it saves a launch draft.

    Each page below is one agent's: how to set it up, answers to common questions and where to get help.

    #{AgentGuide.links("/agents", @slugs, @guides)}
    """
  end

  defp fill_origin(markdown),
    do: String.replace(markdown, "{{origin}}", RegentsWeb.Endpoint.url())
end
