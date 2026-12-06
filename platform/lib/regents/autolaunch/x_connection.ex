defmodule Regents.Autolaunch.XConnection do
  @moduledoc false
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Account.Actors.Human

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  @public_fields ~w(id role x_user_id username display_name avatar_url verified_at human_account_id)a
  @roles [one_of: [:profile, :company]]

  postgres do
    table "x_connections"
    schema("autolaunch_app")
    repo(Regents.Repo)

    references do
      reference(:human_account, on_delete: :delete)
    end
  end

  actions do
    read :related_public, primary?: true, do: prepare(build(select: @public_fields))

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [role: :asc])
    end

    read :public_for_humans do
      argument :human_account_ids, {:array, :integer}, allow_nil?: false
      filter expr(human_account_id in ^arg(:human_account_ids) and not is_nil(verified_at))
      prepare build(sort: [human_account_id: :asc, role: :asc], select: @public_fields)
    end
  end

  policies do
    policy action(:related_public), do: authorize_if(expr(not is_nil(verified_at)))
    policy action(:public_for_humans), do: authorize_if(always())

    policy action(:mine) do
      forbid_unless actor_attribute_equals(:__struct__, Human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :role, :atom, allow_nil?: false, public?: true, constraints: @roles
    attribute :x_user_id, :string, public?: true, constraints: [max_length: 64, trim?: true]
    attribute :username, :string, public?: true, constraints: [max_length: 64, trim?: true]
    attribute :display_name, :string, public?: true, constraints: [max_length: 100, trim?: true]
    attribute :avatar_url, :string, public?: true, constraints: [max_length: 500, trim?: true]
    attribute :verified_at, :utc_datetime_usec, public?: true
    attribute :attempt_state, :string, sensitive?: true, constraints: [max_length: 512]
    attribute :attempt_verifier, :string, sensitive?: true, constraints: [max_length: 512]
    attribute :attempt_generation, :uuid, sensitive?: true
    attribute :attempt_expires_at, :utc_datetime_usec, sensitive?: true
    attribute :intent_sequence, :integer, sensitive?: true
    attribute :intent_generation, :uuid, sensitive?: true
    timestamps()
  end

  relationships do
    belongs_to :human_account, HumanAccount, allow_nil?: false, attribute_type: :integer
  end

  identities do
    identity :one_role_per_human, [:human_account_id, :role]
  end

  code_interface do
    define :list_my_x_connections,
      action: :mine,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
