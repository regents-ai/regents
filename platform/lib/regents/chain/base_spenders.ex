defmodule Regents.Chain.BaseSpenders do
  @moduledoc """
  Canonical Base mainnet (`8453`) DeFi approval spender registry and sentinel thresholds.

  Shared across Wallet X-Ray, Earn vault caps, and any future wallet security or
  approval-auditing surfaces across Regents products.
  """

  @permit2 "0x000000000022d473030f116ddee9f6b43ac78ba3"
  @aave_v3_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @unlimited_threshold Integer.pow(2, 255)
  @uncapped_whole_tokens 1_000_000_000

  @ecosystem_spenders [
    {"Permit2", @permit2},
    {"Uniswap Universal Router", "0x3fc91a3afd70395cd496c647d5a6cc9d4b2b7fad"},
    {"Uniswap Universal Router v4", "0x6ff5693b99212da76ad316178a184ab56d299b43"},
    {"0x AllowanceHolder", "0x0000000000001ff3684f28c67538d4d072c22734"},
    {"0x Exchange Proxy", "0xdef1c0ded9bec7f1a1670819833240f027b25eff"},
    {"1inch Router v6", "0x111111125421ca6dc452d289314280a0f8842a65"},
    {"Odos Router v2", "0x19ceead7105607cd444f5ad10dd51356436095a1"},
    {"CoW VaultRelayer", "0xc92e8bdf79f0507f65a392b0ab4667716bfe0110"},
    {"Li.Fi Diamond", "0x1231deb6f5749ef6ce6943a275a1d3e7486f4eae"},
    {"Relay Router", "0xf5042e6ffac5a625d4e7848e0b01373d8eb9e222"},
    {"Aave V3 Base Pool", @aave_v3_pool}
  ]

  @doc "Canonical Uniswap Permit2 contract address on Base mainnet."
  @spec permit2() :: String.t()
  def permit2, do: @permit2

  @doc "Canonical Aave V3 Pool contract address on Base mainnet."
  @spec aave_v3_pool() :: String.t()
  def aave_v3_pool, do: @aave_v3_pool

  @doc """
  Verified Base mainnet ecosystem approval spenders (`{label, lowercase_address}`),
  covering Permit2, Universal Routers, major DEX aggregators, and Aave V3.
  """
  @spec ecosystem_spenders() :: [{String.t(), String.t()}]
  def ecosystem_spenders, do: @ecosystem_spenders

  @doc "Threshold (`2^255`) at or above which an ERC-20 allowance is treated as effectively unlimited."
  @spec unlimited_threshold() :: pos_integer()
  def unlimited_threshold, do: @unlimited_threshold

  @doc "Returns true when `allowance` is at or above the unlimited threshold (`2^255`)."
  @spec unlimited?(term()) :: boolean()
  def unlimited?(allowance) when is_integer(allowance), do: allowance >= @unlimited_threshold
  def unlimited?(_), do: false

  @doc """
  Returns true when an ERC-4626 / MetaMorpho vault `maxDeposit` value is a sentinel
  representing an uncapped vault (`>= 1,000,000,000` whole tokens scaled by `decimals`).
  """
  @spec uncapped_ceiling?(non_neg_integer(), non_neg_integer()) :: boolean()
  def uncapped_ceiling?(amount, decimals)
      when is_integer(amount) and amount >= 0 and is_integer(decimals) and decimals >= 0 do
    amount >= @uncapped_whole_tokens * Integer.pow(10, decimals)
  end
end
