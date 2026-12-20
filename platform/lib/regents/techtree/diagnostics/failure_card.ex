defmodule Regents.Techtree.Diagnostics.FailureCard do
  @moduledoc """
  Tenant-isolated Automated Failure Analysis card in `techtree_app.failure_cards`.

  Cards default to `"private"` and are readable/mutable only by their owning
  `human_account_id` or the internal system actor. Opt-in `"public"` cards are
  sanitized (automatic secret blocking, zero COGS keys) and surfaced on
  `/techtree/failures` and `GET /api/v1/techtree/failures`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Diagnostics,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  alias Regents.Techtree.Billing.Intake

  @visibilities ~w(private public)
  @fault_families ~w(model environment grader external)
  @severities ~w(low medium high critical)
  @cheating_statuses ~w(no_cheating_found clean cheating_found not_applicable)
  @recommended_lanes ~w(skills environments evals models model_climb)

  postgres do
    table "failure_cards"
    schema("techtree_app")
    repo(Regents.Repo)

    migration_defaults(evidence_meta: "fragment(\"'{}'::jsonb\")")

    check_constraints do
      check_constraint(:visibility, "failure_cards_visibility_check",
        check: "visibility IN ('private', 'public')",
        message: "must be private or public"
      )

      check_constraint(:fault_family, "failure_cards_fault_family_check",
        check: "fault_family IN ('model', 'environment', 'grader', 'external')",
        message: "must be a valid fault family"
      )

      check_constraint(:severity, "failure_cards_severity_check",
        check: "severity IN ('low', 'medium', 'high', 'critical')",
        message: "must be a valid severity"
      )
    end
  end

  actions do
    defaults [:read]

    create :create do
      accept [
        :human_account_id,
        :payer_wallet,
        :source_order_id,
        :visibility,
        :taxonomy_id,
        :leaf_code,
        :fault_family,
        :title,
        :summary_md,
        :harness,
        :benchmark,
        :model_under_test,
        :severity,
        :observed_rate,
        :sample_size,
        :cheating_status,
        :recommended_lane,
        :autofa_commit,
        :evidence_meta
      ]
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
      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 200)
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 200)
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
      forbid_unless actor_attribute_equals(:role, :human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  validations do
    validate one_of(:visibility, @visibilities)
    validate one_of(:fault_family, @fault_families)
    validate one_of(:severity, @severities)
    validate one_of(:cheating_status, @cheating_statuses)
    validate one_of(:recommended_lane, @recommended_lanes)

    validate fn changeset, _context ->
      validate_no_secrets(changeset, [
        :title,
        :summary_md,
        :benchmark,
        :harness,
        :model_under_test,
        :evidence_meta
      ])
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :human_account_id, :integer
    attribute :payer_wallet, :string, constraints: [max_length: 120]
    attribute :source_order_id, :uuid

    attribute :visibility, :string,
      allow_nil?: false,
      default: "private",
      constraints: [max_length: 16]

    attribute :taxonomy_id, :string,
      allow_nil?: false,
      default: "autofa.interaction",
      constraints: [max_length: 80]

    attribute :leaf_code, :string, allow_nil?: false, constraints: [max_length: 32]
    attribute :fault_family, :string, allow_nil?: false, constraints: [max_length: 32]
    attribute :title, :string, allow_nil?: false, constraints: [max_length: 200]
    attribute :summary_md, :string, allow_nil?: false, constraints: [max_length: 8_000]

    attribute :harness, :string,
      allow_nil?: false,
      default: "custom",
      constraints: [max_length: 64]

    attribute :benchmark, :string,
      allow_nil?: false,
      default: "custom",
      constraints: [max_length: 120]

    attribute :model_under_test, :string,
      allow_nil?: false,
      default: "unknown",
      constraints: [max_length: 160]

    attribute :severity, :string,
      allow_nil?: false,
      default: "medium",
      constraints: [max_length: 16]

    attribute :observed_rate, :float, allow_nil?: false, default: 0.0
    attribute :sample_size, :integer, allow_nil?: false, default: 1, constraints: [min: 1]

    attribute :cheating_status, :string,
      allow_nil?: false,
      default: "clean",
      constraints: [max_length: 32]

    attribute :recommended_lane, :string,
      allow_nil?: false,
      default: "skills",
      constraints: [max_length: 32]

    attribute :autofa_commit, :string,
      allow_nil?: false,
      default: "70980d4e42882adb6a7b264117b4305f4369a1cc",
      constraints: [max_length: 64]

    attribute :evidence_meta, :map, allow_nil?: false, default: %{}

    timestamps(type: :utc_datetime_usec)
  end

  code_interface do
    define :create_failure_card, action: :create
    define :get_failure_card, action: :read, get_by: [:id], not_found_error?: false
    define :list_public_failure_cards, action: :public_list
    define :list_my_failure_cards, action: :mine
    define :set_failure_card_visibility, action: :set_visibility
    define :destroy_failure_card, action: :destroy
  end

  defp validate_no_secrets(changeset, fields) do
    Enum.reduce_while(fields, :ok, fn field, :ok ->
      check_field_secret(Ash.Changeset.get_attribute(changeset, field), field)
    end)
  end

  defp check_field_secret(val, field) when is_binary(val) do
    case Intake.scan_for_secrets(val) do
      :ok ->
        {:cont, :ok}

      {:secret, label} ->
        {:halt, {:error, field: field, message: "cannot contain live secret material (#{label})"}}
    end
  end

  defp check_field_secret(val, field) when is_map(val) do
    Enum.reduce_while(val, {:cont, :ok}, fn {k, v}, _acc ->
      with {:cont, :ok} <- check_field_secret(to_string(k), field),
           {:cont, :ok} <- check_field_secret(v, field) do
        {:cont, {:cont, :ok}}
      else
        {:halt, err} -> {:halt, {:halt, err}}
      end
    end)
  end

  defp check_field_secret(val, field) when is_list(val) do
    Enum.reduce_while(val, {:cont, :ok}, fn item, _acc ->
      case check_field_secret(item, field) do
        {:cont, :ok} -> {:cont, {:cont, :ok}}
        {:halt, err} -> {:halt, {:halt, err}}
      end
    end)
  end

  defp check_field_secret(_val, _field), do: {:cont, :ok}
end
