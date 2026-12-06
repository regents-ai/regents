defmodule Regents.Patchbay.Offers.PoolMember do
  @moduledoc """
  One advertiser wallet on a pool's membership list
  (`Regents.Patchbay.Offers.Pool`). Adding a wallet already there leaves it as it is.
  Only a moderator reads, adds or removes members; Patchbay's own serving
  reads them as the system.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Patchbay.Offers,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  @address ~r/\A0x[0-9a-f]{40}\z/

  postgres do
    table("agent_offer_pool_members")
    schema("patchbay_app")
    repo(Regents.Repo)

    references do
      reference(:pool, on_delete: :delete)
    end
  end

  pub_sub do
    module(Phoenix.PubSub)
    name(Regents.PubSub)
    filter(&(!Ash.Resource.get_metadata(&1.data, :upsert_skipped)))
    publish_all(:create, ["offers"], transform: fn _notification -> :offers_changed end)
    publish_all(:destroy, ["offers"], transform: fn _notification -> :offers_changed end)
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:wallet, :string, allow_nil?: false, public?: true, constraints: [match: @address])
    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to :pool, Regents.Patchbay.Offers.Pool do
      allow_nil?(false)
      public?(true)
    end
  end

  identities do
    identity(:unique_member, [:pool_id, :wallet])
  end

  actions do
    defaults([:read, :destroy])

    create :add do
      accept([:pool_id, :wallet])
      upsert?(true)
      upsert_identity(:unique_member)
      upsert_fields([])
      upsert_condition(expr(false))
      return_skipped_upsert?(true)
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if(actor_attribute_equals(:role, :system))
      authorize_if(Regents.Patchbay.Checks.Moderator)
    end

    policy action_type([:create, :destroy]) do
      authorize_if(Regents.Patchbay.Checks.Moderator)
    end
  end

  code_interface do
    define(:add_pool_member, action: :add, args: [:pool_id, :wallet])
    define(:remove_pool_member, action: :destroy)
    define(:get_pool_member, action: :read, get_by: [:id])
  end
end
