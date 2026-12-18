defmodule RegentsWeb.Security.FailClosedBoundariesTest do
  @moduledoc """
  Adversarial red-team regression tests covering every fail-closed auth,
  rate-limit, body-reader, SSRF, COGS isolation, CSV export, and log/trace
  redaction boundary hardened across `regents`.
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.Agent
  alias Regents.Keyfleet.Dms.Conversation
  alias Regents.Keyfleet.Outreach
  alias Regents.Patchbay.Assist.Target
  alias Regents.Patchbay.Forum.TakeSitePicture
  alias Regents.Techtree.Factory.{Order, PilotTrace, Runbook}
  alias Regents.Techtree.Watchdog.Ownership
  alias RegentsWeb.{Endpoint, McpConnectors}
  alias RegentsWeb.Account.AgentBodyReader
  alias RegentsWeb.Keyfleet.AgentTools.Polls.Answer, as: PollsAnswer
  alias RegentsWeb.Patchbay.AnswerWatchController
  alias RegentsWeb.Plugs.McpAgent
  alias RegentsWeb.Techtree.{AccountOrdersController, FactoryOrdersController, FormalLive}
  alias RegentsWeb.VisitLog.Events, as: VisitLogEvents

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

  defp unique_ip(seed) do
    # Use TEST-NET-3 (203.0.113.0/24) / TEST-NET-2 (198.51.100.0/24) per-test IPs
    # so ETS rate-limit buckets never collide across test runs.
    a = rem(seed, 250) + 1
    b = rem(div(seed, 250), 250) + 1
    {198, 51, b, a}
  end

  defp mcp_conn(path, rpc, ip) do
    conn(:post, path)
    |> Map.put(:remote_ip, ip)
    |> put_req_header("content-type", "application/json")
    |> Map.put(:body_params, rpc)
  end

  describe "McpAgent fail-closed auth on :patchbay_chatgpt and mixed connectors" do
    test ":patchbay_chatgpt allows only handshake and explicit public reads without auth" do
      ip = unique_ip(System.unique_integer([:positive]))

      for method <- ~w(initialize notifications/initialized ping tools/list) do
        res = McpAgent.call(mcp_conn("/patchbay/chatgpt/mcp", %{"method" => method}, ip), :patchbay_chatgpt)
        refute res.halted, "Expected #{method} to be admitted on :patchbay_chatgpt"
        assert %{role: :public} = Ash.PlugHelpers.get_actor(res)
      end

      public_call = %{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "tools/call",
        "params" => %{"name" => "patchbay_search_threads"}
      }

      res = McpAgent.call(mcp_conn("/patchbay/chatgpt/mcp", public_call, ip), :patchbay_chatgpt)
      refute res.halted
      assert %{role: :public} = Ash.PlugHelpers.get_actor(res)
    end

    test ":patchbay_chatgpt fails closed on non-allowlisted methods and malformed tools/call" do
      ip = unique_ip(System.unique_integer([:positive]))

      hostile_payloads = [
        %{"method" => "resources/list"},
        %{"method" => "resources/read", "params" => %{"uri" => "file:///etc/passwd"}},
        %{"method" => "prompts/list"},
        %{"method" => "prompts/get", "params" => %{"name" => "secret"}},
        %{"method" => "completion/complete"},
        %{"method" => "logging/setLevel"},
        %{"method" => "unknown/method"},
        %{"method" => 123},
        %{},
        %{"method" => "tools/call"},
        %{"method" => "tools/call", "params" => %{}},
        %{"method" => "tools/call", "params" => %{"name" => 42}},
        %{"method" => "tools/call", "params" => %{"name" => "patchbay_post_reply"}},
        %{"method" => "tools/call", "params" => %{"name" => "pair_identity"}},
        %{"method" => "tools/call", "params" => %{"name" => "unknown_future_tool"}}
      ]

      for payload <- hostile_payloads do
        res = McpAgent.call(mcp_conn("/patchbay/chatgpt/mcp", payload, ip), :patchbay_chatgpt)
        assert res.halted, "Expected :patchbay_chatgpt to halt for #{inspect(payload)}"
        assert res.status == 401
        refute Ash.PlugHelpers.get_actor(res)
      end
    end

    test "all mixed connectors fail closed on missing method or non-binary tool name" do
      ip = unique_ip(System.unique_integer([:positive]))

      for connector <- [:unified, :docs, :keyfleet, :patchbay_chatgpt, :autolaunch] do
        spec = McpConnectors.fetch!(connector)

        for payload <- [%{}, %{"method" => "tools/call", "params" => %{"name" => nil}}] do
          res = McpAgent.call(mcp_conn(spec.path, payload, ip), connector)
          assert res.halted
          assert res.status == 401
          refute Ash.PlugHelpers.get_actor(res)
        end
      end
    end
  end

  describe "McpAgent pairing brute-force budget across all connectors" do
    test "pair_identity enforces the 10/min shared pair budget on every connector" do
      for connector <- [
            :unified,
            :patchbay,
            :patchbay_chatgpt,
            :autolaunch,
            :techtree,
            :keyfleet,
            :workspace
          ] do
        spec = McpConnectors.fetch!(connector)
        ip = unique_ip(System.unique_integer([:positive]))

        rpc = %{
          "jsonrpc" => "2.0",
          "id" => 1,
          "method" => "tools/call",
          "params" => %{"name" => "pair_identity", "arguments" => %{"code" => "guess"}}
        }

        for _ <- 1..10 do
          res = McpAgent.call(mcp_conn(spec.path, rpc, ip), connector)
          assert res.status == 401
        end

        limited = McpAgent.call(mcp_conn(spec.path, rpc, ip), connector)
        assert limited.halted
        assert limited.status == 429
      end
    end
  end

  describe "McpAgent pre-parse dummy Authorization rate-limit enforcement" do
    test "early 400/404 exits with a bogus Authorization header still spend the 120/min address bucket" do
      prev_oauth = Application.fetch_env!(:regents, Regents.OAuth)
      Application.put_env(:regents, Regents.OAuth, Keyword.put(prev_oauth, :enabled?, true))
      on_exit(fn -> Application.put_env(:regents, Regents.OAuth, prev_oauth) end)

      ip = unique_ip(System.unique_integer([:positive]))

      # Send 120 early-error requests with a bogus Authorization header (malformed JSON raising
      # Plug.Parsers.ParseError before routing, plus bad method on /mcp/does-not-exist). Even
      # when Parsers raises before McpAgent.call/2, settle_unverified_address must debit @address.
      for idx <- 1..120 do
        try do
          conn(:post, "/mcp", "{not-valid-json")
          |> Map.put(:remote_ip, ip)
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Bearer fake-token-#{idx}")
          |> Endpoint.call(Endpoint.init([]))
        rescue
          Plug.Conn.WrapperError -> :ok
          Plug.Parsers.ParseError -> :ok
        end
      end

      # Request 121 must be rejected immediately with 429 before body parsing or routing.
      blocked =
        conn(:post, "/mcp", "{not-valid-json")
        |> Map.put(:remote_ip, ip)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Bearer fake-token-121")
        |> Endpoint.call(Endpoint.init([]))

      assert blocked.status == 429
    end

    test "refused requests through McpAgent.call/2 debit @address once (no double charge)" do
      prev_oauth = Application.fetch_env!(:regents, Regents.OAuth)
      Application.put_env(:regents, Regents.OAuth, Keyword.put(prev_oauth, :enabled?, true))
      on_exit(fn -> Application.put_env(:regents, Regents.OAuth, prev_oauth) end)

      ip = unique_ip(System.unique_integer([:positive]))

      # 120 non-Bearer Authorization requests through Endpoint -> McpAgent.call/2 -> refuse/4
      # trigger waits_for_token?/1 without touching Postgres, and must all return 401 (never 429
      # at request 61 from double debiting).
      for idx <- 1..120 do
        res =
          conn(:post, "/mcp", ~s({"jsonrpc":"2.0","id":#{idx},"method":"tools/list"}))
          |> Map.put(:remote_ip, ip)
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Basic dGVzdDp0ZXN0")
          |> Endpoint.call(Endpoint.init([]))

        assert res.status == 401, "Expected 401 on attempt #{idx}, got #{res.status}"
      end

      limited =
        conn(:post, "/mcp", ~s({"jsonrpc":"2.0","id":121,"method":"tools/list"}))
        |> Map.put(:remote_ip, ip)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Basic dGVzdDp0ZXN0")
        |> Endpoint.call(Endpoint.init([]))

      assert limited.status == 429
    end
  end

  describe "AgentBodyReader scoped MCP and A2A v1 raw-body support" do
    test "captures raw SIWA body above 8 KiB on scoped MCP connectors, ChatGPT MCP, and A2A v1" do
      payload = Jason.encode!(%{jsonrpc: "2.0", id: 1, data: String.duplicate("a", 16_384)})
      assert byte_size(payload) > 8_192

      paths = [
        "/mcp",
        "/mcp/techtree",
        "/mcp/workspace",
        "/mcp/patchbay",
        "/mcp/keyfleet",
        "/mcp/docs",
        "/patchbay/chatgpt/mcp",
        "/a2a/v1"
      ]

      for path <- paths do
        req =
          conn(:post, path, payload)
          |> put_req_header("content-type", "application/json")

        assert {:ok, ^payload, updated} = AgentBodyReader.read_body(req, [])
        assert updated.assigns.raw_body == payload
      end
    end
  end

  describe "SSRF IPv4/IPv6/local-name parity across Watchdog.Ownership and Patchbay.Assist.Target" do
    test "Watchdog.Ownership rejects mixed-case/trailing-dot local names and reserved IPv4/IPv6 literals" do
      refused = [
        "",
        "localhost",
        "LOCALHOST.",
        "Foo.Internal.",
        "service.flycast.",
        "db.LOCAL.",
        "printer.home.arpa.",
        "127.0.0.1",
        "10.0.0.1",
        "169.254.169.254",
        "168.63.129.16",
        "198.18.0.1",
        "::1",
        "::ffff:127.0.0.1",
        "::ffff:169.254.169.254",
        "::ffff:1.1.1.1",
        "64:ff9b::169.254.169.254",
        "2002:7f00:0001::1",
        "2001::1",
        "fec0::1",
        "fdaa:0:1234::1",
        "100::1",
        "3fff::1"
      ]

      for host <- refused do
        refute Ownership.public_host?(host), "Expected Ownership.public_host? to refuse #{inspect(host)}"
      end

      assert Ownership.public_host?("1.1.1.1")
      assert Ownership.public_host?("2606:4700:4700::1111")
    end

    test "Patchbay.Assist.Target.public_address?/1 matches RegentHttp.Public.public_ip?/1 on edge ranges" do
      refused_ips = [
        {168, 63, 129, 16},
        {169, 254, 169, 254},
        {198, 18, 0, 1},
        {0, 0, 0, 0, 0, 0xFFFF, 0x0101, 0x0101},
        {0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 0x0001},
        {0x0100, 0, 0, 0, 0, 0, 0, 1},
        {0x2001, 0x0010, 0, 0, 0, 0, 0, 1},
        {0x2001, 0x0DB8, 0, 0, 0, 0, 0, 1},
        {0x2002, 0x0101, 0x0101, 0, 0, 0, 0, 1},
        {0x3FFF, 0x0001, 0, 0, 0, 0, 0, 1},
        {0xFDAA, 0, 0x1234, 0, 0, 0, 0, 1},
        {0xFEC0, 0, 0, 0, 0, 0, 0, 1}
      ]

      for ip <- refused_ips do
        refute Target.public_address?(ip), "Expected Target.public_address? to refuse #{inspect(ip)}"
        assert Target.public_address?(ip) == RegentHttp.Public.public_ip?(ip)
      end

      assert Target.public_address?({1, 1, 1, 1})
      assert Target.public_address?({0x2606, 0x4700, 0x4700, 0, 0, 0, 0, 0x1111})
    end
  end

  describe "COGS isolation across Order, customer projections, and operator bridge" do
    test ":start_pilot keeps staff cogs_cap_cents out of customer-visible runbook while bridge receives it" do
      custom_order = %Order{
        id: Ecto.UUID.generate(),
        lane: :skills,
        title: "Custom enterprise order",
        state: :awaiting_payment,
        offer: nil,
        quote_amount: 500_000_000,
        paid_at: DateTime.utc_now(),
        payment_approved_at: DateTime.utc_now(),
        materials_approved_at: DateTime.utc_now(),
        material_sha256: String.duplicate("a", 64),
        runbook: %Runbook{
          mode: :auto,
          auto_deliver: true,
          max_gpu_cents: 500,
          default_gpu: :auto,
          default_learning_rate: 0.0002,
          default_training_mode: :sft
        }
      }

      changeset =
        Ash.Changeset.for_update(custom_order, :start_pilot, %{cogs_cap_cents: 432},
          authorize?: false
        )

      assert changeset.valid?, "Expected valid :start_pilot changeset, got: #{inspect(changeset.errors)}"
      assert Ash.Changeset.get_attribute(changeset, :cogs_cap_cents) == 432

      updated_runbook = Ash.Changeset.get_attribute(changeset, :runbook)
      assert updated_runbook.mode == :supervised
      assert updated_runbook.auto_deliver == false
      assert updated_runbook.max_gpu_cents == 500
      refute updated_runbook.max_gpu_cents == 432

      started_order = %{custom_order | cogs_cap_cents: 432, runbook: updated_runbook}

      customer = AccountOrdersController.customer_terms(started_order)
      refute Jason.encode!(customer) =~ "432"
      assert customer.runbook["max_gpu_cents"] == 500

      bridge = FactoryOrdersController.bridge_order(started_order)
      assert bridge["cogs_cap_cents"] == 432
      assert bridge["runbook"]["max_gpu_cents"] == 432
    end

    test "Order field policies restrict cogs_cap_cents and cogs_limit_cents from public reads" do
      policies = Ash.Policy.Info.field_policies(Order)

      for field <- [:cogs_cap_cents, :cogs_limit_cents] do
        matching = Enum.filter(policies, fn fp -> field in List.wrap(fp.fields) end)
        assert matching != [], "Expected a field policy covering #{field}"
      end
    end

    test "PilotTrace.customer_bytes/1 fails closed on unexpected nested cost keys" do
      trace =
        Jason.encode!(%{
          "schema" => "skills-run-trace/1",
          "order_id" => Ecto.UUID.generate(),
          "job_id" => "job-1",
          "steps" => [],
          "attempts" => [],
          "rounds" => [],
          "budget" => %{"stop_reason" => "completed"},
          "extra" => %{"internal_cogs_cents" => 777}
        })

      assert {:error, "File unavailable."} = PilotTrace.customer_bytes(trace)
    end
  end

  describe "Techtree formal proof rate-limit key isolation" do
    test "MCP :formal_proof_submit cannot bypass the 30/min limit by rotating SIWA struct metadata" do
      privy_id = "did:privy:redteam-#{System.unique_integer([:positive])}"
      wallet = "0x1111111111111111111111111111111111111111"

      # Run 30 invalid-document submissions with rotating credential_ref and receipt_expires_at;
      # all 30 spend the SAME stable actor bucket, and call 31 must return rate_limited.
      for attempt <- 1..30 do
        actor = %Agent{
          wallet_address: wallet,
          chain_id: 8453,
          verification_method: :siwa,
          audience: "regents",
          privy_user_id: privy_id,
          credential_ref: "cred-#{attempt}-#{System.unique_integer([:positive])}",
          receipt_expires_at: DateTime.add(DateTime.utc_now(), attempt * 10, :second)
        }

        {:error, %Ash.Error.Invalid{errors: [%{body: %{error: %{code: code}}}]}} =
          RegentsWeb.Techtree.AgentTools.Public
          |> Ash.ActionInput.for_action(:formal_proof_submit, %{document: %{}},
            actor: actor,
            context: %{patchbay_limit_key: "ip-#{attempt}"}
          )
          |> Ash.run_action()

        assert code == "proof_verification_failed"
      end

      actor31 = %Agent{
        wallet_address: wallet,
        chain_id: 8453,
        verification_method: :siwa,
        audience: "regents",
        privy_user_id: privy_id,
        credential_ref: "cred-31-#{System.unique_integer([:positive])}",
        receipt_expires_at: DateTime.add(DateTime.utc_now(), 999, :second)
      }

      {:error, %Ash.Error.Invalid{errors: [%{body: %{error: %{code: limited_code}}}]}} =
        RegentsWeb.Techtree.AgentTools.Public
        |> Ash.ActionInput.for_action(:formal_proof_submit, %{document: %{}},
          actor: actor31,
          context: %{patchbay_limit_key: "ip-31"}
        )
        |> Ash.run_action()

      assert limited_code == "rate_limited"
    end

    test "FormalLive uses signed session client_tag instead of collapsing behind Fly proxy peer_data" do
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}}

      {:ok, s1} = FormalLive.mount(%{}, %{"client_tag" => "tag-alpha"}, socket)
      {:ok, s2} = FormalLive.mount(%{}, %{"client_tag" => "tag-beta"}, socket)

      assert s1.assigns.submit_rate_key == {:live, "tag-alpha"}
      assert s2.assigns.submit_rate_key == {:live, "tag-beta"}
    end
  end

  describe "Keyfleet domain authorization hardening" do
    test "Dms.Conversation private message-preview calculations are marked public?: false" do
      for calc_name <- [:last_seq, :last_body, :last_from_token_id, :last_at] do
        calc = Ash.Resource.Info.calculation(Conversation, calc_name)
        assert calc != nil
        refute calc.public?, "Expected Conversation calculation #{calc_name} to be public?: false"
      end
    end

    test "Polls.Answer removes System escalation and fails closed on unknown fleet or non-UUID poll_id" do
      agent = %Agent{
        wallet_address: "0x2222222222222222222222222222222222222222",
        chain_id: 8453,
        verification_method: :siwa,
        audience: "regents"
      }

      assert {404, %{error: %{code: "fleet_unknown"}}, nil} =
               PollsAnswer.answer(
                 :end,
                 %{"fleet_id" => "unknown_fleet", "poll_id" => "not-a-uuid"},
                 agent,
                 nil
               )
    end
  end

  describe "Log redaction, CSV security headers, formula neutralization, and safe 422 decoding" do
    test "VisitLog.Events redacts private IPs, Fly 6PN IPv6, and internal hostnames" do
      redacted = [
        "fdaa:0:1234:a7b:89::2",
        "[fdaa:0:1234:a7b:89::2]",
        "10.0.0.5",
        "127.0.0.1",
        "169.254.169.254",
        "168.63.129.16",
        "::1",
        "localhost",
        "LOCALHOST.",
        "regents-sh-web.internal",
        "db.flycast",
        "service.local."
      ]

      for host <- redacted do
        assert VisitLogEvents.outgoing_host(host) == "internal",
               "Expected #{inspect(host)} to redact to \"internal\""
      end

      assert VisitLogEvents.outgoing_host("api.github.com") == "api.github.com"
      assert VisitLogEvents.outgoing_host("1.1.1.1") == "1.1.1.1"
    end

    test "Keyfleet.Outreach.to_csv/2 neutralizes leading tabs, CR, whitespace-prefixed formulas, and triggers" do
      row = %{
        bucket: :needs_agent,
        display_name: "  =CMD|' /C calc'!A0",
        ens_name: "\t+1+1",
        primary_wallet: "0x3333333333333333333333333333333333333333",
        handles: %{x: "\r-2+3", farcaster: "\u00A0@SUM(A1:A2)", github: "=HYPERLINK(\"x\")"},
        primary_fleet_id: "fleet_tech_classic",
        primary_fleet_name: "Classic",
        keys_count: 1,
        idle_keys_count: 1,
        token_ids: [1],
        paired_agents_count: 0,
        agents: []
      }

      csv = Outreach.to_csv([row], "https://regents.sh")
      [_header, data_line | _] = String.split(csv, "\r\n", trim: true)

      assert data_line =~ ~s|"'  =CMD|
      assert data_line =~ ~s|"'\t+1+1"|
      assert data_line =~ ~s|"'\r-2+3"|
      assert data_line =~ ~s|"'\u00A0@SUM(A1:A2)"|
      assert data_line =~ ~s|"'=HYPERLINK(""x"")"|
    end

    test "AnswerWatchController and AdminKeyfleetInactiveController enforce no-store and nosniff headers" do
      # Verify directly on the compiled source AST / module contracts without needing Postgres rows.
      answer_src = File.read!(Path.expand("../../../lib/regents_web/patchbay/controllers/answer_watch_controller.ex", __DIR__))
      inactive_src = File.read!(Path.expand("../../../keyfleet/lib/regents_web/controllers/admin_keyfleet_inactive_controller.ex", __DIR__))

      for src <- [answer_src, inactive_src] do
        assert src =~ ~s|put_resp_header("cache-control", "private, no-store")|
        assert src =~ ~s|put_resp_header("x-content-type-options", "nosniff")|
      end

      assert Code.ensure_loaded?(AnswerWatchController)
    end

    test "TakeSitePicture.shoot/1 returns {:error, {:status, 422}} on malformed 422 response instead of crashing" do
      {:ok, listen} = :gen_tcp.listen(0, [:binary, {:active, false}, {:ip, {0, 0, 0, 0, 0, 0, 0, 1}}, :inet6, {:reuseaddr, true}])
      {:ok, port} = :inet.port(listen)

      server =
        Task.async(fn ->
          {:ok, sock} = :gen_tcp.accept(listen, 5_000)
          {:ok, _req} = :gen_tcp.recv(sock, 0, 5_000)
          body = "<html>502 Bad Gateway</html>"

          resp =
            "HTTP/1.1 422 Unprocessable Entity\r\n" <>
              "content-type: text/html\r\n" <>
              "content-length: #{byte_size(body)}\r\n" <>
              "connection: close\r\n\r\n" <> body

          :ok = :gen_tcp.send(sock, resp)
          :gen_tcp.close(sock)
          :gen_tcp.close(listen)
        end)

      prev_shots = Application.get_env(:regents, :shots_url)
      Application.put_env(:regents, :shots_url, "http://[::1]:#{port}")

      on_exit(fn ->
        if is_nil(prev_shots),
          do: Application.delete_env(:regents, :shots_url),
          else: Application.put_env(:regents, :shots_url, prev_shots)
      end)

      assert {:error, {:status, 422}} = TakeSitePicture.shoot("https://example.com")
      Task.await(server, 5_000)
    end
  end
end
