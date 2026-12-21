defmodule RegentsWeb.Keyfleet.AgentFlightController do
  @moduledoc """
  Paired-agent HTTP JSON & SSE API for Keyfleet Flight Control, zero-latency
  async harness hooks (`POST /flight/hooks`), swarm fan-out orchestration,
  Vercel `Board`-compatible channel/lease/thread bridges, Block `Buzz` / Nostr
  NIP-01 signed event relays, and GitHub PR proof bundles.
  """
  use RegentsWeb, :controller

  alias Phoenix.Socket.Broadcast
  alias Regents.Account.Actors.Agent
  alias Regents.Keyfleet.Flight
  alias RegentsWeb.Keyfleet.AgentTools.Flight.Answer
  alias RegentsWeb.Keyfleet.Refusal

  @streams RegentsWeb.Keyfleet.FlightStreams
  @max_open_streams 256
  @keep_alive_ms 15_000

  @doc "The registry that counts this machine's open Flight Control SSE streams."
  def child_spec(_opts), do: Registry.child_spec(keys: :duplicate, name: @streams)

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

    with :ok <- admit_stream(actor),
         {:ok, initial_snapshot} <- Answer.authorize_stream(fleet_id, actor) do
      start_sse_stream(conn, fleet_id, actor, topic, initial_snapshot, max_events)
    else
      :full ->
        Refusal.json(conn, 503, "feed_full")

      {:error, status, body} ->
        unregister_stream(actor)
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

  defp admit_stream(actor) do
    if Process.whereis(@streams) do
      key = stream_key(actor)
      {:ok, _owner} = Registry.register(@streams, key, nil)

      if Registry.count(@streams) > max_open_streams() do
        Registry.unregister(@streams, key)
        :full
      else
        :ok
      end
    else
      :ok
    end
  end

  defp unregister_stream(actor) do
    if Process.whereis(@streams), do: Registry.unregister(@streams, stream_key(actor))
    :ok
  end

  defp stream_key(%Agent{wallet_address: wallet}) when is_binary(wallet), do: wallet
  defp stream_key(_actor), do: :stream

  defp max_open_streams do
    Application.get_env(:regents, :keyfleet_flight_max_streams, @max_open_streams)
  end

  defp start_sse_stream(conn, fleet_id, actor, topic, initial_snapshot, max_events) do
    topics = stream_topics(topic, actor)
    Enum.each(topics, &Phoenix.PubSub.subscribe(Regents.PubSub, &1))
    sign_in_timer = schedule_sign_in_expiry(actor)

    conn =
      conn
      |> put_resp_content_type("text/event-stream")
      |> put_resp_header("cache-control", "no-store")
      |> send_chunked(200)

    try do
      run_sse_stream(conn, fleet_id, actor, initial_snapshot, max_events)
    after
      if sign_in_timer, do: Process.cancel_timer(sign_in_timer)
      Enum.each(topics, &Phoenix.PubSub.unsubscribe(Regents.PubSub, &1))
      unregister_stream(actor)
      flush_stream_mailbox()
    end
  end

  defp stream_topics(topic, %Agent{privy_user_id: privy_id})
       when is_binary(privy_id) and privy_id != "" do
    [topic, RegentAgents.topic(privy_id)]
  end

  defp stream_topics(topic, _actor), do: [topic]

  defp schedule_sign_in_expiry(%Agent{receipt_expires_at: %DateTime{} = ends_at}) do
    Process.send_after(
      self(),
      :sign_in_ended,
      max(DateTime.diff(ends_at, DateTime.utc_now(), :millisecond), 0)
    )
  end

  defp schedule_sign_in_expiry(_actor), do: nil

  defp run_sse_stream(conn, fleet_id, actor, initial_snapshot, max_events) do
    case send_sse_event(conn, "snapshot", initial_snapshot) do
      {:ok, conn} when max_events == 1 ->
        conn

      {:ok, conn} ->
        sse_loop(conn, fleet_id, actor, decrement_limit(max_events))

      {:error, _reason} ->
        conn
    end
  end

  defp sse_loop(conn, _fleet_id, _actor, 0), do: conn

  defp sse_loop(conn, fleet_id, actor, remaining) do
    receive do
      %Broadcast{event: event, payload: payload} ->
        data = %{
          fleet_id: fleet_id,
          event: event,
          at: DateTime.utc_now() |> DateTime.to_iso8601(),
          payload: safe_payload(payload)
        }

        continue_sse(
          send_sse_event(conn, event, data),
          conn,
          fleet_id,
          actor,
          decrement_limit(remaining)
        )

      :agents_changed ->
        if match?(%Agent{}, actor) and not Agent.valid?(actor) do
          close_sse(conn, %{kind: "closed", reason: "pairing_changed"})
        else
          sse_loop(conn, fleet_id, actor, remaining)
        end

      :sign_in_ended ->
        close_sse(conn, %{
          kind: "closed",
          reason: "authentication_required",
          message: "This signed request is no longer valid."
        })
    after
      @keep_alive_ms ->
        continue_sse(chunk(conn, ": keep-alive\n\n"), conn, fleet_id, actor, remaining)
    end
  end

  defp continue_sse({:ok, next_conn}, _prev_conn, fleet_id, actor, remaining),
    do: sse_loop(next_conn, fleet_id, actor, remaining)

  defp continue_sse({:error, _reason}, prev_conn, _fleet_id, _actor, _remaining), do: prev_conn

  defp close_sse(conn, payload) do
    case send_sse_event(conn, "closed", payload) do
      {:ok, next_conn} -> next_conn
      {:error, _reason} -> conn
    end
  end

  defp flush_stream_mailbox do
    receive do
      %Broadcast{} -> flush_stream_mailbox()
      :agents_changed -> flush_stream_mailbox()
      :sign_in_ended -> flush_stream_mailbox()
    after
      0 -> :ok
    end
  end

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
