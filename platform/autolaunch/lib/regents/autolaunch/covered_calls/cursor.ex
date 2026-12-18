defmodule Regents.Autolaunch.CoveredCalls.Cursor do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.CoveredCalls,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @address [match: ~r/\A0x[0-9a-f]{40}\z/]
  @hash [match: ~r/\A0x[0-9a-f]{64}\z/]
  @advance ~w(next_block head_block head_block_hash observed_at)a

  postgres do
    table "covered_call_cursors"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    defaults [:read]

    create :open do
      accept [:chain_id, :contract, :next_block]
      upsert? true
      upsert_identity :contract
      upsert_fields []
      return_skipped_upsert? true
      upsert_condition expr(false)
    end

    update :advance do
      accept @advance
      require_attributes @advance
      argument :from, :integer, allow_nil?: false
      validate Regents.Autolaunch.CoveredCalls.CursorUnmoved
    end
  end

  policies do
    policy action(~w(read open advance)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :contract, :string, allow_nil?: false, constraints: @address
    attribute :next_block, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :head_block, :integer, constraints: [min: 0]
    attribute :head_block_hash, :string, constraints: @hash
    attribute :observed_at, :utc_datetime_usec
  end

  identities do
    identity :contract, [:chain_id, :contract]
  end

  code_interface do
    define :covered_call_cursor,
      action: :read,
      get_by: [:chain_id, :contract],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :open_covered_call_cursor,
      action: :open,
      functions: [:subject, :can, :can?, :action, :action!]

    define :advance_covered_call_cursor,
      action: :advance,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end

defmodule Regents.Autolaunch.CoveredCalls.CursorUnmoved do
  @moduledoc false
  use Ash.Resource.Validation

  @impl true
  def atomic(changeset, _opts, _context) do
    from = Ash.Changeset.get_argument(changeset, :from)

    {:atomic, [:next_block], expr(next_block != ^from),
     expr(
       error(Ash.Error.Changes.StaleRecord, %{
         resource: "covered_call_cursors",
         filter: %{next_block: ^from}
       })
     )}
  end
end
