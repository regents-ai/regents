defmodule RegentsWeb.Autolaunch.EarnAnswer do
  @moduledoc false
  alias Regents.Autolaunch.Earn
  alias RegentsWeb.Autolaunch.ApiError

  @own_refusals %{
    unknown_product: {:not_found, "There is no Earn product with that id."},
    rebalance_asset_mismatch:
      {:unprocessable_entity,
       "Rebalance source and destination must be different vaults with the same asset on the same chain."},
    native_eth_unsupported:
      {:unprocessable_entity,
       "from_native_eth is only supported for deposits into Base WETH vaults."},
    invalid_amount:
      {:unprocessable_entity,
       "Send amount as a whole number of the asset's smallest units above zero, or, to withdraw the whole balance, everything as true and no amount."},
    invalid_request:
      {:unprocessable_entity,
       "Send only the documented fields: product, kind and signer as text, amount as a whole number, and everything or from_native_eth as true or false."},
    earn_unavailable: {:service_unavailable, "Earn is not available right now."}
  }

  def valid_amount_field?(v) when is_integer(v), do: true
  def valid_amount_field?(v) when is_binary(v), do: Regex.match?(~r/\A[1-9][0-9]{0,30}\z/, v)
  def valid_amount_field?(_), do: false

  def send(conn, res),
    do: ApiError.send_map(conn, res, refusals(), &Earn.reason/1, &amount_hint/1)

  def refuse(conn, reason), do: ApiError.refuse_map(conn, refusals(), reason, &amount_hint/1)
  def body(reason), do: ApiError.body_map(refusals(), reason, &amount_hint/1)

  defp refusals,
    do:
      ApiError.shared_refusals(
        "Earn could not be read from the chain just now.",
        nil,
        [],
        @own_refusals
      )

  def input(%{"product" => product, "kind" => kind} = body) do
    if Enum.all?(body, &valid_field?/1),
      do: {:ok, product, kind, Map.drop(body, ["product", "kind"])},
      else: :error
  end

  def input(_), do: :error

  def rebalance_input(%{"from_product" => from, "to_product" => to} = body) do
    if Enum.all?(body, &valid_rebalance_field?/1),
      do: {:ok, from, to, Map.drop(body, ["from_product", "to_product"])},
      else: :error
  end

  def rebalance_input(_), do: :error

  def aave_repay_input(%{"asset" => asset, "amount" => amount} = body) do
    if Enum.all?(body, &valid_repay_field?/1),
      do: {:ok, asset, amount, Map.drop(body, ["asset", "amount"])},
      else: :error
  end

  def aave_repay_input(_), do: :error

  defp valid_field?({k, v}) when k in ["product", "kind", "signer"], do: is_binary(v)
  defp valid_field?({"amount", v}), do: valid_amount_field?(v)
  defp valid_field?({"everything", v}), do: is_boolean(v)
  defp valid_field?({"from_native_eth", v}), do: is_boolean(v)
  defp valid_field?(_), do: false

  defp valid_rebalance_field?({k, v}) when k in ["from_product", "to_product", "signer"],
    do: is_binary(v)

  defp valid_rebalance_field?({"amount", v}), do: valid_amount_field?(v)
  defp valid_rebalance_field?({"everything", v}), do: is_boolean(v)
  defp valid_rebalance_field?(_), do: false

  defp valid_repay_field?({k, v}) when k in ["asset", "signer"], do: is_binary(v)
  defp valid_repay_field?({"amount", v}), do: valid_amount_field?(v)
  defp valid_repay_field?(_), do: false

  defp amount_hint(r) when r in [:invalid_amount, :invalid_request],
    do:
      "Use the asset’s smallest units. For a full withdrawal, send everything as true and omit amount."

  defp amount_hint(_), do: nil
end
