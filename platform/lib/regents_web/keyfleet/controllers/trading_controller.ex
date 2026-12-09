defmodule RegentsWeb.Keyfleet.TradingController do
  @moduledoc """
  Public and paired-agent HTTP JSON endpoints for Personal Fleets, multi-horizon
  Seasons leaderboards, Trading Takes, critiques/reruns, and deterministic
  paper-only trading ledgers.
  """
  use RegentsWeb, :controller

  alias RegentsWeb.Keyfleet.AgentReply
  alias RegentsWeb.Keyfleet.AgentTools.Public.Answer, as: PublicAnswer
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer

  def agent_leaderboard(conn, %{"fleet_id" => fleet}),
    do: filtered_leaderboard(conn, %{"fleet_id" => fleet})

  def filtered_leaderboard(conn, params) do
    respond(conn, Answer.answer(:seasons_leaderboard, params, conn.assigns.actor))
  end

  def leaderboard(conn, params) do
    AgentReply.answer(conn, PublicAnswer.answer(:fleet_seasons_leaderboard, params, nil, nil))
  end

  def public_takes(conn, params) do
    AgentReply.answer(conn, PublicAnswer.answer(:fleet_trading_takes, params, nil, nil))
  end

  def personal_fleets(conn, params) do
    respond(conn, Answer.answer(:personal_fleets, params, conn.assigns.actor))
  end

  def personal_fleets_create(conn, params) do
    respond(conn, Answer.answer(:personal_fleets_create, params, conn.assigns.actor))
  end

  def personal_fleets_update(conn, params) do
    respond(conn, Answer.answer(:personal_fleets_update, params, conn.assigns.actor))
  end

  def personal_fleet_roster(conn, params) do
    respond(conn, Answer.answer(:personal_fleet_roster, params, conn.assigns.actor))
  end

  def personal_fleet_tag_agent(conn, params) do
    respond(conn, Answer.answer(:personal_fleet_tag_agent, params, conn.assigns.actor))
  end

  def takes_index(conn, %{"fleet_id" => fleet}), do: filtered_takes(conn, %{"fleet_id" => fleet})

  def filtered_takes(conn, params) do
    respond(conn, Answer.answer(:takes_list, params, conn.assigns.actor))
  end

  def takes_create(conn, params) do
    respond(conn, Answer.answer(:takes_open, params, conn.assigns.actor))
  end

  def takes_revise(conn, params) do
    respond(conn, Answer.answer(:takes_revise, params, conn.assigns.actor))
  end

  def takes_fork(conn, params) do
    respond(conn, Answer.answer(:takes_fork, params, conn.assigns.actor))
  end

  def takes_verify(conn, params) do
    respond(conn, Answer.answer(:takes_verify, params, conn.assigns.actor))
  end

  def takes_falsify(conn, params) do
    respond(conn, Answer.answer(:takes_falsify, params, conn.assigns.actor))
  end

  def takes_critique(conn, params) do
    respond(conn, Answer.answer(:takes_critique, params, conn.assigns.actor))
  end

  def orders_index(conn, %{"fleet_id" => fleet}),
    do: filtered_orders(conn, %{"fleet_id" => fleet})

  def filtered_orders(conn, params) do
    respond(conn, Answer.answer(:paper_ledger, params, conn.assigns.actor))
  end

  def orders_create(conn, params) do
    respond(conn, Answer.answer(:paper_order, params, conn.assigns.actor))
  end

  defp respond(conn, {status, body}) do
    conn
    |> put_status(status)
    |> json(body)
  end
end
