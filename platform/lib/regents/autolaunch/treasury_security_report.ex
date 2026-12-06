defmodule Regents.Autolaunch.TreasurySecurityReport do
  @moduledoc false
  alias Regents.Account.Actors.System

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @classifications ~w(supported_safe safe_1_of_1 eoa delegated_eoa unknown_contract split unsupported)a
  @hash [min_length: 66, max_length: 66, match: ~r/\A0x[0-9a-f]{64}\z/]
  @addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-f]{40}\z/]
  @derived_fields ~w(address chain_id classification safe_version safe_singleton owner_addresses owner_count threshold modules guard fallback_handler configuration_fingerprint source_block_number source_block_hash observed_at verification_state verification_reason usdc_evidence regent_evidence outbound_evidence)a

  postgres do
    table "treasury_security_reports"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:address, :source_block_number])
    end
  end

  actions do
    read :read, primary?: true

    read :for_address do
      argument :address, :string, allow_nil?: false
      filter expr(address == ^arg(:address))
      prepare build(sort: [source_block_number: :desc, inserted_at: :desc, id: :desc])
    end

    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    create :record_observation, accept: @derived_fields
  end

  policies do
    policy action([:read, :for_address, :by_id]), do: authorize_if(always())

    policy action(:record_observation),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :address, :string, allow_nil?: false, public?: true, constraints: @addr
    attribute :chain_id, :integer, allow_nil?: false, public?: true, constraints: [min: 1]

    attribute :classification, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: @classifications]

    attribute :safe_version, :string, public?: true
    attribute :safe_singleton, :string, public?: true
    attribute :owner_addresses, {:array, :string}, allow_nil?: false, public?: true, default: []

    attribute :owner_count, :integer,
      allow_nil?: false,
      public?: true,
      default: 0,
      constraints: [min: 0]

    attribute :threshold, :integer, public?: true, constraints: [min: 0]
    attribute :modules, {:array, :string}, allow_nil?: false, public?: true, default: []
    attribute :guard, :string, public?: true
    attribute :fallback_handler, :string, public?: true

    attribute :configuration_fingerprint, :string,
      allow_nil?: false,
      public?: true,
      constraints: @hash

    attribute :source_block_number, :integer,
      allow_nil?: false,
      public?: true,
      constraints: [min: 0]

    attribute :source_block_hash, :string, allow_nil?: false, public?: true, constraints: @hash
    attribute :observed_at, :utc_datetime_usec, allow_nil?: false, public?: true

    attribute :verification_state, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:verified, :unverified]]

    attribute :verification_reason, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 100]

    attribute :usdc_evidence, :map, public?: true
    attribute :regent_evidence, :map, public?: true
    attribute :outbound_evidence, :map, public?: true

    attribute :downgrade_state, :atom,
      allow_nil?: false,
      select_by_default?: false,
      default: :none,
      constraints: [one_of: [:none, :downgraded]]

    attribute :prior_verified_fingerprint, :string, select_by_default?: false, constraints: @hash
    timestamps()
  end

  code_interface do
    define :list_treasury_security_reports,
      action: :for_address,
      args: [:address],
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_treasury_security_report,
      action: :by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
