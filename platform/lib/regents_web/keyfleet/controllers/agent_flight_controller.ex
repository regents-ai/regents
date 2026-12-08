defmodule RegentsWeb.Keyfleet.AgentFlightController do
  @moduledoc """
  Paired-agent HTTP JSON API for Keyfleet Flight Control, zero-latency async
  harness hooks (`POST /flight/hooks`), Vercel `Board`-compatible lease/thread
  bridges, Block `Buzz` / Nostr NIP-01 signed event relays, and GitHub PR proof
  bundles.
  """
  use RegentsWeb, :controller

  alias RegentsWeb.Keyfleet.AgentTools.Flight.Answer

  def radar(conn, params), do: respond(conn, Answer.answer(:radar, params, conn.assigns.actor))
  def spawn(conn, params), do: respond(conn, Answer.answer(:spawn, params, conn.assigns.actor))
  def claim(conn, params), do: respond(conn, Answer.answer(:claim, params, conn.assigns.actor))

  def heartbeat(conn, params),
    do: respond(conn, Answer.answer(:heartbeat, params, conn.assigns.actor))

  def steer(conn, params), do: respond(conn, Answer.answer(:steer, params, conn.assigns.actor))
  def submit(conn, params), do: respond(conn, Answer.answer(:submit, params, conn.assigns.actor))
  def review(conn, params), do: respond(conn, Answer.answer(:review, params, conn.assigns.actor))

  def dead_end(conn, params),
    do: respond(conn, Answer.answer(:dead_end, params, conn.assigns.actor))

  def decide(conn, params), do: respond(conn, Answer.answer(:decide, params, conn.assigns.actor))

  def answer_decision(conn, params),
    do: respond(conn, Answer.answer(:answer_decision, params, conn.assigns.actor))

  def wait(conn, params), do: respond(conn, Answer.answer(:wait, params, conn.assigns.actor))
  def hook(conn, params), do: respond(conn, Answer.answer(:hook, params, conn.assigns.actor))

  # Vercel Board bridge
  def board_threads(conn, params),
    do: respond(conn, Answer.answer(:board_threads, params, conn.assigns.actor))

  def board_post(conn, params),
    do: respond(conn, Answer.answer(:board_post, params, conn.assigns.actor))

  def board_claim(conn, params),
    do: respond(conn, Answer.answer(:board_claim, params, conn.assigns.actor))

  def board_reply(conn, params),
    do: respond(conn, Answer.answer(:board_reply, params, conn.assigns.actor))

  # Block Buzz / Nostr signed relay bridge
  def buzz_events(conn, params),
    do: respond(conn, Answer.answer(:buzz_events, params, conn.assigns.actor))

  def buzz_publish(conn, params),
    do: respond(conn, Answer.answer(:buzz_publish, params, conn.assigns.actor))

  # GitHub PR proof bundle
  def github_pr_bundle(conn, params),
    do: respond(conn, Answer.answer(:github_pr_bundle, params, conn.assigns.actor))

  defp respond(conn, {status, body}) do
    conn
    |> put_status(status)
    |> json(body)
  end
end
