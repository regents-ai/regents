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

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    Plug.Parsers.call(conn, compiled_opts(request_opts(conn, opts)))
  rescue
    error ->
      conn =
        case conn.private[:mcp_address_settle] do
          settle when is_function(settle, 1) -> settle.(conn)
          _ -> conn
        end

      Plug.Conn.WrapperError.reraise(conn, :error, error, __STACKTRACE__)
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
