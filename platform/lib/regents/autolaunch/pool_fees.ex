defmodule Regents.Autolaunch.PoolFees do
  @moduledoc false
  import Ecto.Query
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.TokenTrade
  alias Regents.Repo

  @day 86_400

  def totals(pool, token) do
    charged = pool.fees.charged

    %{
      all_time: sum(charged, 0, pool),
      day: with(block when is_integer(block) <- day_start(token), do: sum(charged, block, pool))
    }
  end

  # The day starts at the token's earliest recorded trade in it. With none,
  # every fee since the block its trade index reads next is in the day: the
  # index keeps within five minutes of the chain, and a fee is only charged on a
  # trade.
  defp day_start(token) do
    since = DateTime.add(DateTime.utc_now(), -@day)

    Repo.one(
      from(trade in TokenTrade,
        where: trade.token_id == ^token.id and trade.occurred_at >= ^since,
        select: min(trade.block_number)
      ),
      prefix: "autolaunch_app"
    ) || token.trades_next_block
  end

  defp sum(charged, from_block, pool) do
    {currency, token} =
      for %{block: block} = fee <- charged, block >= from_block, reduce: {0, 0} do
        {currency, token} -> {currency + fee.currency, token + fee.token}
      end

    %{
      currency: Rpc.format_units(currency, pool.currency.decimals),
      token: Rpc.format_units(token, pool.token.decimals)
    }
  end
end
