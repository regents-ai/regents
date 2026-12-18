defmodule Regents.Autolaunch.Stocks.Assets do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.Stock

  @base_chain_id 8453
  @cache :autolaunch_stock_list
  @issuers [base: "Coinbase", robinhood: "Robinhood"]

  def cache, do: @cache
  def issuer(chain), do: Keyword.fetch!(@issuers, chain)
  def chain_id(:base), do: @base_chain_id
  def chain_id(:robinhood), do: RobinhoodLab.chain_id()
  def stock_chain_id(%{launchpad: :base_memestock}), do: @base_chain_id
  def stock_chain_id(%{launchpad: :robinhood_memestock, chain_id: chain_id}), do: chain_id
  def all(chain), do: chain |> known() |> Enum.filter(& &1.admitted)

  def read(chain) do
    with {:ok, stocks} <- read_known(chain), do: {:ok, Enum.filter(stocks, & &1.admitted)}
  end

  def known(chain) do
    case read_known(chain) do
      {:ok, stocks} -> stocks
      {:error, error} -> raise error
    end
  end

  defp read_known(:base),
    do: if(StocksLab.configured?(), do: saved(@base_chain_id), else: {:ok, []})

  defp read_known(:robinhood),
    do: if(RobinhoodLab.configured?(), do: saved(RobinhoodLab.chain_id()), else: {:ok, []})

  def counterpart(chain, address) when chain in [:base, :robinhood] and is_binary(address) do
    with %{symbol: symbol} <- Enum.find(all(chain), &Address.equal?(&1.address, address)),
         ticker = ticker(symbol),
         %{} = stock <- Enum.find(all(other(chain)), &(ticker(&1.symbol) == ticker)) do
      {:ok, stock}
    else
      nil -> :error
    end
  end

  def named(stocks, token) when is_list(stocks) and is_binary(token) do
    wanted = String.trim(token)

    case Enum.find(
           stocks,
           &(String.downcase(&1.symbol) == String.downcase(wanted) or
               Address.equal?(&1.address, wanted))
         ) do
      nil -> :error
      stock -> {:ok, stock}
    end
  end

  def fetch(@base_chain_id, address) when is_binary(address), do: find(:base, address)

  def fetch(chain_id, address) when is_integer(chain_id) and is_binary(address) do
    if chain_id == RobinhoodLab.chain_id(),
      do: find(:robinhood, address),
      else: {:error, :unsupported_stock}
  end

  def fetch(_chain_id, _address), do: {:error, :unsupported_stock}

  def fetch_admitted(chain_id, address) do
    case fetch(chain_id, address) do
      {:ok, %Stock{admitted: true} = stock} -> {:ok, stock}
      {:ok, _revoked} -> {:error, :unsupported_stock}
      error -> error
    end
  end

  def ticker(symbol) when is_binary(symbol), do: String.replace_suffix(symbol, "c", "")
  def changed, do: Cachex.clear!(@cache)
  defp other(:base), do: :robinhood
  defp other(:robinhood), do: :base

  defp find(chain, address) do
    case Address.decode(address) do
      {:ok, _bytes} ->
        case Enum.find(known(chain), &Address.equal?(&1.address, address)) do
          nil -> {:error, :unsupported_stock}
          stock -> {:ok, stock}
        end

      :error ->
        {:error, :invalid_address}
    end
  end

  defp saved(chain_id) do
    case Application.fetch_env!(:regents, :stock_list_kept_ms) do
      0 -> Regents.Autolaunch.launch_currency_stocks(chain_id)
      kept_ms -> kept(chain_id, kept_ms)
    end
  end

  defp kept(chain_id, kept_ms) do
    read = fn ->
      case Regents.Autolaunch.launch_currency_stocks(chain_id) do
        {:ok, stocks} -> {:commit, stocks, expire: kept_ms}
        error -> {:ignore, error}
      end
    end

    case Cachex.fetch(@cache, chain_id, read) do
      {:ignore, error} -> error
      {:error, _reason} = error -> error
      {_kept_or_read, stocks} -> {:ok, stocks}
    end
  end
end
