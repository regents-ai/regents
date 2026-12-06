defmodule RegentsWeb.Autolaunch.AgentActionsController do
  @moduledoc false

  use RegentsWeb, :controller

  alias RegentsWeb.Autolaunch.AgentAnswer

  def bid_prepare(conn, _params),
    do: run(conn, :bid, :prepare, nil, &Regents.Autolaunch.prepare_bid/2)

  def bid_settle(conn, %{"bid" => bid}),
    do: run(conn, :bid, :settle, {"bid", bid}, &Regents.Autolaunch.prepare_bid_settlement/2)

  def robinhood_bid_prepare(conn, _params),
    do: run(conn, :robinhood_bid, :prepare, nil, &Regents.Autolaunch.prepare_robinhood_bid/2)

  def robinhood_bid_settle(conn, %{"bid" => bid}),
    do:
      run(
        conn,
        :robinhood_bid,
        :settle,
        {"bid", bid},
        &Regents.Autolaunch.prepare_robinhood_bid_settlement/2
      )

  def launch_prepare(conn, %{"draft" => draft}),
    do: run(conn, :launch, :prepare, {"draft", draft}, &Regents.Autolaunch.prepare_launch/2)

  def finish_prepare(conn, %{"auction_id" => id}),
    do: run(conn, :finish, :prepare, {"auction_id", id}, &Regents.Autolaunch.prepare_finish/2)

  def stake_prepare(conn, %{"token_id" => id}),
    do: run(conn, :stake, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_stake/2)

  def swap_prepare(conn, %{"token_id" => id}),
    do: run(conn, :swap, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_swap/2)

  def payment_prepare(conn, %{"token_id" => id}),
    do: run(conn, :payment, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_payment/2)

  defp run(conn, kind, op, extra, fun) do
    case AgentAnswer.input(kind, op, conn.body_params) do
      {:ok, input} ->
        payload = if extra, do: Map.put(input, elem(extra, 0), elem(extra, 1)), else: input
        AgentAnswer.send(conn, kind, fun.(payload, actor: conn.assigns.actor))

      :error ->
        AgentAnswer.refuse(conn, kind, :invalid_request)
    end
  end
end
