defmodule RegentsWeb.AuditAdversarialRegressionTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Chain.SignerPolicy
  alias Regents.StatusMetrics
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.{Cloak, Endpoint}
  alias RegentsWeb.Plugs.McpAgent
  alias RegentsWeb.Siwa.ConsoleLive

  @escrow_contract "0x1111111111111111111111111111111111111111"
  @staking_contract "0x2222222222222222222222222222222222222222"
  @attacker_contract "0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  describe "SignerPolicy env-pinned target anti-widening" do
    test "caller-supplied allowed_targets cannot widen past env-pinned :escrow contract_address" do
      prev = Application.fetch_env(:regents, :escrow)
      Application.put_env(:regents, :escrow, contract_address: @escrow_contract)

      on_exit(fn ->
        case prev do
          {:ok, old} -> Application.put_env(:regents, :escrow, old)
          :error -> Application.delete_env(:regents, :escrow)
        end
      end)

      push_data = "0x" <> SignerPolicy.selector("pushRevenue()")

      assert :ok =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @escrow_contract,
                 data: push_data,
                 value: 0
               })

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @attacker_contract,
                 data: push_data,
                 value: 0,
                 allowed_targets: [@attacker_contract]
               })

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @escrow_contract,
                 data: push_data,
                 value: 0,
                 allowed_targets: [@escrow_contract, @attacker_contract]
               })
    end

    test "caller-supplied staking_contract cannot widen past env-pinned :assist staking_contract_address" do
      prev = Application.fetch_env(:regents, :assist)
      Application.put_env(:regents, :assist, staking_contract_address: @staking_contract)

      on_exit(fn ->
        case prev do
          {:ok, old} -> Application.put_env(:regents, :assist, old)
          :error -> Application.delete_env(:regents, :assist)
        end
      end)

      base_usdc = String.downcase(USDC.asset())
      "0x" <> attacker_hex = @attacker_contract
      spender_word = String.pad_leading(attacker_hex, 64, "0")
      amount_word = String.duplicate("00", 31) <> "01"

      attacker_approve =
        "0x" <> SignerPolicy.selector("approve(address,uint256)") <> spender_word <> amount_word

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: attacker_approve,
                 value: 0,
                 staking_contract: @attacker_contract
               })
    end
  end

  describe "McpAgent Plug.Conn.Unfetched body_params guard" do
    test "POST /mcp with non-JSON Content-Type fails cleanly with 415 without crashing on %Plug.Conn.Unfetched{}" do
      conn =
        %{conn(:post, "/mcp", "not json") | remote_ip: {10, 240, 99, 1}}
        |> put_req_header("content-type", "text/plain")
        |> Endpoint.call(Endpoint.init([]))

      refute conn.status == 500
      assert conn.status in [400, 415, 401]

      # Direct plug call with unfetched body_params must also never raise UndefinedFunctionError
      direct =
        %{conn(:post, "/mcp", "plain text") | remote_ip: {10, 240, 99, 2}}
        |> put_req_header("content-type", "text/plain")
        |> McpAgent.call(:unified)

      assert direct.halted
      assert direct.status == 415
    end
  end

  describe "SIWA ConsoleLive concurrent policy-toggle guard" do
    test "ignores concurrent toggle_policy while an :update_policies task for the same site is already in flight" do
      site_id = "site-123"
      in_flight_ref = make_ref()

      socket = %Phoenix.LiveView.Socket{
        assigns: %{
          __changed__: %{},
          site_id: site_id,
          busy: %{in_flight_ref => {:update_policies, site_id, %{"requirePqHybrid" => true}}},
          site: %{
            value: %{
              site: %{"id" => site_id, "policies" => %{"requirePqHybrid" => false}}
            }
          }
        }
      }

      {:noreply, next_socket} =
        ConsoleLive.handle_event("toggle_policy", %{"policy" => "requirePqHybrid"}, socket)

      assert next_socket == socket
    end
  end

  describe "StatusMetrics sargable SQL and ETS caching" do
    test "snapshot(fresh: true) executes all sargable daily Postgres queries without error and avoids :persistent_term" do
      snap = StatusMetrics.snapshot(fresh: true)

      assert is_map(snap)
      assert is_list(snap["days"])
      assert snap["days"] != []
      assert is_list(snap["products"])
      assert length(snap["products"]) >= 5

      # Verify no StatusMetrics refresh keys leak into :persistent_term
      pt_keys = :persistent_term.get() |> Enum.map(&elem(&1, 0))

      refute Enum.any?(pt_keys, fn
               {StatusMetrics, _} -> true
               StatusMetrics -> true
               _ -> false
             end)
    end
  end

  describe "Cloak ETS caching and factual parity" do
    test "release_checksums and github_stars use ETS instead of :persistent_term and publish accurate 47 TLA+ / E2EE v4 facts" do
      checksums = Cloak.release_checksums()
      _stars = Cloak.github_stars()

      assert is_binary(checksums.tag)

      pt_keys = :persistent_term.get() |> Enum.map(&elem(&1, 0))

      refute Enum.any?(pt_keys, fn
               {Cloak, _} -> true
               Cloak -> true
               _ -> false
             end)

      cloak_md = Cloak.markdown()
      assert cloak_md =~ "E2EE v4"

      hub_html =
        render_component(&RegentsWeb.Cloak.CloakLive.download_hub/1,
          checksums: checksums
        )

      assert hub_html =~ "47 TLA+ formal models"
    end
  end
end
