defmodule Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume do
  @moduledoc false
  use Ash.Resource.Change
  require Logger
  alias Ash.Error.Unknown.UnknownError
  alias Regents.Autolaunch.Stocks.Stock

  @page_size 20
  @last_free_page 10
  # Leave three minutes of headroom before the trigger's fifteen-minute timeout
  # so a high-pool stock records a truthful floor instead of timing out empty.
  @default_budget_ms :timer.minutes(12)

  @impl true
  def change(cs, _, _),
    do:
      Ash.Changeset.before_action(
        cs,
        &if(Regents.ProductActivity.active?(:autolaunch), do: read_volume(&1), else: &1)
      )

  defp read_volume(cs) do
    stock = cs.data
    through = Date.add(Date.utc_today(), -1)

    case volume(stock.chain_id, String.downcase(stock.address), through) do
      {:ok, usd, complete?} ->
        Ash.Changeset.force_change_attributes(cs, %{
          weekly_volume_usd: usd,
          weekly_volume_complete: complete?,
          weekly_volume_through: through
        })

      {:error, {:gecko_terminal, reason}} ->
        Logger.warning(
          "stock #{stock.symbol} weekly volume not read: GeckoTerminal answered #{inspect(reason)}"
        )

        cs

      {:error, r} ->
        Ash.Changeset.add_error(
          cs,
          UnknownError.exception(error: "weekly volume read failed: #{inspect(r)}")
        )
    end
  end

  defp volume(chain_id, token, through) do
    {net, dollar} = Stock.gecko_network(chain_id)
    first = Date.add(through, -6)
    deadline = System.monotonic_time(:millisecond) + budget_ms()

    with {:ok, pools, pages_complete?} <- dollar_pools(net, token, dollar, 1, [], deadline),
         {:ok, sum, pools_complete?} <- sum_pools(pools, net, first, through, deadline),
         do: {:ok, Decimal.round(sum, 2), pages_complete? and pools_complete?}
  end

  defp dollar_pools(net, token, dollar, page, found, deadline) do
    if page > 1 and budget_spent?(deadline) do
      budget_exhausted_or_listed(found)
    else
      fetch_dollar_pools_page(net, token, dollar, page, found, deadline)
    end
  end

  defp budget_exhausted_or_listed([]), do: {:error, {:gecko_terminal, :budget_exhausted}}
  defp budget_exhausted_or_listed(found), do: listed(found, false)

  defp fetch_dollar_pools_page(net, token, dollar, page, found, deadline) do
    case Stock.gecko_get("/networks/#{net}/tokens/#{token}/pools?page=#{page}") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        pair = Enum.sort(["#{net}_#{token}", "#{net}_#{dollar}"])
        found = found ++ Enum.filter(pools, &(Stock.gecko_pair(&1) == pair))
        continue_dollar_pools(pools, net, token, dollar, page, found, deadline)

      {:ok, _} ->
        {:error, {:unexpected_answer, page}}

      {:error, reason} ->
        {:error, {:gecko_terminal, reason}}
    end
  end

  defp continue_dollar_pools(pools, _net, _token, _dollar, page, found, _deadline)
       when length(pools) < @page_size,
       do: listed(found, page == 1)

  defp continue_dollar_pools(_pools, _net, _token, _dollar, @last_free_page, found, _deadline),
    do: listed(found, false)

  defp continue_dollar_pools(_pools, net, token, dollar, page, found, deadline),
    do: dollar_pools(net, token, dollar, page + 1, found, deadline)

  defp listed(pools, complete?),
    do: {:ok, Enum.uniq_by(pools, &get_in(&1, ["attributes", "address"])), complete?}

  defp sum_pools(pools, net, first, through, deadline) do
    pools
    |> Enum.reduce_while(
      {:ok, Decimal.new(0), 0, true},
      &add_budgeted_pool(&1, &2, net, first, through, deadline)
    )
    |> case do
      {:ok, sum, _counted, complete?} -> {:ok, sum, complete?}
      err -> err
    end
  end

  defp add_budgeted_pool(pool, {:ok, sum, counted, _complete?}, net, first, through, deadline) do
    if budget_spent?(deadline) do
      halt_on_budget(sum, counted)
    else
      accumulate_pool_volume(pool, sum, counted, net, first, through)
    end
  end

  defp halt_on_budget(sum, counted) when counted > 0, do: {:halt, {:ok, sum, counted, false}}
  defp halt_on_budget(_sum, _counted), do: {:halt, {:error, {:gecko_terminal, :budget_exhausted}}}

  defp accumulate_pool_volume(pool, sum, counted, net, first, through) do
    case pool_volume(net, pool["attributes"]["address"], first, through) do
      {:ok, usd} -> {:cont, {:ok, Decimal.add(sum, usd), counted + 1, true}}
      err -> {:halt, err}
    end
  end

  defp budget_spent?(deadline), do: System.monotonic_time(:millisecond) >= deadline

  defp budget_ms do
    Application.get_env(:regents, __MODULE__, [])
    |> Keyword.get(:budget_ms, @default_budget_ms)
  end

  defp pool_volume(net, pool, first, through) when is_binary(pool) do
    if pool =~ ~r/\A0x[0-9a-f]{40}([0-9a-f]{24}|-0x[0-9a-f]{64})?\z/i,
      do: pool_candles(net, pool, first, through),
      else: {:error, :malformed_pool}
  end

  defp pool_volume(_, _, _, _), do: {:error, :malformed_pool}

  defp pool_candles(net, pool, first, through) do
    path = "/networks/#{net}/pools/#{pool}/ohlcv/day?aggregate=1&limit=8&currency=usd"

    case Stock.gecko_get(path) do
      {:ok, %{"data" => %{"attributes" => %{"ohlcv_list" => cs}}}} when is_list(cs) ->
        if Enum.all?(cs, &candle?/1),
          do: {:ok, week_volume(cs, first, through)},
          else: {:error, {:malformed_candles, pool}}

      {:ok, _} ->
        {:error, {:unexpected_answer, pool}}

      {:error, reason} ->
        {:error, {:gecko_terminal, reason}}
    end
  end

  defp candle?([s, o, h, l, c, u]) when is_integer(s),
    do: Enum.all?([o, h, l, c, u], &(is_number(&1) and &1 >= 0))

  defp candle?(_), do: false

  defp week_volume(candles, first, through) do
    for [s, _, _, _, _, u] <- candles,
        day = s |> DateTime.from_unix!() |> DateTime.to_date(),
        Date.compare(day, first) != :lt and Date.compare(day, through) != :gt,
        reduce: Decimal.new(0) do
      sum -> Decimal.add(sum, if(is_float(u), do: Decimal.from_float(u), else: Decimal.new(u)))
    end
  end
