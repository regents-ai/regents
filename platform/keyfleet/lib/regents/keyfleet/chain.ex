defmodule Regents.Keyfleet.Chain do
  @moduledoc """
  What the site knows about each fleet from its contracts: how far its key
  and proposal history has been read, whether that reading is fresh enough to
  act on, and how far the fleet has sold.
  """
  use Ash.Domain

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Chain.Cursor
  alias Regents.Keyfleet.Fleets.Presets
  alias Regents.Keyfleet.Keys.KeyAttachment
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Chain.Cursor)
  end

  @doc """
  Whether the fleet's key ownership was read recently enough to act on.

  Private single-owner personal fleets have no on-chain Key contract, and
  Influencer Fleets verify key holdings live against their Base contract; both
  are always fresh.
  """
  def fresh?(fleet_id) do
    Regents.Keyfleet.Fleets.personal?(fleet_id) or
      Regents.Keyfleet.Fleets.influencer?(fleet_id) or
      fresh_cursor!(fleet_id) != nil
  end

  @doc "The fleet's sales so far and what its next key costs, in atomic USDC."
  def progress(fleet_id) do
    case minted(fleet_id) do
      {:ok, minted} -> Presets.progress(fleet_id, minted)
      {:error, failure} -> raise failure
    end
  end

  @doc """
  How many keys the fleet has sold, as far as its key history has been read:
  the highest key number read, since the contract numbers keys from 1 in the
  order it sells them and has no way to burn one.
  """
  def minted(fleet_id, opts \\ []) do
    KeyAttachment
    |> Ash.Query.for_read(:latest_in_fleet, %{fleet_id: fleet_id})
    |> Ash.read_one(opts)
    |> case do
      {:ok, nil} -> {:ok, 0}
      {:ok, latest} -> {:ok, latest.token_id}
      error -> error
    end
  end

  @doc """
  Takes the next number for one of the fleet's proposal or budget records. Called inside
  the transaction that makes the record, it holds the fleet's count until
  commit, so numbers are given in the order records are made and a record
  that rolls back gives its number back.
  """
  # The schema is the repository's own constant; every value is a parameter.
  # sobelow_skip ["SQL.Query"]
  def take_proposal_seq!(fleet_id) do
    %Postgrex.Result{rows: [[seq]]} =
      Regents.Repo.query!(
        "UPDATE #{Regents.Keyfleet.schema()}.chain_cursors SET proposal_seq = proposal_seq + 1 " <>
          "WHERE fleet_id = $1 RETURNING proposal_seq",
        [fleet_id]
      )

    seq
  end

  @doc "Takes the next number for one of the fleet's key reveals, as `take_proposal_seq!/1` does."
  # The schema is the repository's own constant; every value is a parameter.
  # sobelow_skip ["SQL.Query"]
  def take_reveal_seq!(fleet_id) do
    %Postgrex.Result{rows: [[seq]]} =
      Regents.Repo.query!(
        "UPDATE #{Regents.Keyfleet.schema()}.chain_cursors SET reveal_seq = reveal_seq + 1 " <>
          "WHERE fleet_id = $1 RETURNING reveal_seq",
        [fleet_id]
      )

    seq
  end

  @doc "Takes the next number for one of the fleet's ownership epochs, as `take_proposal_seq!/1` does."
  # The schema is the repository's own constant; every value is a parameter.
  # sobelow_skip ["SQL.Query"]
  def take_ownership_seq!(fleet_id) do
    %Postgrex.Result{rows: [[seq]]} =
      Regents.Repo.query!(
        "UPDATE #{Regents.Keyfleet.schema()}.chain_cursors SET ownership_seq = ownership_seq + 1 " <>
          "WHERE fleet_id = $1 RETURNING ownership_seq",
        [fleet_id]
      )

    seq
  end

  @doc "Takes the next number for one of the fleet's shards issued or ended, as `take_proposal_seq!/1` does."
  # The schema is the repository's own constant; every value is a parameter.
  # sobelow_skip ["SQL.Query"]
  def take_shard_seq!(fleet_id) do
    %Postgrex.Result{rows: [[seq]]} =
      Regents.Repo.query!(
        "UPDATE #{Regents.Keyfleet.schema()}.chain_cursors SET shard_seq = shard_seq + 1 " <>
          "WHERE fleet_id = $1 RETURNING shard_seq",
        [fleet_id]
      )

    seq
  end

  @doc """
  Moves the fleet's cursor as `changes` say, in one update that requires the
  stored cursor still to stand where `cursor` does. Returns `{:ok, cursor}`,
  `{:error, :moved}` when someone else has moved the cursor since, or
  `{:error, error}`.
  """
  def advance_cursor(%Cursor{} = cursor, changes) do
    cursor
    |> standing()
    |> Ash.bulk_update(:advance, changes,
      strategy: :atomic,
      return_records?: true,
      return_errors?: true,
      rollback_on_error?: false,
      actor: %System{}
    )
    |> case do
      %Ash.BulkResult{status: :success, records: [cursor]} -> {:ok, cursor}
      %Ash.BulkResult{status: :success, records: []} -> {:error, :moved}
      %Ash.BulkResult{errors: errors} -> {:error, Ash.Error.to_error_class(errors)}
    end
  end

  @doc """
  Locks the fleet's cursor until the current transaction ends, if it still
  stands where `cursor` does. Returns `{:ok, cursor}` or `{:error, :moved}`.
  """
  def hold_cursor(%Cursor{} = cursor) do
    cursor
    |> standing()
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!()
    |> case do
      nil -> {:error, :moved}
      cursor -> {:ok, cursor}
    end
  end

  defp standing(cursor) do
    Ash.Query.for_read(Cursor, :standing, %{
      fleet_id: cursor.fleet_id,
      next_block: cursor.next_block
    })
  end

  delegate_interface(Regents.Keyfleet.Chain.Cursor, [
    {:can_fresh_cursor, 2},
    {:can_fresh_cursor, 3},
    {:can_fresh_cursor, 4},
    {:can_fresh_cursor?, 2},
    {:can_fresh_cursor?, 3},
    {:can_fresh_cursor?, 4},
    {:can_get_cursor, 2},
    {:can_get_cursor, 3},
    {:can_get_cursor, 4},
    {:can_get_cursor?, 2},
    {:can_get_cursor?, 3},
    {:can_get_cursor?, 4},
    {:can_open_cursor, 1},
    {:can_open_cursor, 2},
    {:can_open_cursor, 3},
    {:can_open_cursor?, 1},
    {:can_open_cursor?, 2},
    {:can_open_cursor?, 3},
    {:changeset_to_open_cursor, 0},
    {:changeset_to_open_cursor, 1},
    {:changeset_to_open_cursor, 2},
    {:fresh_cursor, 1},
    {:fresh_cursor, 2},
    {:fresh_cursor, 3},
    {:fresh_cursor!, 1},
    {:fresh_cursor!, 2},
    {:fresh_cursor!, 3},
    {:get_cursor, 1},
    {:get_cursor, 2},
    {:get_cursor, 3},
    {:get_cursor!, 1},
    {:get_cursor!, 2},
    {:get_cursor!, 3},
    {:open_cursor, 0},
    {:open_cursor, 1},
    {:open_cursor, 2},
    {:open_cursor!, 0},
    {:open_cursor!, 1},
    {:open_cursor!, 2},
    {:query_to_fresh_cursor, 1},
    {:query_to_fresh_cursor, 2},
    {:query_to_fresh_cursor, 3},
    {:query_to_get_cursor, 1},
    {:query_to_get_cursor, 2},
    {:query_to_get_cursor, 3}
  ])
end
