defmodule RegentsWeb.Autolaunch.StreamController do
  @moduledoc false
  use RegentsWeb, :controller

  alias Regents.Autolaunch.MarketIntelligence
  alias Regents.Autolaunch.MarketIntelligence.Refresher
  alias RegentsWeb.Autolaunch.ApiError

  @streams RegentsWeb.Autolaunch.OpenStreams
  @topics %{
    "spreads" => {:spreads, "spread"},
    "earn" => {:earn_leaders, "earn"},
    "auctions" => {:auctions, "auction"},
    "covered_calls" => {:covered_calls, "covered_call"}
  }

  def child_spec(_), do: Registry.child_spec(keys: :unique, name: @streams)

  def show(conn, params) do
    case filters(params) do
      {:ok, f} ->
        admit(conn, f)

      :error ->
        ApiError.send(
          conn,
          400,
          "invalid_request",
          "Invalid market stream filters.",
          "Use topics=spreads,earn,auctions,covered_calls or a subset, a non-negative min_spread_bps, and once=true or false."
        )
    end
  end

  defp filters(params) do
    topics = Map.get(params, "topics", "spreads,earn,auctions,covered_calls")
    minimum = Map.get(params, "min_spread_bps", "0")
    once = Map.get(params, "once", "false")

    with [] <- Map.keys(params) -- ~w(topics min_spread_bps once),
         true <- is_binary(topics) and is_binary(minimum) and once in ["true", "false"],
         selected = String.split(topics, ","),
         true <- Enum.all?(selected, &Map.has_key?(@topics, &1)),
         true <- Regex.match?(~r/\A[0-9]+\z/, minimum) do
      {:ok,
       %{
         markets: Map.values(Map.take(@topics, selected)),
         minimum: String.to_integer(minimum),
         once: once == "true"
       }}
    else
      _ -> :error
    end
  end

  defp admit(conn, f) do
    {:ok, _} = Registry.register(@streams, self(), nil)

    try do
      if Registry.count(@streams) > setting(:max_open, 64),
        do:
          ApiError.send(
            conn,
            503,
            "stream_full",
            "All market streams are in use.",
            "Reconnect shortly."
          ),
        else: stream(conn, f)
    after
      Registry.unregister(@streams, self())
    end
  end

  defp stream(conn, f) do
    topic = Refresher.topic()
    :ok = Phoenix.PubSub.subscribe(Regents.PubSub, topic)

    try do
      id = Refresher.next_id()
      initial = MarketIntelligence.snapshot(live?: false)

      conn =
        conn
        |> put_resp_content_type("text/event-stream")
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("x-accel-buffering", "no")
        |> send_chunked(200)

      case chunk(conn, frame(id, "snapshot", select_snapshot(initial, f))) do
        {:ok, conn} when f.once -> conn
        {:ok, conn} -> listen(conn, f, id)
        {:error, _} -> conn
      end
    after
      Phoenix.PubSub.unsubscribe(Regents.PubSub, topic)
      flush()
    end
  end

  defp listen(conn, f, id) do
    {:ok, timer} = :timer.send_interval(setting(:keep_alive_ms, 15_000), :autolaunch_keep_alive)

    try do
      loop(conn, f, id)
    after
      :timer.cancel(timer)
    end
  end

  defp loop(conn, f, last_id) do
    receive do
      {:autolaunch_stream, %{id: id, kind: kind, data: data}} when id > last_id ->
        case select_event(kind, data, f) do
          nil -> loop(conn, f, last_id)
          row -> continue(conn, frame(id, kind, row), f, id)
        end

      {:autolaunch_stream, _} ->
        loop(conn, f, last_id)

      :autolaunch_keep_alive ->
        continue(conn, ": keep-alive\n\n", f, last_id)
    end
  end

  defp continue(conn, bytes, f, id) do
    case chunk(conn, bytes) do
      {:ok, conn} -> loop(conn, f, id)
      {:error, _} -> conn
    end
  end

  defp select_event("snapshot", snap, f), do: select_snapshot(snap, f)

  defp select_event(kind, row, f),
    do: if(List.keymember?(f.markets, kind, 1) and matches?(kind, row, f.minimum), do: row)

  defp select_snapshot(snap, f) do
    Enum.reduce(f.markets, Map.take(snap, [:observed_at]), fn {k, kind}, acc ->
      Map.put(acc, k, Enum.filter(Map.get(snap, k, []), &matches?(kind, &1, f.minimum)))
    end)
  end

  defp matches?("spread", row, min), do: abs(row.spread_bps) >= min
  defp matches?(_, _, _), do: true

  defp frame(id, kind, data),
    do: [
      "id: ",
      Integer.to_string(id),
      "\nevent: ",
      kind,
      "\ndata: ",
      Jason.encode_to_iodata!(data),
      "\n\n"
    ]

  defp flush do
    receive do
      {:autolaunch_stream, _} -> flush()
      :autolaunch_keep_alive -> flush()
    after
      0 -> :ok
    end
  end

  defp setting(k, default),
    do: :regents |> Application.get_env(__MODULE__, []) |> Keyword.get(k, default)
end
