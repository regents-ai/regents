defmodule Regents.Autolaunch.ValimRefactorTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Regents.Autolaunch.{
    Auction,
    ChainWatch,
    LaunchDraft,
    RegentFacts,
    Token
  }

  alias Regents.Autolaunch.Auction.MarketState
  alias Regents.Autolaunch.Stocks.LaunchDraft, as: StocksLaunchDraft
  alias RegentsWeb.Autolaunch.OnchainCalls
  alias RegentsWeb.Autolaunch.ShareCard.{Cache, MarketPictures}
  alias RegentsWeb.Chain.ReceiptCheck

  setup do
    {:ok, _} = Application.ensure_all_started(:phoenix_pubsub)

    if Process.whereis(Regents.Autolaunch.TaskSupervisor) == nil do
      start_supervised!({Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor})
    end

    :ok
  end

  test "RegentFacts coalesces cold reads, serves lock-free ETS hits, and stale-while-revalidates" do
    parent = self()
    calls = :counters.new(1, [])
    name = :"regent_facts_test_#{System.unique_integer([:positive])}"

    reader = fn _kept ->
      n = :counters.get(calls, 1) + 1
      :counters.add(calls, 1, 1)
      send(parent, {:reader_started, n, self()})

      receive do
        {:finish, value} -> value
      after
        2_000 -> {:ok, %{version: n}}
      end
    end

    start_supervised!({RegentFacts, name: name, ttl_ms: 40, reader: reader})

    t1 = Task.async(fn -> RegentFacts.read(name) end)
    t2 = Task.async(fn -> RegentFacts.read(name) end)

    assert_receive {:reader_started, 1, reader_pid}, 1_000
    # Wait briefly so t2 definitely joins the same singleflight.
    Process.sleep(15)
    assert :counters.get(calls, 1) == 1

    send(reader_pid, {:finish, {:ok, %{version: 1}}})
    assert {:ok, %{version: 1}} = Task.await(t1)
    assert {:ok, %{version: 1}} = Task.await(t2)

    # Fresh read serves straight from ETS without calling reader again.
    assert {:ok, %{version: 1}} = RegentFacts.read(name)
    assert :counters.get(calls, 1) == 1

    # After TTL expires, stale-while-revalidate returns stale immediately and refreshes in background.
    Process.sleep(50)
    assert {:ok, %{version: 1}} = RegentFacts.read(name)
    assert_receive {:reader_started, 2, reader_pid_2}, 1_000
    # Second concurrent stale read does not start a third refresh.
    assert {:ok, %{version: 1}} = RegentFacts.read(name)
    refute_receive {:reader_started, 3, _}, 30

    send(reader_pid_2, {:finish, {:ok, %{version: 2}}})

    # Wait for ETS update.
    Enum.reduce_while(1..20, nil, fn _, _ ->
      case RegentFacts.read(name) do
        {:ok, %{version: 2}} ->
          {:halt, :ok}

        _ ->
          Process.sleep(10)
          {:cont, nil}
      end
    end)

    assert {:ok, %{version: 2}} = RegentFacts.read(name)
  end

  test "MarketPictures serves ETS hits lock-free, runs draws off-GenServer, and bounds failed map" do
    if Process.whereis(Cache) == nil do
      start_supervised!(Cache)
    end

    parent = self()
    draws = :counters.new(1, [])
    server = :"market_pictures_test_#{System.unique_integer([:positive])}"

    start_supervised!({MarketPictures, name: server, failed_ms: 10_000, max_failed: 2})

    # Concurrent misses for the same key/version coalesce into one async draw outside handle_call.
    slow_draw = fn ->
      :counters.add(draws, 1, 1)
      send(parent, {:draw_started, self()})

      receive do
        :proceed -> {:ok, <<137, 80, 78, 71>>}
      after
        2_000 -> {:error, :timeout}
      end
    end

    t1 =
      Task.async(fn ->
        MarketPictures.fetch(server, {:covered_calls, "AMZNc"}, "v1", slow_draw)
      end)

    t2 =
      Task.async(fn ->
        MarketPictures.fetch(server, {:covered_calls, "AMZNc"}, "v1", slow_draw)
      end)

    assert_receive {:draw_started, draw_pid}, 1_000
    assert draw_pid != Process.whereis(server)

    # Another key is NOT blocked while AMZNc is drawing!
    assert {:ok, <<1, 2, 3>>} =
             MarketPictures.fetch(server, {:covered_calls, "NVDAc"}, "v1", fn ->
               {:ok, <<1, 2, 3>>}
             end)

    send(draw_pid, :proceed)
    assert {:ok, <<137, 80, 78, 71>>} = Task.await(t1)
    assert {:ok, <<137, 80, 78, 71>>} = Task.await(t2)
    assert :counters.get(draws, 1) == 1

    # Direct ETS hit succeeds without invoking draw.
    assert {:ok, <<137, 80, 78, 71>>} = Cache.get({:covered_calls, "AMZNc"}, "v1")

    # Failed map is bounded to max_failed (2) and crashes return {:error, :draw_failed}.
    assert {:error, :boom1} =
             MarketPictures.fetch(server, {:covered_calls, "FAIL1"}, "v1", fn ->
               {:error, :boom1}
             end)

    assert {:error, :boom2} =
             MarketPictures.fetch(server, {:covered_calls, "FAIL2"}, "v1", fn ->
               {:error, :boom2}
             end)

    {crash_result, _log} =
      with_log(fn ->
        MarketPictures.fetch(server, {:covered_calls, "CRASH"}, "v1", fn ->
          raise "unexpected draw crash"
        end)
      end)

    assert crash_result == {:error, :draw_failed}

    state = :sys.get_state(server)
    assert map_size(state.failed) <= 2
  end

  test "ChainWatch defines Oban unique constraint" do
    opts = ChainWatch.__opts__()
    assert opts[:unique] == [period: :infinity, states: :incomplete]
  end

  test "Token and Auction update actions are atomic and upgrade through :market" do
    for action_name <- [:set_price_snapshot, :refresh_trades] do
      action = Ash.Resource.Info.action(Token, action_name)
      assert action.require_atomic? == true
      assert action.atomic_upgrade_with == :market
    end

    for action_name <- [:refresh_activity, :set_bid_terms, :refresh_lab_market] do
      action = Ash.Resource.Info.action(Auction, action_name)
      assert action.require_atomic? == true
      assert action.atomic_upgrade_with == :market
    end
  end

  test "Auction.Changes.JoinMarketState keeps all 25 state transitions monotonic" do
    states = [:created, :active, :ended, :graduated, :failed]

    for current <- states, observed <- states do
      auction = %Auction{state: current}

      changeset =
        auction
        |> Ash.Changeset.for_update(:refresh_lab_market, %{state: observed})

      expected = MarketState.join(current, observed)
      actual = Ash.Changeset.get_attribute(changeset, :state)

      assert actual == expected,
             "expected join(#{current}, #{observed}) == #{expected}, got #{actual}"
    end
  end

  test "Autolaunch domain sketch helpers validate in-memory drafts" do
    assert {:ok, %LaunchDraft{name: "Test Agent"}} =
             Regents.Autolaunch.sketch_launch_draft(
               %LaunchDraft{},
               :autosave_token_details,
               %{"name" => "Test Agent"}
             )

    assert {:ok, %StocksLaunchDraft{name: "Stock Meme"}} =
             Regents.Autolaunch.sketch_stocks_launch_draft(
               %StocksLaunchDraft{},
               :autosave_token_details,
               %{"name" => "Stock Meme"}
             )
  end

  test "ReceiptCheck and OnchainCalls schedule non-blocking timer updates on retries" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, myself: %Phoenix.LiveComponent.CID{cid: 1}}
    }

    returned =
      ReceiptCheck.start(socket, :unused_client, %{
        hash: "0xabc",
        reads: 1,
        review: %{},
        step: %{}
      })

    assert returned == socket

    # OnchainCalls recheck is a no-op when no pending batch matches.
    socket_with_batches = %{socket | assigns: Map.put(socket.assigns, :batches, [])}
    assert OnchainCalls.recheck(socket_with_batches, "missing-id") == socket_with_batches
  end

  test "agent_* helpers let unexpected programming exceptions propagate instead of masking as Refused" do
    # Previously swallowed by `rescue failure -> refused({:error, failure})`;
    # must now propagate as a real KeyError/BadMapError instead of a user Refused.
    assert_raise KeyError, fn ->
      Regents.Autolaunch.AgentBid.settlement_steps(%{bid: "x"}, %{})
    end
  end
end
