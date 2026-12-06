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
  defp valid_field?({k, v}) when k in ["product", "kind", "signer"], do: is_binary(v)
  defp valid_field?({"amount", v}), do: valid_amount_field?(v)
  defp valid_field?({"everything", v}), do: is_boolean(v)
  defp valid_field?({"from_native_eth", v}), do: is_boolean(v)
  defp valid_field?(_), do: false

  defp amount_hint(r) when r in [:invalid_amount, :invalid_request],
    do:
      "Use the asset’s smallest units. For a full withdrawal, send everything as true and omit amount."

  defp amount_hint(_), do: nil
end
