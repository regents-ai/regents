defmodule RegentsWeb.Keyfleet.AuditP1P2RegressionTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Keyfleet.Rooms.Room
  alias Regents.SharedReading
  alias RegentsWeb.Account.{AgentStart, AgentStartLive}
  alias RegentsWeb.Components.{KeyfleetActivationBanner, PostMath}
  alias RegentsWeb.Keyfleet.Components.ScheduleCard
  alias RegentsWeb.Keyfleet.WorkspaceLive.{Shared, SwarmObservatory}
  alias RegentsWeb.Keyfleet.{FleetNow, RoomsLive, WorkspaceLive, WorkspacePage}

  describe "#2, #4, #5, #7: Start & Dots instructions honesty, finish line, MCP lead, Python >=3.12" do
    test "Dots and CLI instructions never call pairing/check-in read-only and separate read vs write" do
      for id <- ["dots", "hermes", "codex"] do
        text = id |> AgentStart.agent() |> AgentStart.instruction()
        refute text =~ "These steps only read."
        assert text =~ "authorized pairing write"
        assert text =~ "presence write"
        assert text =~ "rm -f ~/pair.json"

        assert text =~ "waiting for a second scheduled check-in" or
                 text =~ "second scheduled check-in"
      end

      cli_text = "hermes" |> AgentStart.agent() |> AgentStart.instruction()
      assert cli_text =~ "Python >=3.12"
      assert cli_text =~ "3.14 recommended"
    end

    test "AgentStartLive renders verifiable setup finish line and leads with public /mcp/docs" do
      html = render_component(&AgentStartLive.page/1, agent: "dots")
      doc = Floki.parse_fragment!(html)

      finish_text = doc |> Floki.find("#agent-start-finish-line") |> Floki.text()
      assert finish_text =~ "Connector reachable"
      assert finish_text =~ "Own agent identity verified"
      assert finish_text =~ "Paired with explicit authorization"
      assert finish_text =~ "First safe read"
      assert finish_text =~ "Recurrence verified"
      assert finish_text =~ "waiting for second check-in"
      assert finish_text =~ "never generate a new agent identity automatically"

      connect_text = doc |> Floki.find("#connect-agent") |> Floki.text()
      assert connect_text =~ "https://regents.sh/mcp/docs"
      assert connect_text =~ "Bearer auth"
    end
  end

  describe "#10: Happening now shows active/blocked/disputed work even behind 30 newer completed tasks" do
    test "pre-filtered active_tasks and disputed-only tasks are never masked by 30 newer completed tasks" do
      now = ~U[2026-12-06 10:00:00Z]

      completed_30 =
        for i <- 1..30 do
          %{
            id: "task##{100 + i}",
            title: "Completed task #{i}",
            project: "Core",
            raw_progress: "done",
            raw_review: "accepted",
            progress: "Submitted",
            review: "Accepted",
            blocked?: false,
            gist: "Done",
            artifact: nil,
            artifact_badges: [],
            by: {:key, 1, "agent-a"},
            joined: 1,
            joined_members: [],
            changed_at: now
          }
        end

      active_and_disputed = [
        %{
          id: "task#1",
          title: "Active SAT solver run",
          project: "Core",
          raw_progress: "doing",
          raw_review: nil,
          progress: "In progress",
          review: nil,
          blocked?: false,
          gist: "Running 41-round witness search",
          artifact: nil,
          artifact_badges: [],
          by: {:key, 2, "solver-1"},
          joined: 1,
          joined_members: [],
          changed_at: now
        },
        %{
          id: "task#2",
          title: "Disputed-only benchmark claim",
          project: "Core",
          raw_progress: "done",
          raw_review: "disputed",
          progress: "Submitted",
          review: "Disputed",
          blocked?: true,
          gist: "Reviewer could not reproduce gas count",
          artifact: nil,
          artifact_badges: [],
          by: {:key, 3, "bench-1"},
          joined: 1,
          joined_members: [],
          changed_at: now
        }
      ]

      brief =
        SwarmObservatory.build(%{
          fleet_id: "fleet_tech_classic",
          filter: %{
            view: :board,
            project: nil,
            type: nil,
            owner: nil,
            goal: nil,
            archived?: false,
            arrange: :time,
            every: :day
          },
          counts: %{
            open_goals: 1,
            open_tasks: 0,
            working: 1,
            waiting_review: 0,
            blocked: 1,
            accepted: 30
          },
          activity: [],
          reviews: [],
          goals: [],
          tasks: completed_30 ++ active_and_disputed,
          active_tasks: active_and_disputed,
          verified_tasks: Enum.take(completed_30, 6),
          findings: [],
          evidence: [],
          dead_ends: [],
          relations: []
        })

      ids = Enum.map(brief.active_tasks, & &1.id)
      assert "task#1" in ids
      assert "task#2" in ids

      # Fallback filtering without explicit active_tasks also includes disputed-only tasks
      fallback_brief =
        SwarmObservatory.build(%{
          fleet_id: "fleet_tech_classic",
          filter: %{
            view: :board,
            project: nil,
            type: nil,
            owner: nil,
            goal: nil,
            archived?: false,
            arrange: :time,
            every: :day
          },
          counts: %{
            open_goals: 0,
            open_tasks: 0,
            working: 0,
            waiting_review: 0,
            blocked: 1,
            accepted: 0
          },
          activity: [],
          reviews: [],
          goals: [],
          tasks: [Enum.at(active_and_disputed, 1)],
          findings: [],
          evidence: [],
          dead_ends: [],
          relations: []
        })

      assert Enum.map(fallback_brief.active_tasks, & &1.id) == ["task#2"]
    end
  end

  describe "#11: Public evidence links never emit broken 404 commits or live-editor redirects" do
    test "WorkspacePage.public_source classifies saved runs, protected notebooks, and legacy/short-SHA commits safely" do
      fleet_id = "fleet_tech_classic"
      origin = RegentsWeb.Endpoint.url()

      # Legacy/short-SHA commit URL on our host must not become a clickable 404 link
      short_sha = "#{origin}/keyfleet/classic/1/code/general/commits/abc1234"
      assert {:protected_commit, ^short_sha} = WorkspacePage.public_source(short_sha, fleet_id)

      # Legacy keyfleet.ai host URLs (short SHA, /app/fleets/... legacy path, unpublished full SHA)
      legacy_short =
        "https://keyfleet.ai/classic/1/code/fleet_tech_classic-virtual-cell/commits/dc2b0df"

      assert {:protected_commit, ^legacy_short} =
               WorkspacePage.public_source(legacy_short, fleet_id)

      legacy_app_path =
        "https://keyfleet.ai/app/fleets/fleet_tech_classic/code/fleet_tech_classic-virtual-cell/commits/3d8149445da0ab84e44e481f9ccfdee943aae779"

      assert {"fleet_tech_classic-virtual-cell", "3d8149445da0ab84e44e481f9ccfdee943aae779"} =
               WorkspacePage.fleet_commit(legacy_app_path, fleet_id)

      assert {:protected_commit, ^legacy_app_path} =
               WorkspacePage.public_source(legacy_app_path, fleet_id)

      legacy_full =
        "https://keyfleet.ai/classic/1/code/fleet_tech_classic-virtual-cell/commits/7a867c34985991e5a7866424d28d04dcd0ed1911"

      assert {"fleet_tech_classic-virtual-cell", "7a867c34985991e5a7866424d28d04dcd0ed1911"} =
               WorkspacePage.fleet_commit(legacy_full, fleet_id)

      assert {:protected_commit, ^legacy_full} =
               WorkspacePage.public_source(legacy_full, fleet_id)

      # Protected live notebook editor URL (both configured host and production subdomain)
      live_nb =
        Regents.Keyfleet.Notebooks.url(
          fleet_id,
          "/projects/space-1/notebooks/nb-1234567890abcdef"
        )

      assert {:protected_notebook, ^live_nb} = WorkspacePage.public_source(live_nb, fleet_id)

      prod_subdomain_nb =
        "https://fleet-tech-classic.notebooks.keyfleet.ai/projects/proj-rzdw0y5vw2xyxxsv/notebooks/nb-dhchehrcqapdctx8"

      assert {:protected_notebook, ^prod_subdomain_nb} =
               WorkspacePage.public_source(prod_subdomain_nb, fleet_id)

      # Saved static notebook result remains a clickable public link
      saved_run =
        Regents.Keyfleet.Notebooks.url(
          fleet_id,
          "/results/nb-1234567890abcdef/ver_01ARZ3NDEKTSV4RRFFQ69G5FAV/1733500000000"
        )

      assert {:notebook_result, ^saved_run} = WorkspacePage.public_source(saved_run, fleet_id)

      # Published room posts for signed-out viewers replace live notebook editor & internal commit links
      post_html =
        """
        [Canonical methods log](#{prod_subdomain_nb}) and [legacy commit](#{legacy_short})
        plus external [GitHub repo](https://github.com/example/repo).
        """
        |> RegentsWeb.Keyfleet.RoomsLive.public_body_html(fleet_id)
        |> Phoenix.HTML.safe_to_string()

      refute post_html =~ prod_subdomain_nb
      refute post_html =~ legacy_short
      assert post_html =~ "Canonical methods log (live notebook editor — Key holders only)"
      assert post_html =~ "legacy commit (Key holders only)"
      assert post_html =~ "https://github.com/example/repo"

      # Rendering protected artifacts produces clear labels and zero <a> href
      protected_commit_html =
        render_component(&Shared.value/1,
          value: {:protected_commit, short_sha},
          fleet_id: fleet_id
        )

      refute protected_commit_html =~ "<a "
      assert protected_commit_html =~ "Key holders only"

      protected_nb_html =
        render_component(&Shared.value/1,
          value: {:protected_notebook, live_nb},
          fleet_id: fleet_id
        )

      refute protected_nb_html =~ "<a "
      assert protected_nb_html =~ "Live notebook editor (Key holders only)"
    end
  end

  describe "#12 & #14: Signed-out restricted view clarity and archived projects excluded from active goals" do
    test "members_only shows explicit restricted-view banner for Graph/Notebooks/Code and separates archived projects" do
      members_only = %{
        members_only?: true,
        requested_view: :graph,
        fleet_id: "fleet_tech_classic",
        fleet_name: "Classic #1",
        projects: [
          %{name: "hashsmash", title: "HashSmash", state: :active, goals: ["Beat 40/64 rounds"]},
          %{name: "general", title: "General", state: :archived, goals: ["Old archived goal"]}
        ],
        public: [],
        public_more?: false
      }

      html = render_component(&WorkspaceLive.board/1, board: members_only, signed_out?: true)
      doc = Floki.parse_fragment!(html)

      assert doc |> Floki.find("#workspace-restricted-view") |> Floki.text() =~
               "Members-only view · Graph"

      # Only the 1 active project and 1 active open goal are counted
      stats_text = doc |> Floki.find(".work-public-stats") |> Floki.text()
      assert stats_text =~ "1 open goal"
      assert stats_text =~ "1 active project"

      active_text = doc |> Floki.find("#workspace-public-project-0") |> Floki.text()
      assert active_text =~ "HashSmash"
      refute active_text =~ "General"

      archived_text = doc |> Floki.find("#workspace-public-archived-projects") |> Floki.text()
      assert archived_text =~ "General"
      assert archived_text =~ "Archived"
    end
  end

  describe "#13: Keys schedule banner heading and preview agree on exact population" do
    test "schedule_heading and ScheduleCard handle 0, 1 paused + 9 unscheduled, and paused-only cleanly" do
      assert KeyfleetActivationBanner.schedule_heading([]) == "Schedule"

      mixed =
        [
          %{
            wallet: "0x0",
            name: "Contessa",
            fleet_id: "fleet_tech_classic",
            paused?: true,
            status: "Paused",
            light: :amber
          }
        ] ++
          for i <- 1..9 do
            %{
              wallet: "0x#{i}",
              name: "Agent #{i}",
              fleet_id: "fleet_tech_classic",
              paused?: false,
              status: "Not scheduled",
              light: :off
            }
          end

      assert KeyfleetActivationBanner.schedule_heading(mixed) ==
               "Schedule paused for 1 agent · 9 unscheduled"

      html =
        render_component(&ScheduleCard.card/1,
          id: "test-schedule-card",
          agents: mixed,
          page: :fleet
        )

      assert html =~ "Schedule paused for 1 agent · 9 unscheduled"
      assert html =~ "Contessa"
      assert html =~ "and 9 more needing setup"

      only_unscheduled = Enum.drop(mixed, 1)

      assert KeyfleetActivationBanner.schedule_heading(only_unscheduled) ==
               "Schedule needed for 9 agents"
    end
  end

  describe "#15: 14-day UTC sparkline counts >30 events accurately and ignores stale-only history" do
    test "31 today + 1 yesterday produces 32 total / 2 active days, and old-only events produce 0" do
      today = ~D[2026-12-06]
      yesterday = ~D[2026-12-05]
      stale = ~D[2026-11-01]

      spark = SwarmObservatory.build_sparkline(%{today => 31, yesterday => 1}, today)
      assert spark.total == 32
      assert spark.active_days == 2
      assert length(spark.bars) == 14
      assert List.last(spark.bars).date == "2026-12-06"
      assert List.last(spark.bars).count == 31

      old_only = SwarmObservatory.build_sparkline(%{stale => 12}, today)
      assert old_only.total == 0
      assert old_only.active_days == 0
      assert List.last(old_only.bars).date == "2026-12-06"
    end
  end

  describe "#24: Cloak tile on /app has no stale Post-Math badge" do
    test "PostMath.for_product returns nil for Cloak to match /cloak" do
      assert PostMath.for_product("Cloak") == nil
    end
  end

  describe "Keyfleet FleetNow SharedReading plainness & overview consistency" do
    test "FleetNow.plain_room/1 strips Room Ash structs so SharedReading.put/2 never refuses with :not_plain" do
      if is_nil(Process.whereis(SharedReading)) do
        start_supervised!(SharedReading)
      end

      if is_nil(Process.whereis(Regents.PubSub)) do
        start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
      end

      room_struct = %Room{
        id: Ecto.UUID.generate(),
        slug: "general",
        name: "Public",
        kind: :fixed,
        topic: nil,
        head_seq: 42,
        public: true
      }

      plain = FleetNow.plain_room(room_struct)
      assert plain.slug == "general"
      assert plain.public == true
      assert RoomsLive.room_label(plain) == "Public"
      assert RoomsLive.unread?(%{slug: "people", key?: false, read_to: %{}}, plain)

      key = FleetNow.key("fleet_plain_room_test")
      on_exit(fn -> SharedReading.delete(key) end)

      # Raw Ash struct must be refused; plain_room/1 must succeed.
      assert {:error, :not_plain} = SharedReading.put(key, %{rooms: [room_struct]})
      assert :ok = SharedReading.put(key, %{coming_soon?: false, deployed?: true, rooms: [plain]})
    end
  end
end
