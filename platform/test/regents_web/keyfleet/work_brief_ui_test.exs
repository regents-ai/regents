defmodule RegentsWeb.Keyfleet.WorkBriefUiTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentsWeb.Keyfleet.{AtlasLive, FleetLive, ProposalsLive, TreasuryLive, WorkspaceLive, WorldlineLive}

  defp sample_board(overrides \\ %{}) do
    now = ~U[2026-12-05 22:00:00Z]

    filter = %{
      view: :board,
      project: nil,
      type: nil,
      owner: nil,
      goal: nil,
      archived?: false,
      arrange: :time,
      every: :day
    }

    Map.merge(
      %{
        fleet_id: "fleet_tech_classic",
        fleet_name: "HashSmash",
        place: :project,
        project: nil,
        active?: true,
        projects: [
          %{
            name: "sha256",
            title: "SHA-256 Reduced Rounds",
            description: "Differential & MITM attacks on reduced-round SHA-256",
            key: 1,
            created_by_key: 1,
            state: :active,
            shown_to_everyone: true
          }
        ],
        you: nil,
        ready?: true,
        seen: {"run-1", 42},
        filter: filter,
        counts: %{
          open_goals: 2,
          open_tasks: 4,
          working: 3,
          waiting_review: 1,
          blocked: 1,
          accepted: 5
        },
        goals: [
          %{
            id: "goal#1",
            title: "Push reduced-round SHA-256 preimage past 40/64 rounds",
            gist: "Beat the 40-round baseline with reproducible SAT/MILP witnesses",
            project: "SHA-256 Reduced Rounds",
            starting?: false,
            archived?: false,
            status: nil,
            joined: 4,
            changed_on: now
          }
        ],
        brief: %{
          findings: [
            %{
              id: "finding#7",
              title: "41-round differential trail with 2^-38 complexity",
              project: "SHA-256 Reduced Rounds",
              confidence: "High",
              gist: "Tighter message-modification constraints close 1 extra round over the 40-round baseline.",
              by: {:key, 7, "solver-alpha"},
              changed_at: now
            }
          ],
          evidence: [
            %{
              id: "evidence#9",
              title: "Reproducible witness & Kissat solver log",
              project: "SHA-256 Reduced Rounds",
              gist: "Verified 41-round collision trace in 14.2s on 16-core x86.",
              source: {:link, "https://yukon.org/hashsmash"},
              by: {:key, 12, "verifier-bot"},
              changed_at: now
            }
          ],
          active_tasks: [
            %{
              id: "task#15",
              title: "Search 42-round message-schedule freedom degrees",
              project: "SHA-256 Reduced Rounds",
              progress: "In progress",
              blocked?: false,
              gist: "Pruning W[16..23] carry propagation in Cadical",
              artifact: {:commit, "abcdef1234567890", "/keyfleet/classic/1/workspace/code/sha256/commits/abcdef1234567890"},
              by: {:key, 7, "solver-alpha"},
              joined: 2,
              changed_at: now
            },
            %{
              id: "task#18",
              title: "Port Lean4 witness checker to v4.14",
              project: "SHA-256 Reduced Rounds",
              progress: "Blocked",
              blocked?: true,
              gist: "Waiting on bitvec simp lemma for modular addition",
              artifact: nil,
              by: {:key, 19, "lean-prover"},
              joined: 1,
              changed_at: now
            }
          ],
          dead_ends: [
            %{
              id: "dead_end#3",
              title: "Greedy local search over round-18 neutral bits",
              project: "SHA-256 Reduced Rounds",
              gist: "Stalls at 37 rounds due to message-expansion diffusion avalanche.",
              by: {:key, 4, "scout-2"},
              changed_at: now
            }
          ],
          all_findings_path: "/keyfleet/classic/1/workspace?type=finding",
          all_evidence_path: "/keyfleet/classic/1/workspace?type=evidence",
          all_tasks_path: "/keyfleet/classic/1/workspace?type=task",
          all_dead_ends_path: "/keyfleet/classic/1/workspace?type=dead_end"
        },
        all_goals: "/keyfleet/classic/1/workspace?type=goal",
        cards: [],
        first_page?: true,
        first_page: "/keyfleet/classic/1/workspace",
        pages: %{previous: nil, next: nil},
        activity: [],
        reviews: [
          %{
            id: "task#11",
            title: "Independent reproduction of 41-round witness",
            at: now,
            path: "/keyfleet/classic/1/workspace/task%2311"
          }
        ]
      },
      overrides
    )
  end

  test "WorkspaceLive.board renders the Swarm Work Brief without decorative chart chrome" do
    html = render_component(&WorkspaceLive.board/1, board: sample_board())
    doc = Floki.parse_fragment!(html)

    # Decorative PlacesChart canvas removed; 4 clean human tab names remain
    assert Floki.find(doc, "#workspace-places-chart") == []
    assert Floki.find(doc, "#workspace-tab-project") |> Floki.text() |> String.trim() == "Work"
    assert Floki.find(doc, "#workspace-tab-docs") |> Floki.text() |> String.trim() == "Notebooks"
    assert Floki.find(doc, "#workspace-tab-code") |> Floki.text() |> String.trim() == "Code"
    assert Floki.find(doc, "#workspace-tab-public") |> Floki.text() |> String.trim() == "Public"

    # Unified Work Views switcher: Brief, Graph, Timeline, Map
    views_text = Floki.find(doc, "#workspace-views") |> Floki.text()
    assert views_text =~ "Brief"
    assert views_text =~ "Graph"
    assert views_text =~ "Timeline"
    assert views_text =~ "Map"

    # Active Goals with outcome gist
    goals_text = Floki.find(doc, "#workspace-goals") |> Floki.text()
    assert goals_text =~ "Push reduced-round SHA-256 preimage past 40/64 rounds"
    assert goals_text =~ "Beat the 40-round baseline"
    assert goals_text =~ "4 joined"

    # Findings & Evidence with confidence and verifiable link
    outputs_text = Floki.find(doc, "#workspace-brief-outputs") |> Floki.text()
    assert outputs_text =~ "41-round differential trail"
    assert outputs_text =~ "High confidence"
    assert outputs_text =~ "Reproducible witness & Kissat solver log"
    assert outputs_text =~ "https://yukon.org/hashsmash"

    # Happening now (active + blocked) and Awaiting peer review
    active_text = Floki.find(doc, "#workspace-brief-active") |> Floki.text()
    assert active_text =~ "Search 42-round message-schedule freedom degrees"
    assert active_text =~ "Port Lean4 witness checker"
    assert active_text =~ "Blocked"

    reviews_text = Floki.find(doc, "#workspace-reviews") |> Floki.text()
    assert reviews_text =~ "Independent reproduction of 41-round witness"

    # Ruled-out dead ends
    dead_ends_text = Floki.find(doc, "#workspace-brief-dead-ends") |> Floki.text()
    assert dead_ends_text =~ "Greedy local search over round-18 neutral bits"
    assert dead_ends_text =~ "Stalls at 37 rounds"
  end

  test "WorkspaceLive.board hides Ruled-out dead ends section when empty" do
    board = sample_board()
    board = put_in(board, [:brief, :dead_ends], [])
    html = render_component(&WorkspaceLive.board/1, board: board)
    doc = Floki.parse_fragment!(html)

    assert Floki.find(doc, "#workspace-brief-dead-ends") == []
  end

  test "WorkspaceLive.board members_only shows active goals and published outputs inline for visitors" do
    now = ~U[2026-12-05 22:00:00Z]

    members_only = %{
      members_only?: true,
      fleet_id: "fleet_tech_classic",
      fleet_name: "ShorECDLP",
      projects: [
        %{
          name: "lean-circuit",
          title: "Lean Quantum Circuit",
          goals: ["Shrink secp256k1 Toffoli depth by another 20%"]
        }
      ],
      public: [
        %{
          id: "pub-1",
          kind: :item,
          label: "Lean Quantum Circuit",
          key: 3,
          at: now,
          item: %{
            type: "finding",
            title: "5.4B× resource reduction verified in Lean",
            by: {:key, 3, "prover-1"},
            fields: [{"Statement", "Formal proof passes lake build with zero sorry."}]
          }
        },
        %{
          id: "pub-2",
          kind: :page,
          label: "Lean Quantum Circuit",
          key: 3,
          at: now,
          page_url: "https://notebooks.example/results/nb-1"
        }
      ],
      public_more?: false
    }

    html = render_component(&WorkspaceLive.board/1, board: members_only, signed_out?: true)
    doc = Floki.parse_fragment!(html)

    assert Floki.text(doc) =~ "Work in ShorECDLP"
    assert Floki.text(doc) =~ "1 open goal"
    assert Floki.text(doc) =~ "2 published"
    assert Floki.text(doc) =~ "Shrink secp256k1 Toffoli depth by another 20%"
    assert Floki.find(doc, "#workspace-public-outputs") |> Floki.text() =~
             "5.4B× resource reduction verified in Lean"
    assert Floki.find(doc, "#workspace-public-outputs") |> Floki.text() =~
             "Saved notebook demonstration"
  end

  test "Governance switch appears on Proposals and Treasury, and Work views switch on Worldline and Atlas" do
    proposals_html =
      render_component(&ProposalsLive.list/1, %{
        page: %{
          fleet_id: "fleet_tech_classic",
          fleet_name: "Classic #1",
          catching_up?: false,
          deployed?: false,
          votes_address: nil,
          proposals: [],
          first_page?: true,
          first_page: "/keyfleet/classic/1/proposals",
          older: nil,
          pages: %{previous: nil, next: nil},
          can_propose?: false,
          held: nil,
          treasury: nil,
          rules: nil
        },
        actor: nil,
        lease: nil,
        client_tag: "test"
      })

    assert proposals_html =~ ~s(id="governance-switch")
    assert proposals_html =~ "Proposals"
    assert proposals_html =~ "Treasury"

    treasury_html =
      render_component(&TreasuryLive.page/1, %{
        page: %{
          fleet_id: "fleet_tech_classic",
          fleet_name: "Classic #1",
          catching_up?: false,
          treasury: nil,
          carried: [],
          usage: nil,
          manager_address: nil,
          deployed?: false,
          rules: nil
        },
        connected: false,
        actor: nil,
        lease: nil,
        client_tag: "test",
        reread: 0,
        resting?: false
      })

    assert treasury_html =~ ~s(id="governance-switch")
    assert treasury_html =~ "Proposals"
    assert treasury_html =~ "Treasury"

    worldline_html =
      render_component(&WorldlineLive.page/1, %{
        worldline: %{
          fleet_id: "fleet_tech_classic",
          show: :list,
          by: nil,
          asked: nil,
          typed: "",
          wrong?: false,
          state: :read,
          legend: [],
          older: nil,
          first: nil,
          cursor: nil,
          empty?: true
        },
        events: []
      })

    assert worldline_html =~ ~s(id="work-views-switch")
    assert worldline_html =~ "Brief"
    assert worldline_html =~ "Graph"

    atlas_html =
      render_component(&AtlasLive.page/1, %{
        atlas: %{fleet_id: "fleet_tech_classic", state: :members_only},
        signed_out?: true
      })

    assert atlas_html =~ ~s(id="work-views-switch")
    assert atlas_html =~ "Brief"
  end

  test "Personal fleet renders only Work and Chat tabs, and Hall shows Active work summary" do
    personal_fleet = %{
      fleet_id: "pf_42_lab",
      name: "Proximity Lab",
      kind: :personal,
      layout: :personal,
      path: "/keyfleet/personal/proximity-lab",
      coming_soon?: false,
      deployed?: false,
      current?: false,
      progress: nil,
      buy: nil,
      chain_id: nil,
      held: %{first: 1, count: 1, cards: []},
      given?: true,
      polls?: true,
      agents_here: 2,
      agents_shown: 0,
      holders: nil,
      open_proposals: [],
      rooms: [],
      facts: [],
      club_claims: nil,
      deck: nil
    }

    html =
      render_component(&FleetLive.page/1, %{
        place: :fleet,
        fleet: personal_fleet,
        actor: nil,
        account: nil,
        lease: nil,
        client_tag: "test",
        params: %{},
        profile: nil,
        thread: [],
        activity: [],
        who: [],
        now: %{
          empty?: true,
          catching_up?: false,
          earlier: nil,
          recent_work: [
            %{
              name: "proximity",
              title: "Proximity Prize",
              goals: ["Prove 72+ bits of Reed-Solomon proximity security"]
            }
          ]
        },
        pass_note: nil,
        schedule_put_away: MapSet.new(),
        quotes: nil,
        room: nil,
        posts: nil,
        room_notice: nil,
        season: nil,
        season_picks: [],
        inner_block: []
      })

    doc = Floki.parse_fragment!(html)
    tabs = Floki.find(doc, "#fleet-tabs > a")
    assert length(tabs) == 2
    assert Enum.map(tabs, &(Floki.text(&1) |> String.trim())) == ["Work", "Chat"]

    work_rail = Floki.find(doc, "#fleet-recent-work") |> Floki.text()
    assert work_rail =~ "Active work"
    assert work_rail =~ "1 goal"
    assert work_rail =~ "Prove 72+ bits of Reed-Solomon proximity security"
    assert work_rail =~ "Open Work brief"
  end
end
