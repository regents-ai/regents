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
  def stocks, do: Assets.all(:base)

  def regent(w) do
    with :ok <- admitted(),
         {:ok, w} <- address(w),
         {:ok, c} <- lab(Lab, "The fork is not available"),
         do:
           grant(
             Lab.address!(c, :governance_safe),
             Lab.address!(c, :regent),
             "transfer(address,uint256)",
             w,
             "REGENT",
             @regent_amount,
             18
           )
  end

  def stock(w, addr) do
    with :ok <- admitted(),
         {:ok, w} <- address(w),
         {:ok, c} <- lab(StocksLab, "Stock test funds are not available"),
         {:ok, a} <- lab(Lab, "The fork is not available"),
         {:ok, stk} <- lab_stock(addr),
         {:ok, amt} <- stock_amount(c, stk),
         do:
           grant(
             Lab.address!(a, :governance_safe),
             stk.address,
             "mint(address,uint256)",
             w,
             stk.symbol,
             amt,
             stk.decimals
           )
  end

  def usdc(w) do
    with :ok <- admitted(),
         {:ok, w} <- address(w),
         {:ok, c} <- lab(StocksLab, "Stock test funds are not available") do
      amt = String.to_integer(c.faucet["usdc_amount"])

      grant(
        c.faucet["usdc_holder"],
        StocksLab.address!(c, :usdc),
        "transfer(address,uint256)",
        w,
        "USDC",
        amt,
        6
      )
    end
  end

  defp lab_stock(addr) do
    case Assets.fetch(Assets.chain_id(:base), addr) do
      {:ok, s} -> {:ok, s}
      {:error, _} -> {:error, "That stock token is not part of this lab."}
    end
  end

  defp stock_amount(c, s) do
    case Amounts.parse_units(c.faucet["stock_amount_units"], s.decimals) do
      {:ok, a} -> {:ok, a}
      {:error, r} -> {:error, "The configured faucet amount is invalid: #{r}."}
    end
  end

  defp grant(holder, tok, sig, w, sym, amt, dec) do
    rpc = rpc()
    data = Call.encode(sig, [w, amt])

    with :ok <- fund_gas(rpc, holder),
         {:ok, _} <- rpc.("anvil_impersonateAccount", [holder]),
         {:ok, hash} when is_binary(hash) <-
           rpc.("eth_sendTransaction", [%{from: holder, to: tok, data: data}]),
         _ <- rpc.("anvil_stopImpersonatingAccount", [holder]),
         :ok <- receipt(rpc, hash, @receipt_attempts),
         {:ok, bal} <- balance(rpc, tok, w) do
      {:ok,
       %{
         symbol: sym,
         amount: Rpc.format_units(amt, dec),
         balance: Rpc.format_units(bal, dec),
         hash: hash
       }}
    else
      {:ok, other} -> {:error, "The lab answered unexpectedly: #{inspect(other)}"}
      {:error, msg} -> {:error, msg}
    end
  end

  defp fund_gas(rpc, holder) do
    case rpc.("eth_getBalance", [holder, "latest"]) do
      {:ok, "0x" <> hex} -> top_up(rpc, holder, String.to_integer(hex, 16))
      {:error, msg} -> {:error, msg}
      _ -> {:error, "The lab did not report the holder's balance."}
    end
  end

  defp top_up(_, _, bal) when bal >= @gas_floor_wei, do: :ok

  defp top_up(rpc, holder, _) do
    with {:ok, _} <-
           rpc.("anvil_setBalance", [holder, "0x" <> Integer.to_string(@gas_grant_wei, 16)]),
         do: :ok
  end

  defp receipt(rpc, hash, n) when n > 0 do
    case rpc.("eth_getTransactionReceipt", [hash]) do
      {:ok, %{"status" => "0x1"}} ->
        :ok

      {:ok, %{"status" => "0x0"}} ->
        {:error, "The transaction #{hash} reverted on the lab."}

      {:ok, nil} when n == 1 ->
        {:error, "The transaction was sent but no receipt arrived yet."}

      {:ok, nil} ->
        Process.sleep(@receipt_wait_ms)
        receipt(rpc, hash, n - 1)

      {:error, msg} ->
        {:error, msg}

      {:ok, _} ->
        {:error, "The lab returned an unreadable receipt."}
    end
  end

  defp balance(rpc, tok, w) do
    case rpc.("eth_call", [%{to: tok, data: Call.encode("balanceOf(address)", [w])}, "latest"]) do
      {:ok, "0x" <> hex} when hex != "" -> {:ok, String.to_integer(hex, 16)}
      {:ok, _} -> {:error, "The lab did not report the new balance."}
      {:error, msg} -> {:error, msg}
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
        {:ok, %{status: 200, body: %{"result" => res}}} ->
          {:ok, res}

        {:ok, %{body: %{"error" => %{"message" => msg}}}} when is_binary(msg) ->
          {:error, "#{method}: #{msg}"}

        {:ok, %{status: st}} ->
          {:error, "#{method}: the lab answered with status #{st}."}

        {:error, %{__exception__: true} = e} ->
          {:error, "#{method}: #{Exception.message(e)}"}

        {:error, other} ->
          {:error, "#{method}: #{inspect(other)}"}
      end
    end
  end

  defp admitted,
    do: if(available?(), do: :ok, else: {:error, "Test funds are not available on this site."})

  defp lab(mod, msg) do
    case mod.current() do
      {:ok, c} -> {:ok, c}
      {:error, r} -> {:error, "#{msg}: #{r}."}
    end
  end

  defp address(v) do
    case Address.normalize(v) do
      {:ok, a} -> {:ok, a}
      :error -> {:error, "Choose a wallet on this account first."}
    end
  end
end
