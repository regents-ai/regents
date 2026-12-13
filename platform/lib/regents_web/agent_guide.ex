defmodule RegentsWeb.AgentGuide do
  @moduledoc "The Markdown format shared by the site's agent setup guides."

  def files(directory), do: directory |> Path.join("*.md") |> Path.wildcard() |> Enum.sort()

  def parse!(file, source) when is_binary(file) and is_binary(source) do
    ["# " <> name, rest] = String.split(source, "\n", parts: 2)
    [summary | _] = rest |> String.trim_leading() |> String.split("\n", parts: 2)
    [_, setup] = String.split(source, "\n## Set up\n", parts: 2)
    [setup | _] = String.split(setup, "\n## ", parts: 2)

    {Path.basename(file, ".md"),
     %{name: name, summary: summary, source: source, setup: String.trim(setup)}}
  end

  @doc "Pairing menu order. Connector-only files must exist but stay off the menu."
  def featured!(guides, connector_only \\ []) do
    slugs =
      for harness <- RegentAgents.Harness.featured(),
          do: String.replace(to_string(harness), "_", "-")

    expected = slugs ++ connector_only
    actual = Map.keys(guides)
    unmatched = (expected -- actual) ++ (actual -- expected)

    if unmatched != [],
      do: raise("Agent guides and pairing choices differ: #{inspect(unmatched)}")

    slugs
  end

  def links(path, slugs, guides) do
    Enum.map_join(slugs, "\n", fn slug ->
      guide = Map.fetch!(guides, slug)
      "- [#{guide.name}]({{origin}}#{path}/#{slug}): #{guide.summary}"
    end)
  end
end
