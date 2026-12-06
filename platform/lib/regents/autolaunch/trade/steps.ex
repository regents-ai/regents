defmodule Regents.Autolaunch.Trade.Steps do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Rpc}
  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Trade.Quote

  @deadline_seconds 600
  @type prepared :: map()

  def prepare_for_actor(request, actor) when is_map(request) do
    with {:ok, signer} <- Signer.step_wallet(actor, request[:signer]),
         do: prepare(Map.delete(request, :signer), signer)
  end

  def prepare(request, signer) when is_map(request) and is_binary(signer) do
    with {:ok, quoted} <- Quote.quote(request),
         {:ok, bal, allow} <- read_wallet(quoted, signer) do
      {:ok,
       %{
         quote: quoted,
         signer: signer,
         chain: Client.chain(quoted.lab),
         wallet_balance: bal,
         allowance: allow,
         approved: allow >= quoted.amount_in,
         blocked: if(bal < quoted.amount_in, do: :not_enough_balance),
         steps: build_steps(quoted, signer)
       }}
    end
  end

  defp read_wallet(quoted, signer) do
    reads = [
      {quoted.sell.address, RegentChain.Call.encode("balanceOf(address)", [signer])},
      {quoted.sell.address,
       RegentChain.Call.encode("allowance(address,address)", [signer, quoted.best.router])}
    ]

    with {:ok, [bal, allow]} <- DefiCodec.amounts(reads, quoted.block, quoted.rpc_opts),
         do: {:ok, bal, allow}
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

  defp build_steps(%{best: best} = q, signer) do
    [
      DefiCodec.approve_step("token_approval", q.sell.address, best.router, q.amount_in),
      swap_step(best.kind, q, signer)
    ]
  end

  defp swap_step(:uniswap_v3, %{best: best} = q, signer) do
    DefiCodec.call_step(
      "swap",
      best.router,
      "exactInputSingle((address,address,uint24,address,uint256,uint256,uint160))",
      [{q.sell.address, q.buy.address, best.params.fee, signer, q.amount_in, q.min_amount_out, 0}]
    )
  end

  defp swap_step(:aerodrome_cl, %{best: best} = q, signer) do
    DefiCodec.call_step(
      "swap",
      best.router,
      "exactInputSingle((address,address,int24,address,uint256,uint256,uint256,uint160))",
      [
        {q.sell.address, q.buy.address, best.params.tick_spacing, signer,
         q.block.timestamp + @deadline_seconds, q.amount_in, q.min_amount_out, 0}
      ]
    )
  end

  defp swap_step(:aerodrome_v2, %{best: best} = q, signer) do
    route = [{q.sell.address, q.buy.address, best.params.stable, best.params.factory}]

    DefiCodec.call_step(
      "swap",
      best.router,
      "swapExactTokensForTokens(uint256,uint256,(address,address,bool,address)[],address,uint256)",
      [q.amount_in, q.min_amount_out, route, signer, q.block.timestamp + @deadline_seconds]
    )
  end

  defp swap_step(:robinhood_direct, %{best: best} = q, signer) do
    DefiCodec.call_step(
      "swap",
      best.router,
      "swapExactIn(address,address,uint256,uint256,address)",
      [q.sell.address, q.buy.address, q.amount_in, q.min_amount_out, signer]
    )
  end

  def formatted_balance(%{wallet_balance: bal, quote: %{sell: sell}}),
    do: Rpc.format_units(bal, sell.decimals)
end
