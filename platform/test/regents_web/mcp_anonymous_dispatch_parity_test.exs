defmodule RegentsWeb.McpAnonymousDispatchParityTest do
  @moduledoc """
  Locks the contract between anonymous MCP discovery (`tools/list`) and anonymous
  execution (`McpAgent` / `McpConnectors.auth_required_tool?/2`), plus explicit
  `transportAccess` and `executionLocation` metadata on every server card.
  """

  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, McpConnectors, PublicDocuments}

  @anonymous_connectors [:docs, :keyfleet, :autolaunch, :patchbay_chatgpt]

  describe "anonymous discovery vs execution parity" do
    for connector_id <- @anonymous_connectors do
      test "every tool returned by anonymous tools/list on #{connector_id} is admitted without 401" do
        spec = McpConnectors.fetch!(unquote(connector_id))

        init_conn = post_mcp(spec.path, %{
          "jsonrpc" => "2.0",
          "id" => 1,
          "method" => "initialize",
          "params" => %{
            "protocolVersion" => "2025-11-25",
            "capabilities" => %{},
            "clientInfo" => %{"name" => "parity-test", "version" => "0.1"}
          }
        })

        assert init_conn.status == 200
        session_id = get_resp_header(init_conn, "mcp-session-id") |> List.first()
        assert is_binary(session_id) and session_id != ""

        list_conn =
          post_mcp(
            spec.path,
            %{"jsonrpc" => "2.0", "id" => 2, "method" => "tools/list", "params" => %{}},
            session_id
          )

        assert list_conn.status == 200
        listed_tools = decode_mcp_body(list_conn)["result"]["tools"]
        assert is_list(listed_tools) and listed_tools != []

        for tool <- listed_tools do
          name = tool["name"]

          refute McpConnectors.auth_required_tool?(spec.id, name),
                 "#{spec.path} advertised #{name} anonymously in tools/list, " <>
                   "but McpConnectors.auth_required_tool?(#{inspect(spec.id)}, #{inspect(name)}) returned true"

          call_conn =
            post_mcp(
              spec.path,
              %{
                "jsonrpc" => "2.0",
                "id" => 3,
                "method" => "tools/call",
                "params" => %{"name" => name, "arguments" => %{}}
              },
              session_id
            )

          refute call_conn.status == 401,
                 "#{spec.path} returned 401 for anonymously advertised tool #{name}: #{call_conn.resp_body}"
        end
      end
    end

    test "auth-required connectors refuse anonymous initialize cleanly and declare transportAccess honestly" do
      for id <- [:unified, :patchbay, :techtree, :workspace] do
        spec = McpConnectors.fetch!(id)
        access = McpConnectors.transport_access(id)
        assert access["anonymousInitialize"] == false
        assert access["anonymousToolsList"] == false

        conn =
          post_mcp(spec.path, %{
            "jsonrpc" => "2.0",
            "id" => 1,
            "method" => "initialize",
            "params" => %{
              "protocolVersion" => "2025-11-25",
              "capabilities" => %{},
              "clientInfo" => %{"name" => "parity-test", "version" => "0.1"}
            }
          })

        assert conn.status == 401
      end
    end
  end

  describe "server card transportAccess, executionLocation, and relatedProducts" do
    test "unified and scoped server cards publish accurate transportAccess and executionLocation" do
      unified = PublicDocuments.mcp_server_card()
      assert unified["executionLocation"] == "hosted"
      assert unified["transportAccess"]["anonymousInitialize"] == false
      assert unified["transportAccess"]["anonymousToolsCall"] == "single_public_tool"
      assert unified["transportAccess"]["publicToolCount"] == 1

      related_names = Enum.map(unified["relatedProducts"], & &1["name"])
      assert "Chainagent" in related_names
      assert "Regents Defend" in related_names

      for spec <- McpConnectors.scoped() do
        card = McpConnectors.server_card(spec.id)
        assert card["executionLocation"] == "hosted"
        assert is_map(card["transportAccess"])
        assert card["transportAccess"]["anonymousInitialize"] == McpConnectors.anonymous_initialize?(spec.id)
        assert card["transportAccess"]["publicToolCount"] == length(McpConnectors.public_tool_names(spec.id))
      end

      for remote <- McpConnectors.all_remotes() do
        assert remote["executionLocation"] == "hosted"
        assert is_boolean(remote["anonymousInitialize"])
        assert is_integer(remote["publicToolCount"])
      end
    end
  end

  defp post_mcp(path, payload, session_id \\ nil) do
    conn =
      conn(:post, path, Jason.encode!(payload))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json, text/event-stream")

    conn =
      if is_binary(session_id),
        do: put_req_header(conn, "mcp-session-id", session_id),
        else: conn

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp decode_mcp_body(conn) do
    body = conn.resp_body

    case Regex.run(~r/^data:\s*(.+)$/m, body) do
      [_, json] -> Jason.decode!(json)
      nil -> Jason.decode!(body)
    end
  end
end