end

defmodule Regents.Autolaunch.Stocks.Stock do
  @moduledoc false
  alias Regents.Account.Actors.System

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @addr [match: ~r/\A0x[0-9a-f]{40}\z/]
  @system_actions ~w(record_admission withdraw_admission set_search_words read_weekly_volume sync_admissions)a
  @starting_words %{
    "AAPL" => ["Apple Inc", "iPhone"],
    "AMD" => ["Advanced Micro Devices"],
    "AMZN" => ["Amazon.com", "AWS"],
    "BABA" => ["Alibaba"],
    "COIN" => ["Coinbase"],
    "CRCL" => ["Circle", "USDC"],
    "DELL" => ["Dell Technologies"],
    "GME" => ["GameStop"],
    "GOOGL" => ["Alphabet", "Google"],
    "INTC" => ["Intel"],
    "META" => ["Meta Platforms", "Facebook", "Instagram"],
    "MSFT" => ["Microsoft"],
    "MSTR" => ["Strategy", "MicroStrategy"],
    "MU" => ["Micron Technology"],
    "NVDA" => ["NVIDIA"],
    "PLTR" => ["Palantir"],
    "QQQ" => ["Nasdaq 100", "Invesco QQQ"],
    "SGOV" => ["Treasury bills", "T-bills"],
    "SLV" => ["Silver", "iShares Silver Trust"],
    "SNDK" => ["Sandisk"],
    "SPCX" => ["SpaceX"],
    "SPY" => ["S&P 500", "SPDR"],
    "TSLA" => ["Tesla"],
    "TSM" => ["TSMC", "Taiwan Semiconductor"],
    "USAR" => ["USA Rare Earth"],
    "USO" => ["Oil", "United States Oil Fund"]
  }

  oban do
    scheduled_actions do
      schedule :sync_admissions, "*/5 * * * *" do
        action :sync_admissions
        queue(:autolaunch_stock_admissions)
        max_attempts(3)
        worker_opts(unique: [fields: [:worker], period: :infinity, states: :incomplete])
        worker_module_name(Regents.Autolaunch.Stocks.Stock.Workers.SyncAdmissions)
      end
    end

    triggers do
      trigger :read_weekly_volume do
        action :read_weekly_volume
        read_action :read
        worker_read_action(:read)
        queue(:autolaunch_stock_volume)
        scheduler_queue(:autolaunch_default)
        scheduler_cron("*/30 * * * *")
        max_attempts(1)
        timeout :timer.minutes(15)

        where expr(
                admitted == true and
                  chain_id in [8453, 4663] and
                  (is_nil(weekly_volume_through) or
                     weekly_volume_through < fragment("(now() AT TIME ZONE 'UTC')::date - 1"))
              )

        worker_module_name(Regents.Autolaunch.Stocks.Stock.Workers.ReadWeeklyVolume)
        scheduler_module_name(Regents.Autolaunch.Stocks.Stock.Schedulers.ReadWeeklyVolume)
      end
    end
  end

  postgres do
    table "stocks"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :read, primary?: true, do: pagination(keyset?: true, required?: false)

    read :on_chain do
      argument :chain_id, :integer, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id))
    end

    read :launch_currencies do
      argument :chain_id, :integer, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and not is_nil(route))
      prepare build(load: [:search_text], sort: [symbol: :asc])
    end

    create :record_admission do
      accept ~w(chain_id address symbol name decimals route feed admitted)a
      upsert? true
      upsert_identity :chain_address
      upsert_fields ~w(symbol name decimals route feed admitted)a
      change set_attribute(:offered_at, &DateTime.utc_now/0)

      change fn cs, _ ->
        t =
          cs |> Ash.Changeset.get_attribute(:symbol) |> Regents.Autolaunch.Stocks.Assets.ticker()

        Ash.Changeset.force_change_attribute(cs, :search_words, Map.get(@starting_words, t, []))
      end
    end

    update :set_search_words, accept: [:search_words]
    update :withdraw_admission, do: change(set_attribute(:admitted, false))

    action :sync_admissions,
      run: fn _, _ -> Regents.Autolaunch.Stocks.Stock.SyncAdmissions.run() end

    update :read_weekly_volume do
      require_atomic? false
      transaction? false
      change Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume
    end
  end

  policies do
    bypass [action([:read_weekly_volume, :sync_admissions]), AshOban.Checks.AshObanInteraction],
      do: authorize_if(always())

    policy action_type(:read), do: authorize_if(always())
    policy action(@system_actions), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, public?: true
    attribute :address, :string, allow_nil?: false, public?: true, constraints: @addr
    attribute :symbol, :string, allow_nil?: false, public?: true, constraints: [max_length: 32]
    attribute :name, :string, allow_nil?: false, public?: true, constraints: [max_length: 120]
    attribute :admitted, :boolean, allow_nil?: false, default: false, public?: true
    attribute :decimals, :integer, public?: true, constraints: [min: 0, max: 36]
    attribute :route, :string, public?: true, constraints: @addr
    attribute :feed, :string, public?: true, constraints: @addr

    attribute :search_words, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true,
      constraints: [items: [max_length: 80]]

    attribute :weekly_volume_usd, :decimal, public?: true, constraints: [min: 0]
    attribute :weekly_volume_complete, :boolean, allow_nil?: false, default: false, public?: true
    attribute :weekly_volume_through, :date, public?: true
    attribute :offered_at, :utc_datetime_usec, public?: true
    timestamps()
  end

  calculations do
    calculate :search_text,
              :string,
              expr(
                fragment(
                  "concat_ws(' ', ?, ?, array_to_string(?, ' '))",
                  symbol,
                  name,
                  search_words
                )
              )
  end

  identities do
    identity :chain_address, [:chain_id, :address]
  end

  @gecko_api "https://api.geckoterminal.com/api/v2"
  @default_gecko_min_interval_ms 6_500
  @default_gecko_retry_base_ms 30_000
  @default_gecko_max_retry_after_ms 120_000
  @default_gecko_cooldown_ms 60_000
  @gecko_pace_key {__MODULE__, :gecko_pace_slots}
  @gecko_pace_slot 1
  @gecko_cooldown_slot 2
  @gecko_nets %{
    8453 => {"base", "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"},
    4663 => {"robinhood", "0x5fc5360d0400a0fd4f2af552add042d716f1d168"}
  }

  def gecko_network(cid), do: Map.fetch!(@gecko_nets, cid)

  def gecko_pair(%{"relationships" => r}) do
    ~w(base_token quote_token)
    |> Enum.map(&(r |> get_in([&1, "data", "id"]) |> to_string() |> String.downcase()))
    |> Enum.sort()
  end

  def gecko_pair(_), do: nil

  def gecko_get(path) do
    gecko_req(path,
      retry:
        RegentHttp.transient_retry(
          base_ms: gecko_retry_base_ms(),
          max_ms: gecko_max_retry_after_ms(),
          on_rate_limit: &record_gecko_cooldown/1
        ),
      max_retries: 2,
      retry_log_level: false
    )
  end

  def gecko_get_once(path) do
    case gecko_cooldown_remaining_ms() do
      remaining when remaining > 0 ->
        {:error, {:rate_limited, remaining}}

      0 ->
        gecko_req(path, retry: false)
    end
  end

  @doc """
  Non-blocking single GeckoTerminal read for interactive page caches.
  Never sleeps behind the background pacer, but immediately returns
  `{:error, {:rate_limited, remaining_ms}}` while a shared 429/503 cooldown is
  active and updates that cooldown if GeckoTerminal refuses the request.
  """
  def gecko_get_for_page(path) do
    case gecko_cooldown_remaining_ms() do
      remaining when remaining > 0 ->
        {:error, {:rate_limited, remaining}}

      0 ->
        try do
          case Req.get(@gecko_api <> path,
                 headers: [accept: "application/json"],
                 redirect: false,
                 connect_options: [timeout: 3_000],
                 receive_timeout: 5_000,
                 retry: false
               ) do
            {:ok, %{status: 200, body: body}} ->
              {:ok, body}

            {:ok, %Req.Response{status: status} = response} when status in [429, 503] ->
              wait =
                RegentHttp.retry_after_ms(response, max_ms: gecko_max_retry_after_ms()) ||
                  gecko_cooldown_ms()

              record_gecko_cooldown(wait)
              {:error, {:rate_limited, wait}}

            {:ok, %{status: status}} ->
              {:error, {:status, status}}

            {:error, e} ->
              {:error, Exception.message(e)}
          end
        after
          mark_gecko_finished()
        end
    end
  rescue
    # Finch raises, not returns, when no pooled connection frees up in time.
    _error -> {:error, "connection pool unavailable"}
  end

  @doc false
  def reset_gecko_pace do
    ref = gecko_pace_ref()
    :atomics.put(ref, @gecko_pace_slot, 0)
    :atomics.put(ref, @gecko_cooldown_slot, 0)
    :ok
  end

  defp gecko_req(path, retry) do
    gecko_pace()

    opts =
      [
        headers: [accept: "application/json"],
        redirect: false,
        connect_options: [timeout: 5_000],
        receive_timeout: 15_000
      ] ++ retry

    try do
      case Req.get(@gecko_api <> path, opts) do
        {:ok, %{status: 200, body: body}} ->
          {:ok, body}

        {:ok, %Req.Response{status: status} = response} when status in [429, 503] ->
          wait =
            RegentHttp.retry_after_ms(response, max_ms: gecko_max_retry_after_ms()) ||
              gecko_cooldown_ms()

          record_gecko_cooldown(wait)
          {:error, {:status, status}}

        {:ok, %{status: s}} ->
          {:error, {:status, s}}

        {:error, e} ->
          {:error, Exception.message(e)}
      end
    after
      mark_gecko_finished()
    end
  end

  defp gecko_pace do
    wait =
      case gecko_min_interval_ms() do
        interval when interval > 0 -> reserve_gecko_slot(gecko_pace_ref(), interval)
        _none -> gecko_cooldown_remaining_ms()
      end

    if wait > 0, do: Process.sleep(wait)
  end

  defp reserve_gecko_slot(ref, interval) do
    now = gecko_monotonic_ms()
    prev = :atomics.get(ref, @gecko_pace_slot)
    cooldown_until = :atomics.get(ref, @gecko_cooldown_slot)
    base = if prev == 0, do: now, else: max(now, prev + interval)
    target = max(base, cooldown_until)

    case :atomics.compare_exchange(ref, @gecko_pace_slot, prev, target) do
      :ok -> max(target - now, 0)
      _actual -> reserve_gecko_slot(ref, interval)
    end
  end

  defp mark_gecko_finished do
    if gecko_min_interval_ms() > 0 do
      bump_gecko_slot(gecko_pace_ref(), @gecko_pace_slot, gecko_monotonic_ms())
    end
  end

  defp record_gecko_cooldown(wait_ms) when is_integer(wait_ms) and wait_ms > 0 do
    bump_gecko_slot(gecko_pace_ref(), @gecko_cooldown_slot, gecko_monotonic_ms() + wait_ms)
  end

  defp record_gecko_cooldown(_wait_ms), do: :ok

  defp gecko_cooldown_remaining_ms do
    until = :atomics.get(gecko_pace_ref(), @gecko_cooldown_slot)
    if until > 0, do: max(until - gecko_monotonic_ms(), 0), else: 0
  end

  defp bump_gecko_slot(ref, slot, target) do
    prev = :atomics.get(ref, slot)

    if target > prev do
      case :atomics.compare_exchange(ref, slot, prev, target) do
        :ok -> :ok
        _actual -> bump_gecko_slot(ref, slot, target)
      end
    end
  end

  defp gecko_pace_ref do
    case :persistent_term.get(@gecko_pace_key, nil) do
      nil ->
        ref = :atomics.new(2, signed: true)
        :persistent_term.put(@gecko_pace_key, ref)
        ref

      ref ->
        ref
    end
  end

  defp gecko_monotonic_ms do
    start_ms =
      Elixir.System.convert_time_unit(:erlang.system_info(:start_time), :native, :millisecond)

    Elixir.System.monotonic_time(:millisecond) - start_ms + 1
  end

  defp gecko_config, do: Application.get_env(:regents, __MODULE__, [])

  defp gecko_min_interval_ms,
    do: Keyword.get(gecko_config(), :gecko_min_interval_ms, @default_gecko_min_interval_ms)

  defp gecko_retry_base_ms,
    do: Keyword.get(gecko_config(), :gecko_retry_base_ms, @default_gecko_retry_base_ms)

  defp gecko_cooldown_ms,
    do: Keyword.get(gecko_config(), :gecko_cooldown_ms, @default_gecko_cooldown_ms)

  defp gecko_max_retry_after_ms,
    do: Keyword.get(gecko_config(), :gecko_max_retry_after_ms, @default_gecko_max_retry_after_ms)

  code_interface do
    define :chain_stocks,
      action: :on_chain,
      args: [:chain_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :launch_currency_stocks,
      action: :launch_currencies,
      args: [:chain_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_stock_admission,
      action: :record_admission,
      functions: [:subject, :can, :can?, :action, :action!]

    define :withdraw_stock_admission,
      action: :withdraw_admission,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
