defmodule Regents.Autolaunch.Stocks.StockCandidate.ListFeeds do
  @moduledoc false
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Stocks.Assets

  @directory "https://reference-data-directory.vercel.app"
  @lists %{
    8453 => {"feeds-ethereum-mainnet-base-1.json", :coinbase},
    4663 => {"feeds-robinhood-mainnet.json", :robinhood}
  }
  @most_stock_feeds 200
  @most_bytes 4_000_000
  @actor %Regents.Account.Actors.System{}

  def run do
    for %{launchpad: lp, chain_id: cid} <- Launchpads.configured(),
        lp in [:base_memestock, :robinhood_memestock],
        is_map_key(@lists, cid) do
      list(cid)
    end
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  defp list(cid) do
    {file, issuer} = Map.fetch!(@lists, cid)

    with {:ok, feeds} <- stock_feeds(file, issuer),
         {:ok, stocks} <- Regents.Autolaunch.chain_stocks(cid, actor: @actor),
         {:ok, listed} <- Regents.Autolaunch.chain_stock_candidates(cid, actor: @actor) do
      admitted = for %{admitted: true, symbol: s} <- stocks, do: Assets.ticker(s)
      wanted = Map.drop(feeds, admitted)

      kept =
        for {t, f} <- wanted,
            do:
              Regents.Autolaunch.list_stock_candidate(%{chain_id: cid, ticker: t, feed: f},
                actor: @actor
              )

      removed =
        for c <- listed,
            not is_map_key(wanted, c.ticker),
            do: Regents.Autolaunch.unlist_stock_candidate(c, actor: @actor)

      Enum.find(kept ++ removed, :ok, &match?({:error, _}, &1))
    end
  end

  defp stock_feeds(file, issuer) do
    case Req.get("#{@directory}/#{file}",
           headers: [accept: "application/json"],
           redirect: false,
           connect_options: [timeout: 5_000],
           receive_timeout: 15_000,
           retry: :transient,
           retry_delay: &(&1 * 30_000 + 30_000),
           max_retries: 2,
           retry_log_level: false,
           compressed: false,
           raw: true,
           into: &taken/2
         ) do
      {:ok, %{status: 200, body: body}} when byte_size(body) <= @most_bytes ->
        decoded(body, issuer)

      {:ok, %{status: 200}} ->
        {:error, :answer_too_large}

      {:ok, %{status: s}} ->
        {:error, {:status, s}}

      {:error, e} ->
        {:error, Exception.message(e)}
    end
  end

  defp taken({:data, data}, {req, resp}) do
    resp = update_in(resp.body, &(&1 <> data))
    if byte_size(resp.body) > @most_bytes, do: {:halt, {req, resp}}, else: {:cont, {req, resp}}
  end

  defp decoded(body, issuer) do
    case Jason.decode(body) do
      {:ok, feeds} when is_list(feeds) -> named(feeds, issuer)
      _ -> {:error, :unexpected_answer}
    end
  end

  defp named(feeds, issuer) do
    found =
      for %{"name" => name, "proxyAddress" => proxy} = f <- feeds,
          is_binary(name) and is_binary(proxy),
          t = ticker(issuer, name, f["assetName"]),
          addr = String.downcase(proxy),
          addr =~ ~r/\A0x[0-9a-f]{40}\z/,
          into: %{},
          do: {t, addr}

    case map_size(found) do
      0 -> {:error, :no_stock_feed_listed}
      n when n > @most_stock_feeds -> {:error, :too_many_stock_feeds}
      _ -> {:ok, found}
    end
  end

  defp ticker(:coinbase, "Coinbase " <> l, _), do: plain(l) || priced_in_usd(l)
  defp ticker(:robinhood, "Robinhood " <> p, _), do: priced_in_usd(p)

  defp ticker(:robinhood, p, a) when is_binary(a),
    do: if(String.ends_with?(a, "Robinhood Token"), do: priced_in_usd(p))

  defp ticker(_, _, _), do: nil

  defp priced_in_usd(p) do
    case String.split(p, [" / USD", "-USD"]) do
      [t, ""] -> plain(t)
      _ -> nil
    end
  end

  defp plain(t), do: if(t =~ ~r/\A[A-Z0-9.]{1,12}\z/, do: t)
end

defmodule Regents.Autolaunch.Stocks.StockCandidate do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  oban do
    scheduled_actions do
      schedule :list_feeds, "2 * * * *" do
        action :list_feeds
        queue(:autolaunch_outside_calls)
        max_attempts(3)
        worker_opts(unique: [fields: [:worker], period: :infinity, states: :incomplete])
        worker_module_name(Regents.Autolaunch.Stocks.StockCandidate.Workers.ListFeeds)
      end
    end

    triggers do
      trigger :read_market do
        action :read_market
        read_action :read
        worker_read_action(:read)
        queue(:autolaunch_stock_candidates)
        scheduler_queue(:autolaunch_default)
        scheduler_cron("5,15,25,35,45,55 * * * *")
        sort tried_at: :asc_nils_first
        record_limit(3)
        max_attempts(1)
        on_error(:mark_tried)
        on_error_fails_job?(true)
        timeout :timer.seconds(30)
        worker_module_name(Regents.Autolaunch.Stocks.StockCandidate.Workers.ReadMarket)
        scheduler_module_name(Regents.Autolaunch.Stocks.StockCandidate.Schedulers.ReadMarket)
      end
    end
  end

  postgres do
    table "stock_candidates"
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
      prepare build(sort: [ticker: :asc])
    end

    read :eligible do
      filter expr(status == :qualifies)

      prepare build(
                sort: [liquidity_usd: :desc, ticker: :asc],
                select: [:chain_id, :ticker, :liquidity_usd]
              )
    end

    create :list do
      accept [:chain_id, :ticker, :feed]
      upsert? true
      upsert_identity :chain_ticker
      upsert_fields [:feed, :status, :token, :pool, :venue, :liquidity_usd, :read_at, :tried_at]
      upsert_condition expr(feed != upsert_conflict(:feed))
      return_skipped_upsert? true
    end

    destroy :unlist

    action :list_feeds do
      run fn _input, _context -> Regents.Autolaunch.Stocks.StockCandidate.ListFeeds.run() end
    end

    # database transaction is held open around the reads.
    update :read_market do
      require_atomic? false
      transaction? false
      change Regents.Autolaunch.Stocks.StockCandidate.ReadMarket
    end

    update :mark_tried do
      change set_attribute(:tried_at, &DateTime.utc_now/0)
    end
  end

  policies do
    bypass [
      action([:read, :read_market, :mark_tried, :list_feeds]),
      AshOban.Checks.AshObanInteraction
    ] do
      authorize_if always()
    end

    bypass action(:eligible) do
      authorize_if always()
    end

    policy always() do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]

    attribute :ticker, :string,
      allow_nil?: false,
      constraints: [match: ~r/\A[A-Z0-9.]{1,12}\z/]

    attribute :feed, :string,
      allow_nil?: false,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]

    attribute :status, :atom,
      allow_nil?: false,
      default: :unread,
      constraints: [one_of: [:unread, :qualifies, :thin_pool, :no_dollar_pool, :feed_silent]]

    attribute :token, :string, constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]
    attribute :pool, :string, constraints: [max_length: 120]
    attribute :venue, :string, constraints: [max_length: 80]
    attribute :liquidity_usd, :decimal, constraints: [min: 0]
    attribute :read_at, :utc_datetime_usec
    attribute :tried_at, :utc_datetime_usec
    timestamps()
  end

  identities do
    identity :chain_ticker, [:chain_id, :ticker]
  end
end
