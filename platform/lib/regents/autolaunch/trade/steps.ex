defmodule Regents.Autolaunch.Trade.Steps do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Rpc}
  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Trade.{Catalog, Quote}

  @deadline_seconds 600
  @approval_step_names ~w(token_approval usdg_approval usdc_approval)

  def prepare_for_actor(request, actor) when is_map(request) do
    with {:ok, signer} <- Signer.public_or_step_wallet(actor, request[:signer]),
         do: prepare(Map.delete(request, :signer), signer)
  end

  def prepare(request, signer) when is_map(request) and is_binary(signer) do
    with {:ok, quoted} <- Quote.quote(request),
         {:ok, bal, allow} <- read_wallet(quoted, signer) do
      approved = allow >= quoted.amount_in
      blocked = if bal < quoted.amount_in, do: :not_enough_balance
      steps = build_steps(quoted, signer)
      simulation = simulate_ready(quoted, signer, steps, approved, blocked)

      {:ok,
       %{
         quote: quoted,
         signer: signer,
         chain: Client.chain(quoted.lab),
         wallet_balance: bal,
         allowance: allow,
         approved: approved,
         blocked: blocked,
         simulation: simulation,
         steps: steps
       }}
    end
  end

  defp read_wallet(quoted, signer) do
    if Catalog.native?(quoted.sell) or quoted.best.kind == :weth_unwrap do
      reads =
        if Catalog.native?(quoted.sell),
          do: [DefiCodec.eth_balance_call(signer)],
          else: [{quoted.sell.address, Call.encode("balanceOf(address)", [signer])}]

      with {:ok, [bal]} <- DefiCodec.amounts(reads, quoted.block, quoted.rpc_opts),
           do: {:ok, bal, quoted.amount_in}
    else
      reads = [
        {quoted.sell.address, Call.encode("balanceOf(address)", [signer])},
        {quoted.sell.address,
         Call.encode("allowance(address,address)", [signer, quoted.best.router])}
      ]

      with {:ok, [bal, allow]} <- DefiCodec.amounts(reads, quoted.block, quoted.rpc_opts),
           do: {:ok, bal, allow}
    end
  end

  defp simulate_ready(_q, _signer, _steps, _approved, :not_enough_balance),
    do: %{status: "blocked", reason: "insufficient_balance"}

  defp simulate_ready(_q, _signer, _steps, false, nil),
    do: %{
      status: "pending_approval",
      reason: "Preflight simulation runs after approval or inside an EIP-5792 atomic batch."
    }

  defp simulate_ready(q, signer, steps, true, nil) do
    case Enum.reject(steps, &(&1.step in @approval_step_names)) do
      [step] ->
        tx = %{
          "from" => signer,
          "to" => step.to,
          "data" => step.data,
          "value" => step.value
        }

        try do
          case Rpc.request("eth_estimateGas", [tx], q.rpc_opts) do
            {:ok, "0x" <> hex} when hex != "" ->
              %{status: "ok", gas_estimate: String.to_integer(hex, 16)}

            {:error, {:rpc_error, _code, msg}} when is_binary(msg) ->
              %{status: "reverted", reason: msg}

            _ ->
              %{status: "skipped"}
          end
        rescue
          _ -> %{status: "skipped"}
        end

      _ ->
        %{status: "skipped"}
    end
  end

  defp build_steps(%{best: %{kind: :weth_wrap, router: weth}} = q, _signer) do
    [DefiCodec.call_step("wrap", weth, "deposit()", [], q.amount_in)]
  end

  defp build_steps(%{best: %{kind: :weth_unwrap, router: weth}} = q, _signer) do
    [DefiCodec.call_step("unwrap", weth, "withdraw(uint256)", [q.amount_in])]
  end

  defp build_steps(%{best: %{kind: :robinhood_two_hop, params: p}} = q, signer) do
    half_slip = max(div(q.slippage_bps, 2), 1)
    min_usdg = div(p.usdg_out * (10_000 - half_slip), 10_000)
    sig = "swapExactIn(address,address,uint256,uint256,address)"

    [
      DefiCodec.approve_step("token_approval", q.sell.address, p.hop1_route, q.amount_in),
      DefiCodec.call_step("swap_hop_1", p.hop1_route, sig, [
        q.sell.address,
        p.usdg_address,
        q.amount_in,
        min_usdg,
        signer
      ]),
      DefiCodec.approve_step("usdg_approval", p.usdg_address, p.hop2_route, min_usdg),
      DefiCodec.call_step("swap_hop_2", p.hop2_route, sig, [
        p.usdg_address,
        q.buy.address,
        min_usdg,
        q.min_amount_out,
        signer
      ])
    ]
  end

  defp build_steps(%{best: %{kind: :base_cross_two_hop, params: p}} = q, signer) do
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    half_slip = max(div(q.slippage_bps, 2), 1)
    min_mid = div(p.mid_out * (10_000 - half_slip), 10_000)
    deadline = q.block.timestamp + @deadline_seconds

    hop1_approval =
      if Catalog.native?(q.sell),
        do: [],
        else: [
          DefiCodec.approve_step("token_approval", q.sell.address, p.hop1.router, q.amount_in)
        ]

    hop1_swap =
      base_swap_step("swap_hop_1", p.hop1, q.sell, usdc, q.amount_in, min_mid, deadline, signer)

    hop2_approval = DefiCodec.approve_step("usdc_approval", usdc.address, p.hop2.router, min_mid)

    hop2_swap =
      base_swap_step(
        "swap_hop_2",
        p.hop2,
        usdc,
        q.buy,
        min_mid,
        q.min_amount_out,
        deadline,
        signer
      )

    hop1_approval ++ [hop1_swap, hop2_approval, hop2_swap]
  end

  defp build_steps(%{best: best} = q, signer) do
    deadline = q.block.timestamp + @deadline_seconds

    approval =
      if Catalog.native?(q.sell),
        do: [],
        else: [DefiCodec.approve_step("token_approval", q.sell.address, best.router, q.amount_in)]

    swap =
      if best.kind == :robinhood_direct do
        DefiCodec.call_step(
          "swap",
          best.router,
          "swapExactIn(address,address,uint256,uint256,address)",
          [q.sell.address, q.buy.address, q.amount_in, q.min_amount_out, signer]
        )
      else
        base_swap_step(
          "swap",
          best,
          q.sell,
          q.buy,
          q.amount_in,
          q.min_amount_out,
          deadline,
          signer
        )
      end

    approval ++ [swap]
  end

  defp base_swap_step(name, %{kind: :uniswap_v3} = best, sell, buy, amt_in, min_out, _, signer) do
    sell_addr = Catalog.pool_address(sell)
    buy_addr = Catalog.pool_address(buy)
    wei = if Catalog.native?(sell), do: amt_in, else: 0
    sig = "exactInputSingle((address,address,uint24,address,uint256,uint256,uint160))"

    if Catalog.native?(buy) do
      swap_call =
        Call.encode(sig, [{sell_addr, buy_addr, best.params.fee, best.router, amt_in, min_out, 0}])

      unwrap_call = Call.encode("unwrapWETH9(uint256,address)", [min_out, signer])

      DefiCodec.call_step(
        name,
        best.router,
        "multicall(bytes[])",
        [[swap_call, unwrap_call]],
        wei
      )
    else
      DefiCodec.call_step(
        name,
        best.router,
        sig,
        [{sell_addr, buy_addr, best.params.fee, signer, amt_in, min_out, 0}],
        wei
      )
    end
  end

  defp base_swap_step(
         name,
         %{kind: :uniswap_v3_two_hop} = best,
         sell,
         buy,
         amt_in,
         min_out,
         _,
         signer
       ) do
    wei = if Catalog.native?(sell), do: amt_in, else: 0
    sig = "exactInput((bytes,address,uint256,uint256))"

    if Catalog.native?(buy) do
      swap_call = Call.encode(sig, [{best.params.path, best.router, amt_in, min_out}])
      unwrap_call = Call.encode("unwrapWETH9(uint256,address)", [min_out, signer])

      DefiCodec.call_step(
        name,
        best.router,
        "multicall(bytes[])",
        [[swap_call, unwrap_call]],
        wei
      )
    else
      DefiCodec.call_step(
        name,
        best.router,
        sig,
        [{best.params.path, signer, amt_in, min_out}],
        wei
      )
    end
  end

  defp base_swap_step(
         name,
         %{kind: :aerodrome_cl} = best,
         sell,
         buy,
         amt_in,
         min_out,
         deadline,
         signer
       ) do
    sell_addr = Catalog.pool_address(sell)
    buy_addr = Catalog.pool_address(buy)
    wei = if Catalog.native?(sell), do: amt_in, else: 0
    sig = "exactInputSingle((address,address,int24,address,uint256,uint256,uint256,uint160))"

    if Catalog.native?(buy) do
      swap_call =
        Call.encode(sig, [
          {sell_addr, buy_addr, best.params.tick_spacing, best.router, deadline, amt_in, min_out,
           0}
        ])

      unwrap_call = Call.encode("unwrapWETH9(uint256,address)", [min_out, signer])

      DefiCodec.call_step(
        name,
        best.router,
        "multicall(bytes[])",
        [[swap_call, unwrap_call]],
        wei
      )
    else
      DefiCodec.call_step(
        name,
        best.router,
        sig,
        [{sell_addr, buy_addr, best.params.tick_spacing, signer, deadline, amt_in, min_out, 0}],
        wei
      )
    end
  end

  defp base_swap_step(
         name,
         %{kind: kind} = best,
         sell,
         buy,
         amt_in,
         min_out,
         deadline,
         signer
       )
       when kind in [:aerodrome_v2, :aerodrome_v2_two_hop] do
    sell_addr = Catalog.pool_address(sell)
    buy_addr = Catalog.pool_address(buy)

    routes =
      if kind == :aerodrome_v2_two_hop,
        do: best.params.routes,
        else: [{sell_addr, buy_addr, best.params.stable, best.params.factory}]

    cond do
      Catalog.native?(sell) ->
        DefiCodec.call_step(
          name,
          best.router,
          "swapExactETHForTokens(uint256,(address,address,bool,address)[],address,uint256)",
          [min_out, routes, signer, deadline],
          amt_in
        )

      Catalog.native?(buy) ->
        DefiCodec.call_step(
          name,
          best.router,
          "swapExactTokensForETH(uint256,uint256,(address,address,bool,address)[],address,uint256)",
          [amt_in, min_out, routes, signer, deadline]
        )

      true ->
        DefiCodec.call_step(
          name,
          best.router,
          "swapExactTokensForTokens(uint256,uint256,(address,address,bool,address)[],address,uint256)",
          [amt_in, min_out, routes, signer, deadline]
        )
    end
  end

  def formatted_balance(%{wallet_balance: bal, quote: %{sell: sell}}),
    do: Rpc.format_units(bal, sell.decimals)
end
