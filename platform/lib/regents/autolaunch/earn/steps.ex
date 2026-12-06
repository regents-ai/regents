defmodule Regents.Autolaunch.Earn.Steps do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Client, DefiCodec}
  alias Regents.Autolaunch.Earn.{Catalog, Chain, States}

  @type prepared :: map()

  def prepare(%{product: id, kind: kind} = request, signer) do
    with {:ok, product} <- Catalog.product(id),
         {:ok, asked} <- asked(kind, request),
         {:ok, lab} <- Catalog.lab(product),
         {:ok, terms, holding} <- Chain.read(product, lab, signer) do
      {:ok,
       kind
       |> built(asked, product, terms, holding)
       |> Map.merge(%{
         kind: kind,
         product: product,
         chain: Client.chain(lab),
         terms: terms,
         holding: holding
       })}
    end
  end

  defp asked(:deposit, %{amount: units} = req) when is_integer(units) and units > 0,
    do: if(req[:everything] == true, do: {:error, :invalid_amount}, else: {:ok, units})

  defp asked(:withdraw, %{everything: true} = req),
    do:
      if(is_nil(req[:amount]),
        do: {:ok, States.withdrawal(:everything)},
        else: {:error, :invalid_amount}
      )

  defp asked(:withdraw, %{amount: units}) when is_integer(units) and units > 0,
    do: {:ok, States.withdrawal(units)}

  defp asked(_, _), do: {:error, :invalid_amount}

  defp built(:deposit, units, product, terms, holding) do
    blocked =
      States.blocked(%{
        kind: :deposit,
        status: terms.status,
        units: units,
        funds: holding.usdc,
        capacity: terms.capacity
      })

    %{
      withdrawal: nil,
      units: units,
      approved: States.readiness(units, holding.allowance) == :approved,
      blocked: reason(blocked),
      steps: [
        approval_step(product, units),
        deposit_call(Catalog.kind(product), product, units, holding.wallet)
      ]
    }
  end

  defp built(:withdraw, withdrawal, product, terms, holding) do
    blocked =
      States.blocked(%{
        kind: :withdraw,
        status: terms.status,
        position: holding.position,
        withdrawal: withdrawal,
        liquidity: terms.available
      })

    %{
      withdrawal: withdrawal,
      units: States.withdrawn(withdrawal, holding.balance),
      approved: true,
      blocked: reason(blocked),
      steps: [withdraw_call(Catalog.kind(product), product, withdrawal, holding)]
    }
  end

  defp approval_step(product, units) do
    name = if product.asset == "USDC", do: "usdc_approval", else: "asset_approval"
    DefiCodec.approve_step(name, product.asset_address, product.pool, units)
  end

  defp deposit_call(:aave_v3, p, units, wallet),
    do:
      DefiCodec.call_step("supply", p.pool, "supply(address,uint256,address,uint16)", [
        p.asset_address,
        units,
        wallet,
        0
      ])

  defp deposit_call(:erc4626, p, units, wallet),
    do: DefiCodec.call_step("supply", p.pool, "deposit(uint256,address)", [units, wallet])

  defp deposit_call(:compound_v3, p, units, _wallet),
    do: DefiCodec.call_step("supply", p.pool, "supply(address,uint256)", [p.asset_address, units])

  defp withdraw_call(:aave_v3, p, withdrawal, h),
    do:
      DefiCodec.call_step("withdraw", p.pool, "withdraw(address,uint256,address)", [
        p.asset_address,
        States.withdraw_units(withdrawal),
        h.wallet
      ])

  defp withdraw_call(:erc4626, p, :everything, h),
    do:
      DefiCodec.call_step("withdraw", p.pool, "redeem(uint256,address,address)", [
        Map.get(h, :shares, 0),
        h.wallet,
        h.wallet
      ])

  defp withdraw_call(:erc4626, p, {:amount, units}, h),
    do:
      DefiCodec.call_step("withdraw", p.pool, "withdraw(uint256,address,address)", [
        units,
        h.wallet,
        h.wallet
      ])

  defp withdraw_call(:compound_v3, p, withdrawal, _h),
    do:
      DefiCodec.call_step("withdraw", p.pool, "withdraw(address,uint256)", [
        p.asset_address,
        States.withdraw_units(withdrawal)
      ])

  defp reason(:ok), do: nil
  defp reason({:blocked, reason}), do: reason
end
