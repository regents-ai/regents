defmodule RegentsWeb.Techtree.OrderEventsStream do
  @moduledoc """
  Shared Server-Sent Events (`text/event-stream`) streamer for live Techtree
  Uplift Factory order updates.

  Subscribes to `Factory.order_topic(order.id)`, emits an immediate `snapshot`
  event, forwards customer-safe `update` events on every progress/state change,
  sends `: keepalive` comments every 15 seconds, and emits a final `complete`
  event before closing once the order reaches a terminal state.
  """

  import Plug.Conn

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @keepalive_ms 15_000
  @max_stream_ms 15 * 60 * 1_000

  @doc """
  Streams SSE updates for `order` using `fetch_fn.(order.id)` and `serialize_fn.(order)`.

  Options:
  - `:keepalive_ms` — heartbeat interval in milliseconds (default `15_000`)
  - `:max_duration_ms` — maximum stream lifetime before graceful close (default `900_000`)
  - `:once` — if `true`, sends the initial snapshot (and `complete` if terminal) then closes immediately (handy for tests and single-shot probes).
  """
  @spec stream(Plug.Conn.t(), Order.t(), (String.t() -> {:ok, Order.t()} | term()), (Order.t() -> map()), keyword()) ::
          Plug.Conn.t()
  def stream(conn, %Order{} = order, fetch_fn, serialize_fn, opts \\ [])
      when is_function(fetch_fn, 1) and is_function(serialize_fn, 1) do
    keepalive_ms = Keyword.get(opts, :keepalive_ms, @keepalive_ms)
    max_duration_ms = Keyword.get(opts, :max_duration_ms, @max_stream_ms)
    once? = Keyword.get(opts, :once, false)
    deadline = System.monotonic_time(:millisecond) + max_duration_ms

    Phoenix.PubSub.subscribe(Regents.PubSub, Factory.order_topic(order.id))

    conn =
      conn
      |> put_resp_content_type("text/event-stream", "utf-8")
      |> put_resp_header("cache-control", "no-cache, no-store")
      |> put_resp_header("x-accel-buffering", "no")
      |> send_chunked(200)

    initial_payload = serialize_fn.(order)

    case send_sse_event(conn, "snapshot", initial_payload) do
      {:ok, conn} ->
        cond do
          Order.closed?(order) ->
            case send_sse_event(conn, "complete", initial_payload) do
              {:ok, conn} -> conn
              {:error, _} -> conn
            end

          once? ->
            conn

          true ->
            loop(conn, order.id, fetch_fn, serialize_fn, keepalive_ms, deadline)
        end

      {:error, _} ->
        conn
    end
  after
    Phoenix.PubSub.unsubscribe(Regents.PubSub, Factory.order_topic(order.id))
  end

  defp loop(conn, order_id, fetch_fn, serialize_fn, keepalive_ms, deadline) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      conn
    else
      wait_ms = min(keepalive_ms, remaining)

      receive do
        {:order_updated, ^order_id} ->
          case fetch_fn.(order_id) do
            {:ok, %Order{} = updated} ->
              payload = serialize_fn.(updated)

              case send_sse_event(conn, "update", payload) do
                {:ok, conn} ->
                  if Order.closed?(updated) do
                    case send_sse_event(conn, "complete", payload) do
                      {:ok, conn} -> conn
                      {:error, _} -> conn
                    end
                  else
                    loop(conn, order_id, fetch_fn, serialize_fn, keepalive_ms, deadline)
                  end

                {:error, _} ->
                  conn
              end

            _ ->
              conn
          end
      after
        wait_ms ->
          case chunk(conn, ": keepalive\n\n") do
            {:ok, conn} ->
              loop(conn, order_id, fetch_fn, serialize_fn, keepalive_ms, deadline)

            {:error, _} ->
              conn
          end
      end
    end
  end

  defp send_sse_event(conn, event_name, payload) do
    data = Jason.encode!(payload)
    chunk(conn, "event: #{event_name}\ndata: #{data}\n\n")
  end
end
