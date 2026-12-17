defmodule RegentsWeb.Autolaunch.TokenDetails do
  @moduledoc false
  alias Regents.Autolaunch.Stocks.{Amounts, FeeSchedule}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, LaunchTrust}

  @bps 10_000
  @revstake_regent_bps 100
  @lane_names %{
    creator: "Paid to the creator",
    regent: "Converted for REGENT stakers",
    stakers: "Sent to stakers"
  }

  def paid_assets(%{kind: :stocks}), do: [:token, :stock]
  def paid_assets(%{kind: :agent}), do: [:token, :stock, :dollar]

  def text(%{pool: pool} = d, wallet, pos) do
    [
      head(d),
      token(d),
      supply(d),
      staking(d),
      trade_fees(pool),
      liquidity(pool),
      settlements(pool),
      treasury(d),
      yours(pool, wallet, pos)
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp head(%{pool: pool} = d),
    do: [
      "#{d.name} (#{d.symbol}) on Autolaunch",
      "Page: #{d.url}",
      "Kind: #{kind_name(pool)}",
      "Network: #{if pool[:chain] == :robinhood, do: "Robinhood Chain", else: "Base"}",
      "Read from the chain at block #{grouped(pool.block.number)}.",
      ""
    ]

  defp token(%{pool: p} = d),
    do: [
      "## Token",
      "- Token address: #{p.token.address}",
      "- Trades against: #{p.currency.symbol} #{p.currency.address} (#{p.currency.decimals} decimal places)",
      "- Latest recorded price: " <> price_now(d.price, p),
      p[:graduation_price] && "- Price when the pool opened: " <> price(p.graduation_price, p),
      d.supply && "- Total supply: #{whole(d.supply)} #{p.token.symbol}",
      d[:raised] && "- Raised in its auction: #{d.raised} #{p.currency.symbol}",
      p[:unsold] &&
        "- Unsold tokens: #{p.unsold.amount} #{p.token.symbol}, #{unsold(p.unsold)} #{p.unsold.address}",
      ""
    ]

  defp supply(%{auction: a} = d) do
    %{name: name, rows: rows, explained_at: path} = LaunchTrust.supply_rows(a)

    [
      "## Supply",
      Enum.map(rows, fn {l, amt, after_a} -> "- #{l}: #{amt}; #{after_a}" end),
      "- How every #{name} token is split: #{URI.merge(d.url, path)}",
      ""
    ]
  end

  defp staking(%{pool: p} = d) do
    sp = p.fees.splitter

    [
      "## Staking",
      "- Staking contract: #{sp.address}",
      "- Staked by everyone: #{sp.total_staked} #{p.token.symbol}" <>
        of_supply(sp.total_staked_atomic, d.supply, p),
      "- Pays rewards in: " <> Enum.map_join(paid_assets(p), ", ", &asset(p, &1).symbol),
      "- How rewards are split: " <> split_rule(p),
      "- Trading fees charged, last 24 hours: " <> fee_total(d.fees && d.fees.day, p),
      "- Trading fees charged, all time: " <> fee_total(d.fees && d.fees.all_time, p),
      "- Tokens are not locked: unstake any time after the block you staked in. Claiming opens from that block too, and staking more starts the wait again.",
      "- Claim rewards first moves the trading fees still waiting in the pool into the staking contract, then sends every reward it has counted for you: in one wallet request when your wallet can send calls together, otherwise one step at a time. Settle contract does only the first part; anyone can press it.",
      ""
    ]
  end

  defp trade_fees(%{kind: :agent} = p),
    do: [
      "## Fees on each trade",
      "- Stakers: #{bps_percent(p.fees.lane_bps)} of every trade, paid into the staking contract with the trade itself, in #{p.currency.symbol} or #{p.token.symbol} depending on the side. Sent so far: #{p.fees.per_lane.currency} #{p.currency.symbol} and #{p.fees.per_lane.token} #{p.token.symbol} over #{p.fees.swaps} trades.",
      "- Regent: #{bps_percent(@revstake_regent_bps)} of every trade: REGENT goes directly to REGENT staking, #{p.token.symbol} to the Regent Safe. Not part of #{p.token.symbol} staking rewards.",
      "- Uniswap pool fee: #{p.lp_fee}, earned by the Uniswap Liquidity Pool and sent to stakers when collected.",
      "- Pool fee contract: #{p.hook}",
      ""
    ]

  defp trade_fees(%{kind: :stocks} = p) do
    lane = &FeeSchedule.lane(p.chain, p.version, &1)
    %{stakers: st, regent: reg} = p.fees

    [
      "## Fees on each trade",
      "- Stakers: #{lane.(:stakers).rate} of the #{p.currency.symbol} amount of every trade, before fees. Waiting in the pool now: #{st.accrued} #{p.currency.symbol}. Sent to the staking contract so far: #{st.settled_currency} #{p.currency.symbol}.",
      "- REGENT stakers: #{lane.(:regent).rate} of the #{p.currency.symbol} amount, before fees. Waiting in the pool: #{reg.accrued} #{p.currency.symbol}; swapped so far: #{reg.settled_currency} #{p.currency.symbol}; " <>
        regent_paid(p) <> " Not part of #{p.token.symbol} staking rewards.",
      creator_lane(p),
      "- Uniswap pool fee: #{lane.(:pool).rate}, earned by the Uniswap Liquidity Pool and sent to stakers when collected.",
      "- Pool fee contract: #{p.hook}",
      ""
    ]
  end

  defp regent_paid(%{chain: :base} = p),
    do: "paid into REGENT staking on Base: #{p.fees.regent.settled_usdc} USDC."

  defp regent_paid(p),
    do:
      "sent on as USDG: #{p.fees.regent.settled_usdc} USDG, held on Robinhood Chain until the transfer to Base is set up."

  defp creator_lane(%{version: v} = p) when v in [:v2, :v3] do
    c = p.fees.creator
    rate = FeeSchedule.lane(p.chain, v, :creator).rate

    [
      "- Creator: #{rate} of the #{p.currency.symbol} amount, before fees, paid to the wallet that launched it. Waiting: #{c.accrued} #{p.currency.symbol}; paid so far: #{c.settled_currency} #{p.currency.symbol}.",
      p.vesting &&
        "- Creator's #{p.token.symbol}: #{p.vesting.released} released so far, #{p.vesting.releasable} ready to release to #{p.vesting.creator}" <>
          creator_period(p.vesting) <> "."
    ]
  end

  defp creator_lane(_), do: nil

  defp creator_period(%{starts_at: s, ends_at: e}),
    do: "; released steadily from #{date(s)} to #{date(e)}"

  defp creator_period(_), do: ""

  defp liquidity(p),
    do: [
      "## Uniswap Liquidity Pool",
      "- Pool id: #{p.pool_id}",
      "- Pool manager: #{p.pool_manager}",
      p[:uniswap_url] && "- Uniswap: #{p.uniswap_url}",
      p.current &&
        "- Current tick #{p.current.tick}, current liquidity #{grouped(p.current.liquidity)}",
      "- Locked forever: the launch's locker holds every position and can never take it out. It is not a price floor.",
      "- Uniswap shows the pool as it is now. Trades move the amounts on each side and other people can add their own liquidity, so Uniswap's numbers can differ from what was deposited at opening.",
      Enum.map(p.positions, &position(&1, p)),
      ""
    ]

  defp position(pos, p),
    do: [
      "- #{pos.label} position ##{pos.token_id}",
      "  - Placed at opening: #{pos.token_amount} #{p.token.symbol} and #{pos.currency_amount} #{p.currency.symbol}",
      pos.holds &&
        "  - Holds now: #{pos.holds.token_amount} #{p.token.symbol} and #{pos.holds.currency_amount} #{p.currency.symbol}; " <>
          if(pos.holds.in_range?,
            do: "earning fees now (the price is inside its range)",
            else: "not earning fees now (the price is outside its range)"
          ),
      "  - Fees waiting to collect: " <> uncollected(pos.uncollected, p),
      "  - " <>
        if(pos.locked?,
          do: "Locked by the launch's locker",
          else: "Not held by the launch's locker; owner #{pos.owner}"
        )
    ]

  defp settlements(%{kind: :stocks, fees: %{settlements: [_ | _] = ss}} = p),
    do: [
      "## Settlements so far",
      Enum.map(ss, fn s ->
        "- #{@lane_names[s.lane]}: #{s.currency} #{p.currency.symbol}" <>
          if(s.usdc, do: ", #{s.usdc} USDC deposited", else: "") <>
          " at block #{grouped(s.block)}, transaction #{s.transaction_hash}"
      end),
      ""
    ]

  defp settlements(_), do: nil

  defp treasury(%{pool: %{kind: :agent} = p} = d) do
    v = p.treasury_vesting

    [
      "## Treasury",
      "- Vesting escrow: #{v.address}, #{vesting_state(v)}",
      "- Sent to the treasury: #{units(v.released, v)} #{p.token.symbol}; ready to send: #{units(v.releasable, v)}; still locked: #{units(v.locked, v)}",
      security(d.treasury),
      ""
    ]
  end

  defp treasury(_), do: nil

  defp vesting_state(%{state: :graduated} = v),
    do: "vesting in a straight line from #{date(v.starts_at)} to #{date(v.ends_at)}"

  defp vesting_state(%{state: :pending}), do: "vesting starts when the auction graduates"
  defp vesting_state(%{state: :failed}), do: "nothing vests: the launch did not graduate"

  defp security(:unverified),
    do: "- Treasury security: not available on this local network; custody is unverified here."

  defp security(nil),
    do: "- Treasury security: no current treasury report; custody is unverified."

  defp security(v),
    do:
      "- Treasury security: immutable recipient #{v.address}, #{AutolaunchHelpers.display_action(v.classification)}, #{verification(v)}"

  defp verification(%{verification_state: "verified", source_block_number: b}),
    do: "verified at Base block #{grouped(b)}"

  defp verification(_), do: "not verified"
  defp yours(_, nil, _), do: nil
  defp yours(_, _, nil), do: nil

  defp yours(p, w, %{} = pos),
    do: [
      "## Your wallet",
      "- Wallet: #{w}",
      "- In your wallet: #{pos.balance.shown} #{p.token.symbol}",
      "- Your stake: #{pos.staked.shown} #{p.token.symbol}",
      Enum.map(
        [:token, :stock, :dollar],
        &"- #{asset(p, &1).symbol}: #{pos.claimable[&1].shown} to claim now, #{pos.claimed[&1].shown} claimed so far"
      )
    ]

  defp yours(_, w, :unread),
    do: ["## Your wallet", "- Wallet: #{w}", "- Its figures could not be read just now."]

  defp asset(p, :token), do: p.token
  defp asset(p, :stock), do: p.currency
  defp asset(p, :dollar), do: p.fees.splitter.dollar

  defp kind_name(%{kind: :agent}),
    do: "Revstake (stakers share the revenue the launch sends and its trading fees)"

  defp kind_name(%{kind: :stocks}),
    do: "Memestock (a memecoin paired with an onchain stock; stakers earn the stock)"

  defp split_rule(%{kind: :stocks} = p),
    do:
      "Regent keeps #{bps_percent(p.fees.splitter.skim_bps)}; the rest is split by stake between everyone staked when it arrives. With nobody staking, all of it goes to Regent."

  defp split_rule(%{kind: :agent} = p),
    do:
      "Regent keeps #{bps_percent(p.fees.splitter.skim_bps)}; stakers get the rest in line with the share of the whole supply that is staked, and the part for unstaked #{p.token.symbol} goes to the token's treasury."

  defp of_supply(_, nil, _), do: ""

  defp of_supply(staked, supply, p) do
    whole = supply |> Decimal.mult(Integer.pow(10, p.token.decimals)) |> Decimal.to_integer()
    if whole > 0, do: " (#{percent(Decimal.div(staked, whole))} of #{whole(supply)})", else: ""
  end

  defp fee_total(nil, _), do: "still being counted"
  defp fee_total(a, p), do: "#{a.currency} #{p.currency.symbol} and #{a.token} #{p.token.symbol}"
  defp price(nil, _), do: "not readable right now"

  defp price(%{value: v}, p),
    do: "#{Regents.Autolaunch.Pool.cut(v)} #{p.currency.symbol} per #{p.token.symbol}"

  defp price_now(nil, _), do: "not readable right now"
  defp price_now(v, p), do: "#{v} #{p.currency.symbol} per #{p.token.symbol}"
  defp uncollected(nil, _), do: "not readable right now"

  defp uncollected(f, p),
    do: "#{f.token_amount} #{p.token.symbol} and #{f.currency_amount} #{p.currency.symbol}"

  defp unsold(%{disposition: :retired}), do: "retired forever at"
  defp unsold(%{disposition: :escrow}), do: "held by the launch's vesting escrow at"
  defp units(a, %{decimals: d}), do: Regents.Autolaunch.Chain.Rpc.format_units(a, d)
  defp date(unix), do: unix |> DateTime.from_unix!() |> Calendar.strftime("%-d %b %Y")

  defp whole(s),
    do: s |> Decimal.round(0, :down) |> Decimal.to_string(:normal) |> Amounts.grouped()

  defp grouped(n), do: Amounts.grouped(Integer.to_string(n))
  defp bps_percent(bps), do: percent(Decimal.div(bps, @bps))

  defp percent(f),
    do:
      f
      |> Decimal.mult(100)
      |> Decimal.round(4)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
      |> Kernel.<>("%")
end
