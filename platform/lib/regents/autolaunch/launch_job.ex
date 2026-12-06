defmodule Regents.Autolaunch.LaunchJob do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{Auction, TreasurySecurityReport}

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @short [min_length: 1, max_length: 100, trim?: true]
  @id_re ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
  @addr [max_length: 128, trim?: true]
  @evm [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]
  @accept ~w(job_id agent_id agent_name token_name token_symbol chain_id auction_id agent_safe_address auction_address token_address hook_address revenue_share_splitter_address treasury_address)a
  @upsert ~w(auction_id agent_safe_address auction_address token_address hook_address revenue_share_splitter_address treasury_address)a

  postgres do
    table "launch_jobs"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :read, primary?: true

    create :project_lab do
      accept @accept
      upsert? true
      upsert_identity :unique_job_id
      upsert_fields @upsert
    end
  end

  policies do
    policy action(:read), do: authorize_if(always())
    policy action(:project_lab), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id, public?: false

    attribute :job_id, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 128, trim?: false, match: @id_re]

    attribute :status, :string, select_by_default?: false, constraints: @short
    attribute :step, :string, select_by_default?: false, constraints: @short

    attribute :agent_id, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 128, trim?: true]

    attribute :agent_name, :string, public?: true, constraints: [max_length: 160, trim?: true]
    attribute :token_name, :string, allow_nil?: false, public?: true, constraints: @short

    attribute :token_symbol, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 16, match: ~r/\A[A-Z0-9]+\z/]

    attribute :chain_id, :integer, allow_nil?: false, public?: true, constraints: [min: 1]
    attribute :agent_safe_address, :string, public?: true, constraints: @addr
    attribute :auction_address, :string, public?: true, constraints: @addr
    attribute :token_address, :string, public?: true, constraints: @addr
    attribute :hook_address, :string, public?: true, constraints: @addr
    attribute :revenue_share_splitter_address, :string, public?: true, constraints: @addr
    attribute :treasury_address, :string, public?: true, constraints: @evm
    attribute :started_at, :utc_datetime_usec, select_by_default?: false
    attribute :finished_at, :utc_datetime_usec, select_by_default?: false
    timestamps()
  end

  relationships do
    belongs_to :auction, Auction, attribute_public?: true
    belongs_to :treasury_security_report, TreasurySecurityReport, attribute_public?: true
  end

  identities do
    identity :unique_job_id, [:job_id]
  end
end
