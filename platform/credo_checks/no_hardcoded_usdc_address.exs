defmodule Regents.Credo.NoHardcodedUsdcAddress do
  @moduledoc """
  ADR-0002: Rejects hardcoded Base mainnet USDC address literals outside canonical contract
  manifest/catalog owners.
  """
  use Credo.Check,
    base_priority: :normal,
    category: :design,
    explanations: [
      check: """
      [ADR-0002] Do not hardcode the Base USDC contract address inline. Read it from
      `RegentPayments.USDC.asset/0` or `Regents.Autolaunch.Chain.Abi.usdc_address/0`.
      """
    ]

  @usdc_re ~r/0x833589fcd6edb6e08f4c7c32d4f71b54bda02913/i

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.lines()
    |> Enum.flat_map(fn {line_no, line} ->
      if Regex.match?(@usdc_re, line) do
        [
          format_issue(issue_meta,
            message:
              "[ADR-0002] Hardcoded Base USDC address literal. Fix: read from `RegentPayments.USDC.asset/0` or `Regents.Autolaunch.Chain.Abi.usdc_address/0`.",
            line_no: line_no
          )
        ]
      else
        []
      end
    end)
  end
end
