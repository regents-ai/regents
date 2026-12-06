defmodule Regents.Credo.NoUnsafeHexAnchor do
  @moduledoc """
  ADR-0002 / ADR-0004: Rejects `^` / `$` anchors on hex/address regexes (which allow trailing
  newlines); callers must use `\\A` / `\\z` or `Regents.Chain.Address`.
  """
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      [ADR-0002] EVM address and 0x-prefixed hex regexes must use `\\A` and `\\z` anchors (or
      delegate to `Regents.Chain.Address`), never `^` / `$` which accept trailing newlines.
      """
    ]

  @unsafe_hex_re ~r/~r\/(?:\^0x[^\/]*|[^\/]*0x\[0-9a-fA-F-\]+\{40\}\$)\//

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.lines()
    |> Enum.flat_map(fn {line_no, line} ->
      if Regex.match?(@unsafe_hex_re, line) do
        [
          format_issue(issue_meta,
            message:
              "[ADR-0002] Unsafe `^`/`$` anchor on hex/address regex allows trailing newline smuggling. Fix: use `Regents.Chain.Address` or `\\A...\\z`.",
            line_no: line_no
          )
        ]
      else
        []
      end
    end)
  end
end
