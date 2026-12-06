defmodule Regents.Autolaunch.AuctionBook do
  @moduledoc false
  alias Regents.Autolaunch.{BidActions, BidPrice}
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{Lab, LaunchChain}
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.LabRpc
  alias Regents.Autolaunch.Robinhood.BlockClock
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  @type standing :: :in | :sharing | :outbid

  def base(%{auction_address: address, quote_token_decimals: decimals} = auction)
      when is_binary(address) do
    with {:ok, opts} <- base_opts(auction),
         {:ok, block} <- Rpc.latest_block(opts),
         do: read(address, decimals, {block, block.number}, opts)
  end

  def base(_auction), do: {:error, :no_auction_contract}

  def opening(%{auction_address: address} = auction) when is_binary(address) do
    with {:ok, opts} <- base_opts(auction),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, start} <- uint(address, "startBlock()", block, opts),
         do: {:ok, opens_at(block, start)}
  end

  defp opens_at(%{number: number}, start) when number + 1 >= start, do: nil

  defp opens_at(%{number: number, timestamp: seconds}, start),
    do:
      seconds
      |> DateTime.from_unix!()
      |> DateTime.add(round(LaunchChain.seconds(:base, start - 1 - number)))

  def robinhood(address) when is_binary(address) do
    with {:ok, config} <- RobinhoodLab.current(),
         opts = RobinhoodLab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, currency} <- Rpc.call_uint(address, LabAbi.selector("currency()"), block, opts),
         {:ok, currency} <- Abi.word_address(currency),
         {:ok, decimals} <- Rpc.call_uint(currency, LabAbi.selector("decimals()"), block, opts),
         {:ok, clock} <- BlockClock.read(block, opts) do
      read(address, decimals, {block, clock}, opts)
    else
      :error -> {:error, :invalid_chain_response}
      error -> error
    end
  end

  def standing(price_q96, %{clearing_q96: clearing}) when price_q96 > clearing, do: :in
  def standing(price_q96, %{clearing_q96: price_q96}), do: :sharing
  def standing(_price_q96, _book), do: :outbid

  def bid_standing(%{max_price: max_price}, %{quote_token_decimals: decimals}, book) do
    {:ok, price_q96} = BidActions.price_q96(max_price, decimals)
    standing(price_q96, book)
  end

  def outlook(amount, max_price, %{price_to_beat_q96: to_beat, decimals: decimals} = book)
      when is_integer(to_beat) do
    case BidActions.price_q96(max_price, decimals) do
      {:ok, price_q96} when price_q96 >= to_beat ->
        %{
          reaches?: true,
          about: tokens(amount, plain(BidPrice.decimal(book.clearing_q96, decimals))),
          at_least: tokens(amount, plain(max_price))
        }

      {:ok, _below} ->
        %{reaches?: false}

      {:error, _unreadable} ->
        nil
    end
  end

  def outlook(_amount, _max_price, _book), do: nil

  defp tokens(amount, price) do
    amount = String.trim(amount)

    if String.match?(amount, ~r/\A(?:\d+(?:\.\d+)?|\.\d+)\z/) and Decimal.gt?(plain(amount), 0),
      do:
        amount
        |> plain()
        |> Decimal.div(price)
        |> Decimal.normalize()
        |> Decimal.to_string(:normal)
  end

  defp plain(typed), do: Decimal.new(String.trim(typed), max_digits: :infinity)

  def read(address, decimals, {block, clock}, opts) do
    with {:ok, spacing} <- uint(address, "tickSpacing()", block, opts),
         {:ok, cap} <- uint(address, "MAX_BID_PRICE()", block, opts),
         {:ok, start} <- uint(address, "startBlock()", block, opts),
         {:ok, clearing} <- clearing(address, start, {block, clock}, opts) do
      to_beat = (div(clearing, spacing) + 1) * spacing

      {:ok,
       %{
         block: block,
         clearing_q96: clearing,
         clearing: BidPrice.decimal(clearing, decimals),
         decimals: decimals,
         tick_spacing_q96: spacing,
         max_bid_price_q96: cap,
         price_to_beat_q96: if(to_beat <= cap, do: to_beat),
         price_to_beat: if(to_beat <= cap, do: entered(to_beat, spacing, decimals))
       }}
    end
  end

  defp clearing(address, start, {block, clock}, opts) when clock < start,
    do: uint(address, "clearingPrice()", block, opts)

  defp clearing(address, _start, {block, _clock}, opts) do
    with {:ok, [clearing | _checkpoint]} <-
           Rpc.call_words(address, LabAbi.selector("checkpoint()"), block, 6, opts),
         do: {:ok, clearing}
  end

  defp uint(address, signature, block, opts),
    do: Rpc.call_uint(address, LabAbi.selector(signature), block, opts)

  def typed(q96, %{tick_spacing_q96: spacing, decimals: decimals}),
    do: entered(q96, spacing, decimals)

  defp entered(q96, spacing, decimals) do
    exact = exact(q96, decimals)

    Enum.find_value(Stream.iterate(1, &(&1 + 1)), fn digits ->
      typed = rounded_up(exact, digits)
      {:ok, typed_q96} = BidActions.price_q96(typed, decimals)
      if div(typed_q96, spacing) * spacing == q96, do: typed
    end)
  end

  defp exact(q96, decimals),
    do: {q96 * Integer.pow(5, 96) * Integer.pow(10, 18), -(96 + decimals)}

  defp rounded_up({coef, exp}, digits) do
    cut = max(length(Integer.digits(coef)) - digits, 0)
    unit = Integer.pow(10, cut)
    kept = if rem(coef, unit) > 0, do: div(coef, unit) + 1, else: div(coef, unit)
    kept |> trimmed(exp + cut) |> Decimal.to_string(:normal)
  end

  defp trimmed(coef, exp) when coef > 0 and rem(coef, 10) == 0,
    do: trimmed(div(coef, 10), exp + 1)

  defp trimmed(coef, exp), do: Decimal.new(1, coef, exp)

  def base_opts(%{kind: :agent}) do
    with {:ok, config} <- Lab.current(),
         do: {:ok, LabRpc.opts(config, "autolaunch auction book")}
  end

  def base_opts(%{kind: :stocks}) do
    with {:ok, config} <- StocksLab.current(),
         do: {:ok, StocksLab.rpc_opts(config, "autolaunch auction book")}
  end
end
