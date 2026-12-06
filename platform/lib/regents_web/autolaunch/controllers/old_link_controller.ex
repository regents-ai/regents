defmodule RegentsWeb.Autolaunch.OldLinkController do
  @moduledoc false
  use RegentsWeb, :controller

  alias RegentChain.Address
  alias Regents.Autolaunch.ReadFailure
  alias RegentsWeb.Autolaunch.{Paths, ShareCard}
  alias RegentsWeb.NotFoundError

  def upcoming(conn, _), do: move(conn, :to, with_query("/autolaunch/stocks", conn.query_string))
  def docs(conn, _), do: move(conn, :to, with_query("/docs/autolaunch", conn.query_string))

  def base_auction(conn, %{"auction_id" => id}),
    do: move(conn, :external, with_query(Paths.auction(base_auction!(id)), conn.query_string))

  def robinhood_auction(conn, %{"auction" => addr}),
    do:
      move(
        conn,
        :external,
        with_query(Paths.auction(robinhood_auction!(addr)), conn.query_string)
      )

  def base_auction_image(conn, %{"auction_id" => id}),
    do: move(conn, :external, ShareCard.auction_image_url(base_auction!(id), DateTime.utc_now()))

  def robinhood_auction_image(conn, %{"auction" => addr}),
    do:
      move(
        conn,
        :external,
        ShareCard.auction_image_url(robinhood_auction!(addr), DateTime.utc_now())
      )

  def base_token(conn, %{"token_id" => id}) do
    %{auction: a} =
      found!(Ecto.UUID.cast(id), &Regents.Autolaunch.get_public_token(&1, actor: nil))

    move(conn, :external, with_query(Paths.token(a), conn.query_string))
  end

  def robinhood_token(conn, %{"token" => addr}) do
    %{auction: a} =
      found!(Address.normalize(addr), &Regents.Autolaunch.get_robinhood_token(&1, actor: nil))

    move(conn, :external, with_query(Paths.token(a), conn.query_string))
  end

  defp base_auction!(id),
    do:
      found!(
        Ecto.UUID.cast(id),
        &Regents.Autolaunch.get_public_auction(&1, actor: nil, load: [:fdv])
      )

  defp robinhood_auction!(addr),
    do:
      found!(
        Address.normalize(addr),
        &Regents.Autolaunch.get_robinhood_auction(&1, actor: nil, load: [:fdv])
      )

  defp found!({:ok, key}, read) do
    case read.(key) do
      {:ok, %{} = rec} -> rec
      {:ok, nil} -> raise NotFoundError
      {:error, %Ash.Error.Invalid{}} -> raise NotFoundError
      {:error, error} -> ReadFailure.raise!("old link read", error)
    end
  end

  defp found!(:error, _), do: raise(NotFoundError)

  defp move(conn, mode, target),
    do: conn |> put_status(:moved_permanently) |> redirect([{mode, target}])

  defp with_query(path, ""), do: path
  defp with_query(path, q), do: path <> "?" <> q
end
