defmodule RegentsWeb.Autolaunch.AgentGuides do
  @moduledoc false
  alias RegentsWeb.Autolaunch.PublicDocuments

  @directory Application.app_dir(:regents, "priv/autolaunch/public/agents")
  @files @directory |> Path.join("*.md") |> Path.wildcard() |> Enum.sort()
  for file <- @files, do: @external_resource(file)

  @guides Map.new(@files, fn file ->
            source = File.read!(file)
            ["# " <> name, rest] = String.split(source, "\n", parts: 2)
            [summary | _] = rest |> String.trim_leading() |> String.split("\n", parts: 2)
            [_, setup] = String.split(source, "\n## Set up\n", parts: 2)
            [setup | _] = String.split(setup, "\n## ", parts: 2)

            {Path.basename(file, ".md"),
             %{name: name, summary: summary, source: source, setup: String.trim(setup)}}
          end)

  @slugs Enum.map(
           RegentAgents.Harness.featured(),
           &(&1 |> to_string() |> String.replace("_", "-"))
         )

  @connector_only ["claude"]
  @offered @slugs ++ @connector_only
  @unmatched (@offered -- Map.keys(@guides)) ++ (Map.keys(@guides) -- @offered)
  if @unmatched != [],
    do:
      raise(
        "priv/public/agents and Harness.featured/0 with Claude differ: #{inspect(@unmatched)}"
      )

  def __mix_recompile__?,
    do: @directory |> Path.join("*.md") |> Path.wildcard() |> Enum.sort() != @files

  def paths, do: ["/agents" | Enum.map(shown(), &("/agents/" <> &1))]
  def document("/agents"), do: %{markdown: fill(index())}

  def document("/agents/" <> slug) do
    case guide(slug) do
      %{} = guide -> %{markdown: fill(guide.source)}
      nil -> nil
    end
  end

  def document(_path), do: nil

  def page("/agents"),
    do: {"Agents", "Each agent's pairing with Autolaunch: its setup, common questions and help."}

  def page("/agents/" <> slug) do
    guide = Map.fetch!(@guides, slug)
    {guide.name, guide.summary}
  end

  def skill(slug) do
    case guide(slug) do
      %{} = guide ->
        PublicDocuments.skill_guide() <> "\n## #{guide.name}\n\n" <> fill(guide.setup) <> "\n"

      nil ->
        nil
    end
  end

  defp shown,
    do: if(false, do: @offered, else: @slugs)

  defp guide(slug), do: if(slug in shown(), do: Map.fetch!(@guides, slug))

  defp index do
    lines =
      Enum.map_join(shown(), "\n", fn slug ->
        guide = @guides[slug]
        "- [#{guide.name}]({{origin}}/agents/#{slug}): #{guide.summary}"
      end)

    """
    # Agents

    Your agent pairs with your Autolaunch account and works for you: it reads your bids, tokens and Points, and fills in your launch drafts for you to review. It can never use your wallet, change your account or pair other agents.

    1. Sign in, open [Pair New Agent]({{origin}}/pair) and choose your agent. Its pairing code works once, for ten minutes.
    2. Paste the message to your agent wherever you chat with it.
    3. It shows in your account menu under its name, and asks you before it saves a launch draft.

    Each page below is one agent's: how to set it up, answers to common questions and where to get help.

    #{lines}
    """
  end

  defp fill(markdown), do: String.replace(markdown, "{{origin}}", PublicDocuments.url(""))
end
