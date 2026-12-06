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
  def read(%{state: s}, _) when s != :graduated, do: {:error, :not_graduated}

  def read(%{kind: kind} = auction, ro) when kind in [:agent, :stocks] do
    {mod, opts_fn} =
      if kind == :agent,
        do: {Lab, &LabRpc.opts(&1, "autolaunch pool page")},
        else: {StocksLab, &StocksLab.rpc_opts(&1, "autolaunch pool page")}

    with {:ok, c} <- mod.current(),
         o = opts_fn.(c),
         {:ok, b} <- Rpc.latest_block(o),
         do: read_at(auction, c, b, o, ro)
  end

  def read_at(auction, c, b, o, ro \\ [])
  def read_at(%{state: s}, _, _, _, _) when s != :graduated, do: {:error, :not_graduated}
  def read_at(%{kind: :agent} = a, c, b, o, ro), do: read_agent(a, c, b, o, history?(ro))
  def read_at(%{kind: :stocks} = a, c, b, o, ro), do: read_stocks(a, c, b, o, history?(ro))

  def read_robinhood(auction, ro \\ []) do
    with {:ok, c} <- RobinhoodLab.current(),
         o = RobinhoodLab.rpc_opts(c),
         {:ok, b} <- Rpc.latest_block(o),
         do: read_robinhood_at(auction, c, b, o, ro)
  end

  def read_robinhood_at(auction, c, b, o, ro \\ []) do
    with {:ok, l} <- memestock_record(:robinhood, auction, c, b, o),
         {:ok, stock} <- Assets.fetch(RobinhoodLab.chain_id(), l.stock),
         {:ok, sym} <- Rpc.call_string(l.new_token, LabAbi.selector("symbol()"), b, o),
         {:ok, base} <-
           read_memestock(
             %{
               chain: :robinhood,
               pm: RobinhoodLab.address!(c, :pool_manager),
               pos_mgr: RobinhoodLab.address!(c, :position_manager),
               splitter_abi: RobinhoodLab.abi!(c, :splitter),
               dollar: "USDG",
               symbol: sym,
               currency_symbol: stock.symbol,
               decimals: stock.decimals,
               from_block: 0
             },
             l,
             b,
             o,
             history?(ro)
           ) do
      {:ok, Map.update!(base, :fees, &Map.delete(&1, :trades))}
    else
      :error -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  def robinhood_swap_source(a, c, b, o) do
    with {:ok, l} <- memestock_record(:robinhood, a, c, b, o),
         {:ok, s} <- Assets.fetch(RobinhoodLab.chain_id(), l.stock),
         do: {:ok, memestock_swap_map(RobinhoodLab, c, l, s.symbol, s.decimals, nil)}
  end

  def robinhood_graduated(c, b, o) do
    Enum.reduce_while(RobinhoodLab.versions(c), {:ok, []}, fn v, {:ok, acc} ->
      case robinhood_graduated_on(c, v, b, o) do
        {:ok, ls} -> {:cont, {:ok, acc ++ ls}}
        err -> {:halt, err}
      end
    end)
  end

  def robinhood_regent_lane(launch, c, b, o) do
    a = %{auction_address: launch.auction, contracts_version: launch.contracts_version}

    with {:ok, rec} <- memestock_record(:robinhood, a, c, b, o),
         {:ok, s} <- Assets.fetch(RobinhoodLab.chain_id(), rec.stock),
         do: regent_lane_from(rec, s.symbol, s.decimals, b, o)
  end

  def agent_price_quote(c, words, b, o) do
    case agent_distribution(words) do
      {:ok, d} ->
        pm = Lab.address!(c, :pool_manager)
        t0 = currency0?(d.subject, Lab.address!(c, :regent))
        price_quote(pm, d.pool_id, t0, @regent_decimals, b, o)

      {:error, :not_graduated} ->
        {:ok, nil}

      err ->
        err
    end
  end

  def stocks_price_quote(c, rec, dec, b, o) do
    case memestock_launch(:base, rec) do
      {:ok, l} ->
        pm = StocksLab.address!(c, :pool_manager)
        price_quote(pm, l.pool_id, currency0?(l.new_token, l.stock), dec, b, o)

      {:error, :not_graduated} ->
        {:ok, nil}

      err ->
        err
    end
  end

  def pool_price_quote(p, b, o),
    do:
      price_quote(
        p.pool_manager,
        p.pool_id,
        currency0?(p.token, p.currency),
        p.currency_decimals,
        b,
        o
      )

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
    with {:ok, l} <- memestock_record(:base, a, c, b, o), do: {:ok, l.new_token}
  end

  def payment_addresses(%{kind: :agent} = auction) do
    with {:ok, c} <- Lab.current(),
         o = LabRpc.opts(c, "autolaunch payment card"),
         {:ok, b} <- Rpc.latest_block(o),
         {:ok, d} <- agent_record(auction, c, b, o),
         do: {:ok, Map.take(d, [:splitter, :receiver, :treasury]) |> Map.put(:token, d.subject)}
  end

  def swap_source(%{kind: :agent} = a, c, b, o) do
    with {:ok, d} <- agent_record(a, c, b, o) do
      regent = Lab.address!(c, :regent)

      {:ok,
       %{
         pool_manager: Lab.address!(c, :pool_manager),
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
           String.downcase(d.subject) => {a.token_symbol, 18}
         }
       }}
    end
  end

  def swap_source(%{kind: :stocks} = a, c, b, o) do
    with {:ok, l} <- memestock_record(:base, a, c, b, o),
         do:
           {:ok,
            memestock_swap_map(
              StocksLab,
              c,
              l,
              a.quote_token_symbol,
              a.quote_token_decimals,
              l.migration_block
            )}
  end

  def vesting(rec, releasable) do
    with {:ok, creator} <- Abi.word_address(rec.launcher) do
      period =
        case rec do
          %{vesting_start: s} when s > 0 ->
            %{starts_at: s, ends_at: s + StocksLaunchActions.vesting_seconds(:base, :v3)}

          _ ->
            %{}
        end

      {:ok,
       Map.merge(
         %{
           creator: creator,
           released: fmt(rec.creator_released),
           releasable: fmt(releasable)
         },
         period
       )}
    end
  end

  def vesting_schedule(lc, start, dur, rel, held, now, escrow) do
    total = held + rel
    vested = if lc == 1, do: div(total * min(max(now - start, 0), dur), dur), else: rel

    %{
      state: Enum.at([:pending, :graduated, :failed], lc),
      address: escrow,
      starts_at: start,
      ends_at: start + dur,
      now: now,
      total: total,
      released: rel,
      releasable: vested - rel,
      locked: total - vested,
      decimals: @token_decimals
    }
  end

  def holdings(_range, nil, _t0, _dec), do: nil

  def holdings(range, cur, t0, dec) do
    {a0, a1} = PoolRange.amounts(range, cur.sqrt_price_x96)
    {t, c} = if t0, do: {a0, a1}, else: {a1, a0}

    %{
      token_amount: fmt(t),
      currency_amount: Rpc.format_units(c, dec),
      in_range?: PoolRange.in_range?(range, cur.tick)
    }
  end

  def new_only_position(id, used),
    do: %{
      key: :new_only,
      label: "One-sided (token only)",
      token_id: id,
      token_amount: fmt(used),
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

  def lanes(%{hook: hook, abis: %{"hook" => abi}, lanes: ls}, pid, dec, d_dec, b, o) do
    with {:ok, acc} <- LabRpc.abi_words(hook, abi, "accrued(bytes32)", [pid], length(ls), b, o),
         {:ok, set} <-
           LabRpc.abi_words(hook, abi, "settled(bytes32)", [pid], length(ls) + 1, b, o),
         do: {:ok, lane_figures(ls, acc, set, dec, d_dec)}
  end

  def regent_lane(a, c, b, o) do
    with {:ok, l} <- memestock_record(:base, a, c, b, o),
         do: regent_lane_from(l, a.quote_token_symbol, a.quote_token_decimals, b, o)
  end

  def lane_figures(lanes, accrued, settled, dec, d_dec) do
    {figs, []} =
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

    Map.new(figs)
  end

  def charged(log) do
    [_base | lanes] = data_words(log)
    %{block: quantity(log["blockNumber"]), currency: Enum.sum(lanes), token: 0}
  end

  def settlement(log, lane, dec) do
    {c_amt, u_amt} =
      case {lane, data_words(log)} do
        {:regent, [conv, dep]} -> {conv, Rpc.format_units(dep, @usdc_decimals)}
        {_, [amt]} -> {amt, nil}
      end

    %{
      lane: lane,
      currency: Rpc.format_units(c_amt, dec),
      usdc: u_amt,
      block: quantity(log["blockNumber"]),
      transaction_hash: log["transactionHash"]
    }
  end

  def pool_state(pm, pid, t0, t_dec, dec, b, o) do
    slot = state_slot(pid)
    liq_slot = <<:binary.decode_unsigned(slot) + @liquidity_offset::256>>

    with {:ok, [slot0]} <- extsload(pm, slot, b, o),
         {:ok, [liq]} <- extsload(pm, liq_slot, b, o) do
      sqrt = rem(slot0, Integer.pow(2, 160))
      tick = slot0 |> div(Integer.pow(2, 160)) |> rem(Integer.pow(2, 24)) |> signed(24)

      case PoolPrice.currency_per_token(sqrt, t0, t_dec, dec) do
        {:ok, price} -> {:ok, %{sqrt_price_x96: sqrt, price: price, tick: tick, liquidity: liq}}
        {:error, :invalid_sqrt_price} -> {:ok, nil}
      end
    end
  end

  defp read_agent(a, c, b, o, hist?) do
    with {:ok, c} <- Lab.contracts(c, a.contracts_version),
         {:ok, d} <- agent_record(a, c, b, o),
         {:ok, fee} <- LabRpc.uint(c, :strategy, "POOL_FEE()", [], b, o),
         {:ok, spacing} <- LabRpc.uint(c, :strategy, "POOL_TICK_SPACING()", [], b, o),
         {:ok, unsold} <-
           LabRpc.call_uint(c, a.auction_address, "auction", "remainingSupply()", [], b, o),
         regent = Lab.address!(c, :regent),
         t0 = currency0?(d.subject, regent),
         pm = Lab.address!(c, :pool_manager),
         {:ok, grad} <-
           PoolPrice.currency_per_token(
             d.final_sqrt_price_x96,
             t0,
             @token_decimals,
             @regent_decimals
           ),
         {:ok, cur} <- pool_state(pm, d.pool_id, t0, @token_decimals, @regent_decimals, b, o),
         locker = Lab.address!(c, :lp_locker),
         pos_mgr = Lab.address!(c, :position_manager),
         {:ok, owner} <- owner_of(pos_mgr, d.lp_token_id, b, o),
         {:ok, range} <- PoolRange.read(pos_mgr, d.lp_token_id, b, o),
         {:ok, fees} <- agent_fees(c, d, a, b, o, hist?),
         {:ok, tv} <- treasury_vesting(c, d, b, o),
         {:ok, prices} <-
           price_history(hist?, pm, d.pool_id, t0, @regent_decimals, d.migration_block, b, o) do
      pos = %{
        key: :full_range,
        label: "Full range",
        token_id: d.lp_token_id,
        owner: owner,
        locked?: Address.equal?(owner, locker),
        token_amount: fmt(d.lp_subject_used),
        currency_amount: Rpc.format_units(d.lp_regent_used, @regent_decimals),
        range: range,
        holds: holdings(range, cur, t0, @regent_decimals),
        uncollected:
          uncollected(locker, Lab.abi!(c, :lp_locker), d.lp_token_id, t0, @regent_decimals, b, o)
      }

      {:ok,
       %{
         kind: :agent,
         chain: :base,
         block: b,
         pool_id: d.pool_id,
         token: %{address: d.subject, symbol: a.token_symbol, decimals: @token_decimals},
         currency: %{address: regent, symbol: "REGENT", decimals: @regent_decimals},
         token_is_currency0?: t0,
         lp_fee: percent(fee),
         pool_fee: fee,
         tick_spacing: spacing,
         hook: Lab.address!(c, :hook),
         locker: locker,
         pool_manager: pm,
         logs_from: d.migration_block,
         graduation_price: grad,
         current: cur,
         prices: prices,
         positions: [pos],
         unsold: %{amount: fmt(unsold), disposition: :escrow, address: d.escrow},
         uniswap_url: uniswap_url(d.pool_id),
         fees: fees,
         treasury_vesting: tv
       }}
    else
      :error -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp read_stocks(a, c, b, o, hist?) do
    with {:ok, l} <- memestock_record(:base, a, c, b, o),
         dec = a.quote_token_decimals,
         t0 = currency0?(l.new_token, l.stock),
         {:ok, grad} <-
           PoolPrice.currency_per_token(l.final_sqrt_price_x96, t0, @token_decimals, dec),
         {:ok, base} <-
           read_memestock(
             %{
               chain: :base,
               pm: StocksLab.address!(c, :pool_manager),
               pos_mgr: StocksLab.address!(c, :position_manager),
               splitter_abi: StocksLab.abi!(c, :splitter),
               dollar: "USDC",
               symbol: a.token_symbol,
               currency_symbol: a.quote_token_symbol,
               decimals: dec,
               from_block: l.migration_block
             },
             l,
             b,
             o,
             hist?
           ) do
      {:ok,
       Map.merge(base, %{
         lp_fee: FeeSchedule.lane(:base, l.contracts.version, :pool).rate,
         graduation_price: grad,
         unsold: %{amount: fmt(l.retired_new), disposition: :retired, address: @dead},
         uniswap_url: uniswap_url(l.pool_id)
       })}
    else
      :error -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp read_memestock(m, l, b, o, hist?) do
    t0 = currency0?(l.new_token, l.stock)

    with {:ok, cur} <- pool_state(m.pm, l.pool_id, t0, @token_decimals, m.decimals, b, o),
         {:ok, pos} <- memestock_positions(m.pos_mgr, l, cur, m.decimals, b, o),
         {:ok, fees} <-
           memestock_fees(m.splitter_abi, l, m.decimals, m.dollar, m.from_block, b, o, hist?),
         {:ok, prices} <-
           price_history(hist?, m.pm, l.pool_id, t0, m.decimals, m.from_block, b, o) do
      {:ok,
       %{
         kind: :stocks,
         chain: m.chain,
         block: b,
         launch_id: l.launch_id,
         pool_id: l.pool_id,
         token: %{address: l.new_token, symbol: m.symbol, decimals: @token_decimals},
         currency: %{address: l.stock, symbol: m.currency_symbol, decimals: m.decimals},
         token_is_currency0?: t0,
         pool_fee: FeeSchedule.pool_fee(m.chain, l.contracts.version),
         tick_spacing: 60,
         version: l.contracts.version,
         launchpad: l.contracts.launchpad,
         hook: l.contracts.hook,
         locker: l.contracts.locker,
         pool_manager: m.pm,
         logs_from: m.from_block,
         current: cur,
         positions: pos,
         fees: fees,
         prices: prices,
         vesting: l.vesting
       }}
    end
  end

  defp memestock_swap_map(lab, c, l, sym, dec, from_blk) do
    %{
      pool_manager: lab.address!(c, :pool_manager),
      pool_id: l.pool_id,
      token: l.new_token,
      token_is_currency0?: currency0?(l.new_token, l.stock),
      currency_symbol: sym,
      currency_decimals: dec,
      from_block: from_blk,
      splitter: l.splitter
    }
  end

  defp regent_lane_from(l, sym, dec, b, o) do
    with {:ok, %{regent: regent}} <- lanes(l.contracts, l.pool_id, dec, @usdc_decimals, b, o),
         do:
           {:ok,
            Map.put(regent, :stock, %{
              address: String.downcase(l.stock),
              symbol: sym,
              decimals: dec
            })}
  end

  defp robinhood_graduated_on(c, v, b, o) do
    with {:ok, cs} <- RobinhoodLab.contracts(c, v),
         {:ok, next_id} <- launchpad_uint(cs, "nextLaunchId()", [], b, o),
         do: reduce_graduated(cs, next_id, b, o)
  end

  defp reduce_graduated(cs, next_id, b, o) do
    Enum.reduce_while(1..(next_id - 1)//1, {:ok, []}, fn id, {:ok, acc} ->
      case robinhood_graduated_launch(cs, id, b, o) do
        {:ok, nil} -> {:cont, {:ok, acc}}
        {:ok, l} -> {:cont, {:ok, [l | acc]}}
        err -> {:halt, err}
      end
    end)
  end

  defp robinhood_graduated_launch(cs, id, b, o) do
    with {:ok, ws} <- launchpad_words(cs, "launches(uint256)", [id], cs.record_words, b, o) do
      case memestock_launch(:robinhood, RobinhoodLabAbi.record(cs, ws)) do
        {:ok, l} ->
          {:ok,
           %{launch_id: id, token: l.new_token, auction: l.auction, contracts_version: cs.version}}

        {:error, :not_graduated} ->
          {:ok, nil}

        err ->
          err
      end
    end
  end

  defp price_quote(pm, pid, t0, dec, b, o) do
    with {:ok, [slot0]} <- extsload(pm, state_slot(pid), b, o) do
      case PoolPrice.currency_per_token(rem(slot0, Integer.pow(2, 160)), t0, @token_decimals, dec) do
        {:ok, price} -> {:ok, cut(price.value)}
        {:error, :invalid_sqrt_price} -> {:ok, nil}
      end
    end
  end

  defp agent_record(a, c, b, o) do
    with {:ok, c} <- Lab.contracts(c, a.contracts_version),
         {:ok, ws} <-
           LabRpc.words(
             c,
             :strategy,
             "distribution(address)",
             [a.auction_address],
             LabAbi.distribution_words(),
             b,
             o
           ),
         do: agent_distribution(ws)
  end

  defp memestock_record(chain, a, c, b, o) do
    {lab, abi} =
      if chain == :base, do: {StocksLab, StocksLabAbi}, else: {RobinhoodLab, RobinhoodLabAbi}

    with {:ok, cs} <- lab.contracts(c, a.contracts_version),
         {:ok, addr} <- auction_addr(chain, a.auction_address),
         {:ok, id} <- launchpad_uint(cs, "launchIdOfAuction(address)", [addr], b, o),
         :ok <- if(chain == :robinhood and id == 0, do: {:error, :unknown_auction}, else: :ok),
         {:ok, ws} <- launchpad_words(cs, "launches(uint256)", [id], cs.record_words, b, o),
         rec = abi.record(cs, ws),
         {:ok, l} <- memestock_launch(chain, rec),
         {:ok, second} <- second_position(chain, cs, rec, id, b, o),
         {:ok, vest} <- creator_vesting(cs, rec, id, b, o),
         do: {:ok, Map.merge(l, %{launch_id: id, contracts: cs, second: second, vesting: vest})}
  end

  defp auction_addr(:base, addr), do: {:ok, addr}

  defp auction_addr(:robinhood, v),
    do: with(:error <- Address.normalize(v), do: {:error, :invalid_auction})

  defp second_position(:base, %{version: :v1}, r, _, _, _),
    do: {:ok, %{key: :stock_only, token_id: r.stock_only_token_id, used: r.stock_only_used}}

  defp second_position(:robinhood, %{version: :v1} = cs, _, id, b, o) do
    with {:ok, [tid, used]} <- launchpad_words(cs, "stockRecords(uint256)", [id], 2, b, o),
         do: {:ok, %{key: :stock_only, token_id: tid, used: used}}
  end

  defp second_position(_, _, r, _, _, _),
    do: {:ok, %{key: :new_only, token_id: r.new_only_token_id, used: r.new_only_used}}

  defp creator_vesting(%{version: :v1}, _, _, _, _), do: {:ok, nil}

  defp creator_vesting(cs, rec, id, b, o) do
    with {:ok, rel} <- launchpad_uint(cs, "creatorReleasable(uint256)", [id], b, o),
         do: vesting(rec, rel)
  end

  defp agent_distribution(words) do
    d = LabAbi.distribution(words)

    with pid when pid != 0 <- d.pool_id,
         {:ok, subject} <- Abi.word_address(d.subject),
         {:ok, escrow} <- Abi.word_address(d.escrow),
         {:ok, splitter} <- Abi.word_address(d.splitter),
         {:ok, receiver} <- Abi.word_address(d.receiver) do
      {:ok,
       Map.merge(
         Map.take(d, [
           :migration_block,
           :lp_regent_used,
           :lp_subject_used,
           :final_sqrt_price_x96,
           :lp_token_id
         ]),
         %{
           treasury: optional_address(d.treasury),
           subject: subject,
           escrow: escrow,
           splitter: splitter,
           receiver: receiver,
           pool_id: bytes32(pid)
         }
       )}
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

  defp agent_fees(c, d, a, b, o, hist?) do
    with {:ok, logs} <-
           optional_logs(hist?, Lab.address!(c, :hook), d.migration_block, b, [nil, d.pool_id], o),
         {:ok, sp} <- splitter_facts(Lab.abi!(c, :splitter), "usdc()", d.splitter, "USDC", b, o) do
      topic = LabAbi.topic(LabAbi.swap_fee_settled_signature())

      settled =
        for log <- logs, topic_at(log, 0) == topic do
          {:ok, tok} = log |> topic_at(3) |> word() |> Abi.word_address()
          [_, r_lane, lane, _] = data_words(log)
          {String.downcase(tok), lane, r_lane + lane, quantity(log["blockNumber"])}
        end

      per =
        Enum.reduce(settled, %{}, fn {t, l, _, _}, acc -> Map.update(acc, t, l, &(&1 + l)) end)

      regent = String.downcase(Lab.address!(c, :regent))

      {:ok,
       %{
         lane_bps: @staker_lane_bps,
         splitter: sp,
         receiver: d.receiver,
         swaps: length(settled),
         per_lane: %{
           currency: Rpc.format_units(Map.get(per, regent, 0), @regent_decimals),
           token: fmt(Map.get(per, String.downcase(d.subject), 0))
         },
         token_symbol: a.token_symbol,
         charged:
           for {t, _, ch, blk} <- settled do
             if t == regent,
               do: %{block: blk, currency: ch, token: 0},
               else: %{block: blk, currency: 0, token: ch}
           end
       }}
    end
  end

  defp treasury_vesting(c, d, b, o) do
    read = &LabRpc.call_uint(c, d.escrow, "escrow", &1, [], b, o)

    with {:ok, lc} <- read.("lifecycle()"),
         {:ok, start} <- read.("vestingStart()"),
         {:ok, dur} <- read.("VESTING_DURATION()"),
         {:ok, rel} <- read.("totalReleased()"),
         {:ok, held} <- Rpc.call_uint(d.subject, Abi.encode_erc20("balance_of", [d.escrow]), b, o),
         do: {:ok, vesting_schedule(lc, start, dur, rel, held, b.timestamp, d.escrow)}
  end

  defp memestock_launch(:base, r) do
    with true <- Lifecycle.graduated?(r.lifecycle),
         {:ok, new_token} <- Abi.word_address(r.new_token),
         {:ok, stock} <- Abi.word_address(r.stock),
         {:ok, splitter} <- Abi.word_address(r.splitter) do
      {:ok,
       Map.merge(
         Map.take(r, [
           :migration_block,
           :final_sqrt_price_x96,
           :lp_token_id,
           :lp_stock_used,
           :lp_new_used,
           :retired_new
         ]),
         %{new_token: new_token, stock: stock, splitter: splitter, pool_id: bytes32(r.pool_id)}
       )}
    else
      :error -> {:error, :invalid_chain_response}
      _ -> {:error, :not_graduated}
    end
  end

  defp memestock_launch(:robinhood, r) do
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

  defp memestock_positions(mgr, l, cur, dec, b, o) do
    %{locker: locker, abis: %{"locker" => abi}} = l.contracts
    t0 = currency0?(l.new_token, l.stock)

    l
    |> held_positions(dec)
    |> Enum.reduce_while({:ok, []}, fn pos, {:ok, acc} ->
      with {:ok, owner} <- owner_of(mgr, pos.token_id, b, o),
           {:ok, range} <- PoolRange.read(mgr, pos.token_id, b, o) do
        held =
          Map.merge(pos, %{
            owner: owner,
            locked?: Address.equal?(owner, locker),
            range: range,
            holds: holdings(range, cur, t0, dec),
            uncollected: uncollected(locker, abi, pos.token_id, t0, dec, b, o)
          })

        {:cont, {:ok, acc ++ [held]}}
      else
        err -> {:halt, err}
      end
    end)
  end

  defp held_positions(l, dec) do
    full = %{
      key: :full_range,
      label: "Full range",
      token_id: l.lp_token_id,
      token_amount: fmt(l.lp_new_used),
      currency_amount: Rpc.format_units(l.lp_stock_used, dec)
    }

    case l.second do
      %{key: :stock_only, token_id: id, used: u} when id != 0 ->
        [full, stock_only_position(id, u, dec)]

      %{key: :new_only, token_id: id, used: u} when id != 0 ->
        [full, new_only_position(id, u)]

      _ ->
        [full]
    end
  end

  defp memestock_fees(s_abi, l, dec, d_sym, from_blk, b, o, hist?) do
    %{hook: hook, abis: %{"hook" => abi}} = c = l.contracts

    with {:ok, figs} <- lanes(c, l.pool_id, dec, @usdc_decimals, b, o),
         {:ok, conv} <- LabRpc.abi_address(hook, abi, "executor()", [], b, o),
         {:ok, sp} <- splitter_facts(s_abi, "dollar()", l.splitter, d_sym, b, o),
         {:ok, logs} <- optional_logs(hist?, hook, from_blk, b, [nil, l.pool_id], o) do
      acc_t = LabAbi.topic(c.fee_accrued)
      set_t = Map.new(c.lane_settled, &{LabAbi.topic(elem(&1, 1)), elem(&1, 0)})
      acc_logs = Enum.filter(logs, &(topic_at(&1, 0) == acc_t))

      {:ok,
       figs
       |> put_in([:regent, :converter], conv)
       |> Map.merge(%{
         trades: length(acc_logs),
         charged: Enum.map(acc_logs, &charged/1),
         splitter: sp,
         settlements:
           for(
             log <- logs,
             {:ok, lane} <- [Map.fetch(set_t, topic_at(log, 0))],
             do: settlement(log, lane, dec)
           )
       })}
    end
  end

  defp splitter_facts(abi, d_sig, sp, d_sym, b, o) do
    with {:ok, staked} <- LabRpc.abi_uint(sp, abi, "totalStaked()", [], b, o),
         {:ok, skim} <- LabRpc.abi_uint(sp, abi, "SKIM_BPS()", [], b, o),
         {:ok, dollar} <- LabRpc.abi_address(sp, abi, d_sig, [], b, o) do
      {:ok,
       %{
         address: sp,
         total_staked: fmt(staked),
         total_staked_atomic: staked,
         skim_bps: skim,
         dollar: %{address: dollar, symbol: d_sym, decimals: @usdc_decimals}
       }}
    end
  end

  defp uncollected(locker, abi, tid, t0, dec, b, o) do
    case LabRpc.abi_words(locker, abi, "collect(uint256)", [tid], 2, b, o) do
      {:ok, [a0, a1]} ->
        {t, c} = if t0, do: {a0, a1}, else: {a1, a0}
        %{token_amount: fmt(t), currency_amount: Rpc.format_units(c, dec)}

      {:error, _} ->
        nil
    end
  end

  defp state_slot(pid) do
    {:ok, id} = Base.decode16(String.trim_leading(pid, "0x"), case: :lower)
    ExKeccak.hash_256(id <> <<@pools_slot::256>>)
  end

  defp extsload(pm, slot, b, o),
    do: Rpc.call_words(pm, @extsload_selector <> Base.encode16(slot, case: :lower), b, 1, o)

  defp owner_of(pm, tid, b, o),
    do: Rpc.call_address(pm, @owner_of_selector <> DefiCodec.hex_pad(tid, 64), b, o)

  defp price_history(false, _, _, _, _, _, _, _), do: {:ok, nil}

  defp price_history(true, pm, pid, t0, dec, from, b, o),
    do:
      PriceHistory.pool(
        %{pool_manager: pm, pool_id: pid, token_is_currency0?: t0, currency_decimals: dec},
        from,
        b,
        o
      )

  defp optional_logs(false, _, _, _, _, _), do: {:ok, []}

  defp optional_logs(true, addr, from, b, topics, o),
    do: Rpc.logs(addr, topics, from, b.number, o)

  defp launchpad_uint(c, sig, args, b, o),
    do: LabRpc.abi_uint(c.launchpad, c.abis["launchpad"], sig, args, b, o)

  defp launchpad_words(c, sig, args, n, b, o),
    do: LabRpc.abi_words(c.launchpad, c.abis["launchpad"], sig, args, n, b, o)

  defp history?(ro), do: Keyword.get(ro, :history?, true)
  defp fmt(v), do: Rpc.format_units(v, @token_decimals)

  defp currency0?(token, currency) do
    {:ok, t} = Address.decode(token)
    {:ok, c} = Address.decode(currency)
    t < c
  end

  defp percent(fee) when is_integer(fee) do
    frac =
      rem(fee, 10_000) |> Integer.to_string() |> String.pad_leading(4, "0") |> String.slice(0, 2)

    "#{div(fee, 10_000)}.#{frac}%"
  end

  defp bytes32(v) when is_integer(v), do: "0x" <> DefiCodec.hex_pad(v, 64)
  defp quantity("0x" <> hex), do: String.to_integer(hex, 16)

  defp topic_at(%{"topics" => ts}, i),
    do: with(v when is_binary(v) <- Enum.at(ts, i), do: String.downcase(v))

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
