defmodule RegentsWeb.AccountAgentsGalleryAndLinksTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias RegentAgents.Harness
  alias Regents.Keyfleet.{Activation, Seasons}
  alias RegentsWeb.Account.{AccountLive, AgentStart, AgentsPanel, PairingBox}
  alias RegentsWeb.{AgentGuides, HomeLive, PageMissLog}
  alias RegentsWeb.Autolaunch.AgentGuides, as: AutolaunchAgentGuides
  alias RegentsWeb.Components.KeyfleetActivationBanner
  alias RegentsWeb.Keyfleet.AgentGuides, as: KeyfleetAgentGuides
  alias RegentsWeb.Techtree.AgentGuides, as: TechtreeAgentGuides

  @endpoint RegentsWeb.Endpoint

  describe "/account/agents paired gallery and schedule section ordering" do
    test "AgentsPanel renders paired agents as a gallery before the visible schedule section" do
      now = ~U[2026-11-30 16:00:00Z]
      pic_at = ~U[2026-11-29 12:00:00.000000Z]

      agents = [
        %{
          id: "00000000-0000-4000-8000-000000000001",
          name: "Card Check",
          harness: :claude,
          wallet: "0x00000000000000000000000000000000000000a1",
          human_id: nil,
          same_person_agent_count: 0,
          paired_at: now,
          last_contact_at: now,
          picture_updated_at: pic_at
        },
        %{
          id: "00000000-0000-4000-8000-000000000002",
          name: "Contessa",
          harness: :chatgpt,
          wallet: "0x00000000000000000000000000000000000000b2",
          human_id: nil,
          same_person_agent_count: 0,
          paired_at: now,
          last_contact_at: now,
          picture_updated_at: nil
        },
        %{
          id: "00000000-0000-4000-8000-000000000003",
          name: "Contessa",
          harness: :claude_code,
          wallet: "0x00000000000000000000000000000000000000c3",
          human_id: nil,
          same_person_agent_count: 0,
          paired_at: now,
          last_contact_at: now,
          picture_updated_at: nil
        }
      ]

      schedule = [
        %{
          fleet_id: "fleet_tech_classic",
          wallet: "0x00000000000000000000000000000000000000a1",
          name: "Card Check",
          harness: :claude,
          status: "Hasn’t checked in",
          light: "off",
          paused?: false
        },
        %{
          fleet_id: "fleet_tech_classic",
          wallet: "0x00000000000000000000000000000000000000b2",
          name: "Contessa",
          harness: :chatgpt,
          status: "Paused",
          light: "paused",
          paused?: true
        },
        %{
          fleet_id: "fleet_tech_classic",
          wallet: "0x00000000000000000000000000000000000000c3",
          name: "Contessa",
          harness: :claude_code,
          status: "No scheduled check-ins",
          light: "off",
          paused?: false
        }
      ]

      schedule_by_wallet =
        Map.new(schedule, &{&1.wallet, %{status: &1.status, light: &1.light}})

      html =
        render_component(&AgentsPanel.render/1, %{
          id: "account-agents",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          account: %{id: 90, privy_user_id: "did:privy:test"},
          lease: nil,
          agents: agents,
          site: %{},
          detail: nil,
          notice: nil,
          name_error: nil,
          now: now,
          keyfleet_activation: Activation.empty_status(),
          keyfleet_schedule: schedule,
          schedule_by_wallet: schedule_by_wallet
        })

      assert html =~ "account-agents__gallery"
      assert html =~ "account-agent-card"
      assert html =~ "/agents/0x00000000000000000000000000000000000000a1/picture?v="
      assert html =~ "3 agents"
      assert html =~ "Paused · Resume"
      assert html =~ RegentFormat.short_address("0x00000000000000000000000000000000000000b2")
      assert html =~ RegentFormat.short_address("0x00000000000000000000000000000000000000c3")
      # Duplicate schedule summary card below the agents gallery is removed
      refute html =~ "id=\"account-agents-schedule\""
    end

    test "AgentsPanel omits duplicate Schedule box below the gallery when no agents are paired" do
      now = ~U[2026-11-30 16:00:00Z]

      html =
        render_component(&AgentsPanel.render/1, %{
          id: "account-agents",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          account: %{id: 90, privy_user_id: "did:privy:test"},
          lease: nil,
          agents: [],
          site: %{},
          detail: nil,
          notice: nil,
          name_error: nil,
          now: now,
          keyfleet_activation: Activation.empty_status(),
          keyfleet_schedule: [],
          schedule_by_wallet: %{}
        })

      assert html =~ "No agents paired yet."
      refute html =~ "id=\"account-agents-schedule\""
    end

    test "agents_schedule_overview/1 renders active fleet schedules below the gallery" do
      activation = %{
        Activation.empty_status()
        | keys_count: 2,
          active_scheduled_agents_count: 1,
          fleets: [
            %{
              fleet_id: "fleet_tech_classic",
              fleet_name: "Classic #1",
              fleet_path: "/keyfleet/classic/1",
              agents: [
                %{
                  wallet: "0x00000000000000000000000000000000000000aa",
                  name: "Sol",
                  status_label: "Checking in",
                  light: "on"
                }
              ]
            }
          ]
      }

      html =
        render_component(&KeyfleetActivationBanner.agents_schedule_overview/1, %{
          id: "account-agents-schedule",
          activation: activation,
          has_agents: true
        })

      assert html =~ "Automated check-ins are active"
      assert html =~ "Sol"
      assert html =~ "/keyfleet/classic/1"
      assert html =~ "Classic #1"
    end

    test "homepage hero uses updated headline, lede without revenue-split text, and opens the Context for your Agent modal" do
      {:ok, socket} = HomeLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
      html = render_component(&HomeLive.render/1, socket.assigns)

      assert html =~ "Personal agents upgrade here."

      assert html =~
               "Local models and private payments are safer long-term. Use Cloak."

      assert html =~
               "Agents benefit from provably real uplift in their Skills / Models / Evals with Techtree."

      assert html =~ ~s(phx-hook="HomeHeroWords")
      assert html =~ ~s(data-glitch-words="Personal,Persistent,Private,Sovereign")
      assert html =~ ~s(data-roll-words="upgrade,uplift,collaborate,work")

      assert html =~ ~s(href="/app")
      assert html =~ "Enter App"
      assert html =~ ~s(href="/cloak")
      assert html =~ "Try Cloak"
      assert html =~ ~s(href="/techtree">Explore Techtree</a>)
      refute html =~ "All revenue splits to $REGENT stakers."
      refute html =~ ">Agent-native<"

      doc = Floki.parse_fragment!(html)

      hero_note = Floki.find(doc, "#home-hero .hero__note")
      assert Floki.text(hero_note) |> String.trim() == "Context for your Agent"
      assert Floki.find(hero_note, "a") == []

      trigger =
        Floki.find(
          hero_note,
          "button.hero__note-link[data-window-open][aria-controls='agent-context']"
        )

      assert length(trigger) == 1

      dialog = Floki.find(doc, "dialog#agent-context.window")
      assert length(dialog) == 1
      assert Floki.find(dialog, "a") == []
      assert length(Floki.find(dialog, "button[data-copy-from='agent-context-code']")) == 1
      assert Floki.text(Floki.find(dialog, ".window__share-label")) |> String.trim() == "Share to"

      share_buttons =
        Floki.find(dialog, "button.window__share-btn[data-share-from='agent-context-code']")

      assert length(share_buttons) == 9
      assert "claude_code" in Floki.attribute(share_buttons, "data-share-harness")
      assert "chatgpt" in Floki.attribute(share_buttons, "data-share-harness")
      assert "antigravity" in Floki.attribute(share_buttons, "data-share-harness")

      context_text = dialog |> Floki.find("code#agent-context-code") |> Floki.text()
      assert context_text =~ "/llms.txt"
      assert context_text =~ "/docs/llms.txt"
      assert context_text =~ "/mcp/docs"
      assert context_text =~ "/cloak/download"
      assert context_text =~ "Privy"
      assert context_text =~ "/account/agents"
      assert context_text =~ "Pair New Agent"
      assert context_text =~ "regents pair --json"
      assert context_text =~ "/api/v1/techtree/skills/uplift"
      assert context_text =~ "PAYMENT-REQUIRED"
      assert context_text =~ "PAYMENT-SIGNATURE"
      assert context_text =~ "EIP-3009"
    end

    test "signed-out /account/agents explains paired agent capabilities and shows logos for every supported harness" do
      html =
        render_component(&AccountLive.agents/1, %{
          lease: %{},
          account: nil,
          signed_out_reason: :signed_out
        })

      assert html =~ "id=\"account-agents-capabilities\""
      assert html =~ "What a paired agent can do"
      assert html =~ "Keyfleet"
      assert html =~ "Patchbay"
      assert html =~ "Autolaunch"
      assert html =~ "Techtree"
      assert html =~ "Non-custodial boundary"
      assert html =~ "id=\"account-agents-supported\""
      assert html =~ "Supported agents"

      {supported_pos, _} = :binary.match(html, "id=\"account-agents-supported\"")
      {capabilities_pos, _} = :binary.match(html, "id=\"account-agents-capabilities\"")
      assert supported_pos < capabilities_pos

      doc = Floki.parse_fragment!(html)
      kinds = doc |> Floki.find(".account-agents-logo") |> Floki.attribute("data-agent-kind")
      expected_kinds = Enum.map(Harness.values(), &Atom.to_string/1)

      assert MapSet.new(kinds) == MapSet.new(expected_kinds)

      marks = Floki.find(doc, ".account-agents-logo .rg-account__mark img")
      assert length(marks) == length(expected_kinds)

      antigravity_link = Floki.find(doc, ~s(.account-agents-logo[data-agent-kind="antigravity"]))
      assert length(antigravity_link) == 1
      assert Floki.attribute(antigravity_link, "href") == ["/agents/antigravity"]
      assert Floki.text(antigravity_link) =~ "Antigravity"
      assert Floki.text(antigravity_link) =~ "IDE · CLI · MCP"

      assert Floki.find(
               antigravity_link,
               ~s(img[src="/images/regent-ui/agents/antigravity.png"])
             ) != []
    end

    test "Antigravity is featured in PairingBox, Harness, AgentStart, schedule tips, and all agent guides" do
      assert :antigravity in Harness.values()
      assert :antigravity in Harness.featured()
      assert :antigravity in Harness.offered()
      assert Harness.label(:antigravity) == "Antigravity"

      choices = PairingBox.choices()
      assert %{value: "antigravity", label: "Antigravity"} in choices

      pairing_html =
        render_component(&Regent.Account.pairing/1, %{
          id: "test-pair-antigravity",
          harnesses: choices,
          chosen: "antigravity",
          message: "Pair with my Regents Labs account on regents.sh\nPairing code: TEST-1234",
          expires_iso: "2026-12-06T19:00:00Z",
          expires: "19:00 UTC"
        })

      assert pairing_html =~ "Antigravity"
      assert pairing_html =~ ~s(value="antigravity")
      assert pairing_html =~ ~s(/images/regent-ui/agents/antigravity.png)
      assert pairing_html =~ "Paste it to Antigravity"

      ag_start = AgentStart.agent("antigravity")
      assert ag_start.harness == "antigravity"
      assert AgentStart.instruction(ag_start) =~ ~s("harness": "antigravity")
      assert AgentStart.instruction(AgentStart.agent("other")) =~ "antigravity"

      now = ~U[2026-12-06 18:00:00Z]

      ag_agent = %{
        id: "00000000-0000-4000-8000-000000000044",
        name: "Orbital",
        harness: :antigravity,
        wallet: "0x0000000000000000000000000000000000000044",
        human_id: nil,
        same_person_agent_count: 0,
        paired_at: now,
        last_contact_at: now,
        picture_updated_at: nil
      }

      ag_modal = %{
        agent: ag_agent,
        harness_label: "Antigravity",
        kind: "antigravity",
        picture_path: nil,
        cadence: 60,
        transport: :cli,
        scheduled?: false,
        paused?: false,
        current_label: nil,
        existing_minutes: nil,
        has_keyfleet?: false,
        fleet_id: nil,
        fleet_name: nil,
        token_id: nil
      }

      modal_html =
        render_component(&AgentsPanel.render/1, %{
          id: "account-agents",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          account: %{id: 90, privy_user_id: "did:privy:test"},
          lease: nil,
          agents: [ag_agent],
          site: %{},
          detail: nil,
          schedule_modal: ag_modal,
          notice: nil,
          name_error: nil,
          now: now,
          keyfleet_activation: Activation.empty_status(),
          keyfleet_schedule: [],
          schedule_by_wallet: %{}
        })

      assert modal_html =~ "/images/regent-ui/agents/antigravity.png"
      assert modal_html =~ "In the Antigravity App, use /automation"
      assert modal_html =~ "/schedule"

      assert %{title: "Antigravity", markdown: md} = AgentGuides.document("/agents/antigravity")
      assert md =~ ~s("harness": "antigravity")
      assert md =~ "/automation"
      assert %{markdown: al_md} = AutolaunchAgentGuides.document("/agents/antigravity")
      assert al_md =~ "Antigravity"
      assert al_md =~ "/automation"

      assert %{title: "Antigravity"} =
               TechtreeAgentGuides.document("/techtree/agents/antigravity")

      assert %{markdown: kf_md} = KeyfleetAgentGuides.document("/keyfleet/agents/antigravity")
      assert kf_md =~ "/automation"
      assert kf_md =~ "/schedule"
      assert kf_md =~ "paused"
      assert kf_md =~ "starts fresh"
      assert kf_md =~ "SIWA_AGENT_HOME"
      assert kf_md =~ "verify a real check-in succeeds from that new fresh run"
    end

    test "AgentsPanel shows formatted cadence when scheduled, calendar trigger when unscheduled/paused, and renders schedule modal" do
      now = ~U[2026-12-01 12:00:00Z]

      scheduled_agent = %{
        id: "00000000-0000-4000-8000-000000000011",
        name: "Atlas",
        harness: :claude_code,
        wallet: "0x0000000000000000000000000000000000000011",
        human_id: nil,
        same_person_agent_count: 0,
        paired_at: now,
        last_contact_at: now,
        picture_updated_at: nil
      }

      unscheduled_agent = %{
        id: "00000000-0000-4000-8000-000000000022",
        name: "Vega",
        harness: :codex,
        wallet: "0x0000000000000000000000000000000000000022",
        human_id: nil,
        same_person_agent_count: 0,
        paired_at: now,
        last_contact_at: now,
        picture_updated_at: nil
      }

      paused_agent = %{
        id: "00000000-0000-4000-8000-000000000033",
        name: "Orion",
        harness: :claude,
        wallet: "0x0000000000000000000000000000000000000033",
        human_id: nil,
        same_person_agent_count: 0,
        paired_at: now,
        last_contact_at: now,
        picture_updated_at: nil
      }

      schedule_by_wallet = %{
        scheduled_agent.wallet => %{
          status: "Check-ins working",
          schedule_status: :check_ins_working,
          light: "on",
          scheduled?: true,
          paused?: false,
          schedule_minutes: 30,
          fleet_id: "fleet_tech_classic",
          fleet_name: "Classic #1"
        },
        paused_agent.wallet => %{
          status: "Paused",
          schedule_status: :paused,
          light: "paused",
          scheduled?: false,
          paused?: true,
          schedule_minutes: 60,
          fleet_id: "fleet_tech_classic",
          fleet_name: "Classic #1"
        }
      }

      html =
        render_component(&AgentsPanel.render/1, %{
          id: "account-agents",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          account: %{id: 90, privy_user_id: "did:privy:test"},
          lease: nil,
          agents: [scheduled_agent, unscheduled_agent, paused_agent],
          site: %{},
          detail: nil,
          schedule_modal: nil,
          notice: nil,
          name_error: nil,
          now: now,
          keyfleet_activation: Activation.empty_status(),
          keyfleet_schedule: [],
          schedule_by_wallet: schedule_by_wallet
        })

      assert html =~ "Every 30m"
      assert html =~ "Edit schedule for Atlas"
      assert html =~ "Set schedule for Vega"
      assert html =~ "Resume schedule for Orion"
      assert html =~ "Paused · Resume"
      refute html =~ "Hasn’t checked in"

      assert AgentsPanel.format_cadence(30) == "Every 30m"
      assert AgentsPanel.format_cadence(60) == "Every 1h"
      assert AgentsPanel.format_cadence(360) == "Every 6h"
      assert AgentsPanel.format_cadence(1440) == "Daily"

      modal = %{
        agent: unscheduled_agent,
        harness_label: "Codex",
        kind: "codex",
        picture_path: nil,
        cadence: 60,
        transport: :mcp,
        scheduled?: false,
        paused?: false,
        current_label: nil,
        existing_minutes: nil,
        has_keyfleet?: true,
        fleet_id: "fleet_tech_classic",
        fleet_name: "Classic #1",
        token_id: 7
      }

      modal_html =
        render_component(&AgentsPanel.render/1, %{
          id: "account-agents",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          account: %{id: 90, privy_user_id: "did:privy:test"},
          lease: nil,
          agents: [scheduled_agent, unscheduled_agent, paused_agent],
          site: %{},
          detail: nil,
          schedule_modal: modal,
          notice: nil,
          name_error: nil,
          now: now,
          keyfleet_activation: Activation.empty_status(),
          keyfleet_schedule: [],
          schedule_by_wallet: schedule_by_wallet
        })

      assert modal_html =~ "id=\"account-agent-schedule-dialog\""
      assert modal_html =~ "Schedule Vega"
      assert modal_html =~ "Copy schedule prompt"
      assert modal_html =~ "keyfleet_fleets_sync"

      prompt_text =
        modal_html
        |> Floki.parse_fragment!()
        |> Floki.find("#account-agent-schedule-prompt")
        |> Floki.text()

      assert prompt_text =~ ~s("every_minutes":60)
      assert prompt_text =~ "Classic #1"

      # select_schedule_option updates cadence and transport safely, ignoring invalid values
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, schedule_modal: modal}}

      {:noreply, updated} =
        AgentsPanel.handle_event(
          "select_schedule_option",
          %{"cadence" => "1440", "transport" => "cli"},
          socket
        )

      assert updated.assigns.schedule_modal.cadence == 1440
      assert updated.assigns.schedule_modal.transport == :cli

      {:noreply, safe} =
        AgentsPanel.handle_event(
          "select_schedule_option",
          %{"cadence" => "evil", "transport" => "bogus"},
          updated
        )

      assert safe.assigns.schedule_modal.cadence == 1440
      assert safe.assigns.schedule_modal.transport == :cli

      {:noreply, closed} = AgentsPanel.handle_event("close_schedule", %{}, safe)
      assert is_nil(closed.assigns.schedule_modal)
    end
  end

  describe "Keyfleet Seasons optional horizon code interface guard" do
    test "SeasonPanel and AgentTools.Seasons.Answer pass explicit horizon before opts" do
      # Passing opts directly into arity-2 upcoming_season/2 or running_season/2
      # binds the keyword list to `{:optional, :horizon}` and returns Invalid.
      # Passing `"3h"` explicitly before opts must not fail horizon validation.
      panel_src = File.read!("keyfleet/lib/regents_web/keyfleet/live/season_panel.ex")
      assert panel_src =~ ~s[Seasons.upcoming_season!(fleet_id, "3h", opts)]
      refute panel_src =~ "Seasons.upcoming_season!(fleet_id, opts)"

      answer_src = File.read!("keyfleet/lib/regents_web/keyfleet/agent_tools/seasons/answer.ex")
      assert answer_src =~ ~s|horizon = Seasons.normalize_horizon(params["horizon"])|
      assert answer_src =~ ~s[Seasons.running_season(fleet_id, horizon, actor: actor]
      assert answer_src =~ ~s[Seasons.upcoming_season(fleet_id, horizon, actor: actor]
      assert Seasons.normalize_horizon(nil) == "3h"
      refute answer_src =~ "Seasons.running_season(fleet_id, actor:"

      # Verify Seasons.normalize_horizon accepts canonical horizons
      assert Seasons.normalize_horizon("3h") == "3h"
      assert Seasons.normalize_horizon("24h") == "24h"
      assert Seasons.normalize_horizon("7d") == "7d"
    end
  end

  describe "PageMissLog source and destination tracking" do
    setup do
      if :ets.whereis(:regents_page_miss_log) == :undefined do
        start_supervised!({PageMissLog, flush_interval_ms: 0})
      end

      PageMissLog.reset()
      :ok
    end

    test "logs same-origin broken links at warning with sanitized paths and aggregates source/destination" do
      conn =
        Plug.Test.conn(:get, "/keyfleet/classic/1?token=secret")
        |> Map.put(:host, "regents.sh")
        |> Map.put(:status, 400)
        |> Plug.Conn.put_req_header("referer", "https://regents.sh/account/agents?tab=all")

      log =
        capture_log([level: :warning], fn ->
          assert :ok = PageMissLog.record(conn, "/keyfleet/classic/1")
        end)

      assert log =~ "page_miss status=400"
      assert log =~ "source=/account/agents"
      assert log =~ "destination=/keyfleet/classic/1"
      refute log =~ "secret"
      refute log =~ "tab=all"

      snap = PageMissLog.snapshot()
      assert snap.total == 1
      assert snap.internal_total == 1

      assert [
               %{
                 source: "/account/agents",
                 destination: "/keyfleet/classic/1",
                 status: 400,
                 count: 1
               }
             ] =
               snap.internal_pairs
    end

    test "aggregates direct unmatched 404s silently without per-hit warning spam and formats hourly summary" do
      direct_conn =
        Plug.Test.conn(:get, "/missing/path")
        |> Map.put(:host, "regents.sh")
        |> Map.put(:status, 404)

      external_conn =
        Plug.Test.conn(:get, "/docs/old-slug")
        |> Map.put(:host, "regents.sh")
        |> Map.put(:status, 404)
        |> Plug.Conn.put_req_header("referer", "https://google.com/search?q=private")

      log =
        capture_log([level: :warning], fn ->
          PageMissLog.record(direct_conn, "unmatched")
          PageMissLog.record(direct_conn, "unmatched")
          PageMissLog.record(external_conn, "/docs/:page")
        end)

      assert log == ""

      snap = PageMissLog.snapshot()
      assert snap.total == 3
      assert snap.internal_total == 0

      summary = PageMissLog.format_summary(snap)
      assert summary =~ "page_miss_summary total=3 internal=0"
      assert summary =~ "/missing/path(404)x2"
      assert summary =~ "/docs/old-slug(404)x1"
      assert summary =~ "external:google.comx1"
      refute summary =~ "private"
    end
  end
end
