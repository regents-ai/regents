defmodule Regents.Keyfleet.Keys.InfluencerSubscriberKey do
  @moduledoc """
  Permanent, collision-free subscriber Key number (`token_id >= 2`) assigned to
  a wallet inside a public v2 Influencer (Leader) Fleet (`keyfleet_app.influencer_subscriber_keys`).

  `KeyfleetInfluencer.sol` tracks bonding-curve key balances (`keysOf(wallet)`)
  rather than ERC-721 token IDs. The fleet creator holds Genesis Key #1; every
  other subscribing wallet receives a unique monotonic Key number >= 2 enforced
  by database uniqueness constraints on both `(fleet_id, wallet)` and
  `(fleet_id, token_id)`.
  """
  use Ash.Resource,
    domain: Regents.Keyfleet.Keys,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @max_bigint 9_223_372_036_854_775_807

  postgres do
    table "influencer_subscriber_keys"
    schema("keyfleet_app")
    repo(Regents.Repo)

    references do
      reference(:fleet, on_delete: :delete)
    end

    check_constraints do
      check_constraint(:token_id, "influencer_subscriber_keys_token_id_ge_2",
        check: "token_id >= 2"
      )

      check_constraint(:wallet, "influencer_subscriber_keys_wallet_shape",
        check: "wallet ~ '^0x[0-9a-f]{40}$'"
      )
    end
  end

  actions do
    create :assign do
      accept [:fleet_id, :wallet, :token_id]
    end

    read :by_wallet do
      argument :fleet_id, :string, allow_nil?: false
      argument :wallet, :string, allow_nil?: false

      filter expr(fleet_id == ^arg(:fleet_id) and wallet == ^arg(:wallet))
      get? true
    end

    read :by_token do
      argument :fleet_id, :string, allow_nil?: false
      argument :token_id, :integer, allow_nil?: false

      filter expr(fleet_id == ^arg(:fleet_id) and token_id == ^arg(:token_id))
      get? true
    end
  end

  policies do
    policy action([:assign, :by_wallet, :by_token]) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :wallet, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/, trim?: false]

    attribute :token_id, :integer,
      allow_nil?: false,
      public?: true,
      constraints: [min: 2, max: @max_bigint]

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :fleet, Regents.Keyfleet.Fleets.Fleet do
      attribute_type :string
      allow_nil? false
      public? true
    end
  end

  identities do
    identity :unique_wallet, [:fleet_id, :wallet]
    identity :unique_token, [:fleet_id, :token_id]
  end

  code_interface do
    define :assign_influencer_subscriber_key, action: :assign

    define :influencer_subscriber_key_by_wallet,
      action: :by_wallet,
      args: [:fleet_id, :wallet],
      not_found_error?: false

    define :influencer_subscriber_key_by_token,
      action: :by_token,
      args: [:fleet_id, :token_id],
      not_found_error?: false
  end
end
