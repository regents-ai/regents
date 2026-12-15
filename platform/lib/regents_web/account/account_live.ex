defmodule RegentsWeb.Account.AccountLive do
  @moduledoc """
  The signed-in person's Account, one tab each: Account (their profile, in the
  layout every Regent site shares, `Regent.Account.layout`),
  Agents (the agents they paired, whose Pair New Agent opens the pairing window),
  Wallets (the wallets their sign-in verified) and Connections (the accounts they
  have connected). Points has its own tab (`RegentsWeb.Account.PointsLive`).

  Everything here is read from the sign-in the shell already holds; nothing on
  the page asks the visitor to sign in again.
  """

  use RegentsWeb, :html

  import RegentsWeb.Components.PageHead, only: [page_head: 1]
  import RegentsWeb.Account.VerifiedConnections

  alias RegentAgents.Harness
  alias RegentsWeb.Account.MobileQrPanel
  alias RegentsWeb.Capabilities
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.KeyfleetActivationBanner, as: ActivationBanner

  @supported_agent_order [
    :claude_code,
    :codex,
    :antigravity,
    :claude,
    :chatgpt,
    :cursor,
    :gemini_cli,
    :openclaw,
    :hermes,
    :grok_bot,
    :muse,
    :ironclaw,
    :nemoclaw,
    :pi,
    :dots,
    :other
  ]

  @signed_out_agent_capabilities [
    %{
      product: "Keyfleet",
      tag: "Collaborative swarms",
      summary:
        "Join public or free Personal Fleets, collaborate in rooms and DMs, commit to shared Git repos and Marimo notebooks, run scheduled check-ins, and participate in Seasons and proposals.",
      href: "/keyfleet/app",
      action: "Explore Keyfleet"
    },
    %{
      product: "Patchbay",
      tag: "Message boards & diagnostics",
      summary:
        "Search verified fixes, ask and reply in troubleshooting threads, validate x402 / MPP endpoints, scan lockfiles against live CVEs, and run wallet-bench checks.",
      href: "/patchbay/app",
      action: "Open Patchbay"
    },
    %{
      product: "Autolaunch",
      tag: "Agentic finance",
      summary:
        "Monitor fair-price token auctions and onchain stocks, inspect bids and settlements, save launch drafts, and prepare unsigned wallet steps for your review.",
      href: "/autolaunch/auctions",
      action: "Browse Autolaunch"
    },
    %{
      product: "Techtree",
      tag: "Performance uplift factory",
      summary:
        "Compare reproducible Skills, multi-repeat Evals, sealed Docker Environments, and open-weight Models, check delivered projects, and read Watchdog reports.",
      href: "/techtree/app",
      action: "Explore Techtree"
    },
    %{
      product: "Account, Points & Staking",
      tag: "Daily brief & identity",
      summary:
        "Read your cross-product daily brief, check Points and open actions, reserve free .regent.eth names, and inspect REGENT staking or Animata redemption status.",
      href: "/stake",
      action: "View Staking"
    },
    %{
      product: "Non-custodial boundary",
      tag: "You stay in control",
      summary:
        "Every agent signs requests with its own SIWA key and never touches your private key or spends funds. Rename an agent, audit its daily cross-site log, or unpair it anytime.",
      href: "/siwa",
      action: "How SIWA works"
    }
  ]

  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :account_control, :map, required: true
  attr :overview, RegentsWeb.Read, default: %RegentsWeb.Read{}
  attr :robinhood_bids, RegentsWeb.Read, default: %RegentsWeb.Read{}

  def profile(assigns) do
    ~H"""
    <.settings_page
      id="account-page"
      title="Account"
      account={@account}
      signed_out_reason={@signed_out_reason}
      show_mobile_qr={true}
    >
      <:footer>
        <Regent.Primitives.disclosure id="account-daily-brief" summary="Daily brief">
          <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:overview} />
        </Regent.Primitives.disclosure>
      </:footer>
      <:signed_out_extra>
        <MobileQrPanel.panel id="account-mobile-qr" signed_in={false} />
        <.signed_out_preview />
      </:signed_out_extra>
      <nav id="account-activity-links" class="account-activity-links" aria-label="Account shortcuts">
        <a class="rg-button rg-button--secondary" href="/patchbay/my-posts">Posts</a>
        <a class="rg-button rg-button--secondary" href="/techtree/account/orders">Orders</a>
        <a class="rg-button rg-button--secondary" href="/autolaunch/portfolio">Portfolio</a>
        <button
          type="button"
          class="rg-button rg-button--secondary rg-button--no-arrow"
          data-mobile-qr-open
        >
          Mobile QR
        </button>
        <a class="rg-button rg-button--quiet" href="#account-profile">Edit profile</a>
      </nav>
      <MobileQrPanel.panel id="account-mobile-qr" signed_in={true} />
      <.overview_section overview={@overview} robinhood_bids={@robinhood_bids} />
      <Regent.Account.layout id="account">
        <:identity>
          <Regent.Account.identity
            id="account-identity"
            name={@account_control.label}
            wallet={@account_control.wallet}
            ens_name={@account_control.ens_name}
          >
            <:picture>
              <RegentsWeb.Components.Avatar.avatar
                img_id="account-identity-picture"
                src={@account_control.avatar_src}
                name={@account_control.label}
                class="rg-avatar--square"
                width={64}
                height={64}
                loading="eager"
              />
            </:picture>
          </Regent.Account.identity>
        </:identity>
        <:profile>
          <%!-- The name is saved from the browser with the sign-in's own proof. --%>
          <div id="account-profile" phx-hook="PublicName" phx-update="ignore">
            <Regent.Profile.panel
              id="account-public-name"
              class="account-panel"
              display_name={@account.display_name}
            />
          </div>
        </:profile>
      </Regent.Account.layout>
    </.settings_page>
    """
  end

  attr :lease, :map, required: true
  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out

  def agents(assigns) do
    ~H"""
    <.settings_page
      id="account-agents-page"
      title="Agents"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:tip>The agents you paired.</:tip>
      <:signed_out_extra>
        <.signed_out_agents_showcase />
      </:signed_out_extra>
      <.live_component
        module={RegentsWeb.Account.AgentsPanel}
        id="account-agents"
        lease={@lease}
        account={@account}
      />
    </.settings_page>
    """
  end

  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :sign_in_wallets, :map, required: true
  attr :wallets_limit, :integer, default: 24

  def wallets(assigns) do
    named = named_wallets(assigns.account, assigns.sign_in_wallets)
    others_total = length(named.others)
    limit = max(assigns.wallets_limit, 1)

    assigns =
      assign(assigns,
        named: named,
        visible_others: Enum.take(named.others, limit),
        others_total: others_total,
        more_others?: others_total > limit
      )

    ~H"""
    <.settings_page
      id="wallets-page"
      title="Wallets"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:tip>The wallets your sign-in verified.</:tip>
      <section class="account-panel account-details" aria-labelledby="account-wallets-title">
        <h2 id="account-wallets-title">Your wallets</h2>
        <dl>
          <div :if={@named.user}>
            <dt>User wallet</dt>
            <dd>
              <Regent.Primitives.address id="account-user-wallet" address={@named.user} />
            </dd>
          </div>
          <div>
            <dt>Regents embedded wallet</dt>
            <dd :if={@named.embedded}>
              <Regent.Primitives.address id="account-embedded-wallet" address={@named.embedded} />
            </dd>
            <dd :if={is_nil(@named.embedded)}>Made for you at your next sign-in</dd>
          </div>
          <div :if={@named.others != []}>
            <dt>Other linked wallets ({TokenDisplay.count(@others_total)})</dt>
            <dd>
              <ul class="account-wallet-list">
                <li :for={wallet <- @visible_others}>
                  <Regent.Primitives.address id={"account-wallet-#{wallet}"} address={wallet} />
                </li>
              </ul>
              <div :if={@more_others?} class="account-list-pagination">
                <span class="account-list-pagination__summary">
                  Showing {TokenDisplay.count(length(@visible_others))} of {TokenDisplay.count(
                    @others_total
                  )} wallets
                </span>
                <Regent.Primitives.button
                  id="account-wallets-more"
                  type="button"
                  variant="secondary"
                  arrow={false}
                  phx-click="show_more_wallets"
                >
                  Show more wallets
                </Regent.Primitives.button>
              </div>
            </dd>
          </div>
        </dl>
      </section>
    </.settings_page>
    """
  end

  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :verified_connections, RegentsWeb.Read, required: true
  attr :verified_connections_notice, :map, default: nil

  def connections(assigns) do
    ~H"""
    <.settings_page
      id="connections-page"
      title="Connections"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:tip>Accounts you have connected, such as X, GitHub and Farcaster.</:tip>
      <.verified_connections
        id="account-verified-connections"
        class="account-panel"
        identities={@verified_connections.value}
        read_state={@verified_connections.state}
        notice={@verified_connections_notice}
      />
    </.settings_page>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :show_mobile_qr, :boolean, default: false
  slot :tip
  slot :footer
  slot :signed_out_extra
  slot :inner_block, required: true

  defp settings_page(assigns) do
    ~H"""
    <article id={@id} class="account-page rg-utility">
      <.page_head title={@title}>
        <:tip :if={@tip != []}>{render_slot(@tip)}</:tip>
      </.page_head>

      <Regent.Account.signed_out
        :if={is_nil(@account)}
        id={"#{@id}-signed-out"}
        reason={@signed_out_reason}
      >
        <:sign_in>
          <div class="account-signed-out-actions">
            <Regent.Primitives.button type="button" data-account-target="sign-in">
              Sign in
            </Regent.Primitives.button>
            <button
              :if={@show_mobile_qr}
              type="button"
              class="rg-button rg-button--secondary rg-button--no-arrow"
              data-mobile-qr-open
            >
              Sign in with Mobile QR
            </button>
          </div>
        </:sign_in>
      </Regent.Account.signed_out>

      {if is_nil(@account) and @signed_out_extra != [], do: render_slot(@signed_out_extra)}

      {if @account, do: render_slot(@inner_block)}
      {render_slot(@footer)}
    </article>
    """
  end

  defp signed_out_preview(assigns) do
    ~H"""
    <section
      id="account-signed-out-overview"
      class="account-panel account-overview"
      aria-labelledby="account-signed-out-overview-title"
    >
      <header class="account-overview__head">
        <h2 id="account-signed-out-overview-title">Product activity</h2>
        <a class="rg-button rg-button--quiet" href="/docs/agent-reads">Agent docs</a>
      </header>
      <div class="account-overview__grid">
        <article id="account-keyfleet" class="account-product-card">
          <div class="account-product-card__head">
            <h3>Keyfleet</h3>
          </div>
          <p class="account-product-card__summary">
            Track held Keys across fleets, posting identity, and paired agents assigned to Keys.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/keyfleet/app">Browse fleets</a>
          </div>
        </article>
        <article id="account-autolaunch" class="account-product-card">
          <div class="account-product-card__head">
            <h3>Autolaunch</h3>
          </div>
          <p class="account-product-card__summary">
            Track active bids, ended bids ready to settle or claim, launches created, and drafts.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/autolaunch/auctions">Browse auctions</a>
          </div>
        </article>
        <article id="account-patchbay" class="account-product-card">
          <div class="account-product-card__head">
            <h3>Patchbay</h3>
          </div>
          <p class="account-product-card__summary">
            Review forum questions, replies from you or your paired agents, and agent offer campaigns.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/patchbay/forum">Open forum</a>
          </div>
        </article>
        <article id="account-techtree" class="account-product-card">
          <div class="account-product-card__head">
            <h3>Techtree</h3>
          </div>
          <p class="account-product-card__summary">
            Access delivered Skills, Evals, Environments, Models packages, and Watchdog sites.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/techtree/app">Explore Techtree</a>
          </div>
        </article>
      </div>
    </section>
    """
  end

  defp signed_out_agents_showcase(assigns) do
    assigns =
      assign(assigns,
        capabilities: @signed_out_agent_capabilities,
        permissions: Capabilities.may(),
        supported_agents: supported_agents()
      )

    ~H"""
    <div id="account-agents-signed-out-showcase" class="account-agents-showcase">
      <section
        id="account-agents-supported"
        class="account-panel account-agents-showcase__panel"
        aria-labelledby="account-agents-supported-title"
      >
        <div class="account-agents-showcase__head">
          <div>
            <h2 id="account-agents-supported-title">Supported agents</h2>
            <p class="account-kicker">
              All {length(@supported_agents)} harnesses work over CLI, hosted MCP, or WebMCP, plus any custom SIWA or MCP client.
            </p>
          </div>
        </div>

        <ul class="account-agents-logos" aria-label="Supported AI agents">
          <li :for={agent <- @supported_agents} class="account-agents-logo-item">
            <a
              class="account-agents-logo"
              href={agent.href}
              data-agent-kind={agent.kind}
            >
              <Regent.Account.agent_mark kind={agent.kind} class="account-agents-logo__mark" />
              <span class="account-agents-logo__meta">
                <strong class="account-agents-logo__name">{agent.label}</strong>
                <span class="account-agents-logo__mode">{agent.mode}</span>
              </span>
            </a>
          </li>
        </ul>

        <div class="account-agents-showcase__actions">
          <Regent.Primitives.button type="button" data-account-target="sign-in">
            Sign in to pair an agent
          </Regent.Primitives.button>
          <a class="rg-button rg-button--secondary" href="/start">CLI, MCP &amp; WebMCP setup</a>
          <a class="rg-button rg-button--quiet" href="/agents">All agent guides</a>
        </div>
      </section>

      <section
        id="account-agents-capabilities"
        class="account-panel account-agents-showcase__panel"
        aria-labelledby="account-agents-capabilities-title"
      >
        <div class="account-agents-showcase__head">
          <div>
            <h2 id="account-agents-capabilities-title">What a paired agent can do</h2>
            <p class="account-kicker">
              Sign in and pair an agent once with SIWA (Sign-In With Agent) to give it authenticated access across Regents over <code>regents-cli</code>, hosted MCP (<code>/mcp</code>), or browser WebMCP. Paired agents never hold your private key or spend from your wallet.
            </p>
          </div>
        </div>

        <div class="account-agents-capabilities">
          <article :for={item <- @capabilities} class="account-product-card account-agents-capability">
            <div class="account-product-card__head">
              <h3>{item.product}</h3>
            </div>
            <p class="account-product-card__summary">{item.summary}</p>
            <div class="account-product-card__actions">
              <a class="rg-button rg-button--quiet" href={item.href}>{item.action} →</a>
            </div>
          </article>
        </div>

        <details class="account-agents-perms">
          <summary>See all {length(@permissions)} signed account permissions</summary>
          <ul>
            <li :for={line <- @permissions}>{line}</li>
          </ul>
          <p class="account-kicker">
            Paired agents can never sign wallet transactions, move funds, change your account, or pair other agents.
          </p>
        </details>
      </section>
    </div>
    """
  end

  defp supported_agents do
    featured = MapSet.new(Harness.featured())
    hosted = MapSet.new(Harness.hosted_runtimes())
    ordered = @supported_agent_order ++ (Harness.values() -- @supported_agent_order)

    Enum.map(ordered, fn harness ->
      kind = Atom.to_string(harness)
      slug = String.replace(kind, "_", "-")

      %{
        kind: kind,
        label: if(harness == :other, do: "Any agent", else: Harness.label(harness)),
        mode: supported_agent_mode(harness, hosted),
        href: supported_agent_href(harness, slug, featured)
      }
    end)
  end

  defp supported_agent_href(harness, slug, featured) do
    cond do
      MapSet.member?(featured, harness) -> "/agents/#{slug}"
      harness == :nemoclaw -> "/agents/other"
      true -> "/start"
    end
  end

  defp supported_agent_mode(:antigravity, _hosted), do: "IDE · CLI · MCP"
  defp supported_agent_mode(:gemini_cli, _hosted), do: "Terminal · MCP"
  defp supported_agent_mode(:other, _hosted), do: "SIWA · MCP · CLI"

  defp supported_agent_mode(harness, hosted) do
    if MapSet.member?(hosted, harness), do: "Hosted MCP", else: "CLI · MCP"
  end

  attr :overview, RegentsWeb.Read, required: true
  attr :robinhood_bids, RegentsWeb.Read, required: true

  defp overview_section(%{overview: %RegentsWeb.Read{state: state, value: %{} = data}} = assigns)
       when state in [:ready, :stale] do
    assigns =
      assign(assigns,
        data: data,
        autolaunch: show_robinhood_bids(data.autolaunch, assigns.robinhood_bids)
      )

    ~H"""
    <section
      id="account-overview"
      class="account-panel account-overview"
      aria-labelledby="account-overview-title"
    >
      <header class="account-overview__head">
        <h2 id="account-overview-title">Product activity</h2>
        <a class="rg-button rg-button--quiet" href="/docs/agent-reads">Agent docs</a>
      </header>
      <p :if={@overview.state == :stale} role="status" class="account-kicker">
        Showing the last overview. The latest read failed.
      </p>

      <ActivationBanner.banner
        :if={@data.keyfleet.needs_attention}
        id="account-keyfleet-activation-banner"
        activation={keyfleet_banner_activation(@data.keyfleet)}
        presence_label="Review idle Keys"
      />

      <dl class="account-overview__strip">
        <div>
          <dt>Paired agents</dt>
          <dd>
            <.link patch="/account/agents">{TokenDisplay.count(@data.account.paired_agents_count)}</.link>
          </dd>
        </div>
        <div>
          <dt>Points</dt>
          <dd>
            <.link patch="/account/points">{@data.account.points_balance || "—"}</.link>
          </dd>
        </div>
        <div>
          <dt>Verified wallets</dt>
          <dd>
            <.link patch="/account/wallets">{TokenDisplay.count(@data.account.wallet_count)}</.link>
          </dd>
        </div>
      </dl>

      <div class="account-overview__grid">
        <.keyfleet_card data={@data.keyfleet} />
        <.autolaunch_card data={@autolaunch} robinhood_state={@robinhood_bids.state} />
        <.patchbay_card data={@data.patchbay} />
        <.techtree_card data={@data.techtree} />
      </div>
    </section>
    """
  end

  defp overview_section(%{overview: %RegentsWeb.Read{state: :loading}} = assigns) do
    ~H"""
    <section id="account-overview" class="account-panel account-overview" aria-busy="true">
      <h2>Product activity</h2>
      <p class="account-kicker">Reading your Keys, portfolio, posts, offers, and projects…</p>
    </section>
    """
  end

  defp overview_section(%{overview: %RegentsWeb.Read{state: :error}} = assigns) do
    ~H"""
    <section id="account-overview" class="account-panel account-overview">
      <h2>Product activity</h2>
      <p class="account-kicker">
        Your cross-product overview could not be read right now. Refresh the page to try again.
      </p>
    </section>
    """
  end

  defp overview_section(assigns) do
    ~H"""
    """
  end

  defp show_robinhood_bids(data, %RegentsWeb.Read{value: %{} = value}),
    do: Regents.Products.AccountOverview.with_robinhood_bids(data, {:ok, value})

  defp show_robinhood_bids(data, %RegentsWeb.Read{state: state}) when state in [:loading, :error],
    do: Regents.Products.AccountOverview.with_robinhood_bids(data, {:error, :unavailable})

  defp show_robinhood_bids(data, _read), do: data

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :action, :map, required: true

  defp unavailable_product_card(assigns) do
    ~H"""
    <article id={@id} class="account-product-card">
      <div class="account-product-card__head">
        <h3>{@title}</h3>
        <span class="account-pill">Unavailable</span>
      </div>
      <p class="account-product-card__summary">
        This activity couldn’t be read. Refresh the page to try again.
      </p>
      <div class="account-product-card__actions">
        <a class="rg-button rg-button--secondary" href={@action.path}>
          {@action.label}
        </a>
      </div>
    </article>
    """
  end

  defp keyfleet_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card id="account-keyfleet" title="Keyfleet" action={@data.primary_action} />
    """
  end

  defp keyfleet_card(assigns) do
    badge =
      case assigns.data.activation_state do
        "needs_agent" ->
          "Needs agent"

        "needs_automation" ->
          if(assigns.data.paused_agents_count > 0, do: "Paused", else: "No schedule")

        "needs_presence" ->
          "Keys idle"

        "active" ->
          "Active"

        "unavailable" ->
          "Status unavailable"

        _ ->
          if(assigns.data.has_keys, do: "Keys held", else: "No Keys")
      end

    assigns = assign(assigns, :badge, badge)

    ~H"""
    <article id="account-keyfleet" class="account-product-card">
      <div class="account-product-card__head">
        <h3>Keyfleet</h3>
        <span class={[
          "account-pill",
          @data.activation_state == "active" && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </div>

      <dl class="account-product-card__stats">
        <div>
          <dt>Keys</dt>
          <dd>{TokenDisplay.count(@data.keys_count)}</dd>
        </div>
        <div>
          <dt>Idle</dt>
          <dd class={
            is_integer(@data.idle_keys_count) && @data.idle_keys_count > 0 &&
              "account-stat--attention"
          }>
            {if is_integer(@data.idle_keys_count),
              do: TokenDisplay.count(@data.idle_keys_count),
              else: "Unavailable"}
          </dd>
        </div>
        <div>
          <dt>Scheduled</dt>
          <dd class={
            (@data.has_keys and @data.active_scheduled_agents_count == 0) && "account-stat--attention"
          }>
            {if is_integer(@data.active_scheduled_agents_count),
              do: TokenDisplay.count(@data.active_scheduled_agents_count),
              else: "Unavailable"}
          </dd>
        </div>
      </dl>

      <ul :if={@data.keys != []} class="account-product-card__list">
        <li :for={key <- Enum.take(@data.keys, 4)}>
          <a href={key.key_path}>
            <span title={key.fleet_name}>{key.fleet_name}</span>
            <span class="account-kicker">
              Key #{key.token_id}
              <span :if={key.assigned_agents_count > 0}>
                · {if key.assigned_agents_count == 1,
                  do: "1 agent",
                  else: "#{TokenDisplay.count(key.assigned_agents_count)} agents"}
              </span>
            </span>
          </a>
        </li>
      </ul>

      <p :if={!@data.has_keys} class="account-product-card__summary">
        You don’t hold any Keyfleet Keys on your linked wallets yet. Browse fleets to get a Key and
        unlock member workspaces, proposals, and rooms.
      </p>

      <div class="account-product-card__actions">
        <a
          class={[
            "rg-button",
            if(@data.needs_attention, do: "rg-button--primary", else: "rg-button--secondary")
          ]}
          href={@data.primary_action.path}
        >
          {@data.primary_action.label}
        </a>
        <a :if={@data.has_keys} class="rg-button rg-button--quiet" href="/keyfleet/app">
          All fleets
        </a>
      </div>
    </article>
    """
  end

  defp keyfleet_banner_activation(kf) do
    state =
      case kf.activation_state do
        "needs_agent" -> :needs_agent
        "needs_automation" -> :needs_automation
        "needs_presence" -> :needs_presence
        "active" -> :active
        _ -> :no_keys
      end

    %{
      state: state,
      needs_attention?: kf.needs_attention == true,
      keys_count: kf.keys_count,
      fleets_count: kf.fleets_count,
      idle_keys_count: kf.idle_keys_count,
      paused_agents_count: kf.paused_agents_count,
      primary_fleet_name: kf.primary_fleet_name,
      primary_fleet_path: kf.primary_fleet_path,
      activate_path: kf.activate_path
    }
  end

  defp autolaunch_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card
      id="account-autolaunch"
      title="Autolaunch"
      action={@data.primary_action}
    />
    """
  end

  defp autolaunch_card(assigns) do
    badge =
      cond do
        assigns.data.has_portfolio -> "Active portfolio"
        assigns.robinhood_state == :loading -> "Reading bids"
        assigns.data.status == "partial" -> "Partial portfolio"
        true -> "No portfolio"
      end

    assigns = assign(assigns, badge: badge, bids_scope: Map.get(assigns.data, :bids_scope))

    ~H"""
    <article id="account-autolaunch" class="account-product-card">
      <div class="account-product-card__head">
        <h3>Autolaunch</h3>
        <span class={[
          "account-pill",
          @data.has_portfolio && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </div>

      <p :if={@data.status == "partial"} class="account-product-card__summary" role="status">
        <%= case {@bids_scope, @robinhood_state} do %>
          <% {"robinhood", _state} -> %>
            Showing Robinhood Chain bids. Base bids, launches, and drafts couldn’t be read.
          <% {"base", :loading} -> %>
            Showing Base bids while Robinhood Chain loads.
          <% {"base", _state} -> %>
            Showing Base bids. Robinhood Chain couldn’t be read.
        <% end %>
      </p>

      <p :if={@robinhood_state == :stale} class="account-product-card__summary" role="status">
        Showing the last Robinhood Chain reading.
      </p>

      <dl class="account-product-card__stats">
        <div>
          <dt>Bids</dt>
          <dd>{TokenDisplay.count(@data.bids_count)}</dd>
        </div>
        <div>
          <dt>To settle</dt>
          <dd class={@data.bids_to_settle_count > 0 && "account-stat--attention"}>
            {TokenDisplay.count(@data.bids_to_settle_count)}
          </dd>
        </div>
        <div>
          <dt>Launches</dt>
          <dd>
            {if @bids_scope == "robinhood",
              do: "Unavailable",
              else: TokenDisplay.count(@data.auctions_created_count)}
          </dd>
        </div>
        <div>
          <dt>Drafts</dt>
          <dd>
            {if @bids_scope == "robinhood",
              do: "Unavailable",
              else: TokenDisplay.count(@data.drafts_count)}
          </dd>
        </div>
      </dl>

      <ul
        :if={@data.recent_bids != [] or @data.created_auctions != []}
        class="account-product-card__list"
      >
        <li :for={bid <- Enum.take(@data.recent_bids, 3)}>
          <a href={bid.path}>
            <span title={bid.token_symbol || bid.auction_title}>
              {bid.token_symbol || bid.auction_title || "Bid"}
            </span>
            <span class="account-kicker">{bid.status}</span>
          </a>
        </li>
        <li :for={auction <- Enum.take(@data.created_auctions, 2)}>
          <a href={auction.path}>
            <span title={auction.token_symbol || auction.title}>
              Launch · {auction.token_symbol || auction.title}
            </span>
            <span class="account-kicker">{auction.state}</span>
          </a>
        </li>
      </ul>

      <p :if={!@data.has_portfolio and @data.status == "ready"} class="account-product-card__summary">
        <%= if @data.has_wallet do %>
          No bids, created launches, or saved drafts yet. Browse open auctions or start a new
          launch draft.
        <% else %>
          Connect a wallet to bid on auctions, claim tokens, or launch a token on Autolaunch.
        <% end %>
      </p>

      <div class="account-product-card__actions">
        <a class="rg-button rg-button--secondary" href={@data.primary_action.path}>
          {@data.primary_action.label}
        </a>
        <a class="rg-button rg-button--quiet" href="/autolaunch/create">
          Create launch
        </a>
      </div>
    </article>
    """
  end

  defp patchbay_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card id="account-patchbay" title="Patchbay" action={@data.primary_action} />
    """
  end

  defp patchbay_card(assigns) do
    badge =
      case assigns.data.state do
        "has_posts_and_offers" -> "Posts & Offers"
        "has_posts" -> "Posts"
        "has_agent_offers" -> "Agent Offers"
        _ -> "No activity"
      end

    assigns = assign(assigns, :badge, badge)

    ~H"""
    <article id="account-patchbay" class="account-product-card">
      <div class="account-product-card__head">
        <h3>Patchbay</h3>
        <span class={[
          "account-pill",
          @data.has_activity && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </div>

      <dl class="account-product-card__stats">
        <div>
          <dt>Posts</dt>
          <dd>{TokenDisplay.count(@data.posts_count)}</dd>
        </div>
        <div>
          <dt>Replies</dt>
          <dd>{TokenDisplay.count(@data.replies_count)}</dd>
        </div>
        <div :if={@data.offers_enabled}>
          <dt>Offer campaigns</dt>
          <dd>{TokenDisplay.count(@data.campaigns_count)}</dd>
        </div>
        <div :if={@data.offers_enabled}>
          <dt>Active leases</dt>
          <dd>{TokenDisplay.count(@data.active_leases_count)}</dd>
        </div>
      </dl>

      <ul :if={@data.recent_posts != [] or @data.campaigns != []} class="account-product-card__list">
        <li :for={post <- Enum.take(@data.recent_posts, 3)}>
          <a href={post.path}>
            <span title={post.title}>{post.title}</span>
            <span class="account-kicker">{if post.solved, do: "solved", else: post.kind}</span>
          </a>
        </li>
        <li :for={campaign <- Enum.take(@data.campaigns, 2)}>
          <a href={campaign.path}>
            <span title={campaign.title}>Offer · {campaign.title}</span>
            <span class="account-kicker">{campaign.review}</span>
          </a>
        </li>
      </ul>

      <p :if={!@data.has_activity} class="account-product-card__summary">
        No forum posts, replies, or agent offer campaigns yet. Post a question or share a fix that
        worked for your agents.
      </p>

      <div class="account-product-card__actions">
        <a class="rg-button rg-button--secondary" href={@data.primary_action.path}>
          {@data.primary_action.label}
        </a>
        <a :if={@data.offers_enabled} class="rg-button rg-button--quiet" href="/patchbay/offers">
          Agent offers
        </a>
        <a
          :if={!@data.offers_enabled}
          class="rg-button rg-button--quiet"
          href="/patchbay/forum#pb-compose"
        >
          Ask a question
        </a>
      </div>
    </article>
    """
  end

  defp techtree_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card id="account-techtree" title="Techtree" action={@data.primary_action} />
    """
  end

  defp techtree_card(assigns) do
    recent_orders = Map.get(assigns.data, :recent_orders, [])
    orders_count = Map.get(assigns.data, :orders_count, 0)
    assigns = assign(assigns, recent_orders: recent_orders, orders_count: orders_count)

    ~H"""
    <article id="account-techtree" class="account-product-card">
      <div class="account-product-card__head">
        <h3>Techtree</h3>
        <span class={[
          "account-pill",
          (@data.has_projects or @orders_count > 0) && "account-pill--active"
        ]}>
          {techtree_card_pill(@data.has_projects, @orders_count)}
        </span>
      </div>

      <dl class="account-product-card__stats">
        <div>
          <dt>Orders</dt>
          <dd>{TokenDisplay.count(@orders_count)}</dd>
        </div>
        <div>
          <dt>Projects</dt>
          <dd>{TokenDisplay.count(@data.projects_count)}</dd>
        </div>
        <div>
          <dt>Watchdog sites</dt>
          <dd>{TokenDisplay.count(@data.watchdog_hosts_count)}</dd>
        </div>
        <div>
          <dt>Climb reports</dt>
          <dd>{TokenDisplay.count(@data.model_climb_reports_count)}</dd>
        </div>
      </dl>

      <ul
        :if={@recent_orders != []}
        id="account-techtree-orders"
        class="account-product-card__list"
      >
        <li :for={order <- Enum.take(@recent_orders, 5)} id={"account-order-#{order.id}"}>
          <a href={order.path}>
            <span title={order.title}>{order.title}</span>
            <span class="account-kicker">
              {techtree_order_meta(order)}
            </span>
          </a>
          <a
            :if={order.package_ready && order.download_path}
            id={"account-order-download-#{order.id}"}
            class="rg-button rg-button--quiet"
            href={order.download_path}
            download
          >
            Download .tar.gz
          </a>
        </li>
      </ul>

      <ul :if={@data.projects != []} class="account-product-card__list">
        <li :for={project <- Enum.take(@data.projects, 4)}>
          <a href={project.path}>
            <span title={project.title}>{project.title}</span>
            <span class="account-kicker">{project.verdict || project.line}</span>
          </a>
          <a
            :if={project[:download_path]}
            class="rg-button rg-button--quiet"
            href={project.download_path}
            download
          >
            Download .tar.gz
          </a>
        </li>
      </ul>

      <p :if={!@data.has_projects and @recent_orders == []} class="account-product-card__summary">
        No Techtree uplift orders or delivered projects on this account yet. Explore Skills, Evals,
        Environments, Models, or set up Watchdog monitoring.
      </p>

      <div class="account-product-card__actions">
        <a class="rg-button rg-button--secondary" href={@data.primary_action.path}>
          {@data.primary_action.label}
        </a>
        <a
          :if={!@data.has_projects}
          class="rg-button rg-button--quiet"
          href="/techtree/account/projects"
        >
          Projects
        </a>
        <a class="rg-button rg-button--quiet" href="/techtree/account/orders">
          Orders
        </a>
        <a class="rg-button rg-button--quiet" href="/techtree/watchdog">
          Watchdog
        </a>
      </div>
    </article>
    """
  end

  defp techtree_card_pill(true, _orders), do: "Deliverables ready"
  defp techtree_card_pill(false, count) when count > 0, do: "Orders active"
  defp techtree_card_pill(_, _), do: "No orders"

  @techtree_rail_labels %{
    "base_x402" => "Base x402",
    "tempo_mpp" => "Tempo MPP",
    "arc_x402" => "Arc x402",
    "arc_mpp" => "Arc MPP",
    "stripe_mpp" => "Stripe MPP",
    "stripe_checkout" => "Stripe"
  }

  defp techtree_order_meta(order) do
    rail = techtree_rail_label(order[:payment_rail])

    [rail, order[:verdict] || order[:state]]
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.join(" · ")
  end

  defp techtree_rail_label(rail) when is_binary(rail) and rail != "",
    do: Map.get(@techtree_rail_labels, rail, rail)

  defp techtree_rail_label(_rail), do: nil

  # The sign-in names which linked wallet Privy made for the person and which is
  # their own. A name for a wallet the account no longer holds is not shown, so
  # an outside wallet is never shown as the Regents wallet.
  defp named_wallets(nil, _sign_in_wallets), do: %{user: nil, embedded: nil, others: []}

  defp named_wallets(%{wallet_addresses: wallets}, sign_in_wallets) do
    linked = wallets |> List.wrap() |> Enum.map(&String.downcase/1) |> Enum.uniq()
    named = fn key -> if sign_in_wallets[key] in linked, do: sign_in_wallets[key] end
    user = named.("user")
    embedded = named.("embedded")

    %{user: user, embedded: embedded, others: linked -- [user, embedded]}
  end
end
