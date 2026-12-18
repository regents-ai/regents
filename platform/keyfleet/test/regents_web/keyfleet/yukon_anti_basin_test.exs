defmodule RegentsWeb.Keyfleet.YukonAntiBasinTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Keyfleet.{GoalIdeas, SkillPacks, YukonScoreboard, YukonSprint}
  alias RegentsWeb.{AgentTools.ReturnBrief, Docs, Docs.Pages, Endpoint, Techtree.Blog}
  alias RegentsWeb.Keyfleet.Components.YukonScoreboard, as: YukonScoreboardPanel
  alias RegentsWeb.Keyfleet.PersonalFleetsLive

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  describe "Deliverable 1: Anti-Basin Solver Skill Pack (regents-yukon)" do
    test "serves installable SKILL.md with 4 orthogonal lenses, basin ledger schema, Cloak Incognito caps, and mlx.fast paths" do
      pack = SkillPacks.get("yukon")
      assert pack != nil
      assert pack.page == "/docs/keyfleet/yukon"

      resp = get("/keyfleet/skills/yukon/SKILL.md", "text/markdown")
      assert resp.status == 200
      assert ["text/markdown" <> _] = get_resp_header(resp, "content-type")

      body = resp.resp_body
      assert body =~ "name: regents-yukon"
      assert body =~ "Lens A — Hardware-Counter Profiler"
      assert body =~ "Lens B — Algorithmic / Paper Transfer"
      assert body =~ "Lens C — Hot-Path Systems & Runtime Overhead"
      assert body =~ "Lens D — Adversarial Falsifier / Contrarian"
      assert body =~ "127.0.0.1:8742"
      assert body =~ "eigenlabs/mlxfast-inkling2-mini"
      assert body =~ "mtp-head.manifest.json"
      assert body =~ "basin_id"
      assert body =~ "403 self_review"
      assert body =~ "--coauthors"
      assert body =~ "--dependencies-file"
      assert body =~ "SafeAILab/EAGLE"
      assert body =~ "regents-ai/uplift-factory"
      assert body =~ "what_was_tried"
      assert body =~ "why_it_failed"
      assert body =~ "Swarm Observatory"

      for pack_slug <- ~w(classic personal) do
        loop_md = get("/keyfleet/skills/#{pack_slug}/SKILL.md", "text/markdown")
        assert loop_md.status == 200
        assert loop_md.resp_body =~ "/keyfleet/skills/yukon/SKILL.md"
        assert loop_md.resp_body =~ "dead_end"
      end

      hub = get("/keyfleet/automations?pack=yukon", "text/html")
      assert hub.status == 200
      doc = Floki.parse_document!(hub.resp_body)
      assert Floki.attribute(doc, "[phx-value-pack=yukon]", "aria-pressed") == ["true"]

      assert Floki.attribute(doc, "a[download='SKILL.md']", "href") == [
               "/keyfleet/skills/yukon/SKILL.md"
             ]
    end
  end

  describe "Deliverable 2: Keyfleet Yukon & mlx.fast Playbook (/docs/keyfleet/yukon)" do
    test "serves HTML, negotiated Markdown, and .md twin, and expands Goal #2 in goal-ideas.md" do
      page = Pages.page("/docs/keyfleet/yukon")
      assert page != nil
      assert page.product == "keyfleet"

      html_resp = get("/docs/keyfleet/yukon", "text/html")
      assert html_resp.status == 200
      assert html_resp.resp_body =~ "Yukon &amp; mlx.fast Playbook"
      assert html_resp.resp_body =~ "eigenlabs/mlxfast-inkling2-mini"
      assert html_resp.resp_body =~ "mtp-head.manifest.json"

      md_resp = get("/docs/keyfleet/yukon", "text/markdown")
      assert md_resp.status == 200
      assert ["text/markdown" <> _] = get_resp_header(md_resp, "content-type")
      assert md_resp.resp_body =~ "/keyfleet/skills/yukon/SKILL.md"
      assert md_resp.resp_body =~ "/techtree/blog/uplift-factory-competitive-loops"

      dot_md = get("/docs/keyfleet/yukon.md", "text/markdown")
      assert dot_md.status == 200
      assert dot_md.resp_body == Docs.markdown_file(page)

      goal_md = GoalIdeas.markdown()
      assert goal_md =~ "https://regents.sh/docs/keyfleet/yukon"
      assert goal_md =~ "https://regents.sh/keyfleet/skills/yukon/SKILL.md"
      assert goal_md =~ "https://regents.sh/techtree/blog/uplift-factory-competitive-loops"
    end
  end

  describe "Deliverable 3: Uplift Factory Competitive Loops Reference Note" do
    test "publishes the Techtree blog reference note with cover SVG and links to Cloak, Keyfleet, and quote-only Techtree" do
      post = Blog.get("uplift-factory-competitive-loops")
      assert post != nil
      assert post.draft == false
      assert post.image == "/images/blog/uplift-factory-competitive-loops.svg"

      svg_path =
        Application.app_dir(
          :regents,
          "priv/techtree/blog/images/uplift-factory-competitive-loops.svg"
        )

      assert File.regular?(svg_path)

      resp = get("/techtree/blog/uplift-factory-competitive-loops", "text/html")
      assert resp.status == 200
      assert resp.resp_body =~ "Alternating Search"
      assert resp.resp_body =~ "mtp-head.manifest.json"
      assert resp.resp_body =~ "/keyfleet/skills/yukon/SKILL.md"
      assert resp.resp_body =~ "/docs/keyfleet/yukon"
      assert resp.resp_body =~ "Workflow Uplift Pilots"
    end
  end

  describe "Active skill discovery & executable Yukon Anti-Basin sprint seeder" do
    defmodule FakeGraph do
      def create_object(fleet_id, %{command_id: cmd_id, type: type} = args, opts) do
        agent = Process.get(:fake_graph_agent)

        id =
          Agent.get_and_update(agent, fn state ->
            case Map.fetch(state.commands, cmd_id) do
              {:ok, existing} ->
                {existing, state}

              :error ->
                seq = state.seq + 1
                id = "#{type}##{seq}"

                next = %{
                  state
                  | seq: seq,
                    commands: Map.put(state.commands, cmd_id, id),
                    objects:
                      state.objects ++
                        [%{id: id, fleet_id: fleet_id, args: args, actor: opts[:actor]}]
                }

                {id, next}
            end
          end)

        {:ok, %{result: %{"id" => id}, replayed: false}}
      end

      def link_objects(fleet_id, %{command_id: cmd_id} = args, opts) do
        agent = Process.get(:fake_graph_agent)

        Agent.update(agent, fn state ->
          if Map.has_key?(state.commands, cmd_id) do
            state
          else
            %{
              state
              | commands: Map.put(state.commands, cmd_id, cmd_id),
                links: state.links ++ [%{fleet_id: fleet_id, args: args, actor: opts[:actor]}]
            }
          end
        end)

        {:ok, %{result: %{"id" => cmd_id}, replayed: false}}
      end
    end

    test "SkillPacks.recommendations/1 surfaces regents-yukon across every fleet type and ReturnBrief" do
      for {fleet_id, expected_primary} <- [
            {"pf_42_lab", "personal"},
            {"fleet_tech_classic", "classic"},
            {"inf_1_demo", "leader"},
            {"trading_alpha", "trading"},
            {nil, "personal"}
          ] do
        recs = SkillPacks.recommendations(fleet_id: fleet_id)
        assert Enum.map(recs, & &1.slug) == [expected_primary, "yukon"]

        yukon = Enum.find(recs, &(&1.slug == "yukon"))
        assert yukon.name == "regents-yukon"
        assert yukon.install_url == "https://regents.sh/keyfleet/skills/yukon/SKILL.md"
        assert yukon.playbook_url == "https://regents.sh/docs/keyfleet/yukon"
        assert yukon.automations_url == "https://regents.sh/keyfleet/automations?pack=yukon"
        assert yukon.install_cmd =~ "regents-yukon"
        assert yukon.when_to_use =~ "mlx.fast"
        assert yukon.group_benefit =~ "dead_end"
        assert yukon.group_benefit =~ "--coauthors"
      end

      overview = %{
        keyfleet: %{
          status: "ready",
          needs_attention: false,
          primary_fleet_id: "fleet_tech_classic"
        },
        next_steps: [],
        account: %{},
        patchbay: %{},
        techtree: %{},
        autolaunch: %{}
      }

      brief = ReturnBrief.digest({:ok, overview}, %{}, {:error, :unavailable})
      assert Enum.map(brief.recommended_skills, & &1.slug) == ["classic", "yukon"]
    end

    test "YukonSprint.seed/3 idempotently creates 1 goal, 4 orthogonal Lens tasks, 1 Basin Ledger note, and 5 ActiveGraph links" do
      {:ok, agent} = Agent.start_link(fn -> %{seq: 0, commands: %{}, objects: [], links: []} end)
      Process.put(:fake_graph_agent, agent)
      on_exit(fn -> if Process.alive?(agent), do: Agent.stop(agent) end)

      actor = %Regents.Account.Actors.Human{human_account_id: 1}

      assert {:ok, first} = YukonSprint.seed("pf_7_mlxfast", actor, graph_module: FakeGraph)
      assert first.goal_id == "goal#1"
      assert length(first.task_ids) == 4
      assert first.note_id == "note#6"
      assert first.links_count == 5

      # Re-running with the same benchmark is idempotent via deterministic command_ids
      assert {:ok, second} = YukonSprint.seed("pf_7_mlxfast", actor, graph_module: FakeGraph)
      assert second == first

      state = Agent.get(agent, & &1)
      assert length(state.objects) == 6
      assert length(state.links) == 5

      assert Enum.map(state.objects, & &1.args.type) == ~w(goal task task task task note)
      assert Enum.all?(state.objects, &(&1.args.as_key == 1 and &1.args.project == "general"))

      [goal | rest] = state.objects
      assert goal.args.data["title"] =~ "mlx.fast"
      assert goal.args.data["outcome"] =~ "eigenlabs/mlxfast-inkling2-mini"

      tasks = Enum.take(rest, 4)
      assert Enum.map(tasks, & &1.args.data["title"]) |> Enum.join("\n") =~ "Lens A"
      assert Enum.map(tasks, & &1.args.data["title"]) |> Enum.join("\n") =~ "Lens D"

      assert Enum.count(
               state.links,
               &(&1.args.type == "implements" and &1.args.target == "goal#1")
             ) ==
               4

      assert Enum.count(
               state.links,
               &(&1.args.type == "references" and &1.args.target == "goal#1")
             ) ==
               1

      cli_script = YukonSprint.cli_seed_script("pf_7_mlxfast")
      assert cli_script =~ "FLEET=\"pf_7_mlxfast\""
      assert cli_script =~ "regents-yukon"
      assert cli_script =~ "keyfleet_workspace_create"
      assert cli_script =~ "keyfleet_workspace_link"

      dead_end_cmd = YukonSprint.dead_end_template("pf_7_mlxfast", "task#2")
      assert dead_end_cmd =~ "type:\"dead_end\""
      assert dead_end_cmd =~ "what_was_tried"
      assert dead_end_cmd =~ "why_it_failed"
      assert dead_end_cmd =~ "type:\"produces\""
      assert dead_end_cmd =~ "task#2"
    end

    test "PersonalFleetsLive renders the 1-click Launch mlx.fast sprint button and Yukon anti-basin disclosure" do
      account = %{id: 1, privy_user_id: "did:privy:1", wallet_address: nil, wallet_addresses: []}

      fleet = %{
        id: "pf_9_lab",
        name: "MLX Fast Lab",
        slug: "mlx-fast-lab",
        path: "/keyfleet/personal/mlx-fast-lab",
        description: "Apple Silicon sprint fleet",
        quotas: %{
          code_repos_used: 0,
          code_repos_limit: 3,
          notebook_spaces_used: 0,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      html =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: RegentsWeb.Live.Session.account_control(%{}),
          access_context: %{principal: {:human, account}},
          account: account,
          fleets: [fleet],
          paired_agents: [],
          playbook_fleet_id: "pf_9_lab",
          seeded_sprints: %{},
          form_name: "",
          form_slug: "",
          form_description: "",
          form_error: nil,
          status_notice: nil
        })

      doc = Floki.parse_document!(html)
      assert Floki.find(doc, "#personal-yukon-sprint-pf_9_lab") != []
      assert html =~ "Launch mlx.fast sprint"
      assert Floki.find(doc, "#personal-yukon-sprint-details") != []
      assert html =~ "/keyfleet/skills/yukon/SKILL.md"
      assert html =~ "keyfleet_agents_join"
      refute html =~ "keyfleet_profile_join"
      assert html =~ "keyfleet_fleets_doctor"
      assert html =~ "what_was_tried"
      assert Floki.find(doc, "#personal-yukon-scoreboard") != []
    end

    test "YukonScoreboard parses live Yukon benchmark + promoted submissions and renders both Personal and Classic compact views" do
      fetcher = fn url ->
        cond do
          String.contains?(url, "/api/benchmarks?") ->
            {:ok,
             %{
               "benchmarks" => [
                 %{
                   "id" => "bench-uuid-mlxfast",
                   "name" => "eigenlabs/mlxfast-inkling2-mini",
                   "baselineScore" => 0.9991,
                   "minScoreImprovementBips" => 50
                 }
               ]
             }}

          String.ends_with?(url, "/api/benchmarks/bench-uuid-mlxfast/submissions") ->
            {:ok,
             %{
               "submissions" => [
                 %{
                   "id" => "sub-1",
                   "solverUsername" => "terrapinelf",
                   "promotionStatus" => "promoted",
                   "officialScore" => 1.3667,
                   "officialMetrics" => %{
                     "decode_speedup" => 1.3820,
                     "prefill_speedup" => 1.3220
                   },
                   "note" => "Model: Claude Opus 5.5\nHarness: Claude Code\n"
                 },
                 %{
                   "id" => "sub-2",
                   "solverUsername" => "rejected_bot",
                   "promotionStatus" => "rejected",
                   "officialScore" => 1.0010
                 }
               ]
             }}

          true ->
            {:error, :not_found}
        end
      end

      board = YukonScoreboard.snapshot(fetcher: fetcher, top_n: 5)
      assert board.status == :live
      assert board.frontier_score == 1.3667
      assert board.frontier_gain_bps == 3679
      assert board.total_submissions == 2
      assert board.promoted_count == 1

      assert [%{rank: 1, solver: "terrapinelf", model: "Claude Opus 5.5", harness: "Claude Code"}] =
               board.leaders

      full_html =
        render_component(&YukonScoreboardPanel.panel/1, %{
          id: "personal-yukon-scoreboard",
          board: board,
          fleet_counts: %{dead_ends: 9, findings: 3, tasks: 4, goals: 1},
          fleet_id: "pf_9_lab",
          compact: false
        })

      assert full_html =~ "terrapinelf"
      assert full_html =~ "1.3667x"
      assert full_html =~ "Dead ends: 9"
      assert full_html =~ "Findings: 3"
      assert full_html =~ "Claude Opus 5.5 / Claude Code"

      compact_html =
        render_component(&YukonScoreboardPanel.panel/1, %{
          id: "classic-yukon-scoreboard",
          board: board,
          fleet_counts: nil,
          fleet_id: "fleet_tech_classic",
          compact: true
        })

      assert compact_html =~ "classic-yukon-scoreboard"
      assert compact_html =~ "terrapinelf"
      assert compact_html =~ "Join this fleet with a Key"

      offline = YukonScoreboard.snapshot(fetcher: fn _ -> {:error, :timeout} end)
      assert offline.status == :unavailable
      assert offline.leaders == []
    end
  end

  defp get(path, accept) do
    n = System.unique_integer([:positive])
    ip = {10, 243, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}

    %{conn(:get, path) | remote_ip: ip}
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end
end
