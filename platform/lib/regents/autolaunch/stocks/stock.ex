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
