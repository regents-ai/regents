defmodule Regents.Techtree.PostMath.ProofBundle do
  @moduledoc """
  A signed bundle admitted by the public registry. Only the bundle itself is
  accepted. The verifier supplies its identity, signer and searchable summary.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.PostMath,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "formal_proof_bundles"
    schema("techtree_app")
    repo(Regents.Repo)
  end

  actions do
    defaults [:read]

    read :list do
      prepare build(deselect: [:bundle], sort: [registered_at: :desc], limit: 200)
    end

    create :submit do
      accept [:bundle]
      change Regents.Techtree.PostMath.ProofBundle.Verify

      upsert? true
      upsert_identity :unique_report_digest
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if always()
    end

    policy action(:submit) do
      authorize_if always()
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :report_digest, :string, allow_nil?: false, public?: true
    attribute :request_digest, :string, allow_nil?: false, public?: true
    attribute :schema_version, :string, allow_nil?: false, public?: true
    attribute :report_kind, :string, allow_nil?: false, public?: true
    attribute :prover, :string, public?: true
    attribute :signer_algorithm, :string, allow_nil?: false, public?: true
    attribute :signer_key_id, :string, allow_nil?: false, public?: true
    attribute :post_quantum_signed, :boolean, allow_nil?: false, public?: true
    attribute :attestation, :string, allow_nil?: false, public?: true
    attribute :summary, :map, allow_nil?: false, public?: true
    attribute :bundle, :map, allow_nil?: false, public?: true
    create_timestamp :registered_at, type: :utc_datetime_usec, public?: true
  end

  identities do
    identity :unique_report_digest, [:report_digest]
  end

  code_interface do
    define :submit_bundle, action: :submit, args: [:bundle]
    define :list_bundles, action: :list
    define :get_bundle, action: :read, get_by: :report_digest, not_found_error?: false
  end
end
