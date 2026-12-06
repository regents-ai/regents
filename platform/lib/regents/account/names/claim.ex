defmodule Regents.Account.Names.Claim do
  @moduledoc """
  All 23 columns of the retained claim table. Storage is imported independently
  into regent_names; this resource never generates or replays legacy migrations.
  Ownership is filtered in Ash from verified wallet evidence, never account IDs:
  the wallets a fresh Privy pair carries, or the wallets the site's own sign-in
  verified for the signed-in person.

  A new claim is a record on this site and nothing else: it names no
  transaction because none is sent.
  """
  use Ash.Resource,
    # The sole read intentionally orders historical evidence for cursor pagination.
    primary_read_warning?: false,
    domain: Regents.Account.Names,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    repo(Regents.Repo)
    schema("regent_names")
    table "basenames_mints"
    migrate?(false)
    identity_index_names(node: "basenames_mints_node_unique")
  end

  attributes do
    attribute :id, :integer, primary_key?: true, allow_nil?: false, generated?: true
    attribute :parent_node, :string, allow_nil?: false
    attribute :parent_name, :string, allow_nil?: false
    attribute :label, :string, allow_nil?: false
    attribute :fqdn, :string, allow_nil?: false
    attribute :node, :string, allow_nil?: false
    attribute :ens_fqdn, :string
    attribute :ens_node, :string
    attribute :owner_address, :string, allow_nil?: false, sensitive?: true
    attribute :tx_hash, :string
    attribute :ens_tx_hash, :string
    attribute :ens_assigned_at, :utc_datetime_usec
    attribute :payment_tx_hash, :string, sensitive?: true
    attribute :payment_chain_id, :integer, sensitive?: true
    attribute :price_wei, :integer, sensitive?: true
    attribute :is_free, :boolean, allow_nil?: false, sensitive?: true
    attribute :is_in_use, :boolean, allow_nil?: false, sensitive?: true
    attribute :created_at, :utc_datetime_usec, allow_nil?: false
    attribute :claim_status, :string, allow_nil?: false
    attribute :upgrade_tx_hash, :string
    attribute :upgraded_at, :naive_datetime
    attribute :formation_agent_slug, :string, sensitive?: true
    attribute :attached_agent_slug, :string, sensitive?: true
  end

  identities do
    identity :node, [:node], message: "is already claimed"
  end

  actions do
    # One free claim: the name is recorded for the wallet whose free claim pays
    # for it, and that free claim is spent, together or not at all.
    create :claim_free do
      accept []
      argument :label, :string, allow_nil?: false
      validate Regents.Account.Names.Validations.LabelRules
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change Regents.Account.Names.Changes.ClaimFree
    end

    read :mine do
      primary? true
      prepare build(sort: [id: :asc])

      pagination do
        required? true
        keyset? true
        default_limit 50
        max_page_size 50
      end
    end

    # Whether a label is taken is answered yes or no; the row itself, whoever
    # holds it, never leaves this action.
    read :holding_label do
      argument :label, :string, allow_nil?: false
      filter expr(string_downcase(label) == string_downcase(^arg(:label)))
      prepare build(select: [:id], limit: 1)
    end
  end

  field_policies do
    private_fields :include

    # Only the primary key is needed for existence. Even a caller requesting
    # additional fields on this read cannot see another person's claim.
    field_policy :* do
      forbid_if action(:holding_label)
      authorize_if always()
    end
  end

  policies do
    policy action(:mine) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if Regents.Account.Names.VerifiedOwner
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action(:mine) do
      authorize_if expr(fragment("lower(?)", owner_address) in ^actor(:wallet_addresses))
    end

    policy action([:holding_label, :claim_free]) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end
  end

  code_interface do
    define :list_my_claims, action: :mine
    define :claim_free_name, action: :claim_free, args: [:label]
  end
end
