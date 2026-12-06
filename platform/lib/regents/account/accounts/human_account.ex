defmodule Regents.Account.Accounts.HumanAccount do
  use Ash.Resource,
    domain: Regents.Account.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "platform_human_users"
    schema("regent_names")
    repo(Regents.Repo)
    migrate?(false)
  end

  actions do
    read :by_privy_did do
      get? true
      argument :privy_did, :string, allow_nil?: false
      filter expr(privy_user_id == ^arg(:privy_did))
    end

    read :read_self do
      get? true
      argument :id, :integer, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare build(load: [:display_name, :ens_name, :ens_avatar_url, :ens_identity])
    end

    read :points_account do
      get? true
      argument :id, :integer, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    # The accounts made before a moment, such as the time the Points start run reads them,
    # by their id alone.
    read :created_before do
      argument :at, :utc_datetime_usec, allow_nil?: false
      filter expr(created_at < ^arg(:at))
      prepare build(select: [:id])
    end

    read :by_privy_dids do
      description """
      The accounts signed in with any of these Privy ids. At most 100 ids may be
      asked for in one read; an id with no account here answers nothing.
      """

      argument :privy_dids, {:array, :string}, allow_nil?: false, constraints: [max_length: 100]
      filter expr(privy_user_id in ^arg(:privy_dids))
    end

    read :by_ids do
      argument :ids, {:array, :integer}, allow_nil?: false, constraints: [max_length: 100]
      filter expr(id in ^arg(:ids))
    end

    read :holding_wallets do
      description """
      The accounts linking any of these wallets, compared in any case on either
      side. At most 100 wallets may be asked for in one read; the accounts
      answered are not capped, as one wallet can be linked by more than one account.
      """

      argument :wallets, {:array, :string}, allow_nil?: false, constraints: [max_length: 100]

      prepare fn query, _context ->
                wallets = Enum.map(query.arguments.wallets, &String.downcase/1)
                Ash.Query.set_argument(query, :wallets, wallets)
              end,
              only_when_valid?: true

      filter expr(
               fragment(
                 "lower(?) = ANY(?) OR EXISTS (SELECT 1 FROM unnest(?) AS linked(wallet) WHERE lower(linked.wallet) = ANY(?))",
                 wallet_address,
                 ^arg(:wallets),
                 wallet_addresses,
                 ^arg(:wallets)
               )
             )
    end

    # Names the account inside `EnsIdentity`'s write condition, which sees that
    # an answer was read for the wallet the account signs with now. No caller
    # reads through it: its policy forbids every actor.
    read :ens_identity_owner do
      public? false
    end

    # The one wallet a public Regent page shows: the id and that wallet only, the
    # two columns the read-only venue's login may read.
    read :public_profile_source do
      public? false
      get? true
      argument :id, :integer, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare build(select: [:id, :wallet_address])
    end

    create :register_verified do
      accept []
      argument :privy_did, :string, allow_nil?: false
      argument :wallet_address, :string
      argument :wallet_addresses, {:array, :string}
      change set_attribute(:privy_user_id, arg(:privy_did))
      change set_attribute(:wallet_address, arg(:wallet_address))
      change set_attribute(:wallet_addresses, arg(:wallet_addresses))
      upsert? true
      upsert_identity :unique_privy_user_id
      # A sign-in to an existing account writes nothing to it, and the account
      # comes back marked as skipped.
      upsert_condition expr(false)
      return_skipped_upsert? true

      emit Regents.Account.Accounts.Signals, :account_registered,
        dynamic?: true,
        description: "Only when the sign-in inserted the account."

      change Regents.Account.Accounts.HumanAccount.AnnounceRegistration
    end

    # The sign-in answers with the account's menu, which shows its name.
    update :refresh_verified do
      accept []
      require_atomic? false
      argument :wallet_address, :string
      argument :wallet_addresses, {:array, :string}
      change Regents.Account.Accounts.Changes.RefreshWalletEvidence
      change load([:display_name])
    end
  end

  policies do
    policy actor_attribute_equals(:role, :agent) do
      forbid_unless {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if expr(privy_user_id == ^actor(:privy_user_id))
    end

    policy action([
             :by_privy_did,
             :register_verified,
             :refresh_verified,
             :public_profile_source,
             :points_account,
             :created_before,
             :by_privy_dids,
             :by_ids,
             :holding_wallets
           ]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    policy action(:ens_identity_owner) do
      forbid_if always()
    end

    policy action(:read_self) do
      authorize_if expr(id == ^actor(:human_account_id))
    end
  end

  identities do
    identity :unique_privy_user_id, [:privy_user_id]
    identity :unique_world_human_id, [:world_human_id]
  end

  attributes do
    integer_primary_key :id
    attribute :privy_user_id, :string, allow_nil?: false, sensitive?: true
    attribute :wallet_address, :string, sensitive?: true
    attribute :wallet_addresses, {:array, :string}, default: [], sensitive?: true
    attribute :world_human_id, :string, sensitive?: true
    attribute :world_verified_at, :utc_datetime
    attribute :avatar, :map
    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    has_one :ens_identity, Regents.Account.Accounts.EnsIdentity do
      destination_attribute :human_account_id
    end
  end

  calculations do
    # The name set in the person's shared Regent profile.
    calculate :display_name, :string, {RegentIdentity.ProfileName, otp_app: :regents},
      public?: true

    # What Ethereum mainnet says about this account's wallet, flattened onto the
    # account so one display shape serves every identity a page renders. Only
    # an answer read for the wallet the account signs with now counts.
    calculate :ens_name,
              :string,
              expr(if ens_identity.wallet_address == wallet_address, do: ens_identity.ens_name)

    calculate :ens_avatar_url,
              :string,
              expr(
                if ens_identity.wallet_address == wallet_address,
                  do: ens_identity.ens_avatar_url
              )
  end

  code_interface do
    define :get_by_privy_did,
      action: :by_privy_did,
      args: [:privy_did],
      not_found_error?: false

    define :get_human_account, action: :read_self, args: [:id]
    define :points_account, action: :points_account, args: [:id]
    define :accounts_created_before, action: :created_before, args: [:at]
    define :accounts_by_privy_dids, action: :by_privy_dids, args: [:privy_dids]
    define :accounts_by_ids, action: :by_ids, args: [:ids]
    define :accounts_holding_wallets, action: :holding_wallets, args: [:wallets]

    define :get_public_profile_source,
      action: :public_profile_source,
      args: [:id],
      not_found_error?: false

    define :register_verified,
      action: :register_verified,
      args: [:privy_did, :wallet_address, :wallet_addresses]

    define :refresh_verified,
      action: :refresh_verified,
      args: [:wallet_address, :wallet_addresses]
  end
end
