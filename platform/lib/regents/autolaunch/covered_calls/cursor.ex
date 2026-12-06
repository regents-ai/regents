defmodule Regents.Autolaunch.CoveredCalls.Cursor do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.CoveredCalls,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @address ~r/\A0x[0-9a-f]{40}\z/
  @hash ~r/\A0x[0-9a-f]{64}\z/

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
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    update :advance do
      accept [:next_block, :head_block, :head_block_hash, :observed_at]
      require_attributes [:next_block, :head_block, :head_block_hash, :observed_at]
      argument :from, :integer, allow_nil?: false
      validate Regents.Autolaunch.CoveredCalls.CursorUnmoved
    end
  end

  policies do
    policy action([:read, :open, :advance]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :contract, :string, allow_nil?: false, constraints: [match: @address]
    # The first block not read yet.
    attribute :next_block, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :head_block, :integer, constraints: [min: 0]
    attribute :head_block_hash, :string, constraints: [match: @hash]
    attribute :observed_at, :utc_datetime_usec
  end

  identities do
    identity :contract, [:chain_id, :contract]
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
