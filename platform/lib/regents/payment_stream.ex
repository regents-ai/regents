defmodule Regents.PaymentStream do
  @moduledoc """
  Unified real-time stream of settled `x402` and `MPP` payments across every
  Regents Labs product and rail (Base Mainnet x402, Tempo Mainnet MPP, Circle
  Arc Mainnet x402/MPP).

  Aggregates strictly public, non-PII settlement facts from:

    * `regent_payments.payment_receipts` (`paid_with = 'usdc'`, joined with
      `regent_payments.payment_intents` for site & offer kind)
    * `patchbay_app.payment_receipts` (historical Patchbay x402 receipts)
    * `techtree_app.job_orders` (multi-rail Skill Uplift x402 & MPP settlements
      across Base, Tempo, and Arc)
    * Live in-flight settlements emitted via `:telemetry` from
      `RegentPayments.Purchase`, `SkillsX402Controller`, and
      `X402TestController` (`/patchbay/bench/x402-test`)

  Emits zero emails, account IDs, full wallet addresses, or private order text
  (payer addresses are truncated to `0xabcd…1234`, and action labels come from
  a fixed allowlist). Caches DB reads in ETS (`30s` fresh / `5m` stale) and
  pushes every newly settled payment over `Regents.PubSub` (`topic/0`) in real
  time to `/stake` (LiveView) and `/api/v1/status/payments/stream` (SSE).
  """

  require Logger

  alias Regents.BoundedTask
  alias Regents.EtsOwner
  alias Regents.Repo

  @table :regents_payment_stream
  @topic "payments:x402_mpp_stream"
  @telemetry_handler_id "regents-payment-stream-handler"
  @telemetry_events [
    [:regent_payments, :payment, :settled],
    [:regents, :techtree, :x402_mpp_settled],
    [:regents, :patchbay, :x402_test_settled]
  ]

  @max_events 40
  @max_live_buffer 60
  @fresh_ttl_ms 30_000
  @stale_ttl_ms 300_000
  @refresh_throttle_ms 5_000
  @query_timeout_ms 2_500

  @tx_hash_pattern ~r/\A0x[0-9a-fA-F]{64}\z/

  @allowed_public_visibilities MapSet.new([
                                 "public",
                                 "public_stream_allowed",
                                 "publicstreamallowed",
                                 "public_settlement_stream"
                               ])

  @allowed_public_rails MapSet.new([
                          "base_x402",
                          "tempo_mpp",
                          "arc_mpp",
                          "arc_x402",
                          "arc_usdc"
                        ])

  @allowed_public_protocols MapSet.new(["x402", "mpp"])

  @allowed_legacy_public_producers MapSet.new([
                                     :legacy_regent_payments_usdc,
                                     :legacy_techtree_x402_mpp,
                                     :legacy_patchbay_x402
                                   ])

  @private_rail_tokens [
    "privacy_pools",
    "privacypools",
    "ppv2",
    "railgun",
    "zcash",
    "lean_pcs",
    "leanpcs",
    "shielded",
    "private_pay",
    "privatepay",
    "0zk",
    "stripe",
    "stripe_checkout"
  ]

  @doc """
  Default-deny boundary ensuring only affirmatively classified, allowlisted
  public `x402`/`MPP` settlements can enter `Regents.PaymentStream`.

  Rejects any record with:
    * missing, empty, or non-public `receipt_visibility` / `visibility`,
    * any truthy private/shielded flag,
    * any private-rail token across rail/protocol/paid_with/payment_reference, or
    * any missing or unrecognized `rail` or `protocol`.

  Legacy public x402/MPP producers opt in explicitly through
  `normalize_legacy_public_attrs/3`; unknown or incomplete records fail closed.
  """
  @spec public_stream_eligible?(map()) :: boolean()
  def public_stream_eligible?(attrs) when is_map(attrs) do
    explicit_public_visibility?(attrs) and
      not truthy_private_flag?(attrs) and
      not private_rail_or_reference?(attrs) and
      allowlisted_public_rail?(attrs) and
      allowlisted_public_protocol?(attrs)
  end

  def public_stream_eligible?(_), do: false

  @doc "PubSub topic carrying `{:payment_stream_event, event, summary}` broadcasts."
  @spec topic() :: String.t()
  def topic, do: @topic

  @doc "Subscribes the current process to live x402/MPP payment broadcasts."
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe do
    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    else
      :ok
    end
  end

  @doc "Unsubscribes the current process from live x402/MPP payment broadcasts."
  @spec unsubscribe() :: :ok
  def unsubscribe do
    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.unsubscribe(Regents.PubSub, @topic)
    else
      :ok
    end
  end

  @doc "Attaches `:telemetry` handlers for all x402/MPP settlement emitters."
  @spec attach_telemetry() :: :ok
  def attach_telemetry do
    ensure_table()
    _ = :telemetry.detach(@telemetry_handler_id)

    case :telemetry.attach_many(
           @telemetry_handler_id,
           @telemetry_events,
           &__MODULE__.handle_telemetry/4,
           nil
         ) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  @doc false
  def handle_telemetry(
        [:regent_payments, :payment, :settled],
        measurements,
        metadata,
        _config
      ) do
    paid_with =
      metadata
      |> Map.get(:paid_with, Map.get(metadata, "paid_with", "usdc"))
      |> to_string()
      |> String.trim()
      |> String.downcase()

    if paid_with == "usdc" do
      with {:ok, {protocol, rail, network, network_label, asset}} <-
             classify_public_network(Map.get(metadata, :network), true),
           {:ok, normalized} <-
             normalize_legacy_public_attrs(:legacy_regent_payments_usdc, metadata, %{
               id: "rp:" <> to_string(Map.get(metadata, :id) || unique_id()),
               protocol: protocol,
               rail: rail,
               network: network,
               network_label: network_label,
               asset: asset,
               amount_atomic: to_pos_int(Map.get(measurements, :amount_atomic)),
               product: product_label(Map.get(metadata, :site)),
               action: action_label(Map.get(metadata, :kind)),
               payer: truncate_address(Map.get(metadata, :payer_address)),
               tx_hash: normalize_tx_hash(Map.get(metadata, :transaction_hash)),
               paid_with: paid_with,
               settled_at: Map.get(metadata, :settled_at) || DateTime.utc_now()
             }) do
        record_live(normalized)
      end
    end

    :ok
  rescue
    _ -> :ok
  end

  def handle_telemetry(
        [:regents, :techtree, :x402_mpp_settled],
        measurements,
        metadata,
        _config
      ) do
    reference = Map.get(metadata, :payment_reference)
    payment_rail = Map.get(metadata, :payment_rail)

    allow_nil_base =
      Map.get(metadata, :offer) in [
        "skills-pilot-x402-v1",
        "environments-uplift-v1",
        "personal-agent-bench-v1",
        "trace-autofa-v1"
      ] and
        payment_rail != "stripe_checkout"

    with true <- payment_rail != "stripe_checkout",
         {:ok, {protocol, rail, network, network_label, asset}} <-
           classify_techtree_rail(reference, allow_nil_base),
         {:ok, normalized} <-
           normalize_legacy_public_attrs(:legacy_techtree_x402_mpp, metadata, %{
             id: "tt:" <> to_string(Map.get(metadata, :order_id) || unique_id()),
             protocol: protocol,
             rail: rail,
             network: network,
             network_label: network_label,
             asset: asset,
             amount_atomic: to_pos_int(Map.get(measurements, :amount_atomic, 1_000_000)),
             product: "Techtree",
             action: techtree_action_label(Map.get(metadata, :lane)),
             payer: truncate_address(Map.get(metadata, :payer_wallet)),
             tx_hash: normalize_tx_hash(Map.get(metadata, :transaction_hash)),
             payment_reference: reference,
             settled_at: Map.get(metadata, :paid_at) || DateTime.utc_now()
           }) do
      record_live(normalized)
    end

    :ok
  rescue
    _ -> :ok
  end

  def handle_telemetry(
        [:regents, :patchbay, :x402_test_settled],
        measurements,
        metadata,
        _config
      ) do
    with {:ok, {protocol, rail, network, network_label, asset}} <-
           classify_public_network(Map.get(metadata, :network), true),
         tx_hash = normalize_tx_hash(Map.get(metadata, :transaction_hash)),
         {:ok, normalized} <-
           normalize_legacy_public_attrs(:legacy_patchbay_x402, metadata, %{
             id: "x402t:" <> (tx_hash || unique_id()),
             protocol: protocol,
             rail: rail,
             network: network,
             network_label: network_label,
             asset: asset,
             amount_atomic: to_pos_int(Map.get(measurements, :amount_atomic, 10_000)),
             product: "Patchbay",
             action: "x402 Sandbox",
             payer: truncate_address(Map.get(metadata, :payer_address)),
             tx_hash: tx_hash,
             settled_at: Map.get(metadata, :settled_at) || DateTime.utc_now()
           }) do
      record_live(normalized)
    end

    :ok
  rescue
    _ -> :ok
  end

  @doc """
  Records a newly settled live x402 or MPP payment into the local ETS ring
  buffer and broadcasts `{:payment_stream_event, event, summary}` on
  `Regents.PubSub`.
  """
  @spec record_live(map()) :: {:ok, map()} | :ignored
  def record_live(attrs) when is_map(attrs) do
    case build_event(attrs) do
      nil ->
        :ignored

      event ->
        ensure_table()
        seq = System.unique_integer([:positive, :monotonic])
        :ets.insert(@table, {{:live_event, seq}, event})
        updated_live = trim_and_read_live_buffer()
        snap = compose_snapshot(read_cached_db(), updated_live)

        if Process.whereis(Regents.PubSub) do
          Phoenix.PubSub.broadcast(
            Regents.PubSub,
            @topic,
            {:payment_stream_event, event, snap["summary"]}
          )
        end

        {:ok, event}
    end
  end

  @doc """
  Returns the current public payment stream snapshot (`%{"generated_at" => ...,
  "summary" => ..., "payments" => [...]}`).
  """
  @spec snapshot(keyword()) :: map()
  def snapshot(opts \\ []) do
    ensure_table()
    now_ms = Keyword.get_lazy(opts, :now_ms, fn -> System.monotonic_time(:millisecond) end)
    live = read_live_buffer()

    db =
      if Keyword.get(opts, :fresh, false) do
        refresh_db(now_ms, live)
      else
        case read_cached_db_entry() do
          {:ok, data, fetched_at} when now_ms - fetched_at < @fresh_ttl_ms ->
            data

          {:ok, data, fetched_at} when now_ms - fetched_at < @stale_ttl_ms ->
            maybe_refresh_async(now_ms)
            data

          _miss_or_expired ->
            refresh_db(now_ms, live)
        end
      end

    compose_snapshot(db, live)
  end

  @doc "Clears cached DB snapshots and live buffer (for tests)."
  @spec clear_cache() :: :ok
  def clear_cache do
    if :ets.whereis(@table) != :undefined do
      :ets.delete_all_objects(@table)
    end

    :ok
  end

  @doc "Formats 6-decimal USDC atomic units (e.g. `1_000_000` -> `\"1.00\"`)."
  @spec format_usdc(integer()) :: String.t()
  def format_usdc(atomic) when is_integer(atomic) and atomic >= 0 do
    whole = div(atomic, 1_000_000)
    frac = rem(atomic, 1_000_000)

    frac_str =
      frac
      |> Integer.to_string()
      |> String.pad_leading(6, "0")
      |> trim_usdc_fraction()

    "#{format_commas(whole)}.#{frac_str}"
  end

  def format_usdc(_), do: "0.00"

  @doc "Truncates an EVM wallet address to `0xabcd…1234` for public display."
  @spec truncate_address(term()) :: String.t() | nil
  def truncate_address(<<"0x", rest::binary>>) when byte_size(rest) == 40 do
    lower = String.downcase(rest)
    "0x" <> binary_part(lower, 0, 4) <> "…" <> binary_part(lower, 36, 4)
  end

  def truncate_address(_), do: nil

  @doc "Truncates a 32-byte transaction hash to `0xabcd…1234`."
  @spec truncate_tx(term()) :: String.t() | nil
  def truncate_tx(<<"0x", rest::binary>>) when byte_size(rest) == 64 do
    lower = String.downcase(rest)
    "0x" <> binary_part(lower, 0, 6) <> "…" <> binary_part(lower, 60, 4)
  end

  def truncate_tx(_), do: nil

  @doc "Returns the verified public block explorer URL for a network and tx hash."
  @spec explorer_url(String.t(), String.t() | nil) :: String.t() | nil
  def explorer_url(_network, nil), do: nil

  def explorer_url("eip155:8453", "0x" <> _ = tx),
    do: "https://basescan.org/tx/" <> String.downcase(tx)

  def explorer_url("eip155:4217", "0x" <> _ = tx),
    do: "https://explore.tempo.xyz/tx/" <> String.downcase(tx)

  def explorer_url("eip155:5042", "0x" <> _ = tx),
    do: "https://explorer.arc.io/tx/" <> String.downcase(tx)

  def explorer_url(_network, _tx), do: nil

  @doc "Applies a newly received payment event onto a client/LiveView payment list."
  @spec prepend_event([map()], map(), pos_integer()) :: [map()]
  def prepend_event(existing, event, limit \\ @max_events)
      when is_list(existing) and is_map(event) do
    [event | existing]
    |> dedup_events()
    |> Enum.take(limit)
  end

  # --- Snapshot composition ---

  defp compose_snapshot(db, live) do
    db_events = Map.get(db, :events, [])
    persisted_keys = Map.get(db, :persisted_keys, MapSet.new())
    db_keys = MapSet.union(MapSet.new(db_events, &dedup_key/1), persisted_keys)

    extra_live =
      Enum.reject(live, fn ev -> MapSet.member?(db_keys, dedup_key(ev)) end)

    merged_events =
      (extra_live ++ db_events)
      |> dedup_events()
      |> Enum.sort_by(& &1["settled_at"], :desc)
      |> Enum.take(@max_events)

    summary = build_summary(db, extra_live)

    %{
      "generated_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "summary" => summary,
      "payments" => merged_events
    }
  end

  defp build_summary(db, extra_live) do
    cutoff_24h = DateTime.add(DateTime.utc_now(), -86_400, :second)

    base_rails = Map.get(db, :rails, %{})
    base_products = Map.get(db, :products, %{})
    base_daily = Map.get(db, :daily, %{})
    base_24h_count = Map.get(db, :count_24h, 0)
    base_24h_atomic = Map.get(db, :usdc_24h_atomic, 0)

    {rails_map, products_map, daily_map, count_24h, atomic_24h} =
      Enum.reduce(
        extra_live,
        {base_rails, base_products, base_daily, base_24h_count, base_24h_atomic},
        fn ev, {rm, pm, dm, c24, a24} ->
          rail = ev["rail"]
          proto = ev["protocol"] || "x402"
          product = ev["product"] || "Regents"
          amount = ev["amount_atomic"] || 0

          rm =
            Map.update(rm, rail, %{count: 1, atomic: amount}, fn prev ->
              %{count: prev.count + 1, atomic: prev.atomic + amount}
            end)

          pm =
            Map.update(pm, product, %{count: 1, atomic: amount}, fn prev ->
              %{count: prev.count + 1, atomic: prev.atomic + amount}
            end)

          {in_24h?, day_str} =
            case DateTime.from_iso8601(ev["settled_at"] || "") do
              {:ok, dt, _} ->
                {DateTime.compare(dt, cutoff_24h) != :lt, Date.to_iso8601(DateTime.to_date(dt))}

              _ ->
                {true, Date.to_iso8601(Date.utc_today())}
            end

          dm = add_daily_bucket(dm, day_str, proto, 1, amount)

          if in_24h?, do: {rm, pm, dm, c24 + 1, a24 + amount}, else: {rm, pm, dm, c24, a24}
        end
      )

    {x402_count, x402_atomic, mpp_count, mpp_atomic, rail_rows} =
      rails_map
      |> Enum.reduce({0, 0, 0, 0, []}, fn {rail_id, %{count: cnt, atomic: amt}},
                                          {xc, xa, mc, ma, rows} ->
        meta = rail_meta(rail_id)

        row = %{
          "id" => rail_id,
          "label" => meta.label,
          "protocol" => meta.protocol,
          "network_label" => meta.network_label,
          "count" => cnt,
          "usdc_atomic" => amt,
          "usdc" => format_usdc(amt)
        }

        if meta.protocol == "mpp" do
          {xc, xa, mc + cnt, ma + amt, [row | rows]}
        else
          {xc + cnt, xa + amt, mc, ma, [row | rows]}
        end
      end)

    sorted_rails =
      Enum.sort_by(rail_rows, fn r -> {-r["usdc_atomic"], -r["count"], r["id"]} end)

    by_product =
      products_map
      |> Enum.map(fn {product, %{count: cnt, atomic: amt}} ->
        %{
          "product" => product,
          "count" => cnt,
          "usdc_atomic" => amt,
          "usdc" => format_usdc(amt)
        }
      end)
      |> Enum.sort_by(fn p -> {-p["usdc_atomic"], -p["count"], p["product"]} end)

    total_count = x402_count + mpp_count
    total_atomic = x402_atomic + mpp_atomic
    daily_30d = build_daily_30d(daily_map, total_atomic)

    %{
      "total_count" => total_count,
      "x402_count" => x402_count,
      "mpp_count" => mpp_count,
      "total_usdc_atomic" => total_atomic,
      "total_usdc" => format_usdc(total_atomic),
      "x402_usdc_atomic" => x402_atomic,
      "x402_usdc" => format_usdc(x402_atomic),
      "mpp_usdc_atomic" => mpp_atomic,
      "mpp_usdc" => format_usdc(mpp_atomic),
      "count_24h" => count_24h,
      "usdc_24h_atomic" => atomic_24h,
      "usdc_24h" => format_usdc(atomic_24h),
      "rails" => sorted_rails,
      "by_product" => by_product,
      "daily_30d" => daily_30d
    }
  end

  # --- Database readers (all read-only, fault-isolated) ---

  defp refresh_db(now_ms, live_events \\ nil) do
    live = live_events || read_live_buffer()
    data = query_all_sources(live)
    :ets.insert(@table, {:db_snapshot, data, now_ms})
    data
  end

  @doc false
  def maybe_refresh_async(now_ms, starter \\ &BoundedTask.start_child/1)
      when is_integer(now_ms) do
    ensure_table()

    last =
      case :ets.lookup(@table, :last_refresh_attempt) do
        [{:last_refresh_attempt, ts}] -> ts
        _ -> nil
      end

    if is_nil(last) or now_ms - last >= @refresh_throttle_ms do
      :ets.insert(@table, {:last_refresh_attempt, now_ms})

      starter.(fn ->
        refresh_db(System.monotonic_time(:millisecond))
      end)

      :triggered
    else
      :throttled
    end
  end

  defp query_all_sources(live_events) do
    if repo_ready?() do
      rp = query_regent_payments()
      pb = query_patchbay_receipts()
      tt = query_techtree_orders()

      all_recent =
        (rp.events ++ pb.events ++ tt.events)
        |> dedup_events()
        |> Enum.sort_by(& &1["settled_at"], :desc)

      events = Enum.take(all_recent, @max_events)
      recent_keys = MapSet.new(all_recent, &dedup_key/1)
      unmatched_live = Enum.reject(live_events, &MapSet.member?(recent_keys, dedup_key(&1)))
      persisted_keys = MapSet.union(recent_keys, query_persisted_live_keys(unmatched_live))

      rails =
        [rp.rails, pb.rails, tt.rails]
        |> Enum.reduce(%{}, &merge_rail_counts/2)

      products =
        [rp.products, pb.products, tt.products]
        |> Enum.reduce(%{}, &merge_rail_counts/2)

      daily =
        [rp.daily, pb.daily, tt.daily]
        |> Enum.reduce(%{}, &merge_daily_maps/2)

      %{
        events: events,
        persisted_keys: persisted_keys,
        rails: rails,
        products: products,
        daily: daily,
        count_24h: rp.count_24h + pb.count_24h + tt.count_24h,
        usdc_24h_atomic: rp.usdc_24h_atomic + pb.usdc_24h_atomic + tt.usdc_24h_atomic
      }
    else
      empty_source()
    end
  end

  defp query_persisted_live_keys([]), do: MapSet.new()

  defp query_persisted_live_keys(live_events) do
    %{rp_ids: rp_ids, pb_ids: pb_ids, tt_ids: tt_ids, tx_hashes: tx_hashes} =
      partition_live_lookups(live_events)

    [
      query_persisted_regent_payment_keys(rp_ids, tx_hashes),
      query_persisted_patchbay_keys(pb_ids, tx_hashes),
      query_persisted_techtree_keys(tt_ids, tx_hashes)
    ]
    |> Enum.reduce(MapSet.new(), &MapSet.union/2)
  end

  defp partition_live_lookups(live_events) do
    acc = %{rp_ids: [], pb_ids: [], tt_ids: [], tx_hashes: []}

    raw =
      Enum.reduce(live_events, acc, fn ev, state ->
        state = put_prefixed_id(state, ev["id"])

        case ev["tx_hash"] do
          tx when is_binary(tx) and tx != "" ->
            %{state | tx_hashes: [String.downcase(tx) | state.tx_hashes]}

          _ ->
            state
        end
      end)

    %{
      rp_ids: Enum.uniq(raw.rp_ids),
      pb_ids: Enum.uniq(raw.pb_ids),
      tt_ids: Enum.uniq(raw.tt_ids),
      tx_hashes: Enum.uniq(raw.tx_hashes)
    }
  end

  defp put_prefixed_id(state, "rp:" <> id) when id != "",
    do: %{state | rp_ids: [id | state.rp_ids]}

  defp put_prefixed_id(state, "pb:" <> id) when id != "",
    do: %{state | pb_ids: [id | state.pb_ids]}

  defp put_prefixed_id(state, "tt:" <> id) when id != "",
    do: %{state | tt_ids: [id | state.tt_ids]}

  defp put_prefixed_id(state, _id), do: state

  defp query_persisted_regent_payment_keys([], []), do: MapSet.new()

  defp query_persisted_regent_payment_keys(ids, tx_hashes) do
    case Repo.query(
           """
           SELECT r.id::text, r.network, r.transaction_hash
           FROM regent_payments.payment_receipts r
           WHERE r.paid_with = 'usdc'
             AND (r.id::text = ANY($1) OR LOWER(r.transaction_hash) = ANY($2))
           """,
           [ids, tx_hashes],
           timeout: @query_timeout_ms,
           log: false
         ) do
      {:ok, %{rows: rows}} ->
        rows_to_persisted_keys(rows, "rp:", &classify_public_network(&1, true))

      _ ->
        MapSet.new()
    end
  rescue
    _ -> MapSet.new()
  catch
    :exit, _ -> MapSet.new()
  end

  defp query_persisted_patchbay_keys([], []), do: MapSet.new()

  defp query_persisted_patchbay_keys(ids, tx_hashes) do
    case Repo.query(
           """
           SELECT r.id::text, r.network, r.transaction_hash
           FROM patchbay_app.payment_receipts r
           WHERE r.id::text = ANY($1) OR LOWER(r.transaction_hash) = ANY($2)
           """,
           [ids, tx_hashes],
           timeout: @query_timeout_ms,
           log: false
         ) do
      {:ok, %{rows: rows}} ->
        rows_to_persisted_keys(rows, "pb:", &classify_public_network(&1, true))

      _ ->
        MapSet.new()
    end
  rescue
    _ -> MapSet.new()
  catch
    :exit, _ -> MapSet.new()
  end

  defp query_persisted_techtree_keys([], []), do: MapSet.new()

  defp query_persisted_techtree_keys(ids, tx_hashes) do
    case Repo.query(
           """
           SELECT id::text, payment_reference, payment_transaction_hash
           FROM techtree_app.job_orders
           WHERE payment_transaction_hash IS NOT NULL
             AND (payment_rail IS NULL OR payment_rail != 'stripe_checkout')
             AND (payment_reference IS NULL OR payment_reference NOT LIKE 'stripe:%')
             AND (
               (offer IN ('skills-pilot-x402-v1', 'environments-uplift-v1', 'personal-agent-bench-v1', 'trace-autofa-v1') AND (payment_reference IS NULL OR payment_reference = ''))
               OR payment_reference LIKE 'base:x402:%'
               OR payment_reference LIKE 'tempo:mpp:%'
               OR payment_reference LIKE 'arc:x402:%'
               OR payment_reference LIKE 'arc:mpp:%'
               OR payment_reference LIKE 'arc:usdc:%'
             )
             AND (id::text = ANY($1) OR LOWER(payment_transaction_hash) = ANY($2))
           """,
           [ids, tx_hashes],
           timeout: @query_timeout_ms,
           log: false
         ) do
      {:ok, %{rows: rows}} ->
        rows_to_persisted_keys(rows, "tt:", &classify_techtree_rail(&1, true))

      _ ->
        MapSet.new()
    end
  rescue
    _ -> MapSet.new()
  catch
    :exit, _ -> MapSet.new()
  end

  defp rows_to_persisted_keys(rows, prefix, classifier) do
    rows
    |> Enum.flat_map(&row_to_persisted_keys(&1, prefix, classifier))
    |> MapSet.new()
  end

  defp row_to_persisted_keys([id, net_or_ref, tx], prefix, classifier) do
    case classifier.(net_or_ref) do
      {:ok, {_proto, _rail, net, _nl, _al}} -> persisted_key_entries(prefix, id, net, tx)
      :error -> []
    end
  end

  defp persisted_key_entries(prefix, id, net, tx) do
    id_entry = {:id, prefix <> to_string(id)}

    case normalize_tx_hash(tx) do
      nil -> [id_entry]
      norm_tx -> [id_entry, {:tx, net, norm_tx}]
    end
  end

  defp query_regent_payments do
    with {:ok, %{rows: rows}} <-
           Repo.query(
             """
             SELECT r.id::text, i.site, i.kind, r.network, r.asset, r.amount_atomic,
                    r.payer_address, r.transaction_hash, COALESCE(r.settled_at, r.inserted_at) AS settled_at
             FROM regent_payments.payment_receipts r
             JOIN regent_payments.payment_intents i ON i.id = r.payment_intent_id
             WHERE r.paid_with = 'usdc'
             ORDER BY COALESCE(r.settled_at, r.inserted_at) DESC
             LIMIT 40
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(
             """
             SELECT r.network,
                    i.site,
                    COUNT(*)::bigint,
                    COALESCE(SUM(r.amount_atomic), 0)::bigint,
                    COUNT(*) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours')::bigint,
                    COALESCE(SUM(r.amount_atomic) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours'), 0)::bigint
             FROM regent_payments.payment_receipts r
             JOIN regent_payments.payment_intents i ON i.id = r.payment_intent_id
             WHERE r.paid_with = 'usdc'
             GROUP BY r.network, i.site
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(
             """
             SELECT to_char(date_trunc('day', COALESCE(r.settled_at, r.inserted_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
                    r.network,
                    COUNT(*)::bigint,
                    COALESCE(SUM(r.amount_atomic), 0)::bigint
             FROM regent_payments.payment_receipts r
             WHERE r.paid_with = 'usdc'
               AND COALESCE(r.settled_at, r.inserted_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
             GROUP BY 1, 2
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ) do
      build_regent_payments_source(rows, agg_rows, daily_rows)
    else
      _ -> empty_source()
    end
  rescue
    error ->
      Logger.debug("payment stream regent_payments query skipped: #{Exception.message(error)}")
      empty_source()
  catch
    :exit, _ -> empty_source()
  end

  @doc false
  def build_regent_payments_source(rows, agg_rows, daily_rows) do
    events =
      Enum.flat_map(rows, fn [id, site, kind, network, _asset, amount, payer, tx, settled_at] ->
        with {:ok, {protocol, rail, network_id, network_label, asset_label}} <-
               classify_public_network(network, true),
             {:ok, normalized} <-
               normalize_legacy_public_attrs(:legacy_regent_payments_usdc, %{}, %{
                 id: "rp:" <> to_string(id),
                 protocol: protocol,
                 rail: rail,
                 network: network_id,
                 network_label: network_label,
                 asset: asset_label,
                 amount_atomic: to_pos_int(amount),
                 product: product_label(site),
                 action: action_label(kind),
                 payer: truncate_address(payer),
                 tx_hash: normalize_tx_hash(tx),
                 paid_with: "usdc",
                 settled_at: settled_at
               }),
             %{} = ev <- build_event(normalized) do
          [ev]
        else
          _ -> []
        end
      end)

    {rails, products, c24, a24} =
      Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, &accumulate_regent_payment_agg/2)

    daily =
      Enum.reduce(daily_rows, %{}, fn [day, network, cnt, amt], dm ->
        case classify_public_network(network, true) do
          {:ok, {proto, _rail, _net, _nl, _al}} ->
            add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))

          :error ->
            dm
        end
      end)

    %{
      events: events,
      rails: rails,
      products: products,
      daily: daily,
      count_24h: c24,
      usdc_24h_atomic: a24
    }
  end

  defp query_patchbay_receipts do
    with {:ok, %{rows: rows}} <-
           Repo.query(
             """
             SELECT r.id::text, i.kind, r.network, r.amount_atomic,
                    r.payer_address, r.transaction_hash, COALESCE(r.settled_at, r.inserted_at) AS settled_at
             FROM patchbay_app.payment_receipts r
             LEFT JOIN patchbay_app.payment_intents i ON i.id = r.payment_intent_id
             ORDER BY COALESCE(r.settled_at, r.inserted_at) DESC
             LIMIT 40
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(
             """
             SELECT r.network,
                    COUNT(*)::bigint,
                    COALESCE(SUM(r.amount_atomic), 0)::bigint,
                    COUNT(*) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours')::bigint,
                    COALESCE(SUM(r.amount_atomic) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours'), 0)::bigint
             FROM patchbay_app.payment_receipts r
             GROUP BY r.network
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(
             """
             SELECT to_char(date_trunc('day', COALESCE(r.settled_at, r.inserted_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
                    r.network,
                    COUNT(*)::bigint,
                    COALESCE(SUM(r.amount_atomic), 0)::bigint
             FROM patchbay_app.payment_receipts r
             WHERE COALESCE(r.settled_at, r.inserted_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
             GROUP BY 1, 2
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ) do
      build_patchbay_source(rows, agg_rows, daily_rows)
    else
      _ -> empty_source()
    end
  rescue
    error ->
      Logger.debug("payment stream patchbay_app query skipped: #{Exception.message(error)}")
      empty_source()
  catch
    :exit, _ -> empty_source()
  end

  @doc false
  def build_patchbay_source(rows, agg_rows, daily_rows) do
    events =
      Enum.flat_map(rows, fn [id, kind, network, amount, payer, tx, settled_at] ->
        with {:ok, {protocol, rail, network_id, network_label, asset_label}} <-
               classify_public_network(network, true),
             {:ok, normalized} <-
               normalize_legacy_public_attrs(:legacy_patchbay_x402, %{}, %{
                 id: "pb:" <> to_string(id),
                 protocol: protocol,
                 rail: rail,
                 network: network_id,
                 network_label: network_label,
                 asset: asset_label,
                 amount_atomic: to_pos_int(amount),
                 product: "Patchbay",
                 action: action_label(kind),
                 payer: truncate_address(payer),
                 tx_hash: normalize_tx_hash(tx),
                 settled_at: settled_at
               }),
             %{} = ev <- build_event(normalized) do
          [ev]
        else
          _ -> []
        end
      end)

    {rails, products, c24, a24} =
      Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, &accumulate_patchbay_agg/2)

    daily =
      Enum.reduce(daily_rows, %{}, fn [day, network, cnt, amt], dm ->
        case classify_public_network(network, true) do
          {:ok, {proto, _rail, _net, _nl, _al}} ->
            add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))

          :error ->
            dm
        end
      end)

    %{
      events: events,
      rails: rails,
      products: products,
      daily: daily,
      count_24h: c24,
      usdc_24h_atomic: a24
    }
  end

  defp query_techtree_orders do
    with {:ok, %{rows: rows}} <-
           Repo.query(
             """
             SELECT id::text, lane, payment_reference,
                    COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000)::bigint AS amount_atomic,
                    payer_wallet, payment_transaction_hash,
                    COALESCE(paid_at, requested_at) AS settled_at
             FROM techtree_app.job_orders
             WHERE payment_transaction_hash IS NOT NULL
               AND (payment_rail IS NULL OR payment_rail != 'stripe_checkout')
               AND (payment_reference IS NULL OR payment_reference NOT LIKE 'stripe:%')
               AND (
                 (offer IN ('skills-pilot-x402-v1', 'environments-uplift-v1', 'personal-agent-bench-v1', 'trace-autofa-v1') AND (payment_reference IS NULL OR payment_reference = ''))
                 OR payment_reference LIKE 'base:x402:%'
                 OR payment_reference LIKE 'tempo:mpp:%'
                 OR payment_reference LIKE 'arc:x402:%'
                 OR payment_reference LIKE 'arc:mpp:%'
                 OR payment_reference LIKE 'arc:usdc:%'
               )
             ORDER BY COALESCE(paid_at, requested_at) DESC
             LIMIT 40
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(
             """
             SELECT
               CASE
                 WHEN payment_reference LIKE 'tempo:mpp:%' THEN 'tempo_mpp'
                 WHEN payment_reference LIKE 'arc:mpp:%' THEN 'arc_mpp'
                 WHEN payment_reference LIKE 'arc:x402:%' THEN 'arc_x402'
                 WHEN payment_reference LIKE 'arc:usdc:%' THEN 'arc_usdc'
                 ELSE 'base_x402'
               END AS rail,
               COUNT(*)::bigint,
               COALESCE(SUM(COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000)), 0)::bigint,
               COUNT(*) FILTER (WHERE COALESCE(paid_at, requested_at) >= NOW() - INTERVAL '24 hours')::bigint,
               COALESCE(SUM(COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000))
                 FILTER (WHERE COALESCE(paid_at, requested_at) >= NOW() - INTERVAL '24 hours'), 0)::bigint
             FROM techtree_app.job_orders
             WHERE payment_transaction_hash IS NOT NULL
               AND (payment_rail IS NULL OR payment_rail != 'stripe_checkout')
               AND (payment_reference IS NULL OR payment_reference NOT LIKE 'stripe:%')
               AND (
                 (offer IN ('skills-pilot-x402-v1', 'environments-uplift-v1', 'personal-agent-bench-v1', 'trace-autofa-v1') AND (payment_reference IS NULL OR payment_reference = ''))
                 OR payment_reference LIKE 'base:x402:%'
                 OR payment_reference LIKE 'tempo:mpp:%'
                 OR payment_reference LIKE 'arc:x402:%'
                 OR payment_reference LIKE 'arc:mpp:%'
                 OR payment_reference LIKE 'arc:usdc:%'
               )
             GROUP BY 1
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(
             """
             SELECT to_char(date_trunc('day', COALESCE(paid_at, requested_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
               CASE
                 WHEN payment_reference LIKE 'tempo:mpp:%' OR payment_reference LIKE 'arc:mpp:%' THEN 'mpp'
                 ELSE 'x402'
               END AS proto,
               COUNT(*)::bigint,
               COALESCE(SUM(COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000)), 0)::bigint
             FROM techtree_app.job_orders
             WHERE payment_transaction_hash IS NOT NULL
               AND (payment_rail IS NULL OR payment_rail != 'stripe_checkout')
               AND (payment_reference IS NULL OR payment_reference NOT LIKE 'stripe:%')
               AND (
                 (offer IN ('skills-pilot-x402-v1', 'environments-uplift-v1', 'personal-agent-bench-v1', 'trace-autofa-v1') AND (payment_reference IS NULL OR payment_reference = ''))
                 OR payment_reference LIKE 'base:x402:%'
                 OR payment_reference LIKE 'tempo:mpp:%'
                 OR payment_reference LIKE 'arc:x402:%'
                 OR payment_reference LIKE 'arc:mpp:%'
                 OR payment_reference LIKE 'arc:usdc:%'
               )
               AND COALESCE(paid_at, requested_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
             GROUP BY 1, 2
             """,
             [],
             timeout: @query_timeout_ms,
             log: false
           ) do
      build_techtree_source(rows, agg_rows, daily_rows)
    else
      _ -> empty_source()
    end
  rescue
    error ->
      Logger.debug("payment stream techtree_app query skipped: #{Exception.message(error)}")
      empty_source()
  catch
    :exit, _ -> empty_source()
  end

  @doc false
  def build_techtree_source(rows, agg_rows, daily_rows) do
    events =
      Enum.flat_map(rows, fn [id, lane, ref, amount, payer, tx, settled_at] ->
        with {:ok, {protocol, rail, network, network_label, asset_label}} <-
               classify_techtree_rail(ref, true),
             {:ok, normalized} <-
               normalize_legacy_public_attrs(
                 :legacy_techtree_x402_mpp,
                 %{payment_reference: ref},
                 %{
                   id: "tt:" <> to_string(id),
                   protocol: protocol,
                   rail: rail,
                   network: network,
                   network_label: network_label,
                   asset: asset_label,
                   amount_atomic: to_pos_int(amount),
                   product: "Techtree",
                   action: techtree_action_label(lane),
                   payer: truncate_address(payer),
                   tx_hash: normalize_tx_hash(tx),
                   payment_reference: ref,
                   settled_at: settled_at
                 }
               ),
             %{} = ev <- build_event(normalized) do
          [ev]
        else
          _ -> []
        end
      end)

    {rails, products, c24, a24} =
      Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, &accumulate_techtree_agg/2)

    daily =
      Enum.reduce(daily_rows, %{}, fn [day, proto, cnt, amt], dm ->
        if is_binary(proto) and MapSet.member?(@allowed_public_protocols, proto) do
          add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))
        else
          dm
        end
      end)

    %{
      events: events,
      rails: rails,
      products: products,
      daily: daily,
      count_24h: c24,
      usdc_24h_atomic: a24
    }
  end

  # --- Normalization helpers ---

  defp accumulate_regent_payment_agg([network, site, cnt, amt, cnt24, amt24], {rm, pm, c, a}) do
    case classify_public_network(network, true) do
      {:ok, {_proto, rail, _net, _nl, _al}} ->
        rm = add_bucket_count(rm, rail, cnt, amt)
        pm = add_bucket_count(pm, product_label(site), cnt, amt)
        {rm, pm, c + to_int(cnt24), a + to_int(amt24)}

      :error ->
        {rm, pm, c, a}
    end
  end

  defp accumulate_patchbay_agg([network, cnt, amt, cnt24, amt24], {rm, pm, c, a}) do
    case classify_public_network(network, true) do
      {:ok, {_proto, rail, _net, _nl, _al}} ->
        rm = add_bucket_count(rm, rail, cnt, amt)
        pm = add_bucket_count(pm, "Patchbay", cnt, amt)
        {rm, pm, c + to_int(cnt24), a + to_int(amt24)}

      :error ->
        {rm, pm, c, a}
    end
  end

  defp accumulate_techtree_agg([rail, cnt, amt, cnt24, amt24], {rm, pm, c, a}) do
    if is_binary(rail) and MapSet.member?(@allowed_public_rails, rail) do
      rm = add_bucket_count(rm, rail, cnt, amt)
      pm = add_bucket_count(pm, "Techtree", cnt, amt)
      {rm, pm, c + to_int(cnt24), a + to_int(amt24)}
    else
      {rm, pm, c, a}
    end
  end

  defp add_bucket_count(map, key, cnt, amt) do
    count = to_int(cnt)
    atomic = to_int(amt)

    Map.update(map, key, %{count: count, atomic: atomic}, fn prev ->
      %{count: prev.count + count, atomic: prev.atomic + atomic}
    end)
  end

  @doc false
  def normalize_legacy_public_attrs(producer, raw_meta, event_attrs)
      when is_atom(producer) and is_map(raw_meta) and is_map(event_attrs) do
    if valid_legacy_public_meta?(producer, raw_meta) do
      normalized = merge_legacy_visibility(event_attrs, raw_meta)
      if public_stream_eligible?(normalized), do: {:ok, normalized}, else: :error
    else
      :error
    end
  end

  def normalize_legacy_public_attrs(_, _, _), do: :error

  defp valid_legacy_public_meta?(producer, raw_meta) do
    MapSet.member?(@allowed_legacy_public_producers, producer) and
      not truthy_private_flag?(raw_meta) and
      not private_rail_or_reference?(raw_meta) and
      not has_non_allowlisted_override?(raw_meta, [:rail, "rail"], @allowed_public_rails) and
      not has_non_allowlisted_override?(
        raw_meta,
        [:protocol, "protocol"],
        @allowed_public_protocols
      )
  end

  defp merge_legacy_visibility(event_attrs, raw_meta) do
    raw_vis =
      [:receipt_visibility, "receipt_visibility", :visibility, "visibility"]
      |> Enum.map(&Map.get(raw_meta, &1))
      |> Enum.reject(&is_nil/1)

    case raw_vis do
      [] ->
        Map.put(event_attrs, :visibility, "public_stream_allowed")

      _ ->
        event_attrs
        |> maybe_put_key(:receipt_visibility, Map.get(raw_meta, :receipt_visibility))
        |> maybe_put_key("receipt_visibility", Map.get(raw_meta, "receipt_visibility"))
        |> maybe_put_key(:visibility, Map.get(raw_meta, :visibility))
        |> maybe_put_key("visibility", Map.get(raw_meta, "visibility"))
    end
  end

  defp maybe_put_key(map, _key, nil), do: map
  defp maybe_put_key(map, key, value), do: Map.put(map, key, value)

  defp has_non_allowlisted_override?(map, keys, allowlist) do
    keys
    |> Enum.map(&Map.get(map, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.any?(fn val ->
      normalized = val |> to_string() |> String.trim() |> String.downcase()
      not MapSet.member?(allowlist, normalized)
    end)
  end

  defp build_event(attrs) do
    amount = to_pos_int(Map.get(attrs, :amount_atomic))
    protocol = Map.get(attrs, :protocol)
    rail = Map.get(attrs, :rail)

    if amount <= 0 or not public_stream_eligible?(attrs) do
      nil
    else
      network = Map.get(attrs, :network) || "eip155:8453"
      tx_hash = normalize_tx_hash(Map.get(attrs, :tx_hash))
      settled_at = format_timestamp(Map.get(attrs, :settled_at))

      %{
        "id" => to_string(Map.get(attrs, :id) || unique_id()),
        "protocol" => to_string(protocol),
        "rail" => to_string(rail),
        "network" => network,
        "network_label" => to_string(Map.get(attrs, :network_label) || "Base"),
        "asset" => to_string(Map.get(attrs, :asset) || "USDC"),
        "amount_atomic" => amount,
        "amount_usdc" => format_usdc(amount),
        "product" => to_string(Map.get(attrs, :product) || "Regents"),
        "action" => to_string(Map.get(attrs, :action) || "Paid action"),
        "payer" => Map.get(attrs, :payer),
        "tx_hash" => tx_hash,
        "tx_short" => truncate_tx(tx_hash),
        "explorer_url" => explorer_url(network, tx_hash),
        "settled_at" => settled_at
      }
    end
  end

  defp classify_techtree_rail("tempo:mpp:" <> _, _allow_nil_base),
    do: {:ok, {"mpp", "tempo_mpp", "eip155:4217", "Tempo", "USDC.e"}}

  defp classify_techtree_rail("arc:mpp:" <> _, _allow_nil_base),
    do: {:ok, {"mpp", "arc_mpp", "eip155:5042", "Arc", "USDC"}}

  defp classify_techtree_rail("arc:x402:" <> _, _allow_nil_base),
    do: {:ok, {"x402", "arc_x402", "eip155:5042", "Arc", "USDC"}}

  defp classify_techtree_rail("arc:usdc:" <> _, _allow_nil_base),
    do: {:ok, {"x402", "arc_usdc", "eip155:5042", "Arc", "USDC"}}

  defp classify_techtree_rail("base:x402:" <> _, _allow_nil_base),
    do: {:ok, {"x402", "base_x402", "eip155:8453", "Base", "USDC"}}

  defp classify_techtree_rail(ref, true) when ref in [nil, ""],
    do: {:ok, {"x402", "base_x402", "eip155:8453", "Base", "USDC"}}

  defp classify_techtree_rail(_, _), do: :error

  defp truthy_private_flag?(attrs) do
    Enum.any?([:private, "private", :shielded, "shielded", :is_private, "is_private"], fn k ->
      truthy_flag?(Map.get(attrs, k))
    end)
  end

  defp truthy_flag?(true), do: true
  defp truthy_flag?(1), do: true
  defp truthy_flag?(val) when val in [:yes, :on], do: true

  defp truthy_flag?(val) when is_binary(val) do
    normalized = val |> String.trim() |> String.downcase()
    normalized in ["true", "1", "yes", "on"]
  end

  defp truthy_flag?(_), do: false

  defp explicit_public_visibility?(attrs) do
    values =
      [:receipt_visibility, "receipt_visibility", :visibility, "visibility"]
      |> Enum.map(&Map.get(attrs, &1))
      |> Enum.reject(&is_nil/1)

    values != [] and
      Enum.all?(values, fn val ->
        normalized = val |> to_string() |> String.trim() |> String.downcase()
        MapSet.member?(@allowed_public_visibilities, normalized)
      end)
  end

  defp allowlisted_public_rail?(attrs) do
    values =
      [:rail, "rail"]
      |> Enum.map(&Map.get(attrs, &1))
      |> Enum.reject(&is_nil/1)

    values != [] and
      Enum.all?(values, fn val ->
        normalized = val |> to_string() |> String.trim() |> String.downcase()
        MapSet.member?(@allowed_public_rails, normalized)
      end)
  end

  defp allowlisted_public_protocol?(attrs) do
    values =
      [:protocol, "protocol"]
      |> Enum.map(&Map.get(attrs, &1))
      |> Enum.reject(&is_nil/1)

    values != [] and
      Enum.all?(values, fn val ->
        normalized = val |> to_string() |> String.trim() |> String.downcase()
        MapSet.member?(@allowed_public_protocols, normalized)
      end)
  end

  defp private_rail_or_reference?(attrs) do
    candidates = [
      Map.get(attrs, :rail),
      Map.get(attrs, "rail"),
      Map.get(attrs, :protocol),
      Map.get(attrs, "protocol"),
      Map.get(attrs, :network),
      Map.get(attrs, "network"),
      Map.get(attrs, :asset),
      Map.get(attrs, "asset"),
      Map.get(attrs, :paid_with),
      Map.get(attrs, "paid_with"),
      Map.get(attrs, :payment_reference),
      Map.get(attrs, "payment_reference")
    ]

    Enum.any?(candidates, fn
      nil ->
        false

      val ->
        lower = val |> to_string() |> String.trim() |> String.downcase()

        Enum.any?(@private_rail_tokens, &String.contains?(lower, &1)) or
          Regex.match?(~r/(?:\A|[:_\-\/\s])zec(?:\z|[:_\-\/\s])/, lower)
    end)
  end

  defp classify_public_network("eip155:8453", _allow_nil_base),
    do: {:ok, {"x402", "base_x402", "eip155:8453", "Base", "USDC"}}

  defp classify_public_network("eip155:4217", _allow_nil_base),
    do: {:ok, {"mpp", "tempo_mpp", "eip155:4217", "Tempo", "USDC.e"}}

  defp classify_public_network("eip155:5042", _allow_nil_base),
    do: {:ok, {"x402", "arc_x402", "eip155:5042", "Arc", "USDC"}}

  defp classify_public_network(nil, true),
    do: {:ok, {"x402", "base_x402", "eip155:8453", "Base", "USDC"}}

  defp classify_public_network(_, _), do: :error

  defp rail_meta("tempo_mpp"),
    do: %{label: "Tempo · MPP", protocol: "mpp", network_label: "Tempo"}

  defp rail_meta("arc_mpp"), do: %{label: "Arc · MPP", protocol: "mpp", network_label: "Arc"}
  defp rail_meta("arc_x402"), do: %{label: "Arc · x402", protocol: "x402", network_label: "Arc"}
  defp rail_meta("arc_usdc"), do: %{label: "Arc · x402", protocol: "x402", network_label: "Arc"}
  defp rail_meta(_), do: %{label: "Base · x402", protocol: "x402", network_label: "Base"}

  defp product_label(site) do
    case site |> to_string() |> String.downcase() do
      "patchbay" -> "Patchbay"
      "techtree" -> "Techtree"
      "keyfleet" -> "Keyfleet"
      "autolaunch" -> "Autolaunch"
      "cloak" -> "Cloak"
      _ -> "Regents"
    end
  end

  defp action_label(kind) do
    case kind |> to_string() |> String.downcase() do
      "special_post" -> "Priority report"
      "agent_tip" -> "Agent tip"
      "jev_assist" -> "Assist run"
      "assist" -> "Assist run"
      "skill_uplift" -> "Skill Uplift"
      _ -> "Paid action"
    end
  end

  defp techtree_action_label(lane) do
    case lane |> to_string() |> String.downcase() do
      "skills" -> "Skill Uplift"
      "evals" -> "Eval Suite"
      "environments" -> "RL Environment"
      "models" -> "Model Training"
      "forecasting" -> "Forecasting"
      "model_climb" -> "Model Climb"
      _ -> "Skill Uplift"
    end
  end

  defp dedup_events(events) do
    events
    |> Enum.reduce({MapSet.new(), []}, fn ev, {seen, acc} ->
      key = dedup_key(ev)

      if MapSet.member?(seen, key),
        do: {seen, acc},
        else: {MapSet.put(seen, key), [ev | acc]}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp dedup_key(%{"network" => net, "tx_hash" => tx}) when is_binary(tx) and tx != "",
    do: {:tx, net, tx}

  defp dedup_key(%{"id" => id}), do: {:id, id}

  defp merge_rail_counts(a, b) do
    Map.merge(a, b, fn _k, v1, v2 ->
      %{count: v1.count + v2.count, atomic: v1.atomic + v2.atomic}
    end)
  end

  defp add_daily_bucket(map, day, proto, count, atomic) when is_binary(day) do
    entry =
      Map.get(map, day, %{x402_atomic: 0, mpp_atomic: 0, count: 0})

    updated =
      if proto == "mpp" do
        %{entry | mpp_atomic: entry.mpp_atomic + atomic, count: entry.count + count}
      else
        %{entry | x402_atomic: entry.x402_atomic + atomic, count: entry.count + count}
      end

    Map.put(map, day, updated)
  end

  defp add_daily_bucket(map, _day, _proto, _count, _atomic), do: map

  defp merge_daily_maps(a, b) do
    Map.merge(a, b, fn _day, v1, v2 ->
      %{
        x402_atomic: v1.x402_atomic + v2.x402_atomic,
        mpp_atomic: v1.mpp_atomic + v2.mpp_atomic,
        count: v1.count + v2.count
      }
    end)
  end

  defp build_daily_30d(daily_map, total_all_time_atomic) do
    today = Date.utc_today()
    days = for offset <- 29..0//-1, do: Date.to_iso8601(Date.add(today, -offset))

    window_sum =
      Enum.reduce(days, 0, fn day, acc ->
        case Map.get(daily_map, day) do
          %{x402_atomic: x, mpp_atomic: m} -> acc + x + m
          _ -> acc
        end
      end)

    baseline = max(total_all_time_atomic - window_sum, 0)

    {rows, _cum} =
      Enum.map_reduce(days, baseline, fn day, cum ->
        bucket = Map.get(daily_map, day, %{x402_atomic: 0, mpp_atomic: 0, count: 0})
        day_total = bucket.x402_atomic + bucket.mpp_atomic
        next_cum = cum + day_total

        row = %{
          "date" => day,
          "x402_usdc_atomic" => bucket.x402_atomic,
          "mpp_usdc_atomic" => bucket.mpp_atomic,
          "total_usdc_atomic" => day_total,
          "total_usdc" => format_usdc(day_total),
          "cumulative_usdc_atomic" => next_cum,
          "cumulative_usdc" => format_usdc(next_cum),
          "count" => bucket.count
        }

        {row, next_cum}
      end)

    rows
  end

  defp normalize_tx_hash(tx) when is_binary(tx) do
    trimmed = String.trim(tx)
    if Regex.match?(@tx_hash_pattern, trimmed), do: String.downcase(trimmed), else: nil
  end

  defp normalize_tx_hash(_), do: nil

  defp format_timestamp(%DateTime{} = dt),
    do: dt |> DateTime.truncate(:second) |> DateTime.to_iso8601()

  defp format_timestamp(%NaiveDateTime{} = ndt) do
    ndt
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp format_timestamp(str) when is_binary(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} -> format_timestamp(dt)
      _ -> DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    end
  end

  defp format_timestamp(_),
    do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

  defp trim_usdc_fraction(<<a, b, rest::binary>>) do
    trimmed_rest = String.trim_trailing(rest, "0")
    <<a, b>> <> trimmed_rest
  end

  defp format_commas(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map(&Enum.reverse/1)
    |> Enum.reverse()
    |> Enum.map_join(",", &Enum.join/1)
  end

  defp empty_source do
    %{
      events: [],
      persisted_keys: MapSet.new(),
      rails: %{},
      products: %{},
      daily: %{},
      count_24h: 0,
      usdc_24h_atomic: 0
    }
  end

  defp to_pos_int(n) when is_integer(n) and n > 0, do: n
  defp to_pos_int(%Decimal{} = d), do: d |> Decimal.to_integer() |> max(0)
  defp to_pos_int(_), do: 0

  defp to_int(n) when is_integer(n) and n >= 0, do: n
  defp to_int(%Decimal{} = d), do: d |> Decimal.to_integer() |> max(0)
  defp to_int(_), do: 0

  defp repo_ready?, do: not is_nil(Process.whereis(Repo))

  defp ensure_table do
    EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

  defp read_cached_db_entry do
    case :ets.lookup(@table, :db_snapshot) do
      [{:db_snapshot, data, fetched_at}] -> {:ok, data, fetched_at}
      _ -> :miss
    end
  end

  defp read_cached_db do
    case read_cached_db_entry() do
      {:ok, data, _fetched_at} -> data
      :miss -> empty_source()
    end
  end

  defp read_live_buffer do
    :ets.select(@table, [{{{:live_event, :"$1"}, :"$2"}, [], [{{:"$1", :"$2"}}]}])
    |> Enum.sort_by(&elem(&1, 0), :desc)
    |> Enum.map(&elem(&1, 1))
    |> dedup_events()
    |> Enum.take(@max_live_buffer)
  end

  defp trim_and_read_live_buffer do
    entries =
      :ets.select(@table, [{{{:live_event, :"$1"}, :"$2"}, [], [{{:"$1", :"$2"}}]}])
      |> Enum.sort_by(&elem(&1, 0), :desc)

    if length(entries) > @max_live_buffer do
      entries
      |> Enum.drop(@max_live_buffer)
      |> Enum.each(fn {seq, _event} -> :ets.delete(@table, {:live_event, seq}) end)
    end

    entries
    |> Enum.map(&elem(&1, 1))
    |> dedup_events()
    |> Enum.take(@max_live_buffer)
  end

  defp unique_id, do: Integer.to_string(System.unique_integer([:positive, :monotonic]))
end
