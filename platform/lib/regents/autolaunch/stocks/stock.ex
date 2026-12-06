defmodule Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Autolaunch.Stocks.GeckoTerminal

  @page_size 20
  @last_free_page 10
  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.before_action(changeset, fn cs ->
      if Regents.ProductActivity.active?(:autolaunch), do: read_volume(cs), else: cs
    end)
  end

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

      {:error, reason} ->
        Ash.Changeset.add_error(cs, "weekly volume read failed: #{inspect(reason)}")
    end
  end

  defp volume(chain_id, token, through) do
    {net, dollar} = GeckoTerminal.network(chain_id)
    first = Date.add(through, -6)

    with {:ok, pools, complete?} <- dollar_pools(net, token, dollar, 1, []),
         {:ok, sum} <-
           Enum.reduce_while(pools, {:ok, Decimal.new(0)}, &add_pool(&1, &2, net, first, through)) do
      {:ok, Decimal.round(sum, 2), complete?}
    end
  end

  defp dollar_pools(net, token, dollar, page, found) do
    case GeckoTerminal.get("/networks/#{net}/tokens/#{token}/pools?page=#{page}") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        pair = Enum.sort(["#{net}_#{token}", "#{net}_#{dollar}"])
        found = found ++ Enum.filter(pools, &(GeckoTerminal.pair(&1) == pair))

        cond do
          length(pools) < @page_size ->
            {:ok, Enum.uniq_by(found, &get_in(&1, ["attributes", "address"])), page == 1}

          page == @last_free_page ->
            {:ok, Enum.uniq_by(found, &get_in(&1, ["attributes", "address"])), false}

          true ->
            dollar_pools(net, token, dollar, page + 1, found)
        end

      {:ok, _} ->
        {:error, {:unexpected_answer, page}}

      err ->
        err
    end
  end

  defp add_pool(pool, {:ok, sum}, net, first, through) do
    case pool_volume(net, pool["attributes"]["address"], first, through) do
      {:ok, usd} -> {:cont, {:ok, Decimal.add(sum, usd)}}
      err -> {:halt, err}
    end
  end

  defp pool_volume(net, pool, first, through) when is_binary(pool) do
    if pool =~ ~r/\A0x[0-9a-f]{40}([0-9a-f]{24}|-0x[0-9a-f]{64})?\z/i,
      do: pool_candles(net, pool, first, through),
      else: {:error, :malformed_pool}
  end

  defp pool_volume(_, _, _, _), do: {:error, :malformed_pool}

  defp pool_candles(net, pool, first, through) do
    case GeckoTerminal.get(
           "/networks/#{net}/pools/#{pool}/ohlcv/day?aggregate=1&limit=8&currency=usd"
         ) do
      {:ok, %{"data" => %{"attributes" => %{"ohlcv_list" => candles}}}} when is_list(candles) ->
        if Enum.all?(candles, &candle?/1),
          do: {:ok, week_volume(candles, first, through)},
          else: {:error, {:malformed_candles, pool}}

      {:ok, _} ->
        {:error, {:unexpected_answer, pool}}

      err ->
        err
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
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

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
                  chain_id in ^Regents.Autolaunch.Stocks.GeckoTerminal.chain_ids() and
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
    read :read do
      primary? true
      pagination keyset?: true, required?: false
    end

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
      accept [:chain_id, :address, :symbol, :name, :decimals, :route, :feed, :admitted]
      upsert? true
      upsert_identity :chain_address
      upsert_fields [:symbol, :name, :decimals, :route, :feed, :admitted]
      change set_attribute(:offered_at, &DateTime.utc_now/0)

      change fn cs, _ ->
        ticker =
          cs |> Ash.Changeset.get_attribute(:symbol) |> Regents.Autolaunch.Stocks.Assets.ticker()

        Ash.Changeset.force_change_attribute(
          cs,
          :search_words,
          Map.get(@starting_words, ticker, [])
        )
      end
    end

    update :set_search_words, accept: [:search_words]
    update :withdraw_admission, change: set_attribute(:admitted, false)

    action :sync_admissions,
      run: fn _, _ -> Regents.Autolaunch.Stocks.Stock.SyncAdmissions.run() end

    update :read_weekly_volume do
      require_atomic? false
      transaction? false
      change Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume
    end
  end

  policies do
    bypass [action([:read_weekly_volume, :sync_admissions]), AshOban.Checks.AshObanInteraction] do
      authorize_if always()
    end

    policy action_type(:read), do: authorize_if(always())

    policy action([
             :record_admission,
             :withdraw_admission,
             :set_search_words,
             :read_weekly_volume,
             :sync_admissions
           ]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, public?: true

    attribute :address, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]

    attribute :symbol, :string, allow_nil?: false, public?: true, constraints: [max_length: 32]
    attribute :name, :string, allow_nil?: false, public?: true, constraints: [max_length: 120]
    attribute :admitted, :boolean, allow_nil?: false, default: false, public?: true
    attribute :decimals, :integer, public?: true, constraints: [min: 0, max: 36]
    attribute :route, :string, public?: true, constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]
    attribute :feed, :string, public?: true, constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]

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
end
