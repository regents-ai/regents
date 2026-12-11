defmodule RegentsWeb.Keyfleet.AgentFlightController do
  @moduledoc """
  Paired-agent HTTP JSON & SSE API for Keyfleet Flight Control, zero-latency
  async harness hooks (`POST /flight/hooks`), swarm fan-out orchestration,
  Vercel `Board`-compatible channel/lease/thread bridges, Block `Buzz` / Nostr
  NIP-01 signed event relays, and GitHub PR proof bundles.
  """
  use RegentsWeb, :controller

  alias Phoenix.Socket.Broadcast
  alias Regents.Keyfleet.Flight
  alias RegentsWeb.Keyfleet.AgentTools.Flight.Answer

  @keep_alive_ms 15_000

  def radar(conn, params), do: respond(conn, Answer.answer(:radar, params, conn.assigns.actor))
  def spawn(conn, params), do: respond(conn, Answer.answer(:spawn, params, conn.assigns.actor))
  def fanout(conn, params), do: respond(conn, Answer.answer(:fanout, params, conn.assigns.actor))
  def claim(conn, params), do: respond(conn, Answer.answer(:claim, params, conn.assigns.actor))

  def heartbeat(conn, params),
    do: respond(conn, Answer.answer(:heartbeat, params, conn.assigns.actor))

  def steer(conn, params), do: respond(conn, Answer.answer(:steer, params, conn.assigns.actor))
  def submit(conn, params), do: respond(conn, Answer.answer(:submit, params, conn.assigns.actor))
  def review(conn, params), do: respond(conn, Answer.answer(:review, params, conn.assigns.actor))

  def dead_end(conn, params),
    do: respond(conn, Answer.answer(:dead_end, params, conn.assigns.actor))

  def gate_policy(conn, params),
    do: respond(conn, Answer.answer(:gate_policy, params, conn.assigns.actor))

  def sync_graph(conn, params),
    do: respond(conn, Answer.answer(:sync_graph, params, conn.assigns.actor))

  def decide(conn, params), do: respond(conn, Answer.answer(:decide, params, conn.assigns.actor))

  def answer_decision(conn, params),
    do: respond(conn, Answer.answer(:answer_decision, params, conn.assigns.actor))

  def wait(conn, params), do: respond(conn, Answer.answer(:wait, params, conn.assigns.actor))
  def hook(conn, params), do: respond(conn, Answer.answer(:hook, params, conn.assigns.actor))

  # Real-time Server-Sent Events (SSE) push stream for `kf top`, `kf stream`, and external relays
  def stream(conn, %{"fleet_id" => fleet_id} = params) do
    actor = conn.assigns.actor
    topic = Flight.topic(fleet_id)
    max_events = parse_max_events(params["max_events"])

    case Answer.authorize_stream(fleet_id, actor) do
      {:ok, initial_snapshot} ->
        :ok = Phoenix.PubSub.subscribe(Regents.PubSub, topic)

        conn =
          conn
          |> put_resp_content_type("text/event-stream")
          |> put_resp_header("cache-control", "no-store")
          |> send_chunked(200)

        try do
          run_sse_stream(conn, fleet_id, initial_snapshot, max_events)
        after
          Phoenix.PubSub.unsubscribe(Regents.PubSub, topic)
        end

      {:error, status, body} ->
        respond(conn, {status, body})
    end
  end

  # Vercel Board bridge
  def board_channels(conn, params),
    do: respond(conn, Answer.answer(:board_channels, params, conn.assigns.actor))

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

  defp run_sse_stream(conn, fleet_id, initial_snapshot, max_events) do
    case send_sse_event(conn, "snapshot", initial_snapshot) do
      {:ok, conn} when max_events == 1 ->
        conn

      {:ok, conn} ->
        sse_loop(conn, fleet_id, decrement_limit(max_events))

      {:error, _reason} ->
        conn
    end
  end

  defp sse_loop(conn, _fleet_id, 0), do: conn

  defp sse_loop(conn, fleet_id, remaining) do
    receive do
      %Broadcast{event: event, payload: payload} ->
        data = %{
          fleet_id: fleet_id,
          event: event,
          at: DateTime.utc_now() |> DateTime.to_iso8601(),
          payload: safe_payload(payload)
        }

        conn
        |> send_sse_event(event, data)
        |> continue_sse(conn, fleet_id, decrement_limit(remaining))
    after
      @keep_alive_ms ->
        conn |> chunk(": keep-alive\n\n") |> continue_sse(conn, fleet_id, remaining)
    end
  end

  # A viewer that has gone ends the stream on the connection it had.
  defp continue_sse({:ok, conn}, _conn, fleet_id, remaining),
    do: sse_loop(conn, fleet_id, remaining)

  defp continue_sse({:error, _reason}, conn, _fleet_id, _remaining), do: conn

  defp send_sse_event(conn, event_name, payload) do
    id = Integer.to_string(System.system_time(:microsecond))
    chunk(conn, "id: #{id}\nevent: #{event_name}\ndata: #{Jason.encode!(payload)}\n\n")
  end

  defp safe_payload(%Ash.Notifier.Notification{action: %{name: action_name}, resource: resource}),
    do: %{resource: inspect(resource), action: Atom.to_string(action_name)}

  defp safe_payload(%{} = map), do: Map.drop(map, [:__struct__, :__meta__])
  defp safe_payload(_other), do: %{}

  defp parse_max_events(val) when is_integer(val) and val > 0, do: val

  defp parse_max_events(val) when is_binary(val) do
    case Integer.parse(val) do
      {n, ""} when n > 0 -> n
      _other -> nil
    end
  end

  defp parse_max_events(_other), do: nil

  defp decrement_limit(nil), do: nil
  defp decrement_limit(n) when is_integer(n) and n > 0, do: n - 1
  defp decrement_limit(_other), do: 0
end
