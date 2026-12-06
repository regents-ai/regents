defmodule Regents.Autolaunch.Stocks.StakeActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [address: 1, chain: 1, unavailable: 1]

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi, LabRpc, Pool}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.{Amounts, LaunchOperations}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

  @kinds [:stake, :unstake, :claim, :settle, :convert, :release]
  @token_decimals 18
  @floor_bps 9_500
  @bps 10_000
  @uint128_max Integer.pow(2, 128) - 1
  @transient [:chain_unavailable, :invalid_chain_response, :transaction_missing]
  @unreadable @transient ++ [:invalid_block_header, :wrong_chain]

  def position(pool, addr, opts \\ []) do
    with {:ok, holder} <- address(addr),
         {:ok, config} <- lab(venue(pool)),
         {:ok, hold} <- holding(pool, holder, config),
         {:ok, claimed} <-
           if(Keyword.get(opts, :claimed?, true),
             do: claimed_so_far(pool, holder, config),
             else: {:ok, nil}
           ),
         do: {:ok, Map.put(hold, :claimed, claimed)}
  end

  def prepare(req, addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts), do: review(req, s)
  end

  def review(%{kind: kind, launch: launch} = req, signer) when kind in @kinds do
    with {:ok, typed} <-
           if(kind == :unstake, do: parsed(req[:amount]), else: {:ok, req[:amount]}),
         {:ok, pool} <- pool(launch),
         v = venue(pool),
         :ok <- validate_review(kind, pool, v, signer),
         {:ok, config} <- lab(v),
         {:ok, cs} <- contracts(pool, v, config),
         {:ok, holder} <- address(signer),
         {:ok, wallet} <- holding(pool, holder, config),
         {:ok, amt} <- amount(kind, typed, wallet),
         {:ok, amt} <- conversion(kind, amt, req[:floor], pool, config, cs),
         do: {:ok, build(kind, pool, config, cs, wallet, amt)}
  end

  def review(_, _), do: unavailable(:unknown_action)

  def portion(%{atomic: a, decimals: d}, pct) when pct in 1..100,
    do: Rpc.format_units(div(a * pct, 100), d)

  defp validate_review(kind, pool, v, signer) do
    cond do
      kind not in v.kinds ->
        unavailable(:unknown_action)

      kind == :convert and not Address.equal?(pool.fees.regent.converter, signer) ->
        unavailable(:not_converter)

      kind == :release and is_nil(pool.vesting) ->
        unavailable(:unknown_action)

      true ->
        :ok
    end
  end

  defp venue(%{chain: :base, kind: :agent}),
    do: %{lab: Lab, abi: LabAbi, kinds: [:stake, :unstake, :claim, :settle]}

  defp venue(%{chain: :base, kind: :stocks}),
    do: %{
      lab: StocksLab,
      abi: StocksLabAbi,
      route: :route,
      convert: "settleRegentLane(bytes32,uint256,uint256)",
      converted: "RegentLaneSettled(bytes32,uint256,uint256)",
      kinds: @kinds
    }

  defp venue(%{chain: :robinhood, kind: :stocks}),
    do: %{
      lab: RobinhoodLab,
      abi: RobinhoodLabAbi,
      route: :stock_route,
      convert: "settleProtocolLane(bytes32,uint256,uint256)",
      converted: "ProtocolLaneSettled(bytes32,uint256,uint256)",
      kinds: @kinds
    }

  defp holding(pool, holder, c) do
    sp = pool.fees.splitter.address
    dollar = pool.fees.splitter.dollar
    v = venue(pool)
    {rpc, abi, blk} = {v.lab.rpc_opts(c), v.lab.abi!(c, :splitter), pool.block}
    erc = &chain(Rpc.call_uint(pool.token.address, Abi.encode_erc20(&1, &2), blk, rpc))
    sp_u = &chain(LabRpc.abi_uint(sp, abi, &1, &2, blk, rpc))

    with {:ok, bal} <- erc.("balance_of", [holder]),
         {:ok, allow} <- erc.("allowance", [holder, sp]),
         {:ok, staked} <- sp_u.("stakedOf(address)", [holder]),
         {:ok, d_owed} <- sp_u.("claimable(address,address)", [dollar.address, holder]),
         {:ok, tok} <- sp_u.("claimable(address,address)", [pool.token.address, holder]),
         {:ok, stk} <- sp_u.("claimable(address,address)", [pool.currency.address, holder]) do
      {:ok,
       %{
         balance: amt_map(bal, @token_decimals),
         staked: amt_map(staked, @token_decimals),
         allowance: allow,
         claimable: %{
           dollar: amt_map(d_owed, dollar.decimals),
           token: amt_map(tok, @token_decimals),
           stock: amt_map(stk, pool.currency.decimals)
         }
       }}
    end
  end

  defp claimed_so_far(pool, holder, c) do
    dollar = pool.fees.splitter.dollar
    rpc = venue(pool).lab.rpc_opts(c)

    with {:ok, claimed} <-
           chain(
             claimed_logs(pool.fees.splitter.address, holder, pool.logs_from, pool.block, rpc)
           ) do
      got = &Map.get(claimed, String.downcase(&1), 0)

      {:ok,
       %{
         dollar: amt_map(got.(dollar.address), dollar.decimals),
         token: amt_map(got.(pool.token.address), @token_decimals),
         stock: amt_map(got.(pool.currency.address), pool.currency.decimals)
       }}
    end
  end

  defp amt_map(a, d), do: %{atomic: a, decimals: d, shown: Rpc.format_units(a, d)}
  defp amount(:stake, _, %{balance: %{atomic: 0}}), do: unavailable(:nothing_to_stake)
  defp amount(:stake, _, w), do: {:ok, w.balance.atomic}

  defp amount(:unstake, a, w),
    do: if(a <= w.staked.atomic, do: {:ok, a}, else: unavailable(:amount_above_stake))

  defp amount(:convert, v, _), do: {:ok, v}
  defp amount(_, _, _), do: {:ok, nil}

  defp parsed(v, d \\ @token_decimals)

  defp parsed(v, d) when is_binary(v) do
    case Amounts.parse_units(v, d) do
      {:ok, a} when a in 1..@uint128_max -> {:ok, a}
      {:ok, 0} -> unavailable(:amount_required)
      {:ok, _} -> unavailable(:amount_too_large)
      {:error, r} -> unavailable(r)
    end
  end

  defp parsed(_, _), do: unavailable(:amount_required)
  defp settle_lane?(%{kind: :stocks} = p), do: p.fees.stakers.accrued_atomic > 0
  defp settle_lane?(_), do: false

  defp conversion(:convert, val, floor, pool, c, cs) when is_boolean(floor) do
    {v, rpc} = {venue(pool), venue(pool).lab.rpc_opts(c)}

    with {:ok, stk} <- parsed(val, pool.currency.decimals),
         true <- stk <= pool.fees.regent.accrued_atomic || unavailable(:amount_above_share),
         {:ok, rt} <- route(cs, pool, rpc),
         do: conversion_floor(floor, stk, v, c, rt, pool, rpc)
  end

  defp conversion(:convert, _, _, _, _, _), do: unavailable(:unknown_action)
  defp conversion(_, amt, _, _, _, _), do: {:ok, amt}
  defp conversion_floor(false, stk, _, _, _, _, _), do: {:ok, %{stock: stk, worth: nil, least: 0}}

  defp conversion_floor(true, stk, v, c, rt, pool, rpc) do
    args = [pool.currency.address, pool.fees.splitter.dollar.address, stk]

    case LabRpc.abi_uint(
           rt,
           v.lab.abi!(c, v.route),
           "quoteExactIn(address,address,uint256)",
           args,
           pool.block,
           rpc
         ) do
      {:ok, worth} -> {:ok, %{stock: stk, worth: worth, least: div(worth * @floor_bps, @bps)}}
      {:error, r} when r in @transient -> unavailable(:chain_unavailable)
    end
  end

  defp route(cs, pool, rpc) do
    with {:ok, [_, _, rt]} <-
           chain(
             LabRpc.abi_words(
               cs.launchpad,
               cs.abis["launchpad"],
               "stockAdmission(address)",
               [pool.currency.address],
               3,
               pool.block,
               rpc
             )
           ) do
      case Abi.word_address(rt) do
        {:ok, addr} -> {:ok, addr}
        :error -> unavailable(:no_route)
      end
    end
  end

  defp pool(%{chain: :base, auction: a}), do: a |> Pool.read(history?: false) |> pooled()

  defp pool(%{chain: :robinhood, auction: a}),
    do: a |> RobinhoodPool.read(history?: false) |> pooled()

  defp pooled({:ok, p}), do: {:ok, p}
  defp pooled({:error, r}) when r in @unreadable, do: unavailable(:chain_unavailable)
  defp pooled({:error, _}), do: unavailable(:stake_unavailable)

  defp lab(v) do
    case v.lab.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(:stake_unavailable)
    end
  end

  defp contracts(%{kind: :agent} = p, v, c),
    do:
      {:ok,
       %{
         hook: p.hook,
         locker: p.locker,
         abis: %{"hook" => v.lab.abi!(c, :hook), "locker" => v.lab.abi!(c, :lp_locker)}
       }}

  defp contracts(%{kind: :stocks, version: ver}, v, c) do
    case v.lab.contracts(c, ver) do
      {:ok, cs} -> {:ok, cs}
      {:error, _} -> unavailable(:stake_unavailable)
    end
  end

  defp build(kind, p, c, cs, wallet, amt) do
    v = venue(p)
    d = p.fees.splitter.dollar

    %{
      kind: kind,
      chain: Client.chain(c),
      block: p.block.number,
      position: wallet,
      steps: reviewed_steps(kind, p, {v, c, cs}, wallet, amt),
      facts: facts(kind, p, wallet, amt),
      context: %{
        venue: v,
        splitter: p.fees.splitter.address,
        hook: cs.hook,
        locker: cs.locker,
        token: p.token.address,
        token_symbol: p.token.symbol,
        currency: p.currency.address,
        currency_symbol: p.currency.symbol,
        currency_decimals: p.currency.decimals,
        dollar: d.address,
        dollar_symbol: d.symbol,
        dollar_decimals: d.decimals,
        launchpad: cs[:launchpad],
        amount_atomic: if(is_map(amt), do: amt.stock, else: amt)
      }
    }
  end

  defp facts(k, p, w, a) when k in [:stake, :unstake] do
    after_amt = if k == :stake, do: w.staked.atomic + a, else: w.staked.atomic - a

    [
      ["You #{k}", "#{units(a, @token_decimals)} #{p.token.symbol}"],
      ["Your stake after", "#{units(after_amt, @token_decimals)} #{p.token.symbol}"]
    ]
  end

  defp facts(:claim, p, w, a),
    do:
      [
        [p.fees.splitter.dollar.symbol, w.claimable.dollar.shown],
        [p.token.symbol, w.claimable.token.shown],
        [p.currency.symbol, w.claimable.stock.shown]
      ] ++ facts(:settle, p, w, a)

  defp facts(:settle, p, _, _) do
    lane =
      if settle_lane?(p),
        do: [["Waiting in the pool", "#{p.fees.stakers.accrued} #{p.currency.symbol}"]],
        else: []

    lane ++
      Enum.map(p.positions, fn pos ->
        copy =
          case pos.uncollected do
            nil ->
              "Not readable right now"

            %{token_amount: t, currency_amount: c} ->
              "#{t} #{p.token.symbol} · #{c} #{p.currency.symbol}"
          end

        [pos.label <> " position", copy]
      end)
  end

  defp facts(:release, p, _, _),
    do: [
      ["Paid to the creator", p.vesting.creator],
      ["Ready to release", "#{p.vesting.releasable} #{p.token.symbol}"],
      ["Released so far", "#{p.vesting.released} #{p.token.symbol}"]
    ]

  defp facts(:convert, p, _, %{stock: stk, worth: worth, least: least}) do
    d = p.fees.splitter.dollar

    tail =
      if worth,
        do: [
          ["Worth at the Chainlink price", "#{units(worth, d.decimals)} #{d.symbol}"],
          ["Least accepted", "#{units(least, d.decimals)} #{d.symbol}"]
        ],
        else: [["Least accepted", "No minimum"]]

    [
      ["Waiting in REGENT's share", "#{p.fees.regent.accrued} #{p.currency.symbol}"],
      ["You convert", "#{units(stk, p.currency.decimals)} #{p.currency.symbol}"]
    ] ++ tail
  end

  defp reviewed_steps(:stake, p, {v, c, _}, w, a) do
    sp = p.fees.splitter.address

    LabRpc.erc20_approve("token_approval", p.token.address, sp, a, w.allowance) ++
      [LabRpc.abi_step("stake", sp, v.lab.abi!(c, :splitter), "stake(uint256)", [a])]
  end

  defp reviewed_steps(:unstake, p, {v, c, _}, _, a),
    do: [
      LabRpc.abi_step(
        "unstake",
        p.fees.splitter.address,
        v.lab.abi!(c, :splitter),
        "unstake(uint256)",
        [a]
      )
    ]

  defp reviewed_steps(:claim, p, {v, c, cs}, w, a),
    do:
      reviewed_steps(:settle, p, {v, c, cs}, w, a) ++
        [
          LabRpc.abi_step(
            "claim",
            p.fees.splitter.address,
            v.lab.abi!(c, :splitter),
            "claimAll()",
            []
          )
        ]

  defp reviewed_steps(:settle, p, {_, _, cs}, _, _) do
    lane =
      if settle_lane?(p),
        do: [
          LabRpc.abi_step("settle", cs.hook, cs.abis["hook"], "settleStakerLane(bytes32)", [
            p.pool_id
          ])
        ],
        else: []

    lane ++
      Enum.map(p.positions, fn pos ->
        LabRpc.abi_step("collect_#{pos.key}", cs.locker, cs.abis["locker"], "collect(uint256)", [
          pos.token_id
        ])
      end)
  end

  defp reviewed_steps(:release, p, {_, _, cs}, _, _),
    do: [
      LabRpc.abi_step(
        "release",
        cs.launchpad,
        cs.abis["launchpad"],
        "releaseCreatorVesting(uint256)",
        [p.launch_id]
      )
    ]

  defp reviewed_steps(:convert, p, {v, _, cs}, _, %{stock: s, least: l}),
    do: [LabRpc.abi_step("convert", cs.hook, cs.abis["hook"], v.convert, [p.pool_id, s, l])]

  def result(_ctx, "token_approval", _logs), do: nil
  def result(ctx, name, logs), do: moved(String.to_existing_atom(name), ctx, logs)

  def results(ctx, names, logs) do
    deps = emitted(logs, ctx.locker, ctx.venue.abi.fees_deposited_signature())

    deps =
      if length(deps) == Enum.count(names, &String.starts_with?(&1, "collect_")),
        do: deps,
        else: []

    {res, _} =
      Enum.map_reduce(names, deps, fn
        "collect_" <> _, [d | rest] -> {collected(ctx, d), rest}
        "collect_" <> _, [] -> {nil, []}
        name, rest -> {result(ctx, name, logs), rest}
      end)

    res
  end

  defp moved(step, ctx, _logs) when step in [:stake, :unstake],
    do: %{
      "kind" => "#{step}",
      "amount_units" => units(ctx.amount_atomic, @token_decimals),
      "token_symbol" => ctx.token_symbol
    }

  defp moved(:claim, ctx, logs) do
    per =
      logs
      |> emitted(ctx.splitter, ctx.venue.abi.claimed_signature())
      |> Enum.reduce(%{}, fn {[_, tok], [amt]}, acc -> Map.update(acc, tok, amt, &(&1 + amt)) end)

    c = &Map.get(per, String.downcase(&1), 0)

    %{
      "kind" => "claim",
      "paid" => per != %{},
      "dollar_units" => units(c.(ctx.dollar), ctx.dollar_decimals),
      "token_units" => units(c.(ctx.token), @token_decimals),
      "stock_units" => units(c.(ctx.currency), ctx.currency_decimals),
      "dollar_symbol" => ctx.dollar_symbol,
      "token_symbol" => ctx.token_symbol,
      "currency_symbol" => ctx.currency_symbol
    }
  end

  defp moved(:settle, ctx, logs) do
    [{_, [amt]}] = emitted(logs, ctx.hook, ctx.venue.abi.staker_lane_settled_signature())

    %{
      "kind" => "settle",
      "settled_units" => units(amt, ctx.currency_decimals),
      "currency_symbol" => ctx.currency_symbol
    }
  end

  defp moved(:release, ctx, logs) do
    amt =
      logs
      |> emitted(ctx.launchpad, ctx.venue.abi.creator_vesting_released_signature())
      |> Enum.reduce(0, fn {_, [a]}, s -> s + a end)

    %{
      "kind" => "release",
      "token_units" => units(amt, @token_decimals),
      "token_symbol" => ctx.token_symbol
    }
  end

  defp moved(step, ctx, logs)
       when step in [:collect_full_range, :collect_stock_only, :collect_new_only] do
    [d] = emitted(logs, ctx.locker, ctx.venue.abi.fees_deposited_signature())
    collected(ctx, d)
  end

  defp moved(:convert, ctx, logs) do
    [{_, [conv, dep]}] = emitted(logs, ctx.hook, ctx.venue.converted)

    %{
      "kind" => "convert",
      "converted_units" => units(conv, ctx.currency_decimals),
      "currency_symbol" => ctx.currency_symbol,
      "dollar_units" => units(dep, ctx.dollar_decimals),
      "dollar_symbol" => ctx.dollar_symbol
    }
  end

  defp collected(ctx, {_, [c0, _, a0, a1]}) do
    {:ok, c0} = Abi.word_address(c0)
    {tok, cur} = if Address.equal?(c0, ctx.token), do: {a0, a1}, else: {a1, a0}

    %{
      "kind" => "collect",
      "token_units" => units(tok, @token_decimals),
      "currency_units" => units(cur, ctx.currency_decimals),
      "token_symbol" => ctx.token_symbol,
      "currency_symbol" => ctx.currency_symbol
    }
  end

  defp emitted(logs, emitter, sig) do
    topic = LabAbi.topic(sig)

    for log <- logs,
        Address.equal?(log["address"], emitter) and String.downcase(hd(log["topics"])) == topic do
      indexed = log["topics"] |> tl() |> Enum.map(&topic_value/1)
      %{"data" => "0x" <> hex} = log
      {indexed, for(<<w::binary-size(64) <- hex>>, do: String.to_integer(w, 16))}
    end
  end

  defp topic_value("0x" <> hex) do
    case Abi.word_address(String.to_integer(hex, 16)) do
      {:ok, addr} -> addr
      :error -> "0x" <> String.downcase(hex)
    end
  end

  defp units(a, d), do: Rpc.format_units(a, d)

  def wallet_transfers(token, wallet, from_blk, blk, opts) do
    t = LabAbi.topic("Transfer(address,address,uint256)")
    w = addr_topic(wallet)

    with {:ok, rec} <- clean_logs(token, from_blk, blk, [t, nil, w], opts),
         {:ok, sent} <- clean_logs(token, from_blk, blk, [t, w], opts),
         do:
           {:ok,
            %{
              received: MapSet.new(rec, &String.downcase(&1["transactionHash"])),
              sent: MapSet.new(sent, &String.downcase(&1["transactionHash"]))
            }}
  end

  def wallet_stakes(splitter, wallet, from_blk, blk, opts) do
    topics = [LabAbi.topic("Staked(address,uint256)"), addr_topic(wallet)]

    with {:ok, logs} <- clean_logs(splitter, from_blk, blk, topics, opts),
         do: decode_stakes(logs)
  end

  defp decode_stakes(logs) do
    logs
    |> Enum.reduce_while({:ok, []}, fn log, {:ok, acc} ->
      case stake_log(log) do
        {:ok, s} -> {:cont, {:ok, [s | acc]}}
        :error -> {:halt, {:error, :invalid_chain_response}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  defp claimed_logs(splitter, account, from_blk, blk, opts) do
    topics = [LabAbi.topic("Claimed(address,address,uint256)"), addr_topic(account)]

    with {:ok, logs} <- Rpc.logs(splitter, topics, from_blk, blk.number, opts) do
      {:ok,
       Enum.reduce(logs, %{}, fn %{"topics" => ts, "data" => "0x" <> data}, sums ->
         [amt] = for <<w::binary-size(64) <- data>>, do: String.to_integer(w, 16)
         "0x" <> aw = Enum.at(ts, 2)
         {:ok, asset} = aw |> String.to_integer(16) |> Abi.word_address()
         Map.update(sums, String.downcase(asset), amt, &(&1 + amt))
       end)}
    end
  end

  defp stake_log(%{"removed" => false, "blockNumber" => "0x" <> n, "data" => "0x" <> d}) do
    with {num, ""} <- Integer.parse(n, 16),
         <<amt::binary-size(64)>> <- d,
         {a, ""} <- Integer.parse(amt, 16),
         do: {:ok, %{block_number: num, amount: a}},
         else: (_ -> :error)
  end

  defp stake_log(_), do: :error

  defp clean_logs(addr, from_blk, blk, topics, opts) do
    with {:ok, logs} <- Rpc.logs(addr, topics, from_blk, blk.number, opts),
         do: {:ok, Enum.reject(logs, & &1["removed"])}
  end

  defp addr_topic(a),
    do:
      "0x" <> (a |> String.trim_leading("0x") |> String.downcase() |> String.pad_leading(64, "0"))
end
