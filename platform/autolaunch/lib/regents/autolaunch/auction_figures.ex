defmodule Regents.Autolaunch.AuctionFigures do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.LabAbi

  def read_terms(%{floor_price: f, token_supply: %Decimal{} = s}, _, _, _) when is_binary(f),
    do: {:ok, %{floor_price: f, token_supply: s}}

  def read_terms(%{auction_address: a}, price, block, opts) do
    with {:ok, floor} <- Rpc.call_uint(a, LabAbi.selector("floorPrice()"), block, opts),
         {:ok, tok} <- Rpc.call_address(a, LabAbi.selector("token()"), block, opts),
         {:ok, sup} <- Rpc.call_uint(tok, LabAbi.selector("totalSupply()"), block, opts) do
      {:ok,
       %{floor_price: price.(floor), token_supply: sup |> Rpc.format_units(18) |> Decimal.new()}}
    end
  end

  def minimum(auction), do: auction |> minimum_units() |> Decimal.new()

  def minimum_units(%{required_currency_raised: required, quote_token_decimals: decimals}),
    do: required |> String.to_integer() |> Kernel.+(1) |> Rpc.format_units(decimals)

  def percent_met(%{currency_raised: %Decimal{} = raised} = auction) do
    minimum = minimum(auction)

    if Decimal.gt?(minimum, 0),
      do:
        raised
        |> Decimal.div(minimum)
        |> Decimal.mult(100)
        |> Decimal.round(0, :down)
        |> Decimal.to_integer()
        |> min(100)
  end

  def percent_met(_auction), do: nil

  @closing_seconds 30 * 60

  def minimum_warning_from(
        %{state: :active, estimated_end_at: %DateTime{} = end_at, bid_volume: %Decimal{} = bids} =
          auction
      ) do
    if Decimal.lt?(bids, minimum(auction)), do: DateTime.add(end_at, -@closing_seconds)
  end

  def minimum_warning_from(_auction), do: nil
  def token_allocation(%{kind: :agent}), do: Decimal.new(20_000_000_000)
  def token_allocation(%{kind: :stocks, contracts_version: :v1}), do: Decimal.new(800_000_000)

  def token_allocation(%{kind: :stocks, contracts_version: version}) when version in [:v2, :v3],
    do: Decimal.new(497_500_000)

  @price_digits 18

  def stated(nil), do: nil
  def stated(value) when is_binary(value), do: stated(Decimal.new(value, max_digits: :infinity))

  def stated(%Decimal{coef: coef, exp: exp} = value) do
    if Decimal.eq?(value, 0) do
      "0"
    else
      places = @price_digits - length(Integer.digits(coef)) - exp

      value
      |> Decimal.round(places, :ceiling)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
    end
  end
end
