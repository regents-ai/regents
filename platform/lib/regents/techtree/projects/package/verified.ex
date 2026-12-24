defmodule Regents.Techtree.Projects.Package.Verified do
  @moduledoc """
  Opaque proof produced exclusively by `Regents.Techtree.Projects.Package.read/2`
  so callers delivering an already-verified archive inside a database
  transaction do not re-gunzip, re-scan, or re-hash the bytes.
  """

  @enforce_keys [:manifest, :rerun_test, :report, :sha256, :size, :bytes, :line]

  defstruct @enforce_keys ++
              [
                adoption_md: nil,
                skill_patch: nil,
                original_skill_md: nil,
                selected_skill_md: nil,
                final_cases: %{},
                env_evolution: nil,
                specialization_verification: nil,
                adoption_gate: nil
              ]

  @type t :: %__MODULE__{
          manifest: map(),
          rerun_test: map() | nil,
          report: String.t(),
          sha256: String.t(),
          size: pos_integer(),
          bytes: binary(),
          line: :skills | :evals | :environments | :models | :forecasting | :model_climb,
          adoption_md: String.t() | nil,
          skill_patch: String.t() | nil,
          original_skill_md: String.t() | nil,
          selected_skill_md: String.t() | nil,
          final_cases: %{optional(String.t()) => map()},
          env_evolution: map() | nil,
          specialization_verification: map() | nil,
          adoption_gate: map() | nil
        }
end
