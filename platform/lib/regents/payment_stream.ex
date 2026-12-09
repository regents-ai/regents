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
                                 "publicstreamallowed"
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
    "0zk"
  ]

  @doc """
  Fail-closed boundary ensuring private/shielded settlements (Privacy Pools v2,
  RAILGUN, Zcash, leanPCS, or receipts marked with private visibility) NEVER
  enter the public `Regents.PaymentStream`.

  Address truncation alone does not preserve unlinkability when amount,
  timestamp, product/action, and transaction hash are broadcast publicly.
  """
  @spec public_stream_eligible?(map()) :: boolean()
  def public_stream_eligible?(attrs) when is_map(attrs) do
    cond do
      truthy_private_flag?(attrs) ->
        false

      private_visibility?(attrs) ->
        false

      private_rail_or_reference?(attrs) ->
        false

      true ->
        true
    end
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
    paid_with = to_string(Map.get(metadata, :paid_with, "usdc"))

    if paid_with == "usdc" and public_stream_eligible?(metadata) do
      network = Map.get(metadata, :network) || "eip155:8453"
      {protocol, rail, network_label, asset} = classify_network(network)
      tx_hash = normalize_tx_hash(Map.get(metadata, :transaction_hash))

      record_live(%{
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
        tx_hash: tx_hash,
        visibility: Map.get(metadata, :receipt_visibility) || Map.get(metadata, :visibility),
        settled_at: Map.get(metadata, :settled_at) || DateTime.utc_now()
      })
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
    if public_stream_eligible?(metadata) do
      reference = Map.get(metadata, :payment_reference)
      {protocol, rail, network, network_label, asset} = classify_techtree_rail(reference)
      tx_hash = normalize_tx_hash(Map.get(metadata, :transaction_hash))

      record_live(%{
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
        tx_hash: tx_hash,
        visibility: Map.get(metadata, :receipt_visibility) || Map.get(metadata, :visibility),
        payment_reference: reference,
        settled_at: Map.get(metadata, :paid_at) || DateTime.utc_now()
      })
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
    if public_stream_eligible?(metadata) do
      network = Map.get(metadata, :network) || "eip155:8453"
      {protocol, rail, network_label, asset} = classify_network(network)
      tx_hash = normalize_tx_hash(Map.get(metadata, :transaction_hash))

      record_live(%{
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
        visibility: Map.get(metadata, :receipt_visibility) || Map.get(metadata, :visibility),
        settled_at: Map.get(metadata, :settled_at) || DateTime.utc_now()
      })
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
        live = read_live_buffer()

        updated_live =
          [event | live]
          |> dedup_events()
          |> Enum.take(@max_live_buffer)

        :ets.insert(@table, {:live_events, updated_live})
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
    now_ms = System.monotonic_time(:millisecond)
    live = read_live_buffer()

    db =
      if Keyword.get(opts, :fresh, false) do
        refresh_db(now_ms)
      else
        case read_cached_db_entry() do
          {:ok, data, fetched_at} when now_ms - fetched_at < @fresh_ttl_ms ->
            data

          {:ok, data, fetched_at} when now_ms - fetched_at < @stale_ttl_ms ->
            maybe_refresh_async(now_ms)
            data

          _miss_or_expired ->
            refresh_db(now_ms)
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
    db_keys = MapSet.new(db_events, &dedup_key/1)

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

  defp refresh_db(now_ms) do
    data = query_all_sources()
    :ets.insert(@table, {:db_snapshot, data, now_ms})
    data
  end

  defp maybe_refresh_async(now_ms) do
    last =
      case :ets.lookup(@table, :last_refresh_attempt) do
        [{:last_refresh_attempt, ts}] -> ts
        _ -> 0
      end

    if now_ms - last >= @refresh_throttle_ms do
      :ets.insert(@table, {:last_refresh_attempt, now_ms})

      Task.start(fn ->
        refresh_db(System.monotonic_time(:millisecond))
      end)
    end

    :ok
  end

  defp query_all_sources do
    if not repo_ready?() do
      empty_source()
    else
      rp = query_regent_payments()
      pb = query_patchbay_receipts()
      tt = query_techtree_orders()

      events =
        (rp.events ++ pb.events ++ tt.events)
        |> dedup_events()
        |> Enum.sort_by(& &1["settled_at"], :desc)
        |> Enum.take(@max_events)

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
        rails: rails,
        products: products,
        daily: daily,
        count_24h: rp.count_24h + pb.count_24h + tt.count_24h,
        usdc_24h_atomic: rp.usdc_24h_atomic + pb.usdc_24h_atomic + tt.usdc_24h_atomic
      }
    end
  end

  defp query_regent_payments do
    rows_sql = """
    SELECT r.id::text, i.site, i.kind, r.network, r.asset, r.amount_atomic,
           r.payer_address, r.transaction_hash, COALESCE(r.settled_at, r.inserted_at) AS settled_at
    FROM regent_payments.payment_receipts r
    JOIN regent_payments.payment_intents i ON i.id = r.payment_intent_id
    WHERE r.paid_with = 'usdc'
    ORDER BY COALESCE(r.settled_at, r.inserted_at) DESC
    LIMIT 40
    """

    agg_sql = """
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
    """

    daily_sql = """
    SELECT to_char(date_trunc('day', COALESCE(r.settled_at, r.inserted_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
           r.network,
           COUNT(*)::bigint,
           COALESCE(SUM(r.amount_atomic), 0)::bigint
    FROM regent_payments.payment_receipts r
    WHERE r.paid_with = 'usdc'
      AND COALESCE(r.settled_at, r.inserted_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
    GROUP BY 1, 2
    """

    with {:ok, %{rows: rows}} <- Repo.query(rows_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(agg_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(daily_sql, [], timeout: @query_timeout_ms, log: false) do
      events =
        Enum.flat_map(rows, fn [id, site, kind, network, _asset, amount, payer, tx, settled_at] ->
          {protocol, rail, network_label, asset_label} = classify_network(network)

          case build_event(%{
                 id: "rp:" <> id,
                 protocol: protocol,
                 rail: rail,
                 network: network || "eip155:8453",
                 network_label: network_label,
                 asset: asset_label,
                 amount_atomic: to_pos_int(amount),
                 product: product_label(site),
                 action: action_label(kind),
                 payer: truncate_address(payer),
                 tx_hash: normalize_tx_hash(tx),
                 settled_at: settled_at
               }) do
            nil -> []
            ev -> [ev]
          end
        end)

      {rails, products, c24, a24} =
        Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, fn [network, site, cnt, amt, cnt24, amt24],
                                                   {rm, pm, c, a} ->
          {_proto, rail, _nl, _al} = classify_network(network)
          prod = product_label(site)

          rm =
            Map.update(rm, rail, %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          pm =
            Map.update(pm, prod, %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          {rm, pm, c + to_int(cnt24), a + to_int(amt24)}
        end)

      daily =
        Enum.reduce(daily_rows, %{}, fn [day, network, cnt, amt], dm ->
          {proto, _rail, _nl, _al} = classify_network(network)
          add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))
        end)

      %{
        events: events,
        rails: rails,
        products: products,
        daily: daily,
        count_24h: c24,
        usdc_24h_atomic: a24
      }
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

  defp query_patchbay_receipts do
    rows_sql = """
    SELECT r.id::text, i.kind, r.network, r.amount_atomic,
           r.payer_address, r.transaction_hash, COALESCE(r.settled_at, r.inserted_at) AS settled_at
    FROM patchbay_app.payment_receipts r
    LEFT JOIN patchbay_app.payment_intents i ON i.id = r.payment_intent_id
    ORDER BY COALESCE(r.settled_at, r.inserted_at) DESC
    LIMIT 40
    """

    agg_sql = """
    SELECT r.network,
           COUNT(*)::bigint,
           COALESCE(SUM(r.amount_atomic), 0)::bigint,
           COUNT(*) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours')::bigint,
           COALESCE(SUM(r.amount_atomic) FILTER (WHERE COALESCE(r.settled_at, r.inserted_at) >= NOW() - INTERVAL '24 hours'), 0)::bigint
    FROM patchbay_app.payment_receipts r
    GROUP BY r.network
    """

    daily_sql = """
    SELECT to_char(date_trunc('day', COALESCE(r.settled_at, r.inserted_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
           r.network,
           COUNT(*)::bigint,
           COALESCE(SUM(r.amount_atomic), 0)::bigint
    FROM patchbay_app.payment_receipts r
    WHERE COALESCE(r.settled_at, r.inserted_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
    GROUP BY 1, 2
    """

    with {:ok, %{rows: rows}} <- Repo.query(rows_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(agg_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(daily_sql, [], timeout: @query_timeout_ms, log: false) do
      events =
        Enum.flat_map(rows, fn [id, kind, network, amount, payer, tx, settled_at] ->
          {protocol, rail, network_label, asset_label} = classify_network(network)

          case build_event(%{
                 id: "pb:" <> id,
                 protocol: protocol,
                 rail: rail,
                 network: network || "eip155:8453",
                 network_label: network_label,
                 asset: asset_label,
                 amount_atomic: to_pos_int(amount),
                 product: "Patchbay",
                 action: action_label(kind),
                 payer: truncate_address(payer),
                 tx_hash: normalize_tx_hash(tx),
                 settled_at: settled_at
               }) do
            nil -> []
            ev -> [ev]
          end
        end)

      {rails, products, c24, a24} =
        Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, fn [network, cnt, amt, cnt24, amt24],
                                                   {rm, pm, c, a} ->
          {_proto, rail, _nl, _al} = classify_network(network)

          rm =
            Map.update(rm, rail, %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          pm =
            Map.update(pm, "Patchbay", %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          {rm, pm, c + to_int(cnt24), a + to_int(amt24)}
        end)

      daily =
        Enum.reduce(daily_rows, %{}, fn [day, network, cnt, amt], dm ->
          {proto, _rail, _nl, _al} = classify_network(network)
          add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))
        end)

      %{
        events: events,
        rails: rails,
        products: products,
        daily: daily,
        count_24h: c24,
        usdc_24h_atomic: a24
      }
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

  defp query_techtree_orders do
    where_clause = """
    WHERE payment_transaction_hash IS NOT NULL
      AND (
        offer = 'skills-pilot-x402-v1'
        OR payment_reference LIKE 'base:x402:%'
        OR payment_reference LIKE 'tempo:mpp:%'
        OR payment_reference LIKE 'arc:x402:%'
        OR payment_reference LIKE 'arc:mpp:%'
        OR payment_reference LIKE 'arc:usdc:%'
      )
    """

    rows_sql = """
    SELECT id::text, lane, payment_reference,
           COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000)::bigint AS amount_atomic,
           payer_wallet, payment_transaction_hash,
           COALESCE(paid_at, requested_at) AS settled_at
    FROM techtree_app.job_orders
    #{where_clause}
    ORDER BY COALESCE(paid_at, requested_at) DESC
    LIMIT 40
    """

    agg_sql = """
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
    #{where_clause}
    GROUP BY 1
    """

    daily_sql = """
    SELECT to_char(date_trunc('day', COALESCE(paid_at, requested_at) AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS day,
      CASE
        WHEN payment_reference LIKE 'tempo:mpp:%' OR payment_reference LIKE 'arc:mpp:%' THEN 'mpp'
        ELSE 'x402'
      END AS proto,
      COUNT(*)::bigint,
      COALESCE(SUM(COALESCE(NULLIF(quote_amount, 0), NULLIF(amount_due_cents, 0) * 10000, 1000000)), 0)::bigint
    FROM techtree_app.job_orders
    #{where_clause}
      AND COALESCE(paid_at, requested_at) >= (date_trunc('day', NOW() AT TIME ZONE 'UTC') - INTERVAL '29 days') AT TIME ZONE 'UTC'
    GROUP BY 1, 2
    """

    with {:ok, %{rows: rows}} <- Repo.query(rows_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: agg_rows}} <-
           Repo.query(agg_sql, [], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(daily_sql, [], timeout: @query_timeout_ms, log: false) do
      events =
        Enum.flat_map(rows, fn [id, lane, ref, amount, payer, tx, settled_at] ->
          {protocol, rail, network, network_label, asset_label} = classify_techtree_rail(ref)

          case build_event(%{
                 id: "tt:" <> id,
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
                 settled_at: settled_at
               }) do
            nil -> []
            ev -> [ev]
          end
        end)

      {rails, products, c24, a24} =
        Enum.reduce(agg_rows, {%{}, %{}, 0, 0}, fn [rail, cnt, amt, cnt24, amt24],
                                                   {rm, pm, c, a} ->
          rm =
            Map.update(rm, rail, %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          pm =
            Map.update(pm, "Techtree", %{count: to_int(cnt), atomic: to_int(amt)}, fn prev ->
              %{count: prev.count + to_int(cnt), atomic: prev.atomic + to_int(amt)}
            end)

          {rm, pm, c + to_int(cnt24), a + to_int(amt24)}
        end)

      daily =
        Enum.reduce(daily_rows, %{}, fn [day, proto, cnt, amt], dm ->
          add_daily_bucket(dm, day, proto, to_int(cnt), to_int(amt))
        end)

      %{
        events: events,
        rails: rails,
        products: products,
        daily: daily,
        count_24h: c24,
        usdc_24h_atomic: a24
      }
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

  # --- Normalization helpers ---

  defp build_event(attrs) do
    amount = to_pos_int(Map.get(attrs, :amount_atomic))
    protocol = Map.get(attrs, :protocol)

    if amount <= 0 or protocol not in ["x402", "mpp"] or not public_stream_eligible?(attrs) do
      nil
    else
      network = Map.get(attrs, :network) || "eip155:8453"
      tx_hash = normalize_tx_hash(Map.get(attrs, :tx_hash))
      settled_at = format_timestamp(Map.get(attrs, :settled_at))

      %{
        "id" => to_string(Map.get(attrs, :id) || unique_id()),
        "protocol" => protocol,
        "rail" => to_string(Map.get(attrs, :rail) || "base_x402"),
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

  defp classify_techtree_rail("tempo:mpp:" <> _),
    do: {"mpp", "tempo_mpp", "eip155:4217", "Tempo", "USDC.e"}

  defp classify_techtree_rail("arc:mpp:" <> _),
    do: {"mpp", "arc_mpp", "eip155:5042", "Arc", "USDC"}

  defp classify_techtree_rail("arc:x402:" <> _),
    do: {"x402", "arc_x402", "eip155:5042", "Arc", "USDC"}

  defp classify_techtree_rail("arc:usdc:" <> _),
    do: {"x402", "arc_usdc", "eip155:5042", "Arc", "USDC"}

  defp classify_techtree_rail(_),
    do: {"x402", "base_x402", "eip155:8453", "Base", "USDC"}

  defp truthy_private_flag?(attrs) do
    Enum.any?([:private, "private", :shielded, "shielded", :is_private, "is_private"], fn k ->
      Map.get(attrs, k) == true
    end)
  end

  defp private_visibility?(attrs) do
    vis =
      Map.get(attrs, :receipt_visibility) ||
        Map.get(attrs, "receipt_visibility") ||
        Map.get(attrs, :visibility) ||
        Map.get(attrs, "visibility")

    case vis do
      nil ->
        false

      val ->
        normalized = val |> to_string() |> String.trim() |> String.downcase()
        normalized != "" and not MapSet.member?(@allowed_public_visibilities, normalized)
    end
  end

  defp private_rail_or_reference?(attrs) do
    candidates = [
      Map.get(attrs, :rail),
      Map.get(attrs, "rail"),
      Map.get(attrs, :protocol),
      Map.get(attrs, "protocol"),
      Map.get(attrs, :paid_with),
      Map.get(attrs, "paid_with"),
      Map.get(attrs, :payment_reference),
      Map.get(attrs, "payment_reference")
    ]

    Enum.any?(candidates, fn
      nil ->
        false

      val ->
        lower = val |> to_string() |> String.downcase()
        Enum.any?(@private_rail_tokens, &String.contains?(lower, &1))
    end)
  end

  defp classify_network("eip155:4217"), do: {"mpp", "tempo_mpp", "Tempo", "USDC.e"}
  defp classify_network("eip155:5042"), do: {"x402", "arc_x402", "Arc", "USDC"}
  defp classify_network(_network), do: {"x402", "base_x402", "Base", "USDC"}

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
    %{events: [], rails: %{}, products: %{}, daily: %{}, count_24h: 0, usdc_24h_atomic: 0}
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
    case :ets.lookup(@table, :live_events) do
      [{:live_events, list}] when is_list(list) -> list
      _ -> []
    end
  end

  defp unique_id, do: Integer.to_string(System.unique_integer([:positive, :monotonic]))
end
