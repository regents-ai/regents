defmodule Regents.Autolaunch.Earn.Answer do
  @moduledoc false
  alias Regents.Autolaunch.Chain.DefiCodec
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Catalog, Refused}

  @ray 10 ** 27

  @blocked %{
    market_inactive: "This market is not active, so it takes no deposits and lets nothing out.",
    market_paused:
      "This market is paused, so nothing can be deposited or withdrawn until it resumes.",
    market_frozen:
      "This market is frozen: it takes no new deposits, and every balance can still be withdrawn.",
    not_enough_usdc: "This wallet holds less of this asset than this deposit.",
    over_supply_cap: "This deposit would take the market past its supply cap.",
    over_balance: "This is more than the wallet's balance in this market.",
    not_available_now:
      "The market has less liquidity available right now than this withdrawal; it frees up as borrowers repay."
  }

  def products(read) do
    with {:ok, entries} <- unwrap_entries(read) do
      sorted =
        entries
        |> Enum.sort_by(fn %{terms: t} -> {if(t.status == :open, do: 0, else: 1), -t.rate} end)
        |> Enum.map(&product/1)

      {:ok, %{products: sorted}}
    end
  end

  def positions(read) do
    with {:ok, held} <- unwrap_entries(read) do
      {:ok,
       %{
         wallet: held |> hd() |> get_in([:holding, :wallet]),
         positions: Enum.map(held, &position/1)
       }}
    end
  end

  defp unwrap_entries(read) do
    case for({:ok, entry} <- read, do: entry) do
      [] ->
        case Enum.find(read, &match?({:error, _}, &1)) do
          {:error, error} -> refused(error)
          nil -> {:error, Refused.exception(reason: :earn_unavailable)}
        end

      entries ->
        {:ok, entries}
    end
  end

  def quote({:ok, p}), do: {:ok, previewed(p)}
  def quote({:error, error}), do: refused(error)

  def prepare({:ok, p}),
    do: {:ok, p |> previewed() |> Map.merge(%{chain: p.chain, steps: p.steps})}

  def prepare({:error, error}), do: refused(error)

  def rebalance({:ok, r}) do
    {:ok,
     %{
       kind: :rebalance,
       from_product: identity(r.from_product, r.from_terms),
       to_product: identity(r.to_product, r.to_terms),
       signer: r.signer,
       amount: r.units,
       everything: r.everything,
       approved: r.approved,
       blocked: blocked(r.blocked),
       rates: %{
         from_yearly_percent: yearly_percent(r.from_terms.rate),
         to_yearly_percent: yearly_percent(r.to_terms.rate)
       },
       chain: r.chain,
       steps: r.steps,
       block: DefiCodec.block_summary(r.to_terms.block)
     }}
  end

  def rebalance({:error, error}), do: refused(error)

  def aave_repay({:ok, r}) do
    {:ok,
     %{
       kind: :aave_repay,
       protocol: "Aave V3",
       pool: r.pool,
       asset: r.product.asset,
       asset_address: r.product.asset_address,
       decimals: r.product.decimals,
       signer: r.signer,
       amount: r.units,
       formatted_amount: r.formatted_amount,
       approved: r.approved,
       blocked: blocked(r.blocked),
       wallet: %{
         asset_balance: r.wallet_balance,
         allowance: r.allowance
       },
       chain: r.chain,
       steps: r.steps,
       block: DefiCodec.block_summary(r.block)
     }}
  end

  def aave_repay({:error, error}), do: refused(error)

  def blocked(nil), do: nil
  def blocked(reason), do: %{code: reason, message: Map.fetch!(@blocked, reason)}

  def yearly_percent(rate) do
    h = div(rate * 10_000, @ray)
    "#{div(h, 100)}.#{h |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")}"
  end

  defp product(%{product: p, terms: t}) do
    base_rate = Map.get(t, :base_rate, t.rate)
    reward_rate = Map.get(t, :reward_rate, 0)

    p
    |> identity(t)
    |> Map.merge(%{
      decimals: p.decimals,
      status: t.status,
      rate_now: %{
        ray: Integer.to_string(t.rate),
        yearly_percent: yearly_percent(t.rate),
        base_yearly_percent: yearly_percent(base_rate),
        reward_yearly_percent: yearly_percent(reward_rate)
      },
      supplied: t.supplied,
      available: t.available,
      supply_cap: if(t.cap == 0, do: nil, else: t.cap),
      capacity: capacity(t.capacity),
      block: DefiCodec.block_summary(t.block),
      risks: Catalog.risks(p)
    })
  end

  defp position(%{product: p, terms: t, holding: h}) do
    %{
      product: identity(p, t),
      position: position_name(h.position),
      balance: h.balance,
      usdc: h.usdc,
      asset_balance: h.usdc,
      allowance: h.allowance,
      block: DefiCodec.block_summary(t.block)
    }
  end

  defp previewed(%{product: p, terms: t, holding: h} = prep) do
    %{
      kind: prep.kind,
      product: identity(p, t),
      signer: prep.signer,
      amount: prep.units,
      everything: prep.withdrawal == :everything,
      approved: prep.approved,
      blocked: blocked(prep.blocked),
      wallet: %{
        balance: h.balance,
        position: position_name(h.position),
        usdc: h.usdc,
        asset_balance: h.usdc,
        allowance: h.allowance
      },
      market: %{status: t.status, available: t.available, capacity: capacity(t.capacity)},
      block: DefiCodec.block_summary(t.block)
    }
  end

  defp identity(p, t) do
    p
    |> Map.take([:id, :chain_id, :protocol, :market, :asset, :pool, :asset_address])
    |> Map.merge(%{
      chain_name: Catalog.chain_name(p),
      kind: Atom.to_string(Catalog.kind(p)),
      market_token: t.a_token
    })
  end

  defp capacity(:uncapped), do: nil
  defp capacity({:left, left}), do: left
  defp capacity(:full), do: 0
  defp position_name(:none), do: :none
  defp position_name({:held, _}), do: :held
  defp refused(error), do: {:error, Refused.exception(reason: Earn.reason(error))}
end
