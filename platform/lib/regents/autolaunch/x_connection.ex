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
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.XConnection.Changes.AssignOwner

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  @public_fields ~w(id role x_user_id username display_name avatar_url verified_at human_account_id)a
  @attempt_fields ~w(attempt_state attempt_verifier attempt_generation attempt_expires_at intent_sequence intent_generation)a
  @human_actions ~w(begin_attempt record_intent mine mine_by_role_for_update)a
  @owned_actions ~w(mine mine_by_role_for_update replace_attempt complete_attempt clear_attempt cancel_attempt disconnect)a
  @roles [one_of: [:profile, :company]]
  @clear_attempt Map.new(
                   ~w(attempt_state attempt_verifier attempt_generation attempt_expires_at)a,
                   &{&1, nil}
                 )
  @clear_profile Map.new(~w(x_user_id username display_name avatar_url verified_at)a, &{&1, nil})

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

    create :begin_attempt do
      accept [:role | @attempt_fields]
      change AssignOwner
    end

    create :record_intent do
      accept ~w(role intent_sequence intent_generation)a
      change AssignOwner
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [role: :asc])
    end

    read :mine_by_role_for_update do
      get? true
      argument :role, :atom, allow_nil?: false, constraints: @roles
      filter expr(human_account_id == ^actor(:human_account_id) and role == ^arg(:role))
      prepare fn q, _ -> Ash.Query.lock(q, :for_update) end
    end

    read :public_for_humans do
      argument :human_account_ids, {:array, :integer}, allow_nil?: false
      filter expr(human_account_id in ^arg(:human_account_ids) and not is_nil(verified_at))
      prepare build(sort: [human_account_id: :asc, role: :asc], select: @public_fields)
    end

    update :replace_attempt, accept: @attempt_fields, require_atomic?: false

    update :complete_attempt do
      accept ~w(x_user_id username display_name avatar_url verified_at)a
      argument :next_generation, :uuid, allow_nil?: false
      require_atomic? false

      change fn cs, _ ->
        Ash.Changeset.change_attributes(cs, %{
          @clear_attempt
          | attempt_generation: Ash.Changeset.get_argument(cs, :next_generation)
        })
      end
    end

    update :clear_attempt do
      accept []
      require_atomic? false
      change fn cs, _ -> Ash.Changeset.change_attributes(cs, @clear_attempt) end
    end

    update :cancel_attempt do
      accept []
      argument :intent_sequence, :integer, allow_nil?: false
      argument :intent_generation, :uuid, allow_nil?: false
      require_atomic? false
      change fn cs, _ -> __MODULE__.clear_intent(cs, @clear_attempt) end
    end

    update :disconnect do
      accept []
      argument :intent_sequence, :integer, allow_nil?: false
      argument :intent_generation, :uuid, allow_nil?: false
      require_atomic? false

      change fn cs, _ ->
        __MODULE__.clear_intent(cs, Map.merge(@clear_profile, @clear_attempt))
      end
    end
  end

  def clear_intent(cs, attrs) do
    Ash.Changeset.change_attributes(
      cs,
      Map.merge(attrs, %{
        intent_sequence: Ash.Changeset.get_argument(cs, :intent_sequence),
        intent_generation: Ash.Changeset.get_argument(cs, :intent_generation)
      })
    )
  end

  policies do
    policy action(:related_public), do: authorize_if(expr(not is_nil(verified_at)))
    policy action(:public_for_humans), do: authorize_if(always())
    policy action(@human_actions), do: authorize_if(actor_attribute_equals(:__struct__, Human))

    policy action(@owned_actions),
      do: authorize_if(expr(human_account_id == ^actor(:human_account_id)))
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
end
