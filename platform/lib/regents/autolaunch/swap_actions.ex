defmodule Regents.Autolaunch.SwapActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [chain: 1, unavailable: 1]
  alias RegentChain.{Address, Call, Review}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.{Lab, LabRpc, Pool}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Stocks.{Amounts, FeeSchedule, LaunchOperations}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  @base_router "0x6ff5693b99212da76ad316178a184ab56d299b43"
  @base_quoter "0x0d5e0f971ed27fbff6c2837bf31316121532048d"
  @permit2_addr "0x000000000022d473030f116ddee9f6b43ac78ba3"
  @permit2_abi_path Application.app_dir(:regents, "priv/autolaunch/abi/permit2.json")
  @external_resource @permit2_abi_path
  @permit2_abi @permit2_abi_path |> File.read!() |> Jason.decode!()
  @p2_approve "approve(address,address,uint160,uint48)"
  @p2_allowance "allowance(address,address,address)"
  @uint48_max Integer.pow(2, 48) - 1
  @uint160_max Integer.pow(2, 160) - 1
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

  @after_compile __MODULE__
  def __after_compile__(_env, _bc) do
    Abi.declared!(@permit2_abi, "function", @p2_approve)
    Abi.declared!(@permit2_abi, "function", @p2_allowance)
  end

  def prepare(%{launch: _, amount: _, direction: dir, protection: prot} = req, addr, opts)
      when dir in [:buy, :sell] do
    with {:ok, p} <- protection(prot),
         {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts),
         do: review(req, s, p)
  end

  def prepare(_, _, _), do: unavailable(:invalid_direction)

  def review(%{launch: _, amount: _, direction: dir, protection: prot} = req, signer)
      when dir in [:buy, :sell] do
    with {:ok, p} <- protection(prot), do: review(req, signer, p)
  end

  def review(_, _), do: unavailable(:invalid_direction)

  defp review(%{launch: launch, direction: dir, amount: amt}, signer, prot) do
    with :ok <- typed(amt),
         {:ok, pool} <- pool(launch),
         {:ok, v} <- venue(pool),
         t = trade(pool, dir),
         {:ok, amt_in} <- amount_in(amt, t.sell.decimals),
         {:ok, snap} <- snapshot(t, signer, amt_in, pool.block, v),
         {:ok, min_out} <- min_out(snap.quote, prot),
         :ok <- if(snap.balance < amt_in, do: unavailable(:amount_above_balance), else: :ok),
         do:
           {:ok,
            build(t, %{amount_in: amt_in, min_out: min_out, protection: prot}, snap, pool, v)}
  end

  def default_protection, do: @default_protection

  def estimate(%{launch: launch, direction: dir, amount: amt}) when dir in [:buy, :sell] do
    with {:ok, pool} <- pool(launch),
         {:ok, v} <- venue(pool),
         t = trade(pool, dir),
         {:ok, amt_in} <- amount_in(amt, t.sell.decimals),
         {:ok, q} <- quote_swap(t, amt_in, pool.block, v),
         do: {:ok, %{received: units(q, t.buy), rate: rate(t, amt_in, q, pool)}}
  end

  def balances(launch, addr) do
    with {:ok, holder} <- LaunchOperations.address(addr),
         {:ok, pool} <- pool(launch),
         {:ok, v} <- venue(pool),
         {:ok, tok} <- balance(pool.token, holder, pool.block, v.rpc),
         {:ok, cur} <- balance(pool.currency, holder, pool.block, v.rpc),
         do: {:ok, %{token: tok, currency: cur}}
  end

  defp balance(asset, holder, blk, rpc) do
    with {:ok, a} <-
           chain(Rpc.call_uint(asset.address, Abi.encode_erc20("balance_of", [holder]), blk, rpc)),
         do:
           {:ok,
            %{
              atomic: a,
              decimals: asset.decimals,
              shown: RegentFormat.token_amount(a, asset.decimals)
            }}
  end

  def portion(%{atomic: a, decimals: d}, pct) when pct in 1..100,
    do: Rpc.format_units(div(a * pct, 100), d)

  defp rate(t, amt_in, q, pool) do
    {tok_a, cur_a} = if t.direction == :buy, do: {q, amt_in}, else: {amt_in, q}

    price =
      cur_a
      |> Decimal.new()
      |> Decimal.div(Decimal.new(Integer.pow(10, pool.currency.decimals)))
      |> Decimal.div(Decimal.div(tok_a, Integer.pow(10, pool.token.decimals)))

    "1 #{pool.token.symbol} = #{RegentFormat.amount(price)} #{pool.currency.symbol}"
  end

  defp pool(%{chain: :base, auction: a}), do: a |> Pool.read(history?: false) |> pooled()

  defp pool(%{chain: :robinhood, auction: a}),
    do: a |> RobinhoodPool.read(history?: false) |> pooled()

  defp pool(_), do: unavailable(:swap_unavailable)
  defp pooled({:ok, p}), do: {:ok, p}
  defp pooled({:error, r}) when r in @transient, do: unavailable(:chain_unavailable)
  defp pooled({:error, :not_graduated}), do: unavailable(:swap_not_open)
  defp pooled({:error, _}), do: unavailable(:swap_unavailable)
  defp venue(%{chain: :base, kind: :agent}), do: base_venue(Lab.current(), &LabRpc.opts/1)

  defp venue(%{chain: :base, kind: :stocks}),
    do: base_venue(StocksLab.current(), &StocksLab.rpc_opts/1)

  defp venue(%{chain: :robinhood, kind: :stocks}) do
    with {:ok, c} <- RobinhoodLab.current(),
         {:ok, %{router: rt, quoter: qt}} <- RobinhoodLab.swap_addresses(c) do
      {:ok,
       %{
         chain: :robinhood,
         network: Client.chain(c),
         rpc: RobinhoodLab.rpc_opts(c),
         router: rt,
         quoter: qt,
         permit2: RobinhoodLab.address!(c, :permit2)
       }}
    else
      _ -> unavailable(:swap_unavailable)
    end
  end

  defp venue(_), do: unavailable(:swap_unavailable)

  defp base_venue({:ok, c}, rpc) do
    {:ok,
     %{
       chain: :base,
       network: Client.chain(c),
       rpc: rpc.(c),
       router: @base_router,
       quoter: @base_quoter,
       permit2: @permit2_addr
     }}
  end

  defp base_venue({:error, _}, _), do: unavailable(:swap_unavailable)

  defp trade(p, dir) do
    {sell, buy} = if dir == :buy, do: {p.currency, p.token}, else: {p.token, p.currency}

    {c0, c1} =
      if p.token_is_currency0?,
        do: {p.token.address, p.currency.address},
        else: {p.currency.address, p.token.address}

    %{
      direction: dir,
      sell: sell,
      buy: buy,
      zero_for_one: Address.equal?(sell.address, c0),
      pool_key: {c0, c1, p.pool_fee, p.tick_spacing, p.hook}
    }
  end

  def protection(v) when is_binary(v) do
    with true <- Regex.match?(~r/\A[0-9]{1,2}(\.[0-9]{0,18})?\z/, v),
         bps when bps in @protection_range <-
           v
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

  defp typed(v) when is_binary(v) do
    case Amounts.decimal_ratio(v) do
      {:ok, 0, _} -> unavailable(:amount_required)
      {:ok, _, _} -> :ok
      {:error, r} -> unavailable(r)
    end
  end

  defp typed(_), do: unavailable(:amount_required)

  defp amount_in(v, dec) when is_binary(v) do
    case Amounts.parse_units(v, dec) do
      {:ok, a} when a in 1..@max_input -> {:ok, a}
      {:ok, 0} -> unavailable(:amount_required)
      {:ok, _} -> unavailable(:amount_too_large)
      {:error, r} -> unavailable(r)
    end
  end

  defp amount_in(_, _), do: unavailable(:amount_required)

  defp snapshot(t, signer, amt_in, blk, v) do
    {tok, rpc} = {t.sell.address, v.rpc}

    with :ok <- deployed(v.router, blk, rpc),
         :ok <- deployed(v.quoter, blk, rpc),
         :ok <- deployed(v.permit2, blk, rpc),
         {:ok, bal} <-
           chain(Rpc.call_uint(tok, Abi.encode_erc20("balance_of", [signer]), blk, rpc)),
         {:ok, allow} <-
           chain(Rpc.call_uint(tok, Abi.encode_erc20("allowance", [signer, v.permit2]), blk, rpc)),
         {:ok, p2_w} <-
           chain(
             Rpc.call_words(
               v.permit2,
               Call.encode(@p2_allowance, [signer, tok, v.router]),
               blk,
               3,
               rpc
             )
           ),
         {:ok, p2} <- decode_permit2(p2_w),
         {:ok, q} <- quote_swap(t, amt_in, blk, v) do
      {:ok, %{balance: bal, token_allowance: allow, permit2: p2, quote: q, block: blk}}
    end
  end

  defp decode_permit2([a, exp, _]) when a in 0..@uint160_max and exp in 0..@uint48_max,
    do: {:ok, %{amount: a, expiration: exp}}

  defp decode_permit2(_), do: unavailable(:invalid_chain_response)

  defp deployed(addr, blk, rpc) do
    case LabRpc.ensure_contract(addr, blk, rpc) do
      :ok -> :ok
      err -> chain(err)
    end
  end

  defp quote_swap(t, amt_in, blk, v) do
    data =
      Call.encode("quoteExactInputSingle((#{@pool_key_sig},bool,uint128,bytes))", [
        {t.pool_key, t.zero_for_one, amt_in, "0x"}
      ])

    case Rpc.call_words(v.quoter, data, blk, 2, v.rpc) do
      {:ok, [out, _]} when out > 0 -> {:ok, out}
      {:ok, _} -> unavailable(:quote_unavailable)
      {:error, r} when r in @transient -> unavailable(:quote_unavailable)
    end
  end

  defp min_out(q, prot) do
    case q - div(q * prot, 10_000) do
      m when m in 1..@uint128_max -> {:ok, m}
      _ -> unavailable(:quote_unavailable)
    end
  end

  defp build(t, %{amount_in: a_in, min_out: min_o, protection: prot}, snap, p, v) do
    deadline = System.os_time(:second) + @deadline_seconds

    %{
      chain: v.network,
      block: p.block.number,
      expires_at: deadline,
      steps: reviewed_steps(t, a_in, min_o, deadline, snap, v),
      facts: %{
        pay: units(a_in, t.sell),
        sell_symbol: t.sell.symbol,
        receive: units(snap.quote, t.buy),
        minimum: units(min_o, t.buy),
        buy_symbol: t.buy.symbol,
        protection: protection_percent(prot),
        fees: fees(p, t)
      },
      context: %{
        token: p.token.address,
        direction: t.direction,
        buy: t.buy.address,
        buy_symbol: t.buy.symbol,
        buy_decimals: t.buy.decimals,
        sell_symbol: t.sell.symbol,
        sell_decimals: t.sell.decimals,
        amount_in: a_in
      }
    }
  end

  defp fees(%{kind: :stocks, chain: ch, version: ver, currency: stk}, t) do
    Enum.map(FeeSchedule.lanes(ch, ver), fn
      %{charged_on: :paid} = l ->
        "#{l.label}: #{l.rate} of the #{t.sell.symbol} you pay"

      %{charged_on: :stock} = l ->
        "#{l.label}: #{l.rate} of the #{stk.symbol} amount, before fees"
    end)
  end

  defp fees(%{kind: :agent, lp_fee: f}, _), do: ["Trading fees, including the #{f} pool fee"]

  defp reviewed_steps(t, a_in, min_o, deadline, snap, v) do
    tok_step =
      LabRpc.erc20_approve(
        "token_approval",
        t.sell.address,
        v.permit2,
        a_in,
        snap.token_allowance
      )

    p2_step =
      case snap.permit2 do
        %{amount: a, expiration: u} when a >= a_in and u >= deadline ->
          []

        _ ->
          u = System.os_time(:second) + @permit2_seconds
          data = Call.encode(@p2_approve, [t.sell.address, v.router, a_in, u])
          [Review.step("permit2_approval", v.permit2, data)]
      end

    tok_step ++ p2_step ++ [Review.step("swap", v.router, swap_data(v, t, a_in, min_o, deadline))]
  end

  defp swap_data(v, t, a_in, min_o, deadline) do
    swap =
      if v.chain == :base,
        do:
          abi_encode("(#{@pool_key_sig},bool,uint128,uint128,bytes)", [
            {t.pool_key, t.zero_for_one, a_in, min_o, "0x"}
          ]),
        else:
          abi_encode("(#{@pool_key_sig},bool,uint128,uint128,uint256,bytes)", [
            {t.pool_key, t.zero_for_one, a_in, min_o, 0, "0x"}
          ])

    settle = abi_encode("address,uint256", [t.sell.address, a_in])
    take = abi_encode("address,uint256", [t.buy.address, min_o])
    v4_swap = abi_encode("bytes,bytes[]", [@v4_actions, [swap, settle, take]])
    Call.encode("execute(bytes,bytes[],uint256)", [@commands, [v4_swap], deadline])
  end

  defp abi_encode(types, args),
    do: "0x" <> String.slice(Call.encode("f(#{types})", args), 10..-1//1)

  def result(ctx, "0x" <> hex, logs) do
    to = "0x" <> String.pad_leading(String.downcase(hex), 64, "0")

    received =
      for log <- logs,
          topics =
            if(is_list(log["topics"]), do: Enum.map(log["topics"], &String.downcase/1), else: []),
          Address.equal?(log["address"], ctx.buy),
          match?([@transfer_topic, _, ^to], topics),
          %{"data" => "0x" <> d} = log,
          reduce: 0 do
        acc -> acc + String.to_integer(d, 16)
      end

    %{
      "received_atomic" => "#{received}",
      "received_units" => Rpc.format_units(received, ctx.buy_decimals),
      "paid_units" => Rpc.format_units(ctx.amount_in, ctx.sell_decimals),
      "sell_symbol" => ctx.sell_symbol,
      "buy_symbol" => ctx.buy_symbol
    }
  end

  defp units(amt, %{decimals: dec}), do: Rpc.format_units(amt, dec)
end
