defmodule RegentsWeb.Keyfleet.Pillar4E2eRegressionTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Graph, SkillPacks, YukonSprint}
  alias Regents.Keyfleet.Projects.Project
  alias RegentsWeb.Keyfleet.{AgentGuides, PersonalFleetsLive, Refusal}
  alias RegentsWeb.Live.Session
  alias RegentsWeb.McpConnectors

  @priv_dir Application.app_dir(:regents, "priv")

  describe "general project bootstrap defaults" do
    test "Personal (pf_*) and Influencer (inf_*) fleets start general active under Key 1 while legacy collectives stay archived" do
      assert Project.general_key("pf_1_quant_lab") == 1
      assert Project.general_state("pf_1_quant_lab") == :active

      assert Project.general_key("inf_42_alpha") == 1
      assert Project.general_state("inf_42_alpha") == :active

      assert Project.general_key("fleet_tech_classic") == 3
      assert Project.general_state("fleet_tech_classic") == :archived

      assert Project.general_key("regents_club") == 329
      assert Project.general_state("regents_club") == :archived
    end
  end

  describe "Graph.Client unconfigured listener safety" do
    test "returns {:error, :unavailable} instead of raising KeyError when :url is absent" do
      previous = Application.fetch_env!(:regents, :keyfleet_graph)

      on_exit(fn ->
        Application.put_env(:regents, :keyfleet_graph, previous)
      end)

      Application.put_env(:regents, :keyfleet_graph, Keyword.merge(previous, enabled: false) |> Keyword.delete(:url))

      authority =
        Graph.Authority.workspace_command(%Human{human_account_id: 1}, 1, "pillar4-test")

      assert {:error, :unavailable} =
               Graph.Client.command(
                 "pf_1_quant_lab",
                 "object.create",
                 %{"command_id" => "pillar4-test", "type" => "note", "data" => %{"title" => "x"}},
                 authority
               )
    end
  end

  describe "PersonalFleetsLive async sprint launch and honest notebook/code action" do
    test "shows Code & Git when no notebook hub is attached and Seeding sprint… while async task runs" do
      account = %{id: 99, privy_user_id: "did:privy:99", wallet_address: nil, wallet_addresses: []}

      fleet = %{
        id: "pf_99_no_hub",
        name: "No Hub Lab",
        slug: "99-no-hub",
        path: "/keyfleet/personal/99-no-hub",
        description: "Personal lab without a dedicated notebook hub",
        quotas: %{
          code_repos_used: 0,
          code_repos_limit: 3,
          notebook_spaces_used: 0,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      base_assigns = %{
        account_control: Session.account_control(%{}),
        access_context: %{principal: {:human, account}},
        account: account,
        fleets: [fleet],
        paired_agents: [],
        playbook_fleet_id: fleet.id,
        seeded_sprints: %{},
        seeding_fleet_id: nil,
        form_name: "",
        form_slug: "",
        form_description: "",
        form_error: nil,
        status_notice: nil
      }

      idle_html = render_component(&PersonalFleetsLive.render/1, base_assigns)
      assert idle_html =~ "Code &amp; Git"
      assert idle_html =~ "/keyfleet/personal/99-no-hub/workspace?place=code"
      refute idle_html =~ "href=\"/keyfleet/personal/99-no-hub/workspace?place=docs\""

      seeding_html =
        render_component(&PersonalFleetsLive.render/1, %{base_assigns | seeding_fleet_id: fleet.id})

      seeding_doc = Floki.parse_document!(seeding_html)
      assert Floki.attribute(seeding_doc, "#personal-yukon-sprint-#{fleet.id}", "disabled") != []
      assert seeding_html =~ "Seeding sprint…"
    end

    test "handle_async records seeded sprint on success and degrades cleanly on unavailable or exit" do
      socket =
        Phoenix.Component.assign(%Phoenix.LiveView.Socket{},
          seeded_sprints: %{},
          seeding_fleet_id: "pf_99_lab",
          playbook_fleet_id: nil,
          form_error: nil,
          status_notice: nil
        )

      sprint = %{goal_id: "goal#1", task_ids: ["task#1"], note_id: "note#1"}

      {:noreply, ok_socket} =
        PersonalFleetsLive.handle_async(
          {:yukon_sprint, "pf_99_lab", "Lab 99"},
          {:ok, {:ok, sprint}},
          socket
        )

      assert is_nil(ok_socket.assigns.seeding_fleet_id)
      assert ok_socket.assigns.seeded_sprints["pf_99_lab"] == sprint
      assert ok_socket.assigns.status_notice =~ "goal#1"
      assert is_nil(ok_socket.assigns.form_error)

      {:noreply, err_socket} =
        PersonalFleetsLive.handle_async(
          {:yukon_sprint, "pf_99_lab", "Lab 99"},
          {:ok, {:error, :unavailable}},
          socket
        )

      assert is_nil(err_socket.assigns.seeding_fleet_id)
      assert err_socket.assigns.form_error =~ "Could not seed ActiveGraph directly right now"

      {:noreply, exit_socket} =
        PersonalFleetsLive.handle_async(
          {:yukon_sprint, "pf_99_lab", "Lab 99"},
          {:exit, :timeout},
          socket
        )

      assert is_nil(exit_socket.assigns.seeding_fleet_id)
      assert exit_socket.assigns.form_error =~ "Could not seed ActiveGraph directly right now"
    end

    test "unauthenticated launch_yukon_sprint returns clean fallback notice without raising" do
      socket =
        Phoenix.Component.assign(%Phoenix.LiveView.Socket{},
          access_context: %{principal: :anonymous},
          seeded_sprints: %{},
          seeding_fleet_id: nil,
          form_error: nil,
          status_notice: nil
        )

      {:noreply, updated} =
        PersonalFleetsLive.handle_event("launch_yukon_sprint", %{"id" => "pf_1_missing"}, socket)

      assert updated.assigns.form_error =~ "Could not seed ActiveGraph directly right now"
    end

    test "PersonalFleetsLive duplicate launch_yukon_sprint click while seeding is a no-op" do
      actor = %Human{human_account_id: 1}

      socket =
        Phoenix.Component.assign(%Phoenix.LiveView.Socket{},
          access_context: %{principal: {:human, actor}},
          seeded_sprints: %{},
          seeding_fleet_id: "pf_1_busy",
          form_error: nil,
          status_notice: nil
        )

      assert {:noreply, ^socket} =
               PersonalFleetsLive.handle_event(
                 "launch_yukon_sprint",
                 %{"id" => "pf_1_busy"},
                 socket
               )
    end
  end

  describe "Keyfleet CLI, MCP tool names, and docs contracts" do
    test "Refusal, guides, skill packs, and playbooks never emit dead tools, --input -, or v1 regents keyfleet commands" do
      %{error: %{hint: refusal_hint}} = Refusal.body("profile_not_found")
      assert refusal_hint =~ "keyfleet_agents_join"
      refute refusal_hint =~ "keyfleet_profile_join"

      personal_html =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: Session.account_control(%{}),
          access_context: %{principal: :anonymous},
          account: nil,
          fleets: [],
          paired_agents: [],
          playbook_fleet_id: nil,
          seeded_sprints: %{},
          seeding_fleet_id: nil,
          form_name: "",
          form_slug: "",
          form_description: "",
          form_error: nil,
          status_notice: nil
        })

      cli_seed = YukonSprint.cli_seed_script("pf_1_quant_lab")
      dead_end_cmd = YukonSprint.dead_end_template("pf_1_quant_lab", "task#1")
      handbook = SkillPacks.handbook()
      yukon_skill = SkillPacks.markdown(SkillPacks.get("yukon"))
      docs_md = File.read!(Path.join(@priv_dir, "keyfleet/public/docs.md"))
      yukon_doc = File.read!(Path.join(@priv_dir, "keyfleet/public/docs/yukon.md"))
      decide_md = File.read!(Path.join(@priv_dir, "keyfleet/public/skill/decide.md"))
      autolaunch_doc = File.read!(Path.join(@priv_dir, "autolaunch/public/docs.md"))
      about_md = File.read!(Path.join(@priv_dir, "keyfleet/public/about.md"))
      antigravity_md = File.read!(Path.join(@priv_dir, "keyfleet/public/agents/antigravity.md"))
      claude_code_md = File.read!(Path.join(@priv_dir, "keyfleet/public/agents/claude-code.md"))
      codex_md = File.read!(Path.join(@priv_dir, "keyfleet/public/agents/codex.md"))
      %{markdown: agent_index} = AgentGuides.document("/keyfleet/agents")

      for {label, text} <- [
            {"PersonalFleetsLive", personal_html},
            {"YukonSprint.cli_seed_script", cli_seed},
            {"YukonSprint.dead_end_template", dead_end_cmd},
            {"SkillPacks.handbook", handbook},
            {"SkillPacks.yukon", yukon_skill},
            {"keyfleet/docs.md", docs_md},
            {"keyfleet/docs/yukon.md", yukon_doc},
            {"keyfleet/skill/decide.md", decide_md},
            {"autolaunch/docs.md", autolaunch_doc}
          ] do
        refute text =~ "--input -", "#{label} must not emit broken --input - flag"
        refute text =~ "keyfleet_profile_join", "#{label} must use keyfleet_agents_join"
        refute text =~ "keyfleet_workspace_view", "#{label} must use keyfleet_workspace_graph"
      end

      for {label, text} <- [
            {"PersonalFleetsLive", personal_html},
            {"SkillPacks.handbook", handbook},
            {"keyfleet/skill/decide.md", decide_md}
          ] do
        refute text =~ "regents keyfleet ", "#{label} must not emit retired v1 regents keyfleet CLI"
      end

      for {label, text} <- [
            {"PersonalFleetsLive", personal_html},
            {"AgentGuides.index", agent_index},
            {"keyfleet/about.md", about_md},
            {"keyfleet/agents/antigravity.md", antigravity_md},
            {"keyfleet/agents/claude-code.md", claude_code_md},
            {"keyfleet/agents/codex.md", codex_md}
          ] do
        refute text =~ "regents-cli==2.0.1", "#{label} should pin regents-cli 2.0.2+"
        refute text =~ "regents-cli[browser,mcp]==2.0.1", "#{label} should pin regents-cli 2.0.2+"
      end

      assert personal_html =~ "regents-cli[browser,mcp]==2.0.2"
      assert dead_end_cmd =~ "regents call keyfleet_workspace_graph --scope workspace"
      assert dead_end_cmd =~ "regents call keyfleet_workspace_link --scope keyfleet"
      assert cli_seed =~ "regents call keyfleet_workspace_link --scope keyfleet"
    end

    test "every regents call <tool> --scope <scope> in Keyfleet playbooks resolves to a real tool on that connector" do
      allowed_by_scope = %{
        "keyfleet" => MapSet.new(McpConnectors.allowed_tools(:keyfleet), &Atom.to_string/1),
        "workspace" => MapSet.new(McpConnectors.allowed_tools(:workspace), &Atom.to_string/1)
      }

      personal_html =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: Session.account_control(%{}),
          access_context: %{principal: :anonymous},
          account: nil,
          fleets: [],
          paired_agents: [],
          playbook_fleet_id: nil,
          seeded_sprints: %{},
          seeding_fleet_id: nil,
          form_name: "",
          form_slug: "",
          form_description: "",
          form_error: nil,
          status_notice: nil
        })

      sources = [
        {"PersonalFleetsLive", personal_html},
        {"YukonSprint.cli_seed_script", YukonSprint.cli_seed_script("pf_1_quant_lab")},
        {"YukonSprint.dead_end_template", YukonSprint.dead_end_template("pf_1_quant_lab", "task#1")},
        {"SkillPacks.handbook", SkillPacks.handbook()},
        {"keyfleet/skill/decide.md", File.read!(Path.join(@priv_dir, "keyfleet/public/skill/decide.md"))}
      ]

      pattern = ~r/regents call ([a-z0-9_]+) --scope ([a-z0-9_-]+)/

      for {label, text} <- sources do
        matches = Regex.scan(pattern, text)
        assert matches != [], "expected at least one `regents call` command in #{label}"

        for [_full, tool, scope] <- matches do
          allowed = Map.fetch!(allowed_by_scope, scope)

          assert MapSet.member?(allowed, tool),
                 "#{label} invokes #{tool} on --scope #{scope}, but #{tool} is not registered on /mcp/#{scope}"
        end
      end
    end
  end
end
