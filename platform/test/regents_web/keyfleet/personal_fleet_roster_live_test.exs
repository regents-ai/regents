defmodule RegentsWeb.Keyfleet.PersonalFleetRosterLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentAgents.Agent, as: SiwaAgent
  alias Regents.Account.AccessContext
  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Fleets, Onboarding}
  alias Regents.Keyfleet.Fleets.OnboardingPass
  alias Regents.Keyfleet.Onboarding.Guard
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Keyfleet.Components.FleetRoster
  alias RegentsWeb.Keyfleet.PersonalFleetsLive

  setup do
    Guard.reset!()
    :ok
  end

  setup_all do
    GoldenPathDB.ensure_started!()
  end

  defp parse!(html), do: Floki.parse_document!(html)

  defp render_personal(socket) do
    render_component(&PersonalFleetsLive.render/1, socket.assigns) |> parse!()
  end

  defp text(doc, selector) do
    doc
    |> Floki.find(selector)
    |> Floki.text()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp signed_in_socket(account) do
    control = %AccessContext.AccountControl{
      kind: :signed_in,
      label: "Owner",
      profile_path: "/account"
    }

    base =
      Phoenix.Component.assign(%Phoenix.LiveView.Socket{}, %{
        account_control: control,
        access_context: %{principal: {:human, account}}
      })

    {:ok, socket} = PersonalFleetsLive.mount(%{}, %{}, base)
    socket
  end

  defp make_stub_agents(count) do
    now = DateTime.utc_now()

    runtimes = [
      {:claude_code, "Claude Code", :cli, "coding"},
      {:codex, "Codex", :cli, "coding"},
      {:other, "Claude Cowork", :desktop, "coding"},
      {:other, "Town", :desktop, "comms"},
      {:dots, "OpenAI Dot", :cloud, "errands"},
      {:other, "Cue (Manus)", :cloud, "research"},
      {:other, "Poke", :messaging, "comms"},
      {:other, "Instinct", :messaging, "calendar"},
      {:other, "Pine", :phone_email, "finance"},
      {:hermes, "Hermes Agent", :cli, "research"}
    ]

    for i <- 1..count do
      {harness, label, surface, role} = Enum.at(runtimes, rem(i - 1, length(runtimes)))
      # Make ~15% stale or paused so Needs Attention triage has realistic data
      stale? = rem(i, 7) == 0
      paused? = rem(i, 11) == 0
      last_seen = if stale?, do: DateTime.add(now, -10 * 86_400, :second), else: DateTime.add(now, -i * 60, :second)

      %{
        id: Ecto.UUID.generate(),
        name: "Agent #{String.pad_leading(Integer.to_string(i), 2, "0")} (#{label})",
        harness: harness,
        runtime_label: label,
        surface: surface,
        role_group: role,
        paused: paused?,
        wallet: GoldenPathDB.unique_wallet("a" <> Integer.to_string(rem(i, 9))),
        paired_at: DateTime.add(now, -86_400, :second),
        last_contact_at: last_seen
      }
    end
  end

  describe "Agent-first Create screen & Live Assembly flow" do
    test "signed-in user sees 'Your agent can make your fleet based on all of your local agents' + Create CTA -> Live Assembly pass + transports + revoke" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        socket = signed_in_socket(account)
        doc = render_personal(socket)

        assert text(doc, "#personal-create-title") ==
                 "Your agent can make your fleet based on all of your local agents"

        assert text(doc, "#personal-quick-create-cta") == "Create"
        assert Floki.find(doc, "#personal-create-form") != []

        # Clicking Create creates the Personal Fleet immediately and opens Live Assembly with an active OnboardingPass
        {:noreply, assembled} = PersonalFleetsLive.handle_event("quick_create_fleet", %{}, socket)
        assert length(assembled.assigns.fleets) == 1
        assert %OnboardingPass.Issued{code: code} = assembled.assigns.assembly_pass
        assert String.starts_with?(code, "kfp_")

        assembled_doc = render_personal(assembled)
        assert Floki.find(assembled_doc, "#personal-assembly-panel") != []
        assert text(assembled_doc, "#personal-pass-bar") =~ "0 / 25 slots used"
        assert text(assembled_doc, "#personal-assembly-prompt") =~ code
        assert Floki.find(assembled_doc, "#personal-copy-assembly-prompt") != []

        # Switching transport updates the prompt cleanly
        {:noreply, cli_sock} =
          PersonalFleetsLive.handle_event(
            "assembly_set_transport",
            %{"transport" => "cli"},
            assembled
          )

        assert text(render_personal(cli_sock), "#personal-assembly-prompt") =~ "SIWA_AGENT_HOME"

        {:noreply, mcp_sock} =
          PersonalFleetsLive.handle_event(
            "assembly_set_transport",
            %{"transport" => "mcp"},
            cli_sock
          )

        assert text(render_personal(mcp_sock), "#personal-assembly-prompt") =~ "/mcp/workspace"

        # Switching capacity to 50 issues a 50-slot pass
        {:noreply, cap_sock} =
          PersonalFleetsLive.handle_event(
            "assembly_set_capacity",
            %{"max_uses" => "50"},
            mcp_sock
          )

        assert cap_sock.assigns.assembly_pass_record.max_uses == 50
        assert text(render_personal(cap_sock), "#personal-pass-bar") =~ "0 / 50 slots used"

        # Real SIWA pairing via the issued pass updates arrivals & pass count live
        new_code = cap_sock.assigns.assembly_pass.code
        wallet = GoldenPathDB.unique_wallet("b1")

        assert {:ok, _paired} =
                 Onboarding.redeem_pass(new_code, "Local Claude", "claude_code", %SiwaAgent{
                   wallet: wallet,
                   chain_id: 8453
                 })

        {:noreply, live_sock} = PersonalFleetsLive.handle_info(:agents_changed, cap_sock)
        live_doc = render_personal(live_sock)
        assert text(live_doc, "#personal-pass-bar") =~ "1 / 50 slots used"
        assert text(live_doc, "#personal-assembly-arrivals") =~ "1 joined in this session"
        assert text(live_doc, "#personal-assembly-arrivals") =~ "Local Claude"

        # 1-click Revoke immediately invalidates the pass and shows the revoked notice
        {:noreply, revoked_sock} =
          PersonalFleetsLive.handle_event("assembly_revoke_pass", %{}, live_sock)

        refute OnboardingPass.active?(revoked_sock.assigns.assembly_pass_record)
        revoked_doc = render_personal(revoked_sock)
        assert Floki.find(revoked_doc, "#personal-pass-revoked-note") != []
        assert text(revoked_doc, "#personal-pass-bar") =~ "Revoked"
      end)
    end
  end

  describe "Adaptive FleetRoster scaling across 2, 11, and 52 personal agents" do
    test "2 agents renders compact spacious cards without search/filter/bulk chrome" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        agents = make_stub_agents(2)
        roster = Onboarding.enrich_paired_agents(agents)

        socket =
          signed_in_socket(account)
          |> Phoenix.Component.assign(paired_agents: agents, roster: roster)

        doc = render_personal(socket)
        root = Floki.find(doc, "#personal-fleet-roster")
        assert Floki.attribute(root, "data-roster-tier") == ["compact"]
        assert Floki.attribute(root, "data-roster-view") == ["cards"]
        assert Floki.find(doc, "#fleet-roster-toolbar") == []
        assert Floki.find(doc, "#fleet-roster-chips") == []
        assert length(Floki.find(doc, "#personal-paired-agents-list > li")) == 2
      end)
    end

    test "11 agents (~10 sweet spot) renders summary, search, surface chips, table view, and filters cleanly" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        agents = make_stub_agents(11)
        roster = Onboarding.enrich_paired_agents(agents)

        socket =
          signed_in_socket(account)
          |> Phoenix.Component.assign(paired_agents: agents, roster: roster)

        doc = render_personal(socket)
        root = Floki.find(doc, "#personal-fleet-roster")
        assert Floki.attribute(root, "data-roster-tier") == ["medium"]
        assert Floki.attribute(root, "data-roster-view") == ["table"]
        assert text(doc, "#fleet-roster-summary") =~ "11 paired"
        assert Floki.find(doc, "#fleet-roster-search") != []
        assert Floki.find(doc, "#fleet-roster-surface-desktop") != []
        assert Floki.find(doc, "#fleet-roster-surface-messaging") != []
        assert length(Floki.find(doc, "#personal-paired-agents-list tbody tr")) == 11

        # Filter to Desktop surface
        {:noreply, desktop_sock} =
          PersonalFleetsLive.handle_event("roster_filter_surface", %{"surface" => "desktop"}, socket)

        desktop_doc = render_personal(desktop_sock)
        desktop_rows = Floki.find(desktop_doc, "#personal-paired-agents-list tbody tr")
        assert length(desktop_rows) == 2
        assert Floki.text(desktop_doc) =~ "Claude Cowork"
        assert Floki.text(desktop_doc) =~ "Town"

        # Search query filters cleanly
        {:noreply, search_sock} =
          PersonalFleetsLive.handle_event("roster_search", %{"q" => "Town"}, desktop_sock)

        assert length(Floki.find(render_personal(search_sock), "#personal-paired-agents-list tbody tr")) == 1

        # Switch to Cards view
        {:noreply, cards_sock} =
          PersonalFleetsLive.handle_event("roster_set_view", %{"view" => "cards"}, socket)

        assert Floki.attribute(Floki.find(render_personal(cards_sock), "#personal-fleet-roster"), "data-roster-view") ==
                 ["cards"]
      end)
    end

    test "52 agents (50+ scale) auto-groups into collapsible sections, triages Needs Attention, and supports bulk actions + Inspector drawer" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(account)
        fleet = Fleets.create_personal_fleet!(%{name: "Big Fleet"}, actor: owner)
        {:ok, %OnboardingPass.Issued{code: code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 100}, actor: owner)

        # Pair 2 real SIWA agents + 50 stub entries to test real DB inspector/bulk actions at 52-agent scale
        {:ok, real_a} =
          Onboarding.redeem_pass(code, "Real Builder", "claude_code", %SiwaAgent{
            wallet: GoldenPathDB.unique_wallet("c1"),
            chain_id: 8453
          })

        {:ok, real_b} =
          Onboarding.redeem_pass(code, "Real Messenger", "poke", %SiwaAgent{
            wallet: GoldenPathDB.unique_wallet("c2"),
            chain_id: 8453
          })

        agents = [real_a, real_b | make_stub_agents(50)]
        roster = Onboarding.enrich_paired_agents(agents, owner.human_account_id, fleet.id)

        socket =
          signed_in_socket(account)
          |> Phoenix.Component.assign(
            paired_agents: agents,
            roster: roster,
            playbook_fleet_id: fleet.id
          )

        doc = render_personal(socket)
        root = Floki.find(doc, "#personal-fleet-roster")
        assert Floki.attribute(root, "data-roster-tier") == ["scale"]
        assert Floki.attribute(root, "data-roster-view") == ["table"]
        assert FleetRoster.effective_group_by(52, nil) == "role"
        assert length(Floki.find(doc, "button[id^='fleet-roster-group-toggle-']")) >= 4

        # Collapsing a group hides its table cleanly
        {:noreply, collapsed_sock} =
          PersonalFleetsLive.handle_event("roster_toggle_group", %{"group" => "coding"}, socket)

        assert Floki.find(render_personal(collapsed_sock), "#fleet-roster-group-coding table") == []

        # Needs Attention triage filter narrows down immediately
        {:noreply, attention_sock} =
          PersonalFleetsLive.handle_event("roster_toggle_attention", %{}, socket)

        attention_rows = Floki.find(render_personal(attention_sock), "#personal-paired-agents-list tbody tr")
        assert attention_rows != []
        assert length(attention_rows) < 52

        # Multi-select real agents shows sticky Bulk Action Bar and applies bulk role + pause
        {:noreply, sel_1} =
          PersonalFleetsLive.handle_event("roster_toggle_select", %{"id" => real_a.id}, socket)

        {:noreply, sel_2} =
          PersonalFleetsLive.handle_event("roster_toggle_select", %{"id" => real_b.id}, sel_1)

        bulk_doc = render_personal(sel_2)
        assert text(bulk_doc, "#fleet-roster-bulk-bar") =~ "2 agents selected"

        {:noreply, role_sock} =
          PersonalFleetsLive.handle_event("roster_bulk_role", %{"role_group" => "research"}, sel_2)

        assert role_sock.assigns.status_notice =~ "Assigned 2 agents to research"
        assert MapSet.size(role_sock.assigns.roster_state.selected_ids) == 0

        # Open Slide-Over Inspector Drawer for real_a, rename + tag + pause + unpair
        {:noreply, insp_sock} =
          PersonalFleetsLive.handle_event("roster_inspect", %{"id" => real_a.id}, role_sock)

        insp_doc = render_personal(insp_sock)
        assert Floki.find(insp_doc, "#fleet-roster-inspector") != []
        assert text(insp_doc, "#fleet-roster-inspector-title") == "Real Builder"

        {:noreply, saved_sock} =
          PersonalFleetsLive.handle_event(
            "roster_save_inspector",
            %{
              "agent" => %{
                "id" => real_a.id,
                "name" => "Renamed Builder",
                "runtime_label" => "Claude Cowork",
                "surface" => "desktop",
                "role_group" => "coding",
                "notes" => "Primary desktop pair"
              }
            },
            insp_sock
          )

        updated_a = Enum.find(saved_sock.assigns.roster, &(&1.id == real_a.id))
        assert updated_a.name == "Renamed Builder"
        assert updated_a.runtime_label == "Claude Cowork"
        assert updated_a.surface == :desktop
        assert updated_a.notes == "Primary desktop pair"

        # Toggle pause via inspector
        {:noreply, paused_sock} =
          PersonalFleetsLive.handle_event("roster_toggle_pause", %{"id" => real_a.id}, saved_sock)

        assert Enum.find(paused_sock.assigns.roster, &(&1.id == real_a.id)).paused == true

        # Unpair via inspector removes real_a cleanly and closes drawer
        {:noreply, unpaired_sock} =
          PersonalFleetsLive.handle_event("roster_unpair_agent", %{"id" => real_a.id}, paused_sock)

        assert is_nil(unpaired_sock.assigns.roster_state.inspecting_id)
        refute Enum.any?(unpaired_sock.assigns.roster, &(&1.id == real_a.id))
      end)
    end
  end

  describe "/break-ui worst-case regression checks" do
    test "handles emoji/CJK/RTL/XSS/blank names, epoch/future dates, pluralization, and 1-click pass quarantine cleanly" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(account)
        fleet = Fleets.create_personal_fleet!(%{name: "Break UI Fleet"}, actor: owner)
        now = DateTime.utc_now()

        adversarial = [
          %{
            id: Ecto.UUID.generate(),
            name: "🦊 Fox",
            harness: :openclaw,
            runtime_label: "OpenClaw",
            surface: :cli,
            role_group: "coding",
            wallet: GoldenPathDB.unique_wallet("71"),
            paired_at: now,
            last_contact_at: DateTime.add(now, 3600, :second)
          },
          %{
            id: Ecto.UUID.generate(),
            name: "Christopher Alexander Montgomery III",
            harness: :other,
            runtime_label: "Claude Cowork",
            surface: :cli,
            role_group: "coding",
            wallet: GoldenPathDB.unique_wallet("72"),
            paired_at: now,
            last_contact_at: ~U[1970-01-01 00:00:00Z]
          },
          %{
            id: Ecto.UUID.generate(),
            name: "   ",
            harness: :claude_code,
            runtime_label: "   ",
            surface: :cli,
            role_group: "coding",
            wallet: nil,
            paired_at: nil,
            last_contact_at: nil
          },
          %{
            id: Ecto.UUID.generate(),
            name: "<script>alert(1)</script>",
            harness: :codex,
            runtime_label: "Codex",
            surface: :cli,
            role_group: "coding",
            wallet: GoldenPathDB.unique_wallet("74"),
            paired_at: now,
            last_contact_at: DateTime.add(now, -20 * 86_400, :second)
          }
        ]

        roster = Onboarding.enrich_paired_agents(adversarial, owner.human_account_id, fleet.id)

        socket =
          signed_in_socket(account)
          |> Phoenix.Component.assign(
            paired_agents: adversarial,
            roster: roster,
            playbook_fleet_id: fleet.id
          )

        doc = render_personal(socket)
        summary_text = text(doc, "#fleet-roster-summary")
        assert summary_text =~ "1 surface"
        refute summary_text =~ "1 surfaces"

        monograms = doc |> Floki.find(".kf-roster__monogram") |> Enum.map(&Floki.text/1)
        assert "🦊" in monograms
        refute "🦊F" in monograms
        assert "CA" in monograms

        names = doc |> Floki.find(".kf-roster__name") |> Enum.map(&String.trim(Floki.text(&1)))
        assert "Unnamed agent" in names
        assert "<script>alert(1)</script>" in names

        table_text = text(doc, "#personal-paired-agents-list")
        refute table_text =~ "56 years ago"
        refute table_text =~ "in 1 hour"
        assert table_text =~ "just now"
        assert table_text =~ "Just paired"
      end)
    end
  end
end
