defmodule RegentsWeb.Account.BreakUiFixtures do
  @moduledoc """
  Dev-only `/break-ui` fixtures for the signed-in Regents pages: `/app`, `/start`,
  `/account`, `/account/agents`, `/account/points`, `/account/wallets`,
  `/account/connections` and `/account/names`, in the worst-case, empty,
  single-item and longest-list modes.

  Strictly gated behind `RegentsWeb.Showcase.BreakUi.enabled?()` (`config/dev.exs`).
  Nothing here writes, and nothing touches the session: each function returns what
  one page's own read returns, in the same shape, and `RegentsWeb.ShellLive` and
  its features put it where that read lands.

  Every value is one a person or agent could produce, at most what its rule
  accepts: a display name or agent name holds at most 80 characters and no hidden
  ones (`RegentFormat.Name`), an account pairs at most 100 agents
  (`RegentAgents.PairedAgent`), a name label is 3 to 14 of `a-z`, `0-9` and `-`
  (`Regents.Account.Names`), and Points earn at most 100 a day over three 30-day
  seasons (`RegentPoints.Rules`).
  """

  import Phoenix.Component, only: [assign: 3]

  alias RegentAgents.{Harness, PairedAgent}
  alias RegentPoints.{Amount, Entry, PeriodBonus, Rules}
  alias Regents.Account.{AccessContext, PublicIdentity}
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Chain.Rpc
  alias Regents.Keyfleet.Activation
  alias Regents.Keyfleet.Agents.CheckInStatus
  alias Regents.Products.AccountOverview
  alias Regents.Stake.Facts
  alias RegentsWeb.Read
  alias RegentsWeb.Showcase.BreakUi

  @modes [:worst, :empty, :one, :huge]
  @routes [:app, :agent_start, :account, :account_agents, :points, :wallets, :connections, :names]

  @program "regents-points-2026"
  @micro 1_000_000
  @preview 6

  # The longest display name the profile form takes: 80 characters.
  @worst_name "Aleksandra Wiśniewska-Kowalczyk-Oberhauser, Head of Research Partnerships (EMEA)"
  @worst_ens "aleksandra-wisniewska-kowalczyk.northwind-holdings.eth"
  @long_fleet "Northwind Research Collective — Evaluation & Red-Team Fleet (Season 2)"

  @spec active?(:demo | :worst | :empty | :one | :huge | nil) :: boolean()
  def active?(mode), do: BreakUi.enabled?() and mode in @modes

  @doc """
  The fixture mode the open page shows, or nil when it shows its real reads:
  only these eight pages, and only with the dev showcase on.
  """
  @spec mode(map()) :: :worst | :empty | :one | :huge | nil
  def mode(%{break_ui_mode: mode, route_spec: %{route_id: route_id}})
      when route_id in @routes,
      do: if(active?(mode), do: mode)

  def mode(_assigns), do: nil

  @doc """
  Puts fixture values on the page. Each read moves one generation past the read
  it replaces, so an answer still running for the real read is dropped when it
  lands (`RegentsWeb.Read.settle/3`).
  """
  @spec put_reads(Phoenix.LiveView.Socket.t(), keyword()) :: Phoenix.LiveView.Socket.t()
  def put_reads(socket, values) do
    Enum.reduce(values, socket, fn
      {name, %Read{} = read}, socket ->
        replaced = Map.fetch!(socket.assigns, name)
        assign(socket, name, %{read | generation: replaced.generation + 1})

      {name, value}, socket ->
        assign(socket, name, value)
    end)
  end

  # ---------------------------------------------------------------------------
  # The account
  # ---------------------------------------------------------------------------

  @doc "The signed-in account each fixture page is shown for."
  @spec account(:worst | :empty | :one | :huge) :: struct()
  def account(:worst) do
    # Twenty-seven linked wallets: more than the 24 the Wallets page shows before
    # its "Show more wallets" press. The ENS picture no longer resolves.
    %HumanAccount{
      id: 90_001,
      privy_user_id: "did:privy:clbreakuiworst00000000000",
      display_name: @worst_name,
      ens_name: @worst_ens,
      ens_avatar_url: BreakUi.catalog().broken_img,
      wallet_address: wallet("worst:user"),
      wallet_addresses: [wallet("worst:user") | Enum.map(1..26, &wallet("worst:linked:#{&1}"))]
    }
  end

  # Signed in by email, before Privy made a wallet: no name, no wallet.
  def account(:empty) do
    %HumanAccount{
      id: 90_002,
      privy_user_id: "did:privy:clbreakuiempty00000000000",
      display_name: nil,
      ens_name: nil,
      ens_avatar_url: nil,
      wallet_address: nil,
      wallet_addresses: []
    }
  end

  def account(:one) do
    %HumanAccount{
      id: 90_003,
      privy_user_id: "did:privy:clbreakuione0000000000000",
      display_name: BreakUi.catalog().short_name,
      ens_name: nil,
      ens_avatar_url: nil,
      wallet_address: wallet("one:user"),
      wallet_addresses: [wallet("one:user")]
    }
  end

  def account(:huge) do
    %HumanAccount{
      id: 90_004,
      privy_user_id: "did:privy:clbreakuihuge000000000000",
      display_name: "Northwind Research Ops",
      ens_name: "ops.northwind.eth",
      ens_avatar_url: nil,
      wallet_address: wallet("huge:user"),
      wallet_addresses:
        [wallet("huge:user"), wallet("huge:embedded")] ++
          Enum.map(1..98, &wallet("huge:linked:#{&1}"))
    }
  end

  @doc "The account's presentation, made by the same function the session uses."
  @spec account_control(:worst | :empty | :one | :huge) :: struct()
  def account_control(mode),
    do: mode |> account() |> AccessContext.human() |> AccessContext.account_control()

  @doc "Which linked wallet the sign-in named as the person's own and which Privy made."
  @spec sign_in_wallets(:worst | :empty | :one | :huge) :: %{optional(String.t()) => String.t()}
  def sign_in_wallets(:worst), do: %{"user" => wallet("worst:user")}
  def sign_in_wallets(:empty), do: %{}
  def sign_in_wallets(:one), do: %{"user" => wallet("one:user")}

  def sign_in_wallets(:huge),
    do: %{"user" => wallet("huge:user"), "embedded" => wallet("huge:embedded")}

  # ---------------------------------------------------------------------------
  # Pages: /account, /app, /start, /account/agents, /account/connections
  # ---------------------------------------------------------------------------

  @doc "The reads `RegentsWeb.Account.Pages` owns, for the page open."
  @spec pages(atom(), :worst | :empty | :one | :huge) :: keyword()
  def pages(route_id, mode) do
    Keyword.merge(
      [
        account_overview: %Read{},
        account_robinhood_bids: %Read{},
        keyfleet_activation: %Read{},
        verified_connections: %Read{},
        agent_count: %Read{},
        verified_connections_notice: nil,
        connection_outcome: nil
      ],
      page_reads(route_id, mode)
    )
  end

  defp page_reads(:account, mode),
    do: [account_overview: overview(mode), account_robinhood_bids: robinhood_bids(mode)]

  defp page_reads(:app, mode), do: [keyfleet_activation: ready(activation(mode))]

  defp page_reads(route_id, mode) when route_id in [:agent_start, :account_agents],
    do: [agent_count: ready(length(agents(mode)))]

  defp page_reads(:connections, mode), do: [verified_connections: connections(mode)]
  defp page_reads(_route_id, _mode), do: []

  # ---------------------------------------------------------------------------
  # Agents (`RegentAgents.list_my_agents/1`, read by `RegentsWeb.Account.AgentsPanel`)
  # ---------------------------------------------------------------------------

  @doc """
  What the Agents list reads for itself: the paired agents, their Keyfleet
  check-ins, and the blockers they reported (`RegentsWeb.Account.AccountSite`).
  """
  @spec agents_panel(:worst | :empty | :one | :huge) :: %{
          agents: [struct()],
          activation: map(),
          site: map()
        }
  def agents_panel(mode),
    do: %{agents: agents(mode), activation: activation(mode), site: site(mode)}

  defp agents(:empty), do: []
  defp agents(:one), do: [agent(1, "Claude Code", :claude_code, minutes_ago(0), picture: nil)]

  # A last contact is the server's own clock at the check-in, so the oddest
  # real times are one a few seconds ahead of this machine's clock and one
  # years old; a date in 1970 or months ahead cannot be stored.
  defp agents(:worst) do
    cat = BreakUi.catalog()

    [
      agent(1, "#{cat.long_name} · release-notes drafter", :claude_code, minutes_ago(0),
        human_id: "world:0x2f8c41",
        same: 3
      ),
      agent(2, "claude-code-9f8e7d6c5b4a4c3d8e2f1a0b9c8d7e6f-ci-worker", :codex, days_ago(12)),
      agent(3, cat.short_name, :hermes, days_ago(335), picture: nil),
      agent(4, cat.rtl_name, :chatgpt, days_ago(3 * 365)),
      agent(5, "#{cat.cjk_name}的研究助理", :gemini_cli, seconds_ahead(40)),
      agent(6, cat.emoji_name, :openclaw, days_ago(500), picture: nil),
      agent(7, "#{cat.zwj_name}’s pair", :cursor, minutes_ago(3),
        human_id: "world:0x2f8c41",
        same: 3
      ),
      agent(8, String.trim(cat.spaced_name), :antigravity, minutes_ago(59)),
      agent(9, cat.xss_literal, :claude, days_ago(1)),
      agent(
        10,
        "#{cat.compound_name}’s overnight dependency upgrade & CVE triage bot",
        :other,
        days_ago(40)
      ),
      agent(11, "Codex", :codex, days_ago(2), picture: nil),
      agent(12, "Codex", :codex, days_ago(2), human_id: "world:0x2f8c41", same: 3),
      agent(13, cat.nordic_name, :grok_bot, days_ago(7)),
      agent(14, cat.vietnamese_name, :muse, days_ago(30), picture: nil),
      agent(15, cat.german_compound, :ironclaw, days_ago(365)),
      agent(16, cat.apostrophe_name, :pi, days_ago(180))
    ]
  end

  # An account pairs at most 100 agents (`RegentAgents.PairedAgent`), so the
  # longest list is 100, not 1,000.
  defp agents(:huge) do
    harnesses = [:claude_code, :codex, :cursor, :hermes, :chatgpt, :claude, :gemini_cli, :other]
    roles = ~w(build-runner reviewer triage docs-writer release-bot researcher)

    for n <- 1..100 do
      harness = Enum.at(harnesses, rem(n, length(harnesses)))
      role = Enum.at(roles, rem(n, length(roles)))
      name = "#{Harness.label(harness)} #{role} #{String.pad_leading("#{n}", 3, "0")}"
      agent(n, name, harness, minutes_ago(n * 97), picture: if(rem(n, 3) != 0, do: :set))
    end
  end

  defp agent(n, name, harness, last_contact_at, opts \\ []) do
    %PairedAgent{
      id: uuid(n),
      privy_user_id: "did:privy:clbreakuiagentowner000000",
      wallet: wallet("agent:#{n}"),
      name: name,
      harness: harness,
      paired_at: DateTime.add(last_contact_at, -3, :day),
      last_contact_at: last_contact_at,
      human_id: Keyword.get(opts, :human_id),
      same_person_agent_count: Keyword.get(opts, :same),
      # A picture this site holds no bytes for: its link answers 404.
      picture_updated_at:
        if(Keyword.get(opts, :picture, :set), do: ~U[2026-11-30 09:15:00.000000Z])
    }
  end

  # The blockers two agents reported at their last Keyfleet check-in, the first
  # near the 280 characters a blocker holds.
  defp site(:worst) do
    [first, second | _rest] = agents(:worst)

    %{
      first.wallet => [
        blocker(
          "pf_northwind_research",
          "Waiting on the Safe signers to approve the new posting key for the evaluation " <>
            "rooms; two of the three signers are travelling until 15 January, so check-ins " <>
            "stay paused and the nightly red-team run for the Season 2 benchmark is held " <>
            "until the key is approved and rotated."
        )
      ],
      second.wallet => [blocker("fleet_tech_classic", BreakUi.catalog().xss_literal)]
    }
  end

  defp site(_mode), do: %{}

  defp blocker(fleet_id, text) do
    {name, path} = fleet_names(fleet_id)
    %{fleet_id: fleet_id, fleet_name: name, fleet_path: path, blocker: text}
  end

  # ---------------------------------------------------------------------------
  # Keyfleet activation (`Regents.Keyfleet.Activation.status/1`)
  # ---------------------------------------------------------------------------

  defp activation(:empty), do: Activation.empty_status()

  defp activation(mode) do
    agents = agents(mode)
    fleets = Enum.map(held_keys(mode), &fleet(&1, agents, mode))
    all = Enum.flat_map(fleets, & &1.agents)
    keys = Enum.flat_map(fleets, & &1.keys)
    scheduled = unique_agents(all, & &1.scheduled?)
    idle = Enum.count(keys, & &1.idle?)
    state = Activation.derive_state(length(keys), length(agents), scheduled, idle)
    primary = Enum.find(fleets, &(&1.idle_token_ids != [])) || hd(fleets)

    %{
      state: state,
      needs_attention?: state in [:needs_agent, :needs_automation, :needs_presence],
      keys_count: length(keys),
      idle_keys_count: idle,
      present_keys_count: Enum.count(keys, & &1.present?),
      paired_agents_count: length(agents),
      active_scheduled_agents_count: scheduled,
      paused_agents_count: unique_agents(all, & &1.paused?),
      unscheduled_agents_count: unique_agents(all, &(not &1.scheduled?)),
      fleets: fleets,
      agents: primary.agents,
      primary_fleet_id: primary.fleet_id,
      primary_fleet_name: primary.fleet_name,
      primary_fleet_path: primary.fleet_path,
      primary_key_id: List.first(primary.idle_token_ids) || hd(primary.keys).token_id,
      activate_path: Activation.activate_path(state, primary.fleet_id)
    }
  end

  # The Keys held, by fleet: `{fleet_id, token_ids, idle_token_ids}`.
  defp held_keys(:one), do: [{"fleet_tech_classic", [1], [1]}]

  defp held_keys(:worst),
    do: [
      {"pf_northwind_research", Enum.to_list(1..37), Enum.to_list(9..37)},
      {"fleet_tech_classic", [144], []}
    ]

  defp held_keys(:huge), do: [{"fleet_tech_classic", Enum.to_list(1..144), []}]

  defp fleet({fleet_id, token_ids, idle_ids}, agents, mode) do
    {name, path} = fleet_names(fleet_id)

    %{
      fleet_id: fleet_id,
      fleet_name: name,
      fleet_path: path,
      chain_id: 8453,
      deployed?: true,
      keys:
        Enum.map(token_ids, fn token_id ->
          %{
            token_id: token_id,
            owner_wallet: account(mode).wallet_address,
            idle?: token_id in idle_ids,
            present?: token_id not in idle_ids,
            expiring?: token_id == List.last(token_ids),
            key_path: "#{path}/keys/#{token_id}"
          }
        end),
      idle_token_ids: idle_ids,
      agents:
        agents
        |> Enum.with_index(1)
        |> Enum.map(fn {agent, n} -> fleet_agent(agent, check_in(mode, fleet_id, n)) end)
    }
  end

  defp fleet_names("pf_northwind_research"),
    do: {@long_fleet, "/keyfleet/personal/northwind-research"}

  defp fleet_names("fleet_tech_classic"), do: {"Classic #1", "/keyfleet/classic/1"}

  # Every check-in status shows once in the worst fleet; the second fleet has
  # never heard from any agent. Each longest-list agent checks in on schedule.
  defp check_in(:worst, "pf_northwind_research", 1), do: check_in_row(30, 10)
  defp check_in(:worst, "pf_northwind_research", 2), do: check_in_row(1440, 12 * 24 * 60)

  defp check_in(:worst, "pf_northwind_research", 4),
    do: %{check_in_row(60, 20) | schedule_confirmed_at: nil}

  defp check_in(:worst, "pf_northwind_research", 5),
    do: %{check_in_row(nil, nil) | last_session_at: minutes_ago(1)}

  defp check_in(:worst, "pf_northwind_research", 6), do: check_in_row(nil, nil)
  defp check_in(:huge, _fleet_id, _n), do: check_in_row(60, 30)
  defp check_in(_mode, _fleet_id, _n), do: nil

  defp check_in_row(minutes, scheduled_ago) do
    %{
      schedule_minutes: minutes,
      schedule_confirmed_at: minutes && days_ago(30),
      last_scheduled_at: scheduled_ago && minutes_ago(scheduled_ago),
      last_session_at: nil,
      last_check_in_at: minutes_ago(scheduled_ago || 240)
    }
  end

  defp fleet_agent(agent, check_in) do
    now = DateTime.utc_now()
    {status, label} = CheckInStatus.derive(check_in, now)
    {schedule_status, _label} = CheckInStatus.derive(without_session(check_in), now)

    %{
      id: agent.id,
      name: agent.name,
      harness: agent.harness,
      harness_label: Harness.label(agent.harness),
      wallet: agent.wallet,
      transport: Activation.default_transport(agent.harness),
      status: status,
      schedule_status: schedule_status,
      status_label: label,
      light: Atom.to_string(CheckInStatus.light(check_in, now)),
      scheduled?: schedule_status in [:check_ins_working, :confirming_schedule],
      paused?: schedule_status == :paused,
      schedule_minutes: check_in && check_in.schedule_minutes,
      last_check_in_at: check_in && check_in.last_check_in_at,
      last_contact_at: agent.last_contact_at
    }
  end

  defp without_session(nil), do: nil
  defp without_session(check_in), do: %{check_in | last_session_at: nil}

  defp unique_agents(agents, keep?),
    do: agents |> Enum.filter(keep?) |> Enum.uniq_by(& &1.wallet) |> length()

  # ---------------------------------------------------------------------------
  # /account (`Regents.Products.AccountOverview.read_recorded_summary/1` and the
  # Robinhood Chain bids read beside it)
  # ---------------------------------------------------------------------------

  # The worst overview is the last good one, kept after the latest read failed.
  defp overview(:worst),
    do: %Read{ready(overview_value(:worst)) | state: :stale, error: :timeout}

  defp overview(mode), do: ready(overview_value(mode))

  # The Robinhood Chain read failed, so the Autolaunch card is partial.
  defp robinhood_bids(:worst), do: %Read{state: :error, error: :unavailable}
  defp robinhood_bids(:empty), do: ready(%{count: 0, to_settle: 0, recent: []})

  defp robinhood_bids(:one) do
    ready(%{
      count: 1,
      to_settle: 1,
      recent: [robinhood_bid(1, "claimable", "NWR", "Northwind Research")]
    })
  end

  defp robinhood_bids(:huge) do
    ready(%{
      count: 1_000,
      to_settle: 1_000,
      recent: Enum.map(1..@preview, &robinhood_bid(&1, "refundable", "RH#{&1}", "Lot #{&1}"))
    })
  end

  defp robinhood_bid(n, status, symbol, title) do
    bid_id = "0x#{String.pad_leading("#{n}", 40, "0")}:#{n}"

    %{
      id: bid_id,
      bid_id: bid_id,
      status: status,
      amount: "250.5",
      token_symbol: symbol,
      auction_title: title,
      path: "/autolaunch/portfolio/bids/#{bid_id}"
    }
  end

  defp overview_value(mode) do
    account = account(mode)
    agents = agents(mode)

    %{
      account: %{
        id: account.id,
        display_name: account.display_name,
        ens_name: account.ens_name,
        wallet_address: account.wallet_address,
        wallet_count: length(account.wallet_addresses),
        paired_agents_status: "ready",
        paired_agents_count: length(agents),
        paired_agents:
          agents
          |> Enum.take(@preview)
          |> Enum.map(
            &%{
              id: &1.id,
              name: &1.name,
              harness: to_string(&1.harness),
              wallet: &1.wallet,
              last_contact_at: &1.last_contact_at
            }
          ),
        points_balance: Amount.format(balance(mode)),
        caller_role: "human"
      },
      points: AccountOverview.Points.overview(summary(mode)),
      keyfleet: keyfleet_summary(mode),
      autolaunch: autolaunch_summary(mode),
      patchbay: patchbay_summary(mode),
      techtree: techtree_summary(mode),
      next_steps: []
    }
  end

  defp keyfleet_summary(:empty) do
    %{
      status: "ready",
      state: "no_keys",
      has_keys: false,
      keys_count: 0,
      fleets_count: 0,
      assigned_agents_count: 0,
      idle_keys_count: 0,
      present_keys_count: 0,
      active_scheduled_agents_count: 0,
      paused_agents_count: 0,
      unscheduled_agents_count: 0,
      activation_state: "no_keys",
      check_ins: [],
      needs_attention: false,
      activate_path: "/keyfleet/activate",
      primary_fleet_id: nil,
      primary_fleet_name: nil,
      primary_fleet_path: nil,
      keys: [],
      primary_action: %{label: "Browse fleets", path: "/keyfleet/app"}
    }
  end

  defp keyfleet_summary(mode) do
    activation = activation(mode)

    # One agent acts for each of the first Keys, as many as there are agents.
    keys =
      for fleet <- activation.fleets, key <- fleet.keys do
        %{
          fleet_id: fleet.fleet_id,
          fleet_name: fleet.fleet_name,
          fleet_path: fleet.fleet_path,
          token_id: key.token_id,
          key_path: key.key_path,
          owner_wallet: key.owner_wallet,
          assigned_agents_count:
            if(key.token_id <= activation.paired_agents_count, do: 1, else: 0)
        }
      end

    %{
      status: "ready",
      state: "has_keys",
      has_keys: true,
      keys_count: activation.keys_count,
      fleets_count: length(activation.fleets),
      assigned_agents_count: Enum.sum_by(keys, & &1.assigned_agents_count),
      idle_keys_count: activation.idle_keys_count,
      present_keys_count: activation.present_keys_count,
      active_scheduled_agents_count: activation.active_scheduled_agents_count,
      paused_agents_count: activation.paused_agents_count,
      unscheduled_agents_count: activation.unscheduled_agents_count,
      activation_state: Atom.to_string(activation.state),
      check_ins:
        for fleet <- activation.fleets, agent <- fleet.agents do
          agent
          |> Map.take([:name, :status, :schedule_status, :schedule_minutes, :last_check_in_at])
          |> Map.put(:fleet_id, fleet.fleet_id)
        end,
      needs_attention: activation.needs_attention?,
      activate_path: activation.activate_path,
      primary_fleet_id: activation.primary_fleet_id,
      primary_fleet_name: activation.primary_fleet_name,
      primary_fleet_path: activation.primary_fleet_path,
      keys: Enum.take(keys, 12),
      primary_action: keyfleet_action(activation)
    }
  end

  defp keyfleet_action(%{needs_attention?: true, activate_path: path}),
    do: %{label: "Activate Keys", path: path}

  defp keyfleet_action(%{primary_fleet_path: path}), do: %{label: "Open fleet", path: path}

  defp autolaunch_summary(:empty) do
    %{
      status: "ready",
      state: "no_portfolio",
      has_portfolio: false,
      has_wallet: false,
      bids_count: 0,
      bids_to_settle_count: 0,
      auctions_created_count: 0,
      drafts_count: 0,
      recent_bids: [],
      created_auctions: [],
      primary_action: %{label: "Browse auctions", path: "/autolaunch/auctions"}
    }
  end

  defp autolaunch_summary(mode) do
    {bids, to_settle, launches, drafts} = autolaunch_counts(mode)

    %{
      status: "ready",
      state: "has_portfolio",
      has_portfolio: true,
      has_wallet: true,
      bids_count: bids,
      bids_to_settle_count: to_settle,
      auctions_created_count: launches,
      drafts_count: drafts,
      recent_bids: recent_bids(mode),
      created_auctions: created_auctions(mode),
      primary_action: %{label: "Open portfolio", path: "/autolaunch/portfolio"}
    }
  end

  defp autolaunch_counts(:worst), do: {1_284, 37, 12, 48}
  defp autolaunch_counts(:one), do: {1, 1, 1, 1}
  defp autolaunch_counts(:huge), do: {1_000, 1_000, 1_000, 1_000}

  defp recent_bids(:worst) do
    cat = BreakUi.catalog()

    [
      bid(1, "claimable", "NORTHWINDRESEARCH", "#{cat.long_name}’s evaluation lab"),
      bid(2, "refundable", nil, nil),
      bid(3, "active", cat.short_name, cat.short_name),
      bid(4, "graduated", "WXY", cat.cjk_name),
      bid(5, "claimed", "FOX", cat.emoji_name),
      bid(6, "outbid", "XSS", cat.xss_literal)
    ]
  end

  defp recent_bids(:one), do: [bid(1, "active", "NWR", "Northwind Research")]

  defp recent_bids(:huge),
    do: Enum.map(1..@preview, &bid(&1, "active", "NWR#{&1}", "Lot #{&1}"))

  defp bid(n, status, symbol, title) do
    bid_id = "#{8_453_000_000 + n}"

    %{
      id: uuid(30_000 + n),
      bid_id: bid_id,
      status: status,
      amount: "1234567.891234",
      token_symbol: symbol,
      auction_title: title,
      path: "/autolaunch/portfolio/bids/#{bid_id}"
    }
  end

  defp created_auctions(:worst) do
    cat = BreakUi.catalog()

    [
      auction(1, "#{cat.compound_name} Dependency Upgrade Fund", "KOWDUF", "live"),
      auction(2, cat.rtl_name, nil, "settled"),
      auction(3, cat.cjk_name, "WXY", "failed")
    ]
  end

  defp created_auctions(:one), do: [auction(1, "Northwind Research", "NWR", "live")]

  defp created_auctions(:huge),
    do: Enum.map(1..@preview, &auction(&1, "Lot #{&1}", "L#{&1}", "live"))

  defp auction(n, title, symbol, state) do
    %{
      id: uuid(40_000 + n),
      title: title,
      token_symbol: symbol,
      state: state,
      kind: "revstake",
      path: "/autolaunch/auctions"
    }
  end

  defp patchbay_summary(:empty) do
    %{
      status: "ready",
      state: "empty",
      has_posts: false,
      has_agent_offers: false,
      has_activity: false,
      offers_enabled: true,
      profile_public_id: nil,
      profile_path: nil,
      posts_count: 0,
      replies_count: 0,
      campaigns_count: 0,
      active_leases_count: 0,
      recent_posts: [],
      campaigns: [],
      primary_action: %{label: "Open Patchbay forum", path: "/patchbay/forum"}
    }
  end

  defp patchbay_summary(mode) do
    {posts, replies, leases} = patchbay_counts(mode)
    campaigns = campaigns(mode)

    %{
      status: "ready",
      state: "has_posts_and_offers",
      has_posts: true,
      has_agent_offers: true,
      has_activity: true,
      offers_enabled: true,
      profile_public_id: "pb_7f3a9c",
      profile_path: "/patchbay/agents/pb_7f3a9c",
      posts_count: posts,
      replies_count: replies,
      campaigns_count: length(campaigns),
      active_leases_count: leases,
      recent_posts: recent_posts(mode),
      campaigns: Enum.take(campaigns, 5),
      primary_action: %{label: "Manage agent offers", path: "/patchbay/offers"}
    }
  end

  defp patchbay_counts(:worst), do: {1_284, 4_812, 3}
  defp patchbay_counts(:one), do: {1, 1, 1}
  defp patchbay_counts(:huge), do: {1_000, 1_000, 1_000}

  defp recent_posts(:worst) do
    cat = BreakUi.catalog()

    [
      post(1, String.slice(cat.long_paragraph, 0, 200), "question", false),
      post(2, cat.xss_literal, "fix", true),
      post(
        3,
        "x402 settles on Base Sepolia, then the retry answers 402 again",
        "question",
        false
      ),
      post(4, "Q", "question", false),
      post(5, cat.filename, "report", false)
    ]
  end

  defp recent_posts(:one), do: [post(1, "Cloak blocks my MCP server", "question", false)]
  defp recent_posts(:huge), do: Enum.map(1..5, &post(&1, "Thread #{&1}", "question", false))

  defp post(n, title, kind, solved) do
    id = uuid(50_000 + n)
    %{id: id, title: title, kind: kind, solved: solved, path: "/patchbay/posts/#{id}"}
  end

  defp campaigns(:worst) do
    cat = BreakUi.catalog()

    [
      campaign(1, "#{cat.german_compound}-Migrationsassistent für Unternehmen", "waiting"),
      campaign(2, cat.short_name, "approved"),
      campaign(3, cat.xss_literal, "rejected"),
      campaign(4, cat.french_label, "approved"),
      campaign(5, cat.long_tag, "waiting"),
      campaign(6, cat.rtl_name, "waiting"),
      campaign(7, cat.cjk_name, "approved")
    ]
  end

  defp campaigns(:one), do: [campaign(1, "Northwind fixes", "approved")]
  defp campaigns(:huge), do: Enum.map(1..1_000, &campaign(&1, "Campaign #{&1}", "approved"))

  defp campaign(n, title, review) do
    %{
      id: uuid(60_000 + n),
      campaign_id: "#{n}",
      title: title,
      review: review,
      leases_count: rem(n, 4),
      path: "/patchbay/offers"
    }
  end

  # The worst Techtree card is the one whose read failed on its own.
  defp techtree_summary(:worst) do
    %{
      status: "unavailable",
      state: "unavailable",
      has_projects: false,
      projects_count: 0,
      orders_count: 0,
      active_orders_count: 0,
      watchdog_hosts_count: 0,
      model_climb_reports_count: 0,
      projects: [],
      active_orders: [],
      primary_action: %{label: "Open Techtree", path: "/techtree/app"}
    }
  end

  defp techtree_summary(:empty) do
    %{
      status: "ready",
      state: "no_projects",
      has_projects: false,
      projects_count: 0,
      orders_count: 0,
      active_orders_count: 0,
      watchdog_hosts_count: 0,
      model_climb_reports_count: 0,
      projects: [],
      active_orders: [],
      primary_action: %{label: "Explore Techtree", path: "/techtree/app"}
    }
  end

  defp techtree_summary(mode) do
    count = if mode == :one, do: 1, else: 1_000

    %{
      status: "ready",
      state: "has_projects",
      has_projects: true,
      projects_count: count,
      orders_count: count,
      active_orders_count: 0,
      watchdog_hosts_count: count,
      model_climb_reports_count: count,
      projects: Enum.map(1..min(count, @preview), &project/1),
      active_orders: [],
      primary_action: %{label: "Open projects", path: "/techtree/account/projects"}
    }
  end

  defp project(n) do
    id = uuid(70_000 + n)

    %{
      id: id,
      title: "Support-ticket triage Skill #{n}",
      line: "skills",
      verdict: if(rem(n, 2) == 0, do: "uplift"),
      delivered_at: "2026-11-20T10:00:00Z",
      path: "/techtree/account/projects/#{id}"
    }
  end

  # ---------------------------------------------------------------------------
  # /account/connections (`Regents.Account.Accounts.list_my_linked_identities/1`)
  # ---------------------------------------------------------------------------

  # Handles at each provider's own longest (X 15 characters, GitHub 39); this site
  # stores them without a limit. Farcaster is not connected. The worst list is the
  # last good one, kept after a failed read.
  defp connections(:worst) do
    %Read{
      ready([
        identity(:x, "Aleks_Wisniewsk", "Aleksandra Wiśniewska-Kowalczyk · Northwind Labs 🇵🇱"),
        identity(
          :github,
          "bartholomew-fitzgerald-northwind-indust",
          BreakUi.catalog().xss_literal
        )
      ])
      | state: :stale,
        error: :timeout
    }
  end

  defp connections(:empty), do: ready([])
  defp connections(:one), do: ready([identity(:github, "j", nil)])

  defp connections(:huge) do
    ready([
      identity(:x, "northwind", "Northwind Research"),
      identity(:github, "northwind-research", "Northwind Research"),
      identity(:farcaster, "northwind", "Northwind")
    ])
  end

  # A linked identity's fields as a map: `Regents.Account` keeps the resource to
  # itself, and the page reads only its fields.
  defp identity(provider, username, display_name) do
    %{
      id: uuid(:erlang.phash2({provider, username}, 1_000_000)),
      provider: provider,
      subject: "#{:erlang.phash2({provider, username})}",
      username: username,
      display_name: display_name,
      verified_at: days_ago(12),
      metadata: %{},
      human_account_id: 90_001
    }
  end

  # ---------------------------------------------------------------------------
  # /account/points (`RegentPoints.summary/1`, the shared board, the NFT bonus)
  # ---------------------------------------------------------------------------

  @doc "The reads `RegentsWeb.Account.Points` owns, and where Points stands."
  @spec points(:worst | :empty | :one | :huge) :: keyword()
  def points(mode) do
    [
      points: ready(summary(mode)),
      points_board: board(mode),
      points_bonus: bonus(mode),
      points_phase: :running
    ]
  end

  # Points earn at most 100 a day (`Rules.daily_cap/1`) over three 30-day
  # seasons, plus 380 in one-time awards and at most a 75% bonus: about 16,400
  # is the most one account can hold. The worst balance has every digit group.
  defp balance(:worst), do: 9_876_543_210
  defp balance(:empty), do: 0
  defp balance(:one), do: @micro
  defp balance(:huge), do: 16_414_875_000

  defp summary(mode) do
    entries = entries(mode)
    today = today(mode)
    limit = Rules.daily_cap("activity:account")

    %{
      balance_micro: balance(mode),
      place: place(mode),
      earned_today_micro: today,
      earned_yesterday_micro: if(mode == :empty, do: 0, else: 100 * @micro),
      pending: pending(mode),
      entries: entries,
      period_bonuses: period_bonuses(mode),
      current_period: current_period(mode),
      agent_names: agent_names(mode, entries),
      more?: mode in [:worst, :huge],
      allowances: [%{scope: "activity:account", limit: limit, remaining: max(0, limit - today)}],
      done:
        for %{"id" => id} <- Rules.listed(), into: %{} do
          {id, %{times: times(mode, id), here: Rules.enabled?(id)}}
        end
    }
  end

  defp place(:worst), do: 1_284
  defp place(:empty), do: nil
  defp place(_mode), do: 1

  # The worst day stops one millionth of a Point short of the daily allowance.
  defp today(:worst), do: 99_999_999
  defp today(:empty), do: 0
  defp today(:one), do: @micro
  defp today(:huge), do: 100 * @micro

  defp pending(:worst), do: 1_284
  defp pending(:one), do: 1
  defp pending(_mode), do: 0

  defp times(:empty, _id), do: 0
  defp times(:one, "account.activated"), do: 1
  defp times(:one, _id), do: 0
  defp times(:worst, "keyfleet.key_bought"), do: 4
  defp times(:worst, "patchbay.offer_bid_placed"), do: 10
  defp times(:worst, "social." <> _provider), do: 1
  defp times(:worst, _id), do: 0
  defp times(:huge, _id), do: 1

  defp current_period(:empty), do: nil

  defp current_period(mode),
    do: %{number: 2, ends_at: ~U[2027-01-12 00:00:00Z], earned_micro: balance(mode)}

  defp period_bonuses(:worst),
    do: [period_bonus(2, 0, 0, 0), period_bonus(1, 1_284, 75, 2_345_678_901)]

  defp period_bonuses(:one), do: [period_bonus(1, 1, 20, @micro)]
  defp period_bonuses(:empty), do: []
  defp period_bonuses(:huge), do: [period_bonus(1, 7, 75, 2_250 * @micro)]

  defp period_bonus(period, nfts, percent, micro) do
    %PeriodBonus{
      id: uuid(80_000 + period),
      program_id: @program,
      account_id: 90_001,
      period: period,
      earned_micro: micro,
      nft_count: nfts,
      nft_block: 39_876_543,
      bonus_percent: percent,
      bonus_micro: micro
    }
  end

  # The name of each agent the entries name, as its pairing has it; an agent
  # paired no longer has none.
  defp agent_names(mode, entries) do
    named = Map.new(agents(mode), &{&1.wallet, &1.name})

    for %{actor_kind: "agent", actor_id: wallet} <- entries,
        Map.has_key?(named, wallet),
        into: %{},
        do: {wallet, named[wallet]}
  end

  defp entries(:empty), do: []
  defp entries(:one), do: [entry(1, "account.activated", 25 * @micro, minutes_ago(0))]

  defp entries(:worst) do
    cat = BreakUi.catalog()
    [first, second, third, fourth | _rest] = agents(:worst)

    [
      entry(1, "patchbay.offer_bid_placed", 5 * @micro, minutes_ago(0), agent: first.wallet),
      entry(2, "patchbay.offer_bid_placed", 0, minutes_ago(1),
        agent: second.wallet,
        cut: 5 * @micro
      ),
      entry(3, "keyfleet.key_bought", 3_333_333, days_ago(12),
        agent: third.wallet,
        cut: 6_666_667
      ),
      entry(4, "social.github", -10 * @micro, days_ago(12), reversal: uuid(10_009)),
      entry(5, "autolaunch.token_staked", 40 * @micro, days_ago(335), agent: fourth.wallet),
      entry(6, "agent.activated", 25 * @micro, days_ago(3 * 365),
        agent: "0x000000000000000000000000000000000000dead"
      ),
      entry(7, "keyfleet.first_authorized_agent", 25 * @micro, cat.future_dt),
      entry(8, "template.first_agent_note", 10 * @micro, cat.epoch_dt),
      entry(9, "social.github", 10 * @micro, days_ago(13))
    ] ++
      Enum.map(10..50, &entry(&1, "patchbay.reply_published", 5 * @micro, minutes_ago(&1 * 61)))
  end

  # The Points page shows the newest page of entries (`RegentPoints.Entry`
  # `:history`, 50 by default) and says there are more; it never lists 1,000.
  defp entries(:huge) do
    listed = Rules.listed()

    for n <- 1..50 do
      %{"id" => rule_id} = Enum.at(listed, rem(n, length(listed)))
      entry(n, rule_id, 5 * @micro, minutes_ago(n * 17))
    end
  end

  defp entry(n, rule_id, micro, earned_at, opts \\ []) do
    {actor_kind, actor_id} =
      case Keyword.fetch(opts, :agent) do
        {:ok, wallet} -> {"agent", wallet}
        :error -> {"human", "90001"}
      end

    %Entry{
      id: uuid(10_000 + n),
      program_id: @program,
      account_id: 90_001,
      event_id: uuid(20_000 + n),
      award_key: "#{rule_id}:#{n}",
      rule_id: rule_id,
      rule_version: 1,
      source_app: rule_id |> String.split(".") |> hd(),
      actor_kind: actor_kind,
      actor_id: actor_id,
      category: rule_category(rule_id),
      milestone_key: nil,
      cap_reduction_micro: Keyword.get(opts, :cut, 0),
      points_micro_delta: micro,
      earned_at: earned_at,
      recorded_at: earned_at,
      reversal_of_entry_id: Keyword.get(opts, :reversal),
      reason_code: if(micro == 0, do: "daily_cap", else: "qualified")
    }
  end

  defp rule_category(rule_id),
    do: Enum.find_value(Rules.catalog(), &(&1["id"] == rule_id && &1["category"]))

  # The board every signed-in reader shares: ten rows at most, a place shared by
  # equal totals. The worst board is the last good one, kept after a failed read.
  defp board(:worst) do
    cat = BreakUi.catalog()

    rows =
      board_rows([
        {1, 16_414_875_000, cat.long_name, nil, cat.broken_img},
        {2, 16_414_875_000, nil, @worst_ens, nil},
        {3, 15_000_000_000, nil, nil, nil},
        {4, 12_345_678_900, cat.rtl_name, nil, nil},
        {5, 12_345_678_900, cat.cjk_name, nil, nil},
        {6, 11_000_000_000, cat.zwj_name, nil, nil},
        {7, 10_500_000_000, cat.xss_literal, nil, nil},
        {8, 10_000_000_000, "Codex", nil, nil},
        {9, 10_000_000_000, "Codex", nil, nil},
        {10, 9_999_999_999, cat.short_name, nil, nil}
      ])

    %Read{state: :stale, value: %{top: rows}, read_at: days_ago(1), error: :not_read}
  end

  defp board(:empty), do: ready(%{top: []})
  defp board(:one), do: ready(%{top: board_rows([{90_003, @micro, "J", nil, nil}])})

  defp board(:huge) do
    you = {90_004, balance(:huge), "Northwind Research Ops", "ops.northwind.eth", nil}

    others =
      Enum.map(2..10, &{&1, balance(:huge) - &1 * 37 * @micro, "Researcher #{&1}", nil, nil})

    ready(%{top: board_rows([you | others])})
  end

  defp board_rows(people) do
    totals = Enum.map(people, &elem(&1, 1))

    Enum.map(people, fn {account_id, micro, name, ens_name, picture} ->
      holder = wallet("board:#{account_id}")

      %{
        account_id: account_id,
        rank: Enum.count(totals, &(&1 > micro)) + 1,
        points_micro: micro,
        name: name,
        wallet: holder,
        ens_name: ens_name,
        squares: PublicIdentity.squares(%{wallet_address: holder}),
        picture: picture
      }
    end)
  end

  # The worst NFT read was refused by the visitor's chain read budget.
  defp bonus(:worst), do: %Read{state: :error, error: :limited}
  defp bonus(:empty), do: ready(%{nft_count: 0, percent: 0, block: 39_876_543})
  defp bonus(:one), do: ready(%{nft_count: 1, percent: 20, block: 39_876_543})
  defp bonus(:huge), do: ready(%{nft_count: 1_284, percent: 75, block: 39_876_543})

  # ---------------------------------------------------------------------------
  # /account/names (`Regents.Account.Names.list_my_claims/1`, `claims_available/1`)
  # ---------------------------------------------------------------------------

  @doc """
  The names the wallets hold, as the stream's rows, the list's state and the
  claims still to make. The longest list is every page the list scrolls to.
  """
  @spec names(:worst | :empty | :one | :huge) :: %{
          rows: [struct()],
          names: map(),
          claims: map() | :unavailable
        }
  def names(mode) do
    rows = claims(mode)

    %{
      rows: rows,
      names: %{empty?: rows == [], more?: false, cursor: nil, stalled?: mode == :worst},
      claims: claims_available(mode)
    }
  end

  defp claims(:empty), do: []
  defp claims(:one), do: [claim(1, "ada", minutes_ago(0))]

  # Labels at both ends of the rule (3 and 14 characters), one not yet named on
  # ENS, and the same label under two parents.
  defp claims(:worst) do
    cat = BreakUi.catalog()

    [
      claim(1, "wisniewska-kow", minutes_ago(0)),
      claim(2, "a1-b2-c3-d4-e5", days_ago(12)),
      claim(3, "abc", days_ago(335)),
      claim(4, "123", days_ago(3 * 365)),
      claim(5, "future-mint", cat.future_dt),
      claim(6, "epoch", cat.epoch_dt),
      %{claim(7, "unassigned", days_ago(2)) | ens_fqdn: nil, ens_node: nil, ens_assigned_at: nil},
      claim(8, "codex", days_ago(5)),
      claim(9, "codex", days_ago(5), "agent.base.eth")
    ]
  end

  # The list as it stands once a reader has scrolled to its end: the page reads
  # 50 names at a time (`Regents.Account.Names.Claim` `:mine`) and keeps them.
  defp claims(:huge) do
    for n <- 1..1_000,
        do: claim(n, "northwind-#{String.pad_leading("#{n}", 4, "0")}", minutes_ago(n * 43))
  end

  # A name claim's fields as a map, for the same reason as a linked identity.
  defp claim(n, label, created_at, parent \\ "regent.eth") do
    fqdn = "#{label}.#{parent}"

    %{
      id: n,
      parent_node: hash(parent),
      parent_name: parent,
      label: label,
      fqdn: fqdn,
      node: hash(fqdn),
      ens_fqdn: fqdn,
      ens_node: hash(fqdn),
      owner_address: wallet("claims"),
      ens_assigned_at: created_at,
      is_free: rem(n, 2) == 1,
      is_in_use: n == 1,
      created_at: created_at,
      claim_status: "reserved"
    }
  end

  defp claims_available(:worst), do: :unavailable
  defp claims_available(:empty), do: %{free: 0, paid: 0}
  defp claims_available(:one), do: %{free: 1, paid: 1}
  defp claims_available(:huge), do: %{free: 1_284, paid: 48}

  # ---------------------------------------------------------------------------
  # /app (`RegentsWeb.Stake.Staking`)
  # ---------------------------------------------------------------------------

  @doc "The staking figures `/app` shows, as `RegentsWeb.Stake.Staking` assigns them."
  @spec staking(:worst | :empty | :one | :huge) :: keyword()
  def staking(mode) do
    [
      staking: Facts.merge(protocol(mode), wallet_facts(mode)),
      staking_status: :ready,
      staking_notice: staking_notice(mode),
      staking_read: nil,
      staking_shared_reading: false,
      payment_stream: nil
    ]
  end

  # The contract reading as `Regents.Stake.RpcClient` lands it, with only the
  # figures `/app` shows; the rest are marked unavailable.
  defp protocol(mode) do
    staked = total_staked(mode)

    Facts.protocol_keys()
    |> Map.new(&{&1, :unavailable})
    |> Map.merge(%{
      chain_id: 8453,
      chain_label: "Base",
      block_number: 39_876_543,
      block_hash: hash("block:39876543"),
      read_at: minutes_ago(0),
      total_staked_raw: Integer.to_string(staked),
      total_staked: Rpc.format_units(staked, 18)
    })
  end

  # REGENT in wei: 98.7 billion to the last wei, none and one.
  defp total_staked(mode) when mode in [:worst, :huge], do: 98_765_432_109_876_543_210_987_654_321
  defp total_staked(:empty), do: 0
  defp total_staked(:one), do: 10 ** 18

  # An account with no wallet has no wallet reading.
  defp wallet_facts(:empty), do: Facts.blank_wallet()

  # The wallet's own reading failed: every figure it carries is unavailable
  # beside the contract reading, under the notice `Staking` shows for that.
  defp wallet_facts(:worst), do: Facts.unavailable_wallet(wallet("worst:user"))

  defp wallet_facts(:one) do
    wallet_reading(wallet("one:user"), %{
      token: 10 ** 18,
      usdc: 10 ** 6,
      staked: 10 ** 18,
      claimable_usdc: 10 ** 6,
      claimable_regent: 10 ** 18
    })
  end

  # 1.2 billion REGENT available and 98.7 billion staked, each to the last wei,
  # seven-figure USDC to the last cent's hundredth, and a REGENT reward of one wei.
  defp wallet_facts(:huge) do
    wallet_reading(wallet("huge:user"), %{
      token: 1_234_567_890_123_456_789_012_345_678,
      usdc: 1_234_567_891_234,
      staked: 98_765_432_109_876_543_210_987_654_321,
      claimable_usdc: 1_234_567_891_234,
      claimable_regent: 1
    })
  end

  # A wallet reading as `Regents.Stake.RpcClient` lands it: each raw integer as a
  # string beside its amount in whole units.
  defp wallet_reading(wallet, figures) do
    %{
      wallet_block_number: 39_876_543,
      wallet_block_hash: hash("block:39876543"),
      wallet_address: wallet,
      wallet_token_balance_raw: Integer.to_string(figures.token),
      wallet_token_balance: Rpc.format_units(figures.token, 18),
      wallet_usdc_balance_raw: Integer.to_string(figures.usdc),
      wallet_usdc_balance: Rpc.format_units(figures.usdc, 6),
      wallet_stake_allowance_raw: "0",
      wallet_stake_balance_raw: Integer.to_string(figures.staked),
      wallet_stake_balance: Rpc.format_units(figures.staked, 18),
      wallet_claimable_usdc_raw: Integer.to_string(figures.claimable_usdc),
      wallet_claimable_usdc: Rpc.format_units(figures.claimable_usdc, 6),
      wallet_claimable_regent_raw: Integer.to_string(figures.claimable_regent),
      wallet_claimable_regent: Rpc.format_units(figures.claimable_regent, 18),
      wallet_funded_claimable_regent_raw: Integer.to_string(figures.claimable_regent),
      wallet_funded_claimable_regent: Rpc.format_units(figures.claimable_regent, 18),
      wallet_usdc_credited_raw: Integer.to_string(figures.claimable_usdc),
      wallet_usdc_claimed_raw: "0",
      wallet_usdc_residual_raw: Integer.to_string(figures.claimable_usdc)
    }
  end

  defp staking_notice(:worst),
    do: %{
      tone: :error,
      message: "Couldn’t update just now. The figures shown are from the last successful reading."
    }

  defp staking_notice(_mode), do: nil

  # ---------------------------------------------------------------------------
  # Values
  # ---------------------------------------------------------------------------

  # What `RegentsWeb.Read` lands for a read that answered.
  defp ready(value), do: %Read{state: state(value), value: value, read_at: minutes_ago(0)}

  defp state(value) when value in [nil, [], %{}], do: :empty
  defp state(_value), do: :ready

  defp minutes_ago(minutes), do: DateTime.add(DateTime.utc_now(), -minutes * 60, :second)
  defp days_ago(days), do: minutes_ago(days * 24 * 60)
  defp seconds_ahead(seconds), do: DateTime.add(DateTime.utc_now(), seconds, :second)

  # A Base address, the same for the same name on every load.
  defp wallet(name), do: binary_part(hash("break-ui:" <> name), 0, 42)

  defp hash(text), do: "0x" <> Base.encode16(:crypto.hash(:sha256, text), case: :lower)

  defp uuid(n), do: "00000000-0000-4000-8000-" <> String.pad_leading("#{n}", 12, "0")
end
