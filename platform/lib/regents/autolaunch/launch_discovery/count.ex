defmodule Regents.Autolaunch.LaunchDiscovery.Count do
  @moduledoc false
  use GenServer
  alias Regents.Autolaunch.LaunchDiscovery.Discover
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.ProductActivity
  alias Regents.SharedReading

  @every_ms 300_000
  @retry_ms 60_000
  @late_s 420
  @topic "launch_count"

  def keys, do: Enum.map(Discover.launchpads(), &key(&1.launchpad))
  def catching_up?, do: Enum.any?(keys(), &behind?/1)

  defp behind?(key) do
    case SharedReading.fetch(key) do
      {:ok, %{degraded?: true}} -> true
      {:ok, %{reading: %{made: made, recorded: recorded}}} -> made > recorded
      :error -> false
    end
  end

  def children do
    if !Regents.Autolaunch.Prelaunch.read_only?() and Discover.launchpads() != [] and
         Application.get_env(:regents, :autolaunch_serving, false),
       do: [__MODULE__],
       else: []
  end

  def read_again, do: Phoenix.PubSub.broadcast(Regents.PubSub, @topic, :read_again)
  def start_link(_options), do: GenServer.start_link(__MODULE__, nil)

  @impl true
  def init(nil) do
    SharedReading.register_producer(:launch_count, self(), :async)
    :ok = ProductActivity.subscribe()
    :ok = Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    {:ok, %{read_at: nil, timer: nil, active?: false}}
  end

  @impl true
  def handle_cast(:wake, %{active?: true} = count), do: {:noreply, count}

  def handle_cast(:wake, count) do
    ProductActivity.touch(:autolaunch)
    SharedReading.mark_loaded(:launch_count, true)
    {:noreply, read(%{count | active?: true})}
  end

  @impl true
  def handle_info({:product_idle, :autolaunch}, %{active?: true} = count),
    do: {:noreply, sleep(count)}

  def handle_info({:product_idle, _product}, count), do: {:noreply, count}
  def handle_info({:product_active, _product}, count), do: {:noreply, count}

  def handle_info(:read, %{active?: true} = count) do
    if ProductActivity.active?(:autolaunch),
      do: {:noreply, read(count)},
      else: {:noreply, sleep(count)}
  end

  def handle_info(:read, count), do: {:noreply, count}
  def handle_info(:read_again, %{active?: false} = count), do: {:noreply, count}
  def handle_info(:read_again, %{read_at: nil} = count), do: {:noreply, read(count)}

  def handle_info(:read_again, count) do
    wait = max(count.read_at + ChainRefresh.gap_s() * 1_000 - now(), 0)

    case count.timer && Process.read_timer(count.timer) do
      left when is_integer(left) and left > wait ->
        Process.cancel_timer(count.timer)
        {:noreply, %{count | timer: Process.send_after(self(), :read, wait)}}

      left when is_integer(left) ->
        {:noreply, count}

      _none ->
        {:noreply, %{count | timer: Process.send_after(self(), :read, wait)}}
    end
  end

  defp sleep(%{timer: timer} = count) do
    if timer, do: Process.cancel_timer(timer)
    SharedReading.mark_loaded(:launch_count, false)
    SharedReading.clear_kind(:launch_count)
    %{count | active?: false, read_at: nil, timer: nil}
  end

  defp read(count) do
    read_at = now()
    read? = Enum.map(Discover.launchpads(), &read_one/1) |> Enum.all?()
    next = if read?, do: @every_ms, else: @retry_ms
    %{count | read_at: read_at, timer: Process.send_after(self(), :read, next)}
  end

  defp read_one(pad) do
    key = key(pad.launchpad)

    # Without the block, which moves on every read, so pages wake only when a
    with {:ok, standing} <- Discover.standing(pad),
         :ok <- SharedReading.put(key, Map.take(standing, [:made, :recorded])) do
      true
    else
      {:error, _reason} ->
        if late?(key), do: SharedReading.degraded(key)
        false
    end
  end

  defp late?(key) do
    case SharedReading.fetch(key) do
      {:ok, %{at: %DateTime{} = at}} -> DateTime.diff(DateTime.utc_now(), at) > @late_s
      _never_read -> true
    end
  end

  defp key(launchpad), do: {:launch_count, Atom.to_string(launchpad)}
  defp now, do: System.monotonic_time(:millisecond)
end
