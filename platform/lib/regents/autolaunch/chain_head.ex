defmodule Regents.Autolaunch.SharedPoller do
  @moduledoc false
  use GenServer
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.{ProductActivity, SharedReading}

  def child_spec(id, cfg), do: Supervisor.child_spec({__MODULE__, cfg}, id: id)
  def start_link(cfg), do: GenServer.start_link(__MODULE__, cfg)

  @impl true
  def init(cfg) do
    SharedReading.register_producer(cfg.key, self(), :async)
    :ok = ProductActivity.subscribe()
    if t = cfg[:topic], do: :ok = Phoenix.PubSub.subscribe(Regents.PubSub, t)
    {:ok, Map.merge(cfg, %{read_at: nil, timer: nil, active?: false})}
  end

  @impl true
  def handle_cast(:wake, %{active?: true} = s), do: {:noreply, s}

  def handle_cast(:wake, %{key: key} = s) do
    ProductActivity.touch(:autolaunch)
    SharedReading.mark_loaded(key, true)
    {:noreply, read(%{s | active?: true})}
  end

  @impl true
  def handle_info({:product_idle, :autolaunch}, %{active?: true} = s), do: {:noreply, sleep(s)}

  def handle_info(:read, %{active?: true} = s),
    do: {:noreply, if(ProductActivity.active?(:autolaunch), do: read(s), else: sleep(s))}

  def handle_info(msg, %{refresh: msg} = s), do: {:noreply, refresh(s)}
  def handle_info(_other, s), do: {:noreply, s}

  defp refresh(%{active?: false, wake_on_refresh?: false} = s), do: s

  defp refresh(%{read_at: nil, key: key} = s) do
    if not s.active?, do: SharedReading.mark_loaded(key, true)
    read(%{s | active?: true})
  end

  defp refresh(s) do
    wait = max(s.read_at + ChainRefresh.gap_s() * 1_000 - now(), 0)
    left = s.timer && Process.read_timer(s.timer)

    if is_integer(left) and left <= wait do
      s
    else
      if is_integer(left), do: Process.cancel_timer(s.timer)
      %{s | active?: true, timer: Process.send_after(self(), :read, wait)}
    end
  end

  defp sleep(%{key: key, timer: timer} = s) do
    if timer, do: Process.cancel_timer(timer)
    SharedReading.mark_loaded(key, false)
    if s[:clear_kind?], do: SharedReading.clear_kind(key), else: SharedReading.delete(key)
    %{s | active?: false, read_at: nil, timer: nil}
  end

  defp read(s) do
    read_at = now()
    %{s | read_at: read_at, timer: Process.send_after(self(), :read, s.read.())}
  end

  defp now, do: System.monotonic_time(:millisecond)
end

defmodule Regents.Autolaunch.ChainHead do
  @moduledoc false
  @behaviour Regents.Chain.Refresh

  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.{Lab, SharedPoller}
  alias Regents.Autolaunch.Robinhood.BlockClock
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.SharedReading

  @lab_every_ms 1_000
  @mainnet_every_ms 300_000

  def children do
    for {feed, every_ms} <- configured() do
      SharedPoller.child_spec({__MODULE__, feed}, %{
        key: key(feed),
        topic: topic(feed),
        refresh: :chain_refresh,
        wake_on_refresh?: true,
        read: fn -> read_feed(feed, every_ms) end
      })
    end
  end

  defp configured do
    for {feed, true, lab?} <- [
          {"base", match?({:ok, _}, Lab.current()), Lab.test_chain?()},
          {"stocks", match?({:ok, _}, StocksLab.current()), Lab.test_chain?()},
          {"robinhood", RobinhoodLab.configured?(), RobinhoodLab.test_chain?()}
        ],
        do: {feed, if(lab?, do: @lab_every_ms, else: @mainnet_every_ms)}
  end

  def key(feed) when feed in ["base", "stocks", "robinhood"], do: {:chain_head, feed}

  def fetch(feed) do
    case SharedReading.fetch(key(feed)) do
      {:ok, %{reading: block, degraded?: degraded?}} -> %{block: block, degraded?: degraded?}
      :error -> nil
    end
  end

  def block(feed), do: fetch(feed)[:block]
  def stale?(feed), do: match?(%{degraded?: true}, fetch(feed))

  @impl Regents.Chain.Refresh
  def refresh(chain_id) do
    for {feed, _} <- configured(),
        chain_id(feed) == chain_id,
        do: Phoenix.PubSub.broadcast(Regents.PubSub, topic(feed), :chain_refresh)

    :ok
  end

  defp chain_id("robinhood"), do: RobinhoodLab.chain_id()
  defp chain_id(_), do: Lab.chain_id()
  defp topic(feed), do: "chain_head:#{feed}"

  defp read_feed(feed, every_ms) do
    case newest(feed) do
      {:ok, block} -> SharedReading.put(key(feed), block)
      {:error, _} -> SharedReading.degraded(key(feed))
    end

    every_ms
  end

  defp newest("robinhood") do
    with {:ok, config} <- RobinhoodLab.current(),
         opts = RobinhoodLab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         do: BlockClock.read(block, opts)
  end

  defp newest(feed) do
    mod = if feed == "base", do: Lab, else: StocksLab

    with {:ok, config} <- mod.current(),
         {:ok, block} <- Rpc.latest_block(mod.rpc_opts(config, "chain head")),
         do: {:ok, block.number}
  end
end
