defmodule RegentsWeb.Autolaunch.MarketApiController do
  @moduledoc false
  use RegentsWeb, :controller

  alias RegentAgentAccess.RateLimit
  alias Regents.Autolaunch.ReadFailure
  alias RegentsWeb.Autolaunch.{ApiError, MarketAnswer}
  alias RegentsWeb.ClientAddress

  plug :limit_list when action == :auctions

  def auctions(conn, params), do: ApiError.answer(conn, MarketAnswer.auctions(params))
  def auction(conn, params), do: ApiError.answer(conn, MarketAnswer.auction(params))
  def bid_quote(conn, params), do: ApiError.answer(conn, MarketAnswer.bid_quote(params))
  def tokens(conn, params), do: ApiError.answer(conn, MarketAnswer.tokens(params))
  def treasury(conn, params), do: ApiError.answer(conn, MarketAnswer.treasury(params))

  def token(conn, params) do
    conn = Plug.Conn.fetch_query_params(conn)

    if conn.query_params == %{},
      do: ApiError.answer(conn, MarketAnswer.token(params)),
      else: ApiError.answer(conn, MarketAnswer.invalid_query())
  end

  def auction_counts(conn, params) do
    with true <- params == %{},
         {:ok, counts} <- Regents.Autolaunch.auction_counts(actor: nil) do
      json(conn, %{data: counts})
    else
      false ->
        ApiError.answer(conn, MarketAnswer.invalid_query())

      {:error, error} ->
        ReadFailure.log("public auction counts read", error)

        ApiError.send(
          conn,
          :internal_server_error,
          "internal_error",
          "The request could not be completed."
        )
    end
  end

  defp limit_list(conn, _opts) do
    RateLimit.call(
      conn,
      MarketAnswer.list_limit(fn req -> elem(ClientAddress.key(req), 0) end)
    )
  end
end
