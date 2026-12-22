defmodule Regents.Stake.Facts do
  @moduledoc """
  The two Base readings a staking page shows, and the one shape they merge into.

  A protocol reading answers for the contract and a wallet reading answers for
  one account. They are taken at different blocks and neither waits for the
  other, so each carries the block it was read at and the page labels its
  figures with that block. Merging them never rewrites the other's block.

  The protocol reading also carries a stretch of history rather than a single
  moment: the seven days of recorded USDC end at the block it was read at and
  begin at `usdc_received_from_block`, so the window is always the chain's own
  and never the clock's. Beside the circulating supply it carries the four
  holdings that were taken out of it, each with its address and amount, and for
  the Clanker vault the day its lock ends and the day its release completes. The
  treasury is the Safe that owns the contract, and the reading names how many
  of its signers must agree out of how many there are.

  The wallet reading also carries, at its own block, the contract's USDC
  credited to stakers, what of it has been claimed and the treasury's USDC
  residual: the three figures a USDC claim is paid from.

  A figure the reading asked for and could not get holds the atom
  `:unavailable` in place of its value. Every figure has that one shape, whether
  it was read alone, like the seven-day window, or with the rest of a wallet
  reading, so a page writes it out in words and never as a blank or a zero.
  """

  @protocol_keys [
    :chain_id,
    :chain_label,
    :block_number,
    :block_hash,
    :read_at,
    :contract_address,
    :stake_token_address,
    :usdc_address,
    :paused,
    :total_staked_raw,
    :total_staked,
    :remaining_capacity_raw,
    :usdc_received_from_block,
    :usdc_received_7d_raw,
    :usdc_received_7d,
    :usdc_received_lifetime_raw,
    :usdc_received_lifetime,
    :usdc_credited_to_stakers_raw,
    :usdc_credited_to_stakers,
    :revenue_share_denominator,
    :regent_total_supply_raw,
    :regent_total_supply,
    :regent_circulating_supply_raw,
    :regent_circulating_supply,
    :clanker_vault_address,
    :clanker_vault_held_raw,
    :clanker_vault_held,
    :clanker_vault_locked_until,
    :clanker_vault_vested_by,
    :treasury_address,
    :treasury_held_raw,
    :treasury_held,
    :treasury_threshold,
    :treasury_signer_count,
    :animata_redeemer_address,
    :animata_redeemer_held_raw,
    :animata_redeemer_held,
    :reward_inventory_raw,
    :reward_inventory,
    :regent_price_usd,
    :regent_price_read_at,
    :emission_apr_bps,
    :emission_apr_percent
  ]

  @wallet_keys [
    :wallet_block_number,
    :wallet_block_hash,
    :wallet_address,
    :wallet_token_balance_raw,
    :wallet_token_balance,
    :wallet_usdc_balance_raw,
    :wallet_usdc_balance,
    :wallet_stake_allowance_raw,
    :wallet_stake_balance_raw,
    :wallet_stake_balance,
    :wallet_claimable_usdc_raw,
    :wallet_claimable_usdc,
    :wallet_claimable_regent_raw,
    :wallet_claimable_regent,
    :wallet_funded_claimable_regent_raw,
    :wallet_funded_claimable_regent,
    :wallet_usdc_credited_raw,
    :wallet_usdc_claimed_raw,
    :wallet_usdc_residual_raw
  ]

  @max_price_age_seconds 15 * 60
  @max_price_future_skew_seconds 60

  @doc "Maximum age in seconds for a cached REGENT USD price before it is treated as stale."
  def max_price_age_seconds, do: @max_price_age_seconds

  @doc """
  Returns `true` when `reading`'s REGENT USD price is fresh enough to display as live.

  Snapshots that include `:regent_price_read_at` must carry a `%DateTime{}` within
  `max_price_age_seconds()` of `now` (allowing up to 60s of clock skew). Maps
  without `:regent_price_read_at` (pure arithmetic inputs) are treated as current.
  """
  def fresh_price?(reading, now \\ DateTime.utc_now())

  def fresh_price?(%{regent_price_read_at: %DateTime{} = read_at}, %DateTime{} = now) do
    age = DateTime.diff(now, read_at, :second)
    age >= -@max_price_future_skew_seconds and age <= @max_price_age_seconds
  end

  def fresh_price?(%{regent_price_read_at: _missing_or_invalid}, _now), do: false
  def fresh_price?(reading, _now) when is_map(reading), do: true
  def fresh_price?(_reading, _now), do: false

  @doc "USD value of the staked REGENT at a fresh observed price, or nil if missing or stale."
  def locked_value(reading, now \\ DateTime.utc_now())

  def locked_value(%{regent_price_usd: price, total_staked: amount} = reading, %DateTime{} = now) do
    with true <- fresh_price?(reading, now),
         %Decimal{} = price <- nonnegative_decimal(price),
         %Decimal{} = amount <- nonnegative_decimal(amount) do
      Decimal.mult(price, amount)
    else
      _ -> nil
    end
  end

  def locked_value(_, _), do: nil

  @doc "A finite, nonnegative reading; zero is a valid observation."
  def nonnegative_decimal(value) do
    case Decimal.cast(value) do
      {:ok, %Decimal{coef: 0}} ->
        Decimal.new(0)

      {:ok, %Decimal{sign: 1, coef: coef} = number} when is_integer(coef) ->
        number

      _ ->
        nil
    end
  end

  def protocol_keys, do: @protocol_keys

  @doc "A wallet reading that found nothing, which is never a set of zero balances."
  def blank_wallet, do: Map.new(@wallet_keys, &{&1, nil})

  @doc """
  The wallet reading of `wallet` after the call for it failed.

  Every figure is unavailable and the address stays, so the page keeps the
  wallet's own section, writes each figure out as unavailable, and leaves every
  control on it exactly where it was.
  """
  def unavailable_wallet(wallet),
    do: @wallet_keys |> Map.new(&{&1, :unavailable}) |> Map.put(:wallet_address, wallet)

  @doc "One page reading: this protocol reading with this wallet reading beside it."
  def merge(protocol, wallet) when is_map(protocol) and is_map(wallet),
    do: Map.merge(protocol, wallet)

  @doc "This page reading with a newly shared protocol reading in place of its own."
  def adopt_protocol(nil, protocol), do: merge(protocol, blank_wallet())
  def adopt_protocol(reading, protocol) when is_map(reading), do: Map.merge(reading, protocol)
end
