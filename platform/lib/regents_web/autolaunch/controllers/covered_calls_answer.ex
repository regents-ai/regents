defmodule RegentsWeb.Autolaunch.CoveredCallsAnswer do
  @moduledoc false

  import Phoenix.Controller, only: [json: 2]

  alias Regents.Autolaunch.CoveredCalls
  alias RegentsWeb.Autolaunch.ApiError

  @integer_fields ~w(listing_id bid_id amount strike_per_token premium_per_token expiry)
  @quote_fields ~w(expiry amount strike_per_token premium_per_token)
  @chain_unavail {:service_unavailable,
                  "Covered calls could not be read from the chain just now."}
  @site_unavail {:service_unavailable, "Covered calls are not available on this site right now."}

  @refusals %{
    unknown_market: {:not_found, "There is no covered-call market for that stock."},
    unknown_listing: {:not_found, "There is no listing with that number on this market."},
    unknown_bid: {:not_found, "There is no bid with that number on this market."},
    invalid_amount: {:unprocessable_entity, "Send each amount as a whole number above zero."},
    expiry_not_offered:
      {:unprocessable_entity,
       "The expiry must be one of the next four a quote offers: Fridays at 21:00 UTC, given as Unix time in seconds, leaving out any Friday the US stock market is shut or closes early."},
    expiry_passed: {:unprocessable_entity, "That expiry has already passed."},
    invalid_request:
      {:unprocessable_entity,
       "Send only the documented fields: kind as text, a signer address as text, and every amount, listing, bid and expiry as a whole number."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required: {:conflict, "This account has no wallet to act with."},
    authentication_required: {:unauthorized, "Nobody is signed in on this site in this browser."},
    price_unavailable:
      {:service_unavailable,
       "The stock's reference price is not available right now, so no premium is suggested."},
    chain_unavailable: @chain_unavail,
    invalid_chain_response: @chain_unavail,
    invalid_block_header: @chain_unavail,
    wrong_chain: @chain_unavail,
    covered_calls_off: {:not_found, "Covered calls are not enabled on this site."},
    covered_calls_deployment_missing: @site_unavail,
    base_deployment_mismatch: @site_unavail,
    missing_deployment_id: @site_unavail
  }

  def send(conn, {:ok, answer}), do: json(conn, %{data: answer})
  def send(conn, {:error, error}), do: refuse(conn, reason(error))

  def refuse(conn, reason) do
    {status, message} = Map.fetch!(@refusals, reason)
    ApiError.send(conn, status, Atom.to_string(reason), message, amount_hint(reason))
  end

  def body(reason) do
    {_, message} = Map.fetch!(@refusals, reason)
    ApiError.body(Atom.to_string(reason), message, amount_hint(reason))
  end

  def quote_input(body) do
    if Enum.all?(body, fn {k, v} -> k in @quote_fields and is_integer(v) end),
      do: {:ok, body},
      else: :error
  end

  def prepare_input(%{"kind" => kind} = body) when is_binary(kind) do
    if Enum.all?(body, &prepare_field?/1), do: {:ok, Map.delete(body, "kind")}, else: :error
  end

  def prepare_input(_), do: :error

  defp amount_hint(r) when r in [:invalid_amount, :invalid_request],
    do: "Use raw stock units for size and micro-USDC (6 decimals) for strike and premium."

  defp amount_hint(_), do: nil
  defp prepare_field?({k, v}) when k in ["kind", "signer"], do: is_binary(v)
  defp prepare_field?({k, v}) when k in @integer_fields, do: is_integer(v)
  defp prepare_field?(_), do: false
  defp reason(%Ash.Error.Invalid{}), do: :invalid_request
  defp reason(error), do: CoveredCalls.reason(error)
end
