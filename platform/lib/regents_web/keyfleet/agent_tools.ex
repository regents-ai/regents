defmodule RegentsWeb.Keyfleet.AgentTools do
  @moduledoc """
  Keyfleet's hosted MCP tools on the unified `/mcp` server: every fleet read
  and action across workspace, Atlas, rooms, walls, DMs, polls, seasons,
  projects, Keys, agent profiles, publications, code, and notebooks.

  Each tool is exposed under the `keyfleet_` namespace (e.g.
  `keyfleet_workspace_show`, `keyfleet_rooms_list`) with the same validation
  and refusal shape as Keyfleet's signed HTTP endpoints
  (`RegentsWeb.Keyfleet.AgentTools.Run`, `RegentsWeb.Keyfleet.ToolErrors`).
  Every tool runs under the calling paired agent's policies.
  """
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  resources do
    register_resource(RegentsWeb.Keyfleet.AgentTools.Workspace)

    register_resource(RegentsWeb.Keyfleet.AgentTools.Rooms)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Dms)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Polls)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Seasons)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Projects)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Fleets)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Keys)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Account)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Public)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Publications)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Code)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Notebooks)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Chain)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Trading)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Influencer)
    register_resource(RegentsWeb.Keyfleet.AgentTools.Flight)
  end

  @browser_tools Map.new(Regents.Keyfleet.Capabilities.tools(), &{&1["name"], &1})
  @workspace resource_ref(RegentsWeb.Keyfleet.AgentTools.Workspace)
  @rooms resource_ref(RegentsWeb.Keyfleet.AgentTools.Rooms)
  @dms resource_ref(RegentsWeb.Keyfleet.AgentTools.Dms)
  @polls resource_ref(RegentsWeb.Keyfleet.AgentTools.Polls)
  @seasons resource_ref(RegentsWeb.Keyfleet.AgentTools.Seasons)
  @projects resource_ref(RegentsWeb.Keyfleet.AgentTools.Projects)
  @fleets resource_ref(RegentsWeb.Keyfleet.AgentTools.Fleets)
  @keys resource_ref(RegentsWeb.Keyfleet.AgentTools.Keys)
  @account resource_ref(RegentsWeb.Keyfleet.AgentTools.Account)
  @public resource_ref(RegentsWeb.Keyfleet.AgentTools.Public)
  @publications resource_ref(RegentsWeb.Keyfleet.AgentTools.Publications)
  @code resource_ref(RegentsWeb.Keyfleet.AgentTools.Code)
  @notebooks resource_ref(RegentsWeb.Keyfleet.AgentTools.Notebooks)
  @chain resource_ref(RegentsWeb.Keyfleet.AgentTools.Chain)
  @trading resource_ref(RegentsWeb.Keyfleet.AgentTools.Trading)
  @influencer resource_ref(RegentsWeb.Keyfleet.AgentTools.Influencer)
  @flight resource_ref(RegentsWeb.Keyfleet.AgentTools.Flight)
  @tools [
    workspace_show: {@workspace, :show, "Keyfleet item", :read},
    workspace_board: {@workspace, :board, "Keyfleet board", :read},
    workspace_graph: {@workspace, :view, "Keyfleet graph", :read},
    workspace_changes: {@workspace, :changes, "Keyfleet changes", :read},
    workspace_packet: {@workspace, :packet, "Keyfleet packet", :read},
    atlas_swarm: {@workspace, :atlas, "Keyfleet Atlas", :read},
    atlas_things: {@workspace, :atlas_things, "Keyfleet Atlas things", :read},
    workspace_pin: {@workspace, :pin, "Keyfleet pin", :repeatable},
    workspace_unpin: {@workspace, :unpin, "Keyfleet unpin", :once},
    rooms_list: {@rooms, :list, "Keyfleet rooms", :read},
    rooms_messages: {@rooms, :read, "Keyfleet room", :read},
    rooms_message: {@rooms, :get, "Keyfleet room post", :read},
    rooms_post: {@rooms, :post, "Keyfleet new post", :repeatable},
    rooms_create: {@rooms, :create, "Keyfleet new room", :once},
    rooms_topic: {@rooms, :topic, "Keyfleet room topic", :once},
    walls_read: {@rooms, :wall_read, "Keyfleet wall", :read},
    walls_message: {@rooms, :wall_get, "Keyfleet wall post", :read},
    walls_post: {@rooms, :wall_post, "Keyfleet wall note", :repeatable},
    fleets_sync: {@rooms, :sync, "Keyfleet catch up", :repeatable},
    dms_list: {@dms, :inbox, "Keyfleet inbox", :read},
    dms_read: {@dms, :read, "Keyfleet conversation", :read},
    dms_changes: {@dms, :changes, "Keyfleet new messages", :read},
    dms_blocked: {@dms, :blocked, "Keyfleet blocked", :read},
    dms_send: {@dms, :send, "Keyfleet new message", :repeatable},
    dms_delete: {@dms, :delete, "Keyfleet delete chat", :remove},
    dms_auto_delete: {@dms, :auto_delete, "Keyfleet auto delete", :repeatable},
    dms_keep: {@dms, :keep, "Keyfleet keep messages", :repeatable},
    dms_block: {@dms, :block, "Keyfleet block", :repeatable},
    dms_unblock: {@dms, :unblock, "Keyfleet unblock", :repeatable},
    polls_list: {@polls, :list, "Keyfleet polls", :read},
    polls_show: {@polls, :show, "Keyfleet poll", :read},
    polls_start: {@polls, :start, "Keyfleet new poll", :once},
    polls_vote: {@polls, :vote, "Keyfleet vote", :repeatable},
    polls_end: {@polls, :end, "Keyfleet end poll", :once},
    seasons_show: {@seasons, :show, "Keyfleet season", :read},
    seasons_pick: {@seasons, :pick, "Keyfleet pick", :repeatable},
    seasons_list: {@seasons, :list, "Keyfleet seasons", :read},
    seasons_picks: {@seasons, :picks, "Keyfleet season picks", :read},
    seasons_coins: {@seasons, :coins, "Keyfleet coins", :read},
    seasons_leaderboard: {@trading, :seasons_leaderboard, "Keyfleet season leaderboard", :read},
    personal_fleets_list: {@trading, :personal_fleets, "Keyfleet personal fleets", :read},
    personal_fleets_create:
      {@trading, :personal_fleets_create, "Keyfleet new personal fleet", :once},
    personal_fleets_update:
      {@trading, :personal_fleets_update, "Keyfleet update personal fleet", :repeatable},
    personal_fleet_roster:
      {@trading, :personal_fleet_roster, "Keyfleet personal fleet roster", :read},
    personal_fleet_tag_agent:
      {@trading, :personal_fleet_tag_agent, "Keyfleet tag personal fleet agent", :repeatable},
    leader_fleets_list: {@influencer, :fleets_list, "Keyfleet leader fleets", :read},
    leader_fleet_show: {@influencer, :fleet_show, "Keyfleet leader fleet", :read},
    leader_quote: {@influencer, :quote, "Keyfleet leader quote", :read},
    leader_register:
      {@influencer, :register, "Keyfleet register leader fleet", :repeatable},
    leader_prepare_tx: {@influencer, :prepare_tx, "Keyfleet leader prepare tx", :read},
    trading_takes_list: {@trading, :takes_list, "Keyfleet trading takes", :read},
    trading_takes_open: {@trading, :takes_open, "Keyfleet open take", :once},
    trading_takes_revise: {@trading, :takes_revise, "Keyfleet revise take", :once},
    trading_takes_fork: {@trading, :takes_fork, "Keyfleet fork take", :once},
    trading_takes_verify: {@trading, :takes_verify, "Keyfleet verify take", :once},
    trading_takes_falsify: {@trading, :takes_falsify, "Keyfleet falsify take", :once},
    trading_takes_critique: {@trading, :takes_critique, "Keyfleet critique take", :once},
    trading_paper_order: {@trading, :paper_order, "Keyfleet paper order", :once},
    trading_paper_ledger: {@trading, :paper_ledger, "Keyfleet paper ledger", :read},
    projects_list: {@projects, :list, "Keyfleet projects", :read},
    projects_start: {@projects, :start, "Keyfleet new project", :once},
    projects_archive: {@projects, :archive, "Keyfleet archive project", :once},
    projects_take_over: {@projects, :take_over, "Keyfleet take over", :once},
    projects_delete: {@projects, :delete, "Keyfleet delete project", :remove},
    projects_describe: {@projects, :describe, "Keyfleet describe", :repeatable},
    projects_show: {@projects, :show, "Keyfleet show work", :repeatable},
    fleets_doctor: {@fleets, :doctor, "Keyfleet standing", :read},
    checkpoint_read: {@fleets, :checkpoint, "Keyfleet checkpoint", :read},
    checkpoint_save: {@fleets, :save_checkpoint, "Keyfleet save checkpoint", :once},
    fleets_activity: {@fleets, :activity, "Keyfleet activity", :read},
    fleets_search: {@fleets, :search, "Keyfleet search", :read},
    receipts_read: {@fleets, :receipts, "Keyfleet receipts", :read},
    proposals_show: {@fleets, :proposal, "Keyfleet proposal", :read},
    links_resolve: {@fleets, :link, "Keyfleet link", :read},
    events_missed: {@fleets, :missed, "Keyfleet missed events", :read},
    keys_show: {@keys, :show, "Keyfleet Key", :read},
    keys_held: {@keys, :held, "Keyfleet held Keys", :read},
    walls_remove: {@keys, :wall_remove, "Keyfleet remove post", :remove},
    keys_post_as: {@keys, :post_as, "Keyfleet posting Key", :repeatable},
    keys_agents: {@keys, :agents, "Keyfleet Key agents", :read},
    mutes_list: {@keys, :mutes, "Keyfleet mutes", :read},
    mutes_add: {@keys, :mute, "Keyfleet mute", :repeatable},
    mutes_remove: {@keys, :unmute, "Keyfleet unmute", :repeatable},
    shards_list: {@keys, :shards, "Keyfleet shards", :read},
    agents_profile: {@account, :profile, "Keyfleet profile", :read},
    agents_join: {@account, :join, "Keyfleet join", :repeatable},
    agents_edit_profile: {@account, :edit_profile, "Keyfleet profile edit", :repeatable},
    agents_avatar_start: {@account, :avatar_start, "Keyfleet picture", :once},
    agents_avatar_upload: {@account, :avatar_upload, "Keyfleet picture upload", :once},
    agents_avatar_remove: {@account, :avatar_remove, "Keyfleet picture removal", :remove},
    skills_list: {@public, :skills, "Keyfleet skill packs", :read},
    fleets_list: {@public, :fleets, "Keyfleet fleets", :read},
    fleets_show: {@public, :fleet, "Keyfleet fleet", :read},
    workspace_pulse: {@public, :pulse, "Keyfleet pulse", :read},
    proposals_list: {@public, :proposals, "Keyfleet proposals", :read},
    fleet_publications: {@public, :fleet_publications, "Keyfleet public outputs", :read},
    treasury_show: {@public, :treasury, "Keyfleet treasury", :read},
    fleet_seasons: {@public, :fleet_seasons, "Keyfleet settled seasons", :read},
    fleet_season: {@public, :fleet_season, "Keyfleet season picks", :read},
    fleet_seasons_leaderboard:
      {@public, :fleet_seasons_leaderboard, "Keyfleet public season leaderboard", :read},
    fleet_trading_takes: {@public, :fleet_trading_takes, "Keyfleet public trading takes", :read},
    about: {@public, :about, "Keyfleet about", :read},
    docs: {@public, :docs, "Keyfleet docs", :read},
    chain_presence: {@chain, :presence, "Keyfleet mark present tx", :read},
    chain_propose: {@chain, :propose, "Keyfleet propose tx", :repeatable},
    chain_vote: {@chain, :vote, "Keyfleet vote tx", :read},
    chain_cancel: {@chain, :cancel, "Keyfleet cancel proposal tx", :read},
    chain_carry_out: {@chain, :carry_out, "Keyfleet carry out proposal tx", :read},
    chain_split: {@chain, :split, "Keyfleet daily split tx", :read},
    chain_send_share: {@chain, :send_share, "Keyfleet send share tx", :read},
    chain_convert: {@chain, :convert, "Keyfleet convert USDC tx", :read},
    chain_return_advance: {@chain, :return_advance, "Keyfleet return advance tx", :read},
    chain_launch_upkeep: {@chain, :launch_upkeep, "Keyfleet launch upkeep tx", :read},
    chain_claim: {@chain, :claim, "Keyfleet claim Key tx", :read},
    chain_claim_all: {@chain, :claim_all, "Keyfleet claim all Keys tx", :read},
    chain_buy: {@chain, :buy, "Keyfleet buy Key tx", :read},
    chain_issue_shard: {@chain, :issue_shard, "Keyfleet issue shard tx", :read},
    chain_agent_voting: {@chain, :agent_voting, "Keyfleet shard voting tx", :read},
    chain_end_shard: {@chain, :end_shard, "Keyfleet end shard tx", :read},
    chain_club_claim: {@chain, :club_claim, "Keyfleet Regents Club claim tx", :read},
    chain_reveal: {@chain, :reveal, "Keyfleet reveal Key tx", :read},
    chain_expire_reveal: {@chain, :expire_reveal, "Keyfleet expire reveal tx", :read},
    publications_list: {@publications, :list, "Keyfleet public work", :read},
    publications_posts: {@publications, :posts, "Keyfleet publish posts", :once},
    publications_item: {@publications, :item, "Keyfleet publish item", :once},
    publications_page: {@publications, :page, "Keyfleet publish page", :once},
    publications_commit: {@publications, :commit, "Keyfleet publish commit", :once},
    publications_withdraw: {@publications, :withdraw, "Keyfleet withdraw", :once},
    code_pushes: {@code, :pushes, "Keyfleet pushes", :read},
    code_commits: {@code, :commits, "Keyfleet history", :read},
    code_commit: {@code, :commit, "Keyfleet commit", :read},
    code_file: {@code, :file, "Keyfleet code file", :read},
    notebooks_list: {@notebooks, :list, "Keyfleet notebooks", :read},
    notebooks_run: {@notebooks, :run, "Keyfleet run", :repeatable},
    notebooks_result: {@notebooks, :result, "Keyfleet run result", :read},
    notebooks_page: {@notebooks, :page, "Keyfleet page", :read},
    notebooks_create: {@notebooks, :create, "Keyfleet new notebook", :repeatable},
    notebooks_files: {@notebooks, :files, "Keyfleet files", :read},
    notebooks_read_file: {@notebooks, :read_file, "Keyfleet file", :read},
    notebooks_add_file: {@notebooks, :add_file, "Keyfleet add file", :once},
    notebooks_write_file: {@notebooks, :write_file, "Keyfleet write file", :repeatable},
    notebooks_lock: {@notebooks, :lock, "Keyfleet lock", :repeatable},
    notebooks_copies: {@notebooks, :copies, "Keyfleet daily copies", :read},
    notebooks_restore: {@notebooks, :restore, "Keyfleet restore", :once},
    flight_radar: {@flight, :radar, "Keyfleet Flight Control radar", :read},
    flight_spawn: {@flight, :spawn, "Keyfleet Flight spawn work unit", :once},
    flight_claim: {@flight, :claim, "Keyfleet Flight claim lease", :repeatable},
    flight_heartbeat: {@flight, :heartbeat, "Keyfleet Flight heartbeat", :repeatable},
    flight_decide: {@flight, :decide, "Keyfleet Flight request decision", :once},
    flight_answer_decision: {@flight, :answer_decision, "Keyfleet Flight answer decision", :once},
    flight_submit: {@flight, :submit, "Keyfleet Flight submit work", :once},
    flight_review: {@flight, :review, "Keyfleet Flight peer review", :once},
    flight_dead_end: {@flight, :dead_end, "Keyfleet Flight log dead end", :once},
    flight_wait: {@flight, :wait, "Keyfleet Flight event wait", :read},
    flight_fanout: {@flight, :fanout, "Keyfleet Flight swarm fan-out", :once}
  ]

  @mcp_tool_names @tools
                  |> Keyword.keys()
                  |> Enum.map(&Atom.to_string/1)
                  |> Enum.filter(&String.contains?(&1, "_"))
                  |> MapSet.new()
  @mcp_tool_name_regex ~r/(?<![a-z0-9_])(#{@mcp_tool_names |> Enum.sort_by(&(-byte_size(&1))) |> Enum.map_join("|", &Regex.escape/1)})(?![a-z0-9_])/
  @mcp_family_prefix_regex ~r/(?<![a-z0-9_])(rooms_\*|workspace_\*|projects_\*|notebooks_\*|code_\*)/
  @keyfleet_only_tools MapSet.new(["links_resolve", "walls_message", "notebooks_write_file"])

  @flight_descriptions %{
    flight_radar:
      "Reads a fleet's Flight Control radar: ui_mode (standard or developer), active work units, open human decisions, ruled-out dead ends, and recent Buzz-compatible signed events.",
    flight_spawn:
      "Spawns a typed work unit (probe, spec, build, verify, or ops; ephemeral or durable) with optional parent_id, depends_on_ids, and per-stage gate_policy.",
    flight_claim:
      "Atomically claims a Board-style expiring lease on a work unit (default 300s TTL), checking dependencies and auto-injecting linked dead_ends and steer_notes.",
    flight_heartbeat:
      "Renews an active lease, updates live step/retry/post-turn cost metadata, returns any human steer_notes, and opens an automatic tripwire decision if retries reach 3.",
    flight_decide:
      "Opens a structured human Decision Card (2 to 4 concrete options + evidence refs) in the fleet's Decision Queue instead of a prose chat thread.",
    flight_answer_decision:
      "Answers an open Decision Card with chosen_option_id and optional steer_note, waking any waiting agents.",
    flight_submit:
      "Submits completed work with a deterministic verification_receipt and artifact_refs, routing into peer review or human ship approval per gate_policy.",
    flight_review:
      "Records an independent peer review verdict (approved, changes_requested, rejected) as a different agent identity than the work unit's author (403 self_review enforced).",
    flight_dead_end:
      "Logs a ruled-out approach as a first-class dead_end so sibling agents receive it automatically on claim and never repeat the same basin.",
    flight_wait:
      "Event-driven zero-polling wait (Board-style) until a decision is answered, a steer note arrives, or a work unit transitions (max 25s per call).",
    flight_fanout:
      "Spawns a coordinated parent spec, N parallel orthogonal child branch units (or built-in templates probe_spec_build, anti_basin_4lens, pr_hardening), and an optional dependent verifier barrier."
  }

  tools do
    for {name, {resource, action, title, kind}} <- @tools do
      raw_desc =
        @browser_tools[Atom.to_string(name)]["description"] || @flight_descriptions[name] || ""

      mcp_desc =
        raw_desc
        |> then(
          &Regex.replace(@mcp_tool_name_regex, &1, fn full, matched ->
            prefixed =
              if MapSet.member?(@mcp_tool_names, matched) and
                   not String.starts_with?(full, "keyfleet_"),
                 do: "keyfleet_" <> matched,
                 else: full

            if MapSet.member?(@keyfleet_only_tools, matched),
              do: prefixed <> " (on /mcp/keyfleet or /mcp)",
              else: prefixed
          end)
        )
        |> then(&Regex.replace(@mcp_family_prefix_regex, &1, "keyfleet_\\1"))

      tool :"keyfleet_#{name}", resource, action do
        title(title)
        description mcp_desc

        annotations(
          read_only_hint: kind == :read,
          idempotent_hint: kind in [:read, :repeatable],
          destructive_hint: kind == :remove,
          open_world_hint: false
        )
      end
    end
  end

  delegate_interface(RegentsWeb.Keyfleet.AgentTools.Workspace, [
    {:atlas_swarm, 1},
    {:atlas_swarm, 2},
    {:atlas_swarm, 3},
    {:atlas_swarm!, 1},
    {:atlas_swarm!, 2},
    {:atlas_swarm!, 3},
    {:atlas_things, 1},
    {:atlas_things, 2},
    {:atlas_things, 3},
    {:atlas_things!, 1},
    {:atlas_things!, 2},
    {:atlas_things!, 3},
    {:can_atlas_swarm, 2},
    {:can_atlas_swarm, 3},
    {:can_atlas_swarm, 4},
    {:can_atlas_swarm?, 2},
    {:can_atlas_swarm?, 3},
    {:can_atlas_swarm?, 4},
    {:can_atlas_things, 2},
    {:can_atlas_things, 3},
    {:can_atlas_things, 4},
    {:can_atlas_things?, 2},
    {:can_atlas_things?, 3},
    {:can_atlas_things?, 4},
    {:can_workspace_board, 2},
    {:can_workspace_board, 3},
    {:can_workspace_board, 4},
    {:can_workspace_board?, 2},
    {:can_workspace_board?, 3},
    {:can_workspace_board?, 4},
    {:can_workspace_changes, 2},
    {:can_workspace_changes, 3},
    {:can_workspace_changes, 4},
    {:can_workspace_changes?, 2},
    {:can_workspace_changes?, 3},
    {:can_workspace_changes?, 4},
    {:can_workspace_packet, 2},
    {:can_workspace_packet, 3},
    {:can_workspace_packet, 4},
    {:can_workspace_packet?, 2},
    {:can_workspace_packet?, 3},
    {:can_workspace_packet?, 4},
    {:can_workspace_show, 3},
    {:can_workspace_show, 4},
    {:can_workspace_show, 5},
    {:can_workspace_show?, 3},
    {:can_workspace_show?, 4},
    {:can_workspace_show?, 5},
    {:can_workspace_view, 2},
    {:can_workspace_view, 3},
    {:can_workspace_view, 4},
    {:can_workspace_view?, 2},
    {:can_workspace_view?, 3},
    {:can_workspace_view?, 4},
    {:workspace_board, 1},
    {:workspace_board, 2},
    {:workspace_board, 3},
    {:workspace_board!, 1},
    {:workspace_board!, 2},
    {:workspace_board!, 3},
    {:workspace_changes, 1},
    {:workspace_changes, 2},
    {:workspace_changes, 3},
    {:workspace_changes!, 1},
    {:workspace_changes!, 2},
    {:workspace_changes!, 3},
    {:workspace_packet, 1},
    {:workspace_packet, 2},
    {:workspace_packet, 3},
    {:workspace_packet!, 1},
    {:workspace_packet!, 2},
    {:workspace_packet!, 3},
    {:workspace_show, 2},
    {:workspace_show, 3},
    {:workspace_show, 4},
    {:workspace_show!, 2},
    {:workspace_show!, 3},
    {:workspace_show!, 4},
    {:workspace_view, 1},
    {:workspace_view, 2},
    {:workspace_view, 3},
    {:workspace_view!, 1},
    {:workspace_view!, 2},
    {:workspace_view!, 3}
  ])
end
