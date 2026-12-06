defmodule Regents.Autolaunch.SwapActions do
  @moduledoc false

  import Regents.Autolaunch.Stocks.LaunchOperations, only: [chain: 1, unavailable: 1]

  alias RegentChain.{Address, Call, Review}
  alias Regents.Autolaunch.Chain.{Abi, Client, Permit2Abi, Rpc}
  alias Regents.Autolaunch.{Lab, LabRpc, Pool}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.{Amounts, FeeSchedule, LaunchOperations}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  @base_router "0x6ff5693b99212da76ad316178a184ab56d299b43"
  @base_quoter "0x0d5e0f971ed27fbff6c2837bf31316121532048d"
  @commands "0x10"
  @v4_actions "0x060c0f"
  @protection_range 100..1_000
  @default_protection "6"
  @deadline_seconds 900
  @permit2_seconds 1800
  @max_input Integer.pow(2, 127) - 1
  @uint128_max Integer.pow(2, 128) - 1
  @transient [:chain_unavailable, :invalid_chain_response, :transaction_missing]
  @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
  @pool_key_sig "(address,address,uint24,int24,address)"

  @spec prepare(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(
        %{launch: _, amount: _, direction: direction, protection: protection} = request,
        address,
        opts
      )
      when direction in [:buy, :sell] do
    with {:ok, protection} <- protection(protection),
         {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts),
         do: review(request, signer, protection)
  end

  def prepare(_request, _address, _opts), do: unavailable(:invalid_direction)

  @spec review(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(
        %{launch: _, amount: _, direction: direction, protection: protection} = request,
        signer
      )
      when direction in [:buy, :sell] do
    with {:ok, protection} <- protection(protection), do: review(request, signer, protection)
  end

  def review(_request, _signer), do: unavailable(:invalid_direction)

  defp review(%{launch: launch, direction: direction, amount: amount}, signer, protection) do
    with :ok <- typed(amount),
         {:ok, pool} <- pool(launch),
         {:ok, venue} <- venue(pool),
         trade = trade(pool, direction),
         {:ok, amount_in} <- amount_in(amount, trade.sell.decimals),
         {:ok, snapshot} <- snapshot(trade, signer, amount_in, pool.block, venue),
         {:ok, min_out} <- min_out(snapshot.quote, protection),
         :ok <-
           if(snapshot.balance < amount_in, do: unavailable(:amount_above_balance), else: :ok) do
      {:ok,
       build(
         trade,
         %{amount_in: amount_in, min_out: min_out, protection: protection},
         snapshot,
         pool,
         venue
       )}
    end
  end

  @spec default_protection() :: String.t()
  def default_protection, do: @default_protection

  @spec estimate(map()) :: {:ok, %{received: String.t(), rate: String.t()}} | {:error, term()}
  def estimate(%{launch: launch, direction: direction, amount: amount})
      when direction in [:buy, :sell] do
    with {:ok, pool} <- pool(launch),
         {:ok, venue} <- venue(pool),
         trade = trade(pool, direction),
         {:ok, amount_in} <- amount_in(amount, trade.sell.decimals),
         {:ok, quote} <- quote_swap(trade, amount_in, pool.block, venue) do
      {:ok, %{received: units(quote, trade.buy), rate: rate(trade, amount_in, quote, pool)}}
    end
  end

  @spec balances(map(), String.t()) :: {:ok, map()} | {:error, term()}
  def balances(launch, address) do
    with {:ok, holder} <- LaunchOperations.address(address),
         {:ok, pool} <- pool(launch),
         {:ok, venue} <- venue(pool),
         {:ok, token} <- balance(pool.token, holder, pool.block, venue.rpc),
         {:ok, currency} <- balance(pool.currency, holder, pool.block, venue.rpc) do
      {:ok, %{token: token, currency: currency}}
    end
  end

  defp balance(asset, holder, block, rpc) do
    with {:ok, atomic} <-
           chain(
             Rpc.call_uint(asset.address, Abi.encode_erc20("balance_of", [holder]), block, rpc)
           ) do
      {:ok,
       %{
         atomic: atomic,
         decimals: asset.decimals,
         shown: RegentFormat.token_amount(atomic, asset.decimals)
       }}
    end
  end

  @spec portion(%{atomic: non_neg_integer(), decimals: non_neg_integer()}, 1..100) :: String.t()
  def portion(%{atomic: atomic, decimals: decimals}, percent) when percent in 1..100,
    do: Rpc.format_units(div(atomic * percent, 100), decimals)

  defp rate(trade, amount_in, quote, pool) do
    {token_atomic, currency_atomic} =
      if trade.direction == :buy, do: {quote, amount_in}, else: {amount_in, quote}

    price =
      currency_atomic
      |> Decimal.new()
      |> Decimal.div(Decimal.new(Integer.pow(10, pool.currency.decimals)))
      |> Decimal.div(Decimal.div(token_atomic, Integer.pow(10, pool.token.decimals)))

    "1 #{pool.token.symbol} = #{RegentFormat.amount(price)} #{pool.currency.symbol}"
  end

  defp pool(%{chain: :base, auction: auction}),
    do: auction |> Pool.read(history?: false) |> pooled()

  defp pool(%{chain: :robinhood, auction: auction}),
    do: auction |> RobinhoodPool.read(history?: false) |> pooled()

  defp pool(_), do: unavailable(:swap_unavailable)

  defp pooled({:ok, pool}), do: {:ok, pool}
  defp pooled({:error, reason}) when reason in @transient, do: unavailable(:chain_unavailable)
  defp pooled({:error, :not_graduated}), do: unavailable(:swap_not_open)
  defp pooled({:error, _}), do: unavailable(:swap_unavailable)

  defp venue(%{chain: :base, kind: :agent}), do: base_venue(Lab.current(), &LabRpc.opts/1)

  defp venue(%{chain: :base, kind: :stocks}),
    do: base_venue(StocksLab.current(), &StocksLab.rpc_opts/1)

  defp venue(%{chain: :robinhood, kind: :stocks}) do
    with {:ok, config} <- RobinhoodLab.current(),
         {:ok, %{router: router, quoter: quoter}} <- RobinhoodLab.swap_addresses(config) do
      {:ok,
       %{
         chain: :robinhood,
         network: Client.chain(config),
         rpc: RobinhoodLab.rpc_opts(config),
         router: router,
         quoter: quoter,
         permit2: RobinhoodLab.address!(config, :permit2)
       }}
    else
      _ -> unavailable(:swap_unavailable)
    end
  end

  defp venue(_), do: unavailable(:swap_unavailable)

  defp base_venue({:ok, config}, rpc),
    do:
      {:ok,
       %{
         chain: :base,
         network: Client.chain(config),
         rpc: rpc.(config),
         router: @base_router,
         quoter: @base_quoter,
         permit2: Permit2Abi.address()
       }}

  defp base_venue({:error, _}, _), do: unavailable(:swap_unavailable)

  defp trade(pool, direction) do
    {sell, buy} =
      if direction == :buy, do: {pool.currency, pool.token}, else: {pool.token, pool.currency}

    {c0, c1} =
      if pool.token_is_currency0?,
        do: {pool.token.address, pool.currency.address},
        else: {pool.currency.address, pool.token.address}

    %{
      direction: direction,
      sell: sell,
      buy: buy,
      zero_for_one: Address.equal?(sell.address, c0),
      pool_key: {c0, c1, pool.pool_fee, pool.tick_spacing, pool.hook}
    }
  end

  @spec protection(term()) :: {:ok, 100..1_000} | {:error, term()}
  def protection(value) when is_binary(value) do
    with true <- Regex.match?(~r/\A[0-9]{1,2}(\.[0-9]{0,18})?\z/, value),
         bps when bps in @protection_range <-
           value
           |> Decimal.new()
           |> Decimal.mult(100)
           |> Decimal.round(0, :half_up)
           |> Decimal.to_integer() do
      {:ok, bps}
    else
      _ -> unavailable(:protection_out_of_range)
    end
  end

  def protection(_), do: unavailable(:protection_out_of_range)

  def protection_percent(bps) when bps in @protection_range,
    do:
      bps
      |> Decimal.new()
      |> Decimal.div(100)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)

  defp typed(value) when is_binary(value) do
    case Amounts.decimal_ratio(value) do
      {:ok, 0, _} -> unavailable(:amount_required)
      {:ok, _, _} -> :ok
      {:error, reason} -> unavailable(reason)
    end
  end

  defp typed(_), do: unavailable(:amount_required)

  defp amount_in(value, decimals) when is_binary(value) do
    case Amounts.parse_units(value, decimals) do
      {:ok, amount} when amount in 1..@max_input -> {:ok, amount}
      {:ok, 0} -> unavailable(:amount_required)
      {:ok, _} -> unavailable(:amount_too_large)
      {:error, reason} -> unavailable(reason)
    end
  end

  defp amount_in(_, _), do: unavailable(:amount_required)

  defp snapshot(trade, signer, amount_in, block, venue) do
    token = trade.sell.address
    rpc = venue.rpc

    with :ok <- deployed(venue.router, block, rpc),
         :ok <- deployed(venue.quoter, block, rpc),
         :ok <- deployed(venue.permit2, block, rpc),
         {:ok, balance} <-
           chain(Rpc.call_uint(token, Abi.encode_erc20("balance_of", [signer]), block, rpc)),
         {:ok, token_allowance} <-
           chain(
             Rpc.call_uint(
               token,
               Abi.encode_erc20("allowance", [signer, venue.permit2]),
               block,
               rpc
             )
           ),
         {:ok, permit2_words} <-
           chain(
             Rpc.call_words(
               venue.permit2,
               Permit2Abi.encode_allowance(signer, token, venue.router),
               block,
               3,
               rpc
             )
           ),
         {:ok, permit2} <- decode_permit2(permit2_words),
         {:ok, quote} <- quote_swap(trade, amount_in, block, venue) do
      {:ok,
       %{
         balance: balance,
         token_allowance: token_allowance,
         permit2: permit2,
         quote: quote,
         block: block
       }}
    end
  end

  defp decode_permit2(words) do
    case Permit2Abi.decode_allowance(words) do
      {:ok, p} -> {:ok, p}
      :error -> unavailable(:invalid_chain_response)
    end
  end

  defp deployed(address, block, rpc) do
    case LabRpc.ensure_contract(address, block, rpc) do
      :ok -> :ok
      error -> chain(error)
    end
  end

  defp quote_swap(trade, amount_in, block, venue) do
    data =
      Call.encode(
        "quoteExactInputSingle((#{@pool_key_sig},bool,uint128,bytes))",
        [{trade.pool_key, trade.zero_for_one, amount_in, "0x"}]
      )

    case Rpc.call_words(venue.quoter, data, block, 2, venue.rpc) do
      {:ok, [amount_out, _gas]} when amount_out > 0 -> {:ok, amount_out}
      {:ok, _} -> unavailable(:quote_unavailable)
      {:error, reason} when reason in @transient -> unavailable(:quote_unavailable)
    end
  end

  defp min_out(quote, protection) do
    case quote - div(quote * protection, 10_000) do
      min when min in 1..@uint128_max -> {:ok, min}
      _ -> unavailable(:quote_unavailable)
    end
  end

  defp build(
         trade,
         %{amount_in: amount_in, min_out: min_out, protection: protection},
         snapshot,
         pool,
         venue
       ) do
    deadline = System.os_time(:second) + @deadline_seconds

    %{
      chain: venue.network,
      block: pool.block.number,
      expires_at: deadline,
      steps: reviewed_steps(trade, amount_in, min_out, deadline, snapshot, venue),
      facts: %{
        pay: units(amount_in, trade.sell),
        sell_symbol: trade.sell.symbol,
        receive: units(snapshot.quote, trade.buy),
        minimum: units(min_out, trade.buy),
        buy_symbol: trade.buy.symbol,
        protection: protection_percent(protection),
        fees: fees(pool, trade)
      },
      context: %{
        token: pool.token.address,
        direction: trade.direction,
        buy: trade.buy.address,
        buy_symbol: trade.buy.symbol,
        buy_decimals: trade.buy.decimals,
        sell_symbol: trade.sell.symbol,
        sell_decimals: trade.sell.decimals,
        amount_in: amount_in
      }
    }
  end

  defp fees(%{kind: :stocks, chain: chain, version: version, currency: stock}, trade) do
    Enum.map(FeeSchedule.lanes(chain, version), fn
      %{charged_on: :paid} = lane ->
        "#{lane.label}: #{lane.rate} of the #{trade.sell.symbol} you pay"

      %{charged_on: :stock} = lane ->
        "#{lane.label}: #{lane.rate} of the #{stock.symbol} amount, before fees"
    end)
  end

  defp fees(%{kind: :agent, lp_fee: lp_fee}, _trade),
    do: ["Trading fees, including the #{lp_fee} pool fee"]

  defp reviewed_steps(trade, amount_in, min_out, deadline, snapshot, venue) do
    token_step =
      if snapshot.token_allowance >= amount_in,
        do: [],
        else: [
          Review.step(
            "token_approval",
            trade.sell.address,
            Abi.encode_erc20("approve", [venue.permit2, amount_in])
          )
        ]

    permit2_step =
      case snapshot.permit2 do
        %{amount: allowed, expiration: until} when allowed >= amount_in and until >= deadline ->
          []

        _ ->
          until = System.os_time(:second) + @permit2_seconds

          [
            Review.step(
              "permit2_approval",
              venue.permit2,
              Permit2Abi.encode_approve(trade.sell.address, venue.router, amount_in, until)
            )
          ]
      end

    token_step ++
      permit2_step ++
      [Review.step("swap", venue.router, swap_data(venue, trade, amount_in, min_out, deadline))]
  end

  defp swap_data(venue, trade, amount_in, min_out, deadline) do
    swap =
      case venue.chain do
        :base ->
          abi_encode(
            "(#{@pool_key_sig},bool,uint128,uint128,bytes)",
            [{trade.pool_key, trade.zero_for_one, amount_in, min_out, "0x"}]
          )

        :robinhood ->
          abi_encode(
            "(#{@pool_key_sig},bool,uint128,uint128,uint256,bytes)",
            [{trade.pool_key, trade.zero_for_one, amount_in, min_out, 0, "0x"}]
          )
      end

    settle = abi_encode("address,uint256", [trade.sell.address, amount_in])
    take = abi_encode("address,uint256", [trade.buy.address, min_out])
    v4_swap = abi_encode("bytes,bytes[]", [@v4_actions, [swap, settle, take]])
    Call.encode("execute(bytes,bytes[],uint256)", [@commands, [v4_swap], deadline])
  end

  defp abi_encode(types, args),
    do: "0x" <> String.slice(Call.encode("f(#{types})", args), 10..-1//1)

  @spec result(map(), String.t(), [map()]) :: map()
  def result(context, signer, logs) do
    "0x" <> signer_hex = signer
    to = "0x" <> String.pad_leading(String.downcase(signer_hex), 64, "0")

    received =
      logs
      |> Enum.filter(fn log ->
        topics =
          if is_list(log["topics"]), do: Enum.map(log["topics"], &String.downcase/1), else: []

        Address.equal?(log["address"], context.buy) and
          match?([@transfer_topic, _from, ^to], topics)
      end)
      |> Enum.reduce(0, fn %{"data" => "0x" <> hex}, total ->
        total + String.to_integer(hex, 16)
      end)

    %{
      "received_atomic" => Integer.to_string(received),
      "received_units" => Rpc.format_units(received, context.buy_decimals),
      "paid_units" => Rpc.format_units(context.amount_in, context.sell_decimals),
      "sell_symbol" => context.sell_symbol,
      "buy_symbol" => context.buy_symbol
    }
  end

  defp units(amount, %{decimals: decimals}), do: Rpc.format_units(amount, decimals)
end
