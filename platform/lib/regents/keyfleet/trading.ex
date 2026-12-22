defmodule Regents.Keyfleet.Trading do
  @moduledoc """
  Ash domain for Keyfleet Trading Fleets: versioned, evidence-gated investment
  Takes (`Take` + immutable SHA-256 `TakeVersion`), execution-backed peer
  critiques & rerun verdicts (`TakeCritique`), and deterministic paper-only
  trading ledgers (`PaperOrder` + `PaperMath`).

  Strictly non-custodial: Keyfleet never executes live exchange orders or holds
  user trading capital. Live execution remains solely on the user's own
  Coinbase MCP (`agents.coinbase.com/mcp`), Supertake, or personal wallet rails.
  """
  use Ash.Domain

  alias Regents.Keyfleet.Seasons.Coinbase
  alias Regents.Keyfleet.Trading.{PaperMath, PaperOrder, Take, TakeCritique, TakeVersion}

  @compile_env Mix.env()
  @spot_mark_cache :keyfleet_read_cache
  @spot_mark_ttl_ms 60_000
  import Regents.AshDomain

  resources do
    register_resource(Take)

    register_resource(TakeVersion)

    register_resource(TakeCritique)

    register_resource(PaperOrder)
  end

  @doc "PubSub topic for Trading Fleet Takes, critiques, and paper orders."
  def topic(fleet_id), do: "keyfleet:trading:#{fleet_id}"

  @fork_keys %{
    :symbol => :symbol,
    "symbol" => :symbol,
    :direction => :direction,
    "direction" => :direction,
    :horizon => :horizon,
    "horizon" => :horizon,
    :title => :title,
    "title" => :title,
    :thesis => :thesis,
    "thesis" => :thesis,
    :evidence_url => :evidence_url,
    "evidence_url" => :evidence_url,
    :notebook_commit_ref => :notebook_commit_ref,
    "notebook_commit_ref" => :notebook_commit_ref,
    :entry_price => :entry_price,
    "entry_price" => :entry_price,
    :diff_summary => :diff_summary,
    "diff_summary" => :diff_summary
  }

  @doc "Forks an existing `parent` Take into a linked child Take in the same fleet."
  def fork_take(%Take{} = parent, attrs, opts \\ []) when is_map(attrs) do
    overrides = normalize_fork_attrs(attrs)

    defaults = %{
      fleet_id: parent.fleet_id,
      parent_take_id: parent.id,
      symbol: parent.symbol,
      direction: parent.direction,
      horizon: parent.horizon,
      title: "Fork: #{parent.title}",
      thesis: parent.thesis,
      evidence_url: parent.evidence_url,
      notebook_commit_ref: parent.notebook_commit_ref,
      entry_price: parent.entry_price,
      diff_summary: "Forked from Take #{parent.id}"
    }

    open_take(Map.merge(defaults, overrides), opts)
  end

  defp normalize_fork_attrs(attrs) do
    Enum.reduce(attrs, %{}, fn {key, value}, acc ->
      case Map.fetch(@fork_keys, key) do
        {:ok, atom_key} when not is_nil(value) -> Map.put(acc, atom_key, value)
        _ -> acc
      end
    end)
  end

  @doc "Computes the simulated paper portfolio leaderboard per Key for `fleet_id`."
  def paper_leaderboard(fleet_id, mark_prices \\ %{}, opts \\ []) do
    case list_all_paper_orders(fleet_id, opts) do
      {:ok, orders} -> {:ok, PaperMath.rank_by_key(orders, mark_prices)}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Fetches live Coinbase spot marks (`%{symbol => %Decimal{}}`) for `symbols`.

  Caches live Coinbase marks for 60 seconds in `:keyfleet_read_cache` when
  available (bypassed by default when a custom `:price_fn` is passed in tests,
  unless `cache?: true` is explicitly set). Safely returns `%{}` when offline,
  on error, or in `:test` unless a custom `:price_fn` option is provided.
  """
  @spec spot_marks_for_symbols([String.t()], keyword()) :: %{optional(String.t()) => Decimal.t()}
  def spot_marks_for_symbols(symbols, opts \\ [])

  def spot_marks_for_symbols([], _opts), do: %{}

  def spot_marks_for_symbols(symbols, opts) when is_list(symbols) do
    price_fn = Keyword.get(opts, :price_fn)

    if @compile_env == :test and is_nil(price_fn) do
      %{}
    else
      fetch_fn = price_fn || (&Coinbase.price/2)
      use_cache? = Keyword.get(opts, :cache?, is_nil(price_fn))
      ttl_ms = Keyword.get(opts, :cache_ttl_ms, @spot_mark_ttl_ms)
      boundary = current_minute_boundary()

      unique_symbols =
        symbols
        |> Enum.uniq()
        |> Enum.filter(&is_binary/1)

      if use_cache? and spot_mark_cache_ready?() do
        fetch_marks_cached(unique_symbols, boundary, fetch_fn, ttl_ms)
      else
        fetch_marks_concurrently(unique_symbols, boundary, fetch_fn)
      end
    end
  end

  def spot_marks_for_symbols(_other, _opts), do: %{}

  @doc """
  Computes the full-history simulated paper portfolio leaderboard per Key for
  `fleet_id`, marking open positions with live Coinbase spot quotes (or
  caller-supplied `:mark_prices`).
  """
  def paper_leaderboard_live(fleet_id, opts \\ []) do
    {explicit_marks, opts} = Keyword.pop(opts, :mark_prices)
    {price_fn, opts} = Keyword.pop(opts, :price_fn)
    {filters, ash_opts} = Keyword.pop(opts, :filters, %{})

    read_result =
      if map_size(filters) == 0 do
        list_all_paper_orders(fleet_id, ash_opts)
      else
        list_all_paper_orders(fleet_id, filters, ash_opts)
      end

    case read_result do
      {:ok, orders} ->
        {:ok,
         paper_leaderboard_from_orders(orders, mark_prices: explicit_marks, price_fn: price_fn)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  Computes the simulated paper portfolio leaderboard directly from an already-fetched
  list of `PaperOrder` structs, avoiding a second `trading_paper_orders` query.
  """
  def paper_leaderboard_from_orders(orders, opts \\ []) when is_list(orders) do
    marks = resolve_marks(orders, opts[:mark_prices], opts[:price_fn])
    PaperMath.rank_by_key(orders, marks)
  end

  defp resolve_marks(_orders, %{} = provided, _price_fn), do: provided

  defp resolve_marks(orders, _nil, price_fn) do
    mark_opts = if price_fn, do: [price_fn: price_fn], else: []

    orders
    |> open_symbols_for_orders()
    |> spot_marks_for_symbols(mark_opts)
  end

  defp open_symbols_for_orders(orders) do
    orders
    |> PaperMath.rank_by_key(%{})
    |> Enum.flat_map(fn entry -> Map.keys(entry.positions) end)
    |> Enum.uniq()
  end

  defp current_minute_boundary do
    now = DateTime.utc_now()
    %{now | second: 0, microsecond: {0, 0}}
  end

  defp spot_mark_cache_ready?, do: Regents.Runtime.process_started?(@spot_mark_cache)

  defp fetch_marks_cached(symbols, boundary, fetch_fn, ttl_ms) do
    {cached, missing} =
      Enum.reduce(symbols, {%{}, []}, fn symbol, {hits, misses} ->
        case read_cached_spot_mark(symbol) do
          {:ok, %Decimal{} = price} -> {Map.put(hits, symbol, price), misses}
          :miss -> {hits, [symbol | misses]}
        end
      end)

    fetched =
      missing
      |> Enum.reverse()
      |> fetch_marks_concurrently(boundary, fetch_fn)

    Enum.each(fetched, fn {symbol, %Decimal{} = price} ->
      write_cached_spot_mark(symbol, price, ttl_ms)
    end)

    Map.merge(cached, fetched)
  end

  defp read_cached_spot_mark(symbol) do
    case Cachex.get(@spot_mark_cache, {:coinbase_spot_mark, symbol}) do
      {:ok, %Decimal{} = price} -> {:ok, price}
      _ -> :miss
    end
  rescue
    _ -> :miss
  catch
    :exit, _ -> :miss
  end

  defp write_cached_spot_mark(symbol, price, ttl_ms) do
    _ = Cachex.put(@spot_mark_cache, {:coinbase_spot_mark, symbol}, price, expire: ttl_ms)
    :ok
  rescue
    _ -> :ok
  catch
    :exit, _ -> :ok
  end

  defp fetch_marks_concurrently([], _boundary, _fetch_fn), do: %{}

  defp fetch_marks_concurrently(symbols, boundary, fetch_fn) do
    stream =
      Regents.BoundedTask.async_stream(
        symbols,
        fn symbol -> safe_fetch_price(symbol, boundary, fetch_fn) end,
        max_concurrency: 5,
        timeout: 4_000,
        on_timeout: :kill_task,
        ordered: false
      )

    for {:ok, {:ok, {symbol, price}}} <- stream, into: %{}, do: {symbol, price}
  end

  defp safe_fetch_price(symbol, boundary, fetch_fn) do
    case fetch_fn.(symbol, boundary) do
      {:ok, %Decimal{} = price} -> {:ok, {symbol, price}}
      _ -> :skip
    end
  rescue
    _error in [
      ArgumentError,
      FunctionClauseError,
      KeyError,
      MatchError,
      Mint.TransportError,
      Req.TransportError,
      RuntimeError
    ] ->
      :skip
  catch
    :exit, _reason -> :skip
    :throw, _value -> :skip
  end

  delegate_interface(Regents.Keyfleet.Trading.Take, [
    {:can_close_take, 2},
    {:can_close_take, 3},
    {:can_close_take, 4},
    {:can_close_take?, 2},
    {:can_close_take?, 3},
    {:can_close_take?, 4},
    {:can_falsify_take, 2},
    {:can_falsify_take, 3},
    {:can_falsify_take, 4},
    {:can_falsify_take?, 2},
    {:can_falsify_take?, 3},
    {:can_falsify_take?, 4},
    {:can_get_take, 2},
    {:can_get_take, 3},
    {:can_get_take, 4},
    {:can_get_take?, 2},
    {:can_get_take?, 3},
    {:can_get_take?, 4},
    {:can_list_takes, 2},
    {:can_list_takes, 3},
    {:can_list_takes, 4},
    {:can_list_takes?, 2},
    {:can_list_takes?, 3},
    {:can_list_takes?, 4},
    {:can_mark_take_to_market, 2},
    {:can_mark_take_to_market, 3},
    {:can_mark_take_to_market, 4},
    {:can_mark_take_to_market?, 2},
    {:can_mark_take_to_market?, 3},
    {:can_mark_take_to_market?, 4},
    {:can_open_take, 1},
    {:can_open_take, 2},
    {:can_open_take, 3},
    {:can_open_take?, 1},
    {:can_open_take?, 2},
    {:can_open_take?, 3},
    {:can_revise_take, 2},
    {:can_revise_take, 3},
    {:can_revise_take, 4},
    {:can_revise_take?, 2},
    {:can_revise_take?, 3},
    {:can_revise_take?, 4},
    {:can_verify_take_evidence, 2},
    {:can_verify_take_evidence, 3},
    {:can_verify_take_evidence, 4},
    {:can_verify_take_evidence?, 2},
    {:can_verify_take_evidence?, 3},
    {:can_verify_take_evidence?, 4},
    {:changeset_to_close_take, 1},
    {:changeset_to_close_take, 2},
    {:changeset_to_close_take, 3},
    {:changeset_to_falsify_take, 1},
    {:changeset_to_falsify_take, 2},
    {:changeset_to_falsify_take, 3},
    {:changeset_to_mark_take_to_market, 1},
    {:changeset_to_mark_take_to_market, 2},
    {:changeset_to_mark_take_to_market, 3},
    {:changeset_to_open_take, 0},
    {:changeset_to_open_take, 1},
    {:changeset_to_open_take, 2},
    {:changeset_to_revise_take, 1},
    {:changeset_to_revise_take, 2},
    {:changeset_to_revise_take, 3},
    {:changeset_to_verify_take_evidence, 1},
    {:changeset_to_verify_take_evidence, 2},
    {:changeset_to_verify_take_evidence, 3},
    {:close_take, 1},
    {:close_take, 2},
    {:close_take, 3},
    {:close_take!, 1},
    {:close_take!, 2},
    {:close_take!, 3},
    {:falsify_take, 1},
    {:falsify_take, 2},
    {:falsify_take, 3},
    {:falsify_take!, 1},
    {:falsify_take!, 2},
    {:falsify_take!, 3},
    {:get_take, 1},
    {:get_take, 2},
    {:get_take, 3},
    {:get_take!, 1},
    {:get_take!, 2},
    {:get_take!, 3},
    {:list_takes, 1},
    {:list_takes, 2},
    {:list_takes, 3},
    {:list_takes!, 1},
    {:list_takes!, 2},
    {:list_takes!, 3},
    {:mark_take_to_market, 1},
    {:mark_take_to_market, 2},
    {:mark_take_to_market, 3},
    {:mark_take_to_market!, 1},
    {:mark_take_to_market!, 2},
    {:mark_take_to_market!, 3},
    {:open_take, 0},
    {:open_take, 1},
    {:open_take, 2},
    {:open_take!, 0},
    {:open_take!, 1},
    {:open_take!, 2},
    {:query_to_get_take, 1},
    {:query_to_get_take, 2},
    {:query_to_get_take, 3},
    {:query_to_list_takes, 1},
    {:query_to_list_takes, 2},
    {:query_to_list_takes, 3},
    {:revise_take, 1},
    {:revise_take, 2},
    {:revise_take, 3},
    {:revise_take!, 1},
    {:revise_take!, 2},
    {:revise_take!, 3},
    {:verify_take_evidence, 1},
    {:verify_take_evidence, 2},
    {:verify_take_evidence, 3},
    {:verify_take_evidence!, 1},
    {:verify_take_evidence!, 2},
    {:verify_take_evidence!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Trading.TakeVersion, [
    {:can_list_take_versions, 3},
    {:can_list_take_versions, 4},
    {:can_list_take_versions, 5},
    {:can_list_take_versions?, 3},
    {:can_list_take_versions?, 4},
    {:can_list_take_versions?, 5},
    {:list_take_versions, 2},
    {:list_take_versions, 3},
    {:list_take_versions, 4},
    {:list_take_versions!, 2},
    {:list_take_versions!, 3},
    {:list_take_versions!, 4},
    {:query_to_list_take_versions, 2},
    {:query_to_list_take_versions, 3},
    {:query_to_list_take_versions, 4}
  ])

  delegate_interface(Regents.Keyfleet.Trading.TakeCritique, [
    {:can_list_take_critiques, 3},
    {:can_list_take_critiques, 4},
    {:can_list_take_critiques, 5},
    {:can_list_take_critiques?, 3},
    {:can_list_take_critiques?, 4},
    {:can_list_take_critiques?, 5},
    {:can_post_critique, 1},
    {:can_post_critique, 2},
    {:can_post_critique, 3},
    {:can_post_critique?, 1},
    {:can_post_critique?, 2},
    {:can_post_critique?, 3},
    {:can_recent_buzz, 2},
    {:can_recent_buzz, 3},
    {:can_recent_buzz, 4},
    {:can_recent_buzz?, 2},
    {:can_recent_buzz?, 3},
    {:can_recent_buzz?, 4},
    {:changeset_to_post_critique, 0},
    {:changeset_to_post_critique, 1},
    {:changeset_to_post_critique, 2},
    {:list_take_critiques, 2},
    {:list_take_critiques, 3},
    {:list_take_critiques, 4},
    {:list_take_critiques!, 2},
    {:list_take_critiques!, 3},
    {:list_take_critiques!, 4},
    {:post_critique, 0},
    {:post_critique, 1},
    {:post_critique, 2},
    {:post_critique!, 0},
    {:post_critique!, 1},
    {:post_critique!, 2},
    {:query_to_list_take_critiques, 2},
    {:query_to_list_take_critiques, 3},
    {:query_to_list_take_critiques, 4},
    {:query_to_recent_buzz, 1},
    {:query_to_recent_buzz, 2},
    {:query_to_recent_buzz, 3},
    {:recent_buzz, 1},
    {:recent_buzz, 2},
    {:recent_buzz, 3},
    {:recent_buzz!, 1},
    {:recent_buzz!, 2},
    {:recent_buzz!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Trading.PaperOrder, [
    {:can_list_all_paper_orders, 2},
    {:can_list_all_paper_orders, 3},
    {:can_list_all_paper_orders, 4},
    {:can_list_all_paper_orders?, 2},
    {:can_list_all_paper_orders?, 3},
    {:can_list_all_paper_orders?, 4},
    {:can_list_paper_orders, 2},
    {:can_list_paper_orders, 3},
    {:can_list_paper_orders, 4},
    {:can_list_paper_orders?, 2},
    {:can_list_paper_orders?, 3},
    {:can_list_paper_orders?, 4},
    {:can_place_paper_order, 1},
    {:can_place_paper_order, 2},
    {:can_place_paper_order, 3},
    {:can_place_paper_order?, 1},
    {:can_place_paper_order?, 2},
    {:can_place_paper_order?, 3},
    {:changeset_to_place_paper_order, 0},
    {:changeset_to_place_paper_order, 1},
    {:changeset_to_place_paper_order, 2},
    {:list_all_paper_orders, 1},
    {:list_all_paper_orders, 2},
    {:list_all_paper_orders, 3},
    {:list_all_paper_orders!, 1},
    {:list_all_paper_orders!, 2},
    {:list_all_paper_orders!, 3},
    {:list_paper_orders, 1},
    {:list_paper_orders, 2},
    {:list_paper_orders, 3},
    {:list_paper_orders!, 1},
    {:list_paper_orders!, 2},
    {:list_paper_orders!, 3},
    {:place_paper_order, 0},
    {:place_paper_order, 1},
    {:place_paper_order, 2},
    {:place_paper_order!, 0},
    {:place_paper_order!, 1},
    {:place_paper_order!, 2},
    {:query_to_list_all_paper_orders, 1},
    {:query_to_list_all_paper_orders, 2},
    {:query_to_list_all_paper_orders, 3},
    {:query_to_list_paper_orders, 1},
    {:query_to_list_paper_orders, 2},
    {:query_to_list_paper_orders, 3}
  ])
end
