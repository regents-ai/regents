defmodule Regents.Techtree.Watchdog.Route do
  @moduledoc """
  One address on a host a person has claimed. In this slice a route is always a
  public address (`kind`); addresses behind a login wait for the gated part of
  Watchdog. A route is `:active`, `:paused` by its owner, or `:removed`. It can
  be `:active` only under a proven host, so a route under a host that is not yet
  proven cannot be tested.

  Only the person who added a route reads or changes it, enforced by policy on
  `human_account_id`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Watchdog,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Techtree.Watchdog.EnforceCap
  alias Regents.Techtree.Watchdog.Route.Attach

  postgres do
    table "watchdog_routes"
    schema("techtree_app")
    repo(Regents.Repo)

    references do
      reference(:host, on_delete: :delete)
    end
  end

  actions do
    defaults [:read]

    read :mine do
      prepare build(sort: [inserted_at: :asc])
    end

    read :for_account do
      argument :human_account_id, :integer, allow_nil?: false
      filter expr(human_account_id == ^arg(:human_account_id))
    end

    create :add do
      accept [:url]
      argument :host_id, :uuid, allow_nil?: false

      change Attach

      change {EnforceCap,
              resource: __MODULE__,
              limit: :max_routes_per_account,
              message: "You've reached the most addresses we keep for one account."}
    end

    update :pause do
      change set_attribute(:state, :paused)
    end

    update :resume do
      require_atomic? false
      change get_and_lock_for_update()
      validate attribute_equals(:state, :paused), before_action?: true
      change Regents.Techtree.Watchdog.Route.Resume
    end

    destroy :remove
  end

  policies do
    bypass action(:for_account) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    policy [action_type([:read, :update, :destroy]), actor_present()] do
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action(:add) do
      authorize_if actor_attribute_equals(:role, :human)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :url, :string, allow_nil?: false, public?: true, constraints: [max_length: 2048]

    attribute :kind, :atom,
      allow_nil?: false,
      default: :public,
      public?: true,
      constraints: [one_of: [:public]]

    attribute :state, :atom,
      allow_nil?: false,
      default: :active,
      public?: true,
      constraints: [one_of: [:active, :paused, :removed]]

    create_timestamp :inserted_at, public?: true
    update_timestamp :updated_at, public?: true
  end

  relationships do
    belongs_to :host, Regents.Techtree.Watchdog.Host do
      allow_nil? false
    end

    belongs_to :human_account, Regents.Account.Accounts.HumanAccount do
      allow_nil? false
      attribute_type :integer
    end
  end

  code_interface do
    define :get_route, action: :read, get_by: [:id]
    define :list_my_routes, action: :mine
    define :add_route, action: :add, args: [:host_id]
    define :pause_route, action: :pause
    define :resume_route, action: :resume
    define :remove_route, action: :remove
  end
end
