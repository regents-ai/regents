defmodule Regents.Autolaunch.Pool do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, Lifecycle, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi, LabRpc, PoolPrice, PoolRange, PriceHistory}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.{Assets, FeeSchedule}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions

  @dead "0x000000000000000000000000000000000000dead"
  @token_decimals 18
  @regent_decimals 18
  @usdc_decimals 6
  @staker_lane_bps 200
  @pools_slot 6
  @liquidity_offset 3
  @quote_fraction_digits 18
  @uniswap_pool_url "https://app.uniswap.org/explore/pools/base/"
  @extsload_selector "0x1e2eaeaf"
  @owner_of_selector "0x6352211e"

  @type t :: map()

  @spec read(map(), keyword()) :: {:ok, t()} | {:error, atom()}
  def read(auction, read_opts \\ [])
  def read(%{state: state}, _read_opts) when state != :graduated, do: {:error, :not_graduated}

  def read(%{kind: :agent} = auction, read_opts) do
    with {:ok, config} <- Lab.current(),
         opts <- LabRpc.opts(config, "autolaunch pool page"),
         {:ok, block} <- Rpc.latest_block(opts),
         do: read_agent(auction, config, block, opts, Keyword.get(read_opts, :history?, true))
  end

  def read(%{kind: :stocks} = auction, read_opts) do
    with {:ok, config} <- StocksLab.current(),
         opts <- StocksLab.rpc_opts(config, "autolaunch pool page"),
         {:ok, block} <- Rpc.latest_block(opts),
         do: read_stocks(auction, config, block, opts, Keyword.get(read_opts, :history?, true))
  end

  @spec read_at(map(), map(), Rpc.block(), keyword(), keyword()) :: {:ok, t()} | {:error, atom()}
  def read_at(auction, config, block, opts, read_opts \\ [])

  def read_at(%{state: state}, _config, _block, _opts, _read_opts) when state != :graduated,
    do: {:error, :not_graduated}

  def read_at(%{kind: :agent} = auction, config, block, opts, read_opts),
    do: read_agent(auction, config, block, opts, Keyword.get(read_opts, :history?, true))

  def read_at(%{kind: :stocks} = auction, config, block, opts, read_opts),
    do: read_stocks(auction, config, block, opts, Keyword.get(read_opts, :history?, true))

  def read_robinhood(auction, read_opts \\ []) do
    with {:ok, config} <- RobinhoodLab.current(),
         opts <- RobinhoodLab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         do: read_robinhood_at(auction, config, block, opts, read_opts)
  end

  def read_robinhood_at(auction, config, block, opts, read_opts \\ []) do
    history? = Keyword.get(read_opts, :history?, true)
    pm = RobinhoodLab.address!(config, :pool_manager)

    with {:ok, launch} <- robinhood_record(auction, config, block, opts),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), launch.stock),
         {:ok, symbol} <-
           Rpc.call_string(launch.new_token, LabAbi.selector("symbol()"), block, opts),
         token0? = currency0?(launch.new_token, launch.stock),
         {:ok, current} <-
           pool_state(pm, launch.pool_id, token0?, @token_decimals, stock.decimals, block, opts),
         {:ok, positions} <-
           memestock_positions(
             RobinhoodLab.address!(config, :position_manager),
             launch,
             current,
             stock.decimals,
             block,
             opts
           ),
         {:ok, fees} <-
           memestock_fees(
             RobinhoodLab.abi!(config, :splitter),
             launch,
             stock.decimals,
             "USDG",
             0,
             block,
             opts,
             history?
           ),
         {:ok, prices} <-
           price_history(
             history?,
             %{
               pool_manager: pm,
               pool_id: launch.pool_id,
               token_is_currency0?: token0?,
               currency_decimals: stock.decimals
             },
             0,
             block,
             opts
           ) do
      {:ok,
       %{
         kind: :stocks,
         chain: :robinhood,
         block: block,
         launch_id: launch.launch_id,
         pool_id: launch.pool_id,
         token: %{address: launch.new_token, symbol: symbol, decimals: @token_decimals},
         currency: %{address: launch.stock, symbol: stock.symbol, decimals: stock.decimals},
         token_is_currency0?: token0?,
         pool_fee: FeeSchedule.pool_fee(:robinhood, launch.contracts.version),
         tick_spacing: 60,
         version: launch.contracts.version,
         launchpad: launch.contracts.launchpad,
         hook: launch.contracts.hook,
         locker: launch.contracts.locker,
         pool_manager: pm,
         logs_from: 0,
         current: current,
         positions: positions,
         fees: Map.delete(fees, :trades),
         prices: prices,
         vesting: launch.vesting
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  def robinhood_swap_source(auction, config, block, opts) do
    with {:ok, launch} <- robinhood_record(auction, config, block, opts),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), launch.stock) do
      {:ok,
       %{
         pool_manager: RobinhoodLab.address!(config, :pool_manager),
         pool_id: launch.pool_id,
         token: launch.new_token,
         token_is_currency0?: currency0?(launch.new_token, launch.stock),
         currency_symbol: stock.symbol,
         currency_decimals: stock.decimals,
         from_block: nil,
         splitter: launch.splitter
       }}
    end
  end

  def robinhood_graduated(config, block, opts) do
    config
    |> RobinhoodLab.versions()
    |> Enum.reduce_while({:ok, []}, fn version, {:ok, found} ->
      case robinhood_graduated_on(config, version, block, opts) do
        {:ok, launches} -> {:cont, {:ok, found ++ launches}}
        error -> {:halt, error}
      end
    end)
  end

  def robinhood_regent_lane(launch, config, block, opts) do
    with {:ok, record} <-
           robinhood_record(
             %{auction_address: launch.auction, contracts_version: launch.contracts_version},
             config,
             block,
             opts
           ),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), record.stock),
         {:ok, %{regent: regent}} <-
           lanes(record.contracts, record.pool_id, stock.decimals, @usdc_decimals, block, opts) do
      {:ok,
       Map.put(regent, :stock, %{
         address: String.downcase(record.stock),
         symbol: stock.symbol,
         decimals: stock.decimals
       })}
    end
  end

  defp robinhood_graduated_on(config, version, block, opts) do
    with {:ok, contracts} <- RobinhoodLab.contracts(config, version),
         {:ok, next_id} <- launchpad_uint(contracts, "nextLaunchId()", [], block, opts) do
      Enum.reduce_while(
        1..(next_id - 1)//1,
        {:ok, []},
        &collect_robinhood_graduated(&1, &2, contracts, block, opts)
      )
    end
  end

  defp collect_robinhood_graduated(launch_id, {:ok, found}, contracts, block, opts) do
    case robinhood_graduated_launch(contracts, launch_id, block, opts) do
      {:ok, nil} -> {:cont, {:ok, found}}
      {:ok, launch} -> {:cont, {:ok, [launch | found]}}
      error -> {:halt, error}
    end
  end

  defp robinhood_graduated_launch(contracts, launch_id, block, opts) do
    with {:ok, words} <-
           launchpad_words(
             contracts,
             "launches(uint256)",
             [launch_id],
             contracts.record_words,
             block,
             opts
           ) do
      case robinhood_launch(RobinhoodLabAbi.record(contracts, words)) do
        {:ok, launch} ->
          {:ok,
           %{
             launch_id: launch_id,
             token: launch.new_token,
             auction: launch.auction,
             contracts_version: contracts.version
           }}

        {:error, :not_graduated} ->
          {:ok, nil}

        error ->
          error
      end
    end
  end

  @spec agent_price_quote(map(), [non_neg_integer()], Rpc.block(), keyword()) ::
          {:ok, String.t() | nil} | {:error, atom()}
  def agent_price_quote(config, words, block, opts) do
    case agent_distribution(words) do
      {:ok, dist} ->
        price_quote(
          Lab.address!(config, :pool_manager),
          dist.pool_id,
          currency0?(dist.subject, Lab.address!(config, :regent)),
          @regent_decimals,
          block,
          opts
        )

      {:error, :not_graduated} ->
        {:ok, nil}

      error ->
        error
    end
  end

  @spec stocks_price_quote(map(), map(), non_neg_integer(), Rpc.block(), keyword()) ::
          {:ok, String.t() | nil} | {:error, atom()}
  def stocks_price_quote(config, record, currency_decimals, block, opts) do
    case stocks_launch(record) do
      {:ok, launch} ->
        pool_price_quote(
          %{
            pool_manager: StocksLab.address!(config, :pool_manager),
            pool_id: launch.pool_id,
            token: launch.new_token,
            currency: launch.stock,
            currency_decimals: currency_decimals
          },
          block,
          opts
        )

      {:error, :not_graduated} ->
        {:ok, nil}

      error ->
        error
    end
  end

  @spec pool_price_quote(map(), Rpc.block(), keyword()) ::
          {:ok, String.t() | nil} | {:error, atom()}
  def pool_price_quote(pool, block, opts) do
    price_quote(
      pool.pool_manager,
      pool.pool_id,
      currency0?(pool.token, pool.currency),
      pool.currency_decimals,
      block,
      opts
    )
  end

  defp price_quote(pool_manager, pool_id, token_is_currency0?, decimals, block, opts) do
    with {:ok, [slot0]} <- extsload(pool_manager, state_slot(pool_id), block, opts) do
      sqrt_price = rem(slot0, Integer.pow(2, 160))

      case PoolPrice.currency_per_token(
             sqrt_price,
             token_is_currency0?,
             @token_decimals,
             decimals
           ) do
        {:ok, price} -> {:ok, cut(price.value)}
        {:error, :invalid_sqrt_price} -> {:ok, nil}
      end
    end
  end

  @spec cut(String.t()) :: String.t()
  def cut(value) do
    case String.split(String.trim_trailing(value, "…"), ".", parts: 2) do
      [whole] ->
        whole

      [whole, fraction] ->
        case fraction |> String.slice(0, @quote_fraction_digits) |> String.trim_trailing("0") do
          "" -> whole
          kept -> whole <> "." <> kept
        end
    end
  end

  def uniswap_url(pool_id), do: @uniswap_pool_url <> pool_id

  @spec token_address(map(), map(), Rpc.block(), keyword()) ::
          {:ok, String.t()} | {:error, atom()}
  def token_address(%{kind: :agent} = auction, config, block, opts) do
    with {:ok, dist} <- agent_record(auction, config, block, opts), do: {:ok, dist.subject}
  end

  def token_address(%{kind: :stocks} = auction, config, block, opts) do
    with {:ok, launch} <- stocks_record(auction, config, block, opts), do: {:ok, launch.new_token}
  end

  @spec payment_addresses(map()) :: {:ok, map()} | {:error, atom()}
  def payment_addresses(%{kind: :agent} = auction) do
    with {:ok, config} <- Lab.current(),
         opts <- LabRpc.opts(config, "autolaunch payment card"),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, dist} <- agent_record(auction, config, block, opts) do
      {:ok,
       %{
         token: dist.subject,
         splitter: dist.splitter,
         receiver: dist.receiver,
         treasury: dist.treasury
       }}
    end
  end

  @spec swap_source(map(), map(), Rpc.block(), keyword()) :: {:ok, map()} | {:error, atom()}
  def swap_source(%{kind: :agent} = auction, config, block, opts) do
    with {:ok, dist} <- agent_record(auction, config, block, opts) do
      regent = Lab.address!(config, :regent)

      {:ok,
       %{
         pool_manager: Lab.address!(config, :pool_manager),
         pool_id: dist.pool_id,
         token: dist.subject,
         token_is_currency0?: currency0?(dist.subject, regent),
         currency_symbol: "REGENT",
         currency_decimals: @regent_decimals,
         from_block: dist.migration_block,
         splitter: dist.splitter,
         revenue_assets: %{
           String.downcase(Abi.usdc_address()) => {"USDC", 6},
           String.downcase(regent) => {"REGENT", @regent_decimals},
           String.downcase(dist.subject) => {auction.token_symbol, 18}
         }
       }}
    end
  end

  def swap_source(%{kind: :stocks} = auction, config, block, opts) do
    with {:ok, launch} <- stocks_record(auction, config, block, opts) do
      {:ok,
       %{
         pool_manager: StocksLab.address!(config, :pool_manager),
         pool_id: launch.pool_id,
         token: launch.new_token,
         token_is_currency0?: currency0?(launch.new_token, launch.stock),
         currency_symbol: auction.quote_token_symbol,
         currency_decimals: auction.quote_token_decimals,
         from_block: launch.migration_block,
         splitter: launch.splitter
       }}
    end
  end

  defp agent_record(auction, config, block, opts) do
    with {:ok, config} <- Lab.contracts(config, auction.contracts_version),
         {:ok, words} <-
           LabRpc.words(
             config,
             :strategy,
             "distribution(address)",
             [auction.auction_address],
             LabAbi.distribution_words(),
             block,
             opts
           ),
         do: agent_distribution(words)
  end

  defp stocks_record(auction, config, block, opts) do
    with {:ok, contracts} <- StocksLab.contracts(config, auction.contracts_version),
         {:ok, launch_id} <-
           launchpad_uint(
             contracts,
             "launchIdOfAuction(address)",
             [auction.auction_address],
             block,
             opts
           ),
         {:ok, words} <-
           launchpad_words(
             contracts,
             "launches(uint256)",
             [launch_id],
             contracts.record_words,
             block,
             opts
           ),
         record = StocksLabAbi.record(contracts, words),
         {:ok, launch} <- stocks_launch(record),
         {:ok, vesting} <- creator_vesting(contracts, record, launch_id, block, opts) do
      {:ok,
       Map.merge(launch, %{
         launch_id: launch_id,
         contracts: contracts,
         second: stocks_second_position(contracts.version, record),
         vesting: vesting
       })}
    end
  end

  defp robinhood_record(auction, config, block, opts) do
    with {:ok, contracts} <- RobinhoodLab.contracts(config, auction.contracts_version),
         {:ok, addr} <- normalize_auction(auction.auction_address),
         {:ok, launch_id} <-
           launchpad_uint(contracts, "launchIdOfAuction(address)", [addr], block, opts),
         true <- launch_id > 0 || {:error, :unknown_auction},
         {:ok, words} <-
           launchpad_words(
             contracts,
             "launches(uint256)",
             [launch_id],
             contracts.record_words,
             block,
             opts
           ),
         record = RobinhoodLabAbi.record(contracts, words),
         {:ok, launch} <- robinhood_launch(record),
         {:ok, second} <- robinhood_second_position(contracts, record, launch_id, block, opts),
         {:ok, vesting} <- creator_vesting(contracts, record, launch_id, block, opts) do
      {:ok,
       Map.merge(launch, %{
         launch_id: launch_id,
         contracts: contracts,
         second: second,
         vesting: vesting
       })}
    end
  end

  defp normalize_auction(value) do
    case Address.normalize(value) do
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, :invalid_auction}
    end
  end

  defp creator_vesting(%{version: :v1}, _record, _launch_id, _block, _opts), do: {:ok, nil}

  defp creator_vesting(contracts, record, launch_id, block, opts) do
    with {:ok, releasable} <-
           launchpad_uint(contracts, "creatorReleasable(uint256)", [launch_id], block, opts),
         do: vesting(record, releasable)
  end

  def vesting(record, releasable) do
    with {:ok, creator} <- Abi.word_address(record.launcher) do
      period =
        case record do
          %{vesting_start: start} when start > 0 ->
            %{starts_at: start, ends_at: start + StocksLaunchActions.vesting_seconds(:base, :v3)}

          _ ->
            %{}
        end

      {:ok,
       Map.merge(
         %{
           creator: creator,
           released: Rpc.format_units(record.creator_released, @token_decimals),
           releasable: Rpc.format_units(releasable, @token_decimals)
         },
         period
       )}
    end
  end

  defp stocks_second_position(:v1, record),
    do: %{key: :stock_only, token_id: record.stock_only_token_id, used: record.stock_only_used}

  defp stocks_second_position(version, record) when version in [:v2, :v3],
    do: %{key: :new_only, token_id: record.new_only_token_id, used: record.new_only_used}

  defp robinhood_second_position(%{version: :v1} = contracts, _record, launch_id, block, opts) do
    with {:ok, [token_id, used]} <-
           launchpad_words(contracts, "stockRecords(uint256)", [launch_id], 2, block, opts),
         do: {:ok, %{key: :stock_only, token_id: token_id, used: used}}
  end

  defp robinhood_second_position(%{version: :v2}, record, _launch_id, _block, _opts),
    do: {:ok, %{key: :new_only, token_id: record.new_only_token_id, used: record.new_only_used}}

  defp read_agent(auction, config, block, opts, history?) do
    with {:ok, config} <- Lab.contracts(config, auction.contracts_version),
         {:ok, dist} <- agent_record(auction, config, block, opts),
         {:ok, fee} <- LabRpc.uint(config, :strategy, "POOL_FEE()", [], block, opts),
         {:ok, spacing} <- LabRpc.uint(config, :strategy, "POOL_TICK_SPACING()", [], block, opts),
         {:ok, unsold} <-
           LabRpc.call_uint(
             config,
             auction.auction_address,
             "auction",
             "remainingSupply()",
             [],
             block,
             opts
           ),
         regent = Lab.address!(config, :regent),
         token0? = currency0?(dist.subject, regent),
         pm = Lab.address!(config, :pool_manager),
         {:ok, grad_price} <-
           PoolPrice.currency_per_token(
             dist.final_sqrt_price_x96,
             token0?,
             @token_decimals,
             @regent_decimals
           ),
         {:ok, current} <-
           pool_state(pm, dist.pool_id, token0?, @token_decimals, @regent_decimals, block, opts),
         locker = Lab.address!(config, :lp_locker),
         pos_mgr = Lab.address!(config, :position_manager),
         {:ok, owner} <- owner_of(pos_mgr, dist.lp_token_id, block, opts),
         {:ok, range} <- PoolRange.read(pos_mgr, dist.lp_token_id, block, opts),
         {:ok, fees} <- agent_fees(config, dist, auction, block, opts, history?),
         {:ok, treasury_vesting} <- treasury_vesting(config, dist, block, opts),
         {:ok, prices} <-
           price_history(
             history?,
             %{
               pool_manager: pm,
               pool_id: dist.pool_id,
               token_is_currency0?: token0?,
               currency_decimals: @regent_decimals
             },
             dist.migration_block,
             block,
             opts
           ) do
      {:ok,
       %{
         kind: :agent,
         chain: :base,
         block: block,
         pool_id: dist.pool_id,
         token: %{address: dist.subject, symbol: auction.token_symbol, decimals: @token_decimals},
         currency: %{address: regent, symbol: "REGENT", decimals: @regent_decimals},
         token_is_currency0?: token0?,
         lp_fee: percent(fee),
         pool_fee: fee,
         tick_spacing: spacing,
         hook: Lab.address!(config, :hook),
         locker: locker,
         pool_manager: pm,
         logs_from: dist.migration_block,
         graduation_price: grad_price,
         current: current,
         prices: prices,
         positions: [
           %{
             key: :full_range,
             label: "Full range",
             token_id: dist.lp_token_id,
             owner: owner,
             locked?: Address.equal?(owner, locker),
             token_amount: Rpc.format_units(dist.lp_subject_used, @token_decimals),
             currency_amount: Rpc.format_units(dist.lp_regent_used, @regent_decimals),
             range: range,
             holds: holdings(range, current, token0?, @regent_decimals),
             uncollected:
               uncollected(
                 locker,
                 Lab.abi!(config, :lp_locker),
                 dist.lp_token_id,
                 token0?,
                 @regent_decimals,
                 block,
                 opts
               )
           }
         ],
         unsold: %{
           amount: Rpc.format_units(unsold, @token_decimals),
           disposition: :escrow,
           address: dist.escrow
         },
         uniswap_url: uniswap_url(dist.pool_id),
         fees: fees,
         treasury_vesting: treasury_vesting
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp agent_distribution(words) do
    dist = LabAbi.distribution(words)

    with pool_id when pool_id != 0 <- dist.pool_id,
         {:ok, subject} <- Abi.word_address(dist.subject),
         {:ok, escrow} <- Abi.word_address(dist.escrow),
         {:ok, splitter} <- Abi.word_address(dist.splitter),
         {:ok, receiver} <- Abi.word_address(dist.receiver) do
      {:ok,
       %{
         migration_block: dist.migration_block,
         treasury:
           case Abi.word_address(dist.treasury) do
             {:ok, addr} -> addr
             :error -> nil
           end,
         lp_regent_used: dist.lp_regent_used,
         lp_subject_used: dist.lp_subject_used,
         final_sqrt_price_x96: dist.final_sqrt_price_x96,
         subject: subject,
         escrow: escrow,
         splitter: splitter,
         receiver: receiver,
         pool_id: bytes32(pool_id),
         lp_token_id: dist.lp_token_id
       }}
    else
      0 -> {:error, :not_graduated}
      :error -> {:error, :invalid_chain_response}
    end
  end

  defp agent_fees(config, dist, auction, block, opts, history?) do
    hook = Lab.address!(config, :hook)

    with {:ok, logs} <-
           optional_logs(history?, hook, dist.migration_block, block, [nil, dist.pool_id], opts),
         {:ok, splitter} <-
           splitter_facts(
             Lab.abi!(config, :splitter),
             "usdc()",
             dist.splitter,
             "USDC",
             block,
             opts
           ) do
      topic = LabAbi.topic(LabAbi.swap_fee_settled_signature())

      settled =
        logs
        |> Enum.filter(&(topic_at(&1, 0) == topic))
        |> Enum.map(fn log ->
          {:ok, fee_token} = log |> topic_at(3) |> word() |> Abi.word_address()
          [_fee_base, regent_lane, lane, _exact_input] = data_words(log)
          {String.downcase(fee_token), lane, regent_lane + lane, quantity(log["blockNumber"])}
        end)

      per_token =
        Enum.reduce(settled, %{}, fn {token, lane, _, _}, sums ->
          Map.update(sums, token, lane, &(&1 + lane))
        end)

      regent = String.downcase(Lab.address!(config, :regent))

      {:ok,
       %{
         lane_bps: @staker_lane_bps,
         splitter: splitter,
         receiver: dist.receiver,
         swaps: length(settled),
         per_lane: %{
           currency: Rpc.format_units(Map.get(per_token, regent, 0), @regent_decimals),
           token:
             Rpc.format_units(
               Map.get(per_token, String.downcase(dist.subject), 0),
               @token_decimals
             )
         },
         token_symbol: auction.token_symbol,
         charged:
           for {token, _lane, charged, blk} <- settled do
             if token == regent,
               do: %{block: blk, currency: charged, token: 0},
               else: %{block: blk, currency: 0, token: charged}
           end
       }}
    end
  end

  defp treasury_vesting(config, dist, block, opts) do
    escrow = dist.escrow
    read = &LabRpc.call_uint(config, escrow, "escrow", &1, [], block, opts)

    with {:ok, lifecycle} <- read.("lifecycle()"),
         {:ok, start} <- read.("vestingStart()"),
         {:ok, duration} <- read.("VESTING_DURATION()"),
         {:ok, released} <- read.("totalReleased()"),
         {:ok, held} <-
           Rpc.call_uint(dist.subject, Abi.encode_erc20("balance_of", [escrow]), block, opts) do
      {:ok, vesting_schedule(lifecycle, start, duration, released, held, block.timestamp, escrow)}
    end
  end

  def vesting_schedule(lifecycle, start, duration, released, held, now, escrow) do
    total = held + released

    vested =
      if lifecycle == 1,
        do: div(total * min(max(now - start, 0), duration), duration),
        else: released

    %{
      state: Enum.at([:pending, :graduated, :failed], lifecycle),
      address: escrow,
      starts_at: start,
      ends_at: start + duration,
      now: now,
      total: total,
      released: released,
      releasable: vested - released,
      locked: total - vested,
      decimals: @token_decimals
    }
  end

  defp read_stocks(auction, config, block, opts, history?) do
    pm = StocksLab.address!(config, :pool_manager)

    with {:ok, launch} <- stocks_record(auction, config, block, opts),
         decimals = auction.quote_token_decimals,
         token0? = currency0?(launch.new_token, launch.stock),
         {:ok, grad_price} <-
           PoolPrice.currency_per_token(
             launch.final_sqrt_price_x96,
             token0?,
             @token_decimals,
             decimals
           ),
         {:ok, current} <-
           pool_state(pm, launch.pool_id, token0?, @token_decimals, decimals, block, opts),
         {:ok, positions} <-
           memestock_positions(
             StocksLab.address!(config, :position_manager),
             launch,
             current,
             decimals,
             block,
             opts
           ),
         {:ok, fees} <-
           memestock_fees(
             StocksLab.abi!(config, :splitter),
             launch,
             decimals,
             "USDC",
             launch.migration_block,
             block,
             opts,
             history?
           ),
         {:ok, prices} <-
           price_history(
             history?,
             %{
               pool_manager: pm,
               pool_id: launch.pool_id,
               token_is_currency0?: token0?,
               currency_decimals: decimals
             },
             launch.migration_block,
             block,
             opts
           ) do
      {:ok,
       %{
         kind: :stocks,
         chain: :base,
         block: block,
         launch_id: launch.launch_id,
         pool_id: launch.pool_id,
         token: %{
           address: launch.new_token,
           symbol: auction.token_symbol,
           decimals: @token_decimals
         },
         currency: %{
           address: launch.stock,
           symbol: auction.quote_token_symbol,
           decimals: decimals
         },
         token_is_currency0?: token0?,
         lp_fee: FeeSchedule.lane(:base, launch.contracts.version, :pool).rate,
         pool_fee: FeeSchedule.pool_fee(:base, launch.contracts.version),
         tick_spacing: 60,
         version: launch.contracts.version,
         launchpad: launch.contracts.launchpad,
         hook: launch.contracts.hook,
         locker: launch.contracts.locker,
         pool_manager: pm,
         logs_from: launch.migration_block,
         graduation_price: grad_price,
         current: current,
         prices: prices,
         positions: positions,
         unsold: %{
           amount: Rpc.format_units(launch.retired_new, @token_decimals),
           disposition: :retired,
           address: @dead
         },
         uniswap_url: uniswap_url(launch.pool_id),
         fees: fees,
         vesting: launch.vesting
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp stocks_launch(record) do
    with true <- Lifecycle.graduated?(record.lifecycle),
         {:ok, new_token} <- Abi.word_address(record.new_token),
         {:ok, stock} <- Abi.word_address(record.stock),
         {:ok, splitter} <- Abi.word_address(record.splitter) do
      {:ok,
       %{
         new_token: new_token,
         stock: stock,
         splitter: splitter,
         migration_block: record.migration_block,
         pool_id: bytes32(record.pool_id),
         final_sqrt_price_x96: record.final_sqrt_price_x96,
         lp_token_id: record.lp_token_id,
         lp_stock_used: record.lp_stock_used,
         lp_new_used: record.lp_new_used,
         retired_new: record.retired_new
       }}
    else
      :error -> {:error, :invalid_chain_response}
      _ -> {:error, :not_graduated}
    end
  end

  defp robinhood_launch(record) do
    with {:ok, new_token} <- Abi.word_address(record.new_token),
         {:ok, stock} <- Abi.word_address(record.currency),
         {:ok, auction} <- Abi.word_address(record.auction),
         true <- Lifecycle.graduated?(record.lifecycle),
         {:ok, splitter} <- Abi.word_address(record.splitter) do
      {:ok,
       %{
         new_token: new_token,
         stock: stock,
         auction: auction,
         migration_block: record.migration_block,
         pool_id: bytes32(record.pool_id),
         splitter: splitter,
         lp_token_id: record.lp_token_id,
         lp_stock_used: record.lp_currency_used,
         lp_new_used: record.lp_new_used
       }}
    else
      :error -> {:error, :invalid_chain_response}
      _ -> {:error, :not_graduated}
    end
  end

  defp memestock_positions(manager, launch, current, decimals, block, opts) do
    %{locker: locker, abis: %{"locker" => abi}} = launch.contracts
    token0? = currency0?(launch.new_token, launch.stock)

    launch
    |> held_positions(decimals)
    |> Enum.reduce_while({:ok, []}, fn position, {:ok, found} ->
      with {:ok, owner} <- owner_of(manager, position.token_id, block, opts),
           {:ok, range} <- PoolRange.read(manager, position.token_id, block, opts) do
        held =
          Map.merge(position, %{
            owner: owner,
            locked?: Address.equal?(owner, locker),
            range: range,
            holds: holdings(range, current, token0?, decimals),
            uncollected:
              uncollected(locker, abi, position.token_id, token0?, decimals, block, opts)
          })

        {:cont, {:ok, found ++ [held]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp held_positions(launch, decimals) do
    full_range = %{
      key: :full_range,
      label: "Full range",
      token_id: launch.lp_token_id,
      token_amount: Rpc.format_units(launch.lp_new_used, @token_decimals),
      currency_amount: Rpc.format_units(launch.lp_stock_used, decimals)
    }

    case launch.second do
      %{key: :stock_only, token_id: id, used: used} when id != 0 ->
        [full_range, stock_only_position(id, used, decimals)]

      %{key: :new_only, token_id: id, used: used} when id != 0 ->
        [full_range, new_only_position(id, used)]

      _ ->
        [full_range]
    end
  end

  def holdings(_range, nil, _token_is_currency0?, _currency_decimals), do: nil

  def holdings(range, current, token_is_currency0?, currency_decimals) do
    {amount0, amount1} = PoolRange.amounts(range, current.sqrt_price_x96)
    {token, currency} = if token_is_currency0?, do: {amount0, amount1}, else: {amount1, amount0}

    %{
      token_amount: Rpc.format_units(token, @token_decimals),
      currency_amount: Rpc.format_units(currency, currency_decimals),
      in_range?: PoolRange.in_range?(range, current.tick)
    }
  end

  def new_only_position(token_id, used),
    do: %{
      key: :new_only,
      label: "One-sided (token only)",
      token_id: token_id,
      token_amount: Rpc.format_units(used, @token_decimals),
      currency_amount: "0"
    }

  def stock_only_position(token_id, used, decimals),
    do: %{
      key: :stock_only,
      label: "One-sided (currency only)",
      token_id: token_id,
      token_amount: "0",
      currency_amount: Rpc.format_units(used, decimals)
    }

  defp memestock_fees(
         splitter_abi,
         launch,
         decimals,
         dollar_symbol,
         from_block,
         block,
         opts,
         history?
       ) do
    %{hook: hook, abis: %{"hook" => abi}} = contracts = launch.contracts

    with {:ok, figures} <- lanes(contracts, launch.pool_id, decimals, @usdc_decimals, block, opts),
         {:ok, converter} <-
           Rpc.call_address(hook, LabAbi.encode(abi, "executor()", []), block, opts),
         {:ok, splitter} <-
           splitter_facts(splitter_abi, "dollar()", launch.splitter, dollar_symbol, block, opts),
         {:ok, logs} <-
           optional_logs(history?, hook, from_block, block, [nil, launch.pool_id], opts) do
      accrued_topic = LabAbi.topic(contracts.fee_accrued)
      settled_topics = Map.new(contracts.lane_settled, &{LabAbi.topic(elem(&1, 1)), elem(&1, 0)})
      accrued_logs = Enum.filter(logs, &(topic_at(&1, 0) == accrued_topic))

      {:ok,
       figures
       |> put_in([:regent, :converter], converter)
       |> Map.merge(%{
         trades: length(accrued_logs),
         charged: Enum.map(accrued_logs, &charged/1),
         splitter: splitter,
         settlements:
           for(
             log <- logs,
             {:ok, lane} <- [Map.fetch(settled_topics, topic_at(log, 0))],
             do: settlement(log, lane, decimals)
           )
       })}
    end
  end

  @spec lanes(map(), String.t(), non_neg_integer(), non_neg_integer(), Rpc.block(), keyword()) ::
          {:ok, map()} | {:error, atom()}
  def lanes(
        %{hook: hook, abis: %{"hook" => abi}, lanes: lanes},
        pool_id,
        decimals,
        dollar_decimals,
        block,
        opts
      ) do
    with {:ok, accrued} <-
           Rpc.call_words(
             hook,
             LabAbi.encode(abi, "accrued(bytes32)", [pool_id]),
             block,
             length(lanes),
             opts
           ),
         {:ok, settled} <-
           Rpc.call_words(
             hook,
             LabAbi.encode(abi, "settled(bytes32)", [pool_id]),
             block,
             length(lanes) + 1,
             opts
           ),
         do: {:ok, lane_figures(lanes, accrued, settled, decimals, dollar_decimals)}
  end

  @spec regent_lane(map(), map(), Rpc.block(), keyword()) :: {:ok, map()} | {:error, atom()}
  def regent_lane(auction, config, block, opts) do
    decimals = auction.quote_token_decimals

    with {:ok, launch} <- stocks_record(auction, config, block, opts),
         {:ok, %{regent: regent}} <-
           lanes(launch.contracts, launch.pool_id, decimals, @usdc_decimals, block, opts) do
      {:ok,
       Map.put(regent, :stock, %{
         address: String.downcase(launch.stock),
         symbol: auction.quote_token_symbol,
         decimals: decimals
       })}
    end
  end

  def lane_figures(lanes, accrued, settled, decimals, dollar_decimals) do
    {figures, []} =
      lanes
      |> Enum.zip(accrued)
      |> Enum.map_reduce(settled, fn
        {:regent, held}, [converted, deposited | rest] ->
          {{:regent,
            %{
              accrued: Rpc.format_units(held, decimals),
              accrued_atomic: held,
              settled_currency: Rpc.format_units(converted, decimals),
              settled_currency_atomic: converted,
              settled_usdc: Rpc.format_units(deposited, dollar_decimals),
              settled_usdc_atomic: deposited
            }}, rest}

        {lane, held}, [paid | rest] ->
          {{lane,
            %{
              accrued: Rpc.format_units(held, decimals),
              accrued_atomic: held,
              settled_currency: Rpc.format_units(paid, decimals)
            }}, rest}
      end)

    Map.new(figures)
  end

  defp splitter_facts(abi, dollar_sig, splitter, dollar_symbol, block, opts) do
    with {:ok, total_staked} <-
           Rpc.call_uint(splitter, LabAbi.encode(abi, "totalStaked()", []), block, opts),
         {:ok, skim_bps} <-
           Rpc.call_uint(splitter, LabAbi.encode(abi, "SKIM_BPS()", []), block, opts),
         {:ok, dollar} <-
           Rpc.call_address(splitter, LabAbi.encode(abi, dollar_sig, []), block, opts) do
      {:ok,
       %{
         address: splitter,
         total_staked: Rpc.format_units(total_staked, @token_decimals),
         total_staked_atomic: total_staked,
         skim_bps: skim_bps,
         dollar: %{address: dollar, symbol: dollar_symbol, decimals: @usdc_decimals}
       }}
    end
  end

  def charged(log) do
    [_fee_base | lanes] = data_words(log)
    %{block: quantity(log["blockNumber"]), currency: Enum.sum(lanes), token: 0}
  end

  def settlement(log, :regent, decimals) do
    [stock_converted, usdc_deposited] = data_words(log)

    %{
      lane: :regent,
      currency: Rpc.format_units(stock_converted, decimals),
      usdc: Rpc.format_units(usdc_deposited, @usdc_decimals),
      block: quantity(log["blockNumber"]),
      transaction_hash: log["transactionHash"]
    }
  end

  def settlement(log, lane, decimals) do
    [amount] = data_words(log)

    %{
      lane: lane,
      currency: Rpc.format_units(amount, decimals),
      usdc: nil,
      block: quantity(log["blockNumber"]),
      transaction_hash: log["transactionHash"]
    }
  end

  defp uncollected(locker, abi, token_id, token0?, decimals, block, opts) do
    case Rpc.call_words(
           locker,
           LabAbi.encode(abi, "collect(uint256)", [token_id]),
           block,
           2,
           opts
         ) do
      {:ok, [a0, a1]} ->
        {token, currency} = if token0?, do: {a0, a1}, else: {a1, a0}

        %{
          token_amount: Rpc.format_units(token, @token_decimals),
          currency_amount: Rpc.format_units(currency, decimals)
        }

      {:error, _} ->
        nil
    end
  end

  def pool_state(pm, pool_id, token0?, token_decimals, decimals, block, opts) do
    state_slot = state_slot(pool_id)
    liquidity_slot = <<:binary.decode_unsigned(state_slot) + @liquidity_offset::256>>

    with {:ok, [slot0]} <- extsload(pm, state_slot, block, opts),
         {:ok, [liquidity]} <- extsload(pm, liquidity_slot, block, opts) do
      sqrt_price = rem(slot0, Integer.pow(2, 160))
      tick = slot0 |> div(Integer.pow(2, 160)) |> rem(Integer.pow(2, 24)) |> signed(24)

      case PoolPrice.currency_per_token(sqrt_price, token0?, token_decimals, decimals) do
        {:ok, price} ->
          {:ok, %{sqrt_price_x96: sqrt_price, price: price, tick: tick, liquidity: liquidity}}

        {:error, :invalid_sqrt_price} ->
          {:ok, nil}
      end
    end
  end

  defp state_slot(pool_id) do
    {:ok, id} = Base.decode16(String.trim_leading(pool_id, "0x"), case: :lower)
    ExKeccak.hash_256(id <> <<@pools_slot::256>>)
  end

  defp extsload(pm, slot, block, opts),
    do:
      Rpc.call_words(pm, @extsload_selector <> Base.encode16(slot, case: :lower), block, 1, opts)

  defp owner_of(pm, token_id, block, opts),
    do:
      Rpc.call_address(
        pm,
        @owner_of_selector <> (token_id |> Integer.to_string(16) |> String.pad_leading(64, "0")),
        block,
        opts
      )

  defp price_history(false, _pool, _from, _block, _opts), do: {:ok, nil}

  defp price_history(true, pool, from, block, opts),
    do: PriceHistory.pool(pool, from, block, opts)

  defp optional_logs(false, _addr, _from, _block, _topics, _opts), do: {:ok, []}

  defp optional_logs(true, addr, from, block, topics, opts),
    do: Rpc.logs(addr, topics, from, block.number, opts)

  defp launchpad_uint(contracts, sig, args, block, opts),
    do:
      Rpc.call_uint(
        contracts.launchpad,
        LabAbi.encode(contracts.abis["launchpad"], sig, args),
        block,
        opts
      )

  defp launchpad_words(contracts, sig, args, count, block, opts),
    do:
      Rpc.call_words(
        contracts.launchpad,
        LabAbi.encode(contracts.abis["launchpad"], sig, args),
        block,
        count,
        opts
      )

  defp currency0?(token, currency) do
    {:ok, t} = Address.decode(token)
    {:ok, c} = Address.decode(currency)
    t < c
  end

  defp percent(fee) when is_integer(fee) do
    "#{div(fee, 10_000)}.#{rem(fee, 10_000) |> Integer.to_string() |> String.pad_leading(4, "0") |> String.slice(0, 2)}%"
  end

  defp bytes32(v) when is_integer(v),
    do: "0x" <> (v |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0"))

  defp quantity("0x" <> hex), do: String.to_integer(hex, 16)
  defp topic_at(%{"topics" => topics}, idx), do: topics |> Enum.at(idx) |> downcase()
  defp downcase(nil), do: nil
  defp downcase(v), do: String.downcase(v)
  defp word("0x" <> hex), do: String.to_integer(hex, 16)

  defp data_words(%{"data" => "0x" <> hex}),
    do: for(<<w::binary-size(64) <- hex>>, do: String.to_integer(w, 16))

  defp signed(v, bits),
    do: if(v >= Integer.pow(2, bits - 1), do: v - Integer.pow(2, bits), else: v)
end
