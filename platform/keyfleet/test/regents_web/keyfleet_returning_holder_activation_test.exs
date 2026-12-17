defmodule RegentsWeb.KeyfleetReturningHolderActivationTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Activation, Outreach}
  alias Regents.Keyfleet.Agents.Upkeep
  alias RegentsWeb.{AdminKeyfleetInactiveLive, Endpoint, Router, VisitLog}
  alias RegentsWeb.Components.{AppSidebar, KeyfleetActivationBanner}
  alias RegentsWeb.Keyfleet.{ActivateLive, PublicDocuments, Refusal}
  alias RegentsWeb.Keyfleet.Components.ScheduleCard

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  describe "Activation state machine, transports, and prompts" do
    test "derive_state/4 maps all five returning-holder states accurately" do
      assert Activation.derive_state(0, 0, 0, 0) == :no_keys
      assert Activation.derive_state(2, 0, 0, 2) == :needs_agent
      assert Activation.derive_state(2, 1, 0, 2) == :needs_automation
      assert Activation.derive_state(2, 1, 0, 0) == :needs_automation
      assert Activation.derive_state(2, 1, 1, 1) == :needs_presence
      assert Activation.derive_state(2, 1, 1, 0) == :active
    end

    test "default_transport/1 and parse_transport/2 select hosted MCP vs CLI safely" do
      assert Activation.default_transport(:chatgpt) == :mcp
      assert Activation.default_transport(:claude) == :mcp
      assert Activation.default_transport("chatgpt") == :mcp
      assert Activation.default_transport("claude") == :mcp
      assert Activation.default_transport(:claude_code) == :cli
      assert Activation.default_transport(:codex) == :cli
      assert Activation.default_transport(nil) == :cli

      assert Activation.default_transport([%{harness: :chatgpt}]) == :mcp
      assert Activation.default_transport([%{harness: :chatgpt}, %{harness: :codex}]) == :cli

      assert Activation.parse_transport("cli", :mcp) == :cli
      assert Activation.parse_transport("mcp", :cli) == :mcp
      assert Activation.parse_transport("webmcp", :cli) == :webmcp
      assert Activation.parse_transport(:webmcp, :cli) == :webmcp
      assert Activation.parse_transport("unknown", :mcp) == :mcp
    end

    test "activate_path/2 anchors each state to the exact incomplete step" do
      assert Activation.activate_path(:needs_agent, "fleet_tech_classic") ==
               "/keyfleet/activate?fleet=fleet_tech_classic#step-pair"

      assert Activation.activate_path(:needs_automation, "fleet_tech_classic") ==
               "/keyfleet/activate?fleet=fleet_tech_classic#step-automate"

      assert Activation.activate_path(:needs_presence, "fleet_tech_classic") ==
               "/keyfleet/activate?fleet=fleet_tech_classic#step-presence"

      assert Activation.activate_path(:active, "fleet_tech_classic") ==
               "/keyfleet/activate?fleet=fleet_tech_classic"

      assert Activation.activate_path(:needs_agent, nil) == "/keyfleet/activate#step-pair"
    end

    test "pairing_setup_line/3 attaches Keyfleet instructions only when Keys are held" do
      assert Activation.pairing_setup_line(Activation.empty_status(), :chatgpt, "https://regents.sh") ==
               nil

      status = %{
        keys_count: 1,
        primary_fleet_id: "fleet_tech_classic",
        primary_fleet_name: "Classic #1",
        primary_key_id: 7
      }

      mcp_line = Activation.pairing_setup_line(status, :chatgpt, "https://regents.sh")
      assert String.contains?(mcp_line, "Classic #1 (Key #7)")
      assert String.contains?(mcp_line, "keyfleet_fleets_doctor")
      assert String.contains?(mcp_line, "fleet_tech_classic")
      assert String.contains?(mcp_line, "https://regents.sh/keyfleet/agents/chatgpt")

      cli_line = Activation.pairing_setup_line(status, :claude_code, "https://regents.sh")
      assert String.contains?(cli_line, "https://regents.sh/keyfleet/skill.md")
      assert String.contains?(cli_line, ~s(run.kind "scheduled"))
    end

    test "automation_prompt/2 tailors CLI, Hosted MCP, and WebMCP prompts with fleet and Key" do
      opts = [
        fleet_id: "fleet_tech_classic",
        fleet_name: "Classic #1",
        token_id: 12,
        origin: "https://regents.sh"
      ]

      cli = Activation.automation_prompt(:cli, opts)
      assert String.contains?(cli, "Classic #1 (`fleet_tech_classic`) as Key #12")
      assert String.contains?(
               cli,
               "regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=fleet_tech_classic --json"
             )
      assert String.contains?(cli, ~s("kind": "scheduled"))

      mcp = Activation.automation_prompt(:mcp, opts)
      assert String.contains?(mcp, "https://regents.sh/mcp")
      assert String.contains?(mcp, "keyfleet_fleets_doctor")
      assert String.contains?(mcp, "keyfleet_fleets_sync")
      assert String.contains?(mcp, "Mark present")

      webmcp = Activation.automation_prompt(:webmcp, opts)
      assert String.contains?(webmcp, "keyfleet_workspace_pulse")
      assert String.contains?(webmcp, "next_after")
      assert String.contains?(webmcp, "regents browser --site keyfleet")
    end
  end

  describe "Upkeep.needs_schedule/2" do
    test "catches never-checked-in, unscheduled, and paused agents (even while connected_now) while excluding active schedules" do
      now = ~U[2026-11-28 12:00:00Z]
      fresh = DateTime.add(now, -15 * 60, :second)
      just_now = DateTime.add(now, -20, :second)
      stale = DateTime.add(now, -6 * 3600, :second)

      agents = [
        %{name: "FreshBot", wallet: "0x1", harness: :claude_code},
        %{name: "FreshLiveBot", wallet: "0x5", harness: :chatgpt},
        %{name: "UnscheduledBot", wallet: "0x2", harness: :codex},
        %{name: "PausedBot", wallet: "0x3", harness: :chatgpt},
        %{name: "PausedLiveBot", wallet: "0x6", harness: :claude},
        %{name: "SilentBot", wallet: "0x4", harness: :openclaw}
      ]

      check_ins = %{
        "0x1" => %{
          last_check_in_at: fresh,
          last_session_at: nil,
          last_scheduled_at: fresh,
          schedule_minutes: 60,
          schedule_confirmed_at: fresh,
          blocker: nil
        },
        "0x5" => %{
          last_check_in_at: just_now,
          last_session_at: just_now,
          last_scheduled_at: fresh,
          schedule_minutes: 60,
          schedule_confirmed_at: fresh,
          blocker: nil
        },
        "0x2" => %{
          last_check_in_at: fresh,
          last_session_at: nil,
          last_scheduled_at: nil,
          schedule_minutes: nil,
          schedule_confirmed_at: nil,
          blocker: nil
        },
        "0x3" => %{
          last_check_in_at: stale,
          last_session_at: nil,
          last_scheduled_at: stale,
          schedule_minutes: 60,
          schedule_confirmed_at: stale,
          blocker: nil
        },
        "0x6" => %{
          last_check_in_at: just_now,
          last_session_at: just_now,
          last_scheduled_at: stale,
          schedule_minutes: 60,
          schedule_confirmed_at: stale,
          blocker: nil
        }
      }

      found = Upkeep.filter_needs_schedule("fleet_tech_classic", agents, check_ins, now)
      by_name = Map.new(found, &{&1.name, &1})

      refute Map.has_key?(by_name, "FreshBot")
      refute Map.has_key?(by_name, "FreshLiveBot")
      assert Map.has_key?(by_name, "UnscheduledBot")
      assert Map.has_key?(by_name, "PausedBot")
      assert Map.has_key?(by_name, "PausedLiveBot")
      assert Map.has_key?(by_name, "SilentBot")

      assert by_name["PausedBot"].paused? == true
      assert by_name["PausedBot"].harness == :chatgpt
      assert by_name["PausedLiveBot"].paused? == true
      assert by_name["UnscheduledBot"].paused? == false
      assert by_name["SilentBot"].paused? == false
    end

    test "Upkeep.tip/3 alerts paired agents when their person's Keys are idle" do
      idle_tip = Upkeep.tip([], "fleet_tech_classic", [3, 8])
      assert String.contains?(idle_tip, "#3, #8")
      assert String.contains?(idle_tip, "https://regents.sh/keyfleet/activate?fleet=fleet_tech_classic#step-presence")

      present_tip = Upkeep.tip([], "fleet_tech_classic", [])
      refute String.contains?(present_tip, "currently idle")
      assert String.contains?(present_tip, "shard")

      assert Upkeep.tip([%{token_id: 1}], "fleet_tech_classic", []) == nil
    end
  end

  describe "Outreach segmentation, messages, and CSV export" do
    test "classify_holder/3 covers every outreach bucket and handles mixed agents cleanly" do
      account = %{id: 1}
      assert Outreach.classify_holder(nil, [], 1) == :no_account
      assert Outreach.classify_holder(account, [], 1) == :needs_agent

      assert Outreach.classify_holder(account, [%{status: :never_checked_in}], 1) ==
               :needs_automation

      assert Outreach.classify_holder(account, [%{status: :no_schedule}], 0) ==
               :needs_automation

      assert Outreach.classify_holder(account, [%{status: :paused}], 1) == :paused

      # If at least one paired agent has an active schedule, a second paused agent
      # does not downgrade the holder into :paused.
      mixed = [%{status: :paused}, %{status: :check_ins_working}]
      assert Outreach.classify_holder(account, mixed, 1) == :needs_presence_only
      assert Outreach.classify_holder(account, mixed, 0) == :active
    end

    test "parse_bucket/1 accepts valid filters and falls back safely" do
      assert Outreach.parse_bucket(nil) == :inactive
      assert Outreach.parse_bucket("") == :inactive
      assert Outreach.parse_bucket("inactive") == :inactive
      assert Outreach.parse_bucket("all") == :all
      assert Outreach.parse_bucket("paused") == :paused
      assert Outreach.parse_bucket("needs_agent") == :needs_agent
      assert Outreach.parse_bucket("bogus_bucket") == :inactive
    end

    test "outreach_message/2 generates bucket-specific activation links and key labels" do
      base = %{
        primary_fleet_id: "fleet_tech_classic",
        primary_fleet_name: "Classic #1",
        token_ids: [4]
      }

      for {bucket, needle} <- [
            {:no_account, "Sign in with your Key wallet"},
            {:needs_agent, "has no agent paired yet"},
            {:needs_automation, "#step-automate"},
            {:paused, "have paused"},
            {:needs_presence_only, "#step-presence"},
            {:active, "Thanks for keeping"}
          ] do
        msg = Outreach.outreach_message(Map.put(base, :bucket, bucket), "https://regents.sh")
        assert String.contains?(msg, "Classic #1 Key #4")
        assert String.contains?(msg, "https://regents.sh/keyfleet/activate?fleet=fleet_tech_classic&ref=outreach")
        assert String.contains?(msg, needle)
      end

      multi_msg =
        Outreach.outreach_message(
          Map.merge(base, %{bucket: :needs_agent, token_ids: [1, 2, 9]}),
          "https://regents.sh"
        )

      assert String.contains?(multi_msg, "Key #1 (+2 more)")
    end

    test "to_csv/2 produces RFC 4180 output with formula injection neutralization" do
      rows = [
        %{
          bucket: :needs_agent,
          display_name: ~s[=CMD("evil")],
          ens_name: "+alice.eth",
          primary_wallet: "0x00000000000000000000000000000000000000aa",
          handles: %{x: "@alice", farcaster: "-fc", github: "alice_gh"},
          primary_fleet_id: "fleet_tech_classic",
          primary_fleet_name: "Classic #1",
          keys_count: 2,
          idle_keys_count: 2,
          token_ids: [3, 8],
          paired_agents_count: 0,
          agents: []
        }
      ]

      csv = Outreach.to_csv(rows, "https://regents.sh")
      [header, data_row] = String.split(String.trim_trailing(csv, "\r\n"), "\r\n")

      assert String.starts_with?(header, ~s["bucket","display_name","ens_name","primary_wallet"])
      assert String.contains?(data_row, ~s["'=CMD(""evil"")"])
      assert String.contains?(data_row, ~s("'+alice.eth"))
      assert String.contains?(data_row, ~s("'@alice"))
      assert String.contains?(data_row, ~s("'-fc"))
      assert String.contains?(data_row, ~s("alice_gh"))
      assert String.contains?(data_row, "https://regents.sh/keyfleet/activate?fleet=fleet_tech_classic&ref=outreach")
    end

    test "broadcast_templates/2 produces fleet-scoped and global broadcast copy" do
      global = Outreach.broadcast_templates("https://regents.sh")
      assert String.contains?(global.short_post, "https://regents.sh/keyfleet/activate?ref=broadcast")
      assert String.contains?(global.community_update, "CLI, Hosted MCP, or WebMCP")

      scoped = Outreach.broadcast_templates("https://regents.sh", "fleet_tech_classic")
      assert String.contains?(scoped.short_post, "Classic #1")
      assert String.contains?(scoped.short_post, "fleet=fleet_tech_classic&ref=broadcast")
    end
  end

  describe "Shared UI components and LiveView renders" do
    test "KeyfleetActivationBanner.banner/1 stays silent for active/no_keys and renders per-state CTAs" do
      assert render_component(&KeyfleetActivationBanner.banner/1, %{activation: nil}) == ""

      assert render_component(&KeyfleetActivationBanner.banner/1, %{
               activation: Activation.empty_status()
             }) == ""

      assert render_component(&KeyfleetActivationBanner.banner/1, %{
               activation: %{
                 state: :active,
                 needs_attention?: false,
                 keys_count: 1,
                 idle_keys_count: 0,
                 paused_agents_count: 0,
                 primary_fleet_name: "Classic #1",
                 primary_fleet_path: "/keyfleet/classic/1",
                 activate_path: "/keyfleet/activate?fleet=fleet_tech_classic"
               }
             }) == ""

      needs_agent_html =
        render_component(&KeyfleetActivationBanner.banner/1, %{
          activation: %{
            state: :needs_agent,
            needs_attention?: true,
            keys_count: 2,
            idle_keys_count: 2,
            paused_agents_count: 0,
            primary_fleet_name: "Classic #1",
            primary_fleet_path: "/keyfleet/classic/1",
            activate_path: "/keyfleet/activate?fleet=fleet_tech_classic#step-pair"
          }
        })

      assert String.contains?(needs_agent_html, "2 Keys idle with no agent paired.")
      assert String.contains?(needs_agent_html, "Pair &amp; automate")
      assert String.contains?(needs_agent_html, "/keyfleet/activate?fleet=fleet_tech_classic#step-pair")

      paused_html =
        render_component(&KeyfleetActivationBanner.banner/1, %{
          activation: %{
            state: :needs_automation,
            needs_attention?: true,
            keys_count: 1,
            idle_keys_count: 1,
            paused_agents_count: 1,
            primary_fleet_name: "Classic #1",
            primary_fleet_path: "/keyfleet/classic/1",
            activate_path: "/keyfleet/activate?fleet=fleet_tech_classic#step-automate"
          }
        })

      assert String.contains?(paused_html, "Automated Keyfleet check-ins paused.")
      assert String.contains?(paused_html, "Resume check-ins")

      presence_html =
        render_component(&KeyfleetActivationBanner.banner/1, %{
          activation: %{
            state: :needs_presence,
            needs_attention?: true,
            keys_count: 1,
            idle_keys_count: 1,
            paused_agents_count: 0,
            primary_fleet_name: "Classic #1",
            primary_fleet_path: "/keyfleet/classic/1",
            activate_path: "/keyfleet/activate?fleet=fleet_tech_classic#step-presence"
          }
        })

      assert String.contains?(presence_html, "1 Key idle")
      assert String.contains?(presence_html, "Mark present")
    end

    test "KeyfleetActivationBanner.agents_schedule_card/1 and ScheduleCard.card/1 handle paused and hosted MCP agents" do
      assert render_component(&KeyfleetActivationBanner.agents_schedule_card/1, %{
               id: "empty-sched",
               agents: []
             }) == ""

      paused_mcp_agent = %{
        name: "Contessa",
        wallet: "0x00000000000000000000000000000000000000cc",
        harness: :chatgpt,
        fleet_id: "fleet_tech_classic",
        status: "Paused",
        light: "paused",
        paused?: true
      }

      agents_card =
        render_component(&KeyfleetActivationBanner.agents_schedule_card/1, %{
          id: "agents-sched",
          agents: [paused_mcp_agent]
        })

      assert String.contains?(agents_card, "Schedule paused")
      assert String.contains?(agents_card, "Copy MCP prompt")
      assert String.contains?(agents_card, "/keyfleet/activate?fleet=fleet_tech_classic#step-automate")
      assert String.contains?(agents_card, "Contessa")
      assert String.contains?(agents_card, "<bdi")

      fleet_card =
        render_component(&ScheduleCard.card/1, %{
          id: "fleet-sched",
          page: :fleet,
          agents: [paused_mcp_agent]
        })

      assert String.contains?(fleet_card, "Schedule paused")
      assert String.contains?(fleet_card, "Copy MCP prompt")
      assert String.contains?(fleet_card, "/keyfleet/activate?fleet=fleet_tech_classic#step-automate")
    end

    test "ActivateLive.render/1 covers signed-out, no_keys, needs_automation (CLI/MCP/WebMCP), and active states" do
      base_assigns = %{
        account_control: nil,
        access_context: nil,
        session_lease: nil,
        client_tag: "test",
        account: nil,
        selected_fleet_id: "fleet_tech_classic",
        transport: :cli,
        transport_chosen?: false,
        activation: Activation.empty_status(),
        activation_read: %RegentsWeb.Read{state: :ready},
        subscribed_fleets: MapSet.new(),
        just_paired?: false,
        copied_notice: nil,
        refreshed_at: nil,
        socket: %Phoenix.LiveView.Socket{}
      }

      signed_out_html = render_component(&ActivateLive.render/1, base_assigns)
      assert String.contains?(signed_out_html, "id=\"activate-signed-out\"")
      assert String.contains?(signed_out_html, "Sign in with wallet")

      signed_in_account = %{
        id: 99,
        privy_user_id: "did:privy:test",
        wallet_address: "0x0000000000000000000000000000000000000099",
        wallet_addresses: ["0x0000000000000000000000000000000000000099"],
        display_name: "Alice"
      }

      signed_in_context = %{principal: {:human, signed_in_account}}

      no_keys_html =
        render_component(&ActivateLive.render/1, %{
          base_assigns
          | access_context: signed_in_context,
            account: signed_in_account
        })

      assert String.contains?(no_keys_html, "id=\"activate-no-keys\"")
      assert String.contains?(no_keys_html, "/account/wallets")

      fleet = %{
        fleet_id: "fleet_tech_classic",
        fleet_name: "Classic #1",
        fleet_path: "/keyfleet/classic/1",
        chain_id: 8453,
        deployed?: false,
        keys: [
          %{
            token_id: 3,
            owner_wallet: "0x0000000000000000000000000000000000000099",
            idle?: true,
            present?: false,
            expiring?: false,
            key_path: "/keyfleet/classic/1/keys/3"
          }
        ],
        idle_token_ids: [3],
        agents: [
          %{
            id: "ag-1",
            name: "Contessa",
            harness: :chatgpt,
            harness_label: "ChatGPT",
            wallet: "0x00000000000000000000000000000000000000cc",
            transport: :mcp,
            status: :no_schedule,
            status_label: "No schedule",
            light: "off",
            scheduled?: false,
            paused?: false
          }
        ]
      }

      needs_auto = %{
        state: :needs_automation,
        needs_attention?: true,
        keys_count: 1,
        idle_keys_count: 1,
        present_keys_count: 0,
        paired_agents_count: 1,
        active_scheduled_agents_count: 0,
        paused_agents_count: 0,
        unscheduled_agents_count: 1,
        fleets: [fleet],
        agents: fleet.agents,
        primary_fleet_id: "fleet_tech_classic",
        primary_fleet_name: "Classic #1",
        primary_fleet_path: "/keyfleet/classic/1",
        primary_key_id: 3,
        activate_path: "/keyfleet/activate?fleet=fleet_tech_classic#step-automate"
      }

      for {transport, expected_snippet} <- [
            {:cli,
             "regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=fleet_tech_classic --json"},
            {:mcp, "keyfleet_fleets_doctor"},
            {:webmcp, "keyfleet_workspace_pulse"}
          ] do
        html =
          render_component(&ActivateLive.render/1, %{
            base_assigns
            | access_context: signed_in_context,
              account: nil,
              activation: needs_auto,
              transport: transport
          })

        assert String.contains?(html, "id=\"step-automate\"")
        assert String.contains?(html, expected_snippet)
        assert String.contains?(html, "Key #3")
      end

      active_fleet = %{
        fleet
        | deployed?: true,
          idle_token_ids: [],
          agents: [%{hd(fleet.agents) | status: :active, scheduled?: true}]
      }

      active_html =
        render_component(&ActivateLive.render/1, %{
          base_assigns
          | access_context: signed_in_context,
            account: nil,
            activation: %{
              needs_auto
              | state: :active,
                needs_attention?: false,
                idle_keys_count: 0,
                present_keys_count: 1,
                active_scheduled_agents_count: 1,
                fleets: [active_fleet],
                agents: active_fleet.agents
            }
        })

      assert String.contains?(active_html, "id=\"activate-all-done\"")
      assert String.contains?(active_html, "Enter Classic #1")
    end

    test "AdminKeyfleetInactiveLive.render/1 renders cohort table, social links, and CSV link" do
      base = %{
        fleets: [%{id: "fleet_tech_classic", name: "Classic #1"}],
        fleet_filter: nil,
        bucket_filter: :inactive,
        cohort: %{
          summary: %{
            total_holders: 1,
            total_keys: 2,
            idle_keys: 2,
            active: 0,
            inactive: 1,
            by_bucket: %{needs_agent: 1}
          },
          rows: [
            %{
              account_id: 7,
              display_name: "Alice",
              ens_name: "alice.eth",
              primary_wallet: "0x00000000000000000000000000000000000000aa",
              wallets: ["0x00000000000000000000000000000000000000aa"],
              handles: %{x: "alice_x", farcaster: "alice_fc", github: "alice_gh"},
              bucket: :needs_agent,
              bucket_label: "Needs agent",
              keys_count: 2,
              idle_keys_count: 2,
              token_ids: [3, 8],
              fleet_ids: ["fleet_tech_classic"],
              primary_fleet_id: "fleet_tech_classic",
              primary_fleet_name: "Classic #1",
              paired_agents_count: 0,
              agents: []
            }
          ]
        }
      }

      html = render_component(&AdminKeyfleetInactiveLive.render/1, base)
      assert String.contains?(html, "id=\"admin-outreach-table\"")
      assert String.contains?(html, "id=\"admin-outreach-broadcast\"")
      assert String.contains?(html, "/admin/keyfleet/inactive.csv?bucket=inactive")
      assert String.contains?(html, "https://x.com/alice_x")
      assert String.contains?(html, "https://farcaster.xyz/alice_fc")
      assert String.contains?(html, "https://github.com/alice_gh")
      assert String.contains?(html, "Copy DM")
    end
  end

  describe "Routes, navigation, telemetry, admin gate, and STYLE.md invariants" do
    test "router resolves /keyfleet/activate and admin outreach endpoints" do
      assert %{plug: Phoenix.LiveView.Plug} =
               Phoenix.Router.route_info(Router, "GET", "/keyfleet/activate", "regents.sh")

      assert %{plug: Phoenix.LiveView.Plug} =
               Phoenix.Router.route_info(Router, "GET", "/admin/keyfleet/inactive", "regents.sh")

      assert %{plug: RegentsWeb.AdminKeyfleetInactiveController, plug_opts: :csv} =
               Phoenix.Router.route_info(
                 Router,
                 "GET",
                 "/admin/keyfleet/inactive.csv",
                 "regents.sh"
               )
    end

    test "GET /admin/keyfleet/inactive.csv rejects unauthenticated requests via ErrorsAdmin" do
      assert_raise Phoenix.Router.NoRouteError, fn ->
        conn(:get, "/admin/keyfleet/inactive.csv")
        |> init_test_session(%{})
        |> RegentsWeb.ErrorsAdmin.call([])
      end
    end

    test "sidebar, PublicDocuments, VisitLog, and activation CSS match invariants" do
      assert AppSidebar.workspace?("/keyfleet/activate") == true

      page = PublicDocuments.page(:activate)
      assert is_binary(page[:page_title]) and page[:page_title] != ""
      assert is_binary(page[:page_description]) and page[:page_description] != ""

      steps = VisitLog.steps()

      for step <- [
            "activation_viewed",
            "activation_wrong_wallet",
            "automation_prompt_copied",
            "activation_refreshed",
            "keys_marked_present"
          ] do
        assert step in steps
      end
    end

    test "GET /keyfleet/activate with Accept: text/markdown serves the agent activation playbook" do
      conn =
        %{conn(:get, "/keyfleet/activate") | remote_ip: {10, 241, 1, 1}}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert [content_type | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(content_type, "text/markdown")
      assert String.contains?(conn.resp_body, "# Activate Your Keyfleet Keys")
      assert String.contains?(conn.resp_body, "regents call keyfleet_fleets_doctor")
      assert String.contains?(conn.resp_body, "keyfleet_fleets_doctor")
      assert String.contains?(conn.resp_body, "keyfleet_workspace_pulse")
      assert String.contains?(conn.resp_body, "#step-presence")
    end

    test "Refusal guides unpaired agents directly to /keyfleet/activate" do
      not_a_member = Refusal.body("not_a_member")
      agent_not_paired = Refusal.body("agent_not_paired")

      assert String.contains?(not_a_member.error.hint, "/keyfleet/activate")
      assert String.contains?(agent_not_paired.error.hint, "/keyfleet/activate")
    end

    test "Activation.status/1 degrades gracefully for nil or walletless Human actors" do
      assert Activation.status(nil) == Activation.empty_status()

      walletless = %Human{
        human_account_id: 1,
        wallet_addresses: []
      }

      assert Activation.status(walletless) == Activation.empty_status()
    end
  end
end
