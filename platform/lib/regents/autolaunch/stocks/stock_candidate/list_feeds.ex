defmodule Regents.Autolaunch.Stocks.StockCandidate.ListFeeds do
  @moduledoc false

  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Stocks.Assets

  @directory "https://reference-data-directory.vercel.app"
  @lists %{
    8453 => {"feeds-ethereum-mainnet-base-1.json", :coinbase},
    4663 => {"feeds-robinhood-mainnet.json", :robinhood}
  }
  @most_stock_feeds 200
  @most_bytes 4_000_000
  @actor %Regents.Account.Actors.System{}

  def run do
    for %{launchpad: lp, chain_id: cid} <- Launchpads.configured(),
        lp in [:base_memestock, :robinhood_memestock],
        is_map_key(@lists, cid) do
      list(cid)
    end
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  defp list(cid) do
    {file, issuer} = Map.fetch!(@lists, cid)

    with {:ok, feeds} <- stock_feeds(file, issuer),
         {:ok, stocks} <- Regents.Autolaunch.chain_stocks(cid, actor: @actor),
         {:ok, listed} <- Regents.Autolaunch.chain_stock_candidates(cid, actor: @actor) do
      admitted = for %{admitted: true, symbol: s} <- stocks, do: Assets.ticker(s)
      wanted = Map.drop(feeds, admitted)

      kept =
        for {t, f} <- wanted,
            do:
              Regents.Autolaunch.list_stock_candidate(%{chain_id: cid, ticker: t, feed: f},
                actor: @actor
              )

      removed =
        for c <- listed,
            not is_map_key(wanted, c.ticker),
            do: Regents.Autolaunch.unlist_stock_candidate(c, actor: @actor)

      Enum.find(kept ++ removed, :ok, &match?({:error, _}, &1))
    end
  end

  defp stock_feeds(file, issuer) do
    case Req.get("#{@directory}/#{file}",
           headers: [accept: "application/json"],
           redirect: false,
           connect_options: [timeout: 5_000],
           receive_timeout: 15_000,
           retry: :transient,
           retry_delay: &(&1 * 30_000 + 30_000),
           max_retries: 2,
           retry_log_level: false,
           compressed: false,
           raw: true,
           into: &taken/2
         ) do
      {:ok, %{status: 200, body: body}} when byte_size(body) <= @most_bytes ->
        decoded(body, issuer)

      {:ok, %{status: 200}} ->
        {:error, :answer_too_large}

      {:ok, %{status: s}} ->
        {:error, {:status, s}}

      {:error, e} ->
        {:error, Exception.message(e)}
    end
  end

  defp taken({:data, data}, {req, resp}) do
    resp = update_in(resp.body, &(&1 <> data))
    if byte_size(resp.body) > @most_bytes, do: {:halt, {req, resp}}, else: {:cont, {req, resp}}
  end

  defp decoded(body, issuer) do
    case Jason.decode(body) do
      {:ok, feeds} when is_list(feeds) -> named(feeds, issuer)
      _ -> {:error, :unexpected_answer}
    end
  end

  defp named(feeds, issuer) do
    found =
      for %{"name" => name, "proxyAddress" => proxy} = f <- feeds,
          is_binary(name) and is_binary(proxy),
          t = ticker(issuer, name, f["assetName"]),
          addr = String.downcase(proxy),
          addr =~ ~r/\A0x[0-9a-f]{40}\z/,
          into: %{},
          do: {t, addr}

    case map_size(found) do
      0 -> {:error, :no_stock_feed_listed}
      n when n > @most_stock_feeds -> {:error, :too_many_stock_feeds}
      _ -> {:ok, found}
    end
  end

  defp ticker(:coinbase, "Coinbase " <> l, _), do: plain(l) || priced_in_usd(l)
  defp ticker(:robinhood, "Robinhood " <> p, _), do: priced_in_usd(p)

  defp ticker(:robinhood, p, a) when is_binary(a),
    do: if(String.ends_with?(a, "Robinhood Token"), do: priced_in_usd(p))

  defp ticker(_, _, _), do: nil

  defp priced_in_usd(p) do
    case String.split(p, [" / USD", "-USD"]) do
      [t, ""] -> plain(t)
      _ -> nil
    end
  end

  defp plain(t), do: if(t =~ ~r/\A[A-Z0-9.]{1,12}\z/, do: t)
end
