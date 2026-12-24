defmodule Regents.Techtree.Factory.Runbook do
  @moduledoc """
  Declarative automation policy carried on a `Regents.Techtree.Factory.Order`
  and forwarded verbatim to `uplift-factory`'s `OrderBridge` (`UpliftFactory.Factory.Runbook`).

  Defaults to `:supervised` with `auto_deliver: false`.
  """

  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :mode, :atom,
      allow_nil?: false,
      default: :supervised,
      public?: true,
      constraints: [one_of: [:supervised, :auto]]

    attribute :auto_deliver, :boolean,
      allow_nil?: false,
      default: false,
      public?: true

    attribute :max_gpu_cents, :integer,
      allow_nil?: false,
      default: 500,
      public?: true,
      constraints: [min: 0]

    attribute :default_gpu, :atom,
      allow_nil?: false,
      default: :auto,
      public?: true,
      constraints: [one_of: [:auto, :L4, :G4, :A100, :H100]]

    attribute :default_learning_rate, :float,
      allow_nil?: false,
      default: 0.0002,
      public?: true,
      constraints: [greater_than: 0.0]

    attribute :default_training_mode, :atom,
      allow_nil?: false,
      default: :sft,
      public?: true,
      constraints: [one_of: [:sft, :rl]]

    attribute :target_effort, :string,
      allow_nil?: true,
      public?: true,
      constraints: [match: ~r/\A(low|medium|high)\z/]

    attribute :env_mode, :string,
      allow_nil?: true,
      public?: true,
      constraints: [
        match:
          ~r/\A(supplied_cases|synthesized_skill2env|adoption_gate|adoption_gate_extended|adoption_gate_deep)\z/
      ]

    attribute :repo_url, :string,
      allow_nil?: true,
      public?: true,
      constraints: [max_length: 2048]

    attribute :case_format, :string,
      allow_nil?: true,
      public?: true,
      constraints: [match: ~r/\A(binary_exact|rubric_checks|mixed|synthesized|paired_contrast)\z/]

    attribute :webhook_url, :string,
      allow_nil?: true,
      public?: true,
      constraints: [max_length: 2048]
  end

  @doc "Serializes a Runbook struct to the exact string-keyed map expected by `OrderBridge`."
  @spec to_bridge_map(map() | nil) :: map()
  def to_bridge_map(%{mode: mode} = runbook) do
    %{
      "mode" => Atom.to_string(mode),
      "auto_deliver" => runbook.auto_deliver,
      "max_gpu_cents" => runbook.max_gpu_cents,
      "default_gpu" => Atom.to_string(runbook.default_gpu),
      "default_learning_rate" => runbook.default_learning_rate,
      "default_training_mode" => Atom.to_string(runbook.default_training_mode)
    }
    |> maybe_put_opt("target_effort", Map.get(runbook, :target_effort))
    |> maybe_put_opt("env_mode", Map.get(runbook, :env_mode))
    |> maybe_put_opt("repo_url", Map.get(runbook, :repo_url))
    |> maybe_put_opt("case_format", Map.get(runbook, :case_format))
  end

  def to_bridge_map(_nil) do
    %{
      "mode" => "supervised",
      "auto_deliver" => false,
      "max_gpu_cents" => 500,
      "default_gpu" => "auto",
      "default_learning_rate" => 0.0002,
      "default_training_mode" => "sft"
    }
  end

  defp maybe_put_opt(map, _key, nil), do: map
  defp maybe_put_opt(map, _key, ""), do: map
  defp maybe_put_opt(map, key, val), do: Map.put(map, key, val)
end
