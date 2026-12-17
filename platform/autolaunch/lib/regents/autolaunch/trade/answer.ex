defmodule Regents.Autolaunch.Trade.Answer do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{DefiCodec, Rpc}
  alias Regents.Autolaunch.Trade.{Catalog, Quote, Steps}

  @refusals %{
    unknown_chain: {:unprocessable_entity, "Use chain base (8453) or robinhood (4663)."},
    unknown_asset:
      {:not_found,
       "That asset is not listed on this chain. Call autolaunch_trade_assets to inspect supported symbols and addresses."},
    same_asset: {:unprocessable_entity, "Sell and buy assets must be different."},
    invalid_amount:
      {:unprocessable_entity,
       "Send amount as a positive decimal string within the sell asset's decimals (for example \"100\" or \"0.25\")."},
    invalid_slippage:
      {:unprocessable_entity,
       "Send slippage_bps as a whole number between 1 and 1000 (default 50 = 0.50%)."},
    no_liquidity:
      {:unprocessable_entity, "No active pool quoted a positive output for that pair and size."},
    invalid_request:
      {:unprocessable_entity,
       "Send chain, sell, buy, and amount as text, plus optional slippage_bps (1..1000) and signer."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required: {:conflict, "This account has no wallet to act with."},
    authentication_required:
      {:unauthorized, "Sign in or call as a paired agent to prepare wallet steps."},
    chain_unavailable:
      {:service_unavailable, "The chain RPC could not be reached just now. Try again shortly."},
    invalid_chain_response:
      {:service_unavailable, "The chain RPC returned an unexpected answer. Try again shortly."},
    invalid_block_header:
      {:service_unavailable, "The chain RPC returned an unreadable block header."},
    wrong_chain:
      {:service_unavailable, "The configured RPC endpoint answered for another chain id."}
  }

  def assets(chain_filter \\ "all") do
    with {:ok, filter} <- Catalog.normalize_filter(chain_filter) do
      chains =
        if filter == :all,
          do: Catalog.active_chains(),
          else: Enum.filter(Catalog.active_chains(), &(&1 == filter))

      {:ok,
       %{
         chains: Enum.map(chains, &Catalog.chain_info/1),
         assets: chains |> Enum.flat_map(&Catalog.assets/1) |> Enum.map(&format_asset/1)
       }}
    end
  end

  def quote(params) do
    with {:ok, quoted} <- Quote.quote(params), do: {:ok, format_quote(quoted)}
  end

  def prepare(params, signer) do
    with {:ok, prepared} <- Steps.prepare(params, signer), do: {:ok, format_prepared(prepared)}
  end

  def prepare_for_actor(params, actor) do
    with {:ok, prepared} <- Steps.prepare_for_actor(params, actor),
         do: {:ok, format_prepared(prepared)}
  end

  def refusal(reason), do: Map.get(@refusals, reason, @refusals.chain_unavailable)

  def format_quote(q) do
    %{
      network: %{
        id: Atom.to_string(q.chain),
        chain_id: q.sell.chain_id,
        name: Catalog.chain_name(q.chain)
      },
      sell:
        q.sell
        |> Map.take([:symbol, :name, :address, :decimals])
        |> Map.merge(%{amount_units: Integer.to_string(q.amount_in), amount: q.formatted_in}),
      buy:
        q.buy
        |> Map.take([:symbol, :name, :address, :decimals])
        |> Map.merge(%{
          amount_units: Integer.to_string(q.best.amount_out),
          amount: q.best.formatted_out,
          min_amount_units: Integer.to_string(q.min_amount_out),
          min_amount: q.formatted_min_out
        }),
      slippage_bps: q.slippage_bps,
      execution_price: q.execution_price,
      inverse_price: q.inverse_price,
      best_route: format_venue(q.best),
      quotes: Enum.map(q.quotes, &format_venue/1),
      block: DefiCodec.block_summary(q.block)
    }
  end

  def format_prepared(p) do
    dec = p.quote.sell.decimals

    p.quote
    |> format_quote()
    |> Map.merge(%{
      signer: p.signer,
      approved: p.approved,
      blocked: format_blocked(p.blocked, p.quote),
      wallet: %{
        sell_balance_units: Integer.to_string(p.wallet_balance),
        sell_balance: Rpc.format_units(p.wallet_balance, dec),
        allowance_units: Integer.to_string(p.allowance),
        allowance: Rpc.format_units(p.allowance, dec)
      },
      chain: p.chain,
      simulation: Map.get(p, :simulation),
      steps: p.steps
    })
  end

  defp format_asset(a),
    do:
      a
      |> Map.take([:chain_id, :symbol, :name, :address, :decimals, :category])
      |> Map.put(:chain, Atom.to_string(a.chain))

  defp format_venue(v) do
    base =
      v
      |> Map.take([:venue_id, :protocol, :label, :router, :bps_vs_best, :gas_estimate])
      |> Map.merge(%{
        amount_out_units: Integer.to_string(v.amount_out),
        amount_out: v.formatted_out,
        path_symbols: Map.get(v.params, :path_symbols)
      })

    cond do
      v.kind == :robinhood_two_hop ->
        Map.put(base, :intermediate, %{symbol: "USDG", amount: v.params.formatted_usdg_out})

      v.kind == :base_cross_two_hop ->
        Map.put(base, :intermediate, %{
          symbol: v.params.mid_symbol,
          amount: v.params.formatted_mid_out
        })

      v.kind in [:uniswap_v3_two_hop, :aerodrome_v2_two_hop] ->
        Map.put(base, :intermediate, %{symbol: v.params.mid_symbol})

      true ->
        base
    end
  end

  defp format_blocked(nil, _), do: nil

  defp format_blocked(:not_enough_balance, q) do
    %{
      code: "not_enough_balance",
      message:
        "This wallet holds less #{q.sell.symbol} on #{Catalog.chain_name(q.chain)} than this swap requires."
    }
  end
end
