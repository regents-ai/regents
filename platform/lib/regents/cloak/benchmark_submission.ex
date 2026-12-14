defmodule Regents.Cloak.BenchmarkSubmission do
  @moduledoc """
  Persisted `cloak-bench/1` hardware benchmark receipt stored in PostgreSQL
  under `cloak_benchmark_submissions`.

  All submissions are verified fail-closed by `Regents.Cloak.Benchmarks`
  (canonical SHA-256 digest, privacy leak scan, schema & numeric bounds, and
  optional Ed25519 signature verification) prior to persistence.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @record_fields [
    :schema_version,
    :evidence_tier,
    :payload_sha256,
    :payload_canonical_json,
    :signer_key_id,
    :public_key_b64,
    :signature_b64,
    :recorded_at,
    :machine_slug,
    :chip,
    :chip_family,
    :ram_gib,
    :gpu_vram_gib,
    :os,
    :os_version,
    :arch,
    :form_factor,
    :model_id,
    :model_display_name,
    :model_maker,
    :quantization,
    :weights_sha256,
    :adapter_name,
    :draft_model,
    :engine,
    :engine_version,
    :cloak_version,
    :cloak_channel,
    :setup_label,
    :suite_id,
    :suite_version,
    :suite_digest_sha256,
    :suite_category,
    :suite_used_for,
    :headline_value,
    :headline_numeric,
    :headline_unit,
    :decode_tok_s,
    :prefill_tok_s,
    :ttft_ms,
    :peak_ram_gb,
    :context_tokens,
    :duration_ms,
    :cases_ok,
    :cases_total,
    :tokens_used,
    :thermal_state,
    :thinking_enabled,
    :anonymous,
    :attribution_handle,
    :attribution_x_handle,
    :attribution_source_url
  ]

  postgres do
    table "cloak_benchmark_submissions"
    repo(Regents.Repo)

    identity_index_names(
      unique_payload_sha256: "cloak_benchmark_submissions_payload_sha256_index"
    )

    custom_indexes do
      index([:machine_slug], name: "cloak_benchmark_submissions_machine_slug_index")

      index([:chip_family, :ram_gib, :suite_category],
        name: "cloak_benchmark_submissions_hardware_category_index"
      )

      index([:evidence_tier, :inserted_at],
        name: "cloak_benchmark_submissions_tier_inserted_index"
      )

      index([:signer_key_id], name: "cloak_benchmark_submissions_signer_key_id_index")
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :schema_version, :string, allow_nil?: false, public?: true
    attribute :evidence_tier, :string, allow_nil?: false, public?: true
    attribute :payload_sha256, :string, allow_nil?: false, public?: true
    attribute :payload_canonical_json, :string, allow_nil?: false, public?: true
    attribute :signer_key_id, :string, allow_nil?: true, public?: true
    attribute :public_key_b64, :string, allow_nil?: true, public?: true
    attribute :signature_b64, :string, allow_nil?: true, public?: true
    attribute :recorded_at, :utc_datetime_usec, allow_nil?: false, public?: true

    attribute :machine_slug, :string, allow_nil?: false, public?: true
    attribute :chip, :string, allow_nil?: false, public?: true
    attribute :chip_family, :string, allow_nil?: false, public?: true
    attribute :ram_gib, :integer, allow_nil?: false, public?: true
    attribute :gpu_vram_gib, :integer, allow_nil?: true, public?: true
    attribute :os, :string, allow_nil?: false, public?: true
    attribute :os_version, :string, allow_nil?: true, public?: true
    attribute :arch, :string, allow_nil?: false, public?: true
    attribute :form_factor, :string, allow_nil?: true, public?: true

    attribute :model_id, :string, allow_nil?: false, public?: true
    attribute :model_display_name, :string, allow_nil?: false, public?: true
    attribute :model_maker, :string, allow_nil?: true, public?: true
    attribute :quantization, :string, allow_nil?: true, public?: true
    attribute :weights_sha256, :string, allow_nil?: true, public?: true
    attribute :adapter_name, :string, allow_nil?: true, public?: true
    attribute :draft_model, :string, allow_nil?: true, public?: true

    attribute :engine, :string, allow_nil?: false, public?: true
    attribute :engine_version, :string, allow_nil?: true, public?: true
    attribute :cloak_version, :string, allow_nil?: true, public?: true
    attribute :cloak_channel, :string, allow_nil?: true, public?: true
    attribute :setup_label, :string, allow_nil?: true, public?: true

    attribute :suite_id, :string, allow_nil?: false, public?: true
    attribute :suite_version, :string, allow_nil?: false, public?: true
    attribute :suite_digest_sha256, :string, allow_nil?: false, public?: true
    attribute :suite_category, :string, allow_nil?: false, public?: true
    attribute :suite_used_for, :string, allow_nil?: false, public?: true

    attribute :headline_value, :string, allow_nil?: false, public?: true
    attribute :headline_numeric, :float, allow_nil?: false, public?: true
    attribute :headline_unit, :string, allow_nil?: false, public?: true
    attribute :decode_tok_s, :float, allow_nil?: true, public?: true
    attribute :prefill_tok_s, :float, allow_nil?: true, public?: true
    attribute :ttft_ms, :integer, allow_nil?: true, public?: true
    attribute :peak_ram_gb, :float, allow_nil?: false, public?: true
    attribute :context_tokens, :integer, allow_nil?: true, public?: true
    attribute :duration_ms, :integer, allow_nil?: false, public?: true
    attribute :cases_ok, :integer, allow_nil?: true, public?: true
    attribute :cases_total, :integer, allow_nil?: true, public?: true
    attribute :tokens_used, :integer, allow_nil?: true, public?: true
    attribute :thermal_state, :string, allow_nil?: false, public?: true
    attribute :thinking_enabled, :boolean, allow_nil?: false, default: false, public?: true

    attribute :anonymous, :boolean, allow_nil?: false, default: true, public?: true
    attribute :attribution_handle, :string, allow_nil?: true, public?: true
    attribute :attribution_x_handle, :string, allow_nil?: true, public?: true
    attribute :attribution_source_url, :string, allow_nil?: true, public?: true

    timestamps()
  end

  identities do
    identity :unique_payload_sha256, [:payload_sha256]
  end

  @summary_fields [
    :id,
    :schema_version,
    :evidence_tier,
    :payload_sha256,
    :signer_key_id,
    :recorded_at,
    :machine_slug,
    :chip,
    :chip_family,
    :ram_gib,
    :gpu_vram_gib,
    :os,
    :os_version,
    :arch,
    :form_factor,
    :model_id,
    :model_display_name,
    :model_maker,
    :quantization,
    :weights_sha256,
    :adapter_name,
    :draft_model,
    :engine,
    :engine_version,
    :cloak_version,
    :cloak_channel,
    :setup_label,
    :suite_id,
    :suite_version,
    :suite_digest_sha256,
    :suite_category,
    :suite_used_for,
    :headline_value,
    :headline_numeric,
    :headline_unit,
    :decode_tok_s,
    :prefill_tok_s,
    :ttft_ms,
    :peak_ram_gb,
    :context_tokens,
    :duration_ms,
    :cases_ok,
    :cases_total,
    :tokens_used,
    :thermal_state,
    :thinking_enabled,
    :anonymous,
    :attribution_handle,
    :attribution_x_handle,
    :attribution_source_url,
    :inserted_at,
    :updated_at
  ]

  @max_recent_rows 2000

  actions do
    read :read do
      primary? true
      pagination keyset?: true, required?: false
    end

    read :list_recent do
      prepare build(
                select: @summary_fields,
                sort: [inserted_at: :desc],
                limit: @max_recent_rows
              )
    end

    create :record do
      primary? true
      accept @record_fields
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if always()
    end

    policy action(:record) do
      authorize_if always()
    end
  end

  code_interface do
    define :list_benchmark_submissions, action: :read
    define :list_recent_benchmark_submissions, action: :list_recent
    define :get_benchmark_submission, action: :read, get_by: [:id]
    define :get_benchmark_submission_by_sha256, action: :read, get_by: [:payload_sha256]
    define :record_benchmark_submission, action: :record
  end
end
