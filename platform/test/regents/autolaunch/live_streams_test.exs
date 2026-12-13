defmodule Regents.Autolaunch.LiveStreamsTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.CoveredCalls.Book
  alias Regents.Autolaunch.MarketIntelligence
  alias Regents.Autolaunch.MarketIntelligence.Refresher
  alias RegentsWeb.Autolaunch.{OpenStreams, StreamController}
  alias RegentsWeb.{Endpoint, Router}

  @path "/api/v1/autolaunch/stream"
  @topic "autolaunch:agent_stream"
  @market :autolaunch_market_intelligence
  @stock_page :autolaunch_stock_market_data

  # Only the socket write is controlled. The request still sends actual Plug
  # chunks and receives its updates through the supervised PubSub subscription.
  defmodule Socket do
    defdelegate send_chunked(state, status, headers), to: Plug.Adapters.Test.Conn

    def chunk(state, bytes) do
      send(state.owner, {:write, self(), IO.iodata_to_binary(bytes)})

      receive do
        :accept_chunk -> Plug.Adapters.Test.Conn.chunk(state, bytes)
        :disconnect -> {:error, :closed}
      after
        2_000 -> raise "test client did not acknowledge a chunk"
      end
    end
  end

  defmodule BookStub do
    use GenServer

    @impl true
    def init(agent), do: {:ok, agent}

    @impl true
    def handle_call({:read, symbol}, _from, agent) do
      {:reply, Agent.get(agent, &Map.fetch!(&1, symbol)), agent}
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    {:ok, _} = Application.ensure_all_started(:cachex)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  setup do
    isolate_cache(@market, [:snapshot])
    isolate_cache(@stock_page, for(ticker <- ~w(MU AMD OLD), do: {:trade_spread, ticker}))

    start_supervised!(StreamController)
    :ok
  end

  defp isolate_cache(cache, keys) do
    if Process.whereis(cache) do
      for key <- keys do
        entry = Cachex.inspect!(cache, {:entry, key})

        on_exit(fn ->
          Cachex.del!(cache, key)
          if entry, do: Cachex.import!(cache, [entry])
        end)

        Cachex.del!(cache, key)
      end
    else
      start_supervised!(Supervisor.child_spec({Cachex, name: cache}, id: cache))
    end
  end

  defp ensure_task_supervisor do
    unless Process.whereis(Regents.Autolaunch.TaskSupervisor),
      do: start_supervised!({Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor})
  end

  test "only a writable serving node with chain polling enabled starts the warmer" do
    configure(:read_only, false)
    configure(:autolaunch_chain_polling_enabled, true)

    for {serving, read_only, polling, expected} <- [
          {false, false, true, false},
          {true, true, true, false},
          {true, false, false, false},
          {true, false, true, true}
        ] do
      Application.put_env(:regents, :read_only, read_only)
      Application.put_env(:regents, :autolaunch_chain_polling_enabled, polling)
      {:ok, {_flags, children}} = Regents.Autolaunch.Supervisor.init(serving?: serving)
      ids = Enum.map(children, & &1.id)
      assert @market in ids
      refute :autolaunch_stocks_assets in ids
      assert Refresher in ids == expected
    end
  end

  test "a successful pass stores the full snapshot across the next scheduled refresh" do
    sample = sample()
    subscribe(@topic)
    refresh(fn -> sample end)
    assert_receive {:autolaunch_stream, %{kind: "snapshot", data: ^sample}}, 1_000
    assert MarketIntelligence.snapshot(live?: false) == sample
    assert Cachex.ttl!(@market, :snapshot) >= 180_000
  end

  test "the default reader retains fresh failed quotes with their original times and drops expired ones" do
    configure(:autolaunch_base_deployment, :unset)
    configure(:autolaunch_robinhood_deployment, :unset)
    configure(:earn, :off)
    configure(:covered_calls, :off)
    ensure_task_supervisor()

    sample = sample()
    [fresh, old] = sample.spreads
    old = %{old | observed_at: DateTime.add(sample.observed_at, -301)}
    Cachex.put!(@market, :snapshot, %{sample | spreads: [fresh, old]})
    subscribe(@topic)
    start_supervised!({Refresher, initial_delay_ms: 0})
    assert_receive {:autolaunch_stream, %{kind: "snapshot", data: reading}}, 1_000
    assert reading.spreads == [fresh]
    assert reading.earn_leaders == []
    assert reading.covered_calls == []
    assert MarketIntelligence.snapshot(live?: false) == reading
  end

  test "read_snapshot reads covered-call books across all configured markets and retains fresh rows only for failed markets" do
    configure(
      :autolaunch_base_deployment,
      Application.app_dir(:regents, "priv/autolaunch/deployment/base.json")
    )

    configure(:autolaunch_base_deployment_id, "base-mainnet")
    # The concurrent spread reader must stay offline while the book stub runs.
    configure(:base_read_rpc_url, :unset)
    configure(:autolaunch_robinhood_deployment, :unset)
    configure(:earn, :off)
    configure(:covered_calls, :on)
    ensure_task_supervisor()

    path =
      Path.join(
        System.tmp_dir!(),
        "mi-covered-calls-multi-#{System.unique_integer([:positive])}.json"
      )

    amzn_market = %{
      symbol: "AMZNc",
      chain_id: 8453,
      stock: "0xb200000000000000000000d9192b6b456483c2e8",
      contract: "0xee5b494b7974fea38add81a92ea3c794adb8dde6",
      feed: "0x06a8e4b3abb3b7543d8396fb2b763d22820cb295"
    }

    nvda_market = %{
      symbol: "NVDAc",
      chain_id: 8453,
      stock: "0xb200000000000000000000000000000000000009",
      contract: "0x1111111111111111111111111111111111111111",
      feed: "0x2222222222222222222222222222222222222222"
    }

    File.write!(
      path,
      Jason.encode!(%{
        chain_id: 8453,
        markets: [
          Map.take(amzn_market, [:symbol, :stock, :contract, :feed]),
          Map.take(nvda_market, [:symbol, :stock, :contract, :feed])
        ]
      })
    )

    on_exit(fn ->
      :persistent_term.erase({Regents.Autolaunch.CoveredCalls.Deployment, path})
      File.rm(path)
    end)

    configure(:autolaunch_base_covered_calls_deployment, path)

    now = DateTime.utc_now(:second)
    unix = DateTime.to_unix(now)

    book_for = fn market, id ->
      {:ok,
       %{
         market: market,
         block: 100,
         now: unix,
         read_at: now,
         unit: 100_000_000,
         multiplier: 1_000_000,
         effective_at: 0,
         price: 200_000_000,
         listings: [
           %{
             id: id,
             seller: "0x3333333333333333333333333333333333333333",
             expiry: unix + 86_400,
             amount: 100_000_000,
             filled: 0,
             exercised: 0,
             strike_per_token: 210_000_000,
             premium_per_token: 5_000_000,
             stock_returned: false,
             strike_paid: 0,
             strike_collected: 0
           }
         ],
         listings_total: 1,
         bids: [],
         bids_total: 0
       }}
    end

    book_stub =
      start_supervised!(
        {Agent,
         fn ->
           %{
             "AMZNc" => book_for.(amzn_market, 101),
             "NVDAc" => {:error, :chain_unavailable}
           }
         end},
        id: :covered_calls_book_state
      )

    # This synchronous case borrows only the name. ExUnit stops the stub before
    # on_exit restores the original process with its state and ETS table intact.
    if original = Process.whereis(Book) do
      on_exit(fn -> Process.register(original, Book) end)
      Process.unregister(Book)
    end

    _book_pid =
      start_supervised!(%{
        id: Book,
        start:
          {GenServer, :start_link,
           [
             BookStub,
             book_stub,
             [name: Book]
           ]}
      })

    stale = DateTime.add(now, -301)

    Cachex.put!(@market, :snapshot, %{
      sample()
      | covered_calls: [
          %{id: 1, symbol: "AMZNc", observed_at: now},
          %{id: 2, symbol: "NVDAc", observed_at: now},
          %{id: 3, symbol: "NVDAc", observed_at: stale}
        ]
    })

    partial = MarketIntelligence.read_snapshot()

    assert Enum.map(partial.covered_calls, &{&1.symbol, &1.id}) == [
             {"AMZNc", 101},
             {"NVDAc", 2}
           ]

    Agent.update(book_stub, &Map.put(&1, "NVDAc", book_for.(nvda_market, 202)))

    full = MarketIntelligence.read_snapshot()

    assert Enum.map(full.covered_calls, &{&1.symbol, &1.id}) == [
             {"AMZNc", 101},
             {"NVDAc", 202}
           ]
  end

  test "the stock page reads the signed spread at the older block on the canonical cache and topic" do
    subscribe("autolaunch:trade:spreads")
    sample = sample()
    at = hd(sample.spreads).base_block.timestamp
    refresh(fn -> sample end)
    assert_receive :stock_spreads_updated, 1_000
    assert Cachex.get!(@stock_page, {:trade_spread, "MU"}) == {-25, "base", at}
  end

  test "out-of-order and expired quotes cannot renew a stock badge" do
    sample = sample()
    at = DateTime.to_unix(sample.observed_at)
    key = {:trade_spread, "MU"}
    newer = {99, "robinhood", at}

    Cachex.put!(@stock_page, key, newer)
    subscribe(@topic)
    old = spread("OLD", 50, at - 121)
    refresh(fn -> %{sample | spreads: [old | sample.spreads]} end)
    assert_receive {:autolaunch_stream, %{kind: "snapshot"}}, 1_000

    assert Cachex.get!(@stock_page, key) == newer
    refute Cachex.get!(@stock_page, {:trade_spread, "OLD"})
  end

  test "all four market events follow the committed snapshot with increasing IDs" do
    sample = sample()
    subscribe(@topic)
    refresh(fn -> sample end)

    ids =
      for {kind, row} <-
            [{"snapshot", sample}] ++
              Enum.map(sample.spreads, &{"spread", &1}) ++
              [
                {"earn", hd(sample.earn_leaders)},
                {"auction", hd(sample.auctions)},
                {"covered_call", hd(sample.covered_calls)}
              ] do
        assert_receive {:autolaunch_stream, %{id: id, kind: ^kind, data: ^row}}, 1_000
        id
      end

    assert ids == Enum.sort(Enum.uniq(ids))
  end

  test "a later observation broadcasts only changed market rows as deltas" do
    sample = sample()
    Cachex.put!(@market, :snapshot, sample)
    changed = %{hd(sample.spreads) | spread_bps: -40}

    newer = %{
      sample
      | spreads: [changed],
        earn_leaders: [
          %{hd(sample.earn_leaders) | observed_at: DateTime.add(sample.observed_at, 1)}
        ]
    }

    subscribe(@topic)
    refresh(fn -> newer end)
    assert_receive {:autolaunch_stream, %{kind: "snapshot", data: ^newer}}, 1_000
    assert_receive {:autolaunch_stream, %{kind: "spread", data: ^changed}}
    refute_receive {:autolaunch_stream, _}
  end

  @tag capture_log: true
  test "a reader crash leaves the prior snapshot available and the next pass succeeds" do
    sample = sample()
    Cachex.put!(@market, :snapshot, sample)
    changed = %{sample | auctions: []}
    parent = self()
    subscribe(@topic)

    pid =
      refresh(
        fn ->
          send(parent, {:reading, self()})

          receive do
            :fail -> raise "RPC unavailable"
            :recover -> changed
          end
        end,
        15
      )

    assert_receive {:reading, ^pid}, 1_000
    send(pid, :fail)
    assert_receive {:reading, ^pid}, 1_000
    assert MarketIntelligence.snapshot(live?: false) == sample
    refute_received {:autolaunch_stream, _}
    send(pid, :recover)
    assert_receive {:autolaunch_stream, %{kind: "snapshot", data: ^changed}}, 1_000
    assert Process.alive?(pid)
  end

  @tag capture_log: true
  test "a malformed reading cannot replace a valid cached snapshot" do
    sample = sample()
    Cachex.put!(@market, :snapshot, sample)
    parent = self()

    pid =
      refresh(fn ->
        send(parent, :reading)
        %{sample | spreads: [%{ticker: "MU", spread_bps: nil}]}
      end)

    assert_receive :reading, 1_000
    :sys.get_state(pid)
    assert MarketIntelligence.snapshot(live?: false) == sample
  end

  test "a slow pass has no refresh timer messages queued behind it" do
    parent = self()
    sample = sample()

    pid =
      refresh(
        fn ->
          send(parent, {:started, self()})

          receive do
            :finish -> sample
          end
        end,
        10
      )

    assert_receive {:started, ^pid}, 1_000
    refute_receive {:started, _}, 40
    assert {:messages, []} == Process.info(pid, :messages)
    send(pid, :finish)
    assert_receive {:started, ^pid}, 1_000
    send(pid, :finish)
  end

  test "once returns a framed JSON snapshot for event-stream and curl accept headers" do
    for accept <- ["text/event-stream", "*/*"] do
      conn = get(@path <> "?once=true", [{"accept", accept}])
      assert conn.status == 200
      assert conn.state == :chunked
      assert [type] = Plug.Conn.get_resp_header(conn, "content-type")
      assert type =~ "text/event-stream"
      assert Plug.Conn.get_resp_header(conn, "cache-control") == ["no-store"]
      assert Plug.Conn.get_resp_header(conn, "x-accel-buffering") == ["no"]
      assert {id, "snapshot", data} = decode(conn.resp_body)
      assert id > 0

      assert data == %{
               "observed_at" => nil,
               "spreads" => [],
               "earn_leaders" => [],
               "auctions" => [],
               "covered_calls" => []
             }

      assert Registry.count(OpenStreams) == 0
      assert Registry.lookup(Regents.PubSub, @topic) == []
    end
  end

  test "topics and the inclusive magnitude threshold filter the initial snapshot" do
    Cachex.put!(@market, :snapshot, sample())
    conn = get(@path <> "?once=true&topics=spreads,earn&min_spread_bps=25")
    assert {_, "snapshot", data} = decode(conn.resp_body)
    assert [%{"ticker" => "MU", "spread_bps" => -25}] = data["spreads"]
    assert [%{"id" => "vault"}] = data["earn_leaders"]
    refute Map.has_key?(data, "auctions")
    refute Map.has_key?(data, "covered_calls")
  end

  test "reconnecting with a valid or malformed Last-Event-ID resynchronizes from the cache" do
    Cachex.put!(@market, :snapshot, sample())

    for cursor <- ["123", "not-an-id", "-9"] do
      conn = get(@path <> "?once=true&topics=auctions", [{"last-event-id", cursor}])
      assert {_, "snapshot", %{"auctions" => [%{"id" => "auction-1"}]}} = decode(conn.resp_body)
    end
  end

  test "invalid filters produce actionable JSON before claiming a stream slot" do
    for query <- [
          "topics=",
          "topics=earn,unknown",
          "topics=spreads,",
          "min_spread_bps=-1",
          "min_spread_bps=1.5",
          "min_spread_bps=2x",
          "once=yes",
          "unknown=1",
          "topics[]=earn",
          "min_spread_bps[]=25"
        ] do
      conn = get(@path <> "?" <> query)
      assert conn.status == 400, query

      assert %{"error" => %{"code" => "invalid_request", "hint" => _}} =
               Jason.decode!(conn.resp_body)
    end

    assert Registry.count(OpenStreams) == 0
  end

  test "a full registry refuses the next request and frees the slot on disconnect" do
    configure(max_open: 1)
    task = open_stream()
    assert_receive {:write, pid, _snapshot}, 1_000
    assert Registry.count(OpenStreams) == 1
    refused = get(@path <> "?once=true")
    assert refused.status == 503
    assert %{"error" => %{"code" => "stream_full"}} = Jason.decode!(refused.resp_body)
    assert Registry.count(OpenStreams) == 1
    send(pid, :disconnect)
    assert_closed(task)
    assert get(@path <> "?once=true").status == 200
  end

  test "an open client receives filtered PubSub frames and a newer snapshot after removal" do
    task = open_stream("topics=spreads&min_spread_bps=25")
    assert_receive {:write, pid, initial}, 1_000
    assert {initial_id, "snapshot", _} = decode(initial)
    send(pid, :accept_chunk)
    sample = sample()
    refresh(fn -> sample end)
    assert_receive {:write, ^pid, snapshot_frame}, 1_000

    assert {snapshot_id, "snapshot", %{"spreads" => [%{"ticker" => "MU"}]} = data} =
             decode(snapshot_frame)

    assert snapshot_id > initial_id
    refute Map.has_key?(data, "earn_leaders")
    send(pid, :accept_chunk)
    assert_receive {:write, ^pid, delta}, 1_000
    assert {delta_id, "spread", %{"spread_bps" => -25}} = decode(delta)
    assert delta_id > snapshot_id
    send(pid, :accept_chunk)
    next = %{sample | spreads: []}
    broadcast("snapshot", next)
    assert_receive {:write, ^pid, replacement}, 1_000
    assert {replacement_id, "snapshot", %{"spreads" => []}} = decode(replacement)
    assert replacement_id > delta_id
    send(pid, :disconnect)
    assert_closed(task)
  end

  test "an idle stream sends heartbeats and removes pending messages and its timer on close" do
    configure(keep_alive_ms: 10)
    task = open_stream()
    assert_receive {:write, pid, _snapshot}, 1_000
    send(pid, :accept_chunk)
    assert_receive {:write, ^pid, ": keep-alive\n\n"}, 1_000
    broadcast("auction", %{id: "queued"})
    send(pid, :disconnect)
    assert_closed(task)
  end

  test "the public opportunities response links to the working stream" do
    conn = get("/api/v1/autolaunch/opportunities")
    assert conn.status == 200
    assert %{"stream_url" => @path} = Jason.decode!(conn.resp_body)
  end

  test "the agent setup page copies the complete curl command" do
    assert {:ok, doc} = Floki.parse_document(get("/autolaunch/agents").resp_body)

    [target] =
      doc |> Floki.find("button#copy-live-event-stream") |> Floki.attribute("data-copy-target")

    assert doc |> Floki.find("#" <> target) |> Floki.text() ==
             ~s(curl -N "https://regents.sh/api/v1/autolaunch/stream?topics=spreads,earn&min_spread_bps=25")
  end

  defp refresh(reader, interval \\ 60_000) do
    start_supervised!(
      {Refresher,
       name: :test_market_refresher, reader: reader, initial_delay_ms: 0, interval_ms: interval}
    )
  end

  defp subscribe(topic), do: Phoenix.PubSub.subscribe(Regents.PubSub, topic)

  defp broadcast(kind, data) do
    event = %{id: Refresher.next_id(), kind: kind, data: data}
    Phoenix.PubSub.broadcast(Regents.PubSub, @topic, {:autolaunch_stream, event})
  end

  defp open_stream(query \\ "") do
    conn = Plug.Test.conn(:get, @path <> "?" <> query) |> Plug.Conn.fetch_query_params()
    {_adapter, state} = conn.adapter

    Task.async(fn ->
      conn = StreamController.show(%{conn | adapter: {Socket, state}}, conn.query_params)
      assert Registry.lookup(OpenStreams, self()) == []
      refute Enum.any?(Registry.lookup(Regents.PubSub, @topic), fn {pid, _} -> pid == self() end)
      # Stay alive through another heartbeat period to detect a timer left behind.
      receive do
        :autolaunch_keep_alive -> raise "heartbeat after close"
        {:autolaunch_stream, _} -> raise "event after close"
      after
        30 -> conn
      end
    end)
  end

  defp assert_closed(task) do
    assert Task.await(task).status == 200
    assert Registry.count(OpenStreams) == 0
    assert Registry.lookup(Regents.PubSub, @topic) == []
  end

  defp get(path, headers \\ []) do
    conn = Plug.Test.conn(:get, path) |> Plug.Test.init_test_session(%{})

    headers
    |> Enum.reduce(conn, fn {key, value}, acc -> Plug.Conn.put_req_header(acc, key, value) end)
    |> Plug.Conn.fetch_query_params()
    |> Plug.Conn.put_private(:phoenix_endpoint, Endpoint)
    |> Router.call(Router.init([]))
  end

  defp decode(bytes) do
    ["id: " <> id, "event: " <> kind, "data: " <> json, "", ""] = String.split(bytes, "\n")
    {String.to_integer(id), kind, Jason.decode!(json)}
  end

  defp configure(settings), do: configure(StreamController, settings)

  defp configure(key, settings) do
    before = Application.fetch_env(:regents, key)

    if settings == :unset,
      do: Application.delete_env(:regents, key),
      else: Application.put_env(:regents, key, settings)

    on_exit(fn ->
      case before do
        {:ok, value} -> Application.put_env(:regents, key, value)
        :error -> Application.delete_env(:regents, key)
      end
    end)
  end

  defp sample do
    now = DateTime.utc_now(:second)
    at = DateTime.to_unix(now)

    %{
      observed_at: now,
      spreads: [spread("MU", -25, at - 2), spread("AMD", 24, at)],
      earn_leaders: [%{id: "vault", annual_rate_percent: "5.25", observed_at: now}],
      auctions: [%{id: "auction-1"}],
      covered_calls: [%{id: 1, symbol: "MU"}]
    }
  end

  defp spread(ticker, bps, at),
    do: %{
      ticker: ticker,
      spread_bps: bps,
      cheaper_chain: if(bps < 0, do: "base", else: "robinhood"),
      base_block: %{timestamp: at},
      robinhood_block: %{timestamp: at + 1},
      observed_at: DateTime.from_unix!(at)
    }
end
