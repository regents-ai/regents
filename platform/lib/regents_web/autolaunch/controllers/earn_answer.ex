defmodule RegentsWeb.Autolaunch.EarnAnswer do
  @moduledoc false

  import Phoenix.Controller, only: [json: 2]

  alias Regents.Autolaunch.Earn
  alias RegentsWeb.Autolaunch.ApiError

  @chain_unavail {:service_unavailable, "Earn could not be read from the chain just now."}

  @refusals %{
    unknown_product: {:not_found, "There is no Earn product with that id."},
    invalid_amount:
      {:unprocessable_entity,
       "Send amount as a whole number of the asset's smallest units above zero, or, to withdraw the whole balance, everything as true and no amount."},
    invalid_request:
      {:unprocessable_entity,
       "Send only the documented fields: product, kind and signer as text, amount as a whole number, and everything as true or false."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required: {:conflict, "This account has no wallet to act with."},
    authentication_required: {:unauthorized, "Nobody is signed in on this site in this browser."},
    earn_unavailable: {:service_unavailable, "Earn is not available right now."},
    chain_unavailable: @chain_unavail,
    invalid_chain_response: @chain_unavail,
    invalid_block_header: @chain_unavail,
    wrong_chain: @chain_unavail
  }

  @doc false
  def valid_amount_field?(v) when is_integer(v), do: true
  def valid_amount_field?(v) when is_binary(v), do: Regex.match?(~r/\A[1-9][0-9]{0,30}\z/, v)
  def valid_amount_field?(_), do: false

  def send(conn, {:ok, answer}), do: json(conn, %{data: answer})
  def send(conn, {:error, error}), do: refuse(conn, Earn.reason(error))

  def refuse(conn, reason) do
    {status, message} = Map.fetch!(@refusals, reason)
    ApiError.send(conn, status, Atom.to_string(reason), message, amount_hint(reason))
  end

  def body(reason) do
    {_, message} = Map.fetch!(@refusals, reason)
    ApiError.body(Atom.to_string(reason), message, amount_hint(reason))
  end

  def input(%{"product" => product, "kind" => kind} = body) do
    if Enum.all?(body, &valid_field?/1),
      do: {:ok, product, kind, Map.drop(body, ["product", "kind"])},
      else: :error
  end

  def input(_), do: :error

  defp valid_field?({k, v}) when k in ["product", "kind", "signer"], do: is_binary(v)
  defp valid_field?({"amount", v}), do: valid_amount_field?(v)
  defp valid_field?({"everything", v}), do: is_boolean(v)
  defp valid_field?(_), do: false

  defp amount_hint(r) when r in [:invalid_amount, :invalid_request],
    do:
      "Use the asset’s smallest units. For a full withdrawal, send everything as true and omit amount."

  defp amount_hint(_), do: nil
end
