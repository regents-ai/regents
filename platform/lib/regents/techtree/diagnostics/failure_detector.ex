defmodule Regents.Techtree.Diagnostics.FailureDetector do
  @moduledoc """
  AST-audited, side-effect-free Python failure detector persisted in
  `techtree_app.failure_detectors`.

  Every stored detector is checked at write time against forbidden imports and
  calls (no filesystem, network, subprocess, or dynamic execution primitives)
  and hash-bound via `source_sha256`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Diagnostics,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  alias Regents.Techtree.Billing.Intake

  @visibilities ~w(private public)
  @detector_kinds ~w(python_ast_audited regex_rule trace_rubric)

  @forbidden_source_patterns [
    {"forbidden import (os/sys/subprocess/network/io)",
     ~r/\b(?:import|from)\s+(?:os|sys|subprocess|socket|urllib|http|requests|httpx|pathlib|shutil|ctypes|pickle|marshal|importlib|builtins|pty|fcntl|signal|multiprocessing|threading)\b/},
    {"forbidden dynamic or file call",
     ~r/\b(?:eval|exec|compile|open|__import__|getattr|setattr|delattr|globals|locals|breakpoint|input)\s*\(/},
    {"dunder attribute escape", ~r/__[a-zA-Z0-9_]+__/}
  ]

  postgres do
    table "failure_detectors"
    schema("techtree_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:visibility, "failure_detectors_visibility_check",
        check: "visibility IN ('private', 'public')",
        message: "must be private or public"
      )
    end
  end

  actions do
    defaults [:read]

    create :create do
      accept [
        :failure_card_id,
        :human_account_id,
        :visibility,
        :detector_slug,
        :leaf_code,
        :name,
        :description,
        :detector_kind,
        :source_code,
        :source_sha256,
        :precision_score,
        :recall_score,
        :f1_score,
        :verified_at
      ]

      change fn changeset, _context ->
        case Ash.Changeset.get_attribute(changeset, :source_code) do
          code when is_binary(code) and code != "" ->
            sha = :crypto.hash(:sha256, code) |> Base.encode16(case: :lower)
            Ash.Changeset.force_change_attribute(changeset, :source_sha256, sha)

          _ ->
            changeset
        end
      end
    end

    update :set_visibility do
      accept [:visibility]
      require_atomic? false
    end

    destroy :destroy do
      primary? true
    end

    read :public_list do
      filter expr(visibility == "public")
      prepare build(sort: [f1_score: :desc, inserted_at: :desc])
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end
  end

  policies do
    bypass actor_attribute_equals(:role, :system) do
      authorize_if always()
    end

    policy action(:public_list) do
      authorize_if always()
    end

    policy action(:mine) do
      authorize_if actor_attribute_equals(:role, :human)
    end

    policy action_type(:read) do
      authorize_if expr(visibility == "public")
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action([:set_visibility, :destroy]) do
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  validations do
    validate one_of(:visibility, @visibilities)
    validate one_of(:detector_kind, @detector_kinds)

    validate fn changeset, _context ->
      case Ash.Changeset.get_attribute(changeset, :source_code) do
        code when is_binary(code) -> validate_safe_detector_source(code)
        _ -> :ok
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :failure_card_id, :uuid
    attribute :human_account_id, :integer

    attribute :visibility, :string,
      allow_nil?: false,
      default: "private",
      constraints: [max_length: 16]

    attribute :detector_slug, :string, allow_nil?: false, constraints: [max_length: 120]
    attribute :leaf_code, :string, allow_nil?: false, constraints: [max_length: 32]
    attribute :name, :string, allow_nil?: false, constraints: [max_length: 160]
    attribute :description, :string, allow_nil?: false, constraints: [max_length: 2_000]

    attribute :detector_kind, :string,
      allow_nil?: false,
      default: "python_ast_audited",
      constraints: [max_length: 32]

    attribute :source_code, :string, allow_nil?: false, constraints: [max_length: 32_768]
    attribute :source_sha256, :string, allow_nil?: false, constraints: [max_length: 64]
    attribute :precision_score, :float, allow_nil?: false, default: 0.0
    attribute :recall_score, :float, allow_nil?: false, default: 0.0
    attribute :f1_score, :float, allow_nil?: false, default: 0.0
    attribute :verified_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  code_interface do
    define :create_failure_detector, action: :create
    define :get_failure_detector, action: :read, get_by: [:id], not_found_error?: false
    define :list_public_failure_detectors, action: :public_list
    define :list_my_failure_detectors, action: :mine
    define :set_failure_detector_visibility, action: :set_visibility
    define :destroy_failure_detector, action: :destroy
  end

  @doc "Checks Python detector source for forbidden imports, dynamic calls, and live secrets."
  @spec validate_safe_detector_source(String.t()) :: :ok | {:error, keyword()}
  def validate_safe_detector_source(code) when is_binary(code) do
    cond do
      not String.valid?(code) ->
        {:error, field: :source_code, message: "must be valid UTF-8"}

      match?({:secret, _}, Intake.scan_for_secrets(code)) ->
        {:secret, label} = Intake.scan_for_secrets(code)
        {:error, field: :source_code, message: "cannot contain live secret material (#{label})"}

      violation =
          Enum.find_value(@forbidden_source_patterns, fn {label, regex} ->
            if Regex.match?(regex, code), do: label, else: nil
          end) ->
        {:error, field: :source_code, message: "rejected by detector safety audit: #{violation}"}

      true ->
        :ok
    end
  end
end
