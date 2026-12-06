defmodule Regents.Autolaunch.Earn.Steps do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Rpc}
  alias Regents.Autolaunch.Earn.{Catalog, Chain, States}

  @weth_base "0x4200000000000000000000000000000000000006"
  @aave_pool_base "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @aave_variable_rate_mode 2

  def prepare(%{product: id, kind: kind} = request, signer) do
    from_eth? = request[:from_native_eth] == true

    with {:ok, product} <- Catalog.product(id),
         :ok <- validate_native_eth(kind, product, from_eth?),
         {:ok, asked} <- asked(kind, request),
         {:ok, lab} <- Catalog.lab(product),
         {:ok, terms, holding} <- Chain.read(product, lab, signer),
         {:ok, holding} <- maybe_read_native_eth(holding, from_eth?, terms.block, product, lab) do
      {:ok,
       kind
       |> built(asked, product, terms, holding, from_eth?)
       |> Map.merge(%{
         kind: kind,
         product: product,
         chain: Client.chain(lab),
         terms: terms,
         holding: holding,
         from_native_eth: from_eth?
       })}
    end
  end

  def prepare_rebalance(%{from_product: from_id, to_product: to_id} = request, signer)
      when is_binary(from_id) and is_binary(to_id) and is_binary(signer) do
    with true <- from_id != to_id or {:error, :rebalance_asset_mismatch},
         {:ok, from_p} <- Catalog.product(from_id),
         {:ok, to_p} <- Catalog.product(to_id),
         true <- same_market_asset?(from_p, to_p) or {:error, :rebalance_asset_mismatch},
         {:ok, asked} <- asked(:withdraw, request),
         {:ok, lab} <- Catalog.lab(from_p),
         {:ok, from_terms, from_hold} <- Chain.read(from_p, lab, signer),
         {:ok, to_terms, to_hold} <- Chain.read(to_p, lab, signer) do
      units = States.withdrawn(asked, from_hold.balance)
      blocked = rebalance_blocked(from_terms, from_hold, to_terms, asked, units)
      steps = rebalance_steps(from_p, to_p, units, from_hold, to_hold)

      {:ok,
       %{
         kind: :rebalance,
         from_product: from_p,
         to_product: to_p,
         from_terms: from_terms,
         to_terms: to_terms,
         from_holding: from_hold,
         to_holding: to_hold,
         units: units,
         everything: asked == :everything,
         approved: to_hold.allowance >= units,
         blocked: blocked,
         chain: Client.chain(lab),
         steps: steps
       }}
    end
  end

  def prepare_rebalance(_, _), do: {:error, :invalid_request}

  def prepare_aave_repay(%{asset: asset_ref, amount: units}, signer)
      when is_binary(asset_ref) and is_integer(units) and units > 0 and is_binary(signer) do
    with {:ok, product} <- find_base_aave_product(asset_ref),
         {:ok, lab} <- Catalog.lab(product),
         {:ok, blk, opts} <- Chain.latest(product, lab),
         reads = [
           {product.asset_address, Call.encode("balanceOf(address)", [signer])},
           {product.asset_address,
            Call.encode("allowance(address,address)", [signer, @aave_pool_base])}
         ],
         {:ok, [bal, allow]} <- DefiCodec.amounts(reads, blk, opts) do
      blocked = if bal < units, do: :not_enough_usdc

      steps = [
        DefiCodec.approve_step("repay_approval", product.asset_address, @aave_pool_base, units),
        DefiCodec.call_step("repay", @aave_pool_base, "repay(address,uint256,uint256,address)", [
          product.asset_address,
          units,
          @aave_variable_rate_mode,
          signer
        ])
      ]

      {:ok,
       %{
         kind: :aave_repay,
         product: product,
         pool: @aave_pool_base,
         signer: signer,
         units: units,
         approved: allow >= units,
         blocked: blocked,
         wallet_balance: bal,
         allowance: allow,
         formatted_amount: Rpc.format_units(units, product.decimals),
         block: blk,
         chain: Client.chain(lab),
         steps: steps
       }}
    end
  end

  def prepare_aave_repay(_, _), do: {:error, :invalid_amount}

  defp validate_native_eth(_kind, _product, false), do: :ok

  defp validate_native_eth(:deposit, %{chain_id: 8453, asset: "WETH"}, true), do: :ok
  defp validate_native_eth(_, _, true), do: {:error, :native_eth_unsupported}

  defp maybe_read_native_eth(holding, false, _blk, _product, _lab), do: {:ok, holding}

  defp maybe_read_native_eth(holding, true, blk, product, lab) do
    opts = Catalog.rpc_opts(product, lab)

    with {:ok, [eth_bal]} <-
           DefiCodec.amounts([DefiCodec.eth_balance_call(holding.wallet)], blk, opts) do
      {:ok, Map.put(holding, :native_eth, eth_bal)}
    end
  end

  defp same_market_asset?(a, b) do
    a.chain_id == b.chain_id and
      String.downcase(a.asset_address) == String.downcase(b.asset_address)
  end

  defp find_base_aave_product(ref) do
    target = ref |> String.trim() |> String.downcase()

    Catalog.products()
    |> Enum.find(fn p ->
      p.chain_id == 8453 and Catalog.kind(p) == :aave_v3 and
        (String.downcase(p.asset) == target or String.downcase(p.asset_address) == target or
           String.downcase(p.id) == target)
    end)
    |> case do
      nil -> {:error, :unknown_product}
      product -> {:ok, product}
    end
  end

  defp rebalance_blocked(from_terms, from_hold, to_terms, asked, units) do
    with :ok <-
           States.blocked(%{
             kind: :withdraw,
             status: from_terms.status,
             position: from_hold.position,
             withdrawal: asked,
             liquidity: from_terms.available
           }),
         :ok <-
           States.blocked(%{
             kind: :deposit,
             status: to_terms.status,
             units: units,
             funds: units,
             capacity: to_terms.capacity
           }) do
      nil
    else
      {:blocked, reason} -> reason
    end
  end

  defp rebalance_steps(from_p, to_p, units, from_hold, _to_hold) do
    withdraw_amt = if units > 0, do: {:amount, units}, else: {:amount, 1}

    [
      withdraw_call(Catalog.kind(from_p), from_p, withdraw_amt, from_hold),
      DefiCodec.approve_step("rebalance_approval", to_p.asset_address, to_p.pool, units),
      deposit_call(Catalog.kind(to_p), to_p, units, from_hold.wallet)
    ]
  end

  defp asked(:deposit, %{amount: units} = req) when is_integer(units) and units > 0,
    do: if(req[:everything] == true, do: {:error, :invalid_amount}, else: {:ok, units})

  defp asked(:withdraw, %{everything: true} = req),
    do:
      if(is_nil(req[:amount]),
        do: {:ok, States.withdrawal(:everything)},
        else: {:error, :invalid_amount}
      )

  defp asked(:withdraw, %{amount: units}) when is_integer(units) and units > 0,
    do: {:ok, States.withdrawal(units)}

  defp asked(_, _), do: {:error, :invalid_amount}

  defp built(:deposit, units, product, terms, holding, from_eth?) do
    funds = if from_eth?, do: Map.get(holding, :native_eth, 0), else: holding.usdc

    blocked =
      States.blocked(%{
        kind: :deposit,
        status: terms.status,
        units: units,
        funds: funds,
        capacity: terms.capacity
      })

    wrap_steps =
      if from_eth?,
        do: [DefiCodec.call_step("wrap_eth", @weth_base, "deposit()", [], units)],
        else: []

    %{
      withdrawal: nil,
      units: units,
      approved: States.readiness(units, holding.allowance) == :approved,
      blocked: reason(blocked),
      steps:
        wrap_steps ++
          [
            approval_step(product, units),
            deposit_call(Catalog.kind(product), product, units, holding.wallet)
          ]
    }
  end

  defp built(:withdraw, withdrawal, product, terms, holding, _from_eth?) do
    blocked =
      States.blocked(%{
        kind: :withdraw,
        status: terms.status,
        position: holding.position,
        withdrawal: withdrawal,
        liquidity: terms.available
      })

    %{
      withdrawal: withdrawal,
      units: States.withdrawn(withdrawal, holding.balance),
      approved: true,
      blocked: reason(blocked),
      steps: [withdraw_call(Catalog.kind(product), product, withdrawal, holding)]
    }
  end

  defp approval_step(product, units) do
    name = if product.asset == "USDC", do: "usdc_approval", else: "asset_approval"
    DefiCodec.approve_step(name, product.asset_address, product.pool, units)
  end

  defp deposit_call(kind, p, units, wallet) do
    {sig, args} =
      case kind do
        :aave_v3 ->
          {"supply(address,uint256,address,uint16)", [p.asset_address, units, wallet, 0]}

        :erc4626 ->
          {"deposit(uint256,address)", [units, wallet]}

        :compound_v3 ->
          {"supply(address,uint256)", [p.asset_address, units]}
      end

    DefiCodec.call_step("supply", p.pool, sig, args)
  end

  defp withdraw_call(kind, p, withdrawal, h) do
    {sig, args} =
      case {kind, withdrawal} do
        {:aave_v3, _} ->
          {"withdraw(address,uint256,address)",
           [p.asset_address, States.withdraw_units(withdrawal), h.wallet]}

        {:erc4626, :everything} ->
          {"redeem(uint256,address,address)", [Map.get(h, :shares, 0), h.wallet, h.wallet]}

        {:erc4626, {:amount, units}} ->
          {"withdraw(uint256,address,address)", [units, h.wallet, h.wallet]}

        {:compound_v3, _} ->
          {"withdraw(address,uint256)", [p.asset_address, States.withdraw_units(withdrawal)]}
      end

    DefiCodec.call_step("withdraw", p.pool, sig, args)
  end

  defp reason(:ok), do: nil
  defp reason({:blocked, reason}), do: reason
end
