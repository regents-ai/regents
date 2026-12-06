defmodule RegentsWeb.Autolaunch.ShareCardController do
  @moduledoc false
  use RegentsWeb, :controller

  alias RegentChain.Address
  alias Regents.Autolaunch.UnavailableError
  alias RegentsWeb.Autolaunch.{Paths, ShareCard, ShareVideo}
  alias RegentsWeb.NotFoundError

  def auction(conn, %{"symbol" => s, "tail" => t}) do
    case Paths.find_auction(s, t) do
      {:ok, a} -> send_card(conn, ShareCard.auction_png(a, DateTime.utc_now()))
      :error -> raise NotFoundError
    end
  end

  def token(conn, %{"symbol" => s, "tail" => t}) do
    case Paths.find_token(s, t) do
      {:ok, a, tok} -> send_card(conn, ShareCard.token_png(a, tok, DateTime.utc_now()))
      :error -> raise NotFoundError
    end
  end

  def token_video(conn, %{"symbol" => s, "tail" => t}), do: send_token_video(conn, s, t, nil)

  def wallet_video(conn, %{"symbol" => s, "tail" => t, "wallet" => w}),
    do: send_token_video(conn, s, t, own_wallet!(conn, w))

  def auction_video(conn, %{"symbol" => s, "tail" => t}), do: send_auction_video(conn, s, t, nil)

  def auction_wallet_video(conn, %{"symbol" => s, "tail" => t, "wallet" => w}),
    do: send_auction_video(conn, s, t, own_wallet!(conn, w))

  def covered_calls(conn, %{"symbol" => s}),
    do:
      send_card(
        conn,
        ShareCard.market_png(:covered_calls, market!(:covered_calls, s), DateTime.utc_now())
      )

  def covered_calls_video(conn, %{"symbol" => s}),
    do: send_market_video(conn, :covered_calls, market!(:covered_calls, s), nil)

  def covered_calls_wallet_video(conn, %{"symbol" => s, "wallet" => w}),
    do: send_market_video(conn, :covered_calls, market!(:covered_calls, s), own_wallet!(conn, w))

  def exposure(conn, %{"series" => s}),
    do:
      send_card(conn, ShareCard.market_png(:exposure, market!(:exposure, s), DateTime.utc_now()))

  def exposure_video(conn, %{"series" => s}),
    do: send_market_video(conn, :exposure, market!(:exposure, s), nil)

  def exposure_wallet_video(conn, %{"series" => s, "wallet" => w}),
    do: send_market_video(conn, :exposure, market!(:exposure, s), own_wallet!(conn, w))

  defp send_token_video(conn, s, t, owner) do
    {reach, wallet, id} = owner_parts(owner)

    case Paths.find_token(s, t) do
      {:ok, a, _} ->
        send_video(conn, reach, ShareVideo.fetch(a, :token, wallet, id, DateTime.utc_now()))

      :error ->
        raise NotFoundError
    end
  end

  defp send_auction_video(conn, s, t, owner) do
    {reach, wallet, id} = owner_parts(owner)

    case Paths.find_auction(s, t) do
      {:ok, %{state: :graduated} = a} ->
        conn
        |> put_status(:moved_permanently)
        |> redirect(external: ShareVideo.url(a, wallet, DateTime.utc_now()))

      {:ok, a} ->
        send_video(conn, reach, ShareVideo.fetch(a, :auction, wallet, id, DateTime.utc_now()))

      :error ->
        raise NotFoundError
    end
  end

  defp send_market_video(conn, kind, subject, owner) do
    {reach, wallet, id} = owner_parts(owner)

    send_video(
      conn,
      reach,
      ShareVideo.fetch_market(kind, subject, wallet, id, DateTime.utc_now())
    )
  end

  defp owner_parts(nil), do: {"public", nil, nil}
  defp owner_parts({wallet, id}), do: {"private", wallet, id}

  defp own_wallet!(conn, wallet) do
    account = conn.assigns[:current_human_account]

    with {:ok, w} <- Address.normalize(wallet), true <- linked?(account, w) do
      {w, account.id}
    else
      _ -> raise NotFoundError
    end
  end

  defp market!(:covered_calls, sym) do
    case Regents.Autolaunch.CoveredCalls.Deployment.market(sym) do
      {:ok, m} -> m.symbol
      {:error, _} -> raise NotFoundError
    end
  end

  defp market!(:exposure, series) do
    case Regents.Autolaunch.Exposure.Deployment.series(series) do
      {:ok, addr} -> addr
      {:error, _} -> raise NotFoundError
    end
  end

  defp linked?(%{wallet_addresses: ws}, w) when is_list(ws),
    do: Enum.any?(ws, &(String.downcase(&1) == String.downcase(w)))

  defp linked?(_, _), do: false

  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_video(conn, reach, {:ok, mp4}),
    do:
      conn
      |> put_resp_header("cache-control", "#{reach}, max-age=900")
      |> put_resp_content_type("video/mp4", nil)
      |> send_resp(200, mp4)

  defp send_video(conn, _, {:waiting, ahead}),
    do:
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("retry-after", "2")
      |> put_status(:accepted)
      |> json(%{ahead: ahead})

  defp send_video(_, _, {:error, :connection_lost}), do: raise(UnavailableError)

  defp send_video(conn, _, {:error, :daily_limit}),
    do:
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_status(:too_many_requests)
      |> json(%{message: "Error making video, try tomorrow"})

  defp send_video(conn, _, {:error, reason}) do
    {status, message} = failed(reason)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(status)
    |> json(%{error: reason, message: message})
  end

  defp failed(:render_failed),
    do: {:internal_server_error, "Your video couldn't be made. Try again in a moment."}

  defp failed(:invalid_request),
    do: {:unprocessable_entity, "A video can't be made for this address."}

  defp failed(:failed),
    do:
      {:internal_server_error,
       "Your video couldn't be asked for just now. Try again in a moment."}

  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_card(conn, {:ok, png}),
    do:
      conn
      |> put_resp_header("cache-control", "public, max-age=900")
      |> put_resp_content_type("image/png", nil)
      |> send_resp(200, png)

  defp send_card(_, {:error, _}), do: raise(UnavailableError)
end
