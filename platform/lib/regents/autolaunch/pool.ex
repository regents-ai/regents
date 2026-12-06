defmodule Regents.Autolaunch.Pool do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Lifecycle, Rpc}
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

  def read(auction, read_opts \\ [])
  def read(%{state: state}, _) when state != :graduated, do: {:error, :not_graduated}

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

  def read_at(auction, config, block, opts, read_opts \\ [])
  def read_at(%{state: s}, _, _, _, _) when s != :graduated, do: {:error, :not_graduated}

  def read_at(%{kind: :agent} = a, c, b, o, ro),
    do: read_agent(a, c, b, o, Keyword.get(ro, :history?, true))

  def read_at(%{kind: :stocks} = a, c, b, o, ro),
    do: read_stocks(a, c, b, o, Keyword.get(ro, :history?, true))

  def read_robinhood(auction, read_opts \\ []) do
    with {:ok, config} <- RobinhoodLab.current(),
         opts <- RobinhoodLab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         do: read_robinhood_at(auction, config, block, opts, read_opts)
  end

  def read_robinhood_at(auction, config, block, opts, read_opts \\ []) do
    history? = Keyword.get(read_opts, :history?, true)

    with {:ok, launch} <- robinhood_record(auction, config, block, opts),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), launch.stock),
         {:ok, symbol} <-
           Rpc.call_string(launch.new_token, LabAbi.selector("symbol()"), block, opts),
         {:ok, base} <-
           read_memestock(
             %{
               chain: :robinhood,
               pm: RobinhoodLab.address!(config, :pool_manager),
               pos_mgr: RobinhoodLab.address!(config, :position_manager),
               splitter_abi: RobinhoodLab.abi!(config, :splitter),
               dollar: "USDG",
               symbol: symbol,
               currency_symbol: stock.symbol,
               decimals: stock.decimals,
               from_block: 0
             },
             launch,
             block,
             opts,
             history?
           ) do
      {:ok, Map.update!(base, :fees, &Map.delete(&1, :trades))}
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
    with {:ok, rec} <-
           robinhood_record(
             %{auction_address: launch.auction, contracts_version: launch.contracts_version},
             config,
             block,
             opts
           ),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), rec.stock),
         {:ok, %{regent: regent}} <-
           lanes(rec.contracts, rec.pool_id, stock.decimals, @usdc_decimals, block, opts) do
      {:ok,
       Map.put(regent, :stock, %{
         address: String.downcase(rec.stock),
         symbol: stock.symbol,
         decimals: stock.decimals
       })}
    end
  end

  def agent_price_quote(config, words, block, opts) do
    case agent_distribution(words) do
      {:ok, d} ->
        price_quote(
          Lab.address!(config, :pool_manager),
          d.pool_id,
          currency0?(d.subject, Lab.address!(config, :regent)),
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

  def stocks_price_quote(config, record, currency_decimals, block, opts) do
    case stocks_launch(record) do
      {:ok, l} ->
        pool_price_quote(
          %{
            pool_manager: StocksLab.address!(config, :pool_manager),
            pool_id: l.pool_id,
            token: l.new_token,
            currency: l.stock,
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

  def cut(value) do
    case String.split(String.trim_trailing(value, "…"), ".", parts: 2) do
      [whole] ->
        whole

      [whole, frac] ->
        case frac |> String.slice(0, @quote_fraction_digits) |> String.trim_trailing("0") do
          "" -> whole
          kept -> whole <> "." <> kept
        end
    end
  end

  def uniswap_url(pool_id), do: @uniswap_pool_url <> pool_id

  def token_address(%{kind: :agent} = a, c, b, o) do
    with {:ok, d} <- agent_record(a, c, b, o), do: {:ok, d.subject}
  end

  def token_address(%{kind: :stocks} = a, c, b, o) do
    with {:ok, l} <- stocks_record(a, c, b, o), do: {:ok, l.new_token}
  end

  def payment_addresses(%{kind: :agent} = auction) do
    with {:ok, config} <- Lab.current(),
         opts <- LabRpc.opts(config, "autolaunch payment card"),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, d} <- agent_record(auction, config, block, opts) do
      {:ok, %{token: d.subject, splitter: d.splitter, receiver: d.receiver, treasury: d.treasury}}
    end
  end

  def swap_source(%{kind: :agent} = auction, config, block, opts) do
    with {:ok, d} <- agent_record(auction, config, block, opts) do
      regent = Lab.address!(config, :regent)

      {:ok,
       %{
         pool_manager: Lab.address!(config, :pool_manager),
         pool_id: d.pool_id,
         token: d.subject,
         token_is_currency0?: currency0?(d.subject, regent),
         currency_symbol: "REGENT",
         currency_decimals: @regent_decimals,
         from_block: d.migration_block,
         splitter: d.splitter,
         revenue_assets: %{
           String.downcase(Abi.usdc_address()) => {"USDC", 6},
           String.downcase(regent) => {"REGENT", @regent_decimals},
           String.downcase(d.subject) => {auction.token_symbol, 18}
         }
       }}
    end
  end

  def swap_source(%{kind: :stocks} = auction, config, block, opts) do
    with {:ok, l} <- stocks_record(auction, config, block, opts) do
      {:ok,
       %{
         pool_manager: StocksLab.address!(config, :pool_manager),
         pool_id: l.pool_id,
         token: l.new_token,
         token_is_currency0?: currency0?(l.new_token, l.stock),
         currency_symbol: auction.quote_token_symbol,
         currency_decimals: auction.quote_token_decimals,
         from_block: l.migration_block,
         splitter: l.splitter
       }}
    end
  end

  def vesting(record, releasable) do
    with {:ok, creator} <- Abi.word_address(record.launcher) do
      period =
        case record do
          %{vesting_start: s} when s > 0 ->
            %{starts_at: s, ends_at: s + StocksLaunchActions.vesting_seconds(:base, :v3)}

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

  def holdings(_range, nil, _t0, _dec), do: nil

  def holdings(range, current, token0?, decimals) do
    {a0, a1} = PoolRange.amounts(range, current.sqrt_price_x96)
    {token, currency} = if token0?, do: {a0, a1}, else: {a1, a0}

    %{
      token_amount: Rpc.format_units(token, @token_decimals),
      currency_amount: Rpc.format_units(currency, decimals),
      in_range?: PoolRange.in_range?(range, current.tick)
    }
  end

  def new_only_position(id, used),
    do: %{
      key: :new_only,
      label: "One-sided (token only)",
      token_id: id,
      token_amount: Rpc.format_units(used, @token_decimals),
      currency_amount: "0"
    }

  def stock_only_position(id, used, dec),
    do: %{
      key: :stock_only,
      label: "One-sided (currency only)",
      token_id: id,
      token_amount: "0",
      currency_amount: Rpc.format_units(used, dec)
    }

  def lanes(%{hook: hook, abis: %{"hook" => abi}, lanes: ls}, pool_id, dec, d_dec, block, opts) do
    with {:ok, acc} <-
           Rpc.call_words(
             hook,
             LabAbi.encode(abi, "accrued(bytes32)", [pool_id]),
             block,
             length(ls),
             opts
           ),
         {:ok, set} <-
           Rpc.call_words(
             hook,
             LabAbi.encode(abi, "settled(bytes32)", [pool_id]),
             block,
             length(ls) + 1,
             opts
           ),
         do: {:ok, lane_figures(ls, acc, set, dec, d_dec)}
  end

  def regent_lane(auction, config, block, opts) do
    dec = auction.quote_token_decimals

    with {:ok, l} <- stocks_record(auction, config, block, opts),
         {:ok, %{regent: regent}} <-
           lanes(l.contracts, l.pool_id, dec, @usdc_decimals, block, opts) do
      {:ok,
       Map.put(regent, :stock, %{
         address: String.downcase(l.stock),
         symbol: auction.quote_token_symbol,
         decimals: dec
       })}
    end
  end

  def lane_figures(lanes, accrued, settled, dec, d_dec) do
    {figures, []} =
      lanes
      |> Enum.zip(accrued)
      |> Enum.map_reduce(settled, fn
        {:regent, held}, [conv, dep | rest] ->
          {{:regent,
            %{
              accrued: Rpc.format_units(held, dec),
              accrued_atomic: held,
              settled_currency: Rpc.format_units(conv, dec),
              settled_currency_atomic: conv,
              settled_usdc: Rpc.format_units(dep, d_dec),
              settled_usdc_atomic: dep
            }}, rest}

        {lane, held}, [paid | rest] ->
          {{lane,
            %{
              accrued: Rpc.format_units(held, dec),
              accrued_atomic: held,
              settled_currency: Rpc.format_units(paid, dec)
            }}, rest}
      end)

    Map.new(figures)
  end

  def charged(log) do
    [_base | lanes] = data_words(log)
    %{block: quantity(log["blockNumber"]), currency: Enum.sum(lanes), token: 0}
  end

  def settlement(log, :regent, dec) do
    [conv, dep] = data_words(log)

    %{
      lane: :regent,
      currency: Rpc.format_units(conv, dec),
      usdc: Rpc.format_units(dep, @usdc_decimals),
      block: quantity(log["blockNumber"]),
      transaction_hash: log["transactionHash"]
    }
  end

  def settlement(log, lane, dec) do
    [amt] = data_words(log)

    %{
      lane: lane,
      currency: Rpc.format_units(amt, dec),
      usdc: nil,
      block: quantity(log["blockNumber"]),
      transaction_hash: log["transactionHash"]
    }
  end

  def pool_state(pm, pool_id, token0?, token_dec, dec, block, opts) do
    slot = state_slot(pool_id)
    liq_slot = <<:binary.decode_unsigned(slot) + @liquidity_offset::256>>

    with {:ok, [slot0]} <- extsload(pm, slot, block, opts),
         {:ok, [liq]} <- extsload(pm, liq_slot, block, opts) do
      sqrt = rem(slot0, Integer.pow(2, 160))
      tick = slot0 |> div(Integer.pow(2, 160)) |> rem(Integer.pow(2, 24)) |> signed(24)

      case PoolPrice.currency_per_token(sqrt, token0?, token_dec, dec) do
        {:ok, price} -> {:ok, %{sqrt_price_x96: sqrt, price: price, tick: tick, liquidity: liq}}
        {:error, :invalid_sqrt_price} -> {:ok, nil}
      end
    end
  end

  defp read_agent(auction, config, block, opts, history?) do
    with {:ok, config} <- Lab.contracts(config, auction.contracts_version),
         {:ok, d} <- agent_record(auction, config, block, opts),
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
         t0 = currency0?(d.subject, regent),
         pm = Lab.address!(config, :pool_manager),
         {:ok, grad} <-
           PoolPrice.currency_per_token(
             d.final_sqrt_price_x96,
             t0,
             @token_decimals,
             @regent_decimals
           ),
         {:ok, cur} <-
           pool_state(pm, d.pool_id, t0, @token_decimals, @regent_decimals, block, opts),
         locker = Lab.address!(config, :lp_locker),
         pos_mgr = Lab.address!(config, :position_manager),
         {:ok, owner} <- owner_of(pos_mgr, d.lp_token_id, block, opts),
         {:ok, range} <- PoolRange.read(pos_mgr, d.lp_token_id, block, opts),
         {:ok, fees} <- agent_fees(config, d, auction, block, opts, history?),
         {:ok, tv} <- treasury_vesting(config, d, block, opts),
         {:ok, prices} <-
           price_history(
             history?,
             %{
               pool_manager: pm,
               pool_id: d.pool_id,
               token_is_currency0?: t0,
               currency_decimals: @regent_decimals
             },
             d.migration_block,
             block,
             opts
           ) do
      {:ok,
       %{
         kind: :agent,
         chain: :base,
         block: block,
         pool_id: d.pool_id,
         token: %{address: d.subject, symbol: auction.token_symbol, decimals: @token_decimals},
         currency: %{address: regent, symbol: "REGENT", decimals: @regent_decimals},
         token_is_currency0?: t0,
         lp_fee: percent(fee),
         pool_fee: fee,
         tick_spacing: spacing,
         hook: Lab.address!(config, :hook),
         locker: locker,
         pool_manager: pm,
         logs_from: d.migration_block,
         graduation_price: grad,
         current: cur,
         prices: prices,
         positions: [
           %{
             key: :full_range,
             label: "Full range",
             token_id: d.lp_token_id,
             owner: owner,
             locked?: Address.equal?(owner, locker),
             token_amount: Rpc.format_units(d.lp_subject_used, @token_decimals),
             currency_amount: Rpc.format_units(d.lp_regent_used, @regent_decimals),
             range: range,
             holds: holdings(range, cur, t0, @regent_decimals),
             uncollected:
               uncollected(
                 locker,
                 Lab.abi!(config, :lp_locker),
                 d.lp_token_id,
                 t0,
                 @regent_decimals,
                 block,
                 opts
               )
           }
         ],
         unsold: %{
           amount: Rpc.format_units(unsold, @token_decimals),
           disposition: :escrow,
           address: d.escrow
         },
         uniswap_url: uniswap_url(d.pool_id),
         fees: fees,
         treasury_vesting: tv
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp read_stocks(auction, config, block, opts, history?) do
    with {:ok, launch} <- stocks_record(auction, config, block, opts),
         dec = auction.quote_token_decimals,
         t0 = currency0?(launch.new_token, launch.stock),
         {:ok, grad} <-
           PoolPrice.currency_per_token(launch.final_sqrt_price_x96, t0, @token_decimals, dec),
         {:ok, base} <-
           read_memestock(
             %{
               chain: :base,
               pm: StocksLab.address!(config, :pool_manager),
               pos_mgr: StocksLab.address!(config, :position_manager),
               splitter_abi: StocksLab.abi!(config, :splitter),
               dollar: "USDC",
               symbol: auction.token_symbol,
               currency_symbol: auction.quote_token_symbol,
               decimals: dec,
               from_block: launch.migration_block
             },
             launch,
             block,
             opts,
             history?
           ) do
      {:ok,
       Map.merge(base, %{
         lp_fee: FeeSchedule.lane(:base, launch.contracts.version, :pool).rate,
         graduation_price: grad,
         unsold: %{
           amount: Rpc.format_units(launch.retired_new, @token_decimals),
           disposition: :retired,
           address: @dead
         },
         uniswap_url: uniswap_url(launch.pool_id)
       })}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp read_memestock(meta, launch, block, opts, history?) do
    t0 = currency0?(launch.new_token, launch.stock)

    with {:ok, cur} <-
           pool_state(meta.pm, launch.pool_id, t0, @token_decimals, meta.decimals, block, opts),
         {:ok, positions} <-
           memestock_positions(meta.pos_mgr, launch, cur, meta.decimals, block, opts),
         {:ok, fees} <-
           memestock_fees(
             meta.splitter_abi,
             launch,
             meta.decimals,
             meta.dollar,
             meta.from_block,
             block,
             opts,
             history?
           ),
         {:ok, prices} <-
           price_history(
             history?,
             %{
               pool_manager: meta.pm,
               pool_id: launch.pool_id,
               token_is_currency0?: t0,
               currency_decimals: meta.decimals
             },
             meta.from_block,
             block,
             opts
           ) do
      {:ok,
       %{
         kind: :stocks,
         chain: meta.chain,
         block: block,
         launch_id: launch.launch_id,
         pool_id: launch.pool_id,
         token: %{address: launch.new_token, symbol: meta.symbol, decimals: @token_decimals},
         currency: %{address: launch.stock, symbol: meta.currency_symbol, decimals: meta.decimals},
         token_is_currency0?: t0,
         pool_fee: FeeSchedule.pool_fee(meta.chain, launch.contracts.version),
         tick_spacing: 60,
         version: launch.contracts.version,
         launchpad: launch.contracts.launchpad,
         hook: launch.contracts.hook,
         locker: launch.contracts.locker,
         pool_manager: meta.pm,
         logs_from: meta.from_block,
         current: cur,
         positions: positions,
         fees: fees,
         prices: prices,
         vesting: launch.vesting
       }}
    end
  end

  defp robinhood_graduated_on(config, version, block, opts) do
    with {:ok, contracts} <- RobinhoodLab.contracts(config, version),
         {:ok, next_id} <- launchpad_uint(contracts, "nextLaunchId()", [], block, opts),
         do: reduce_graduated(contracts, next_id, block, opts)
  end

  defp reduce_graduated(contracts, next_id, block, opts) do
    Enum.reduce_while(1..(next_id - 1)//1, {:ok, []}, fn id, {:ok, acc} ->
      case robinhood_graduated_launch(contracts, id, block, opts) do
        {:ok, nil} -> {:cont, {:ok, acc}}
        {:ok, l} -> {:cont, {:ok, [l | acc]}}
        err -> {:halt, err}
      end
    end)
  end

  defp robinhood_graduated_launch(contracts, id, block, opts) do
    with {:ok, words} <-
           launchpad_words(
             contracts,
             "launches(uint256)",
             [id],
             contracts.record_words,
             block,
             opts
           ) do
      case robinhood_launch(RobinhoodLabAbi.record(contracts, words)) do
        {:ok, l} ->
          {:ok,
           %{
             launch_id: id,
             token: l.new_token,
             auction: l.auction,
             contracts_version: contracts.version
           }}

        {:error, :not_graduated} ->
          {:ok, nil}

        err ->
          err
      end
    end
  end

  defp price_quote(pm, pool_id, t0, dec, block, opts) do
    with {:ok, [slot0]} <- extsload(pm, state_slot(pool_id), block, opts) do
      case PoolPrice.currency_per_token(rem(slot0, Integer.pow(2, 160)), t0, @token_decimals, dec) do
        {:ok, price} -> {:ok, cut(price.value)}
        {:error, :invalid_sqrt_price} -> {:ok, nil}
      end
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
    with {:ok, c} <- StocksLab.contracts(config, auction.contracts_version),
         {:ok, id} <-
           launchpad_uint(c, "launchIdOfAuction(address)", [auction.auction_address], block, opts),
         {:ok, words} <-
           launchpad_words(c, "launches(uint256)", [id], c.record_words, block, opts),
         rec = StocksLabAbi.record(c, words),
         {:ok, launch} <- stocks_launch(rec),
         {:ok, vest} <- creator_vesting(c, rec, id, block, opts) do
      second =
        if c.version == :v1,
          do: %{key: :stock_only, token_id: rec.stock_only_token_id, used: rec.stock_only_used},
          else: %{key: :new_only, token_id: rec.new_only_token_id, used: rec.new_only_used}

      {:ok, Map.merge(launch, %{launch_id: id, contracts: c, second: second, vesting: vest})}
    end
  end

  defp robinhood_record(auction, config, block, opts) do
    with {:ok, c} <- RobinhoodLab.contracts(config, auction.contracts_version),
         {:ok, addr} <- normalize_auction(auction.auction_address),
         {:ok, id} <- launchpad_uint(c, "launchIdOfAuction(address)", [addr], block, opts),
         true <- id > 0 || {:error, :unknown_auction},
         {:ok, words} <-
           launchpad_words(c, "launches(uint256)", [id], c.record_words, block, opts),
         rec = RobinhoodLabAbi.record(c, words),
         {:ok, launch} <- robinhood_launch(rec),
         {:ok, second} <- robinhood_second(c, rec, id, block, opts),
         {:ok, vest} <- creator_vesting(c, rec, id, block, opts) do
      {:ok, Map.merge(launch, %{launch_id: id, contracts: c, second: second, vesting: vest})}
    end
  end

  defp normalize_auction(v),
    do: with(:error <- Address.normalize(v), do: {:error, :invalid_auction})

  defp creator_vesting(%{version: :v1}, _, _, _, _), do: {:ok, nil}

  defp creator_vesting(c, rec, id, block, opts) do
    with {:ok, rel} <- launchpad_uint(c, "creatorReleasable(uint256)", [id], block, opts),
         do: vesting(rec, rel)
  end

  defp robinhood_second(%{version: :v1} = c, _, id, block, opts) do
    with {:ok, [tid, used]} <- launchpad_words(c, "stockRecords(uint256)", [id], 2, block, opts),
         do: {:ok, %{key: :stock_only, token_id: tid, used: used}}
  end

  defp robinhood_second(%{version: :v2}, rec, _, _, _),
    do: {:ok, %{key: :new_only, token_id: rec.new_only_token_id, used: rec.new_only_used}}

  defp agent_distribution(words) do
    d = LabAbi.distribution(words)

    with pid when pid != 0 <- d.pool_id,
         {:ok, subject} <- Abi.word_address(d.subject),
         {:ok, escrow} <- Abi.word_address(d.escrow),
         {:ok, splitter} <- Abi.word_address(d.splitter),
         {:ok, receiver} <- Abi.word_address(d.receiver) do
      {:ok,
       %{
         migration_block: d.migration_block,
         treasury: optional_address(d.treasury),
         lp_regent_used: d.lp_regent_used,
         lp_subject_used: d.lp_subject_used,
         final_sqrt_price_x96: d.final_sqrt_price_x96,
         subject: subject,
         escrow: escrow,
         splitter: splitter,
         receiver: receiver,
         pool_id: bytes32(pid),
         lp_token_id: d.lp_token_id
       }}
    else
      0 -> {:error, :not_graduated}
      :error -> {:error, :invalid_chain_response}
    end
  end

  defp optional_address(word) do
    case Abi.word_address(word) do
      {:ok, a} -> a
      :error -> nil
    end
  end

  defp agent_fees(config, d, auction, block, opts, history?) do
    with {:ok, logs} <-
           optional_logs(
             history?,
             Lab.address!(config, :hook),
             d.migration_block,
             block,
             [nil, d.pool_id],
             opts
           ),
         {:ok, splitter} <-
           splitter_facts(Lab.abi!(config, :splitter), "usdc()", d.splitter, "USDC", block, opts) do
      topic = LabAbi.topic(LabAbi.swap_fee_settled_signature())

      settled =
        for log <- logs, topic_at(log, 0) == topic do
          {:ok, fee_token} = log |> topic_at(3) |> word() |> Abi.word_address()
          [_, r_lane, lane, _] = data_words(log)
          {String.downcase(fee_token), lane, r_lane + lane, quantity(log["blockNumber"])}
        end

      per =
        Enum.reduce(settled, %{}, fn {t, lane, _, _}, acc ->
          Map.update(acc, t, lane, &(&1 + lane))
        end)

      regent = String.downcase(Lab.address!(config, :regent))

      {:ok,
       %{
         lane_bps: @staker_lane_bps,
         splitter: splitter,
         receiver: d.receiver,
         swaps: length(settled),
         per_lane: %{
           currency: Rpc.format_units(Map.get(per, regent, 0), @regent_decimals),
           token: Rpc.format_units(Map.get(per, String.downcase(d.subject), 0), @token_decimals)
         },
         token_symbol: auction.token_symbol,
         charged:
           for {t, _, ch, blk} <- settled do
             if t == regent,
               do: %{block: blk, currency: ch, token: 0},
               else: %{block: blk, currency: 0, token: ch}
           end
       }}
    end
  end

  defp treasury_vesting(config, d, block, opts) do
    read = &LabRpc.call_uint(config, d.escrow, "escrow", &1, [], block, opts)

    with {:ok, lc} <- read.("lifecycle()"),
         {:ok, start} <- read.("vestingStart()"),
         {:ok, dur} <- read.("VESTING_DURATION()"),
         {:ok, rel} <- read.("totalReleased()"),
         {:ok, held} <-
           Rpc.call_uint(d.subject, Abi.encode_erc20("balance_of", [d.escrow]), block, opts) do
      {:ok, vesting_schedule(lc, start, dur, rel, held, block.timestamp, d.escrow)}
    end
  end

  defp stocks_launch(r) do
    with true <- Lifecycle.graduated?(r.lifecycle),
         {:ok, new_token} <- Abi.word_address(r.new_token),
         {:ok, stock} <- Abi.word_address(r.stock),
         {:ok, splitter} <- Abi.word_address(r.splitter) do
      {:ok,
       %{
         new_token: new_token,
         stock: stock,
         splitter: splitter,
         migration_block: r.migration_block,
         pool_id: bytes32(r.pool_id),
         final_sqrt_price_x96: r.final_sqrt_price_x96,
         lp_token_id: r.lp_token_id,
         lp_stock_used: r.lp_stock_used,
         lp_new_used: r.lp_new_used,
         retired_new: r.retired_new
       }}
    else
      :error -> {:error, :invalid_chain_response}
      _ -> {:error, :not_graduated}
    end
  end

  defp robinhood_launch(r) do
    with {:ok, new_token} <- Abi.word_address(r.new_token),
         {:ok, stock} <- Abi.word_address(r.currency),
         {:ok, auction} <- Abi.word_address(r.auction),
         true <- Lifecycle.graduated?(r.lifecycle),
         {:ok, splitter} <- Abi.word_address(r.splitter) do
      {:ok,
       %{
         new_token: new_token,
         stock: stock,
         auction: auction,
         migration_block: r.migration_block,
         pool_id: bytes32(r.pool_id),
         splitter: splitter,
         lp_token_id: r.lp_token_id,
         lp_stock_used: r.lp_currency_used,
         lp_new_used: r.lp_new_used
       }}
    else
      :error -> {:error, :invalid_chain_response}
      _ -> {:error, :not_graduated}
    end
  end

  defp memestock_positions(mgr, launch, cur, dec, block, opts) do
    %{locker: locker, abis: %{"locker" => abi}} = launch.contracts
    t0 = currency0?(launch.new_token, launch.stock)

    launch
    |> held_positions(dec)
    |> Enum.reduce_while({:ok, []}, fn pos, {:ok, acc} ->
      with {:ok, owner} <- owner_of(mgr, pos.token_id, block, opts),
           {:ok, range} <- PoolRange.read(mgr, pos.token_id, block, opts) do
        held =
          Map.merge(pos, %{
            owner: owner,
            locked?: Address.equal?(owner, locker),
            range: range,
            holds: holdings(range, cur, t0, dec),
            uncollected: uncollected(locker, abi, pos.token_id, t0, dec, block, opts)
          })

        {:cont, {:ok, acc ++ [held]}}
      else
        err -> {:halt, err}
      end
    end)
  end

  defp held_positions(launch, dec) do
    full = %{
      key: :full_range,
      label: "Full range",
      token_id: launch.lp_token_id,
      token_amount: Rpc.format_units(launch.lp_new_used, @token_decimals),
      currency_amount: Rpc.format_units(launch.lp_stock_used, dec)
    }

    case launch.second do
      %{key: :stock_only, token_id: id, used: u} when id != 0 ->
        [full, stock_only_position(id, u, dec)]

      %{key: :new_only, token_id: id, used: u} when id != 0 ->
        [full, new_only_position(id, u)]

      _ ->
        [full]
    end
  end

  defp memestock_fees(s_abi, launch, dec, dollar_sym, from_blk, block, opts, history?) do
    %{hook: hook, abis: %{"hook" => abi}} = c = launch.contracts

    with {:ok, figs} <- lanes(c, launch.pool_id, dec, @usdc_decimals, block, opts),
         {:ok, conv} <- Rpc.call_address(hook, LabAbi.encode(abi, "executor()", []), block, opts),
         {:ok, splitter} <-
           splitter_facts(s_abi, "dollar()", launch.splitter, dollar_sym, block, opts),
         {:ok, logs} <-
           optional_logs(history?, hook, from_blk, block, [nil, launch.pool_id], opts) do
      acc_t = LabAbi.topic(c.fee_accrued)
      set_t = Map.new(c.lane_settled, &{LabAbi.topic(elem(&1, 1)), elem(&1, 0)})
      acc_logs = Enum.filter(logs, &(topic_at(&1, 0) == acc_t))

      {:ok,
       figs
       |> put_in([:regent, :converter], conv)
       |> Map.merge(%{
         trades: length(acc_logs),
         charged: Enum.map(acc_logs, &charged/1),
         splitter: splitter,
         settlements:
           for(
             log <- logs,
             {:ok, lane} <- [Map.fetch(set_t, topic_at(log, 0))],
             do: settlement(log, lane, dec)
           )
       })}
    end
  end

  defp splitter_facts(abi, dollar_sig, splitter, dollar_sym, block, opts) do
    with {:ok, staked} <-
           Rpc.call_uint(splitter, LabAbi.encode(abi, "totalStaked()", []), block, opts),
         {:ok, skim} <- Rpc.call_uint(splitter, LabAbi.encode(abi, "SKIM_BPS()", []), block, opts),
         {:ok, dollar} <-
           Rpc.call_address(splitter, LabAbi.encode(abi, dollar_sig, []), block, opts) do
      {:ok,
       %{
         address: splitter,
         total_staked: Rpc.format_units(staked, @token_decimals),
         total_staked_atomic: staked,
         skim_bps: skim,
         dollar: %{address: dollar, symbol: dollar_sym, decimals: @usdc_decimals}
       }}
    end
  end

  defp uncollected(locker, abi, tid, t0, dec, block, opts) do
    case Rpc.call_words(locker, LabAbi.encode(abi, "collect(uint256)", [tid]), block, 2, opts) do
      {:ok, [a0, a1]} ->
        {t, c} = if t0, do: {a0, a1}, else: {a1, a0}

        %{
          token_amount: Rpc.format_units(t, @token_decimals),
          currency_amount: Rpc.format_units(c, dec)
        }

      {:error, _} ->
        nil
    end
  end

  defp state_slot(pool_id) do
    {:ok, id} = Base.decode16(String.trim_leading(pool_id, "0x"), case: :lower)
    ExKeccak.hash_256(id <> <<@pools_slot::256>>)
  end

  defp extsload(pm, slot, block, opts),
    do:
      Rpc.call_words(pm, @extsload_selector <> Base.encode16(slot, case: :lower), block, 1, opts)

  defp owner_of(pm, tid, block, opts),
    do: Rpc.call_address(pm, @owner_of_selector <> DefiCodec.hex_pad(tid, 64), block, opts)

  defp price_history(false, _, _, _, _), do: {:ok, nil}

  defp price_history(true, pool, from, block, opts),
    do: PriceHistory.pool(pool, from, block, opts)

  defp optional_logs(false, _, _, _, _, _), do: {:ok, []}

  defp optional_logs(true, addr, from, block, topics, opts),
    do: Rpc.logs(addr, topics, from, block.number, opts)

  defp launchpad_uint(c, sig, args, block, opts),
    do: Rpc.call_uint(c.launchpad, LabAbi.encode(c.abis["launchpad"], sig, args), block, opts)

  defp launchpad_words(c, sig, args, n, block, opts),
    do: Rpc.call_words(c.launchpad, LabAbi.encode(c.abis["launchpad"], sig, args), block, n, opts)

  defp currency0?(token, currency) do
    {:ok, t} = Address.decode(token)
    {:ok, c} = Address.decode(currency)
    t < c
  end

  defp percent(fee) when is_integer(fee) do
    "#{div(fee, 10_000)}.#{rem(fee, 10_000) |> Integer.to_string() |> String.pad_leading(4, "0") |> String.slice(0, 2)}%"
  end

  defp bytes32(v) when is_integer(v), do: "0x" <> DefiCodec.hex_pad(v, 64)
  defp quantity("0x" <> hex), do: String.to_integer(hex, 16)

  defp topic_at(%{"topics" => topics}, idx),
    do: with(v when is_binary(v) <- Enum.at(topics, idx), do: String.downcase(v))

  defp word("0x" <> hex), do: String.to_integer(hex, 16)

  defp data_words(%{"data" => "0x" <> hex}),
    do: for(<<w::binary-size(64) <- hex>>, do: String.to_integer(w, 16))

  defp signed(v, bits),
    do: if(v >= Integer.pow(2, bits - 1), do: v - Integer.pow(2, bits), else: v)
end

defmodule Regents.Autolaunch.Robinhood.Pool do
  @moduledoc false
  alias Regents.Autolaunch.Pool

  @type t :: map()

  defdelegate read(auction, read_opts \\ []), to: Pool, as: :read_robinhood

  defdelegate read_at(auction, config, block, opts, read_opts \\ []),
    to: Pool,
    as: :read_robinhood_at

  defdelegate swap_source(auction, config, block, opts), to: Pool, as: :robinhood_swap_source
  defdelegate graduated(config, block, opts), to: Pool, as: :robinhood_graduated
  defdelegate regent_lane(launch, config, block, opts), to: Pool, as: :robinhood_regent_lane
end
