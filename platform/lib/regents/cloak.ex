defmodule Regents.Cloak do
  @moduledoc """
  Cloak's Ash domain for interactive guides, typed guide-choice configuration,
  and verified `cloak-bench/1` hardware benchmark submissions rendered under
  `/cloak/guides` and `/cloak/benchmarks`.
  """
  use Boundary,
    top_level?: true,
    deps: [Regents],
    exports: [Benchmarks, BenchmarkSubmission, Guide, GuideOptions, Manifest]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Cloak.BenchmarkSubmission)
    register_resource(Regents.Cloak.Guide)
    register_resource(Regents.Cloak.GuideOptions)
  end

  delegate_interface(Regents.Cloak.BenchmarkSubmission, [
    {:list_benchmark_submissions, 0..1},
    {:list_benchmark_submissions!, 0..1},
    {:get_benchmark_submission, 1..2},
    {:get_benchmark_submission_by_sha256, 1..2},
    {:record_benchmark_submission, 1..2}
  ])

  delegate_interface(Regents.Cloak.Guide, [
    {:list_guides, 0..1},
    {:list_guides!, 0..1},
    {:get_guide, 1..2},
    {:get_guide!, 1..2}
  ])

  delegate_interface(Regents.Cloak.GuideOptions, [
    {:configure_guide_options, 0..2},
    {:configure_guide_options!, 0..2},
    {:changeset_to_configure_guide_options, 0..2}
  ])

  @doc "Always `:ok`: Cloak guide metadata is embedded and always available (`Regents.Products.health/0`)."
  def health, do: :ok
end
