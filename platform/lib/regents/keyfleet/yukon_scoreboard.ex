defmodule Regents.Keyfleet.YukonScoreboard do
  @moduledoc """
  Public Yukon benchmark standings (`eigenlabs/mlxfast-inkling2-mini`) paired
  with fleet-scoped ActiveGraph `dead_end` and `finding` counts.

  Reads unauthenticated public JSON from `https://api.yukon.org/api/benchmarks`
  and `/api/benchmarks/<id>/submissions` with a short-TTL ETS cache and strict
  timeout so Keyfleet pages never block or fail when Yukon is unreachable.
  Fleet ActiveGraph counts always pass through `Regents.Keyfleet.Graph.Object`
  Ash policies (`actor`-scoped, never bypassing member checks).
  """

  require Ash.Expr

  alias Regents.Keyfleet.Graph.Object

  @default_benchmark "eigenlabs/mlxfast-inkling2-mini"
  @default_api_origin "https://api.yukon.org"
  @cache_table :regents_keyfleet_yukon_scoreboard
  @max_cache_entries 256
  @ttl_ms 60_000
  @timeout_ms 2_500

  @baseline_score 0.999098842690661
  @min_bips 50

  @doc "Default Yukon benchmark displayed on Keyfleet Personal and Classic #1 pages."
  @spec default_benchmark() :: String.t()
  def default_benchmark, do: @default_benchmark

  @doc """
  Zero-network baseline snapshot rendered during static SSR or when Yukon API
  is unreachable. Never fabricates live leaderboard entries.
  """
  @spec baseline_snapshot(String.t()) :: map()
  def baseline_snapshot(benchmark \\ @default_benchmark) do
    %{
      status: :pending,
      benchmark: benchmark,
      label: benchmark_label(benchmark),
      baseline_score: @baseline_score,
      frontier_score: nil,
      frontier_gain_bps: nil,
      min_bips: @min_bips,
      total_submissions: 0,
      promoted_count: 0,
      leaders: [],
      fetched_at: nil
    }
  end

  @doc """
  Returns the current Yukon scoreboard snapshot for `benchmark`, reading from a
  60-second ETS cache unless `:force_refresh?` or a custom `:fetcher` is passed.
  """
  @spec snapshot(keyword()) :: map()
  def snapshot(opts \\ []) do
    benchmark = Keyword.get(opts, :benchmark, @default_benchmark)
    top_n = Keyword.get(opts, :top_n, 5)
    fetcher = Keyword.get(opts, :fetcher)
    force? = Keyword.get(opts, :force_refresh?, false)

    cond do
      is_function(fetcher, 1) ->
        fetch_and_parse(benchmark, top_n, fetcher)

      not force? ->
        cached_or_fetch_live(benchmark, top_n)

      true ->
        fetch_and_cache_live(benchmark, top_n)
    end
  end

  defp cached_or_fetch_live(benchmark, top_n) do
    case read_cache({benchmark, top_n}) do
      {:ok, cached} -> cached
      :miss -> fetch_and_cache_live(benchmark, top_n)
    end
  end

  defp fetch_and_cache_live(benchmark, top_n) do
    result = fetch_and_parse(benchmark, top_n, &default_http_get/1)
    if result.status == :live, do: write_cache({benchmark, top_n}, result)
    result
  end

  @doc """
  Returns ActiveGraph `dead_ends`, `findings`, `tasks`, and `goals` counts for
  `fleet_id` as visible to `actor`, or `nil` if unauthorized or repo unavailable.
  """
  @spec fleet_counts(String.t() | nil, term()) :: map() | nil
  def fleet_counts(fleet_id, actor) when is_binary(fleet_id) and not is_nil(actor) do
    if Regents.Runtime.repo_started?() do
      query = Ash.Query.for_read(Object, :graph, %{fleet_id: fleet_id}, actor: actor)

      aggregates = [
        {:dead_ends, :count, query: [filter: Ash.Expr.expr(type == "dead_end")]},
        {:findings, :count, query: [filter: Ash.Expr.expr(type == "finding")]},
        {:tasks, :count, query: [filter: Ash.Expr.expr(type == "task")]},
        {:goals, :count, query: [filter: Ash.Expr.expr(type == "goal")]}
      ]

      case Ash.aggregate(query, aggregates, actor: actor) do
        {:ok, counts} when is_map(counts) ->
          %{
            dead_ends: Map.get(counts, :dead_ends, 0),
            findings: Map.get(counts, :findings, 0),
            tasks: Map.get(counts, :tasks, 0),
            goals: Map.get(counts, :goals, 0)
          }

        _other ->
          nil
      end
    else
      nil
    end
  end

  def fleet_counts(_fleet_id, _actor), do: nil

  @doc "Parses raw Yukon benchmark + submissions JSON payloads into a clean scoreboard map."
  @spec parse(String.t(), map(), map(), pos_integer()) :: map()
  def parse(benchmark, bench_body, subs_body, top_n \\ 5) do
    chosen = pick_benchmark(Map.get(bench_body, "benchmarks") || [], benchmark)
    raw_subs = extract_submissions(subs_body)

    promoted =
      raw_subs
      |> Enum.filter(&(Map.get(&1, "promotionStatus") == "promoted"))
      |> Enum.sort_by(&numeric_score/1, :desc)

    leaders =
      promoted
      |> Enum.take(top_n)
      |> Enum.with_index(1)
      |> Enum.map(&format_leader/1)

    baseline = float_or_nil(Map.get(chosen, "baselineScore")) || @baseline_score
    frontier = frontier_score(leaders)
    name = Map.get(chosen, "name") || benchmark

    %{
      status: :live,
      benchmark: name,
      label: benchmark_label(name),
      baseline_score: baseline,
      frontier_score: frontier,
      frontier_gain_bps: frontier_gain_bps(frontier, baseline),
      min_bips: int_or(Map.get(chosen, "minScoreImprovementBips"), @min_bips),
      total_submissions: length(raw_subs),
      promoted_count: length(promoted),
      leaders: leaders,
      fetched_at: DateTime.utc_now()
    }
  end

  defp pick_benchmark(benchmarks, benchmark) do
    Enum.find(benchmarks, &(is_map(&1) and Map.get(&1, "name") == benchmark)) ||
      Enum.find(benchmarks, &is_map/1) || %{}
  end

  defp extract_submissions(%{"submissions" => list}) when is_list(list),
    do: Enum.filter(list, &is_map/1)

  defp extract_submissions(_subs_body), do: []

  defp format_leader({sub, rank}) do
    metrics = Map.get(sub, "officialMetrics") || %{}
    {model, harness} = parse_note_headers(Map.get(sub, "note"))

    %{
      rank: rank,
      id: Map.get(sub, "id"),
      solver: Map.get(sub, "solverUsername") || "unknown",
      score: float_or_nil(Map.get(sub, "officialScore")),
      decode_speedup: float_or_nil(Map.get(metrics, "decode_speedup")),
      prefill_speedup: float_or_nil(Map.get(metrics, "prefill_speedup")),
      model: model,
      harness: harness,
      published_at: Map.get(sub, "scorePublishedAt") || Map.get(sub, "createdAt")
    }
  end

  defp frontier_score([first | _]), do: first.score
  defp frontier_score([]), do: nil

  defp frontier_gain_bps(frontier, baseline)
       when is_float(frontier) and is_float(baseline) and baseline > 0.0 do
    round((frontier / baseline - 1.0) * 10_000)
  end

  defp frontier_gain_bps(_frontier, _baseline), do: nil

  defp fetch_and_parse(benchmark, top_n, fetcher) do
    base = Application.get_env(:regents, :yukon_api_origin, @default_api_origin)
    bench_url = "#{base}/api/benchmarks?#{URI.encode_query(%{"name" => benchmark})}"

    with {:ok, bench_body} when is_map(bench_body) <- fetcher.(bench_url),
         {:ok, bench_id} <- extract_benchmark_id(bench_body, benchmark),
         subs_url = "#{base}/api/benchmarks/#{bench_id}/submissions",
         {:ok, subs_body} when is_map(subs_body) <- fetcher.(subs_url) do
      parse(benchmark, bench_body, subs_body, top_n)
    else
      _error ->
        Map.put(baseline_snapshot(benchmark), :status, :unavailable)
    end
  end

  defp extract_benchmark_id(%{"benchmarks" => list}, benchmark) when is_list(list) do
    chosen =
      Enum.find(list, &(is_map(&1) and Map.get(&1, "name") == benchmark)) ||
        Enum.find(list, &is_map/1)

    case chosen do
      %{"id" => id} when is_binary(id) and id != "" -> {:ok, id}
      _other -> {:error, :not_found}
    end
  end

  defp extract_benchmark_id(_body, _benchmark), do: {:error, :invalid}

  defp default_http_get(url) do
    case Req.get(url,
           receive_timeout: @timeout_ms,
           connect_options: [timeout: @timeout_ms],
           retry: false
         ) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) -> {:ok, body}
      {:ok, %Req.Response{status: 200, body: body}} when is_binary(body) -> Jason.decode(body)
      _other -> {:error, :unreachable}
    end
  rescue
    _exception -> {:error, :unreachable}
  end

  defp parse_note_headers(note) when is_binary(note) do
    lines = String.split(note, ~r/\r?\n/, parts: 8)
    model = find_header(lines, "Model:")
    harness = find_header(lines, "Harness:")
    {model, harness}
  end

  defp parse_note_headers(_other), do: {nil, nil}

  defp find_header(lines, prefix) do
    Enum.find_value(lines, &parse_header_line(&1, prefix))
  end

  defp parse_header_line(line, prefix) do
    if String.starts_with?(line, prefix) do
      val = line |> String.trim_leading(prefix) |> String.trim()
      if val == "", do: nil, else: val
    end
  end

  defp numeric_score(sub) do
    case Map.get(sub, "officialScore") do
      n when is_number(n) -> n * 1.0
      _other -> 0.0
    end
  end

  defp float_or_nil(n) when is_number(n), do: n * 1.0
  defp float_or_nil(_other), do: nil

  defp int_or(n, _fallback) when is_integer(n), do: n
  defp int_or(_other, fallback), do: fallback

  defp benchmark_label("eigenlabs/mlxfast-inkling2-mini"), do: "mlx.fast — Inkling 2 Mini"
  defp benchmark_label(other), do: other

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@cache_table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true
    ])
  end

  defp read_cache(key) do
    table = ensure_table()
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(table, key) do
      [{^key, expires_at, value}] when expires_at > now ->
        {:ok, value}

      [{^key, _expired, _value}] ->
        :ets.delete(table, key)
        :miss

      _other ->
        :miss
    end
  end

  defp write_cache(key, value) do
    table = ensure_table()
    now = System.monotonic_time(:millisecond)
    maybe_prune_cache(table, now)

    if :ets.info(table, :size) < @max_cache_entries or :ets.member(table, key) do
      :ets.insert(table, {key, now + @ttl_ms, value})
    end

    :ok
  end

  defp maybe_prune_cache(table, now) do
    if :ets.info(table, :size) >= @max_cache_entries do
      :ets.select_delete(table, [{{:_, :"$1", :_}, [{:"=<", :"$1", now}], [true]}])
    end
  end
end
