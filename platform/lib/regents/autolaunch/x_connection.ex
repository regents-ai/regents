defmodule Regents.Autolaunch.XConnection.Changes.AssignOwner do
  @moduledoc false
  use Ash.Resource.Change

  alias Regents.Account.Actors.Human

  @impl true
  def change(cs, _, %{actor: %Human{human_account_id: id}}) when is_integer(id),
    do: Ash.Changeset.force_change_attribute(cs, :human_account_id, id)

  def change(cs, _, _), do: Ash.Changeset.add_error(cs, message: "verified account required")
end

defmodule Regents.Autolaunch.XConnection do
  @moduledoc false

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  @public_fields [
    :id,
    :role,
    :x_user_id,
    :username,
    :display_name,
    :avatar_url,
    :verified_at,
    :human_account_id
  ]

  postgres do
    table "x_connections"
    schema("autolaunch_app")
    repo(Regents.Repo)

    references do
      reference(:human_account, on_delete: :delete)
    end
  end

  actions do
    read :related_public, primary?: true, prepare: build(select: @public_fields)

    create :begin_attempt do
      accept [
        :role,
        :attempt_state,
        :attempt_verifier,
        :attempt_generation,
        :attempt_expires_at,
        :intent_sequence,
        :intent_generation
      ]

      change Regents.Autolaunch.XConnection.Changes.AssignOwner
    end

    create :record_intent do
      accept [:role, :intent_sequence, :intent_generation]
      change Regents.Autolaunch.XConnection.Changes.AssignOwner
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [role: :asc])
    end

    read :mine_by_role do
      get? true
      argument :role, :atom, allow_nil?: false, constraints: [one_of: [:profile, :company]]
      filter expr(human_account_id == ^actor(:human_account_id) and role == ^arg(:role))
    end

    read :mine_by_role_for_update do
      get? true
      argument :role, :atom, allow_nil?: false, constraints: [one_of: [:profile, :company]]
      filter expr(human_account_id == ^actor(:human_account_id) and role == ^arg(:role))
      prepare fn q, _ -> Ash.Query.lock(q, :for_update) end
    end

    read :public_for_humans do
      argument :human_account_ids, {:array, :integer}, allow_nil?: false
      filter expr(human_account_id in ^arg(:human_account_ids) and not is_nil(verified_at))
      prepare build(sort: [human_account_id: :asc, role: :asc], select: @public_fields)
    end

    read :connected_profile do
      get? true
      argument :x_user_id, :string, allow_nil?: false
      filter expr(role == :profile and x_user_id == ^arg(:x_user_id) and not is_nil(verified_at))
      prepare build(sort: [verified_at: :asc, id: :asc], limit: 1)
    end

    read :profiles_connected_before do
      argument :at, :utc_datetime_usec, allow_nil?: false
      filter expr(role == :profile and not is_nil(x_user_id) and verified_at < ^arg(:at))

      prepare build(
                sort: [verified_at: :asc, id: :asc],
                select: [:x_user_id, :human_account_id, :verified_at]
              )
    end

    update :replace_attempt do
      accept [
        :attempt_state,
        :attempt_verifier,
        :attempt_generation,
        :attempt_expires_at,
        :intent_sequence,
        :intent_generation
      ]

      require_atomic? false
    end

    update :complete_attempt do
      accept [:x_user_id, :username, :display_name, :avatar_url, :verified_at]
      argument :next_generation, :uuid, allow_nil?: false
      require_atomic? false
      change set_attribute(:attempt_state, nil)
      change set_attribute(:attempt_verifier, nil)
      change set_attribute(:attempt_generation, arg(:next_generation))
      change set_attribute(:attempt_expires_at, nil)
    end

    update :clear_attempt do
      accept []
      require_atomic? false
      change set_attribute(:attempt_state, nil)
      change set_attribute(:attempt_verifier, nil)
      change set_attribute(:attempt_generation, nil)
      change set_attribute(:attempt_expires_at, nil)
    end

    update :cancel_attempt do
      accept []
      argument :intent_sequence, :integer, allow_nil?: false
      argument :intent_generation, :uuid, allow_nil?: false
      require_atomic? false
      change set_attribute(:attempt_state, nil)
      change set_attribute(:attempt_verifier, nil)
      change set_attribute(:attempt_generation, nil)
      change set_attribute(:attempt_expires_at, nil)
      change set_attribute(:intent_sequence, arg(:intent_sequence))
      change set_attribute(:intent_generation, arg(:intent_generation))
    end

    update :disconnect do
      accept []
      argument :intent_sequence, :integer, allow_nil?: false
      argument :intent_generation, :uuid, allow_nil?: false
      require_atomic? false
      change set_attribute(:x_user_id, nil)
      change set_attribute(:username, nil)
      change set_attribute(:display_name, nil)
      change set_attribute(:avatar_url, nil)
      change set_attribute(:verified_at, nil)
      change set_attribute(:attempt_state, nil)
      change set_attribute(:attempt_verifier, nil)
      change set_attribute(:attempt_generation, nil)
      change set_attribute(:attempt_expires_at, nil)
      change set_attribute(:intent_sequence, arg(:intent_sequence))
      change set_attribute(:intent_generation, arg(:intent_generation))
    end
  end

  policies do
    policy action(:related_public), do: authorize_if(expr(not is_nil(verified_at)))
    policy action(:public_for_humans), do: authorize_if(always())

    policy action([:connected_profile, :profiles_connected_before]),
      do: authorize_if(actor_attribute_equals(:__struct__, Regents.Account.Actors.System))

    policy action([
             :begin_attempt,
             :record_intent,
             :mine,
             :mine_by_role,
             :mine_by_role_for_update
           ]),
           do: authorize_if(actor_attribute_equals(:__struct__, Regents.Account.Actors.Human))

    policy action([
             :mine,
             :mine_by_role,
             :mine_by_role_for_update,
             :replace_attempt,
             :complete_attempt,
             :clear_attempt,
             :cancel_attempt,
             :disconnect
           ]),
           do: authorize_if(expr(human_account_id == ^actor(:human_account_id)))
  end

  attributes do
    uuid_primary_key :id

    attribute :role, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:profile, :company]]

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
    belongs_to :human_account, Regents.Account.Accounts.HumanAccount,
      allow_nil?: false,
      attribute_type: :integer
  end

  identities do
    identity :one_role_per_human, [:human_account_id, :role]
  end
end
