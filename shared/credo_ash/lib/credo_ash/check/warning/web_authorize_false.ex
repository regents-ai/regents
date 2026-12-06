defmodule CredoAsh.Check.Warning.WebAuthorizeFalse do
  @moduledoc "Reports `authorize?: false` inside Phoenix web-layer (`lib/*_web/`) modules."

  use Credo.Check,
    id: "CRA1014",
    base_priority: :high,
    category: :warning,
    tags: [:credo_ash, :security],
    explanations: [
      check: """
      The web layer (`lib/*_web/`) handles untrusted HTTP, LiveView, and agent
      requests and must never skip Ash policies with `authorize?: false`.

      Pass the current actor or `scope:` to a domain code interface instead, or
      move genuine system-scoped operations into a domain module where a policy
      authorizes the system actor explicitly.

          # bad (inside lib/my_app_web/)
          Forum.get_report(id, authorize?: false)

          # good
          Forum.get_report(id, actor: current_actor)
      """
    ]

  @web_path_pattern ~r{(^|/)lib/[^/]+_web/}

  @impl true
  def run(%SourceFile{} = source_file, params) do
    if web_file?(source_file.filename) do
      issue_meta = IssueMeta.for(source_file, params)

      source_file
      |> find_authorize_false_lines()
      |> Enum.map(&issue_for(issue_meta, &1))
    else
      []
    end
  end

  defp web_file?(filename) when is_binary(filename),
    do: Regex.match?(@web_path_pattern, filename)

  defp web_file?(_filename), do: false

  defp find_authorize_false_lines(source_file) do
    source = SourceFile.source(source_file)

    case Code.string_to_quoted(source,
           columns: true,
           literal_encoder: &{:ok, {:__block__, &2, [&1]}}
         ) do
      {:ok, ast} ->
        {_ast, lines} = Macro.prewalk(ast, [], &collect_line/2)
        lines |> Enum.uniq() |> Enum.sort()

      {:error, _reason} ->
        []
    end
  end

  defp collect_line(
         {{:__block__, key_meta, [:authorize?]}, {:__block__, _val_meta, [false]}} = node,
         lines
       ) do
    case key_meta[:line] do
      line when is_integer(line) -> {node, [line | lines]}
      _ -> {node, lines}
    end
  end

  defp collect_line(node, lines), do: {node, lines}

  defp issue_for(issue_meta, line_no) do
    format_issue(issue_meta,
      message:
        "`authorize?: false` is forbidden in the web layer (`lib/*_web/`) — call a domain code interface with an explicit actor or scope instead.",
      trigger: "authorize?: false",
      line_no: line_no
    )
  end
end
