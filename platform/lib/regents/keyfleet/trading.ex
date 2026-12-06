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

  resources do
    resource Take do
      define :list_takes, action: :in_fleet, args: [:fleet_id]
      define :get_take, action: :read, get_by: [:id], not_found_error?: false
      define :open_take, action: :open
      define :revise_take, action: :revise
      define :verify_take_evidence, action: :verify_evidence
      define :falsify_take, action: :falsify
      define :close_take, action: :close
      define :mark_take_to_market, action: :mark_to_market
    end

    resource TakeVersion do
      define :list_take_versions, action: :for_take, args: [:fleet_id, :take_id]
    end

    resource TakeCritique do
      define :list_take_critiques, action: :for_take, args: [:fleet_id, :take_id]
      define :recent_buzz, action: :recent_in_fleet, args: [:fleet_id]
      define :post_critique, action: :post
    end

    resource PaperOrder do
      define :list_paper_orders, action: :in_fleet, args: [:fleet_id]
      define :list_all_paper_orders, action: :all_in_fleet, args: [:fleet_id]
      define :place_paper_order, action: :place
    end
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

  Safely returns `%{}` when offline, on error, or in `:test` unless a custom
  `:price_fn` option is provided.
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
      boundary = current_minute_boundary()

      symbols
      |> Enum.uniq()
      |> Enum.filter(&is_binary/1)
      |> fetch_marks_concurrently(boundary, fetch_fn)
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
end
