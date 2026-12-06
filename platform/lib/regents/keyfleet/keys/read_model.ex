defmodule Regents.Keyfleet.Keys.ReadModel do
  @moduledoc """
  Quarantined SQL read-model queries for public Keyfleet holder aggregations,
  windowed lowest-key lookups, cross-schema linked-wallet resolution, and
  multi-table activity timestamps.

  All queries here read strictly public ownership/activity projections via
  `Regents.Repo` where no single Ash resource spans the joined tables or window
  functions. Domain writes and authorization-gated reads stay in
  `Regents.Keyfleet.Keys`.
  """

  import Ecto.Query, only: [from: 2, subquery: 1, union: 2, union_all: 2]

  @doc "The people holding the fleet's keys today, most keys first, excluding `left_out`."
  def holders(fleet_id, left_out, offset, limit) do
    from(key in subquery(owned(fleet_id)),
      left_join: linked in subquery(linked_wallets()),
      on: linked.wallet == key.owner_wallet,
      where: key.owner_wallet not in ^left_out,
      group_by: fragment("coalesce(?::text, ?)", linked.account_id, key.owner_wallet),
      order_by: [desc: count(), asc: min(key.owner_wallet)],
      offset: ^offset,
      limit: ^limit,
      select: %{
        account_id: max(linked.account_id),
        wallets: fragment("array_agg(DISTINCT ? ORDER BY ?)", key.owner_wallet, key.owner_wallet),
        count: count()
      }
    )
    # Ownership is public, and so is every address a Regent account links, so
    # keys are counted by person here directly.
    |> Regents.Repo.all()
  end

  @doc "The id of the Regent account linking `wallet`, or nil."
  def holder_account_id(wallet) do
    from(linked in subquery(linked_wallets()),
      where: linked.wallet == ^String.downcase(wallet),
      select: linked.account_id
    )
    # Every address a Regent account links is public, as in holders/4.
    |> Regents.Repo.one()
  end

  @doc "The lowest `shown` key numbers each of `wallets` holds in the fleet today."
  def lowest_held(fleet_id, wallets, shown) do
    ranked =
      from(key in subquery(owned(fleet_id)),
        where: key.owner_wallet in ^wallets,
        select: %{
          wallet: key.owner_wallet,
          token_id: key.token_id,
          place: over(row_number(), partition_by: key.owner_wallet, order_by: key.token_id)
        }
      )

    from(key in subquery(ranked),
      where: key.place <= ^shown,
      order_by: [key.wallet, key.token_id],
      select: {key.wallet, key.token_id}
    )
    # Ownership is public; a window over each holder's Keys is read here directly.
    |> Regents.Repo.all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc "When each of `wallets` last acted in the fleet with a key it holds today."
  def last_active(fleet_id, wallets) do
    held = from(key in subquery(owned(fleet_id)), where: key.owner_wallet in ^wallets)

    renewed =
      from(p in "key_presences",
        prefix: ^Regents.Keyfleet.schema(),
        join: key in subquery(held),
        on: p.token_id == key.token_id and p.ownership_epoch == key.ownership_epoch,
        where: p.fleet_id == ^fleet_id and p.kind == "present",
        select: %{wallet: key.owner_wallet, at: type(p.at, :naive_datetime_usec)}
      )

    posted =
      from(m in "messages",
        prefix: ^Regents.Keyfleet.schema(),
        join: key in subquery(held),
        on: m.as_key == key.token_id and m.inserted_at >= key.observed_at,
        where: m.fleet_id == ^fleet_id,
        select: %{wallet: key.owner_wallet, at: m.inserted_at}
      )

    messaged =
      from(d in "dm_messages",
        prefix: ^Regents.Keyfleet.schema(),
        join: key in subquery(held),
        on: d.from_token_id == key.token_id and d.inserted_at >= key.observed_at,
        where: d.fleet_id == ^fleet_id,
        select: %{wallet: key.owner_wallet, at: d.inserted_at}
      )

    started =
      from(p in "polls",
        prefix: ^Regents.Keyfleet.schema(),
        join: key in subquery(held),
        on: p.started_by_key == key.token_id and p.inserted_at >= key.observed_at,
        where: p.fleet_id == ^fleet_id,
        select: %{wallet: key.owner_wallet, at: p.inserted_at}
      )

    voted =
      from(v in "poll_votes",
        prefix: ^Regents.Keyfleet.schema(),
        join: p in "polls",
        prefix: ^Regents.Keyfleet.schema(),
        on: p.id == v.poll_id,
        join: key in subquery(held),
        on: v.token_id == key.token_id and v.inserted_at >= key.observed_at,
        where: p.fleet_id == ^fleet_id,
        select: %{wallet: key.owner_wallet, at: v.inserted_at}
      )

    events = renewed |> union_all(^posted) |> union_all(^messaged) |> union_all(^started)

    from(event in subquery(union_all(events, ^voted)),
      group_by: event.wallet,
      select: {event.wallet, max(event.at)}
    )
    # Only each holder's latest time leaves the database, never what was said.
    |> Regents.Repo.all()
    |> Map.new(fn {wallet, at} -> {wallet, DateTime.from_naive!(at, "Etc/UTC")} end)
  end

  @doc "Map of linked wallet -> account_id for `wallets`."
  def linked_to(wallets) do
    from(linked in subquery(linked_wallets()),
      where: linked.wallet in ^wallets,
      select: {linked.wallet, linked.account_id}
    )
    # Every address a Regent account links is public, as in holders/4.
    |> Regents.Repo.all()
    |> Map.new()
  end

  @doc "Map of account_id -> [wallet] for `account_ids`."
  def account_wallets([]), do: %{}

  def account_wallets(account_ids) do
    from(linked in subquery(linked_wallets()),
      where: linked.account_id in ^account_ids,
      select: {linked.account_id, linked.wallet}
    )
    # Every address a Regent account links is public, as in holders/4.
    |> Regents.Repo.all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc "Keys that posted, messaged, or started/voted in a poll since `since`."
  def acted_keys(fleet_id, since) do
    since = DateTime.to_naive(since)

    posted =
      from(m in "messages",
        prefix: ^Regents.Keyfleet.schema(),
        where: m.fleet_id == ^fleet_id and m.inserted_at >= ^since and not is_nil(m.as_key),
        select: m.as_key
      )

    messaged =
      from(d in "dm_messages",
        prefix: ^Regents.Keyfleet.schema(),
        where: d.fleet_id == ^fleet_id and d.inserted_at >= ^since,
        select: d.from_token_id
      )

    started =
      from(p in "polls",
        prefix: ^Regents.Keyfleet.schema(),
        where: p.fleet_id == ^fleet_id and p.inserted_at >= ^since,
        select: p.started_by_key
      )

    voted =
      from(v in "poll_votes",
        prefix: ^Regents.Keyfleet.schema(),
        join: p in "polls",
        prefix: ^Regents.Keyfleet.schema(),
        on: p.id == v.poll_id,
        where: p.fleet_id == ^fleet_id and v.inserted_at >= ^since,
        select: v.token_id
      )

    posted
    |> union(^messaged)
    |> union(^started)
    |> union(^voted)
    # Only active key numbers leave the database across four activity tables; no message bodies are read.
    |> Regents.Repo.all()
  end

  defp linked_wallets do
    from(
      linked in fragment("""
      SELECT lower(wallet) AS wallet, min(account.id) AS account_id
      FROM regent_names.platform_human_users AS account
      CROSS JOIN LATERAL unnest(account.wallet_addresses || account.wallet_address) AS wallet
      WHERE wallet IS NOT NULL
      GROUP BY lower(wallet)
      """),
      select: %{wallet: linked.wallet, account_id: linked.account_id}
    )
  end

  defp owned(fleet_id) do
    {:ok, query} =
      Regents.Keyfleet.Keys.KeyAttachment
      |> Ash.Query.for_read(:owned_in_fleet, %{fleet_id: fleet_id})
      |> Ash.Query.data_layer_query()

    query
  end
end
