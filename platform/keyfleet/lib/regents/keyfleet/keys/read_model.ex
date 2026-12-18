defmodule Regents.Keyfleet.Keys.ReadModel do
  @moduledoc """
  Quarantined SQL read-model queries for public Keyfleet holder aggregations,
  presence counts, windowed lowest-key lookups, cross-schema linked-wallet
  resolution, and multi-table activity timestamps.

  All queries here read strictly public ownership/activity projections via
  `Regents.Repo` where no single Ash resource spans the joined tables or window
  functions. Domain writes and authorization-gated reads stay in
  `Regents.Keyfleet.Keys`.
  """

  import Ecto.Query, only: [from: 2, subquery: 1, union: 2, union_all: 2]

  @doc """
  Counts currently present keys (within their 48h window) and expiring keys
  (within the final 24h of their 48h window) for `fleet_id` in a single pass.
  """
  def presence_counts(fleet_id) when is_binary(fleet_id) do
    owned = owned(fleet_id)

    latest =
      from(p in "key_presences",
        prefix: ^Regents.Keyfleet.schema(),
        join: key in subquery(owned),
        on: p.token_id == key.token_id,
        where: p.fleet_id == ^fleet_id,
        distinct: p.token_id,
        order_by: [asc: p.token_id, desc: p.block_number, desc: p.log_index],
        select: %{token_id: p.token_id, kind: p.kind, at: p.at}
      )

    query =
      from(last in subquery(latest),
        select: %{
          present:
            fragment(
              """
              coalesce(count(*) FILTER (
                WHERE ? IN ('present', 'scheduled')
                  AND ? <= (now() AT TIME ZONE 'utc')
                  AND (now() AT TIME ZONE 'utc') < ? + interval '48 hours'
              ), 0)::bigint
              """,
              last.kind,
              last.at,
              last.at
            ),
          expiring:
            fragment(
              """
              coalesce(count(*) FILTER (
                WHERE ? IN ('present', 'scheduled')
                  AND ? <= (now() AT TIME ZONE 'utc')
                  AND (now() AT TIME ZONE 'utc') >= ? + interval '24 hours'
                  AND (now() AT TIME ZONE 'utc') < ? + interval '48 hours'
              ), 0)::bigint
              """,
              last.kind,
              last.at,
              last.at,
              last.at
            )
        }
      )

    # Presence counts are public; computing present and expiring in one DISTINCT ON
    # pass avoids scanning key_attachments and key_presences twice.
    {:ok, Regents.Repo.one!(query)}
  rescue
    error -> {:error, error}
  end

  @doc "The people holding the fleet's keys today, most keys first, excluding `left_out`."
  def holders(fleet_id, left_out, offset, limit) do
    held =
      from(key in subquery(owned(fleet_id)),
        where: key.owner_wallet not in ^left_out,
        group_by: key.owner_wallet,
        select: %{owner_wallet: key.owner_wallet, key_count: count()}
      )

    # Ownership is public, and so is every address a Regent account links; read
    # owned wallet counts first so only active holder wallets are resolved.
    wallet_counts = Regents.Repo.all(held)

    if wallet_counts == [] do
      []
    else
      aggregate_holder_groups(wallet_counts, offset, limit)
    end
  end

  defp aggregate_holder_groups(wallet_counts, offset, limit) do
    wallets = Enum.map(wallet_counts, & &1.owner_wallet)
    account_by_wallet = linked_to(wallets)

    wallet_counts
    |> Enum.group_by(fn %{owner_wallet: w} -> Map.get(account_by_wallet, w) || {:wallet, w} end)
    |> Enum.map(&build_holder_group/1)
    |> Enum.sort_by(fn %{count: c, wallets: [first | _]} -> {-c, first} end)
    |> Enum.slice(offset, limit)
  end

  defp build_holder_group({group_key, rows}) do
    account_id = if is_integer(group_key), do: group_key
    group_wallets = rows |> Enum.map(& &1.owner_wallet) |> Enum.uniq() |> Enum.sort()
    total = Enum.reduce(rows, 0, &(&1.key_count + &2))
    %{account_id: account_id, wallets: group_wallets, count: total}
  end

  @doc "The id of the Regent account linking `wallet`, or nil."
  def holder_account_id(wallet) when is_binary(wallet) do
    downcased = String.downcase(wallet)
    Map.get(linked_to([downcased]), downcased)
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
  def linked_to([]), do: %{}

  def linked_to(wallets) when is_list(wallets) do
    normalized = wallets |> Enum.map(&String.downcase/1) |> Enum.uniq()
    {cached, missing} = fetch_cached_wallet_links(normalized)

    if missing == [] do
      cached
    else
      loaded = query_linked_to(missing)
      put_cached_wallet_links(missing, loaded)
      Map.merge(cached, loaded)
    end
  end

  defp query_linked_to(normalized) do
    from(
      linked in fragment(
        """
        SELECT lower(wallet) AS wallet, min(account.id) AS account_id
        FROM regent_names.platform_human_users AS account
        CROSS JOIN LATERAL unnest(account.wallet_addresses || account.wallet_address) AS wallet
        WHERE wallet IS NOT NULL
          AND lower(wallet) = ANY(?::text[])
        GROUP BY lower(wallet)
        """,
        ^normalized
      ),
      select: {linked.wallet, linked.account_id}
    )
    # Every address a Regent account links is public, as in holders/4.
    |> Regents.Repo.all()
    |> Map.new()
  end

  defp fetch_cached_wallet_links(wallets) do
    if Regents.Runtime.process_started?(:keyfleet_read_cache) do
      Enum.reduce(wallets, {%{}, []}, &lookup_cached_wallet_link/2)
    else
      {%{}, wallets}
    end
  end

  defp lookup_cached_wallet_link(wallet, {found, missing}) do
    case Cachex.get(:keyfleet_read_cache, {:wallet_account, wallet}) do
      {:ok, :none} -> {found, missing}
      {:ok, id} when is_integer(id) -> {Map.put(found, wallet, id), missing}
      _ -> {found, [wallet | missing]}
    end
  end

  defp put_cached_wallet_links(wallets, loaded) do
    if Regents.Runtime.process_started?(:keyfleet_read_cache) do
      Enum.each(wallets, fn wallet ->
        value = Map.get(loaded, wallet, :none)

        _ =
          Cachex.put(:keyfleet_read_cache, {:wallet_account, wallet}, value,
            ttl: :timer.seconds(60)
          )
      end)
    end
  end

  @doc "Map of account_id -> [wallet] for `account_ids`."
  def account_wallets([]), do: %{}

  def account_wallets(account_ids) when is_list(account_ids) do
    from(
      linked in fragment(
        """
        SELECT DISTINCT account.id AS account_id, lower(wallet) AS wallet
        FROM regent_names.platform_human_users AS account
        CROSS JOIN LATERAL unnest(account.wallet_addresses || account.wallet_address) AS wallet
        WHERE account.id = ANY(?::bigint[])
          AND wallet IS NOT NULL
        """,
        ^account_ids
      ),
      select: {linked.account_id, linked.wallet}
    )
    # Every address a Regent account links is public; filtering by account.id uses the PK index.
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

  # Latest ownership epoch per token_id in `fleet_id`, served directly by
  # `key_attachments_unique_key_epoch_index (fleet_id, token_id, ownership_epoch)`.
  defp owned(fleet_id) do
    from(k in "key_attachments",
      prefix: ^Regents.Keyfleet.schema(),
      where: k.fleet_id == ^fleet_id,
      distinct: k.token_id,
      order_by: [asc: k.token_id, desc: k.ownership_epoch],
      select: %{
        token_id: k.token_id,
        ownership_epoch: k.ownership_epoch,
        owner_wallet: k.owner_wallet,
        observed_at: k.observed_at
      }
    )
  end
end
