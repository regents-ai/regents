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

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, Keyword.put(opts, :name, name), name: name)
  end

  def pool, do: @pool

  def read(server \\ __MODULE__) do
    case lookup_reading(server) do
      {:fresh, r} ->
        {:ok, r}

      {:stale, r} ->
        GenServer.cast(server, :ensure_refresh)
        {:ok, r}

      :miss ->
        GenServer.call(server, :await_read, @reading_timeout)
    end
  end

  @impl Regents.Chain.Refresh
  def refresh(@base_chain_id), do: GenServer.cast(__MODULE__, :refresh)
  def refresh(_), do: :ok

  @impl GenServer
  def init(opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    table = Keyword.get(opts, :table, name)
    :ets.new(table, [:named_table, :set, :protected, read_concurrency: true])

    {:ok,
     %{
       table: table,
       ttl_ms: Keyword.get(opts, :ttl_ms, @ttl_ms),
       reader: Keyword.get(opts, :reader, &read_base/1),
       task_supervisor: Keyword.get(opts, :task_supervisor, @tasks),
       reading: nil,
       read_at: nil,
       expires_at: nil,
       task_ref: nil,
       waiters: []
     }}
  end

  @impl GenServer
  def handle_cast(:refresh, %{reading: r, read_at: at, expires_at: exp} = st) when is_map(r) do
    short = min(exp, at + Regents.Chain.Refresh.gap_s() * 1_000)
    :ets.insert(st.table, {:reading, r, short})
    {:noreply, %{st | expires_at: short}}
  end

  def handle_cast(:refresh, st), do: {:noreply, st}
  def handle_cast(:ensure_refresh, st), do: {:noreply, maybe_start_refresh(st)}

  @impl GenServer
  def handle_call(:await_read, _, %{reading: r} = st) when is_map(r),
    do: {:reply, {:ok, r}, maybe_start_refresh(st)}

  def handle_call(:await_read, from, st) do
    st = start_refresh(st)
    {:noreply, %{st | waiters: [from | st.waiters]}}
  end

  @impl GenServer
  def handle_info({ref, res}, %{task_ref: ref} = st) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish_refresh(st, res)}
  end

  def handle_info({:DOWN, ref, :process, _, r}, %{task_ref: ref} = st) do
    if r != :normal, do: Logger.warning("REGENT facts refresh crashed: #{inspect(r)}")
    {:noreply, finish_refresh(st, {:error, :chain_unavailable})}
  end

  def handle_info(_, st), do: {:noreply, st}

  defp lookup_reading(table) when is_atom(table) do
    case :ets.lookup(table, :reading) do
      [{:reading, r, exp}] -> if exp > now(), do: {:fresh, r}, else: {:stale, r}
      [] -> :miss
    end
  rescue
    ArgumentError -> :miss
  end

  defp maybe_start_refresh(%{task_ref: ref} = st) when not is_nil(ref), do: st

  defp maybe_start_refresh(%{expires_at: exp} = st) when is_integer(exp),
    do: if(exp <= now(), do: start_refresh(st), else: st)

  defp maybe_start_refresh(st), do: start_refresh(st)
  defp start_refresh(%{task_ref: ref} = st) when not is_nil(ref), do: st

  defp start_refresh(st) do
    kept =
      case st.reading,
        do: (
          %{deposits_7d: %{} = d} -> d
          _ -> nil
        )

    reader = st.reader
    %{st | task_ref: run_async(st.task_supervisor, fn -> reader.(kept) end)}
  end

  defp finish_refresh(st, {:ok, r}) do
    {at, exp} = {now(), now() + st.ttl_ms}
    :ets.insert(st.table, {:reading, r, exp})
    Enum.each(st.waiters, &GenServer.reply(&1, {:ok, r}))
    %{st | reading: r, read_at: at, expires_at: exp, task_ref: nil, waiters: []}
  end

  defp finish_refresh(st, {:error, r}) do
    Enum.each(st.waiters, &GenServer.reply(&1, {:error, r}))
    %{st | task_ref: nil, waiters: []}
  end

  defp run_async(sup, fun) do
    if is_atom(sup) and Process.whereis(sup) != nil do
      Task.Supervisor.async_nolink(sup, fun).ref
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
    {tok, st} = {Abi.regent_address(), @staking["address"]}

    with {:ok, blk} <- Rpc.safe_block(),
         {:ok, s} <- read_static_batch(tok, st, blk),
         :ok <-
           if(Address.equal?(s.stake_token, tok), do: :ok, else: {:error, :stake_token_mismatch}),
         {:ok, t_held, d7, price} <- read_followups(tok, st, s.treasury, blk, kept) do
      circ = max(s.total_supply - s.vault_held - t_held - s.redeemer_held - s.inventory, 0)

      {:ok,
       %{
         block_number: blk.number,
         token_address: tok,
         staking_address: st,
         total_supply: regent(s.total_supply),
         total_staked: regent(s.total_staked),
         circulating_supply: regent(circ),
         staked_share_bps:
           if(circ > 0 and s.total_staked <= circ,
             do: div(s.total_staked * 10_000, circ),
             else: :unavailable
           ),
         usdc_received_lifetime: Rpc.format_units(s.usdc_received, @usdc_decimals),
         usdc_credited_lifetime: Rpc.format_units(s.usdc_credited, @usdc_decimals),
         usdc_treasury_lifetime:
           Rpc.format_units(s.usdc_received - s.usdc_credited, @usdc_decimals),
         revenue_share_denominator: regent(s.denominator),
         staked_denominator_share:
           if(s.denominator > 0,
             do: Decimal.div(s.total_staked, s.denominator),
             else: :unavailable
           ),
         deposits_7d: d7,
         emission_apr_percent: Rpc.format_units(s.apr_bps, 2),
         price_usd: price,
         clanker_vault: %{
           address: @clanker_vault,
           amount: regent(s.vault_held),
           locked_until: DateTime.from_unix!(s.locked_until),
           vested_by: DateTime.from_unix!(s.vested_by)
         },
         treasury: %{address: s.treasury, amount: regent(t_held)},
         animata_redeemer: %{address: @animata_redeemer, amount: regent(s.redeemer_held)},
         reward_inventory: %{address: st, amount: regent(s.inventory)}
       }}
    end
  end

  defp read_static_batch(tok, st, blk) do
    "0x" <> hex = tok

    specs = [
      {:stake_token, :addr, {st, staking_selector("stake_token")}},
      {:total_supply, :uint, {tok, "0x18160ddd"}},
      {:total_staked, :uint, {st, staking_selector("total_staked")}},
      {:usdc_received, :uint, {st, "0xcf51bfdd"}},
      {:usdc_credited, :uint, {st, "0x98460766"}},
      {:denominator, :uint, {st, "0xe3961f2a"}},
      {:apr_bps, :uint, {st, "0x8ba7fda0"}},
      {:treasury, :addr, {st, "0xeb4eebc7"}},
      {:inventory, :uint, {st, "0xe2cfe6b9"}},
      {:redeemer_held, :uint, {tok, Abi.encode_erc20("balance_of", [@animata_redeemer])}},
      {:vault_held, :uint, {tok, Abi.encode_erc20("balance_of", [@clanker_vault])}},
      {:vault_words, {:words, 6},
       {@clanker_vault, "0xb81b8630" <> String.pad_leading(String.downcase(hex), 64, "0")}}
    ]

    with {:ok, raw} <- Multicall.read(Enum.map(specs, &elem(&1, 2)), blk, []),
         {:ok, vals} <- LogScanner.map_ok(Enum.zip(specs, raw), &decode_spec/1) do
      m = Map.new(vals)
      [_, _, _, lu, vb, _] = m.vault_words
      {:ok, m |> Map.delete(:vault_words) |> Map.merge(%{locked_until: lu, vested_by: vb})}
    end
  end

  defp decode_spec({{k, t, _}, v}) do
    with {:ok, d} <- decode_mc(t, v), do: {:ok, {k, d}}
  end

  defp read_followups(tok, st, treasury, blk, kept) do
    jobs = [
      fn -> Rpc.call_uint(tok, Abi.encode_erc20("balance_of", [treasury]), blk) end,
      fn -> deposits_7d(st, blk, kept) end,
      fn -> price_usd(tok) end
    ]

    res =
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

    case res do
      [{:ok, {:ok, t_held}}, d_res, p_res] -> {:ok, t_held, unwrap_ok(d_res), unwrap_ok(p_res)}
      [{:ok, {:error, r}}, _, _] -> {:error, r}
      _ -> {:error, :chain_unavailable}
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
  defp regent(a), do: Rpc.format_units(a, @regent_decimals)

  defp staking_selector(id),
    do: @staking["reads"] |> Enum.find(&(&1["id"] == id)) |> Map.fetch!("selector")

  defp deposits_7d(st, blk, kept) do
    since = blk.timestamp - @window_seconds
    low = if kept, do: kept.from_block, else: max(blk.number - @most_blocks + 1, 0)

    with {:ok, first} <- first_after(low, blk.number, since),
         {:ok, new} <- new_deposits(st, if(kept, do: kept.to_block + 1, else: first), blk.number) do
      deps = new ++ if(kept, do: Enum.filter(kept.deposits, &(&1.block >= first)), else: [])
      found = deps |> Enum.map(& &1.source) |> Enum.uniq()
      tags = found |> Enum.filter(&match?({:tag, _}, &1)) |> Enum.sort()

      srcs =
        [:memestock_base, :token_splitters, :robinhood] ++
          tags ++ Enum.filter(found, &(&1 == :unattributed))

      %{
        from_block: first,
        to_block: blk.number,
        deposits: deps,
        count: length(deps),
        total: allocation(deps),
        sources: for(s <- srcs, do: {s, deps |> Enum.filter(&(&1.source == s)) |> allocation()})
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

  defp new_deposits(st, from_blk, to_blk) do
    stretches =
      from_blk |> Stream.iterate(&(&1 + @chunk_blocks)) |> Stream.take_while(&(&1 <= to_blk))

    read = &stretch_deposits(st, &1, min(&1 + @chunk_blocks - 1, to_blk))
    opts = [max_concurrency: @chunk_concurrency, timeout: @read_timeout, on_timeout: :kill_task]

    stream =
      if Process.whereis(@tasks) != nil,
        do: Task.Supervisor.async_stream_nolink(@tasks, stretches, read, opts),
        else: Task.async_stream(stretches, read, opts)

    Enum.reduce_while(stream, {:ok, []}, fn
      {:ok, {:ok, deps}}, {:ok, all} -> {:cont, {:ok, deps ++ all}}
      failed, _ -> {:halt, {:failed, failed}}
    end)
  end

  defp allocation(deps) do
    Map.new([:received, :stakers, :treasury], fn k ->
      {k, deps |> Enum.map(&Map.fetch!(&1, k)) |> Enum.sum() |> Rpc.format_units(@usdc_decimals)}
    end)
  end

  defp stretch_deposits(st, from_blk, to_blk) do
    f = %{
      address: st,
      topics: [@usdc_deposited],
      fromBlock: LogScanner.hex(from_blk),
      toBlock: LogScanner.hex(to_blk)
    }

    case Rpc.request("eth_getLogs", [f]) do
      {:ok, logs} when is_list(logs) -> decode_deposits(logs, st)
      {:ok, _} -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp decode_deposits(logs, st) do
    LogScanner.map_ok(logs, fn log ->
      case Abi.one_event([log], @usdc_deposited, st, 3, 4) do
        {:ok, {_, [r, s, t, tag]}} ->
          "0x" <> num = log["blockNumber"]

          {:ok,
           %{
             block: String.to_integer(num, 16),
             received: r,
             stakers: s,
             treasury: t,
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

  defp price_usd(tok) do
    with {:ok,
          %{
            status: 200,
            body: %{"pairs" => [%{"baseToken" => %{"address" => base}, "priceUsd" => p} | _]}
          }}
         when is_binary(p) <-
           Req.get("https://api.dexscreener.com/latest/dex/pairs/base/#{@pool}",
             connect_options: [timeout: 3_000],
             receive_timeout: 5_000,
             retry: false
           ),
         true <- Address.equal?(base, tok) and byte_size(p) <= 100 and p =~ ~r/^\d+(?:\.\d+)?$/ do
      p
    else
      _ -> :unavailable
    end
  rescue
    _ -> :unavailable
  end

  defp now, do: System.monotonic_time(:millisecond)
end
