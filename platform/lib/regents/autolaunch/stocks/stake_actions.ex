defmodule Regents.Autolaunch.Stocks.StakeActions do
  @moduledoc false

  import Regents.Autolaunch.Stocks.LaunchOperations,
    only: [address: 1, chain: 1, unavailable: 1]

  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi, Pool, WalletHistory}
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

  @spec position(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def position(pool, address, opts \\ []) do
    with {:ok, holder} <- address(address),
         {:ok, config} <- lab(venue(pool)),
         {:ok, holding} <- holding(pool, holder, config),
         {:ok, claimed} <-
           if(Keyword.get(opts, :claimed?, true),
             do: claimed_so_far(pool, holder, config),
             else: {:ok, nil}
           ),
         do: {:ok, Map.put(holding, :claimed, claimed)}
  end

  @spec prepare(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(request, address, opts) do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts),
         do: review(request, signer)
  end

  @spec review(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(%{kind: kind, launch: launch} = request, signer) when kind in @kinds do
    with {:ok, typed} <-
           if(kind == :unstake,
             do: parsed(Map.get(request, :amount)),
             else: {:ok, Map.get(request, :amount)}
           ),
         {:ok, pool} <- pool(launch),
         v = venue(pool),
         true <- kind in v.kinds || unavailable(:unknown_action),
         :ok <-
           if(kind == :convert and not Address.equal?(pool.fees.regent.converter, signer),
             do: unavailable(:not_converter),
             else: :ok
           ),
         :ok <-
           if(kind == :release and is_nil(pool.vesting),
             do: unavailable(:unknown_action),
             else: :ok
           ),
         {:ok, config} <- lab(v),
         {:ok, contracts} <- contracts(pool, v, config),
         {:ok, holder} <- address(signer),
         {:ok, wallet} <- holding(pool, holder, config),
         {:ok, amount} <- amount(kind, typed, wallet),
         {:ok, amount} <-
           conversion(kind, amount, Map.get(request, :floor), pool, config, contracts),
         do: {:ok, build(kind, pool, config, contracts, wallet, amount)}
  end

  def review(_request, _signer), do: unavailable(:unknown_action)

  @spec portion(%{atomic: non_neg_integer(), decimals: non_neg_integer()}, 1..100) :: String.t()
  def portion(%{atomic: atomic, decimals: decimals}, percent) when percent in 1..100,
    do: Rpc.format_units(div(atomic * percent, 100), decimals)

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

  defp holding(pool, holder, config) do
    splitter = pool.fees.splitter.address
    dollar = pool.fees.splitter.dollar
    v = venue(pool)
    rpc = v.lab.rpc_opts(config)
    abi = v.lab.abi!(config, :splitter)

    claim =
      &splitter_uint(splitter, abi, "claimable(address,address)", [&1, holder], pool.block, rpc)

    with {:ok, balance} <-
           chain(
             Rpc.call_uint(
               pool.token.address,
               Abi.encode_erc20("balance_of", [holder]),
               pool.block,
               rpc
             )
           ),
         {:ok, allowance} <-
           chain(
             Rpc.call_uint(
               pool.token.address,
               Abi.encode_erc20("allowance", [holder, splitter]),
               pool.block,
               rpc
             )
           ),
         {:ok, staked} <-
           splitter_uint(splitter, abi, "stakedOf(address)", [holder], pool.block, rpc),
         {:ok, dollar_owed} <- claim.(dollar.address),
         {:ok, token} <- claim.(pool.token.address),
         {:ok, stock} <- claim.(pool.currency.address) do
      {:ok,
       %{
         balance: amount_map(balance, @token_decimals),
         staked: amount_map(staked, @token_decimals),
         allowance: allowance,
         claimable: %{
           dollar: amount_map(dollar_owed, dollar.decimals),
           token: amount_map(token, @token_decimals),
           stock: amount_map(stock, pool.currency.decimals)
         }
       }}
    end
  end

  defp claimed_so_far(pool, holder, config) do
    dollar = pool.fees.splitter.dollar
    rpc = venue(pool).lab.rpc_opts(config)

    with {:ok, claimed} <-
           chain(
             WalletHistory.claimed(
               pool.fees.splitter.address,
               holder,
               pool.logs_from,
               pool.block,
               rpc
             )
           ) do
      c = &Map.get(claimed, String.downcase(&1), 0)

      {:ok,
       %{
         dollar: amount_map(c.(dollar.address), dollar.decimals),
         token: amount_map(c.(pool.token.address), @token_decimals),
         stock: amount_map(c.(pool.currency.address), pool.currency.decimals)
       }}
    end
  end

  defp splitter_uint(splitter, abi, sig, args, block, rpc),
    do: chain(Rpc.call_uint(splitter, LabAbi.encode(abi, sig, args), block, rpc))

  defp amount_map(atomic, decimals),
    do: %{atomic: atomic, decimals: decimals, shown: Rpc.format_units(atomic, decimals)}

  defp amount(:stake, _, %{balance: %{atomic: 0}}), do: unavailable(:nothing_to_stake)
  defp amount(:stake, _, wallet), do: {:ok, wallet.balance.atomic}

  defp amount(:unstake, amount, wallet),
    do:
      if(amount <= wallet.staked.atomic,
        do: {:ok, amount},
        else: unavailable(:amount_above_stake)
      )

  defp amount(:convert, value, _), do: {:ok, value}
  defp amount(_, _, _), do: {:ok, nil}

  defp parsed(value, decimals \\ @token_decimals)

  defp parsed(value, decimals) when is_binary(value) do
    case Amounts.parse_units(value, decimals) do
      {:ok, amount} when amount in 1..@uint128_max -> {:ok, amount}
      {:ok, 0} -> unavailable(:amount_required)
      {:ok, _} -> unavailable(:amount_too_large)
      {:error, reason} -> unavailable(reason)
    end
  end

  defp parsed(_, _), do: unavailable(:amount_required)

  defp settle_lane?(%{kind: :stocks} = pool), do: pool.fees.stakers.accrued_atomic > 0
  defp settle_lane?(_), do: false

  defp conversion(:convert, value, floor, pool, config, contracts) when is_boolean(floor) do
    v = venue(pool)
    rpc = v.lab.rpc_opts(config)

    with {:ok, stock} <- parsed(value, pool.currency.decimals),
         true <- stock <= pool.fees.regent.accrued_atomic || unavailable(:amount_above_share),
         {:ok, route} <- route(contracts, pool, rpc),
         do: conversion_floor(floor, stock, v, config, route, pool, rpc)
  end

  defp conversion(:convert, _, _, _, _, _), do: unavailable(:unknown_action)
  defp conversion(_, amount, _, _, _, _), do: {:ok, amount}

  defp conversion_floor(false, stock, _, _, _, _, _),
    do: {:ok, %{stock: stock, worth: nil, least: 0}}

  defp conversion_floor(true, stock, v, config, route, pool, rpc) do
    with {:ok, worth} <- quote_route(v, config, route, pool, stock, rpc),
         do: {:ok, %{stock: stock, worth: worth, least: div(worth * @floor_bps, @bps)}}
  end

  defp route(contracts, pool, rpc) do
    data =
      LabAbi.encode(contracts.abis["launchpad"], "stockAdmission(address)", [
        pool.currency.address
      ])

    with {:ok, [_, _, route]} <-
           chain(Rpc.call_words(contracts.launchpad, data, pool.block, 3, rpc)) do
      case Abi.word_address(route) do
        {:ok, addr} -> {:ok, addr}
        :error -> unavailable(:no_route)
      end
    end
  end

  defp quote_route(v, config, route, pool, stock, rpc) do
    data =
      LabAbi.encode(
        v.lab.abi!(config, v.route),
        "quoteExactIn(address,address,uint256)",
        [pool.currency.address, pool.fees.splitter.dollar.address, stock]
      )

    case Rpc.call_uint(route, data, pool.block, rpc) do
      {:ok, worth} -> {:ok, worth}
      {:error, reason} when reason in @transient -> unavailable(:chain_unavailable)
    end
  end

  defp pool(%{chain: :base, auction: auction}),
    do: auction |> Pool.read(history?: false) |> pooled()

  defp pool(%{chain: :robinhood, auction: auction}),
    do: auction |> RobinhoodPool.read(history?: false) |> pooled()

  defp pooled({:ok, pool}), do: {:ok, pool}
  defp pooled({:error, reason}) when reason in @unreadable, do: unavailable(:chain_unavailable)
  defp pooled({:error, _}), do: unavailable(:stake_unavailable)

  defp lab(v) do
    case v.lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:stake_unavailable)
    end
  end

  defp contracts(%{kind: :agent} = pool, v, config),
    do:
      {:ok,
       %{
         hook: pool.hook,
         locker: pool.locker,
         abis: %{"hook" => v.lab.abi!(config, :hook), "locker" => v.lab.abi!(config, :lp_locker)}
       }}

  defp contracts(%{kind: :stocks, version: version}, v, config) do
    case v.lab.contracts(config, version) do
      {:ok, contracts} -> {:ok, contracts}
      {:error, _} -> unavailable(:stake_unavailable)
    end
  end

  defp build(kind, pool, config, contracts, wallet, amount) do
    v = venue(pool)

    %{
      kind: kind,
      chain: Client.chain(config),
      block: pool.block.number,
      position: wallet,
      steps: reviewed_steps(kind, pool, {v, config, contracts}, wallet, amount),
      facts: facts(kind, pool, wallet, amount),
      context: %{
        venue: v,
        splitter: pool.fees.splitter.address,
        hook: contracts.hook,
        locker: contracts.locker,
        token: pool.token.address,
        token_symbol: pool.token.symbol,
        currency: pool.currency.address,
        currency_symbol: pool.currency.symbol,
        currency_decimals: pool.currency.decimals,
        dollar: pool.fees.splitter.dollar.address,
        dollar_symbol: pool.fees.splitter.dollar.symbol,
        dollar_decimals: pool.fees.splitter.dollar.decimals,
        launchpad: contracts[:launchpad],
        amount_atomic: if(is_map(amount), do: amount.stock, else: amount)
      }
    }
  end

  defp facts(:stake, pool, wallet, amount),
    do: [
      ["You stake", "#{units(amount, @token_decimals)} #{pool.token.symbol}"],
      [
        "Your stake after",
        "#{units(wallet.staked.atomic + amount, @token_decimals)} #{pool.token.symbol}"
      ]
    ]

  defp facts(:unstake, pool, wallet, amount),
    do: [
      ["You unstake", "#{units(amount, @token_decimals)} #{pool.token.symbol}"],
      [
        "Your stake after",
        "#{units(wallet.staked.atomic - amount, @token_decimals)} #{pool.token.symbol}"
      ]
    ]

  defp facts(:claim, pool, wallet, amount),
    do:
      [
        [pool.fees.splitter.dollar.symbol, wallet.claimable.dollar.shown],
        [pool.token.symbol, wallet.claimable.token.shown],
        [pool.currency.symbol, wallet.claimable.stock.shown]
      ] ++ facts(:settle, pool, wallet, amount)

  defp facts(:settle, pool, _, _) do
    lane =
      if settle_lane?(pool),
        do: [["Waiting in the pool", "#{pool.fees.stakers.accrued} #{pool.currency.symbol}"]],
        else: []

    lane ++
      Enum.map(pool.positions, fn pos ->
        copy =
          case pos.uncollected do
            nil ->
              "Not readable right now"

            %{token_amount: t, currency_amount: c} ->
              "#{t} #{pool.token.symbol} · #{c} #{pool.currency.symbol}"
          end

        [pos.label <> " position", copy]
      end)
  end

  defp facts(:release, pool, _, _),
    do: [
      ["Paid to the creator", pool.vesting.creator],
      ["Ready to release", "#{pool.vesting.releasable} #{pool.token.symbol}"],
      ["Released so far", "#{pool.vesting.released} #{pool.token.symbol}"]
    ]

  defp facts(:convert, pool, _, %{stock: stock, worth: nil}),
    do: [
      ["Waiting in REGENT's share", "#{pool.fees.regent.accrued} #{pool.currency.symbol}"],
      ["You convert", "#{units(stock, pool.currency.decimals)} #{pool.currency.symbol}"],
      ["Least accepted", "No minimum"]
    ]

  defp facts(:convert, pool, _, %{stock: stock, worth: worth, least: least}) do
    dollar = pool.fees.splitter.dollar

    [
      ["Waiting in REGENT's share", "#{pool.fees.regent.accrued} #{pool.currency.symbol}"],
      ["You convert", "#{units(stock, pool.currency.decimals)} #{pool.currency.symbol}"],
      ["Worth at the Chainlink price", "#{units(worth, dollar.decimals)} #{dollar.symbol}"],
      ["Least accepted", "#{units(least, dollar.decimals)} #{dollar.symbol}"]
    ]
  end

  defp reviewed_steps(:stake, pool, {v, config, _}, wallet, amount) do
    splitter = pool.fees.splitter.address

    approval =
      if wallet.allowance >= amount,
        do: [],
        else: [
          Review.step(
            "token_approval",
            pool.token.address,
            Abi.encode_erc20("approve", [splitter, amount])
          )
        ]

    approval ++
      [Review.step("stake", splitter, splitter_data(v, config, "stake(uint256)", [amount]))]
  end

  defp reviewed_steps(:unstake, pool, {v, config, _}, _, amount),
    do: [
      Review.step(
        "unstake",
        pool.fees.splitter.address,
        splitter_data(v, config, "unstake(uint256)", [amount])
      )
    ]

  defp reviewed_steps(:claim, pool, {v, config, contracts}, wallet, amount),
    do:
      reviewed_steps(:settle, pool, {v, config, contracts}, wallet, amount) ++
        [
          Review.step(
            "claim",
            pool.fees.splitter.address,
            splitter_data(v, config, "claimAll()", [])
          )
        ]

  defp reviewed_steps(:settle, pool, {_, _, contracts}, _, _) do
    lane =
      if settle_lane?(pool),
        do: [
          Review.step(
            "settle",
            contracts.hook,
            LabAbi.encode(contracts.abis["hook"], "settleStakerLane(bytes32)", [pool.pool_id])
          )
        ],
        else: []

    lane ++
      Enum.map(pool.positions, fn pos ->
        Review.step(
          "collect_" <> Atom.to_string(pos.key),
          contracts.locker,
          LabAbi.encode(contracts.abis["locker"], "collect(uint256)", [pos.token_id])
        )
      end)
  end

  defp reviewed_steps(:release, pool, {_, _, contracts}, _, _),
    do: [
      Review.step(
        "release",
        contracts.launchpad,
        LabAbi.encode(contracts.abis["launchpad"], "releaseCreatorVesting(uint256)", [
          pool.launch_id
        ])
      )
    ]

  defp reviewed_steps(:convert, pool, {v, _, contracts}, _, %{stock: stock, least: least}),
    do: [
      Review.step(
        "convert",
        contracts.hook,
        LabAbi.encode(contracts.abis["hook"], v.convert, [pool.pool_id, stock, least])
      )
    ]

  defp splitter_data(v, config, sig, args),
    do: LabAbi.encode(v.lab.abi!(config, :splitter), sig, args)

  @spec result(map(), String.t(), [map()]) :: map() | nil
  def result(_context, "token_approval", _logs), do: nil
  def result(context, name, logs), do: moved(String.to_existing_atom(name), context, logs)

  @spec results(map(), [String.t()], [map()]) :: [map() | nil]
  def results(context, names, logs) do
    deposits = emitted(logs, context.locker, context.venue.abi.fees_deposited_signature())
    collects = Enum.filter(names, &String.starts_with?(&1, "collect_"))
    deposits = if length(deposits) == length(collects), do: deposits, else: []

    {results, _} =
      Enum.map_reduce(names, deposits, fn
        "collect_" <> _, [deposit | left] -> {collected(context, deposit), left}
        "collect_" <> _, [] -> {nil, []}
        name, left -> {result(context, name, logs), left}
      end)

    results
  end

  defp moved(step, context, _logs) when step in [:stake, :unstake],
    do: %{
      "kind" => Atom.to_string(step),
      "amount_units" => units(context.amount_atomic, @token_decimals),
      "token_symbol" => context.token_symbol
    }

  defp moved(:claim, context, logs) do
    per_token =
      logs
      |> emitted(context.splitter, context.venue.abi.claimed_signature())
      |> Enum.reduce(%{}, fn {[_account, token], [amount]}, sums ->
        Map.update(sums, token, amount, &(&1 + amount))
      end)

    c = &Map.get(per_token, String.downcase(&1), 0)

    %{
      "kind" => "claim",
      "paid" => per_token != %{},
      "dollar_units" => units(c.(context.dollar), context.dollar_decimals),
      "token_units" => units(c.(context.token), @token_decimals),
      "stock_units" => units(c.(context.currency), context.currency_decimals),
      "dollar_symbol" => context.dollar_symbol,
      "token_symbol" => context.token_symbol,
      "currency_symbol" => context.currency_symbol
    }
  end

  defp moved(:settle, context, logs) do
    [{_, [amount]}] =
      emitted(logs, context.hook, context.venue.abi.staker_lane_settled_signature())

    %{
      "kind" => "settle",
      "settled_units" => units(amount, context.currency_decimals),
      "currency_symbol" => context.currency_symbol
    }
  end

  defp moved(:release, context, logs) do
    amount =
      logs
      |> emitted(context.launchpad, context.venue.abi.creator_vesting_released_signature())
      |> Enum.reduce(0, fn {_, [amt]}, sum -> sum + amt end)

    %{
      "kind" => "release",
      "token_units" => units(amount, @token_decimals),
      "token_symbol" => context.token_symbol
    }
  end

  defp moved(step, context, logs)
       when step in [:collect_full_range, :collect_stock_only, :collect_new_only] do
    [deposit] = emitted(logs, context.locker, context.venue.abi.fees_deposited_signature())
    collected(context, deposit)
  end

  defp moved(:convert, context, logs) do
    [{_, [converted, deposited]}] = emitted(logs, context.hook, context.venue.converted)

    %{
      "kind" => "convert",
      "converted_units" => units(converted, context.currency_decimals),
      "currency_symbol" => context.currency_symbol,
      "dollar_units" => units(deposited, context.dollar_decimals),
      "dollar_symbol" => context.dollar_symbol
    }
  end

  defp collected(context, {_, [currency0, _, amount0, amount1]}) do
    {:ok, currency0} = Abi.word_address(currency0)

    {token, currency} =
      if Address.equal?(currency0, context.token),
        do: {amount0, amount1},
        else: {amount1, amount0}

    %{
      "kind" => "collect",
      "token_units" => units(token, @token_decimals),
      "currency_units" => units(currency, context.currency_decimals),
      "token_symbol" => context.token_symbol,
      "currency_symbol" => context.currency_symbol
    }
  end

  defp emitted(logs, emitter, signature) do
    topic = LabAbi.topic(signature)

    logs
    |> Enum.filter(fn log ->
      Address.equal?(log["address"], emitter) and String.downcase(hd(log["topics"])) == topic
    end)
    |> Enum.map(fn log ->
      indexed = log["topics"] |> tl() |> Enum.map(&topic_value/1)
      %{"data" => "0x" <> hex} = log
      {indexed, for(<<w::binary-size(64) <- hex>>, do: String.to_integer(w, 16))}
    end)
  end

  defp topic_value("0x" <> hex) do
    case Abi.word_address(String.to_integer(hex, 16)) do
      {:ok, addr} -> addr
      :error -> "0x" <> String.downcase(hex)
    end
  end

  defp units(amount, decimals), do: Rpc.format_units(amount, decimals)
end
