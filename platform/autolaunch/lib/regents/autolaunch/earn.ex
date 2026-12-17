defmodule Regents.Autolaunch.Earn.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.Earn do
  @moduledoc false
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  def reason(%Ash.Error.Unknown{errors: [%Regents.Autolaunch.Earn.Refused{reason: reason}]}),
    do: reason

  def reason(%Ash.Error.Forbidden{}), do: :earn_unavailable
  def reason(%Ash.Error.Invalid{}), do: :invalid_request

  @tool_opts [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]

  tools do
    tool :earn_products, resource_ref(Regents.Autolaunch.Earn.Product), :products_answer do
      title("Compare live DeFi yield vaults on Base and Robinhood Chain")

      description "List and rank every yield vault Autolaunch aggregates across Base (23 vaults across Aave V3 USDC/WETH/EURC/cbBTC/cbETH/wstETH/weETH, Morpho ERC-4626 Gauntlet/Steakhouse/Clearstar/Moonwell/Spark vaults, Spark Savings sUSDC, Compound III Comet USDC/WETH/AERO, and Fluid fWETH) and Robinhood Chain (Morpho ERC-4626 Steakhouse/Yearn/Galaxy USDG vaults), sorted highest APY first. Each vault is read live onchain (shared for up to ten seconds): id, chain_id, chain_name, protocol, kind (aave_v3, erc4626, compound_v3), market, asset, decimals, exact pool/asset/market_token addresses, rate_now (yearly_percent, base_yearly_percent, reward_yearly_percent, and ray in 10^27), supplied, available liquidity, supply_cap, capacity, status, block, and risks. Every amount is in the asset's smallest units. Reads only."

      annotations(@tool_opts)
    end

    tool :earn_quote, resource_ref(Regents.Autolaunch.Earn.Product), :quote_answer do
      title("Preview an Earn deposit or withdrawal")

      description "Preview a deposit or withdrawal on any Base or Robinhood Chain Earn vault (Aave V3, Morpho ERC-4626, Spark, or Compound III) for one of my person's own wallets, at the latest block, without its wallet calls: amount moved, whether the wallet's token approval already covers a deposit, any onchain blocker (market_inactive, market_paused, market_frozen, not_enough_usdc, over_supply_cap, over_balance, or not_available_now), wallet balance, asset_balance, allowance, and block. Changes nothing."

      annotations(@tool_opts)
    end

    tool :earn_positions, resource_ref(Regents.Autolaunch.Earn.Product), :positions_answer do
      title("Read my Earn balances across Base and Robinhood Chain")

      description "Read my person's live position in every aggregated Base and Robinhood Chain Earn vault (Aave V3, Morpho, Spark, Compound III) for the signed-in wallet at the latest block: balance with accrued interest (position none or held), wallet asset_balance, allowance, and block. Every amount is in the asset's smallest units. Changes nothing."

      annotations(@tool_opts)
    end

    tool :prepare_earn, resource_ref(Regents.Autolaunch.Earn.Product), :prepare_answer do
      title("Prepare non-custodial Earn deposit or withdrawal steps")

      description "Prepare unsigned non-custodial wallet steps (with Regents' ERC-8021 Builder Code appended) for a deposit or withdrawal on any Base or Robinhood Chain Earn vault (Aave V3 supply/withdraw, ERC-4626 deposit/withdraw/redeem for Morpho, Spark, and Fluid, or Compound III Comet supply/withdraw). Pass from_native_eth: true on Base WETH vaults to prepend WETH.deposit() ahead of approve + supply. The site never holds funds; the wallet's own key signs and sends each step. Changes nothing."

      annotations(@tool_opts)
    end

    tool :prepare_earn_rebalance,
         resource_ref(Regents.Autolaunch.Earn.Product),
         :rebalance_answer do
      title("Prepare 1-click Earn vault rebalance steps")

      description "Prepare unsigned non-custodial [withdraw, approve, supply] steps (with Regents' ERC-8021 Builder Code appended) to move yield between two Earn vaults of the same asset on the same chain (for example aave-usdc to morpho-gauntlet-usdc on Base). Checks source liquidity and destination capacity live; executes atomically in one click on EIP-5792 smart wallets or step-by-step on EOAs. Changes nothing."

      annotations(@tool_opts)
    end

    tool :prepare_aave_repay, resource_ref(Regents.Autolaunch.Earn.Product), :aave_repay_answer do
      title("Prepare unsigned Base Aave V3 debt repayment steps")

      description "Prepare unsigned non-custodial [approve, IPool.repay] steps (with Regents' ERC-8021 Builder Code appended) to repay variable-rate Aave V3 debt on Base (USDC, WETH, cbBTC, EURC, cbETH, wstETH, or weETH) and improve Health Factor. Pass signer as a 0x address when calling anonymously. Changes nothing."

      annotations(@tool_opts)
    end
  end

  resources do
    register_resource(Regents.Autolaunch.Earn.Product)
  end

  delegate_interface(Regents.Autolaunch.Earn.Product, [
    {0..2, [:earn_positions, :earn_positions!, :earn_products, :earn_products!]},
    {1..3,
     [
       :can_earn_positions,
       :can_earn_positions?,
       :can_earn_products,
       :can_earn_products?,
       :read_earn_position,
       :read_earn_position!,
       :read_earn_terms,
       :read_earn_terms!
     ]},
    {2..4,
     [
       :can_read_earn_position,
       :can_read_earn_position?,
       :can_read_earn_terms,
       :can_read_earn_terms?,
       :earn_quote,
       :earn_quote!,
       :prepare_aave_repay,
       :prepare_aave_repay!,
       :prepare_earn,
       :prepare_earn!,
       :prepare_earn_rebalance,
       :prepare_earn_rebalance!,
       :prepare_earn_steps,
       :prepare_earn_steps!
     ]},
    {3..5,
     [
       :can_earn_quote,
       :can_earn_quote?,
       :can_prepare_aave_repay,
       :can_prepare_aave_repay?,
       :can_prepare_earn,
       :can_prepare_earn?,
       :can_prepare_earn_rebalance,
       :can_prepare_earn_rebalance?,
       :can_prepare_earn_steps,
       :can_prepare_earn_steps?
     ]}
  ])
end
