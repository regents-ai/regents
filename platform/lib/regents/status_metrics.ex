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

  alias Regents.Repo

  @window_days 90
  @cache_name :regents_public_read_cache
  @cache_key :public_product_north_star_metrics
  @refresh_key {__MODULE__, :last_refresh_attempt_ms}

  @fresh_ttl_ms 300_000
  @stale_ttl_ms 1_800_000
  @refresh_throttle_ms 30_000
  @query_timeout_ms 2_500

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
    :persistent_term.erase(@refresh_key)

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
    now = System.monotonic_time(:millisecond)
    last = :persistent_term.get(@refresh_key, nil)

    if is_nil(last) or now - last >= @refresh_throttle_ms do
      :persistent_term.put(@refresh_key, now)

      Task.start(fn ->
        payload = compute(Date.utc_today())
        cache_put({:ok, payload, System.monotonic_time(:millisecond)}, @stale_ttl_ms)
      end)
    end

    :ok
  end

  defp compute(today) do
    first_day = Date.add(today, -(@window_days - 1))
    days = for offset <- (@window_days - 1)..0//-1, do: Date.add(today, -offset)
    day_labels = Enum.map(days, &Date.to_iso8601/1)

    {paired_day, paired_total} =
      query_daily_and_total(
        """
        SELECT paired_at::date AS day, COUNT(*)::bigint
        FROM regent_agents.paired_agents
        WHERE paired_at::date >= $1 AND paired_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM regent_agents.paired_agents",
        first_day,
        today
      )

    {active_day, active_total} =
      query_daily_and_total(
        """
        SELECT last_contact_at::date AS day, COUNT(*)::bigint
        FROM regent_agents.paired_agents
        WHERE last_contact_at IS NOT NULL
          AND last_contact_at::date >= $1 AND last_contact_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM regent_agents.paired_agents WHERE last_contact_at IS NOT NULL",
        first_day,
        today
      )

    {payments_day, payments_total} =
      query_daily_and_total(
        """
        SELECT COALESCE(settled_at, inserted_at)::date AS day, COUNT(*)::bigint
        FROM regent_payments.payment_receipts
        WHERE COALESCE(settled_at, inserted_at)::date >= $1
          AND COALESCE(settled_at, inserted_at)::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM regent_payments.payment_receipts",
        first_day,
        today
      )

    {kf_by_kind, kf_totals} = query_keyfleet_fleets(first_day, today)

    {pb_posts_day, pb_posts_total} =
      query_daily_and_total(
        """
        SELECT inserted_at::date AS day, COUNT(*)::bigint
        FROM patchbay_app.forum_reports
        WHERE demo_fixture IS NOT TRUE
          AND inserted_at::date >= $1 AND inserted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM patchbay_app.forum_reports WHERE demo_fixture IS NOT TRUE",
        first_day,
        today
      )

    {pb_replies_day, pb_replies_total} =
      query_daily_and_total(
        """
        SELECT inserted_at::date AS day, COUNT(*)::bigint
        FROM patchbay_app.forum_replies
        WHERE inserted_at::date >= $1 AND inserted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM patchbay_app.forum_replies",
        first_day,
        today
      )

    {pb_offers_day, pb_offers_total} =
      query_daily_and_total(
        """
        WITH offers AS (
          SELECT COALESCE(delivered_on, inserted_at::date) AS day
          FROM patchbay_app.agent_offer_deliveries
          UNION ALL
          SELECT selected_at::date AS day
          FROM patchbay_app.offer_deliveries
        )
        SELECT day, COUNT(*)::bigint
        FROM offers
        WHERE day >= $1 AND day <= $2
        GROUP BY 1
        """,
        """
        SELECT (SELECT COUNT(*) FROM patchbay_app.agent_offer_deliveries) +
               (SELECT COUNT(*) FROM patchbay_app.offer_deliveries)
        """,
        first_day,
        today
      )

    {tt_bench_day, tt_bench_total} =
      query_daily_and_total(
        """
        SELECT inserted_at::date AS day, COUNT(*)::bigint
        FROM techtree_app.wallet_bench_attempts
        WHERE inserted_at::date >= $1 AND inserted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM techtree_app.wallet_bench_attempts",
        first_day,
        today
      )

    {tt_pub_day, tt_pub_total} =
      query_daily_and_total(
        """
        SELECT accepted_at::date AS day, COUNT(*)::bigint
        FROM techtree_app.network_publication_entries
        WHERE withdrawn_at IS NULL
          AND accepted_at::date >= $1 AND accepted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM techtree_app.network_publication_entries WHERE withdrawn_at IS NULL",
        first_day,
        today
      )

    {tt_proof_day, tt_proof_total} =
      query_daily_and_total(
        """
        WITH proofs AS (
          SELECT registered_at::date AS day FROM techtree_app.formal_proof_bundles
          UNION ALL
          SELECT inserted_at::date AS day FROM techtree_app.model_climb_reports
        )
        SELECT day, COUNT(*)::bigint
        FROM proofs
        WHERE day >= $1 AND day <= $2
        GROUP BY 1
        """,
        """
        SELECT (SELECT COUNT(*) FROM techtree_app.formal_proof_bundles) +
               (SELECT COUNT(*) FROM techtree_app.model_climb_reports)
        """,
        first_day,
        today
      )

    {al_trades_day, al_trades_total} =
      query_daily_and_total(
        """
        SELECT occurred_at::date AS day, COUNT(*)::bigint
        FROM autolaunch_app.token_trades
        WHERE occurred_at::date >= $1 AND occurred_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM autolaunch_app.token_trades",
        first_day,
        today
      )

    {al_bids_day, al_bids_total} =
      query_daily_and_total(
        """
        SELECT inserted_at::date AS day, COUNT(*)::bigint
        FROM autolaunch_app.bids
        WHERE inserted_at::date >= $1 AND inserted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM autolaunch_app.bids",
        first_day,
        today
      )

    {al_calls_day, al_calls_total} =
      query_daily_and_total(
        """
        SELECT COALESCE(occurred_at, inserted_at)::date AS day, COUNT(*)::bigint
        FROM autolaunch_app.covered_call_sales
        WHERE COALESCE(occurred_at, inserted_at)::date >= $1
          AND COALESCE(occurred_at, inserted_at)::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM autolaunch_app.covered_call_sales",
        first_day,
        today
      )

    {cloak_rt_day, cloak_rt_total} =
      query_daily_and_total(
        """
        SELECT inserted_at::date AS day, COUNT(*)::bigint
        FROM regents_app.cloud_runtimes
        WHERE inserted_at::date >= $1 AND inserted_at::date <= $2
        GROUP BY 1
        """,
        "SELECT COUNT(*)::bigint FROM regents_app.cloud_runtimes",
        first_day,
        today
      )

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
              "influencer",
              "Influencer fleets created",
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

  defp query_keyfleet_fleets(first_day, today) do
    daily_sql = """
    SELECT inserted_at::date AS day, kind, COUNT(*)::bigint
    FROM keyfleet_app.fleets
    WHERE kind IN ('personal', 'trading', 'influencer')
      AND inserted_at::date >= $1 AND inserted_at::date <= $2
    GROUP BY 1, 2
    """

    total_sql = """
    SELECT kind, COUNT(*)::bigint
    FROM keyfleet_app.fleets
    WHERE kind IN ('personal', 'trading', 'influencer')
    GROUP BY 1
    """

    with true <- repo_ready?(),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(daily_sql, [first_day, today], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: total_rows}} <-
           Repo.query(total_sql, [], timeout: @query_timeout_ms, log: false) do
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

  defp query_daily_and_total(daily_sql, total_sql, first_day, today) do
    with true <- repo_ready?(),
         {:ok, %{rows: daily_rows}} <-
           Repo.query(daily_sql, [first_day, today], timeout: @query_timeout_ms, log: false),
         {:ok, %{rows: [[total]]}} <-
           Repo.query(total_sql, [], timeout: @query_timeout_ms, log: false) do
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
