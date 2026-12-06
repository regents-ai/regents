defmodule Regents.Credo.NoBypassComments do
  @moduledoc """
  ADR-0004: Rejects Credo disable comments and Dialyzer nowarn_function suppression directives.
  """
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      [ADR-0004] Lint and Dialyzer suppression directives are forbidden.
      Fix the underlying Credo or type finding instead of silencing the check.
      """
    ]

  @credo_disable_re ~r/#\s*credo:disable\b/
  @dialyzer_nowarn_re ~r/@dialyzer\s*\{?:nowarn_function/

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.lines()
    |> Enum.flat_map(fn {line_no, line} ->
      cond do
        Regex.match?(@credo_disable_re, line) ->
          [
            format_issue(issue_meta,
              message:
                "[ADR-0004] Credo disable directive is forbidden. Fix: remove the disable comment and resolve the Credo finding.",
              line_no: line_no
            )
          ]

        Regex.match?(@dialyzer_nowarn_re, line) ->
          [
            format_issue(issue_meta,
              message:
                "[ADR-0004] Dialyzer nowarn_function suppression is forbidden. Fix: remove the suppression and fix the typespec.",
              line_no: line_no
            )
          ]

        true ->
          []
      end
    end)
  end
end
