defmodule Regents.Autolaunch.Stocks.SpotPrices do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Multicall, Rpc}
  alias Regents.Autolaunch.Pool
  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias Regents.Autolaunch.Trade.Catalog

  # Read the marginal token price, independent of the size or impact of a trade.
  # The catalog supplies pool identities only. State and liquidity come from the
  # same block on the selected network, even when multiple batches are needed.
  def read(chain) do
    # Public market data does not require a trading deployment.
    key = if chain == :base, do: :base_read_rpc_url, else: :robinhood_read_rpc_url

    opts = [
      rpc_url: Application.fetch_env!(:regents, key),
      expected_chain_id: Catalog.chain_info(chain).chain_id,
      log_scope: "stock spot prices"
    ]

    with {:ok, block} <- Rpc.latest_block(opts) do
      prices =
        chain
        |> pools()
        |> Enum.chunk_every(32)
        |> Regents.BoundedTask.async_stream(&read_batch(&1, block, opts),
          max_concurrency: 2,
          timeout: 5_000,
          on_timeout: :kill_task
        )
        |> Enum.flat_map(fn
          {:ok, rows} -> rows
          _ -> []
        end)
        |> Enum.group_by(& &1.symbol)
        |> Map.new(fn {symbol, rows} -> {symbol, Enum.max_by(rows, & &1.liquidity)} end)

      {:ok, %{block: block, prices: prices}}
    end
  end

  defp pools(chain) do
    network = Atom.to_string(chain)
    stable = if chain == :base, do: Catalog.usdc_address(), else: Catalog.usdg().address

    for %{"chain" => ^network, "token_address" => token} = stock <- UpcomingCatalog.stocks(),
        is_binary(token),
        %{"quote_address" => ^stable} = pool <- stock["pools"] do
      %{
        symbol: stock["symbol"],
        decimals: stock["decimals"],
        token0?: String.downcase(token) < stable,
        pool: pool
      }
    end
  end

  defp read_batch(pools, block, opts) do
    calls = Enum.flat_map(pools, &calls(&1.pool))

    case Multicall.read(calls, block, opts) do
      {:ok, answers} ->
        # V4 packs its tick and fees above the low 160 bits. V3 returns
        # sqrtPriceX96 as the first ABI word. Both quote tokens use 6 decimals.
        for {row, [<<_::96, sqrt::160, _::binary>>, <<liq::256>>]} <-
              Enum.zip(pools, Enum.chunk_every(answers, 2)),
            sqrt > 0,
            liq > 0 do
          {num, den} = Pool.price_ratio(sqrt, row.token0?, row.decimals, 6)

          %{
            symbol: row.symbol,
            liquidity: liq,
            price: Decimal.div(Decimal.new(num), Decimal.new(den)),
            venue: row.pool["venue"],
            pool: row.pool["identifier"]
          }
        end

      {:error, _} ->
        []
    end
  end

  defp calls(%{"kind" => "v4", "manager" => manager, "identifier" => id}),
    do: Pool.state_calls(manager, id)

  defp calls(%{"kind" => "contract", "identifier" => address}),
    do: [{address, Call.encode("slot0()", [])}, {address, Call.encode("liquidity()", [])}]
end
