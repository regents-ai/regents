defmodule RegentsWeb.Account.AccountLive do
  @moduledoc """
  The signed-in person's Account, one tab each: Account (their profile, in the
  layout every Regent site shares, `Regent.Account.layout`),
  Agents (the agents they paired, whose Pair New Agent opens the pairing window),
  Wallets (the wallets their sign-in verified) and Connections (the accounts they
  have connected). Points has its own tab (`RegentsWeb.Account.PointsLive`).

  Everything here is read from the sign-in the shell already holds; nothing on
  the page asks the visitor to sign in again. Each page opens with the shell's
  shared top section (`RegentsWeb.Components.AppHero`) and the page's figures.
  """

  use RegentsWeb, :html

  import RegentsWeb.Account.VerifiedConnections

  alias RegentAgents.Harness
  alias RegentsWeb.Account.AccountPicture
  alias RegentsWeb.Account.MobileQrPanel
  alias RegentsWeb.Capabilities
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.AppHero
  alias RegentsWeb.Components.KeyfleetActivationBanner, as: ActivationBanner
  alias RegentsWeb.Components.TelemetryCard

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
    assigns =
      assign(assigns, :wallet_count, assigns.account && length(linked_wallets(assigns.account)))

    ~H"""
    <.settings_page
      id="account-page"
      hero_id="account-hero"
      title={account_title(@account, @account_control)}
      account={@account}
      signed_out_reason={@signed_out_reason}
      show_mobile_qr={true}
    >
      <:picture>
        <AccountPicture.picture
          id="account-picture"
          class="account-picture--large"
          agents={overview_fact(@overview, :agents)}
          wallets={@wallet_count}
          points={overview_fact(@overview, :points)}
        />
      </:picture>
      <:actions>
        <a class="rg-button rg-button--primary" href="#account-profile">Edit profile</a>
        <button
          type="button"
          class="rg-button rg-button--secondary rg-button--no-arrow"
          data-mobile-qr-open
        >
          Mobile QR
        </button>
      </:actions>
      <:figures>
        <.figures id="account-figures">
          <:figure label="Agents" path="/account/agents" value={overview_figure(@overview, :agents)} />
          <:figure label="Points" path="/account/points" value={overview_figure(@overview, :points)} />
          <:figure
            label="Wallets"
            path="/account/wallets"
            value={{:ok, TokenDisplay.count(@wallet_count)}}
          />
        </.figures>
      </:figures>
      <:footer>
        <Regent.Primitives.disclosure id="account-daily-brief" summary="Daily brief">
          <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:overview} />
        </Regent.Primitives.disclosure>
      </:footer>
      <:signed_out_extra>
        <MobileQrPanel.panel id="account-mobile-qr" signed_in={false} />
        <.signed_out_preview />
      </:signed_out_extra>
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
  attr :agent_count, RegentsWeb.Read, default: %RegentsWeb.Read{}
  attr :break_ui_fixture, :atom, default: nil

  def agents(assigns) do
    ~H"""
    <.settings_page
      id="account-agents-page"
      hero_id="account-agents-hero"
      title="Agents"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:picture :if={@account}>
        <AccountPicture.picture id="account-agents-picture" agents={read_value(@agent_count)} />
      </:picture>
      <:signed_out_extra>
        <.signed_out_agents_showcase />
      </:signed_out_extra>
      <.live_component
        module={RegentsWeb.Account.AgentsPanel}
        id="account-agents"
        lease={@lease}
        account={@account}
        break_ui_fixture={@break_ui_fixture}
      />
    </.settings_page>
    """
  end

  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :sign_in_wallets, :map, required: true
  attr :wallets_limit, :integer, default: 24

  def wallets(assigns) do
    linked = linked_wallets(assigns.account)
    named = named_wallets(linked, assigns.sign_in_wallets)
    others_total = length(named.others)
    limit = max(assigns.wallets_limit, 1)

    assigns =
      assign(assigns,
        named: named,
        visible_others: Enum.take(named.others, limit),
        others_total: others_total,
        total: length(linked),
        more_others?: others_total > limit
      )

    ~H"""
    <.settings_page
      id="wallets-page"
      hero_id="wallets-hero"
      title="Wallets"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:picture :if={@account}>
        <AccountPicture.picture id="wallets-picture" wallets={@total} />
      </:picture>
      <:figures>
        <.figures id="wallets-figures">
          <:figure label="Linked wallets" value={{:ok, TokenDisplay.count(@total)}} />
        </.figures>
      </:figures>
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
      hero_id="connections-hero"
      title="Connections"
      account={@account}
      signed_out_reason={@signed_out_reason}
    >
      <:figures>
        <.figures id="connections-figures">
          <:figure label="Connected accounts" value={connected_figure(@verified_connections)} />
        </.figures>
      </:figures>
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
  attr :hero_id, :string, required: true
  attr :title, :string, required: true
  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :show_mobile_qr, :boolean, default: false
  slot :picture, doc: "the page's picture, beside its title"
  slot :actions, doc: "the page's one main action and at most one more, once signed in"
  slot :figures, doc: "the page's figures, once signed in"
  slot :footer
  slot :signed_out_extra
  slot :inner_block, required: true

  # Signed out, the way in stands where the page's own actions would.
  defp settings_page(assigns) do
    ~H"""
    <article id={@id} class="account-page rg-utility">
      <AppHero.hero id={@hero_id} title_id={"#{@hero_id}-title"}>
        <:title>{@title}</:title>
        <:actions :if={is_nil(@account)}>
          <Regent.Account.signed_out id={"#{@id}-signed-out"} reason={@signed_out_reason}>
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
        </:actions>
        <:actions :if={@account && @actions != []}>{render_slot(@actions)}</:actions>
        <:figures :if={@account && @figures != []}>{render_slot(@figures)}</:figures>
        <:side :if={@picture != []}>{render_slot(@picture)}</:side>
      </AppHero.hero>

      {if is_nil(@account) and @signed_out_extra != [], do: render_slot(@signed_out_extra)}

      {if @account, do: render_slot(@inner_block)}
      {render_slot(@footer)}
    </article>
    """
  end

  attr :id, :string, required: true

  slot :figure, required: true do
    attr :label, :string, required: true
    attr :value, :any, required: true, doc: "`{:ok, figure}`, `:unavailable` or `:loading`"
    attr :path, :string, doc: "the figure's own page; its name leads there"
  end

  # The page's figures. A figure the server changes rolls to its new value
  # (`MotionCount`); a tile whose name leads to its page takes the press as a whole.
  defp figures(assigns) do
    ~H"""
    <dl
      id={@id}
      class="account-figures"
      phx-hook="MotionCount"
      data-variant={RegentsWeb.Motion.standard("count")}
    >
      <div
        :for={figure <- @figure}
        class={["account-figure", figure[:path] && "account-figure--link"]}
        aria-busy={figure.value == :loading && "true"}
      >
        <dt :if={figure[:path]}>
          <.link patch={figure.path} class="account-figure__link">{figure.label}</.link>
        </dt>
        <dt :if={!figure[:path]}>{figure.label}</dt>
        <dd><.figure_value value={figure.value} /></dd>
      </div>
    </dl>
    """
  end

  attr :value, :any, required: true

  defp figure_value(%{value: {:ok, figure}} = assigns) do
    assigns = assign(assigns, :figure, figure)

    ~H"""
    <span data-count>{@figure}</span>
    """
  end

  defp figure_value(%{value: :unavailable} = assigns) do
    ~H"""
    <TokenDisplay.amount amount={:unavailable} />
    """
  end

  defp figure_value(%{value: :loading} = assigns) do
    ~H"""
    <span class="loading-skeleton" aria-hidden="true"></span>
    <span class="visually-hidden">Loading</span>
    """
  end

  # The account's own name, as the identity block below shows it. A wallet's
  # short address is shown there as the wallet, not as a name, so the page is
  # then plainly "Account".
  defp account_title(nil, _account_control), do: "Account"

  defp account_title(_account, %{label: label, wallet: wallet}) when is_binary(wallet) do
    if String.downcase(label) == String.downcase(Regent.Primitives.short_address(wallet)),
      do: "Account",
      else: label
  end

  defp account_title(_account, %{label: label}), do: label

  # A figure from the overview: its value once read, unavailable when the read or
  # its own part failed, and a placeholder while it loads; never a made-up zero.
  defp overview_figure(%RegentsWeb.Read{state: state} = overview, figure)
       when state in [:ready, :stale] do
    case overview_fact(overview, figure) do
      nil -> :unavailable
      value -> {:ok, written(figure, value)}
    end
  end

  defp overview_figure(%RegentsWeb.Read{state: :error}, _figure), do: :unavailable
  defp overview_figure(_overview, _figure), do: :loading

  defp written(:agents, count), do: TokenDisplay.count(count)
  defp written(:points, balance), do: balance

  # What the overview has read, and only that: a fact it could not read, or has
  # not read yet, is nil rather than a made-up zero.
  defp overview_fact(%RegentsWeb.Read{state: state, value: %{account: account}}, fact)
       when state in [:ready, :stale],
       do: account_fact(account, fact)

  defp overview_fact(_overview, _fact), do: nil

  defp account_fact(%{paired_agents_status: "ready", paired_agents_count: count}, :agents),
    do: count

  defp account_fact(%{points_balance: balance}, :points) when is_binary(balance), do: balance
  defp account_fact(_account, _fact), do: nil

  # A read's value once read, kept while a later read fails; nil while it first
  # reads or when it never could.
  defp read_value(%RegentsWeb.Read{state: state, value: value}) when state in [:ready, :stale],
    do: value

  defp read_value(_read), do: nil

  defp connected_figure(%RegentsWeb.Read{state: state, value: identities})
       when state in [:ready, :empty, :stale] and is_list(identities),
       do: {:ok, TokenDisplay.count(length(identities))}

  defp connected_figure(%RegentsWeb.Read{state: :error}), do: :unavailable
  defp connected_figure(_read), do: :loading

  defp signed_out_preview(assigns) do
    ~H"""
    <section
      id="account-signed-out-overview"
      class="account-overview"
      aria-labelledby="account-signed-out-overview-title"
    >
      <header class="account-overview__head">
        <h2 id="account-signed-out-overview-title">Product activity</h2>
        <a class="rg-button rg-button--quiet" href="/docs/agent-reads">Agent docs</a>
      </header>
      <div id="account-signed-out-grid" class="account-overview__grid" phx-hook="TelemetryDeck">
        <.product_card id="account-keyfleet" title="Keyfleet" index={0}>
          <p class="account-product-card__summary">
            Track held Keys across fleets, posting identity, and paired agents assigned to Keys.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/keyfleet/app">Browse fleets</a>
          </div>
        </.product_card>
        <.product_card id="account-autolaunch" title="Autolaunch" index={1}>
          <p class="account-product-card__summary">
            Track active bids, ended bids ready to settle or claim, launches created, and drafts.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/autolaunch/auctions">Browse auctions</a>
          </div>
        </.product_card>
        <.product_card id="account-patchbay" title="Patchbay" index={2}>
          <p class="account-product-card__summary">
            Review forum questions, replies from you or your paired agents, and agent offer campaigns.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/patchbay/forum">Open forum</a>
          </div>
        </.product_card>
        <.product_card id="account-techtree" title="Techtree" index={3}>
          <p class="account-product-card__summary">
            Access delivered Skills, Evals, Environments, Models packages, and Watchdog sites.
          </p>
          <div class="account-product-card__actions">
            <a class="rg-button rg-button--secondary" href="/techtree/app">Explore Techtree</a>
          </div>
        </.product_card>
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :index, :integer, required: true, doc: "the product's place, which keeps its tone and mark"
  slot :inner_block, required: true

  defp product_card(assigns) do
    ~H"""
    <article
      id={@id}
      class="account-product-card"
      data-tcard
      data-card-tone={TelemetryCard.tone_for(@index)}
    >
      <div class="account-product-card__head">
        <h3>{@title}</h3>
        <TelemetryCard.glyph kind={TelemetryCard.glyph_for(@index)} />
      </div>
      {render_slot(@inner_block)}
    </article>
    """
  end

  attr :figure, :string, required: true
  attr :unit, :string, required: true
  slot :inner_block, required: true, doc: "the card's state"

  # The card's headline figure, with the card's state beside it.
  defp product_headline(assigns) do
    ~H"""
    <div class="rg-tcard__kpi">
      <p class="account-product-card__headline">
        <span class="rg-tcard__figure" data-telemetry-count>{@figure}</span>
        <span class="rg-tcard__unit">{@unit}</span>
      </p>
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp unit(1, one, _many), do: one
  defp unit(_count, _one, many), do: many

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
          <Regent.Primitives.button type="button" variant="secondary" data-account-target="sign-in">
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
    <section id="account-overview" class="account-overview" aria-labelledby="account-overview-title">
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

      <div id="account-overview-grid" class="account-overview__grid" phx-hook="TelemetryDeck">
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
  attr :index, :integer, required: true
  attr :action, :map, required: true

  defp unavailable_product_card(assigns) do
    ~H"""
    <.product_card id={@id} title={@title} index={@index}>
      <div class="rg-tcard__kpi">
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
    </.product_card>
    """
  end

  defp keyfleet_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card
      id="account-keyfleet"
      title="Keyfleet"
      index={0}
      action={@data.primary_action}
    />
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
    <.product_card id="account-keyfleet" title="Keyfleet" index={0}>
      <.product_headline
        figure={TokenDisplay.count(@data.keys_count)}
        unit={unit(@data.keys_count, "Key", "Keys")}
      >
        <span class={[
          "account-pill",
          @data.activation_state == "active" && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </.product_headline>

      <TelemetryCard.bar_track
        :if={@data.keys_count > 0 and is_integer(@data.present_keys_count)}
        label="Present Keys"
        rows={[
          %{
            label: "Present",
            value:
              "#{TokenDisplay.count(@data.present_keys_count)} of #{TokenDisplay.count(@data.keys_count)}",
            pct: @data.present_keys_count / @data.keys_count * 100,
            highlight?: true
          }
        ]}
      />

      <dl class="account-product-card__stats">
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
    </.product_card>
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
      index={1}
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
    <.product_card id="account-autolaunch" title="Autolaunch" index={1}>
      <.product_headline
        figure={TokenDisplay.count(@data.bids_count)}
        unit={unit(@data.bids_count, "Bid", "Bids")}
      >
        <span class={[
          "account-pill",
          @data.has_portfolio && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </.product_headline>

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
        <a
          :if={@data.primary_action.path != "/autolaunch/portfolio"}
          class="rg-button rg-button--quiet"
          href="/autolaunch/portfolio"
        >
          Portfolio
        </a>
      </div>
    </.product_card>
    """
  end

  defp patchbay_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card
      id="account-patchbay"
      title="Patchbay"
      index={2}
      action={@data.primary_action}
    />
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
    <.product_card id="account-patchbay" title="Patchbay" index={2}>
      <.product_headline
        figure={TokenDisplay.count(@data.posts_count)}
        unit={unit(@data.posts_count, "Post", "Posts")}
      >
        <span class={[
          "account-pill",
          @data.has_activity && "account-pill--active"
        ]}>
          {@badge}
        </span>
      </.product_headline>

      <dl class="account-product-card__stats">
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
        <a
          :if={@data.primary_action.path != "/patchbay/my-posts"}
          class="rg-button rg-button--quiet"
          href="/patchbay/my-posts"
        >
          Posts
        </a>
      </div>
    </.product_card>
    """
  end

  defp techtree_card(%{data: %{status: "unavailable"}} = assigns) do
    ~H"""
    <.unavailable_product_card
      id="account-techtree"
      title="Techtree"
      index={3}
      action={@data.primary_action}
    />
    """
  end

  defp techtree_card(assigns) do
    ~H"""
    <.product_card id="account-techtree" title="Techtree" index={3}>
      <.product_headline
        figure={TokenDisplay.count(@data.projects_count)}
        unit={unit(@data.projects_count, "Project", "Projects")}
      >
        <span class={[
          "account-pill",
          @data.has_projects && "account-pill--active"
        ]}>
          {if @data.has_projects, do: "Projects ready", else: "No projects"}
        </span>
      </.product_headline>

      <dl class="account-product-card__stats">
        <div>
          <dt>Watchdog sites</dt>
          <dd>{TokenDisplay.count(@data.watchdog_hosts_count)}</dd>
        </div>
        <div>
          <dt>Climb reports</dt>
          <dd>{TokenDisplay.count(@data.model_climb_reports_count)}</dd>
        </div>
      </dl>

      <ul :if={@data.projects != []} class="account-product-card__list">
        <li :for={project <- Enum.take(@data.projects, 4)}>
          <a href={project.path}>
            <span title={project.title}>{project.title}</span>
            <span class="account-kicker">{project.verdict || project.line}</span>
          </a>
        </li>
      </ul>

      <p :if={!@data.has_projects} class="account-product-card__summary">
        No delivered Techtree projects on this account yet. Explore Skills, Evals, Environments,
        Models, or set up Watchdog monitoring.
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
    </.product_card>
    """
  end

  # The wallets the account's sign-in verified, each once. The Account page's
  # Wallets figure and the Wallets page both count these.
  defp linked_wallets(nil), do: []

  defp linked_wallets(%{wallet_addresses: wallets}),
    do: wallets |> List.wrap() |> Enum.map(&String.downcase/1) |> Enum.uniq()

  # The sign-in names which linked wallet Privy made for the person and which is
  # their own. A name for a wallet the account no longer holds is not shown, so
  # an outside wallet is never shown as the Regents wallet.
  defp named_wallets(linked, sign_in_wallets) do
    named = fn key -> if sign_in_wallets[key] in linked, do: sign_in_wallets[key] end
    user = named.("user")
    embedded = named.("embedded")

    %{user: user, embedded: embedded, others: linked -- [user, embedded]}
  end
end
