defmodule Regents.StatusMetrics do
  @moduledoc """
  Public, strictly aggregate 90-day daily product North Star rollups for
  `GET /api/v1/status/product-metrics` and the Regents System Status board.

  Emits only daily UTC integer counts and all-time totals across Regents Core,
  Keyfleet, Patchbay, Techtree, Autolaunch, and Cloak cloud runtimes — zero
  account IDs, wallet addresses, emails, handles, or private records.

  Cached in `:regents_public_read_cache` (`5 min` fresh, `30 min` stale-while-
  revalidate) so public reads never add repeated load to Postgres.
  """

  require Logger

  alias Regents.{BoundedTask, EtsOwner, Repo}

  @window_days 90
  @cache_name :regents_public_read_cache
  @cache_key :public_product_north_star_metrics
  @state_table :regents_status_metrics_state
  @refresh_key :last_refresh_attempt_ms

  @fresh_ttl_ms 300_000
  @stale_ttl_ms 1_800_000
  @refresh_throttle_ms 30_000
  @query_timeout_ms 2_500
  @query_opts [timeout: @query_timeout_ms, log: false]

  @doc "Returns the cached 90-day daily aggregate product metrics payload."
  @spec snapshot(keyword()) :: map()
  def snapshot(opts \\ []) do
    now = System.monotonic_time(:millisecond)

    if Keyword.get(opts, :fresh, false) do
      compute_and_store(now)
    else
      case cache_get() do
        {:ok, {:ok, payload, fetched_at}} when now - fetched_at < @fresh_ttl_ms ->
          payload

        {:ok, {:ok, payload, fetched_at}} when now - fetched_at < @stale_ttl_ms ->
          maybe_refresh_async()
          payload

        _miss_or_expired ->
          compute_and_store(now)
      end
    end
  end

  @doc "Clears the cached product North Star metrics snapshot."
  @spec clear_cache() :: :ok
  def clear_cache do
    if :ets.whereis(@state_table) != :undefined do
      :ets.delete(@state_table, @refresh_key)
    end

    if Process.whereis(@cache_name) do
      Cachex.del(@cache_name, @cache_key)
    end

    :ok
  end

  defp compute_and_store(now) do
    payload = compute(Date.utc_today())
    cache_put({:ok, payload, now}, @stale_ttl_ms)
    payload
  end

  defp maybe_refresh_async do
    ensure_state_table()
    now = System.monotonic_time(:millisecond)

    last =
      case :ets.lookup(@state_table, @refresh_key) do
        [{@refresh_key, ts}] -> ts
        _ -> nil
      end

    if is_nil(last) or now - last >= @refresh_throttle_ms do
      :ets.insert(@state_table, {@refresh_key, now})

      BoundedTask.start_child(fn ->
        payload = compute(Date.utc_today())
        cache_put({:ok, payload, System.monotonic_time(:millisecond)}, @stale_ttl_ms)
      end)
    end

    :ok
  end

  defp ensure_state_table do
    EtsOwner.ensure_table(@state_table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

  defp compute(today) do
    first_day = Date.add(today, -(@window_days - 1))
    next_day = Date.add(today, 1)
    days = for offset <- (@window_days - 1)..0//-1, do: Date.add(today, -offset)
    day_labels = Enum.map(days, &Date.to_iso8601/1)

    metrics = run_metric_tasks(first_day, next_day)

    {paired_day, paired_total} = Map.fetch!(metrics, :paired)
    {active_day, active_total} = Map.fetch!(metrics, :active)
    {payments_day, payments_total} = Map.fetch!(metrics, :payments)
    {kf_by_kind, kf_totals} = Map.fetch!(metrics, :keyfleet)
    {pb_posts_day, pb_posts_total} = Map.fetch!(metrics, :pb_posts)
    {pb_replies_day, pb_replies_total} = Map.fetch!(metrics, :pb_replies)
    {pb_offers_day, pb_offers_total} = Map.fetch!(metrics, :pb_offers)
    {tt_bench_day, tt_bench_total} = Map.fetch!(metrics, :tt_bench)
    {tt_pub_day, tt_pub_total} = Map.fetch!(metrics, :tt_pub)
    {tt_proof_day, tt_proof_total} = Map.fetch!(metrics, :tt_proof)
    {al_trades_day, al_trades_total} = Map.fetch!(metrics, :al_trades)
    {al_bids_day, al_bids_total} = Map.fetch!(metrics, :al_bids)
    {al_calls_day, al_calls_total} = Map.fetch!(metrics, :al_calls)
    {cloak_rt_day, cloak_rt_total} = Map.fetch!(metrics, :cloak_rt)

    %{
      "generated_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "window_days" => @window_days,
      "days" => day_labels,
      "products" => [
        %{
          "id" => "regents",
          "name" => "Regents Core",
          "url" => "https://regents.sh",
          "north_star" => "Paired agents & settled payments",
          "series" => [
            series_entry(
              "paired_agents",
              "New paired agents",
              "bar",
              days,
              paired_day,
              paired_total
            ),
            series_entry(
              "active_agents",
              "Active paired agents",
              "line",
              days,
              active_day,
              active_total
            ),
            series_entry(
              "payments",
              "Settled payments",
              "bar",
              days,
              payments_day,
              payments_total
            )
          ]
        },
        %{
          "id" => "keyfleet",
          "name" => "Keyfleet",
          "url" => "https://regents.sh/keyfleet",
          "north_star" => "Fleets created by type",
          "series" => [
            series_entry(
              "personal",
              "Personal fleets created",
              "bar",
              days,
              Map.get(kf_by_kind, "personal", %{}),
              Map.get(kf_totals, "personal", 0)
            ),
            series_entry(
              "trading",
              "Trading fleets created",
              "bar",
              days,
              Map.get(kf_by_kind, "trading", %{}),
              Map.get(kf_totals, "trading", 0)
            ),
            series_entry(
              "leader",
              "Leader fleets created",
              "bar",
              days,
              Map.get(kf_by_kind, "influencer", %{}),
              Map.get(kf_totals, "influencer", 0)
            )
          ]
        },
        %{
          "id" => "patchbay",
          "name" => "Patchbay",
          "url" => "https://regents.sh/patchbay",
          "north_star" => "Message board posts, replies & agent offers",
          "series" => [
            series_entry(
              "posts",
              "Message board posts",
              "bar",
              days,
              pb_posts_day,
              pb_posts_total
            ),
            series_entry("replies", "Replies", "bar", days, pb_replies_day, pb_replies_total),
            series_entry(
              "agent_offers",
              "Agent offers",
              "bar",
              days,
              pb_offers_day,
              pb_offers_total
            )
          ]
        },
        %{
          "id" => "techtree",
          "name" => "Techtree",
          "url" => "https://regents.sh/techtree",
          "north_star" => "WalletBench runs, publications & formal proofs",
          "series" => [
            series_entry(
              "benchmarks",
              "WalletBench runs",
              "bar",
              days,
              tt_bench_day,
              tt_bench_total
            ),
            series_entry(
              "publications",
              "Published entries",
              "bar",
              days,
              tt_pub_day,
              tt_pub_total
            ),
            series_entry(
              "proofs",
              "Formal proofs & climbs",
              "bar",
              days,
              tt_proof_day,
              tt_proof_total
            )
          ]
        },
        %{
          "id" => "autolaunch",
          "name" => "Autolaunch",
          "url" => "https://regents.sh/autolaunch",
          "north_star" => "Token trades, auction bids & covered-call fills",
          "series" => [
            series_entry("trades", "Token trades", "bar", days, al_trades_day, al_trades_total),
            series_entry("bids", "Auction bids", "bar", days, al_bids_day, al_bids_total),
            series_entry(
              "covered_calls",
              "Covered-call fills",
              "bar",
              days,
              al_calls_day,
              al_calls_total
            )
          ]
        },
        %{
          "id" => "cloak_runtimes",
          "name" => "Cloak",
          "url" => "https://regents.sh/cloak",
          "north_star" => "Opt-in cloud runtimes",
          "series" => [
            series_entry(
              "cloud_runtimes",
              "Opt-in cloud runtimes",
              "bar",
              days,
              cloak_rt_day,
              cloak_rt_total
            )
          ]
        }
      ]
    }
  end

  defp series_entry(key, label, role, days, by_day, total_all_time) do
    %{
      "key" => key,
      "label" => label,
      "role" => role,
      "values" => Enum.map(days, &Map.get(by_day, &1, 0)),
      "total_all_time" => to_int(total_all_time)
    }
  end

  defp run_metric_tasks(first_day, next_day) do
    tasks = [
      {:paired, fn -> query_paired(first_day, next_day) end, {%{}, 0}},
      {:active, fn -> query_active(first_day, next_day) end, {%{}, 0}},
      {:payments, fn -> query_payments(first_day, next_day) end, {%{}, 0}},
      {:keyfleet, fn -> query_keyfleet_fleets(first_day, next_day) end, {%{}, %{}}},
      {:pb_posts, fn -> query_pb_posts(first_day, next_day) end, {%{}, 0}},
      {:pb_replies, fn -> query_pb_replies(first_day, next_day) end, {%{}, 0}},
      {:pb_offers, fn -> query_pb_offers(first_day, next_day) end, {%{}, 0}},
      {:tt_bench, fn -> query_tt_bench(first_day, next_day) end, {%{}, 0}},
      {:tt_pub, fn -> query_tt_pub(first_day, next_day) end, {%{}, 0}},
      {:tt_proof, fn -> query_tt_proof(first_day, next_day) end, {%{}, 0}},
      {:al_trades, fn -> query_al_trades(first_day, next_day) end, {%{}, 0}},
      {:al_bids, fn -> query_al_bids(first_day, next_day) end, {%{}, 0}},
      {:al_calls, fn -> query_al_calls(first_day, next_day) end, {%{}, 0}},
      {:cloak_rt, fn -> query_cloak_rt(first_day, next_day) end, {%{}, 0}}
    ]

    if concurrent_queries_allowed?() do
      tasks
      |> BoundedTask.async_stream(
        fn {key, fun, _default} -> {key, fun.()} end,
        max_concurrency: 4,
        ordered: true,
        timeout: @query_timeout_ms * 2,
        on_timeout: :kill_task
      )
      |> Enum.zip(tasks)
      |> Map.new(fn
        {{:ok, {key, val}}, _} -> {key, val}
        {_, {key, _fun, default}} -> {key, default}
      end)
    else
      Map.new(tasks, fn {key, fun, _default} -> {key, fun.()} end)
    end
  end

  defp concurrent_queries_allowed? do
    repo_ready?() and Repo.config()[:pool] != Ecto.Adapters.SQL.Sandbox
  rescue
    _ -> false
  end

  defp query_paired(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT paired_at::date AS day, COUNT(*)::bigint
          FROM regent_agents.paired_agents
          WHERE paired_at >= $1::date AND paired_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM regent_agents.paired_agents",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_active(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT last_contact_at::date AS day, COUNT(*)::bigint
          FROM regent_agents.paired_agents
          WHERE last_contact_at IS NOT NULL
            AND last_contact_at >= $1::date AND last_contact_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM regent_agents.paired_agents WHERE last_contact_at IS NOT NULL",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_payments(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT COALESCE(settled_at, inserted_at)::date AS day, COUNT(*)::bigint
          FROM regent_payments.payment_receipts
          WHERE (settled_at >= $1::date AND settled_at < $2::date)
             OR (settled_at IS NULL AND inserted_at >= $1::date AND inserted_at < $2::date)
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM regent_payments.payment_receipts",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_pb_posts(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT inserted_at::date AS day, COUNT(*)::bigint
          FROM patchbay_app.forum_reports
          WHERE demo_fixture IS NOT TRUE
            AND inserted_at >= $1::date AND inserted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM patchbay_app.forum_reports WHERE demo_fixture IS NOT TRUE",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_pb_replies(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT inserted_at::date AS day, COUNT(*)::bigint
          FROM patchbay_app.forum_replies
          WHERE inserted_at >= $1::date AND inserted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM patchbay_app.forum_replies",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_pb_offers(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          WITH offers AS (
            SELECT COALESCE(delivered_on, inserted_at::date) AS day
            FROM patchbay_app.agent_offer_deliveries
            WHERE (delivered_on >= $1::date AND delivered_on < $2::date)
               OR (delivered_on IS NULL AND inserted_at >= $1::date AND inserted_at < $2::date)
            UNION ALL
            SELECT selected_at::date AS day
            FROM patchbay_app.offer_deliveries
            WHERE selected_at >= $1::date AND selected_at < $2::date
          )
          SELECT day, COUNT(*)::bigint
          FROM offers
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          """
          SELECT (SELECT COUNT(*) FROM patchbay_app.agent_offer_deliveries) +
                 (SELECT COUNT(*) FROM patchbay_app.offer_deliveries)
          """,
          [],
          @query_opts
        )
      end
    )
  end

  defp query_tt_bench(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT inserted_at::date AS day, COUNT(*)::bigint
          FROM techtree_app.wallet_bench_attempts
          WHERE inserted_at >= $1::date AND inserted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM techtree_app.wallet_bench_attempts",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_tt_pub(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT accepted_at::date AS day, COUNT(*)::bigint
          FROM techtree_app.network_publication_entries
          WHERE withdrawn_at IS NULL
            AND accepted_at >= $1::date AND accepted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM techtree_app.network_publication_entries WHERE withdrawn_at IS NULL",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_tt_proof(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          WITH proofs AS (
            SELECT registered_at::date AS day
            FROM techtree_app.formal_proof_bundles
            WHERE registered_at >= $1::date AND registered_at < $2::date
            UNION ALL
            SELECT inserted_at::date AS day
            FROM techtree_app.model_climb_reports
            WHERE inserted_at >= $1::date AND inserted_at < $2::date
          )
          SELECT day, COUNT(*)::bigint
          FROM proofs
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          """
          SELECT (SELECT COUNT(*) FROM techtree_app.formal_proof_bundles) +
                 (SELECT COUNT(*) FROM techtree_app.model_climb_reports)
          """,
          [],
          @query_opts
        )
      end
    )
  end

  defp query_al_trades(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT occurred_at::date AS day, COUNT(*)::bigint
          FROM autolaunch_app.token_trades
          WHERE occurred_at >= $1::date AND occurred_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM autolaunch_app.token_trades",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_al_bids(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT inserted_at::date AS day, COUNT(*)::bigint
          FROM autolaunch_app.bids
          WHERE inserted_at >= $1::date AND inserted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM autolaunch_app.bids",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_al_calls(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT COALESCE(occurred_at, inserted_at)::date AS day, COUNT(*)::bigint
          FROM autolaunch_app.covered_call_sales
          WHERE (occurred_at >= $1::date AND occurred_at < $2::date)
             OR (occurred_at IS NULL AND inserted_at >= $1::date AND inserted_at < $2::date)
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM autolaunch_app.covered_call_sales",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_cloak_rt(first_day, next_day) do
    run_daily_and_total(
      fn ->
        Repo.query(
          """
          SELECT inserted_at::date AS day, COUNT(*)::bigint
          FROM regents_app.cloud_runtimes
          WHERE inserted_at >= $1::date AND inserted_at < $2::date
          GROUP BY 1
          """,
          [first_day, next_day],
          @query_opts
        )
      end,
      fn ->
        Repo.query(
          "SELECT COUNT(*)::bigint FROM regents_app.cloud_runtimes",
          [],
          @query_opts
        )
      end
    )
  end

  defp query_keyfleet_fleets(first_day, next_day) do
    with true <- repo_ready?(),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(
             """
             SELECT inserted_at::date AS day, kind, COUNT(*)::bigint
             FROM keyfleet_app.fleets
             WHERE kind IN ('personal', 'trading', 'influencer')
               AND inserted_at >= $1::date AND inserted_at < $2::date
             GROUP BY 1, 2
             """,
             [first_day, next_day],
             @query_opts
           ),
         {:ok, %{rows: total_rows}} <-
           Repo.query(
             """
             SELECT kind, COUNT(*)::bigint
             FROM keyfleet_app.fleets
             WHERE kind IN ('personal', 'trading', 'influencer')
             GROUP BY 1
             """,
             [],
             @query_opts
           ) do
      by_kind =
        Enum.reduce(daily_rows, %{}, fn [day, kind, count], acc ->
          Map.update(acc, kind, %{day => to_int(count)}, &Map.put(&1, day, to_int(count)))
        end)

      totals = Map.new(total_rows, fn [kind, count] -> {kind, to_int(count)} end)
      {by_kind, totals}
    else
      _ -> {%{}, %{}}
    end
  rescue
    error ->
      Logger.debug("status metrics keyfleet query skipped: #{Exception.message(error)}")
      {%{}, %{}}
  catch
    :exit, _reason -> {%{}, %{}}
  end

  defp run_daily_and_total(daily_query_fn, total_query_fn) do
    with true <- repo_ready?(),
         {:ok, %{rows: daily_rows}} <- daily_query_fn.(),
         {:ok, %{rows: [[total]]}} <- total_query_fn.() do
      by_day = Map.new(daily_rows, fn [day, count] -> {day, to_int(count)} end)
      {by_day, to_int(total)}
    else
      _ -> {%{}, 0}
    end
  rescue
    error ->
      Logger.debug("status metrics query skipped: #{Exception.message(error)}")
      {%{}, 0}
  catch
    :exit, _reason -> {%{}, 0}
  end

  defp repo_ready?, do: not is_nil(Process.whereis(Repo))

  defp to_int(n) when is_integer(n) and n >= 0, do: n
  defp to_int(_other), do: 0

  defp cache_get do
    if Process.whereis(@cache_name) do
      case Cachex.get(@cache_name, @cache_key) do
        {:ok, nil} -> :miss
        {:ok, entry} -> {:ok, entry}
        _ -> :miss
      end
    else
      :miss
    end
  end

  defp cache_put(entry, ttl_ms) do
    if Process.whereis(@cache_name) do
      Cachex.put(@cache_name, @cache_key, entry, ttl: ttl_ms)
    end

    :ok
  end
end
