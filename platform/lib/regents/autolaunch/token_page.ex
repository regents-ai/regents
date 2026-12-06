defmodule Regents.Autolaunch.TokenPage do
  @moduledoc false
  alias Regents.Autolaunch.{HomeMarket, Pool, Token}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  def find(symbol, tail, load \\ []) do
    if String.valid?(symbol) do
      case Regents.Autolaunch.list_auctions_by_path(symbol, tail, actor: nil) do
        {:ok, [auction]} -> launched(auction, load)
        {:ok, _none_or_several} -> :error
        {:error, %Ash.Error.Invalid{}} -> :error
        {:error, error} -> {:error, error}
      end
    else
      :error
    end
  end

  def read(symbol, tail) do
    with {:ok, _auction, token} <- find(symbol, tail, [:market_cap, auction: [:creator_links]]),
         {:ok, creators} <- HomeMarket.creators([token]) do
      {:ok, %{token: token, creators: creators}}
    else
      :error -> {:ok, nil}
      {:error, error} -> {:error, error}
    end
  end

  def revenue(symbol, tail) do
    case find(symbol, tail) do
      {:ok, _auction, token} -> Regents.Autolaunch.token_revenue(token.id, actor: nil)
      :error -> {:error, :not_found}
      {:error, error} -> {:error, error}
    end
  end

  def pool(symbol, tail) do
    case find(symbol, tail) do
      {:ok, auction, _token} -> Pool.read(auction)
      :error -> {:error, :not_graduated}
      {:error, error} -> {:error, error}
    end
  end

  defp launched(auction, load) do
    if RobinhoodLab.chain?(auction.chain_id) do
      :error
    else
      case Regents.Autolaunch.get_public_token_by_auction(auction.id, actor: nil, load: load) do
        {:ok, %Token{} = token} -> {:ok, auction, token}
        {:ok, nil} -> :error
        {:error, error} -> {:error, error}
      end
    end
  end
end
