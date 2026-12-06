defmodule RegentsWeb.Autolaunch.AgentApiController do
  @moduledoc false
  use RegentsWeb, :controller

  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{CoveredCalls, Earn, Exposure}

  alias RegentsWeb.Autolaunch.{
    AccountAnswer,
    AgentAnswer,
    ApiError,
    CoveredCallsAnswer,
    EarnAnswer,
    ExposureAnswer,
    TradeAnswer
  }

  def my_positions(%{assigns: %{current_human_account: nil}} = conn, _),
    do:
      ApiError.send(
        conn,
        :unauthorized,
        "authentication_required",
        "Nobody is signed in on this site in this browser."
      )

  def my_positions(%{assigns: %{current_human_account: a}} = conn, _),
    do: ApiError.answer(conn, AccountAnswer.positions(%Human{human_account_id: a.id}, a))

  def positions(conn, _), do: ApiError.answer(conn, AccountAnswer.positions(conn.assigns.actor))

  def draft(conn, %{"kind" => k}),
    do: ApiError.answer(conn, AccountAnswer.draft(k, conn.assigns.actor))

  def save_draft(conn, %{"kind" => k}),
    do: ApiError.answer(conn, AccountAnswer.save_draft(k, conn.body_params, conn.assigns.actor))

  def trade_prepare(conn, _),
    do: TradeAnswer.send(conn, TradeAnswer.prepare(conn.body_params, conn.assigns.actor))

  def earn_quote(conn, _), do: run_earn(conn, &Earn.earn_quote/4)
  def earn_prepare(conn, _), do: run_earn(conn, &Earn.prepare_earn/4)

  def earn_positions(conn, _),
    do: EarnAnswer.send(conn, Earn.earn_positions(actor: conn.assigns.actor))

  def covered_calls_positions(conn, %{"symbol" => sym}),
    do:
      CoveredCallsAnswer.send(
        conn,
        CoveredCalls.covered_call_positions(sym, actor: conn.assigns.actor)
      )

  def covered_calls_prepare(conn, %{"symbol" => sym}) do
    case CoveredCallsAnswer.prepare_input(conn.body_params) do
      {:ok, input} ->
        CoveredCallsAnswer.send(
          conn,
          CoveredCalls.prepare_covered_call(sym, conn.body_params["kind"], input,
            actor: conn.assigns.actor
          )
        )

      :error ->
        CoveredCallsAnswer.refuse(conn, :invalid_request)
    end
  end

  def exposure_holdings(conn, %{"series" => s}),
    do:
      ExposureAnswer.send(
        conn,
        Exposure.exposure_holdings(s, actor: conn.assigns.actor),
        :holdings
      )

  def exposure_prepare(conn, %{"series" => s}) do
    case ExposureAnswer.prepare_input(conn.body_params) do
      {:ok, input} ->
        ExposureAnswer.send(
          conn,
          Exposure.prepare_exposure(s, conn.body_params["kind"], input,
            actor: conn.assigns.actor
          ),
          :prepare
        )

      :error ->
        ExposureAnswer.refuse(conn, :invalid_request)
    end
  end

  def bid_prepare(conn, _), do: run(conn, :bid, :prepare, nil, &Regents.Autolaunch.prepare_bid/2)

  def bid_settle(conn, %{"bid" => b}),
    do: run(conn, :bid, :settle, {"bid", b}, &Regents.Autolaunch.prepare_bid_settlement/2)

  def robinhood_bid_prepare(conn, _),
    do: run(conn, :robinhood_bid, :prepare, nil, &Regents.Autolaunch.prepare_robinhood_bid/2)

  def robinhood_bid_settle(conn, %{"bid" => b}),
    do:
      run(
        conn,
        :robinhood_bid,
        :settle,
        {"bid", b},
        &Regents.Autolaunch.prepare_robinhood_bid_settlement/2
      )

  def launch_prepare(conn, %{"draft" => d}),
    do: run(conn, :launch, :prepare, {"draft", d}, &Regents.Autolaunch.prepare_launch/2)

  def finish_prepare(conn, %{"auction_id" => id}),
    do: run(conn, :finish, :prepare, {"auction_id", id}, &Regents.Autolaunch.prepare_finish/2)

  def stake_prepare(conn, %{"token_id" => id}),
    do: run(conn, :stake, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_stake/2)

  def swap_prepare(conn, %{"token_id" => id}),
    do: run(conn, :swap, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_swap/2)

  def payment_prepare(conn, %{"token_id" => id}),
    do: run(conn, :payment, :prepare, {"token_id", id}, &Regents.Autolaunch.prepare_payment/2)

  defp run_earn(conn, op) do
    case EarnAnswer.input(conn.body_params) do
      {:ok, prod, kind, input} ->
        EarnAnswer.send(conn, op.(prod, kind, input, actor: conn.assigns.actor))

      :error ->
        EarnAnswer.refuse(conn, :invalid_request)
    end
  end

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
