defmodule Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Autolaunch.Stocks.Stock

  @page_size 20
  @last_free_page 10
  @impl true
  def change(cs, _, _),
    do:
      Ash.Changeset.before_action(
        cs,
        &if(Regents.ProductActivity.active?(:autolaunch), do: read_volume(&1), else: &1)
      )

  defp read_volume(cs) do
    through = Date.add(Date.utc_today(), -1)

    case volume(cs.data.chain_id, String.downcase(cs.data.address), through) do
      {:ok, usd, complete?} ->
        Ash.Changeset.force_change_attributes(cs, %{
          weekly_volume_usd: usd,
          weekly_volume_complete: complete?,
          weekly_volume_through: through
        })

      {:error, r} ->
        Ash.Changeset.add_error(cs, "weekly volume read failed: #{inspect(r)}")
    end
  end

  defp volume(chain_id, token, through) do
    {net, dollar} = Stock.gecko_network(chain_id)
    first = Date.add(through, -6)

    with {:ok, pools, complete?} <- dollar_pools(net, token, dollar, 1, []),
         {:ok, sum} <-
           Enum.reduce_while(pools, {:ok, Decimal.new(0)}, &add_pool(&1, &2, net, first, through)),
         do: {:ok, Decimal.round(sum, 2), complete?}
  end

  defp dollar_pools(net, token, dollar, page, found) do
    case Stock.gecko_get("/networks/#{net}/tokens/#{token}/pools?page=#{page}") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        pair = Enum.sort(["#{net}_#{token}", "#{net}_#{dollar}"])
        found = found ++ Enum.filter(pools, &(Stock.gecko_pair(&1) == pair))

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
    path = "/networks/#{net}/pools/#{pool}/ohlcv/day?aggregate=1&limit=8&currency=usd"

    case Stock.gecko_get(path) do
      {:ok, %{"data" => %{"attributes" => %{"ohlcv_list" => cs}}}} when is_list(cs) ->
        if Enum.all?(cs, &candle?/1),
          do: {:ok, week_volume(cs, first, through)},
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

  def gecko_get(path),
    do:
      gecko_req(path,
        retry: :transient,
        retry_delay: &(&1 * 30_000 + 30_000),
        max_retries: 2,
        retry_log_level: false
      )

  def gecko_get_once(path), do: gecko_req(path, retry: false)

  defp gecko_req(path, retry) do
    opts =
      [
        headers: [accept: "application/json"],
        redirect: false,
        connect_options: [timeout: 5_000],
        receive_timeout: 15_000
      ] ++ retry

    case Req.get(@gecko_api <> path, opts) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: s}} -> {:error, {:status, s}}
      {:error, e} -> {:error, Exception.message(e)}
    end
  end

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
