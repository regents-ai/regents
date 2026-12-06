defmodule Regents.Autolaunch.RegentFacts do
  @moduledoc """
  What the REGENT page shows: supply, staking and USDC revenue, read from Base
  mainnet at one `safe` block, plus the REGENT price for the circulating market
  cap. It is the same count regents.sh/stake shows.

  Circulating supply is the total less the four holdings nobody can spend
  today: the Clanker vault, the treasury the staking contract names, the Animata
  redeemer and the staking contract's REGENT reward inventory.

  One reading is kept in ETS for five minutes and shared lock-free by every
  visitor; a landed press on Base (`Regents.Autolaunch.ChainRefresh`) shortens
  that to ten seconds from when it was taken, so the next visit after a person
  acts triggers a background refresh while still serving the previous reading
  (stale-while-revalidate). Refreshes run singleflight under
  `Regents.Autolaunch.TaskSupervisor` so the GenServer never blocks on RPC or
  HTTP I/O; cold-start callers share the one in-flight reading via
  `GenServer.reply/2`. The static contract reads are batched in one
  `Regents.Autolaunch.Chain.Multicall` call at a single `safe` block, and the
  seven-day USDC log scan and DexScreener price run concurrently beside the
  treasury balance lookup; either one that does not answer is `:unavailable`
  and the rest of the reading stands. A new reading asks only for the blocks
  after the last one, and drops the deposits now older than seven days.

  The seven days of deposits are also kept as each deposit's own split, as
  the staking contract recorded it (to stakers, to the treasury), grouped by
  the source tag the depositor gave it: the Memestock REGENT lane on Base
  (`autolaunch-stocks`), the Robinhood Chain lane once it reaches Base
  (`autolaunch-robinhood`), a token splitter's 2% (the tag is the token's
  address), another tag written as text (kept as written, such as
  `clanker`), or a tag that is none of these, which stays unattributed.
  """

  use GenServer

  @behaviour Regents.Chain.Refresh

  require Logger

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, Multicall, Rpc}

  @manifest_path Application.app_dir(:regents, "priv/autolaunch/contracts/chain-contracts.yaml")
  @external_resource @manifest_path

  @manifest YamlElixir.read_from_file!(@manifest_path)
  @staking Enum.find(
             get_in(@manifest, ["contracts", Access.at(0), "reviewed_action_evidence"]),
             &(&1["contract_id"] == "regent_revenue_staking")
           )

  @clanker_vault "0x8e845ead15737bf71904a30bddd3aee76d6adf6c"
  @animata_redeemer "0x71065b775a590c43933F10c0055dc7d74AfAbb0e"
  # The Uniswap pool REGENT trades in, as DexScreener names it.
  @pool "0x4ed3b69ac263ad86482f609b2c2105f64bcfd3a7e02e8e078ec9fec1f0324bed"

  @regent_decimals 18
  @usdc_decimals 6

  # totalSupply()
  @total_supply "0x18160ddd"
  # totalUsdcReceived()
  @total_usdc_received "0xcf51bfdd"
  # totalUsdcCreditedToStakers()
  @total_usdc_credited "0x98460766"
  # revenueShareSupplyDenominator()
  @revenue_share_denominator "0xe3961f2a"
  # emissionAprBps()
  @emission_apr_bps "0x8ba7fda0"
  # treasuryRecipient()
  @treasury_recipient "0xeb4eebc7"
  # availableRegentRewardInventory()
  @reward_inventory "0xe2cfe6b9"
  # allocation(address): token, amount, claimed, lockedUntil, vestedBy, admin
  @vault_allocation "0xb81b8630"
  # USDCRevenueDeposited(uint256,uint256,uint256,uint8,address,bytes32,bytes32):
  # three indexed topics, then four data words: amountReceived,
  # stakerRewardsCredited, treasuryResidualIncrease and sourceTag.
  @usdc_deposited "0x1a150e3db61cdcdf841d24acf00159c2e184f84c02c7ec5ab3507766dae59e51"

  # Seven days by each block's own time, counted back from the block the rest of
  # the reading was taken at: Base makes up to five blocks a second, so no count of
  # blocks stands for them, and blocks older than that rate reaches are never asked
  # for. A public Base endpoint answers `eth_getLogs` over at most ten thousand
  # blocks, so the window is asked for in that many at a time, a few at a time.
  @window_seconds 604_800
  @most_blocks 5 * @window_seconds
  @chunk_blocks 10_000
  @chunk_concurrency 8

  @base_chain_id 8453
  @ttl_ms 300_000
  @read_timeout 30_000
  @reading_timeout 120_000
  @tasks Regents.Autolaunch.TaskSupervisor

  def start_link(options \\ []) do
    name = Keyword.get(options, :name, __MODULE__)
    GenServer.start_link(__MODULE__, Keyword.put(options, :name, name), name: name)
  end

  @doc "The Uniswap pool REGENT trades in."
  def pool, do: @pool

  @doc "The shared REGENT reading, served lock-free from ETS (stale-while-revalidate)."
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
  def refresh(_chain_id), do: :ok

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

  def handle_cast(:ensure_refresh, state) do
    {:noreply, maybe_start_refresh(state)}
  end

  @impl GenServer
  def handle_call(:await_read, _from, %{reading: reading} = state) when is_map(reading) do
    {:reply, {:ok, reading}, maybe_start_refresh(state)}
  end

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
    if reason != :normal do
      Logger.warning("REGENT facts refresh crashed: #{inspect(reason)}")
    end

    {:noreply, finish_refresh(state, {:error, :chain_unavailable})}
  end

  def handle_info(_other, state), do: {:noreply, state}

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

  defp maybe_start_refresh(%{expires_at: expires_at} = state)
       when is_integer(expires_at) do
    if expires_at <= now(), do: start_refresh(state), else: state
  end

  defp maybe_start_refresh(state), do: start_refresh(state)

  defp start_refresh(%{task_ref: ref} = state) when not is_nil(ref), do: state

  defp start_refresh(state) do
    kept = kept_deposits(state.reading)
    reader = state.reader
    ref = run_async(state.task_supervisor, fn -> reader.(kept) end)
    %{state | task_ref: ref}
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

      {pid, monitor_ref} =
        spawn_monitor(fn ->
          receive do
            {:go, ref} -> send(parent, {ref, fun.()})
          end
        end)

      send(pid, {:go, monitor_ref})
      monitor_ref
    end
  end

  defp kept_deposits(%{deposits_7d: %{} = deposits}), do: deposits
  defp kept_deposits(_reading), do: nil

  defp read_base(kept) do
    token = Abi.regent_address()
    staking = @staking["address"]

    with {:ok, block} <- Rpc.safe_block(),
         {:ok, static} <- read_static_batch(token, staking, block),
         :ok <- match_stake_token(static.stake_token, token),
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
         staked_share_bps: share_bps(static.total_staked, circulating),
         usdc_received_lifetime: Rpc.format_units(static.usdc_received, @usdc_decimals),
         usdc_credited_lifetime: Rpc.format_units(static.usdc_credited, @usdc_decimals),
         usdc_treasury_lifetime:
           Rpc.format_units(static.usdc_received - static.usdc_credited, @usdc_decimals),
         revenue_share_denominator: regent(static.denominator),
         staked_denominator_share: share(static.total_staked, static.denominator),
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
    reads = [
      {staking, staking_selector("stake_token")},
      {token, @total_supply},
      {staking, staking_selector("total_staked")},
      {staking, @total_usdc_received},
      {staking, @total_usdc_credited},
      {staking, @revenue_share_denominator},
      {staking, @emission_apr_bps},
      {staking, @treasury_recipient},
      {staking, @reward_inventory},
      {token, Abi.encode_erc20("balance_of", [@animata_redeemer])},
      {token, Abi.encode_erc20("balance_of", [@clanker_vault])},
      {@clanker_vault, @vault_allocation <> address_word(token)}
    ]

    with {:ok,
          [
            stake_token_raw,
            total_supply_raw,
            total_staked_raw,
            usdc_received_raw,
            usdc_credited_raw,
            denominator_raw,
            apr_bps_raw,
            treasury_raw,
            inventory_raw,
            redeemer_held_raw,
            vault_held_raw,
            vault_alloc_raw
          ]} <- Multicall.read(reads, block, []),
         {:ok, stake_token} <- decode_mc_address(stake_token_raw),
         {:ok, total_supply} <- decode_mc_uint(total_supply_raw),
         {:ok, total_staked} <- decode_mc_uint(total_staked_raw),
         {:ok, usdc_received} <- decode_mc_uint(usdc_received_raw),
         {:ok, usdc_credited} <- decode_mc_uint(usdc_credited_raw),
         {:ok, denominator} <- decode_mc_uint(denominator_raw),
         {:ok, apr_bps} <- decode_mc_uint(apr_bps_raw),
         {:ok, treasury} <- decode_mc_address(treasury_raw),
         {:ok, inventory} <- decode_mc_uint(inventory_raw),
         {:ok, redeemer_held} <- decode_mc_uint(redeemer_held_raw),
         {:ok, vault_held} <- decode_mc_uint(vault_held_raw),
         {:ok, [_token, _amount, _claimed, locked_until, vested_by, _admin]} <-
           decode_mc_words(vault_alloc_raw, 6) do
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
      fn -> balance_of(token, treasury, block) end,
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
        deposits =
          case deposits_res do
            {:ok, value} -> value
            _exit -> :unavailable
          end

        price =
          case price_res do
            {:ok, value} -> value
            _exit -> :unavailable
          end

        {:ok, treasury_held, deposits, price}

      [{:ok, {:error, reason}}, _, _] ->
        {:error, reason}

      _other ->
        {:error, :chain_unavailable}
    end
  end

  defp decode_mc_uint(<<value::256>>), do: {:ok, value}
  defp decode_mc_uint(:reverted), do: {:error, :chain_unavailable}
  defp decode_mc_uint(_other), do: {:error, :invalid_chain_response}

  defp decode_mc_address(<<0::96, bytes::binary-size(20)>>),
    do: {:ok, "0x" <> Base.encode16(bytes, case: :lower)}

  defp decode_mc_address(:reverted), do: {:error, :chain_unavailable}
  defp decode_mc_address(_other), do: {:error, :invalid_chain_response}

  defp decode_mc_words(:reverted, _count), do: {:error, :chain_unavailable}

  defp decode_mc_words(bin, count) when is_binary(bin) and byte_size(bin) == count * 32 do
    {:ok, for(<<word::256 <- bin>>, do: word)}
  end

  defp decode_mc_words(_other, _count), do: {:error, :invalid_chain_response}

  defp regent(amount), do: Rpc.format_units(amount, @regent_decimals)

  defp share_bps(part, whole) when whole > 0 and part <= whole, do: div(part * 10_000, whole)
  defp share_bps(_part, _whole), do: :unavailable

  defp share(part, whole) when whole > 0, do: Decimal.div(part, whole)
  defp share(_part, _whole), do: :unavailable

  defp balance_of(token, holder, block),
    do: Rpc.call_uint(token, Abi.encode_erc20("balance_of", [holder]), block)

  defp address_word("0x" <> hex), do: hex |> String.downcase() |> String.pad_leading(64, "0")

  defp staking_selector(id) do
    @staking["reads"]
    |> Enum.find(&(&1["id"] == id))
    |> Map.fetch!("selector")
  end

  defp match_stake_token(actual, expected) do
    if Address.equal?(actual, expected), do: :ok, else: {:error, :stake_token_mismatch}
  end

  # Every USDC deposit the staking contract recorded over the seven days ending
  # at `block`, added up from its own logs: what arrived, what was credited
  # to stakers and what went to the treasury, in total and by source. The
  # first stretch that fails ends the sum: a total made from the stretches that
  # happened to answer would understate what the contract received. A `safe`
  # block never changes, so what the last reading saw stands.
  defp deposits_7d(staking, block, kept) do
    since = block.timestamp - @window_seconds

    with {:ok, first} <- first_after(lowest(kept, block), block.number, since),
         {:ok, new} <- new_deposits(staking, next(kept, first), block.number) do
      deposits = new ++ held(kept, first)

      %{
        from_block: first,
        to_block: block.number,
        deposits: deposits,
        count: length(deposits),
        total: allocation(deposits),
        sources:
          for source <- sources(deposits) do
            {source, deposits |> Enum.filter(&(&1.source == source)) |> allocation()}
          end
      }
    else
      failed ->
        Logger.warning("REGENT seven-day USDC unavailable: #{inspect(failed)}")
        :unavailable
    end
  end

  defp lowest(nil, block), do: max(block.number - @most_blocks + 1, 0)
  defp lowest(kept, _block), do: kept.from_block

  defp next(nil, first), do: first
  defp next(kept, _first), do: kept.to_block + 1

  defp held(nil, _first), do: []
  defp held(kept, first), do: Enum.filter(kept.deposits, &(&1.block >= first))

  # The first block stamped after `since`. Block times never go back and several
  # blocks can share a second, so this finds the lowest of them by halving the range.
  defp first_after(low, high, _since) when low >= high, do: {:ok, low}

  defp first_after(low, high, since) do
    middle = div(low + high, 2)

    with {:ok, %{"timestamp" => "0x" <> stamp}} <-
           Rpc.request("eth_getBlockByNumber", [quantity(middle), false]) do
      if String.to_integer(stamp, 16) > since,
        do: first_after(low, middle, since),
        else: first_after(middle + 1, high, since)
    end
  end

  defp new_deposits(staking, from_block, to_block) do
    stretches =
      from_block
      |> Stream.iterate(&(&1 + @chunk_blocks))
      |> Stream.take_while(&(&1 <= to_block))

    read_stretch = &stretch_deposits(staking, &1, min(&1 + @chunk_blocks - 1, to_block))

    opts = [
      max_concurrency: @chunk_concurrency,
      timeout: @read_timeout,
      on_timeout: :kill_task
    ]

    stream =
      if Process.whereis(@tasks) != nil do
        Task.Supervisor.async_stream_nolink(@tasks, stretches, read_stretch, opts)
      else
        Task.async_stream(stretches, read_stretch, opts)
      end

    Enum.reduce_while(stream, {:ok, []}, fn
      {:ok, {:ok, deposits}}, {:ok, all} -> {:cont, {:ok, deposits ++ all}}
      failed, _deposits -> {:halt, {:failed, failed}}
    end)
  end

  # The three Autolaunch sources always, each other tag and the unattributed
  # deposits only when the window has some.
  defp sources(deposits) do
    found = deposits |> Enum.map(& &1.source) |> Enum.uniq()
    tags = found |> Enum.filter(&match?({:tag, _text}, &1)) |> Enum.sort()
    unattributed = Enum.filter(found, &(&1 == :unattributed))

    [:memestock_base, :token_splitters, :robinhood] ++ tags ++ unattributed
  end

  defp allocation(deposits) do
    %{
      received: usdc(deposits, :received),
      stakers: usdc(deposits, :stakers),
      treasury: usdc(deposits, :treasury)
    }
  end

  defp usdc(deposits, key),
    do:
      deposits |> Enum.map(&Map.fetch!(&1, key)) |> Enum.sum() |> Rpc.format_units(@usdc_decimals)

  defp stretch_deposits(staking, from_block, to_block) do
    filter = %{
      address: staking,
      topics: [@usdc_deposited],
      fromBlock: quantity(from_block),
      toBlock: quantity(to_block)
    }

    case Rpc.request("eth_getLogs", [filter]) do
      {:ok, logs} when is_list(logs) -> decode_deposits(logs, staking)
      {:ok, _malformed} -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode_deposits(logs, staking) do
    Enum.reduce_while(logs, {:ok, []}, fn log, {:ok, deposits} ->
      case Abi.one_event([log], @usdc_deposited, staking, 3, 4) do
        {:ok, {_indexed, [received, stakers, treasury, tag]}} ->
          "0x" <> number = log["blockNumber"]

          deposit = %{
            block: String.to_integer(number, 16),
            received: received,
            stakers: stakers,
            treasury: treasury,
            source: source(tag)
          }

          {:cont, {:ok, [deposit | deposits]}}

        :error ->
          {:halt, {:error, :invalid_chain_response}}
      end
    end)
  end

  @memestock_base_tag :binary.decode_unsigned(String.pad_trailing("autolaunch-stocks", 32, <<0>>))
  @robinhood_tag :binary.decode_unsigned(String.pad_trailing("autolaunch-robinhood", 32, <<0>>))

  # The source a deposit's tag records. A token splitter tags its 2% with the
  # token's address. Any other tag written as short plain text is kept as
  # written; a tag that is neither stays unattributed.
  defp source(@memestock_base_tag), do: :memestock_base
  defp source(@robinhood_tag), do: :robinhood

  defp source(tag) do
    case Abi.word_address(tag) do
      {:ok, _token} -> :token_splitters
      :error -> text_tag(tag)
    end
  end

  defp text_tag(tag) do
    text = <<tag::256>> |> String.trim_trailing(<<0>>)

    if text != "" and String.printable?(text) and not String.contains?(text, <<0>>),
      do: {:tag, text},
      else: :unattributed
  end

  defp quantity(value), do: "0x" <> String.downcase(Integer.to_string(value, 16))

  # DexScreener's USD price for the REGENT pool, trusted only when the pool's
  # base token is REGENT and the price is a plain decimal.
  defp price_usd(token) do
    with {:ok, %{status: 200, body: %{"pairs" => [pair | _]}}} <-
           Req.get("https://api.dexscreener.com/latest/dex/pairs/base/#{@pool}",
             connect_options: [timeout: 3_000],
             receive_timeout: 5_000,
             retry: false
           ),
         %{"baseToken" => %{"address" => base}, "priceUsd" => price} when is_binary(price) <-
           pair,
         true <- Address.equal?(base, token),
         true <- byte_size(price) <= 100 and String.match?(price, ~r/^\d+(?:\.\d+)?$/) do
      price
    else
      _unavailable -> :unavailable
    end
  rescue
    # Finch raises, not returns, when no pooled connection frees up in time.
    _error -> :unavailable
  end

  defp now, do: System.monotonic_time(:millisecond)
end
