defmodule RegentsWeb.Plugs.Parsers do
  @moduledoc """
  `Plug.Parsers`, with a body it rejects reported against the request as it
  stands here. Phoenix otherwise renders that error for the request as it
  entered the endpoint, before `RegentAgentAccess.Plug` chose JSON for `/api`
  paths, so an API caller sending a malformed body got an HTML page.

  A body over its limit, or one that does not decode, is reported against the
  request its last read returned (`RegentsWeb.Plugs.Parsers.LastRead`).

  `body_reader` defaults to `{RegentsWeb.Account.AgentBodyReader, :read_body, []}`
  at runtime (cached once in `:persistent_term`) so `RegentsWeb.Endpoint` holds
  no compile-time edge to `AgentBodyReader` or Techtree's domain resources.
  """

  @behaviour Plug

  import Plug.Conn

  alias Phoenix.Controller

  # Bounded drain for oversized bodies so Fly Proxy (hyper) finishes streaming
  # normal oversized API payloads and delivers the 413 with all security headers
  # instead of racing a Bandit TCP RST -> [PU02] 502 Bad Gateway. Bodies above
  # this cap set `connection: close` immediately to avoid DoS amplification.
  @max_graceful_drain_bytes 1_048_576
  @drain_chunk_bytes 65_536
  @drain_read_timeout_ms 2_000

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    Plug.Parsers.call(conn, compiled_opts(request_opts(conn, opts)))
  rescue
    error ->
      case error do
        %Plug.Conn.WrapperError{
          conn: failed_conn,
          reason: %Plug.Parsers.RequestTooLargeError{} = too_large
        } ->
          respond_too_large(failed_conn, too_large, __STACKTRACE__)

        %Plug.Parsers.RequestTooLargeError{} = too_large ->
          respond_too_large(conn, too_large, __STACKTRACE__)

        _ ->
          conn = settle_mcp_address(conn)
          Plug.Conn.WrapperError.reraise(conn, :error, error, __STACKTRACE__)
      end
  end

  defp settle_mcp_address(conn) do
    case conn.private[:mcp_address_settle] do
      settle when is_function(settle, 1) -> settle.(conn)
      _ -> conn
    end
  end

  defp respond_too_large(conn, error, stack) do
    conn
    |> settle_mcp_address()
    |> drain_for_clean_413()
    |> render_too_large(error, stack)
    |> halt()
  end

  defp drain_for_clean_413(conn) do
    case declared_content_length(conn) do
      len when is_integer(len) and len > @max_graceful_drain_bytes ->
        put_resp_header(conn, "connection", "close")

      _ ->
        case drain_body(conn, @max_graceful_drain_bytes) do
          {:ok, drained_conn} -> drained_conn
          {:close, conn} -> put_resp_header(conn, "connection", "close")
        end
    end
  end

  defp declared_content_length(conn) do
    case get_req_header(conn, "content-length") do
      [raw | _] ->
        case Integer.parse(String.trim(raw)) do
          {len, ""} when len >= 0 -> len
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp drain_body(conn, remaining) when remaining <= 0, do: {:close, conn}

  defp drain_body(conn, remaining) do
    chunk_size = min(remaining, @drain_chunk_bytes)

    case read_body(conn,
           length: chunk_size,
           read_length: chunk_size,
           read_timeout: @drain_read_timeout_ms
         ) do
      {:ok, _discard, conn} ->
        {:ok, conn}

      {:more, chunk, conn} ->
        read_bytes = byte_size(chunk)

        if read_bytes <= 0 or remaining - read_bytes <= 0 do
          {:close, conn}
        else
          drain_body(conn, remaining - read_bytes)
        end

      {:error, _reason} ->
        {:close, conn}
    end
  rescue
    _ -> {:close, conn}
  end

  defp render_too_large(conn, error, stack) do
    case render_errors_opts(conn) do
      nil ->
        send_resp(conn, 413, "Request Entity Too Large")

      opts ->
        conn =
          conn
          |> maybe_fetch_query_params()
          |> put_error_view_and_format(opts)
          |> put_status(413)
          |> Controller.put_root_layout(opts[:root_layout] || false)
          |> Controller.put_layout(opts[:layout] || false)

        format = Controller.get_format(conn)
        template = "413.#{format}"

        assigns = %{
          kind: :error,
          reason: error,
          stack: stack,
          status: 413,
          __changed__: nil
        }

        Controller.render(conn, template, assigns)
    end
  end

  defp render_errors_opts(conn) do
    case conn.private[:phoenix_endpoint] do
      endpoint when is_atom(endpoint) and not is_nil(endpoint) ->
        opts = endpoint.config(:render_errors) || []
        if Keyword.get(opts, :formats), do: opts, else: nil

      _ ->
        nil
    end
  end

  defp maybe_fetch_query_params(conn) do
    fetch_query_params(conn)
  rescue
    Plug.Conn.InvalidQueryError ->
      case conn.params do
        %Plug.Conn.Unfetched{} -> %{conn | query_params: %{}, params: %{}}
        _ -> conn
      end
  end

  defp put_error_view_and_format(conn, opts) do
    formats =
      opts
      |> Keyword.fetch!(:formats)
      |> Enum.map(fn {k, v} -> {Atom.to_string(k), v} end)

    [{fallback_format, fallback_view} | _] = formats

    try do
      conn =
        case conn.private do
          %{phoenix_format: format} when is_binary(format) -> conn
          _ -> Controller.accepts(conn, Enum.map(formats, &elem(&1, 0)))
        end

      format = Controller.get_format(conn)

      case List.keyfind(formats, format, 0) do
        {_, view} ->
          Controller.put_view(conn, view)

        nil ->
          conn
          |> Controller.put_format(fallback_format)
          |> Controller.put_view(fallback_view)
      end
    rescue
      Phoenix.NotAcceptableError ->
        conn
        |> Controller.put_format(fallback_format)
        |> Controller.put_view(fallback_view)
    end
  end

  # These connectors expose the formal proof submission tool. By the time
  # Ash receives its document argument, repeated JSON keys are indistinguishable.
  defp request_opts(%{method: "POST", path_info: ["mcp" | scope]}, opts)
       when scope in [[], ["techtree"], ["workspace"]] do
    Keyword.update!(opts, :json_decoder, &{__MODULE__, :decode_mcp!, [&1]})
  end

  defp request_opts(_conn, opts), do: opts

  @doc false
  def decode_mcp!(bytes, decoder) do
    case decoder.decode!(bytes) do
      %{"method" => "tools/call", "params" => %{"name" => "techtree_formal_proof_submit"}} ->
        case Regents.Techtree.PostMath.Proof.decode_json(bytes) do
          {:ok, request} -> request
          {:error, reason} -> raise ArgumentError, reason
        end

      request ->
        request
    end
  end

  defp compiled_opts(opts) do
    key = {__MODULE__, opts}

    case :persistent_term.get(key, :miss) do
      :miss ->
        {parsers, rest} = Keyword.pop!(opts, :parsers)

        compiled =
          rest
          |> Keyword.put_new(:body_reader, {RegentsWeb.Account.AgentBodyReader, :read_body, []})
          |> Keyword.put(
            :parsers,
            Enum.map(parsers, &{RegentsWeb.Plugs.Parsers.LastRead, parser: &1})
          )
          |> Plug.Parsers.init()

        :persistent_term.put(key, compiled)
        compiled

      compiled ->
        compiled
    end
  end
end
