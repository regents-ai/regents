defmodule Regents.Security.FleetInvariantProofTest do
  @moduledoc """
  Whole-application mechanical security invariant proofs for `regents`.

  Rather than checking isolated fixtures, these invariants walk every loaded
  Ash domain and resource (62 domains / 235+ resources), every hosted MCP
  connector, every `/admin` route in `RegentsWeb.Router`, every CSV export
  controller, and every SSRF / authorization boundary across `platform/lib`
  so regressions are blocked automatically in CI.
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, McpConnectors, Router}
  alias RegentsWeb.Account.AgentBodyReader
  alias RegentsWeb.Plugs.McpAgent

  @ash_apps [:regents, :regent_identity, :regent_payments, :regent_agents, :regent_points]

  @sensitive_attr_pattern ~r/(?:cogs|secret|password|private_key|signing_key|webhook_secret|api_key|stripe_refund_reference)/

  @commerce_tool_pattern ~r/(?:x402|payment|bounty|offer|checkout|invoice|swap|bid|auction|escrow)/

  @admin_live_sessions [:patchbay_moderation, :patchbay_offers_admin]

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  defp all_ash_resources do
    @ash_apps
    |> Enum.flat_map(&Application.get_env(&1, :ash_domains, []))
    |> Enum.flat_map(&Ash.Domain.Info.resources/1)
    |> Enum.uniq()
  end

  defp all_connectors do
    [McpConnectors.fetch!(:unified) | McpConnectors.scoped()]
  end

  defp unique_ip(seed) do
    a = rem(seed, 250) + 1
    b = rem(div(seed, 250), 250) + 1
    {203, 0, b, a}
  end

  defp mcp_conn(path, rpc, ip) do
    conn(:post, path)
    |> Map.put(:remote_ip, ip)
    |> put_req_header("content-type", "application/json")
    |> Map.put(:body_params, rpc)
  end

  describe "Invariant 1: Whole-app Ash resource authorization & sensitive-field proofs" do
    test "zero public Ash calculations bypass authorization with authorize?: false across all 235+ resources" do
      resources = all_ash_resources()
      assert length(resources) >= 200

      violations =
        for resource <- resources,
            calc <- Ash.Resource.Info.calculations(resource),
            calc.public?,
            inspect(calc.calculation) =~ "authorize?: false",
            do: {resource, calc.name}

      assert violations == [],
             "Found public?: true Ash calculations using authorize?: false: #{inspect(violations)}"
    end

    test "every COGS, secret, password, key, or Stripe refund attribute across all Ash resources is non-public, sensitive, or field-policy guarded" do
      violations =
        for resource <- all_ash_resources(),
            attr <- Ash.Resource.Info.attributes(resource),
            Regex.match?(@sensitive_attr_pattern, Atom.to_string(attr.name)),
            attr.public? and not attr.sensitive?,
            not Enum.any?(Ash.Policy.Info.field_policies(resource), fn fp ->
              attr.name in List.wrap(fp.fields)
            end),
            do: {resource, attr.name}

      assert violations == [],
             "Found unguarded sensitive/COGS Ash attributes: #{inspect(violations)}"
    end

    test "every Ash resource declaring Ash.Policy.Authorizer defines at least one policy" do
      violations =
        for resource <- all_ash_resources(),
            Ash.Policy.Authorizer in Ash.Resource.Info.authorizers(resource),
            Ash.Policy.Info.policies(resource) == [],
            do: resource

      assert violations == [],
             "Found policy-authorized Ash resources with empty policy blocks: #{inspect(violations)}"
    end
  end

  describe "Invariant 2: Whole-app MCP connector fail-closed & raw-body matrix" do
    test "every hosted MCP connector captures SIWA raw_body above 8 KiB in AgentBodyReader" do
      payload = Jason.encode!(%{jsonrpc: "2.0", id: 1, pad: String.duplicate("x", 12_000)})
      assert byte_size(payload) > 8_192

      for spec <- all_connectors() do
        req =
          conn(:post, spec.path, payload)
          |> put_req_header("content-type", "application/json")

        assert {:ok, ^payload, updated} = AgentBodyReader.read_body(req, []),
               "AgentBodyReader failed on MCP connector #{spec.id} (#{spec.path})"

        assert updated.assigns.raw_body == payload,
               "AgentBodyReader omitted assigns.raw_body on #{spec.id} (#{spec.path})"
      end
    end

    test "every hosted MCP connector fails closed (401, no actor) on hostile/unknown methods and unknown tools" do
      hostile = [
        %{},
        %{"method" => "resources/read", "params" => %{"uri" => "file:///etc/passwd"}},
        %{"method" => "prompts/get", "params" => %{"name" => "secret"}},
        %{"method" => "tools/call", "params" => %{"name" => nil}},
        %{"method" => "tools/call", "params" => %{"name" => "nonexistent_privilege_probe"}}
      ]

      for spec <- all_connectors() do
        ip = unique_ip(System.unique_integer([:positive]))

        for payload <- hostile do
          res = McpAgent.call(mcp_conn(spec.path, payload, ip), spec.id)

          assert res.halted and res.status == 401,
                 "Connector #{spec.id} did not fail closed with 401 on #{inspect(payload)} (got #{inspect(res.status)})"

          refute Ash.PlugHelpers.get_actor(res)
        end
      end
    end

    test "every :required MCP connector rejects unauthenticated initialize and tools/list with 401" do
      for spec <- all_connectors(), spec.auth_mode == :required do
        ip = unique_ip(System.unique_integer([:positive]))

        for method <- ~w(initialize tools/list ping) do
          res = McpAgent.call(mcp_conn(spec.path, %{"method" => method}, ip), spec.id)

          assert res.halted and res.status == 401,
                 "Required connector #{spec.id} admitted unauthenticated #{method}"

          refute Ash.PlugHelpers.get_actor(res)
        end
      end
    end

    test "strict non-commerce connectors exclude payment/commerce tools, and all non-commerce connectors exclude x402/bounty/offer/swap/auction tools" do
      strict_non_payment = [:patchbay_chatgpt, :docs, :keyfleet]
      x402_market_pattern = ~r/(?:x402|bounty|offer|swap|bid|auction|escrow)/

      for spec <- all_connectors(), not spec.commerce? do
        tools = McpConnectors.allowed_tools(spec.id)
        assert is_list(tools)

        pattern =
          if spec.id in strict_non_payment, do: @commerce_tool_pattern, else: x402_market_pattern

        leaks =
          Enum.filter(tools, fn tool ->
            Regex.match?(pattern, Atom.to_string(tool))
          end)

        assert leaks == [],
               "Non-commerce connector #{spec.id} exposed forbidden commerce tools: #{inspect(leaks)}"
      end
    end
  end

  describe "Invariant 3: Whole-app /admin route isolation & CSV export hygiene" do
    test "every /admin route in RegentsWeb.Router is gated by :errors_admin or an explicit admin LiveView hook" do
      admin_routes =
        Router.__routes__()
        |> Enum.filter(fn route -> String.contains?(route.path, "/admin") end)

      assert length(admin_routes) >= 15

      for route <- admin_routes do
        method = route.verb |> Atom.to_string() |> String.upcase()

        sample_path =
          Regex.replace(~r/:[a-z_]+/, route.path, "sample") |> String.replace("*", "sample")

        info = Phoenix.Router.route_info(Router, method, sample_path, "regents.sh")
        pipes = if is_map(info), do: info[:pipe_through] || [], else: []

        lv_meta = get_in(route.metadata, [:phoenix_live_view])

        lv_guarded? =
          case lv_meta do
            {_mod, _action, _opts, %{name: name, extra: extra}} ->
              name in @admin_live_sessions or
                Enum.any?(Map.get(extra, :on_mount, []), fn hook ->
                  inspect(hook.id) =~ "Admin"
                end)

            _ ->
              false
          end

        assert :errors_admin in pipes or lv_guarded?,
               "Admin route #{method} #{route.path} lacks :errors_admin pipeline or admin LiveView hook (pipes=#{inspect(pipes)})"
      end
    end

    test "every CSV export controller sets private, no-store and nosniff headers" do
      web_root = Path.expand("../../../lib/regents_web", __DIR__)

      csv_files =
        web_root
        |> Path.join("**/*controller.ex")
        |> Path.wildcard()
        |> Enum.filter(fn path ->
          src = File.read!(path)
          String.contains?(src, "text/csv")
        end)

      assert csv_files != []

      for path <- csv_files do
        src = File.read!(path)

        assert src =~ ~s|put_resp_header("cache-control", "private, no-store")|,
               "CSV controller #{Path.basename(path)} missing cache-control: private, no-store"

        assert src =~ ~s|put_resp_header("x-content-type-options", "nosniff")|,
               "CSV controller #{Path.basename(path)} missing x-content-type-options: nosniff"
      end
    end
  end

  describe "Invariant 4: Anti-regression source invariants (SSRF single source of truth & zero System escalations in agent tools)" do
    test "zero duplicate hand-rolled private_v4? SSRF IP checkers exist inside platform/lib" do
      lib_root = Path.expand("../../../lib", __DIR__)

      duplicates =
        lib_root
        |> Path.join("**/*.ex")
        |> Path.wildcard()
        |> Enum.filter(fn path ->
          File.read!(path) =~ ~r/defp?\s+private_v4\?/
        end)

      assert duplicates == [],
             "Found duplicate hand-rolled private_v4? SSRF checkers (delegate to RegentHttp.Public.public_ip?/1): #{inspect(duplicates)}"
    end

    test "zero System actor escalations exist in Keyfleet Poll agent tool handlers" do
      poll_answer =
        Path.expand("../../../lib/regents_web/keyfleet/agent_tools/polls/answer.ex", __DIR__)
        |> File.read!()

      refute poll_answer =~ "%System{}",
             "Polls.Answer must authorize with the caller actor, never %System{}"
    end
  end
end
