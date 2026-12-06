defmodule Regents.Account.Names.Allowance do
  @moduledoc """
  The free claims a wallet was granted at the snapshot, and how many it has
  used. Storage is imported independently into regent_names; this resource
  never generates or replays migrations. Its one write spends a single free
  claim, and only while one is left. Ownership is the site's own sign-in: a
  wallet that sign-in verified for the signed-in person.
  """
  use Ash.Resource,
    domain: Regents.Account.Names,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    repo(Regents.Repo)
    schema("regent_names")
    table "basenames_mint_allowances"
    migrate?(false)
  end

  attributes do
    attribute :parent_node, :string, primary_key?: true, allow_nil?: false
    attribute :address, :string, primary_key?: true, allow_nil?: false, sensitive?: true
    attribute :parent_name, :string, allow_nil?: false
    attribute :snapshot_block_number, :integer, allow_nil?: false
    attribute :snapshot_total, :integer, allow_nil?: false, sensitive?: true
    attribute :free_mints_used, :integer, allow_nil?: false, sensitive?: true
    attribute :created_at, :utc_datetime_usec, allow_nil?: false
    attribute :updated_at, :utc_datetime_usec, allow_nil?: false
  end

  actions do
    read :mine do
      primary? true
    end

    # Spends one free claim in a single statement, so two claims racing for a
    # wallet's last one cannot both succeed: the loser's update is refused.
    update :use_free_claim do
      accept []
      # The pairing hook needs a transaction; the balance check and increment
      # stay in the UPDATE itself, even when a competing claim spent the last one.
      require_atomic? false
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      validate Regents.Account.Names.Validations.FreeClaimLeft, always_atomic?: true
      change atomic_update(:free_mints_used, expr(free_mints_used + 1))
      change atomic_update(:updated_at, expr(now()))
    end
  end

  policies do
    policy action([:mine, :use_free_claim]) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:mine, :use_free_claim]) do
      authorize_if expr(fragment("lower(?)", address) in ^actor(:wallet_addresses))
    end
  end

  code_interface do
    define :list_my_allowances, action: :mine
    define :use_free_claim, action: :use_free_claim
  end
end
