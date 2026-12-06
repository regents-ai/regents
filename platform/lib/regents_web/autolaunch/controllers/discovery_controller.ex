defmodule RegentsWeb.Autolaunch.DiscoveryController do
  @moduledoc false
  use RegentsWeb, :controller
  alias Regents.Autolaunch.{Automations, Opportunities}
  alias RegentsWeb.Autolaunch.{ApiError, MarketAnswer, OpenApi}

  def openapi(conn, _params), do: json(conn, OpenApi.document())
  def stocks(conn, params), do: ApiError.answer(conn, MarketAnswer.stocks(params))

  def stock(conn, %{"symbol" => symbol} = params) when map_size(params) == 1,
    do: ApiError.answer(conn, MarketAnswer.stock(symbol))

  def stock(conn, _params), do: ApiError.answer(conn, MarketAnswer.invalid_query())

  def opportunities(conn, params) when map_size(params) == 0,
    do: ApiError.answer(conn, Opportunities.list())

  def opportunities(conn, _params), do: ApiError.answer(conn, MarketAnswer.invalid_query())

  def automations(conn, params) when map_size(params) == 0,
    do: ApiError.answer(conn, Automations.list())

  def automations(conn, _params), do: ApiError.answer(conn, MarketAnswer.invalid_query())
end
