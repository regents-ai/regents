defmodule Regents.Autolaunch.RegentFacts do
  @moduledoc false

  use GenServer

  @behaviour Regents.Chain.Refresh

  require Logger

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, LogScanner, Multicall, Rpc}

  @manifest_path Application.app_dir(:regents, "priv/autolaunch/contracts/chain-contracts.yaml")
  @external_resource @manifest_path
  @manifest YamlElixir.read_from_file!(@manifest_path)
  @staking Enum.find(
             get_in(@manifest, ["contracts", Access.at(0), "reviewed_action_evidence"]),
             &(&1["contract_id"] == "regent_revenue_staking")
           )

  @clanker_vault "0x8e845ead15737bf71904a30bddd3aee76d6adf6c"
  @animata_redeemer "0x71065b775a590c43933F10c0055dc7d74AfAbb0e"
  @pool "0x4ed3b69ac263ad86482f609b2c2105f64bcfd3a7e02e8e078ec9fec1f0324bed"
  @regent_decimals 18
  @usdc_decimals 6
  @usdc_deposited "0x1a150e3db61cdcdf841d24acf00159c2e184f84c02c7ec5ab3507766dae59e51"
  @window_seconds 604_800
  @most_blocks 5 * @window_seconds
  @chunk_blocks 10_000
  @chunk_concurrency 8
  @base_chain_id 8453
  @ttl_ms 300_000
  @read_timeout 30_000
  @reading_timeout 120_000
  @tasks Regents.Autolaunch.TaskSupervisor
  @memestock_base_tag :binary.decode_unsigned(String.pad_trailing("autolaunch-stocks", 32, <<0>>))
  @robinhood_tag :binary.decode_unsigned(String.pad_trailing("autolaunch-robinhood", 32, <<0>>))

  def start_link(options \\ []) do
    name = Keyword.get(options, :name, __MODULE__)
    GenServer.start_link(__MODULE__, Keyword.put(options, :name, name), name: name)
  end

  def pool, do: @pool

  @spec read() :: {:ok, map()} | {:error, atom()}
  @spec read(atom()) :: {:ok, map()} | {:error, atom()}
  def read(server \\ __MODULE__) do
    case lookup_reading(server) do
      {:fresh, reading} ->
        {:ok, reading}

      {:stale, reading} ->
        GenServer.cast(server, :ensure_refresh)
        {:ok, reading}

      :miss ->
        GenServer.call(server, :await_read, @reading_timeout)
    end
  end

  @impl Regents.Chain.Refresh
  def refresh(@base_chain_id), do: GenServer.cast(__MODULE__, :refresh)
  def refresh(_), do: :ok

  @impl GenServer
  def init(options) do
    name = Keyword.get(options, :name, __MODULE__)
    table = Keyword.get(options, :table, name)
    :ets.new(table, [:named_table, :set, :protected, read_concurrency: true])

    {:ok,
     %{
       table: table,
       ttl_ms: Keyword.get(options, :ttl_ms, @ttl_ms),
       reader: Keyword.get(options, :reader, &read_base/1),
       task_supervisor: Keyword.get(options, :task_supervisor, @tasks),
       reading: nil,
       read_at: nil,
       expires_at: nil,
       task_ref: nil,
       waiters: []
     }}
  end

  @impl GenServer
  def handle_cast(:refresh, %{reading: reading, read_at: read_at, expires_at: expires_at} = state)
      when is_map(reading) do
    shortened = min(expires_at, read_at + Regents.Chain.Refresh.gap_s() * 1_000)
    :ets.insert(state.table, {:reading, reading, shortened})
    {:noreply, %{state | expires_at: shortened}}
  end

  def handle_cast(:refresh, state), do: {:noreply, state}
  def handle_cast(:ensure_refresh, state), do: {:noreply, maybe_start_refresh(state)}

  @impl GenServer
  def handle_call(:await_read, _from, %{reading: reading} = state) when is_map(reading),
    do: {:reply, {:ok, reading}, maybe_start_refresh(state)}

  def handle_call(:await_read, from, state) do
    state = start_refresh(state)
    {:noreply, %{state | waiters: [from | state.waiters]}}
  end

  @impl GenServer
  def handle_info({ref, result}, %{task_ref: ref} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish_refresh(state, result)}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task_ref: ref} = state) do
    if reason != :normal, do: Logger.warning("REGENT facts refresh crashed: #{inspect(reason)}")
    {:noreply, finish_refresh(state, {:error, :chain_unavailable})}
  end

  def handle_info(_, state), do: {:noreply, state}

  defp lookup_reading(table) when is_atom(table) do
    case :ets.lookup(table, :reading) do
      [{:reading, reading, expires_at}] ->
        if expires_at > now(), do: {:fresh, reading}, else: {:stale, reading}

      [] ->
        :miss
    end
  rescue
    ArgumentError -> :miss
  end

  defp maybe_start_refresh(%{task_ref: ref} = state) when not is_nil(ref), do: state

  defp maybe_start_refresh(%{expires_at: expires_at} = state) when is_integer(expires_at),
    do: if(expires_at <= now(), do: start_refresh(state), else: state)

  defp maybe_start_refresh(state), do: start_refresh(state)

  defp start_refresh(%{task_ref: ref} = state) when not is_nil(ref), do: state

  defp start_refresh(state) do
    kept =
      case state.reading,
        do: (
          %{deposits_7d: %{} = d} -> d
          _ -> nil
        )

    reader = state.reader
    %{state | task_ref: run_async(state.task_supervisor, fn -> reader.(kept) end)}
  end

  defp finish_refresh(state, {:ok, reading}) do
    read_at = now()
    expires_at = read_at + state.ttl_ms
    :ets.insert(state.table, {:reading, reading, expires_at})
    Enum.each(state.waiters, &GenServer.reply(&1, {:ok, reading}))

    %{
      state
      | reading: reading,
        read_at: read_at,
        expires_at: expires_at,
        task_ref: nil,
        waiters: []
    }
  end

  defp finish_refresh(state, {:error, reason}) do
    Enum.each(state.waiters, &GenServer.reply(&1, {:error, reason}))
    %{state | task_ref: nil, waiters: []}
  end

  defp run_async(supervisor, fun) do
    if is_atom(supervisor) and Process.whereis(supervisor) != nil do
      Task.Supervisor.async_nolink(supervisor, fun).ref
    else
      parent = self()

      {pid, ref} =
        spawn_monitor(fn ->
          receive do
            {:go, r} -> send(parent, {r, fun.()})
          end
        end)

      send(pid, {:go, ref})
      ref
    end
  end

  defp read_base(kept) do
    token = Abi.regent_address()
    staking = @staking["address"]

    with {:ok, block} <- Rpc.safe_block(),
         {:ok, static} <- read_static_batch(token, staking, block),
         :ok <-
           if(Address.equal?(static.stake_token, token),
             do: :ok,
             else: {:error, :stake_token_mismatch}
           ),
         {:ok, treasury_held, deposits_7d, price_usd} <-
           read_followups(token, staking, static.treasury, block, kept) do
      circulating =
        max(
          static.total_supply - static.vault_held - treasury_held - static.redeemer_held -
            static.inventory,
          0
        )

      {:ok,
       %{
         block_number: block.number,
         token_address: token,
         staking_address: staking,
         total_supply: regent(static.total_supply),
         total_staked: regent(static.total_staked),
         circulating_supply: regent(circulating),
         staked_share_bps:
           if(circulating > 0 and static.total_staked <= circulating,
             do: div(static.total_staked * 10_000, circulating),
             else: :unavailable
           ),
         usdc_received_lifetime: Rpc.format_units(static.usdc_received, @usdc_decimals),
         usdc_credited_lifetime: Rpc.format_units(static.usdc_credited, @usdc_decimals),
         usdc_treasury_lifetime:
           Rpc.format_units(static.usdc_received - static.usdc_credited, @usdc_decimals),
         revenue_share_denominator: regent(static.denominator),
         staked_denominator_share:
           if(static.denominator > 0,
             do: Decimal.div(static.total_staked, static.denominator),
             else: :unavailable
           ),
         deposits_7d: deposits_7d,
         emission_apr_percent: Rpc.format_units(static.apr_bps, 2),
         price_usd: price_usd,
         clanker_vault: %{
           address: @clanker_vault,
           amount: regent(static.vault_held),
           locked_until: DateTime.from_unix!(static.locked_until),
           vested_by: DateTime.from_unix!(static.vested_by)
         },
         treasury: %{address: static.treasury, amount: regent(treasury_held)},
         animata_redeemer: %{address: @animata_redeemer, amount: regent(static.redeemer_held)},
         reward_inventory: %{address: staking, amount: regent(static.inventory)}
       }}
    end
  end

  defp read_static_batch(token, staking, block) do
    "0x" <> token_hex = token

    reads = [
      {staking, staking_selector("stake_token")},
      {token, "0x18160ddd"},
      {staking, staking_selector("total_staked")},
      {staking, "0xcf51bfdd"},
      {staking, "0x98460766"},
      {staking, "0xe3961f2a"},
      {staking, "0x8ba7fda0"},
      {staking, "0xeb4eebc7"},
      {staking, "0xe2cfe6b9"},
      {token, Abi.encode_erc20("balance_of", [@animata_redeemer])},
      {token, Abi.encode_erc20("balance_of", [@clanker_vault])},
      {@clanker_vault, "0xb81b8630" <> String.pad_leading(String.downcase(token_hex), 64, "0")}
    ]

    decoders = [
      :addr,
      :uint,
      :uint,
      :uint,
      :uint,
      :uint,
      :uint,
      :addr,
      :uint,
      :uint,
      :uint,
      {:words, 6}
    ]

    with {:ok, raw} <- Multicall.read(reads, block, []),
         {:ok,
          [
            stake_token,
            total_supply,
            total_staked,
            usdc_received,
            usdc_credited,
            denominator,
            apr_bps,
            treasury,
            inventory,
            redeemer_held,
            vault_held,
            [_, _, _, locked_until, vested_by, _]
          ]} <- LogScanner.map_ok(Enum.zip(decoders, raw), fn {k, v} -> decode_mc(k, v) end) do
      {:ok,
       %{
         stake_token: stake_token,
         total_supply: total_supply,
         total_staked: total_staked,
         usdc_received: usdc_received,
         usdc_credited: usdc_credited,
         denominator: denominator,
         apr_bps: apr_bps,
         treasury: treasury,
         inventory: inventory,
         redeemer_held: redeemer_held,
         vault_held: vault_held,
         locked_until: locked_until,
         vested_by: vested_by
       }}
    end
  end

  defp read_followups(token, staking, treasury, block, kept) do
    jobs = [
      fn -> Rpc.call_uint(token, Abi.encode_erc20("balance_of", [treasury]), block) end,
      fn -> deposits_7d(staking, block, kept) end,
      fn -> price_usd(token) end
    ]

    results =
      if Process.whereis(@tasks) != nil do
        @tasks
        |> Task.Supervisor.async_stream_nolink(jobs, & &1.(),
          max_concurrency: 3,
          timeout: @reading_timeout,
          on_timeout: :kill_task
        )
        |> Enum.to_list()
      else
        Enum.map(jobs, &{:ok, &1.()})
      end

    case results do
      [{:ok, {:ok, treasury_held}}, deposits_res, price_res] ->
        {:ok, treasury_held, unwrap_ok(deposits_res), unwrap_ok(price_res)}

      [{:ok, {:error, reason}}, _, _] ->
        {:error, reason}

      _ ->
        {:error, :chain_unavailable}
    end
  end

  defp unwrap_ok({:ok, v}), do: v
  defp unwrap_ok(_), do: :unavailable

  defp decode_mc(_, :reverted), do: {:error, :chain_unavailable}
  defp decode_mc(:uint, <<v::256>>), do: {:ok, v}

  defp decode_mc(:addr, <<0::96, b::binary-size(20)>>),
    do: {:ok, "0x" <> Base.encode16(b, case: :lower)}

  defp decode_mc({:words, n}, b) when is_binary(b) and byte_size(b) == n * 32,
    do: {:ok, for(<<w::256 <- b>>, do: w)}

  defp decode_mc(_, _), do: {:error, :invalid_chain_response}

  defp regent(amount), do: Rpc.format_units(amount, @regent_decimals)

  defp staking_selector(id),
    do: @staking["reads"] |> Enum.find(&(&1["id"] == id)) |> Map.fetch!("selector")

  defp deposits_7d(staking, block, kept) do
    since = block.timestamp - @window_seconds
    low = if kept, do: kept.from_block, else: max(block.number - @most_blocks + 1, 0)

    with {:ok, first} <- first_after(low, block.number, since),
         {:ok, new} <-
           new_deposits(staking, if(kept, do: kept.to_block + 1, else: first), block.number) do
      held = if kept, do: Enum.filter(kept.deposits, &(&1.block >= first)), else: []
      deposits = new ++ held
      found = deposits |> Enum.map(& &1.source) |> Enum.uniq()
      tags = found |> Enum.filter(&match?({:tag, _}, &1)) |> Enum.sort()

      sources =
        [:memestock_base, :token_splitters, :robinhood] ++
          tags ++ Enum.filter(found, &(&1 == :unattributed))

      %{
        from_block: first,
        to_block: block.number,
        deposits: deposits,
        count: length(deposits),
        total: allocation(deposits),
        sources:
          for(s <- sources, do: {s, deposits |> Enum.filter(&(&1.source == s)) |> allocation()})
      }
    else
      failed ->
        Logger.warning("REGENT seven-day USDC unavailable: #{inspect(failed)}")
        :unavailable
    end
  end

  defp first_after(low, high, _) when low >= high, do: {:ok, low}

  defp first_after(low, high, since) do
    mid = div(low + high, 2)

    with {:ok, %{"timestamp" => "0x" <> stamp}} <-
           Rpc.request("eth_getBlockByNumber", [LogScanner.hex(mid), false]) do
      if String.to_integer(stamp, 16) > since,
        do: first_after(low, mid, since),
        else: first_after(mid + 1, high, since)
    end
  end

  defp new_deposits(staking, from_block, to_block) do
    stretches =
      from_block |> Stream.iterate(&(&1 + @chunk_blocks)) |> Stream.take_while(&(&1 <= to_block))

    read = &stretch_deposits(staking, &1, min(&1 + @chunk_blocks - 1, to_block))
    opts = [max_concurrency: @chunk_concurrency, timeout: @read_timeout, on_timeout: :kill_task]

    stream =
      if Process.whereis(@tasks) != nil,
        do: Task.Supervisor.async_stream_nolink(@tasks, stretches, read, opts),
        else: Task.async_stream(stretches, read, opts)

    Enum.reduce_while(stream, {:ok, []}, fn
      {:ok, {:ok, deposits}}, {:ok, all} -> {:cont, {:ok, deposits ++ all}}
      failed, _ -> {:halt, {:failed, failed}}
    end)
  end

  defp allocation(deposits) do
    usdc = fn k ->
      deposits |> Enum.map(&Map.fetch!(&1, k)) |> Enum.sum() |> Rpc.format_units(@usdc_decimals)
    end

    %{received: usdc.(:received), stakers: usdc.(:stakers), treasury: usdc.(:treasury)}
  end

  defp stretch_deposits(staking, from_block, to_block) do
    filter = %{
      address: staking,
      topics: [@usdc_deposited],
      fromBlock: LogScanner.hex(from_block),
      toBlock: LogScanner.hex(to_block)
    }

    case Rpc.request("eth_getLogs", [filter]) do
      {:ok, logs} when is_list(logs) -> decode_deposits(logs, staking)
      {:ok, _} -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode_deposits(logs, staking) do
    LogScanner.map_ok(logs, fn log ->
      case Abi.one_event([log], @usdc_deposited, staking, 3, 4) do
        {:ok, {_, [received, stakers, treasury, tag]}} ->
          "0x" <> number = log["blockNumber"]

          {:ok,
           %{
             block: String.to_integer(number, 16),
             received: received,
             stakers: stakers,
             treasury: treasury,
             source: source(tag)
           }}

        :error ->
          {:error, :invalid_chain_response}
      end
    end)
  end

  defp source(@memestock_base_tag), do: :memestock_base
  defp source(@robinhood_tag), do: :robinhood

  defp source(tag) do
    case Abi.word_address(tag) do
      {:ok, _} ->
        :token_splitters

      :error ->
        text = <<tag::256>> |> String.trim_trailing(<<0>>)

        if text != "" and String.printable?(text) and not String.contains?(text, <<0>>),
          do: {:tag, text},
          else: :unattributed
    end
  end

  defp price_usd(token) do
    with {:ok,
          %{
            status: 200,
            body: %{"pairs" => [%{"baseToken" => %{"address" => base}, "priceUsd" => price} | _]}
          }}
         when is_binary(price) <-
           Req.get("https://api.dexscreener.com/latest/dex/pairs/base/#{@pool}",
             connect_options: [timeout: 3_000],
             receive_timeout: 5_000,
             retry: false
           ),
         true <-
           Address.equal?(base, token) and byte_size(price) <= 100 and
             price =~ ~r/^\d+(?:\.\d+)?$/ do
      price
    else
      _ -> :unavailable
    end
  rescue
    _ -> :unavailable
  end

  defp now, do: System.monotonic_time(:millisecond)
end
