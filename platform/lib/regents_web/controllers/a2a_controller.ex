defmodule RegentsWeb.A2AController do
  @moduledoc """
  HTTP controller for Google / Linux Foundation Agent2Agent (A2A) Protocol v1.0:

  - `GET /.well-known/agent-card.json` — public A2A v1.0 Agent Card (JWS-signed
    over RFC 8785 JCS when signing keys are configured).
  - `GET /.well-known/hub-jwks.json` — root JWK Set verifying the Agent Card's
    detached ES256 JWS signature.
  - `POST /a2a/v1` — JSON-RPC 2.0 binding (`SendMessage`, `SendStreamingMessage`,
    `GetTask`, `ListTasks`, `CancelTask`, `GetExtendedAgentCard`, plus v0.3
    slash-method aliases).
  - `POST /a2a/v1/message:send`, `POST /a2a/v1/message:stream`,
    `GET /a2a/v1/tasks`, `GET /a2a/v1/tasks/:id`, `POST /a2a/v1/tasks/:id:cancel`,
    `GET /a2a/v1/extendedAgentCard` — HTTP+JSON REST binding.
  """

  use RegentsWeb, :controller

  alias Regents.A2A.{Card, Protocol}
  alias RegentsWeb.Plugs.A2AAuth
  alias RegentsWeb.PublicDocuments

  @doc "Public A2A v1.0 Agent Card at `/.well-known/agent-card.json`."
  def agent_card(conn, _params) do
    body = PublicDocuments.url("") |> Card.public_card() |> Jason.encode!()
    send_cached_json(conn, body)
  end

  @doc "JSON-RPC 2.0 binding at `POST /a2a/v1`."
  def rpc(conn, %{"jsonrpc" => "2.0", "method" => method} = body) when is_binary(method) do
    id = Map.get(body, "id")
    params = Map.get(body, "params", %{})
    caller = conn.assigns.a2a_caller

    cond do
      not is_map(params) ->
        json(conn, rpc_error(id, -32_602, "Request params must be a JSON object."))

      method in ["SendStreamingMessage", "message/stream"] ->
        stream_jsonrpc(conn, id, params, caller)

      true ->
        handle_rpc(conn, id, method, params, caller)
    end
  end

  def rpc(conn, _invalid) do
    conn
    |> put_status(400)
    |> json(rpc_error(nil, -32_600, "Invalid Request: expected JSON-RPC 2.0 object with method."))
  end

  @doc "Dispatches HTTP+JSON `POST /a2a/v1/message:send` and `POST /a2a/v1/message:stream`."
  def message_action(conn, %{"message_action" => "message:send"} = params),
    do: send_message(conn, Map.delete(params, "message_action"))

  def message_action(conn, %{"message_action" => "message:stream"} = params),
    do: stream_message(conn, Map.delete(params, "message_action"))

  def message_action(conn, _params),
    do: send_rest_error(conn, :task_not_found, "Unknown A2A endpoint.")

  @doc "HTTP+JSON `SendMessage` at `POST /a2a/v1/message:send`."
  def send_message(conn, params) do
    case Protocol.send_message(params, conn.assigns.a2a_caller) do
      {:ok, task} -> json(conn, %{"task" => task})
      {:auth_required, message} -> send_auth_required(conn, message)
      {:error, code, message} -> send_rest_error(conn, code, message)
    end
  end

  @doc "HTTP+JSON `SendStreamingMessage` (SSE) at `POST /a2a/v1/message:stream`."
  def stream_message(conn, params) do
    caller = conn.assigns.a2a_caller

    conn =
      conn
      |> put_resp_content_type("text/event-stream", "utf-8")
      |> put_resp_header("cache-control", "no-cache, no-store")
      |> send_chunked(200)

    case Protocol.stream_message(params, caller, conn, fn event, c ->
           write_sse_chunk(c, Jason.encode!(event))
         end) do
      {:ok, final_conn} -> final_conn
      {:auth_required, final_conn, _reason} -> final_conn
      {:error, _code, message} -> write_sse_error(conn, message)
    end
  end

  @doc "HTTP+JSON `ListTasks` at `GET /a2a/v1/tasks`."
  def list_tasks(conn, params) do
    case Protocol.list_tasks(params, conn.assigns.a2a_caller) do
      {:ok, result} -> json(conn, result)
      {:error, code, message} -> send_rest_error(conn, code, message)
    end
  end

  @doc "HTTP+JSON `GetTask` at `GET /a2a/v1/tasks/:id`."
  def get_task(conn, %{"id" => id} = params) do
    case Protocol.get_task(id, params, conn.assigns.a2a_caller) do
      {:ok, task} -> json(conn, task)
      {:error, code, message} -> send_rest_error(conn, code, message)
    end
  end

  def get_task(conn, _params),
    do: send_rest_error(conn, :invalid_params, "Task id must be a UUID string.")

  @doc "HTTP+JSON `CancelTask` at `POST /a2a/v1/tasks/:id:cancel`."
  def task_action(conn, %{"task_action" => segment}) when is_binary(segment) do
    case String.split(segment, ":", parts: 2) do
      [id, "cancel"] when id != "" -> cancel_task(conn, %{"id" => id})
      _other -> send_rest_error(conn, :task_not_found, "Unknown task action.")
    end
  end

  def task_action(conn, _params),
    do: send_rest_error(conn, :task_not_found, "Unknown task action.")

  def cancel_task(conn, %{"id" => id}) do
    case Protocol.cancel_task(id, conn.assigns.a2a_caller) do
      {:ok, task} -> json(conn, task)
      {:error, code, message} -> send_rest_error(conn, code, message)
    end
  end

  def cancel_task(conn, _params),
    do: send_rest_error(conn, :invalid_params, "Task id must be a UUID string.")

  @doc "HTTP+JSON `GetExtendedAgentCard` at `GET /a2a/v1/extendedAgentCard`."
  def extended_agent_card(conn, _params) do
    case Protocol.extended_agent_card(PublicDocuments.url(""), conn.assigns.a2a_caller) do
      {:ok, card} -> json(conn, card)
      {:auth_required, message} -> send_auth_required(conn, message)
    end
  end

  # -- JSON-RPC Dispatch & SSE Helpers --------------------------------------

  defp handle_rpc(conn, id, method, params, caller) do
    case dispatch_rpc(method, params, caller) do
      {:ok, result} ->
        json(conn, %{"jsonrpc" => "2.0", "id" => id, "result" => result})

      {:auth_required, message} ->
        conn
        |> put_resp_header("www-authenticate", A2AAuth.challenge_header())
        |> put_status(401)
        |> json(rpc_error(id, -32_001, message))

      {:error, :method_not_found, message} ->
        json(conn, rpc_error(id, -32_601, message))

      {:error, :invalid_params, message} ->
        json(conn, rpc_error(id, -32_602, message))

      {:error, :task_not_found, message} ->
        json(conn, rpc_error(id, -32_001, message))

      {:error, :task_not_cancelable, message} ->
        json(conn, rpc_error(id, -32_002, message))

      {:error, _code, message} ->
        json(conn, rpc_error(id, -32_603, message))
    end
  end

  defp dispatch_rpc(method, params, caller) when is_map(params) do
    case method do
      m when m in ["SendMessage", "message/send"] ->
        Protocol.send_message(params, caller)

      m when m in ["GetTask", "tasks/get"] ->
        Protocol.get_task(params["id"], params, caller)

      m when m in ["ListTasks", "tasks/list"] ->
        Protocol.list_tasks(params, caller)

      m when m in ["CancelTask", "tasks/cancel"] ->
        Protocol.cancel_task(params["id"], caller)

      m when m in ["GetExtendedAgentCard", "agent/getAuthenticatedExtendedCard"] ->
        Protocol.extended_agent_card(PublicDocuments.url(""), caller)

      other ->
        {:error, :method_not_found, "Unsupported A2A method: #{other}"}
    end
  end

  defp dispatch_rpc(_method, _params, _caller),
    do: {:error, :invalid_params, "Request params must be a JSON object."}

  defp stream_jsonrpc(conn, id, params, caller) do
    conn =
      conn
      |> put_resp_content_type("text/event-stream", "utf-8")
      |> put_resp_header("cache-control", "no-cache, no-store")
      |> send_chunked(200)

    case Protocol.stream_message(params, caller, conn, fn event, c ->
           envelope = %{"jsonrpc" => "2.0", "id" => id, "result" => event}
           write_sse_chunk(c, Jason.encode!(envelope))
         end) do
      {:ok, final_conn} -> final_conn
      {:auth_required, final_conn, _reason} -> final_conn
      {:error, _code, message} -> write_sse_error(conn, message)
    end
  end

  defp write_sse_chunk(conn, json_payload) do
    chunk(conn, "data: " <> json_payload <> "\n\n")
  end

  defp write_sse_error(conn, message) do
    case write_sse_chunk(conn, Jason.encode!(%{"error" => %{"message" => message}})) do
      {:ok, final_conn} -> final_conn
      {:error, _reason} -> conn
    end
  end

  defp rpc_error(id, code, message) do
    %{
      "jsonrpc" => "2.0",
      "id" => id,
      "error" => %{"code" => code, "message" => message}
    }
  end

  defp send_auth_required(conn, message) do
    conn
    |> put_resp_header("www-authenticate", A2AAuth.challenge_header())
    |> put_status(401)
    |> json(%{error: %{code: "authentication_required", message: message}})
  end

  defp send_rest_error(conn, :invalid_params, message),
    do: conn |> put_status(400) |> json(%{error: %{code: "invalid_params", message: message}})

  defp send_rest_error(conn, :task_not_found, message),
    do: conn |> put_status(404) |> json(%{error: %{code: "task_not_found", message: message}})

  defp send_rest_error(conn, :task_not_cancelable, message),
    do:
      conn |> put_status(409) |> json(%{error: %{code: "task_not_cancelable", message: message}})

  defp send_rest_error(conn, _code, message),
    do: conn |> put_status(500) |> json(%{error: %{code: "internal_error", message: message}})

  # Static JSON built solely from Regents' own card/JWKS configuration, never request input.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_cached_json(conn, body) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("access-control-allow-methods", "GET, HEAD, OPTIONS")
    |> put_resp_header("etag", ~s("#{Base.encode16(:crypto.hash(:sha256, body), case: :lower)}"))
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_content_type("application/json", "utf-8")
    |> send_resp(200, body)
  end
end
