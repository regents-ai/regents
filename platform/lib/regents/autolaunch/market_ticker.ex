defmodule Regents.Autolaunch.MarketTicker do
  @moduledoc false
  use GenServer
  alias Regents.Autolaunch
  alias Regents.ProductActivity

  @topic "market_ticker"
  @coalesce_ms 1_000
  @entry_ttl_ms :timer.hours(1)

  def topic, do: @topic
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def subscribe do
    Phoenix.PubSub.subscribe(Regents.PubSub, @topic)

    case :ets.lookup(__MODULE__, :entries) do
      [{:entries, entries, true}] ->
        entries

      _unloaded ->
        ensure_loaded()

        case :ets.lookup(__MODULE__, :entries) do
          [{:entries, entries, _loaded?}] -> entries
          [] -> []
        end
    end
  end

  defp ensure_loaded do
    GenServer.call(__MODULE__, :ensure_loaded, 10_000)
  catch
    :exit, _reason -> :ok
  end

  @impl true
  def init(nil) do
    :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])
    :ets.insert(__MODULE__, {:entries, [], false})
    ProductActivity.subscribe()
    Regents.Autolaunch.Listings.subscribe()
    Regents.Autolaunch.TokenTrades.subscribe()
    {:ok, %{due: false, loaded?: false, expiry_timer: nil}}
  end

  @impl true
  def handle_call(:ensure_loaded, _from, %{loaded?: true} = state), do: {:reply, :ok, state}

  def handle_call(:ensure_loaded, _from, state) do
    ProductActivity.touch(:autolaunch)
    state = load_entries(state)
    {:reply, :ok, %{state | loaded?: true}}
  end

  @impl true
  def handle_info({:product_idle, :autolaunch}, %{loaded?: true} = state) do
    if state.expiry_timer, do: Process.cancel_timer(state.expiry_timer)
    :ets.insert(__MODULE__, {:entries, [], false})
    {:noreply, %{state | due: false, loaded?: false, expiry_timer: nil}}
  end

  def handle_info({:product_idle, _product}, state), do: {:noreply, state}
  def handle_info({:product_active, _product}, state), do: {:noreply, state}

  def handle_info({event, _id}, %{due: false, loaded?: true} = state)
      when event in [:autolaunch_listings_changed, :autolaunch_trade] do
    if ProductActivity.active?(:autolaunch) do
      Process.send_after(self(), :load, @coalesce_ms)
      {:noreply, %{state | due: true}}
    else
      {:noreply, state}
    end
  end

  def handle_info({event, _id}, state)
      when event in [:autolaunch_listings_changed, :autolaunch_trade],
      do: {:noreply, state}

  def handle_info(:load, %{loaded?: true} = state) do
    if ProductActivity.active?(:autolaunch) do
      {:noreply, load_entries(state)}
    else
      if state.expiry_timer, do: Process.cancel_timer(state.expiry_timer)
      :ets.insert(__MODULE__, {:entries, [], false})
      {:noreply, %{state | due: false, loaded?: false, expiry_timer: nil}}
    end
  end

  def handle_info(:load, state), do: {:noreply, %{state | due: false}}

  defp load_entries(state) do
    if state.expiry_timer, do: Process.cancel_timer(state.expiry_timer)

    expiry_timer =
      with {:ok, bids} <- Autolaunch.recent_bid_activity(actor: nil),
           {:ok, trades} <- Autolaunch.recent_token_trades(actor: nil) do
        entries = entries(bids, trades)

        if :ets.lookup(__MODULE__, :entries) != [{:entries, entries, true}] do
          :ets.insert(__MODULE__, {:entries, entries, true})
          Phoenix.PubSub.broadcast(Regents.PubSub, @topic, {:market_ticker, entries})
        end

        schedule_expiry(entries)
      else
        _error -> nil
      end

    %{state | due: false, expiry_timer: expiry_timer}
  end

  defp schedule_expiry([]), do: nil

  defp schedule_expiry(entries) do
    oldest_at =
      entries
      |> Enum.map(fn {_kind, entry} -> entry.occurred_at end)
      |> Enum.min(DateTime)

    age_ms = DateTime.diff(DateTime.utc_now(), oldest_at, :millisecond)
    wait_ms = max(@coalesce_ms, @entry_ttl_ms - age_ms + 500)
    Process.send_after(self(), :load, wait_ms)
  end

  # Bids and trades together, newest first. Base makes several blocks in one
  defp entries(bids, trades) do
    bids = for %{auction: %{}} = bid <- bids, do: {:bid, bid}
    trades = for %{token: %{auction: %{}}} = trade <- trades, do: {:trade, trade}
    Enum.sort_by(bids ++ trades, fn {_, entry} -> position(entry) end, :desc)
  end

  defp position(entry),
    do: {DateTime.to_unix(entry.occurred_at, :microsecond), entry.block_number, entry.log_index}
end
