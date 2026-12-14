defmodule Regents.Techtree.Billing.WebhookQuarantine do
  @moduledoc """
  Dead-letter quarantine and replay for Techtree Stripe webhooks that failed
  signature verification (`techtree_app.webhook_quarantine`), modeled 1:1 on
  `SiwaServer.Billing.WebhookQuarantine`.

  DoS bounds:
  1. Caller enforces 10/min/IP via `Regents.RateLimiter.admit/3` before calling
     `quarantine/4`.
  2. Strict raw body size bound (`1..65_536` bytes) + syntactically valid
     `Stripe-Signature` within `±300s` + actionable JSON event shape.
  3. Atomic SHA-256 pending dedup + hard 500 pending-row cap per source in one
     SQL statement.
  4. 14-day retention pruning via `StripeSweepWorker`.

  Neither raw payloads nor signature headers are ever logged.
  """

  import Ecto.Query

  alias Regents.Repo
  alias Regents.Techtree.Billing.{Notice, StripeConfig}

  @default_source "techtree_stripe"
  @max_body_bytes 65_536
  @max_pending 500
  @default_limit 100
  @max_limit 1_000
  @prune_days 14
  @notice_worker "Regents.Techtree.Billing.StripeNoticeWorker"

  @type quarantine_outcome :: :stored | :duplicate | :cap_reached | :ignored

  @doc """
  Stores a failed inbound webhook for later replay when it looks like a
  plausible signed Stripe delivery and pending quarantine is below cap.
  Never raises on transient DB errors so the webhook controller's HTTP 400 stays intact.
  """
  @spec quarantine(String.t(), binary() | nil, [String.t()], keyword()) ::
          {:ok, quarantine_outcome()} | {:error, :unavailable}
  def quarantine(source \\ @default_source, raw_body, headers, opts \\ [])

  def quarantine(source, raw_body, [signature_header], opts)
      when is_binary(source) and is_binary(raw_body) and
             byte_size(raw_body) in 1..@max_body_bytes do
    now = Keyword.get(opts, :now, System.os_time(:second))

    if Notice.well_formed_signature?(signature_header, now) and
         Notice.actionable_payload?(raw_body) do
      reason = Keyword.get(opts, :reason, "signature_invalid")
      max_pending = Keyword.get(opts, :max_pending, @max_pending)
      source_ip_hash = Keyword.get(opts, :source_ip_hash)
      {event_id, event_type} = extract_event_meta(raw_body)

      digest =
        :sha256
        |> :crypto.hash(signature_header <> "\n" <> raw_body)
        |> Base.encode16(case: :lower)

      id = Ecto.UUID.bingenerate()

      insert_quarantine(%{
        id: id,
        source: source,
        event_id: event_id,
        event_type: event_type,
        raw_body: raw_body,
        digest: digest,
        signature_header: signature_header,
        source_ip_hash: source_ip_hash,
        reason: reason,
        max_pending: max_pending
      })
    else
      emit_quarantine(source, :ignored)
      {:ok, :ignored}
    end
  end

  def quarantine(source, _raw_body, _headers, _opts) when is_binary(source) do
    emit_quarantine(source, :ignored)
    {:ok, :ignored}
  end

  defp insert_quarantine(entry) do
    case Repo.query(
           """
           INSERT INTO techtree_app.webhook_quarantine
             (id, source, event_id, event_type, body, body_sha256, signature_header,
              received_at, source_ip_hash, error_reason, status, attempt_count,
              inserted_at, updated_at)
           SELECT $1, $2, $3, $4, $5, $6, $7, now(), $8, $9, 'pending', 0, now(), now()
           WHERE (
             SELECT count(*)
             FROM techtree_app.webhook_quarantine
             WHERE source = $2 AND status = 'pending'
           ) < $10
           ON CONFLICT (source, body_sha256) WHERE status = 'pending' DO NOTHING
           """,
           [
             entry.id,
             entry.source,
             entry.event_id,
             entry.event_type,
             entry.raw_body,
             entry.digest,
             entry.signature_header,
             entry.source_ip_hash,
             entry.reason,
             entry.max_pending
           ],
           log: false
         ) do
      {:ok, %{num_rows: 1}} ->
        emit_quarantine(entry.source, :stored)
        {:ok, :stored}

      {:ok, %{num_rows: 0}} ->
        outcome =
          if pending_digest_exists?(entry.source, entry.digest),
            do: :duplicate,
            else: :cap_reached

        emit_quarantine(entry.source, outcome)
        {:ok, outcome}

      {:error, _reason} ->
        {:error, :unavailable}
    end
  rescue
    DBConnection.ConnectionError -> {:error, :unavailable}
    Postgrex.Error -> {:error, :unavailable}
  end

  defp pending_digest_exists?(source, digest) do
    Repo.exists?(
      from(q in "webhook_quarantine",
        where: q.source == ^source and q.body_sha256 == ^digest and q.status == "pending"
      ),
      prefix: "techtree_app"
    )
  end

  # Direct read against non-Ash `techtree_app.webhook_quarantine` dead-letter table.
  @doc "Count of pending quarantined webhooks for `source` (used by AdminPilotsLive)."
  @spec pending_count(String.t()) :: non_neg_integer()
  def pending_count(source \\ @default_source) when is_binary(source) do
    # Non-Ash dead-letter quarantine table count.
    Repo.one(
      from(q in "webhook_quarantine",
        where: q.source == ^source and q.status == "pending",
        select: count(q.id)
      ),
      prefix: "techtree_app"
    ) || 0
  rescue
    _ -> 0
  end

  @doc """
  Lists pending quarantined webhook metadata (never raw body or HMAC signature
  header) for operator inspection in `AdminPilotsLive`.
  """
  @spec list_pending(keyword()) :: [map()]
  def list_pending(opts \\ []) when is_list(opts) do
    source = Keyword.get(opts, :source, @default_source)
    limit = clamp_limit(Keyword.get(opts, :limit, 25))

    # Non-Ash dead-letter quarantine metadata read for AdminPilotsLive.
    Repo.all(
      from(q in "webhook_quarantine",
        where: q.source == ^source and q.status == "pending",
        order_by: [asc: q.received_at, asc: q.id],
        limit: ^limit,
        select: %{
          id: q.id,
          event_id: q.event_id,
          event_type: q.event_type,
          error_reason: q.error_reason,
          received_at: q.received_at,
          attempt_count: q.attempt_count,
          replay_error: q.replay_error
        }
      ),
      prefix: "techtree_app"
    )
    |> Enum.map(fn row ->
      case Ecto.UUID.load(row.id) do
        {:ok, uuid} -> %{row | id: uuid}
        _ -> row
      end
    end)
  rescue
    _ -> []
  end

  @doc """
  Atomically marks a single pending quarantined webhook row as `"discarded"`.
  """
  @spec discard(Ecto.UUID.t(), String.t()) :: :ok | :not_found | {:error, :invalid_id}
  def discard(id, reason \\ "operator_discarded") when is_binary(id) and is_binary(reason) do
    case Ecto.UUID.dump(id) do
      {:ok, raw_id} ->
        now = DateTime.utc_now()
        trimmed_reason = String.slice(reason, 0, 240)

        # Atomic CAS discard on non-Ash `techtree_app.webhook_quarantine`.
        {updated, _} =
          Repo.update_all(
            from(q in "webhook_quarantine",
              where: q.id == ^raw_id and q.status == "pending"
            ),
            [
              set: [
                status: "discarded",
                replay_error: trimmed_reason,
                updated_at: now
              ]
            ],
            prefix: "techtree_app"
          )

        if updated == 1, do: :ok, else: :not_found

      :error ->
        {:error, :invalid_id}
    end
  end

  @doc """
  Re-verifies pending quarantined webhooks against the current signing secret
  using each row's original `received_at` for the `±300s` window, recording
  verified events via `Notice.record/1` in the same transaction that stamps
  `status = 'replayed'`.
  """
  @spec replay_quarantine(keyword()) ::
          {:ok,
           %{
             checked: non_neg_integer(),
             replayed: non_neg_integer(),
             recorded: non_neg_integer(),
             repeats: non_neg_integer(),
             ignored: non_neg_integer(),
             still_invalid: non_neg_integer(),
             invalid_json: non_neg_integer(),
             dry_run: boolean()
           }}
          | {:error, :billing_not_configured}
  def replay_quarantine(opts \\ []) do
    with {:ok, secret} <- resolve_secret(opts) do
      source = Keyword.get(opts, :source, @default_source)
      limit = clamp_limit(Keyword.get(opts, :limit, @default_limit))
      dry_run = Keyword.get(opts, :dry_run, false)

      # Non-Ash dead-letter quarantine table batch read for operator replay.
      rows =
        Repo.all(
          from(q in "webhook_quarantine",
            where: q.source == ^source and q.status == "pending",
            order_by: [asc: q.received_at, asc: q.id],
            limit: ^limit,
            select: %{
              id: q.id,
              signature_header: q.signature_header,
              body: q.body,
              received_at: q.received_at
            }
          ),
          prefix: "techtree_app"
        )

      init = %{
        checked: 0,
        replayed: 0,
        recorded: 0,
        repeats: 0,
        ignored: 0,
        still_invalid: 0,
        invalid_json: 0,
        dry_run: dry_run
      }

      summary = Enum.reduce(rows, init, &replay_row(&1, &2, secret, dry_run))

      if not dry_run and summary.replayed > 0 do
        :telemetry.execute(
          [:regents, :techtree, :billing, :webhook_replayed],
          %{count: summary.replayed},
          %{kind: :quarantine}
        )
      end

      {:ok, summary}
    end
  end

  defp replay_row(row, acc, secret, dry_run) do
    acc = inc(acc, :checked)

    with :ok <-
           Notice.verify(
             row.body,
             [row.signature_header],
             secret,
             received_unix(row.received_at)
           ),
         {:ok, payload} when is_map(payload) <- Jason.decode(row.body) do
      apply_replay(row.id, payload, acc, dry_run)
    else
      :error ->
        unless dry_run, do: bump_attempt(row.id, "signature_invalid")
        inc(acc, :still_invalid)

      _bad_json ->
        unless dry_run, do: bump_attempt(row.id, "invalid_json")
        inc(acc, :invalid_json)
    end
  end

  defp apply_replay(_id, _payload, acc, true), do: inc(acc, :replayed)

  # Atomic CAS update on non-Ash `techtree_app.webhook_quarantine` in the same
  # transaction as `Notice.record/1` so concurrent replays cannot double-enqueue.
  defp apply_replay(id, payload, acc, false) do
    now = DateTime.utc_now()

    {:ok, outcome} =
      Repo.transaction(fn ->
        case Repo.update_all(
               from(q in "webhook_quarantine", where: q.id == ^id and q.status == "pending"),
               [
                 set: [status: "replayed", replayed_at: now, replay_error: nil, updated_at: now],
                 inc: [attempt_count: 1]
               ],
               prefix: "techtree_app"
             ) do
          {1, _rows} ->
            {:ok, res} = Notice.record(payload)
            res

          {0, _rows} ->
            :already_replayed
        end
      end)

    case outcome do
      :recorded -> acc |> inc(:replayed) |> inc(:recorded)
      :repeat -> acc |> inc(:replayed) |> inc(:repeats)
      :ignored -> acc |> inc(:replayed) |> inc(:ignored)
      :already_replayed -> acc
    end
  end

  # Direct attempt counter increment on non-Ash `techtree_app.webhook_quarantine`.
  defp bump_attempt(id, reason) do
    now = DateTime.utc_now()

    Repo.update_all(
      from(q in "webhook_quarantine", where: q.id == ^id and q.status == "pending"),
      [set: [replay_error: reason, updated_at: now], inc: [attempt_count: 1]],
      prefix: "techtree_app"
    )
  end

  @doc """
  Retries dead-lettered `StripeNoticeWorker` Oban jobs (`discarded`, and
  optionally `cancelled` when `include_cancelled: true`), bounded by `limit`.
  """
  @spec replay_dead_letters(keyword()) ::
          {:ok, %{matched: non_neg_integer(), retried: non_neg_integer(), dry_run: boolean()}}
  def replay_dead_letters(opts \\ []) do
    worker = Keyword.get(opts, :worker, @notice_worker)
    limit = clamp_limit(Keyword.get(opts, :limit, @default_limit))
    dry_run = Keyword.get(opts, :dry_run, false)
    oban_name = Keyword.get(opts, :oban, Oban)

    states =
      if Keyword.get(opts, :include_cancelled, false),
        do: ["discarded", "cancelled"],
        else: ["discarded"]

    base =
      from(j in Oban.Job,
        where: j.worker == ^worker and j.state in ^states,
        order_by: [asc: j.id],
        limit: ^limit,
        select: j.id
      )

    query =
      case Keyword.get(opts, :since) do
        %DateTime{} = since ->
          where(
            base,
            [j],
            coalesce(j.discarded_at, coalesce(j.cancelled_at, j.inserted_at)) >= ^since
          )

        _none ->
          base
      end

    # Direct read against Oban's internal `regents_app.oban_jobs` table for DLQ replay.
    ids = Repo.all(query, prefix: "regents_app")

    if dry_run or ids == [] do
      {:ok, %{matched: length(ids), retried: 0, dry_run: dry_run}}
    else
      {:ok, retried} = Oban.retry_all_jobs(oban_name, where(Oban.Job, [j], j.id in ^ids))

      if retried > 0 do
        :telemetry.execute(
          [:regents, :techtree, :billing, :webhook_replayed],
          %{count: retried},
          %{kind: :dead_letter}
        )
      end

      {:ok, %{matched: length(ids), retried: retried, dry_run: false}}
    end
  end

  @doc """
  Convenience wrapper running `replay_quarantine/1` and/or `replay_dead_letters/1`
  according to `:mode` (`:all`, `:quarantine`, or `:dlq`, defaulting to `:all`).
  """
  @spec replay_all(keyword()) :: %{quarantine: term(), dead_letters: term()}
  def replay_all(opts \\ []) do
    mode = Keyword.get(opts, :mode, :all)

    %{
      quarantine:
        if(mode in [:all, :quarantine],
          do: replay_quarantine(opts),
          else: :skipped
        ),
      dead_letters:
        if(mode in [:all, :dlq],
          do: replay_dead_letters(opts),
          else: :skipped
        )
    }
  end

  @doc "Deletes quarantined webhook rows older than `days` (default 14)."
  @spec prune(pos_integer()) :: {non_neg_integer(), nil}
  def prune(days \\ @prune_days) when is_integer(days) and days > 0 do
    # Retention purge on non-Ash `techtree_app.webhook_quarantine`.
    Repo.delete_all(
      from(q in "webhook_quarantine",
        where: q.received_at < fragment("now() - make_interval(days => ?)", ^days)
      ),
      prefix: "techtree_app"
    )
  end

  defp extract_event_meta(raw_body) do
    case Jason.decode(raw_body) do
      {:ok, %{"id" => id, "type" => type}} when is_binary(id) and is_binary(type) ->
        {String.slice(id, 0, 255), String.slice(type, 0, 120)}

      _ ->
        {nil, nil}
    end
  end

  defp resolve_secret(opts) do
    case Keyword.get(opts, :secret) do
      secret when is_binary(secret) and secret != "" ->
        {:ok, secret}

      _none ->
        case StripeConfig.get() do
          {:ok, %{webhook_secret: secret}} -> {:ok, secret}
          :error -> {:error, :billing_not_configured}
        end
    end
  end

  defp received_unix(%DateTime{} = dt), do: DateTime.to_unix(dt)

  defp received_unix(%NaiveDateTime{} = ndt),
    do: ndt |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_unix()

  defp clamp_limit(limit) when is_integer(limit) and limit > 0, do: min(limit, @max_limit)
  defp clamp_limit(_other), do: @default_limit

  defp inc(map, key), do: Map.update!(map, key, &(&1 + 1))

  defp emit_quarantine(source, outcome) do
    :telemetry.execute(
      [:regents, :techtree, :billing, :webhook_quarantined],
      %{count: 1},
      %{source: source, outcome: outcome}
    )
  end
end
