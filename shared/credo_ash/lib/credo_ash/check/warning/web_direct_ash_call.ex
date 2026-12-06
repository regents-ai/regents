defmodule CredoAsh.Check.Warning.WebDirectAshCall do
  @moduledoc "Reports direct `Ash` execution calls inside Phoenix web-layer (`lib/*_web/`) modules."

  use Credo.Check,
    id: "CRA1015",
    base_priority: :high,
    category: :warning,
    tags: [:credo_ash, :design],
    explanations: [
      check: """
      Web-layer modules (`lib/*_web/`) should call domain code interfaces rather
      than executing `Ash.read/create/update/destroy` (or `get`, `count`,
      `exists?`, `aggregate`, and `bulk_*`) directly.

      Routing reads and writes through domain code interfaces keeps query
      shaping, actor placement, and policy boundaries owned by the domain.

          # bad (inside lib/my_app_web/)
          Post
          |> Ash.Query.filter(id == ^id)
          |> Ash.read_one!(actor: actor)

          # good
          Blog.get_post!(id, actor: actor)
      """
    ]

  @web_path_pattern ~r{(^|/)lib/[^/]+_web/}

  @calls [
    :read,
    :read!,
    :read_one,
    :read_one!,
    :one,
    :one!,
    :get,
    :get!,
    :first,
    :first!,
    :create,
    :create!,
    :update,
    :update!,
    :destroy,
    :destroy!,
    :bulk_create,
    :bulk_create!,
    :bulk_update,
    :bulk_update!,
    :bulk_destroy,
    :bulk_destroy!,
    :count,
    :count!,
    :exists?,
    :aggregate,
    :aggregate!
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    if web_file?(source_file.filename) do
      issue_meta = IssueMeta.for(source_file, params)
      Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
    else
      []
    end
  end

  defp web_file?(filename) when is_binary(filename),
    do: Regex.match?(@web_path_pattern, filename)

  defp web_file?(_filename), do: false

  defp traverse(
         {{:., _, [{:__aliases__, _, [:Ash]}, fun]}, meta, _args} = ast,
         issues,
         issue_meta
       )
       when fun in @calls do
    {ast, issues ++ [issue_for(issue_meta, meta[:line], fun)]}
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp issue_for(issue_meta, line_no, fun) do
    format_issue(issue_meta,
      message:
        "Direct `Ash.#{fun}` call in the web layer (`lib/*_web/`) — call a domain code interface instead.",
      trigger: "Ash.#{fun}",
      line_no: line_no
    )
  end
end
