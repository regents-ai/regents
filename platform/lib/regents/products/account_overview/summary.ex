defmodule Regents.Products.AccountOverview.Summary do
  @moduledoc """
  Aggregates a single signed-in human's (or paired agent's owner's) current state
  across all Regents products using each product's domain code interfaces.
  """

  use Ash.Resource,
    domain: Regents.Products.AccountOverview,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentAgents.{PairedAgent, Person}
  alias RegentChain.Address
  alias RegentPoints.Amount
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Autolaunch
  alias Regents.Autolaunch.Robinhood.Positions, as: RobinhoodPositions
  alias Regents.Keyfleet.{Activation, Fleets, Keys}
  alias Regents.Patchbay.{Forum, Members, Offers}
  alias Regents.Techtree.{Factory, ModelClimb, Projects, Watchdog}
  alias Regents.Techtree.Factory.{LiveTelemetry, Order}

  @preview_limit 6
  @robinhood_read_ms 10_000

  actions do
    action :summary, :map do
      description("""
      Reads the caller's unified account overview across Regents, Keyfleet,
      Autolaunch, Patchbay, and Techtree.
      """)

      run fn _input, %{actor: actor} -> build_summary(actor, :complete) end
    end

    action :recorded_summary, :map do
      description("Reads the signed-in account overview from the site's records.")

      run fn _input, %{actor: actor} -> build_summary(actor, :recorded) end
    end
  end

  policies do
    policy action(:summary) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action(:recorded_summary) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end
  end

  defp build_summary(actor, scope) do
    case resolve_account(actor) do
      {:ok, account, human_actor} ->
        keyfleet = read_keyfleet(human_actor)

        autolaunch =
          actor
          |> read_autolaunch(human_actor, account)
          |> include_robinhood(scope, human_actor, account)

        patchbay = read_patchbay(account)
        techtree = read_techtree(actor, human_actor, account)
        paired_agents = read_paired_agents(account)
        {balance, points} = read_points(actor)

        overview = %{
          account: account_summary(account, actor, paired_agents, balance),
          points: points,
          keyfleet: keyfleet,
          autolaunch: autolaunch,
          patchbay: patchbay,
          techtree: techtree,
          next_steps: build_next_steps(keyfleet, autolaunch, patchbay, techtree, paired_agents)
        }

        {:ok, overview}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp resolve_account(%Human{} = human), do: resolve_account(human, human)

  defp resolve_account(
         %Agent{human_account_id: id, pairing: %Human{human_account_id: id} = human} = agent
       ),
       do: resolve_account(agent, human)

  defp resolve_account(_actor), do: {:error, :unauthorized}

  defp resolve_account(actor, %Human{human_account_id: id} = human) do
    case Accounts.get_human_account(id, actor: actor) do
      {:ok, %{} = account} -> {:ok, account, human}
      {:ok, nil} -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp account_summary(account, actor, paired_agents, points) do
    base = %{
      id: account.id,
      display_name: account.display_name,
      ens_name: account.ens_name,
      wallet_address: account.wallet_address,
      wallet_count: length(linked_wallets(account)),
      paired_agents_status: paired_agents.status,
      paired_agents_count: paired_agents.count,
      paired_agents: paired_agents.items,
      points_balance: points
    }

    case actor do
      %Agent{pairing_id: pairing_id, wallet_address: agent_wallet} ->
        Map.merge(base, %{
          caller_role: "agent",
          pairing_id: pairing_id,
          agent_wallet: agent_wallet
        })

      %Human{} ->
        Map.put(base, :caller_role, "human")
    end
  end

  defp linked_wallets(account) do
    [account.wallet_address | List.wrap(account.wallet_addresses)]
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.map(&String.downcase/1)
    |> Enum.uniq()
  end

  defp read_paired_agents(%{privy_user_id: privy_user_id}) when is_binary(privy_user_id) do
    person = %Person{privy_user_id: privy_user_id}
    query = Ash.Query.for_read(PairedAgent, :mine, %{}, actor: person)

    with {:ok, count} <- Ash.count(query),
         {:ok, agents} <-
           query
           |> Ash.Query.select([:id, :name, :harness, :wallet, :last_contact_at])
           |> Ash.Query.limit(@preview_limit)
           |> Ash.read() do
      items =
        Enum.map(agents, fn agent ->
          %{
            id: agent.id,
            name: agent.name,
            harness: to_string(agent.harness),
            wallet: agent.wallet,
            last_contact_at: agent.last_contact_at
          }
        end)

      %{status: "ready", count: count, items: items}
    else
      _ ->
        unavailable_paired_agents()
    end
  end

  defp read_paired_agents(_), do: unavailable_paired_agents()

  defp unavailable_paired_agents, do: %{status: "unavailable", count: 0, items: []}

  defp read_points(actor) do
    case RegentPoints.summary(actor: actor) do
      {:ok, %{balance_micro: micro} = summary} when is_integer(micro) ->
        {Amount.format(micro), Regents.Products.AccountOverview.Points.overview(summary)}

      _ ->
        {nil, %{status: "unavailable"}}
    end
  rescue
    _error in [Ash.Error.Unknown, DBConnection.ConnectionError, Postgrex.Error] ->
      {nil, %{status: "unavailable"}}
  end

  # --- Keyfleet ---

  defp read_keyfleet(%Human{wallet_addresses: wallets} = human_actor) do
    catalog_by_id = Map.new(Fleets.catalog(), &{&1.id, &1})

    case fetch_held_keys(wallets) do
      {:ok, held_keys} ->
        agent_keys = human_actor |> then(&Keys.agent_keys_of_person(actor: &1)) |> read_rows!()
        activation = Activation.status(human_actor)
        build_keyfleet_summary(held_keys, agent_keys, catalog_by_id, activation)

      _ ->
        unavailable_keyfleet()
    end
  rescue
    _ -> unavailable_keyfleet()
  end

  defp fetch_held_keys([]), do: {:ok, []}
  defp fetch_held_keys(wallets), do: Keys.keys_held_everywhere(wallets)

  defp build_keyfleet_summary(held_keys, agent_keys, catalog_by_id, activation) do
    agents_by_key = Enum.group_by(agent_keys, &{&1.fleet_id, &1.token_id})
    fleet_ids = held_keys |> Enum.map(& &1.fleet_id) |> Enum.uniq()
    has_keys = held_keys != []
    activation_available? = activation.state != :unavailable

    key_items =
      held_keys |> Enum.take(12) |> Enum.map(&keyfleet_item(&1, catalog_by_id, agents_by_key))

    %{
      status: "ready",
      state: if(has_keys, do: "has_keys", else: "no_keys"),
      has_keys: has_keys,
      keys_count: length(held_keys),
      fleets_count: length(fleet_ids),
      assigned_agents_count: length(agent_keys),
      idle_keys_count: if(activation_available?, do: activation.idle_keys_count),
      present_keys_count: if(activation_available?, do: activation.present_keys_count),
      active_scheduled_agents_count:
        if(activation_available?, do: activation.active_scheduled_agents_count),
      paused_agents_count: if(activation_available?, do: activation.paused_agents_count),
      unscheduled_agents_count:
        if(activation_available?, do: activation.unscheduled_agents_count),
      activation_state: Atom.to_string(activation.state),
      check_ins: fleet_check_ins(activation.fleets),
      needs_attention: activation.needs_attention?,
      activate_path: activation.activate_path,
      primary_fleet_id: activation.primary_fleet_id,
      primary_fleet_name: activation.primary_fleet_name,
      primary_fleet_path: activation.primary_fleet_path,
      keys: key_items,
      primary_action: keyfleet_primary_action(has_keys, key_items, activation)
    }
  end

  defp fleet_check_ins(fleets) do
    for fleet <- fleets, agent <- fleet.agents do
      agent
      |> Map.take([:name, :status, :schedule_status, :schedule_minutes, :last_check_in_at])
      |> Map.put(:fleet_id, fleet.fleet_id)
    end
  end

  defp keyfleet_item(key, catalog_by_id, agents_by_key) do
    fleet = Map.get(catalog_by_id, key.fleet_id)
    fleet_path = Map.get(fleet || %{}, :path) || "/keyfleet/app"
    fleet_name = Map.get(fleet || %{}, :name) || key.fleet_id

    %{
      fleet_id: key.fleet_id,
      fleet_name: fleet_name,
      fleet_path: fleet_path,
      token_id: key.token_id,
      key_path: "#{fleet_path}/keys/#{key.token_id}",
      owner_wallet: key.owner_wallet,
      assigned_agents_count:
        agents_by_key |> Map.get({key.fleet_id, key.token_id}, []) |> length()
    }
  end

  defp keyfleet_primary_action(true, _items, %{needs_attention?: true, activate_path: path}),
    do: %{label: "Activate Keys", path: path}

  defp keyfleet_primary_action(true, [%{fleet_path: path} | _], _activation),
    do: %{label: "Open fleet", path: path}

  defp keyfleet_primary_action(true, [], _activation),
    do: %{label: "Open fleet", path: "/keyfleet/app"}

  defp keyfleet_primary_action(false, _, _activation),
    do: %{label: "Browse fleets", path: "/keyfleet/app"}

  defp unavailable_keyfleet do
    %{
      status: "unavailable",
      state: "unavailable",
      has_keys: false,
      keys_count: 0,
      fleets_count: 0,
      assigned_agents_count: 0,
      idle_keys_count: 0,
      present_keys_count: 0,
      active_scheduled_agents_count: 0,
      paused_agents_count: 0,
      unscheduled_agents_count: 0,
      activation_state: "unavailable",
      primary_fleet_id: nil,
      check_ins: [],
      needs_attention: false,
      activate_path: "/keyfleet/activate",
      primary_fleet_name: nil,
      primary_fleet_path: nil,
      keys: [],
      primary_action: %{label: "Open Keyfleet", path: "/keyfleet/app"}
    }
  end

  # --- Autolaunch ---

  defp read_autolaunch(actor, %Human{wallet_addresses: wallets} = human_actor, account) do
    bids = fetch_wallet_bids(wallets, human_actor)
    to_settle = fetch_wallet_bids_to_settle(wallets, human_actor)
    auctions = Autolaunch.list_my_auctions!(actor: actor, query: [limit: @preview_limit])
    auctions_count = Autolaunch.count_my_auctions!(actor: actor)
    drafts_count = count_autolaunch_drafts(human_actor)
    has_portfolio = bids != [] or auctions != [] or drafts_count > 0

    %{
      status: "ready",
      state: if(has_portfolio, do: "has_portfolio", else: "no_portfolio"),
      has_portfolio: has_portfolio,
      has_wallet: present_string?(account.wallet_address),
      bids_count: length(bids),
      bids_to_settle_count: length(to_settle),
      auctions_created_count: auctions_count,
      drafts_count: drafts_count,
      recent_bids: bids |> Enum.take(@preview_limit) |> Enum.map(&autolaunch_bid_item/1),
      created_auctions:
        auctions |> Enum.take(@preview_limit) |> Enum.map(&autolaunch_auction_item/1),
      primary_action: autolaunch_primary_action(has_portfolio)
    }
  rescue
    _ -> unavailable_autolaunch()
  end

  defp fetch_wallet_bids([], _human_actor), do: []

  defp fetch_wallet_bids(wallets, human_actor) do
    wallets |> Autolaunch.list_wallet_bid_positions(actor: human_actor) |> read_rows!()
  end

  defp fetch_wallet_bids_to_settle([], _human_actor), do: []

  defp fetch_wallet_bids_to_settle(wallets, human_actor) do
    wallets |> Autolaunch.list_wallet_bids_to_settle(actor: human_actor) |> read_rows!()
  end

  defp count_autolaunch_drafts(human_actor) do
    agent_drafts =
      human_actor |> then(&Autolaunch.list_my_launch_drafts(actor: &1)) |> read_rows!()

    stocks_count =
      case Autolaunch.get_my_stocks_launch_draft(actor: human_actor) do
        {:ok, %{}} -> 1
        {:ok, nil} -> 0
        {:error, error} -> raise Ash.Error.to_error_class(error)
      end

    length(agent_drafts) + stocks_count
  end

  defp autolaunch_bid_item(bid) do
    auction = bid.auction || %{}

    %{
      id: bid.id,
      bid_id: bid.bid_id,
      status: to_string(bid.status),
      amount: to_string(bid.amount),
      token_symbol: Map.get(auction, :token_symbol),
      auction_title: Map.get(auction, :title),
      path: "/autolaunch/portfolio/bids/#{bid.bid_id}"
    }
  end

  defp include_robinhood(autolaunch, :recorded, _human, _account), do: autolaunch

  defp include_robinhood(autolaunch, :complete, _human, %{wallet_address: wallet})
       when wallet in [nil, ""],
       do: autolaunch

  defp include_robinhood(autolaunch, :complete, human, account),
    do: with_robinhood_bids(autolaunch, read_robinhood_bids(human, account))

  @doc false
  def read_robinhood_bids(%Human{}, %{wallet_address: wallet}) when wallet in [nil, ""],
    do: {:ok, %{count: 0, to_settle: 0, recent: []}}

  def read_robinhood_bids(
        %Human{wallet_addresses: wallets},
        %{wallet_address: address}
      ) do
    with {:ok, wallet} <- Address.normalize(address),
         true <- wallet in wallets,
         {:ok, positions} <- read_robinhood_positions(wallet) do
      {:ok,
       %{
         count: length(positions),
         to_settle: Enum.count(positions, &robinhood_to_settle?/1),
         recent: positions |> Enum.take(@preview_limit) |> Enum.map(&robinhood_bid_item/1)
       }}
    else
      _unavailable -> {:error, :unavailable}
    end
  end

  # The Portfolio and bid pages read the same verified primary wallet on
  # Robinhood. Bound this read independently of the recorded Base figures.
  defp read_robinhood_positions(wallet) do
    Regents.Autolaunch.TaskSupervisor
    |> Task.Supervisor.async_stream_nolink([wallet], &RobinhoodPositions.read_wallet/1,
      timeout: @robinhood_read_ms,
      on_timeout: :kill_task
    )
    |> Enum.at(0)
    |> case do
      {:ok, {:ok, positions}} -> {:ok, positions}
      _unavailable -> {:error, :unavailable}
    end
  end

  # These are the same listed positions for which Portfolio offers Withdraw
  # or Claim. An open bid's optional early withdrawal is not a settlement.
  defp robinhood_to_settle?(%{listing: %{}, standing: standing}),
    do: standing in [:refundable, :graduated, :claimable]

  defp robinhood_to_settle?(_position), do: false

  defp robinhood_bid_item(position) do
    bid_id = String.downcase("#{position.auction}:#{position.bid_id}")

    %{
      id: bid_id,
      bid_id: bid_id,
      status: to_string(position.standing),
      amount: position.committed,
      token_symbol: position.symbol,
      auction_title: position.name,
      path: "/autolaunch/portfolio/bids/#{bid_id}"
    }
  end

  @doc false
  def with_robinhood_bids(%{status: "ready"} = autolaunch, {:ok, bids}) do
    has_portfolio = autolaunch.has_portfolio or bids.count > 0

    %{
      autolaunch
      | has_portfolio: has_portfolio,
        state: if(has_portfolio, do: "has_portfolio", else: "no_portfolio"),
        bids_count: autolaunch.bids_count + bids.count,
        bids_to_settle_count: autolaunch.bids_to_settle_count + bids.to_settle,
        recent_bids: Enum.take(autolaunch.recent_bids ++ bids.recent, @preview_limit),
        primary_action: autolaunch_primary_action(has_portfolio)
    }
  end

  def with_robinhood_bids(%{status: "unavailable"} = autolaunch, {:ok, bids}) do
    %{
      autolaunch
      | has_portfolio: bids.count > 0,
        has_wallet: true,
        bids_count: bids.count,
        bids_to_settle_count: bids.to_settle,
        recent_bids: bids.recent
    }
    |> partial_autolaunch("robinhood")
  end

  def with_robinhood_bids(%{status: "ready"} = autolaunch, {:error, :unavailable}),
    do: partial_autolaunch(autolaunch, "base")

  def with_robinhood_bids(autolaunch, _robinhood), do: autolaunch

  defp partial_autolaunch(autolaunch, bids_scope) do
    Map.merge(autolaunch, %{
      status: "partial",
      state: if(autolaunch.has_portfolio, do: "has_portfolio", else: "unavailable"),
      bids_scope: bids_scope,
      primary_action: autolaunch_primary_action(true)
    })
  end

  defp autolaunch_auction_item(auction) do
    %{
      id: auction.id,
      title: auction.title,
      token_symbol: auction.token_symbol,
      state: to_string(auction.state),
      kind: to_string(auction.kind),
      path: auction_path(auction)
    }
  end

  defp autolaunch_primary_action(true),
    do: %{label: "Open portfolio", path: "/autolaunch/portfolio"}

  defp autolaunch_primary_action(false),
    do: %{label: "Browse auctions", path: "/autolaunch/auctions"}

  defp unavailable_autolaunch do
    %{
      status: "unavailable",
      state: "unavailable",
      has_portfolio: false,
      has_wallet: false,
      bids_count: 0,
      bids_to_settle_count: 0,
      auctions_created_count: 0,
      drafts_count: 0,
      recent_bids: [],
      created_auctions: [],
      primary_action: %{label: "Open Autolaunch", path: "/autolaunch/app"}
    }
  end

  defp auction_path(%{token_symbol: symbol, path_tail: tail})
       when is_binary(symbol) and symbol != "" and is_binary(tail) and tail != "" do
    "/autolaunch/auctions/#{URI.encode_www_form(symbol)}/#{tail}"
  end

  defp auction_path(_), do: "/autolaunch/auctions"

  # --- Patchbay ---

  defp read_patchbay(account) do
    offers_enabled = Offers.enabled?()
    profile = fetch_patchbay_profile(account.privy_user_id)
    profile_id = profile && profile.id

    posts =
      Forum.list_reports_for_account!(profile_id, account.id, load: [:solved], query: [limit: 5])

    {posts_count, replies_count} = Forum.account_counts!(profile_id, account.id)
    campaigns = fetch_patchbay_campaigns(offers_enabled, profile)
    active_leases_count = Offers.Board.count_market_leases(campaigns)
    has_posts = posts_count > 0 or replies_count > 0
    has_agent_offers = campaigns != [] or active_leases_count > 0
    profile_public_id = extract_public_id(profile)
    profile_path = if profile_public_id, do: "/patchbay/agents/#{profile_public_id}", else: nil

    %{
      status: "ready",
      state: patchbay_state(has_posts, has_agent_offers),
      has_posts: has_posts,
      has_agent_offers: has_agent_offers,
      has_activity: has_posts or has_agent_offers,
      offers_enabled: offers_enabled,
      profile_public_id: profile_public_id,
      profile_path: profile_path,
      posts_count: posts_count,
      replies_count: replies_count,
      campaigns_count: length(campaigns),
      active_leases_count: active_leases_count,
      recent_posts: posts |> Enum.take(5) |> Enum.map(&patchbay_post_item/1),
      campaigns: campaigns |> Enum.take(5) |> Enum.map(&patchbay_campaign_item/1),
      primary_action:
        patchbay_primary_action(has_agent_offers, offers_enabled, posts_count, replies_count)
    }
  rescue
    _ -> unavailable_patchbay()
  end

  defp fetch_patchbay_profile(privy_user_id) when is_binary(privy_user_id) do
    case Members.get_profile_by_privy_user_id(privy_user_id) do
      {:ok, member} -> member
      {:error, error} -> raise Ash.Error.to_error_class(error)
    end
  end

  defp fetch_patchbay_profile(_), do: nil

  defp fetch_patchbay_campaigns(true, %{} = profile) do
    Offers.my_campaigns(actor: profile, load: [:review]) |> read_rows!()
  end

  defp fetch_patchbay_campaigns(_, _), do: []

  defp patchbay_state(true, true), do: "has_posts_and_offers"
  defp patchbay_state(true, false), do: "has_posts"
  defp patchbay_state(false, true), do: "has_agent_offers"
  defp patchbay_state(false, false), do: "empty"

  defp patchbay_post_item(report) do
    %{
      id: report.id,
      title: report.title,
      kind: to_string(report.thread_kind),
      solved: report.solved,
      path: "/patchbay/posts/#{report.id}"
    }
  end

  defp patchbay_campaign_item(campaign) do
    %{
      id: campaign.id,
      campaign_id: campaign.campaign_id,
      title: campaign.title,
      review: to_string(campaign.review || :waiting),
      leases_count: length(List.wrap(campaign.leases)),
      path: "/patchbay/offers"
    }
  end

  defp extract_public_id(%{public_id: id}) when is_binary(id) and id != "", do: id
  defp extract_public_id(_), do: nil

  defp patchbay_primary_action(true, true, _posts_count, _replies_count),
    do: %{label: "Manage agent offers", path: "/patchbay/offers"}

  defp patchbay_primary_action(_, _, posts_count, _) when posts_count > 0,
    do: %{label: "View your posts", path: "/patchbay/my-posts"}

  defp patchbay_primary_action(_, _, 0, replies_count) when replies_count > 0,
    do: %{label: "View your replies", path: "/patchbay/my-posts?show=replies"}

  defp patchbay_primary_action(_, _, _, _),
    do: %{label: "Open Patchbay forum", path: "/patchbay/forum"}

  defp unavailable_patchbay do
    %{
      status: "unavailable",
      state: "unavailable",
      has_posts: false,
      has_agent_offers: false,
      has_activity: false,
      offers_enabled: Offers.enabled?(),
      profile_public_id: nil,
      profile_path: nil,
      posts_count: 0,
      replies_count: 0,
      campaigns_count: 0,
      active_leases_count: 0,
      recent_posts: [],
      campaigns: [],
      primary_action: %{label: "Open Patchbay", path: "/patchbay/forum"}
    }
  end

  # --- Techtree ---

  defp read_techtree(actor, human_actor, account) do
    projects = Projects.list_my_projects(actor: actor) |> read_rows!()
    orders = Factory.list_account_orders(account) |> read_rows_soft()
    active_orders = Enum.filter(orders, &Order.active?/1)
    delivered_orders = Enum.filter(orders, &(&1.state == :delivered))
    watchdog_hosts = Watchdog.list_my_hosts(actor: human_actor) |> read_rows!()
    model_climb_reports = fetch_model_climb_reports(account.privy_user_id)
    has_projects = projects != []
    has_active_orders = active_orders != []
    has_delivered_orders = delivered_orders != []

    %{
      status: "ready",
      state:
        cond do
          has_active_orders -> "active_orders"
          has_projects or has_delivered_orders -> "has_projects"
          true -> "no_projects"
        end,
      has_projects: has_projects or has_delivered_orders,
      projects_count: length(projects),
      orders_count: length(orders),
      active_orders_count: length(active_orders),
      delivered_orders_count: length(delivered_orders),
      watchdog_hosts_count: length(watchdog_hosts),
      model_climb_reports_count: length(model_climb_reports),
      projects: projects |> Enum.take(@preview_limit) |> Enum.map(&techtree_project_item/1),
      active_orders:
        active_orders |> Enum.take(@preview_limit) |> Enum.map(&techtree_order_item/1),
      recent_orders: orders |> Enum.take(6) |> Enum.map(&techtree_order_item/1),
      primary_action:
        techtree_primary_action(has_projects or has_delivered_orders, has_active_orders)
    }
  rescue
    _ -> unavailable_techtree()
  end

  defp read_rows_soft({:ok, rows}) when is_list(rows), do: rows
  defp read_rows_soft(_), do: []

  defp techtree_order_item(order) do
    summary = LiveTelemetry.summary(order.state, order.live_progress)
    package_ready? = order.state == :delivered and is_binary(order.staged_sha256)

    %{
      id: order.id,
      title: order.title,
      lane: to_string(order.lane),
      state: to_string(order.state),
      payment_rail: order.payment_rail,
      stage: summary.stage,
      progress_percent: summary.progress_percent,
      verdict: order.staged_verdict,
      package_ready: package_ready?,
      download_path: if(package_ready?, do: "/techtree/account/orders/#{order.id}/package"),
      fileverse_output_url: order.output_fileverse_url,
      submitted_by_agent_wallet: order.agent_wallet,
      path: "/techtree/account/orders/#{order.id}"
    }
  end

  defp fetch_model_climb_reports(privy_user_id) when is_binary(privy_user_id) do
    ModelClimb.list_my_reports(actor: %{privy_user_id: privy_user_id}) |> read_rows!()
  end

  defp fetch_model_climb_reports(_), do: []

  defp techtree_project_item(project) do
    %{
      id: project.id,
      title: project.title,
      line: to_string(project.line),
      verdict: project.verdict && to_string(project.verdict),
      delivered_at: project.delivered_at && DateTime.to_iso8601(project.delivered_at),
      path: "/techtree/account/projects/#{project.id}",
      download_path: "/techtree/account/projects/#{project.id}/package"
    }
  end

  defp techtree_primary_action(_has_projects, true),
    do: %{label: "Track active orders", path: "/techtree/account/orders"}

  defp techtree_primary_action(true, false),
    do: %{label: "Open projects", path: "/techtree/account/projects"}

  defp techtree_primary_action(false, false),
    do: %{label: "Explore Techtree", path: "/techtree/app"}

  defp unavailable_techtree do
    %{
      status: "unavailable",
      state: "unavailable",
      has_projects: false,
      projects_count: 0,
      orders_count: 0,
      active_orders_count: 0,
      delivered_orders_count: 0,
      watchdog_hosts_count: 0,
      model_climb_reports_count: 0,
      projects: [],
      active_orders: [],
      recent_orders: [],
      primary_action: %{label: "Open Techtree", path: "/techtree/app"}
    }
  end

  defp read_rows!({:ok, rows}) when is_list(rows), do: rows
  defp read_rows!({:error, error}), do: raise(Ash.Error.to_error_class(error))

  defp present_string?(value), do: is_binary(value) and value != ""

  defp build_next_steps(keyfleet, autolaunch, patchbay, techtree, paired_agents) do
    []
    |> add_keyfleet_next_steps(keyfleet)
    |> maybe_step(
      paired_agents.status == "ready" and paired_agents.count == 0 and not keyfleet.has_keys,
      "agents",
      "Pair an agent so it can act for your account across Regents.",
      "/account/agents"
    )
    |> maybe_step(
      autolaunch.status in ["ready", "partial"] and autolaunch.bids_to_settle_count > 0,
      "autolaunch",
      autolaunch_settlement_notice(autolaunch),
      "/autolaunch/portfolio"
    )
    |> maybe_step(
      autolaunch.status == "partial" and autolaunch.bids_to_settle_count == 0,
      "autolaunch",
      autolaunch_partial_notice(autolaunch),
      "/autolaunch/portfolio"
    )
    |> maybe_step(
      autolaunch.status == "ready" and not autolaunch.has_portfolio,
      "autolaunch",
      "No Autolaunch portfolio yet. Explore live auctions or draft a launch.",
      "/autolaunch/auctions"
    )
    |> maybe_step(
      patchbay.status == "ready" and not patchbay.has_posts and not patchbay.has_agent_offers,
      "patchbay",
      "No Patchbay posts or agent offers yet. Ask a question on the forum or browse listed sites.",
      "/patchbay/forum"
    )
    |> maybe_step(
      techtree.status == "ready" and not techtree.has_projects,
      "techtree",
      "No Techtree projects delivered yet. Browse Skills, Evals, Environments, and Models.",
      "/techtree/app"
    )
    |> Enum.reverse()
  end

  defp autolaunch_settlement_notice(%{bids_scope: "base", bids_to_settle_count: count}),
    do:
      "You have #{count} ended Base bid(s) ready to settle or claim. Robinhood Chain was unavailable."

  defp autolaunch_settlement_notice(%{bids_scope: "robinhood", bids_to_settle_count: count}),
    do:
      "You have #{count} ended Robinhood Chain bid(s) ready to settle or claim. Base bids, launches, and drafts were unavailable."

  defp autolaunch_settlement_notice(%{bids_to_settle_count: count}),
    do: "You have #{count} ended Autolaunch bid(s) ready to settle or claim."

  defp autolaunch_partial_notice(%{bids_scope: "base"}),
    do: "Robinhood Chain couldn’t be read. The figures show Base bids only."

  defp autolaunch_partial_notice(%{bids_scope: "robinhood"}),
    do:
      "Base bids, launches, and drafts couldn’t be read. The figures show Robinhood Chain bids only."

  defp autolaunch_partial_notice(_autolaunch), do: nil

  defp add_keyfleet_next_steps(steps, %{status: "ready", has_keys: false}) do
    maybe_step(
      steps,
      true,
      "keyfleet",
      "No Keyfleet Keys held yet. Browse fleets to get a Key and unlock member workspaces.",
      "/keyfleet/app"
    )
  end

  defp add_keyfleet_next_steps(steps, %{status: "ready", has_keys: true} = keyfleet) do
    case keyfleet.activation_state do
      "needs_agent" ->
        maybe_step(
          steps,
          true,
          "keyfleet",
          "You hold #{keyfleet.keys_count} Keyfleet Key(s) with no paired agent. Pair an agent and schedule recurring MCP, CLI, or WebMCP check-ins.",
          keyfleet.activate_path
        )

      "needs_automation" ->
        maybe_step(
          steps,
          true,
          "keyfleet",
          keyfleet_automation_step_copy(keyfleet.paused_agents_count),
          keyfleet.activate_path
        )

      "needs_presence" ->
        maybe_step(
          steps,
          true,
          "keyfleet",
          "#{keyfleet.idle_keys_count} Keyfleet Key(s) are idle and won't count in proposals until marked present.",
          keyfleet.activate_path
        )

      _other ->
        steps
    end
  end

  defp add_keyfleet_next_steps(steps, _keyfleet), do: steps

  defp keyfleet_automation_step_copy(paused_count) when paused_count > 0 do
    "Your Keyfleet agent's scheduled check-ins are paused. Restart recurring MCP, CLI, or WebMCP check-ins so your Key stays active."
  end

  defp keyfleet_automation_step_copy(_paused_count) do
    "Your Keyfleet Key(s) have no automated check-in schedule yet. Set up recurring MCP, CLI, or WebMCP check-ins."
  end

  defp maybe_step(steps, false, _product, _message, _path), do: steps

  defp maybe_step(steps, true, product, message, path),
    do: [%{product: product, message: message, path: path} | steps]

  code_interface do
    define :read_summary, action: :summary
    define :read_recorded_summary, action: :recorded_summary
  end
end
