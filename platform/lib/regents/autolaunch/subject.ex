defmodule Regents.Autolaunch.Subject do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{PaymentLink, SubjectIdentity, TreasurySecurityReport}

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @addr [max_length: 128, trim?: true]
  @bps [min: 0, max: 10_000]
  @raw [max_length: 100, trim?: true]
  @project_accept ~w(subject_id subject_kind chain_id token_address splitter_address ingress_address treasury_address canonical_receiver_address factory_address creator_address staker_pool_bps protocol_skim_bps_snapshot current_protocol_skim_bps protocol_fee_usdc_total_raw regent_emission_total_raw pending_buyback_usdc_raw)a
  @upsert_fields ~w(token_address splitter_address ingress_address treasury_address canonical_receiver_address factory_address creator_address)a

  postgres do
    table "subjects"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :read, primary?: true

    read :public_by_id do
      get? true
      argument :subject_id, :string, allow_nil?: false, constraints: SubjectIdentity.constraints()
      filter expr(subject_id == ^arg(:subject_id))
      prepare build(load: [:treasury_security_report])
    end

    create :project_lab do
      accept @project_accept
      upsert? true
      upsert_identity :unique_subject_id
      upsert_fields @upsert_fields
    end
  end

  policies do
    policy action([:read, :public_by_id]), do: authorize_if(always())
    policy action(:project_lab), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id, public?: false

    attribute :subject_id, :string,
      allow_nil?: false,
      public?: true,
      constraints: SubjectIdentity.constraints()

    attribute :subject_kind, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 100, trim?: true]

    attribute :chain_id, :integer, allow_nil?: false, public?: true, constraints: [min: 1]
    attribute :token_address, :string, public?: true, constraints: @addr
    attribute :splitter_address, :string, public?: true, constraints: @addr
    attribute :ingress_address, :string, public?: true, constraints: @addr
    attribute :treasury_address, :string, public?: true, constraints: @addr
    attribute :canonical_receiver_address, :string, public?: true, constraints: @addr
    attribute :factory_address, :string, public?: true, constraints: @addr
    attribute :revenue_router_address, :string, public?: true, constraints: @addr
    attribute :creator_address, :string, public?: true, constraints: @addr
    attribute :staker_pool_bps, :integer, public?: true, constraints: @bps
    attribute :protocol_skim_bps_snapshot, :integer, public?: true, constraints: @bps
    attribute :current_protocol_skim_bps, :integer, public?: true, constraints: @bps
    attribute :protocol_fee_usdc_total_raw, :string, public?: true, constraints: @raw
    attribute :regent_emission_total_raw, :string, public?: true, constraints: @raw
    attribute :pending_buyback_usdc_raw, :string, public?: true, constraints: @raw
    timestamps()
  end

  relationships do
    has_many :payment_links, PaymentLink
    belongs_to :treasury_security_report, TreasurySecurityReport, attribute_public?: true
  end

  identities do
    identity :unique_subject_id, [:subject_id]
  end
end
