defmodule Regents.Autolaunch.Stocks.Faucet do
  @moduledoc false

  alias RegentChain.{Address, Call}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.{Lab, Prelaunch}
  alias Regents.Autolaunch.Stocks.{Amounts, Assets}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  @regent_amount 1_000 * Integer.pow(10, 18)
  @gas_floor_wei 50_000_000_000_000_000
  @gas_grant_wei 1_000_000_000_000_000_000
  @receipt_attempts 20
  @receipt_wait_ms 250
  @timeout 8_000

  @type grant :: %{symbol: String.t(), amount: String.t(), balance: String.t(), hash: String.t()}

  def available?, do: not Prelaunch.read_only?() and Lab.test_chain?()

  @spec stocks() :: [Regents.Autolaunch.Stocks.Stock.t()]
  def stocks, do: Assets.all(:base)

  @spec regent(String.t()) :: {:ok, grant()} | {:error, String.t()}
  def regent(wallet) do
    with :ok <- admitted(),
         {:ok, wallet} <- address(wallet),
         {:ok, config} <- agent_lab() do
      grant(%{
        rpc: rpc(),
        holder: Lab.address!(config, :governance_safe),
        token: Lab.address!(config, :regent),
        data: Call.encode("transfer(address,uint256)", [wallet, @regent_amount]),
        wallet: wallet,
        symbol: "REGENT",
        amount: @regent_amount,
        decimals: 18
      })
    end
  end

  @spec stock(String.t(), String.t()) :: {:ok, grant()} | {:error, String.t()}
  def stock(wallet, stock_address) do
    with :ok <- admitted(),
         {:ok, wallet} <- address(wallet),
         {:ok, config} <- stocks_lab(),
         {:ok, agent} <- agent_lab(),
         {:ok, stock} <- lab_stock(stock_address),
         {:ok, amount} <- stock_amount(config, stock) do
      grant(%{
        rpc: rpc(),
        holder: Lab.address!(agent, :governance_safe),
        token: stock.address,
        data: Call.encode("mint(address,uint256)", [wallet, amount]),
        wallet: wallet,
        symbol: stock.symbol,
        amount: amount,
        decimals: stock.decimals
      })
    end
  end

  @spec usdc(String.t()) :: {:ok, grant()} | {:error, String.t()}
  def usdc(wallet) do
    with :ok <- admitted(),
         {:ok, wallet} <- address(wallet),
         {:ok, config} <- stocks_lab() do
      amount = String.to_integer(config.faucet["usdc_amount"])

      grant(%{
        rpc: rpc(),
        holder: config.faucet["usdc_holder"],
        token: StocksLab.address!(config, :usdc),
        data: Call.encode("transfer(address,uint256)", [wallet, amount]),
        wallet: wallet,
        symbol: "USDC",
        amount: amount,
        decimals: 6
      })
    end
  end

  defp lab_stock(address) do
    case Assets.fetch(Assets.chain_id(:base), address) do
      {:ok, stock} -> {:ok, stock}
      {:error, _} -> {:error, "That stock token is not part of this lab."}
    end
  end

  defp stock_amount(config, stock) do
    case Amounts.parse_units(config.faucet["stock_amount_units"], stock.decimals) do
      {:ok, amount} -> {:ok, amount}
      {:error, reason} -> {:error, "The configured faucet amount is invalid: #{reason}."}
    end
  end

  defp grant(%{rpc: rpc, holder: holder, token: token, data: data, wallet: wallet} = order) do
    with :ok <- fund_gas(rpc, holder),
         {:ok, _} <- rpc.("anvil_impersonateAccount", [holder]),
         {:ok, hash} when is_binary(hash) <-
           rpc.("eth_sendTransaction", [%{from: holder, to: token, data: data}]),
         _ <- rpc.("anvil_stopImpersonatingAccount", [holder]),
         :ok <- receipt(rpc, hash, @receipt_attempts),
         {:ok, balance} <- balance(rpc, token, wallet) do
      {:ok,
       %{
         symbol: order.symbol,
         amount: Rpc.format_units(order.amount, order.decimals),
         balance: Rpc.format_units(balance, order.decimals),
         hash: hash
       }}
    else
      {:ok, other} -> {:error, "The lab answered unexpectedly: #{inspect(other)}"}
      {:error, message} -> {:error, message}
    end
  end

  defp fund_gas(rpc, holder) do
    case rpc.("eth_getBalance", [holder, "latest"]) do
      {:ok, "0x" <> hex} -> top_up(rpc, holder, String.to_integer(hex, 16))
      {:error, message} -> {:error, message}
      _ -> {:error, "The lab did not report the holder's balance."}
    end
  end

  defp top_up(_rpc, _holder, balance) when balance >= @gas_floor_wei, do: :ok

  defp top_up(rpc, holder, _balance) do
    with {:ok, _} <-
           rpc.("anvil_setBalance", [holder, "0x" <> Integer.to_string(@gas_grant_wei, 16)]),
         do: :ok
  end

  defp receipt(rpc, hash, attempts) when attempts > 0 do
    case rpc.("eth_getTransactionReceipt", [hash]) do
      {:ok, %{"status" => "0x1"}} ->
        :ok

      {:ok, %{"status" => "0x0"}} ->
        {:error, "The transaction #{hash} reverted on the lab."}

      {:ok, nil} when attempts == 1 ->
        {:error, "The transaction was sent but no receipt arrived yet."}

      {:ok, nil} ->
        Process.sleep(@receipt_wait_ms)
        receipt(rpc, hash, attempts - 1)

      {:error, message} ->
        {:error, message}

      {:ok, _} ->
        {:error, "The lab returned an unreadable receipt."}
    end
  end

  defp balance(rpc, token, wallet) do
    data = Call.encode("balanceOf(address)", [wallet])

    case rpc.("eth_call", [%{to: token, data: data}, "latest"]) do
      {:ok, "0x" <> hex} when hex != "" -> {:ok, String.to_integer(hex, 16)}
      {:ok, _} -> {:error, "The lab did not report the new balance."}
      {:error, message} -> {:error, message}
    end
  end

  defp rpc do
    url = Application.fetch_env!(:regents, :base_read_rpc_url)

    fn method, params ->
      case Req.post(url,
             json: %{jsonrpc: "2.0", id: 1, method: method, params: params},
             connect_options: [transport_opts: [inet6: true]],
             receive_timeout: @timeout,
             retry: false
           ) do
        {:ok, %{status: 200, body: %{"result" => result}}} ->
          {:ok, result}

        {:ok, %{body: %{"error" => %{"message" => msg}}}} when is_binary(msg) ->
          {:error, "#{method}: #{msg}"}

        {:ok, %{status: status}} ->
          {:error, "#{method}: the lab answered with status #{status}."}

        {:error, %{__exception__: true} = e} ->
          {:error, "#{method}: #{Exception.message(e)}"}

        {:error, other} ->
          {:error, "#{method}: #{inspect(other)}"}
      end
    end
  end

  defp admitted,
    do: if(available?(), do: :ok, else: {:error, "Test funds are not available on this site."})

  defp agent_lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, reason} -> {:error, "The fork is not available: #{reason}."}
    end
  end

  defp stocks_lab do
    case StocksLab.current() do
      {:ok, config} -> {:ok, config}
      {:error, reason} -> {:error, "Stock test funds are not available: #{reason}."}
    end
  end

  defp address(value) do
    case Address.normalize(value) do
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, "Choose a wallet on this account first."}
    end
  end
end
