defmodule RegentsWeb.AgentContractsTest do
  use ExUnit.Case, async: false
  alias Mix.Tasks.Regents.VerifyContracts.AgentParity
  alias RegentsWeb.{Endpoint, PublicDocuments}

  @behaviour Siwa.AgentAuthPlug.Client
  @impl true
  def verify_http_request(_payload, _opts),
    do: {:error, %{source: :siwa_plug, reason: :missing_proof}}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  test "the skill index and each advertised skill match the actual response bytes" do
    index = PublicDocuments.agent_skills_index()
    assert [] == AgentParity.check_skills(index)
    [first | rest] = index["skills"]

    assert [_] =
             AgentParity.check_skills(%{
               "skills" => [Map.put(first, "digest", "sha256:incorrect") | rest]
             })

    assert [_] = AgentParity.check_skills(%{"skills" => rest})
  end

  test "an unsigned request to the paired brief exposes no account data" do
    conn =
      %{Plug.Test.conn(:get, "/api/agent/v1/return-brief") | remote_ip: {10, 249, 0, 1}}
      |> Plug.Conn.put_private(:paired_agent_proof, client: __MODULE__)
      |> Endpoint.call(Endpoint.init([]))

    assert conn.status in [401, 403]
    assert %{"error" => %{"code" => _}} = Jason.decode!(conn.resp_body)
    refute conn.resp_body =~ "next_actions"
    assert Plug.Conn.get_resp_header(conn, "cache-control") == ["no-store"]
  end

  test "summary query parameters preserve the reading or its proper refusal" do
    for {action, path, expected} <- [
          {:stake_summary, "/api/v1/staking/summary", 503},
          {:redeem_summary, "/api/agent/v1/redeem/summary", 403}
        ] do
      for suffix <- ["", "?utm_source=test&_t=123"] do
        conn = Plug.Test.conn(:get, path <> suffix) |> Plug.Conn.fetch_query_params()
        response = RegentsWeb.AgentCapabilityController.call(conn, action)
        assert response.status == expected

        assert %{"error" => %{"message" => message, "hint" => hint}} =
                 Jason.decode!(response.resp_body)

        assert message != "" and hint != ""
      end
    end
  end

  test "HTTP accepts explicit null only for a nullable action argument" do
    for {input, expected} <- [
          {%{"action" => "claim_usdc", "amount" => nil}, 403},
          {%{"action" => nil}, 422},
          {%{"action" => "claim_usdc", "unknown" => nil}, 422}
        ] do
      conn = Plug.Test.conn(:post, "/api/agent/v1/staking/prepare", input)
      response = RegentsWeb.AgentCapabilityController.call(conn, :stake_prepare_steps)
      assert response.status == expected
      assert %{"error" => %{"hint" => hint}} = Jason.decode!(response.resp_body)
      assert byte_size(hint) > 0
    end
  end

  test "invalid message arguments give the message-specific input refusal" do
    action = Ash.Resource.Info.action(RegentsWeb.AgentTools.Account, :leave_message)

    for domain <- [RegentsWeb.AgentTools, Regents.Messages] do
      tool = %AshAi.Tool{domain: domain, resource: RegentsWeb.AgentTools.Account, action: action}

      assert {:error, json} =
               RegentsWeb.McpInputCheck.check(tool, %{"input" => %{"topic" => nil}}, %{})

      assert %{"error" => %{"code" => "invalid_input", "hint" => hint}} = Jason.decode!(json)
      assert hint =~ "topic"
    end
  end

  test "a missing public browser handler fails parity even if the name appears elsewhere" do
    source = File.read!("assets/js/public_tools.ts")
    tools = [%{"name" => "regents_health", "requires" => "none"}]
    assert AgentParity.check_browser_handlers(tools, source) == []

    assert [_] =
             AgentParity.check_browser_handlers(
               tools,
               String.replace(source, "  regents_health: ()", "  regents_missing: ()")
             )
  end

  test "operation parity detects moved routes, changed verbs and duplicate identifiers" do
    original = [{"getExample", "GET", "/example"}]
    assert AgentParity.compare_operations(original, original) == []

    for modified <- [
          [{"getExample", "GET", "/elsewhere"}],
          [{"getExample", "POST", "/example"}],
          original ++ original
        ] do
      refute AgentParity.compare_operations(original, modified) == []
    end
  end

  test "a mismatched wallet preparation command fails the cross-transport check" do
    %{"tools" => tools} = File.read!("priv/tool_manifest.json") |> Jason.decode!()
    %{"commands" => commands} = File.read!("../cli/regents/commands.json") |> Jason.decode!()
    assert AgentParity.check_tools(commands, tools) == []

    changed =
      Enum.map(commands, fn
        %{"webmcp" => "regents_stake_prepare_steps"} = command ->
          Map.put(command, "path", "/wrong")

        other ->
          other
      end)

    assert [failure] = AgentParity.check_tools(changed, tools)
    assert failure =~ "regents_stake_prepare_steps"
  end

  test "sitemap omits private workspaces and dates the public changelog" do
    xml = PublicDocuments.sitemap()
    refute xml =~ "/keyfleet/activate</loc>"
    refute xml =~ "/account</loc>"
    assert xml =~ "/keyfleet/personal</loc>"
    assert xml =~ "/techtree/services/swarm-verify</loc>"
    assert xml =~ ~r"/changelog</loc><lastmod>\d{4}-\d{2}-\d{2}</lastmod>"
  end
end
