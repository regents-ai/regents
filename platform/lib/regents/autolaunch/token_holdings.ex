defmodule Regents.Autolaunch.TokenHoldings do
  @moduledoc false
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.{Lab, LabAbi, LabRpc, Pool, Token}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.StakeActions

  @token_decimals 18
  @type claimable :: %{amount: String.t(), symbol: String.t()}
  @type holding :: %{
          name: String.t(),
          symbol: String.t(),
          chain: :base | :robinhood,
          held: String.t(),
          staked: String.t(),
          claimable: [claimable()],
          unit: String.t(),
          address: String.t(),
          token: Token.t() | nil
        }

  def read_wallet(%kind{} = actor, wallet)
      when kind in [Human, Regents.Account.Actors.Agent] and is_binary(wallet) do
    with {:ok, tokens} <- Regents.Autolaunch.list_tokens(actor: actor),
         {:ok, base} <- base_holdings(tokens, wallet),
         {:ok, robinhood} <- robinhood_holdings(wallet) do
      {:ok, base ++ robinhood}
    else
      _error -> {:error, :unavailable}
    end
  end

  defp base_holdings(tokens, wallet) do
    if Lab.configured?() do
      with {:ok, config} <- Lab.current(),
           opts = LabRpc.opts(config, "autolaunch portfolio"),
           {:ok, block} <- Rpc.latest_block(opts),
           {:ok, venues} <- venues(tokens, block) do
        tokens
        |> Enum.sort_by(& &1.graduated_at, {:desc, DateTime})
        |> collect(&holding(&1, Map.fetch!(venues, &1.auction.kind), wallet))
      end
    else
      {:ok, []}
    end
  end

  # Both Base launch kinds are read at the one block, each on its own deployment.
  defp venues(tokens, block) do
    tokens
    |> Enum.map(& &1.auction.kind)
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, %{}}, fn kind, {:ok, venues} ->
      case venue(kind, block) do
        {:ok, venue} -> {:cont, {:ok, Map.put(venues, kind, venue)}}
        error -> {:halt, error}
      end
    end)
  end

  defp venue(:agent, block) do
    with {:ok, config} <- Lab.current(),
         do:
           {:ok,
            %{config: config, block: block, opts: LabRpc.opts(config, "autolaunch portfolio")}}
  end

  defp venue(:stocks, block) do
    with {:ok, config} <- StocksLab.current(),
         do:
           {:ok,
            %{
              config: config,
              block: block,
              opts: StocksLab.rpc_opts(config, "autolaunch portfolio")
            }}
  end

  # earlier lab run) has nothing to read; its reading job skips it the same way.
  defp holding(token, venue, wallet) do
    case LabRpc.ensure_contract(token.auction.auction_address, venue.block, venue.opts) do
      :ok -> read_holding(token, venue, wallet)
      {:error, :lab_contract_missing} -> {:ok, nil}
      error -> error
    end
  end

  defp read_holding(token, venue, wallet) do
    with {:ok, pool} <-
           Pool.read_at(token.auction, venue.config, venue.block, venue.opts, history?: false),
         {:ok, position} <- position(pool, wallet) do
      presentation = Token.presentation(token)
      {:ok, entry(presentation.name, presentation.symbol, pool, position, token)}
    end
  end

  defp robinhood_holdings(wallet) do
    if RobinhoodLab.configured?() do
      with {:ok, config} <- RobinhoodLab.current(),
           opts = RobinhoodLab.rpc_opts(config),
           {:ok, block} <- Rpc.latest_block(opts),
           {:ok, launches} <- RobinhoodPool.graduated(config, block, opts) do
        venue = %{config: config, block: block, opts: opts}
        collect(launches, &robinhood_holding(&1, venue, wallet))
      end
    else
      {:ok, []}
    end
  end

  defp robinhood_holding(launch, venue, wallet) do
    with {:ok, pool} <-
           RobinhoodPool.read_at(
             %{auction_address: launch.auction, contracts_version: launch.contracts_version},
             venue.config,
             venue.block,
             venue.opts,
             history?: false
           ),
         {:ok, position} <- position(pool, wallet),
         {:ok, name} <-
           Rpc.call_string(launch.token, LabAbi.selector("name()"), venue.block, venue.opts),
         {:ok, token} <- Regents.Autolaunch.get_robinhood_token(launch.token, actor: nil) do
      {:ok, entry(name, pool.token.symbol, pool, position, token)}
    end
  end

  defp collect(items, read) do
    items
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, found} ->
      case read.(item) do
        {:ok, nil} -> {:cont, {:ok, found}}
        {:ok, entry} -> {:cont, {:ok, [entry | found]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      error -> error
    end
  end

  defp position(pool, wallet) do
    with {:ok, position} <- StakeActions.position(pool, wallet, claimed?: false) do
      {:ok,
       %{
         held: position.balance.atomic,
         staked: position.staked.atomic,
         dollar: position.claimable.dollar.atomic,
         token: position.claimable.token.atomic,
         currency: position.claimable.stock.atomic
       }}
    end
  end

  defp entry(name, symbol, pool, position, token) do
    claimable =
      [
        {position.dollar, pool.fees.splitter.dollar},
        {position.token, pool.token},
        {position.currency, pool.currency}
      ]
      |> Enum.filter(fn {atomic, _asset} -> atomic > 0 end)
      |> Enum.map(fn {atomic, asset} ->
        %{
          amount: Rpc.format_units(atomic, asset.decimals),
          symbol: asset.symbol
        }
      end)

    if position.held == 0 and position.staked == 0 and claimable == [] do
      nil
    else
      %{
        name: name,
        symbol: symbol,
        chain: pool.chain,
        held: Rpc.format_units(position.held, @token_decimals),
        staked: Rpc.format_units(position.staked, @token_decimals),
        claimable: claimable,
        unit: pool.currency.symbol,
        address: pool.token.address,
        token: token
      }
    end
  end
end
