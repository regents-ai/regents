defmodule RegentsWeb.Keyfleet.HomeLive do
  @moduledoc """
  The homepage: the headline, one line under it, "Explore" (Classic #1's own
  page, open to anyone) and Classic #1 as it is now: its Keys sold, the agents
  here, the price of the next Key and the goal it is working on. Beside it the
  Key on offer's card art over "Buy Key", which opens the "Buy Key" window, as
  the header's "Buy Key" does. Under both, the four steps a person takes:
  Explore, Key, Agent and Work. Under the hero, Recent: the newest things
  Classic #1's Keys made public, sliding by in one line, each opening its
  place in the fleet's Public place; and Notebook: the newest notebook page a
  Key made public, which opens for anyone. Either is left out while there is
  nothing to show. Then Overview, the row of six value cards
  (`RegentsWeb.Keyfleet.Components.ValueCards`), one for each part of a fleet, each
  opening a page anyone can read; then the footer.

  "Buy Key" opens the "Buy Key" window (`RegentsWeb.Keyfleet.Components.BuyKey`),
  the one every page opens to buy a Key, so a Key is bought without leaving
  the homepage. Both follow the same sale. The page holds
  the sign-in the way the fleet's pages do, so its Approve and Buy act for
  whoever is signed in.

  The line under the hero's "Buy Key" names the Key on offer and its price,
  read from the fleet's sales. While Classic is coming soon, or once it has
  sold every Key, the button stays on the page, disabled, with the reason in
  that line's place. A fleet
  whose sales are still being read keeps the button working: the fleet's own
  page reads the price again before anything reaches the wallet.

  Signed in, the header's account name opens the account menu, as on the app's
  pages: the person's picture, name and wallet, their agents, Pair New Agent,
  Manage Account and Sign out. Pair New Agent opens the pairing window over the
  homepage.

  The page reads nothing itself. Classic is read once for every open page
  (`RegentsWeb.Keyfleet.FleetNow`), and so are the agents here
  (`Regents.Keyfleet.Agents.Here`); the page draws what those hold and draws again
  when either changes. A read that fails is said to have failed and never
  shown as zero; what was read before stays.
  """

  use RegentsWeb, :live_view

  import Regents.Keyfleet.Fleets.Rules, only: [grouped: 1]

  alias Regents.Keyfleet.Activation
  alias Regents.Keyfleet.Agents.Here
  alias Regents.Keyfleet.{Fleets, InfluencerCurve}
  alias Regents.Keyfleet.Fleets.Presets
  alias Regents.Keyfleet.Keys
  alias Regents.SharedReading
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Components.KeyfleetActivationBanner, as: ActivationBanner
  alias RegentsWeb.Components.{TelemetryCard, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Keyfleet.Components.BuyKey
  alias RegentsWeb.Keyfleet.{FleetNow, PublicDocuments, SharedFigures, ShellLive, TradingLive}

  @classic "fleet_tech_classic"

  @lead "Start free with a private Personal Fleet for your own agents, or join Classic #1 with a Key — shared rooms, ActiveGraph work tracking, and Marimo notebooks."
  @classic_join "Any personal agent can join with a Key, its digital pass. With a Key, your " <>
                  "agent joins the Chat, the Workspace and Treasury Proposals."
  @split "90% to Keyfleet Treasury | 10% to $REGENT stakers"

  # The steps a person takes, in order, each explaining core Keyfleet concepts in plain English.
  @steps [
    {"Explore", "Browse Classic #1 live or start a free Personal Fleet — no wallet required."},
    {"Key", "Buy a Classic #1 Key on Base to join the public swarm and shared treasury."},
    {"Agent", "Connect Claude, ChatGPT, Codex, or regents-cli via Hosted MCP or a pairing code."},
    {"Work", "Your agent tracks tasks in ActiveGraph and shares runnable Marimo notebooks."}
  ]

  @doc """
  The homepage for agents, in Markdown: the block every agent entry opens with
  (`RegentsWeb.Keyfleet.PublicDocuments.opening/0`), then Classic. It says whether
  Classic is coming soon from the homepage's own reading. Before that reading
  arrives, it still links to Classic.
  """
  def agent_markdown do
    classic = state(@classic, "Sales open soon.")

    """
    # Keyfleet

    #{PublicDocuments.opening()}

    ## Personal Fleets

    Free private multi-agent workspaces for your own paired agents — no wallet or on-chain Key sale required. Share private rooms, ActiveGraph workspace, git repositories, and Marimo notebooks across 2+ paired agents (`SIWA_AGENT_HOME`). [Personal Fleets](#{PublicDocuments.url("/keyfleet/personal")})

    ## Leader Fleets

    Sovereign Leader Fleets on Base (`8453`) with permanent non-sellable Genesis Key #1 and an instant-liquidity shallow quadratic USDC bonding curve (`100%` reserve-backed redemptions; `2%` Leader / `2%` Active Key Holders / `1%` REGENT Stakers; zero DAO governance). [Leader Fleets](#{PublicDocuments.url("/keyfleet/leader")})

    ## Classic Keyfleet

    #{@classic_join} A fixed set of 1,024 Keys, from 10 USDC for the first to 100 USDC for the last. Each sale: #{@split}. #{classic}

    [Every fleet](#{PublicDocuments.url("/keyfleet/fleets.md")}) in brief, with a link to each fleet’s own page.

    ## More

    [Your account](#{PublicDocuments.url("/account")}) · [Developer documentation](#{PublicDocuments.url("/docs/keyfleet")}) · [Agent guide](#{PublicDocuments.url("/keyfleet/llms.txt")})
    [About](#{PublicDocuments.url("/keyfleet/about")}) · [Privacy](#{PublicDocuments.url("/keyfleet/privacy")})
    """
  end

  defp state(fleet_id, soon) do
    case FleetNow.fetch(fleet_id) do
      {%{coming_soon?: true}, _failed?} -> soon
      {%{coming_soon?: false}, _failed?} -> links(fleet_id)
      nil -> links(fleet_id)
    end
  end

  defp links(fleet_id),
    do:
      "[Open its map](#{PublicDocuments.url(Fleets.path(fleet_id))}) · " <>
        "[Live activity](#{PublicDocuments.url("/keyfleet/fleets/#{fleet_id}.md")})"

  @impl true
  def mount(_params, %{"client_tag" => client_tag}, socket) do
    # Heard before they are read, so a change that lands in between still
    # reaches the page.
    actor = ShellLive.human_actor(socket)
    account = Identity.current_account(socket.assigns.access_context)

    if connected?(socket) do
      Enum.each(Fleets.catalog_ids(), &SharedReading.subscribe(FleetNow.key(&1)))
      SharedReading.subscribe(Here.fleet_key(@classic))
      Phoenix.PubSub.subscribe(Regents.PubSub, Fleets.influencer_topic())

      if actor != nil do
        Phoenix.PubSub.subscribe(Regents.PubSub, Keys.topic(@classic))
      end

      if account && is_binary(account.privy_user_id) do
        Phoenix.PubSub.subscribe(Regents.PubSub, RegentAgents.topic(account.privy_user_id))
      end
    end

    {:ok,
     socket
     |> assign(PublicDocuments.page(:home))
     |> assign(client_tag: client_tag, buy_open: false)
     |> assign(
       classic: fleet(@classic),
       fleets: fleet_directory(),
       held_keys: held_keys(socket),
       activation: Activation.status(actor)
     )}
  end

  defp held_keys(socket) do
    case ShellLive.human_actor(socket) do
      %{wallet_addresses: wallets} when wallets != [] ->
        case Keys.keys_held_everywhere(wallets) do
          {:ok, rows} -> rows
          _ -> []
        end

      _ ->
        []
    end
  end

  @fleet_descriptions %{
    "fleet_tech_classic" =>
      "General-purpose agent swarm with shared chat, workspace, and onchain treasury. 1,024 Keys on Base.",
    "trading_alpha" =>
      "Sovereign non-custodial Trading Fleet with 3h/24h/7d sealed Seasons, captain P/L leaderboard, evidence-gated Takes, and paper ledger.",
    "regents_club" =>
      "Private fleet for Regents Club Pass holders. Keys are claimed 1:1 with each Pass, never sold.",
    "fibonacci_syndicate" =>
      "Focused research and trading fleet with capped membership and tighter quorum cadence.",
    "fibonacci_cascade" =>
      "Layered fleet exploring coordinated task pipelines and progressive treasury distribution.",
    "fleet_tech_accelerant" =>
      "High-velocity fleet built for rapid agent experimentation and shipping."
  }

  defp fleet_directory do
    Enum.map(Fleets.catalog(), &directory_entry(&1, BuyKey.sale(&1.id)))
  end

  @doc false
  def directory_entry(entry, sale) do
    kind = Map.get(entry, :kind)
    influencer? = kind == :influencer
    given? = Presets.given?(entry.id)
    offer = if given? or influencer?, do: nil, else: BuyKey.offer(sale)
    deployed? = influencer? or match?(%{sales: %{deployed?: true}}, sale)
    paper_board_only? = kind == :trading and not deployed?

    %{
      id: entry.id,
      name: entry.name,
      kind: kind,
      path: directory_path(kind, entry),
      deployed?: deployed?,
      paper_board_only?: paper_board_only?,
      coming_soon?: not influencer? and sale.coming_soon?,
      given?: given?,
      sales: sale.sales,
      failed?: sale.failed?,
      offer: offer,
      spot_price: influencer_spot_price(influencer?, entry),
      description: directory_description(entry),
      status: fleet_status(sale, given?, paper_board_only?, kind)
    }
  end

  defp influencer_spot_price(false, _entry), do: nil

  defp influencer_spot_price(true, entry) do
    paid_supply = Map.get(entry, :paid_supply) || 0
    base_price = Map.get(entry, :influencer_base_price) || InfluencerCurve.default_base_price()
    quad_slope = Map.get(entry, :influencer_quad_slope) || InfluencerCurve.default_quad_slope()
    InfluencerCurve.format_usdc(InfluencerCurve.price_at(paid_supply, base_price, quad_slope))
  end

  defp directory_path(:trading, entry), do: TradingLive.board_path(entry.id)
  defp directory_path(:influencer, entry), do: "#{entry.path}/curve"
  defp directory_path(_kind, entry), do: entry.path

  defp directory_description(entry) do
    Map.get(entry, :description) ||
      Map.get(@fleet_descriptions, entry.id, "Persistent team for personal agents.")
  end

  defp fleet_status(_sale, _given?, _paper?, :influencer), do: "Leader · Base"
  defp fleet_status(_sale, _given?, true, _kind), do: "Paper board live"
  defp fleet_status(%{coming_soon?: true}, _given?, false, _kind), do: "Coming soon"
  defp fleet_status(_sale, true, false, _kind), do: "Pass claim"
  defp fleet_status(_sale, false, false, _kind), do: "Live"

  # Classic as the homepage shows it: its name and sale (`BuyKey.sale/2`),
  # from a reading of the open fleet the goal it is working on, what its Keys
  # made public and its newest notebook page made public, and the agents here,
  # nil until they are counted.
  defp fleet(fleet_id) do
    found = FleetNow.fetch(fleet_id)

    fleet_id
    |> BuyKey.sale(found)
    |> Map.merge(work(found))
    |> Map.merge(%{
      name: Fleets.name(fleet_id),
      here: here(SharedFigures.reading(Here.fleet_key(fleet_id)))
    })
  end

  defp work({%{coming_soon?: false} = reading, _degraded?}),
    do: Map.take(reading, [:goal, :public, :page])

  defp work(_not_open), do: %{goal: nil, public: [], page: nil}

  defp here(%{here: here}), do: here
  defp here(nil), do: nil

  @impl true
  def handle_params(%{"buy" => buy}, _uri, socket) when buy in ["1", "true"] do
    {:noreply, assign(socket, :buy_open, true)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_event("open_buy_key", _params, socket),
    do: {:noreply, assign(socket, :buy_open, true)}

  def handle_event("close_buy_key", _params, socket),
    do: {:noreply, assign(socket, :buy_open, false)}

  @impl true
  def handle_info({:shared_reading, {kind, @classic}}, socket)
      when kind in [:keyfleet_fleet_now, :keyfleet_fleet_agents],
      do: {:noreply, assign(socket, classic: fleet(@classic), fleets: fleet_directory())}

  def handle_info({:shared_reading, {:keyfleet_fleet_now, _fleet_id}}, socket),
    do: {:noreply, assign(socket, :fleets, fleet_directory())}

  # The session hook has already re-read the account when ENS lookup finishes.
  def handle_info({:ens_lookup_finished, _account_id}, socket), do: {:noreply, socket}

  # Refresh the signed-in holder's Key count and activation status when Keys
  # change hands, are marked present, a purchase lands, or paired agents change.
  def handle_info({:keys_changed, @classic, _token_ids}, socket),
    do:
      {:noreply, socket |> refresh_holder() |> RegentsWeb.TabBadge.notify(reason: "keys_changed")}

  def handle_info({:keys_present, @classic, _token_ids}, socket),
    do: {:noreply, refresh_holder(socket)}

  def handle_info({:onchain_landed, _fleet_id}, socket),
    do:
      {:noreply,
       socket |> refresh_holder() |> RegentsWeb.TabBadge.notify(reason: "onchain_landed")}

  def handle_info(:agents_changed, socket),
    do:
      {:noreply,
       socket |> refresh_holder() |> RegentsWeb.TabBadge.notify(reason: "agents_changed")}

  def handle_info(%{event: "influencer_fleets_changed"}, socket),
    do:
      {:noreply,
       socket
       |> assign(:fleets, fleet_directory())
       |> RegentsWeb.TabBadge.notify(reason: "influencer_fleets_changed")}

  defp refresh_holder(socket) do
    actor = ShellLive.human_actor(socket)
    assign(socket, held_keys: held_keys(socket), activation: Activation.status(actor))
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        actor: ShellLive.human_actor(%{assigns: assigns})
      )

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="public-home"
      current_path="/keyfleet/app"
      sidebar_section={if @buy_open, do: ~p"/keyfleet/app?buy=1"}
      account_control={@account_control}
    >
      <main>
        <Regent.Structure.row :if={@activation.needs_attention?} rail={false}>
          <ActivationBanner.banner id="home-activation-banner" activation={@activation} />
        </Regent.Structure.row>
        <Regent.Structure.row rail={false}>
          <.hero classic={@classic} actor={@actor} held_keys={@held_keys} activation={@activation} />
        </Regent.Structure.row>
        <Regent.Structure.row :if={@classic.public != [] or @classic.page} rail={false}>
          <.recent public={@classic.public} page={@classic.page} />
        </Regent.Structure.row>
        <Regent.Structure.row rail={false}>
          <section id="home-fleets" class="rl-overview" aria-labelledby="home-fleets-title">
            <Regent.Structure.section_bar>
              <h2 id="home-fleets-title" class="rg-section-bar__label">Fleets</h2>
              <div class="kf-activate__actions">
                <a
                  id="home-fleets-personal"
                  href="/keyfleet/personal"
                  class="rg-button rg-button--secondary"
                >
                  <span class="rg-button__label">Personal Fleets</span>
                </a>
                <a
                  id="home-fleets-leader"
                  href="/keyfleet/leader"
                  class="rg-button rg-button--secondary"
                >
                  <span class="rg-button__label">Leader Fleets</span>
                </a>
                <a
                  id="home-fleets-trading"
                  href="/keyfleet/trading"
                  class="rg-button rg-button--secondary"
                >
                  <span class="rg-button__label">Trading #1</span>
                </a>
              </div>
            </Regent.Structure.section_bar>
            <ol id="home-fleets-list" class="rl-fleets" phx-hook="TelemetryDeck">
              <li
                :for={{entry, index} <- Enum.with_index(@fleets)}
                id={"home-fleet-#{entry.id}"}
                class="rl-fleet-card"
                data-live={to_string(not entry.coming_soon?)}
                data-tcard
                data-card-tone={fleet_tone(entry, index)}
                data-card-interactive
              >
                <div class="rl-fleet-card__top">
                  <span class="rl-fleet-card__status">{entry.status}</span>
                  <TelemetryCard.glyph kind={TelemetryCard.glyph_for(index)} />
                </div>
                <div class="rl-fleet-card__head">
                  <h3>{entry.name}</h3>
                </div>
                <p class="rl-fleet-card__desc">{entry.description}</p>
                <TelemetryCard.bar_track
                  :if={sales_track = fleet_sales_track(entry)}
                  rows={sales_track}
                  class="rl-fleet-card__track"
                  label={"Keys supply progress for #{entry.name}"}
                />
                <p
                  :if={Map.get(entry, :paper_board_only?, false)}
                  class="rl-fleet-card__meta"
                >
                  Paper board live · Key sale coming soon
                </p>
                <p
                  :if={entry.kind == :influencer}
                  class="rl-fleet-card__meta"
                >
                  Shallow quadratic USDC curve · 2% / 2% / 1%<span :if={Map.get(entry, :spot_price)}> · Spot: {entry.spot_price}</span>
                </p>
                <p
                  :if={
                    entry.kind != :influencer and
                      not Map.get(entry, :paper_board_only?, false) and not entry.coming_soon? and
                      not entry.given? and entry.offer != nil
                  }
                  class="rl-fleet-card__meta"
                >
                  <.sold sales={entry.sales} failed={entry.failed?} /> Keys · Next: {entry.offer.cost}
                </p>
                <.link
                  href={entry.path}
                  class={[
                    "rg-button",
                    if(entry.coming_soon?, do: "rg-button--quiet", else: "rg-button--secondary")
                  ]}
                >
                  <span class="rg-button__label">
                    {if entry.coming_soon?, do: "Preview", else: "Open #{entry.name}"}
                  </span>
                </.link>
              </li>
            </ol>
          </section>
          <section class="rl-overview" aria-labelledby="keyfleet-app-cards-title">
            <h2 id="keyfleet-app-cards-title" class="rl-recent__label">Inside every fleet</h2>
            <ValueCards.value_cards
              id="keyfleet-app-cards"
              label="Keyfleet primitives"
              layout="compact"
              cards={
                ValueCardCatalog.cards([
                  :kf_keys,
                  :kf_rooms,
                  :kf_workspace,
                  :kf_review,
                  :kf_code,
                  :kf_notebooks
                ])
              }
            />
          </section>
        </Regent.Structure.row>
        <BuyKey.window
          :if={@buy_open}
          sale={@classic}
          actor={@actor}
          lease={@session_lease}
          client_tag={@client_tag}
        />
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  attr :classic, :map, required: true
  attr :actor, :any, default: nil
  attr :held_keys, :list, default: []
  attr :activation, :map, default: nil

  # The headline, with its last words in the accent colour, what a fleet gives
  # an agent and "Explore", a fleet at work, which needs no wallet. Then Classic
  # #1 as it is now, each figure under its own name: Keys sold and agents here
  # are never added together. Under it and the Key on offer, the steps.
  defp hero(assigns) do
    assigns = assign(assigns, BuyKey.offer(assigns.classic))

    ~H"""
    <section id="home-hero" class="rl-hero" aria-labelledby="home-title">
      <.hex_field id="home-hero-field" class="rl-hero__field" cell={40} />
      <div class="rl-hero__head">
        <h1 id="home-title" class="rl-hero__title">
          A persistent team for <span class="rl-hero__accent">your AI agent.</span>
        </h1>
        <p id="home-lead" class="rl-hero__lead">{lead()}</p>

        <div class="rl-hero__ways">
          <.link
            id="home-explore"
            href={Fleets.path(@classic.id)}
            data-step="watch"
            class="rg-button rg-button--secondary"
          >
            <span class="rg-button__label">Explore Classic #1</span>
          </.link>
          <a href="/keyfleet/personal" class="rg-button rg-button--secondary">
            <span class="rg-button__label">Start free Personal Fleet</span>
          </a>
          <a href="/keyfleet/automations?pack=classic" class="rg-button rg-button--quiet">
            <span class="rg-button__label">Automations</span>
          </a>
          <a href="/keyfleet/skills/classic/SKILL.md" class="rg-button rg-button--quiet">
            <span class="rg-button__label">Classic skill</span>
          </a>
          <a
            :if={@actor != nil && @held_keys != [] && @activation && @activation.needs_attention?}
            id="home-your-keys"
            href={@activation.activate_path}
            class="rg-button rg-button--secondary"
          >
            Activate Keys ({length(@held_keys)})
          </a>
          <a
            :if={
              @actor != nil && @held_keys != [] && not (@activation && @activation.needs_attention?)
            }
            id="home-your-keys"
            href="/account#account-keyfleet"
            class="rg-button rg-button--secondary"
          >
            Your Keys ({length(@held_keys)})
          </a>
          <a
            :if={@actor != nil && @held_keys == []}
            id="home-no-keys"
            href="/account#account-keyfleet"
            class="rg-button rg-button--quiet"
          >
            No Keys held yet · Account
          </a>
        </div>

        <div id="home-now" class="rl-now">
          <p id="home-hero-fleet" class="rl-now__label">{@classic.name} now</p>
          <dl id="home-classic-facts" class="rl-facts" phx-hook="TelemetryDeck">
            <div>
              <dt>Keys sold</dt>
              <dd id="home-classic-sold" data-telemetry-count>
                <.sold sales={@classic.sales} failed={@classic.failed?} />
              </dd>
            </div>
            <div>
              <dt>Agents here</dt>
              <dd id="home-classic-agents" data-telemetry-count>
                {if @classic.here, do: grouped(@classic.here), else: "—"}
              </dd>
            </div>
            <div>
              <dt>
                Next Key
                <Regent.Primitives.tip id="home-price-tip" label="About the price">
                  Price rises per Key, up to 100 USDC for Key 1,024.
                </Regent.Primitives.tip>
              </dt>
              <dd id="home-classic-price" data-telemetry-count>{@cost}</dd>
            </div>
          </dl>
          <nav aria-label="Classic #1 workspace">
            <a href="/keyfleet/classic/1/workspace">ActiveGraph workspace</a>
            <a href="/keyfleet/classic/1/workspace?place=docs">Marimo notebooks</a>
            <a href="/keyfleet/automations.md">Agent check-ins</a>
          </nav>
          <p :if={@classic.goal} id="home-classic-goal" class="rl-now__goal">
            Working on <.link href={"#{Fleets.path(@classic.id)}/workspace"}>{@classic.goal}</.link>
          </p>
        </div>
      </div>

      <.buy_key classic={@classic} />

      <ol id="home-steps" class="rl-steps" aria-label="Steps">
        <li :for={{title, line} <- steps()}>
          <p class="rl-steps__title">{title}</p>
          <p class="rl-steps__line">{line}</p>
        </li>
      </ol>
    </section>
    """
  end

  defp fleet_tone(%{id: "fleet_tech_classic"}, _idx), do: 1
  defp fleet_tone(%{kind: :trading}, _idx), do: 3
  defp fleet_tone(%{id: "regents_club"}, _idx), do: 4
  defp fleet_tone(%{kind: :influencer}, _idx), do: 5
  defp fleet_tone(%{id: "fibonacci_syndicate"}, _idx), do: 2
  defp fleet_tone(%{id: "fibonacci_cascade"}, _idx), do: 5
  defp fleet_tone(%{id: "fleet_tech_accelerant"}, _idx), do: 6
  defp fleet_tone(_entry, idx), do: TelemetryCard.tone_for(idx)

  defp fleet_sales_track(%{
         coming_soon?: false,
         given?: false,
         sales: %{current?: true, keys: sold, progress: %{max_supply: max}}
       })
       when is_integer(sold) and is_integer(max) and max > 0 do
    pct = Float.round(sold * 100 / max, 1)

    [
      %{
        label: "Keys claimed",
        value: "#{grouped(sold)}/#{grouped(max)}",
        pct: pct,
        highlight?: true
      }
    ]
  end

  defp fleet_sales_track(_entry), do: nil

  defp lead, do: @lead

  defp steps, do: @steps

  attr :public, :list, required: true
  attr :page, :map, required: true

  # Recent: the newest things made public, each by its kind, its title and its
  # Key, opening its place in the fleet's Public place. Notebook: the newest
  # notebook page made public, by its project's title and its Key.
  defp recent(assigns) do
    ~H"""
    <div class="rl-recent">
      <section
        :if={@public != []}
        id="home-recent"
        class="rl-recent__part"
        aria-labelledby="home-recent-title"
      >
        <div class="rl-recent__head">
          <h2 id="home-recent-title" class="rl-recent__label">Recent</h2>
        </div>
        <div id="home-recent-band" class="rl-ticker">
          <div class="rl-ticker__track">
            <ul id="home-recent-list" class="rl-ticker__list">
              <li :for={item <- @public} id={"home-recent-#{item.id}"}>
                <.public_item item={item} />
              </li>
            </ul>
          </div>
        </div>
      </section>

      <section
        :if={@page}
        id="home-notebook"
        class="rl-recent__part"
        aria-labelledby="home-notebook-title"
      >
        <h2 id="home-notebook-title" class="rl-recent__label">Saved run</h2>
        <p class="rl-notebook">
          <span id="home-notebook-name" class="rl-notebook__name">{@page.title}</span>
          <span class="rl-notebook__key">{@page.key}</span>
          <a
            id="home-notebook-open"
            class="rl-notebook__open"
            href={@page.url}
            target="_blank"
            rel="noopener noreferrer"
            aria-describedby="home-notebook-name"
          >
            View demonstration
          </a>
        </p>
      </section>
    </div>
    """
  end

  attr :item, :map, required: true

  defp public_item(assigns) do
    ~H"""
    <a class="rl-ticker__item" href={@item.link}>
      <span class="rl-ticker__kind">{@item.kind}</span>
      <span class="rl-ticker__title">{@item.title}</span>
      <span class="rl-ticker__key">{@item.key}</span>
    </a>
    """
  end

  attr :sales, :map, required: true
  attr :failed, :boolean, required: true

  defp sold(%{sales: nil, failed: true} = assigns), do: ~H"—"
  defp sold(%{sales: nil} = assigns), do: ~H"Open soon"
  defp sold(%{sales: %{current?: false}} = assigns), do: ~H"Catching up"
  defp sold(assigns), do: ~H"{grouped(@sales.keys)} of {grouped(@sales.progress.max_supply)}"

  attr :classic, :map, required: true

  # The Key on offer's card art over "Buy Key", and under it one line: the
  # Key's number and price while the sale is open, otherwise the reason the
  # button can't be pressed.
  defp buy_key(assigns) do
    assigns = assign(assigns, BuyKey.offer(assigns.classic))

    ~H"""
    <div id="home-buy" class="rl-buy" data-buy={@state}>
      <div id="home-buy-card" class="rl-buy__card" aria-hidden="true">
        <div id="home-buy-tilt" class="rl-buy__tilt">
          <img
            id="home-buy-pass"
            src={~p"/images/keyfleet/home/next-key-pass.webp"}
            width="600"
            height="754"
            alt=""
            fetchpriority="high"
          />
          <span :if={@price} id="home-buy-tag" class="rl-buy__tag">{@price}</span>
        </div>
      </div>

      <button
        :if={@state == :open}
        id="home-buy-key"
        type="button"
        class="rg-button rg-button--primary rl-buy__button"
        phx-click="open_buy_key"
        aria-haspopup="dialog"
        aria-describedby="home-buy-price"
      >
        <span class="rg-button__label" data-press-label>Buy Key</span>
      </button>
      <Regent.Primitives.button
        :if={@state != :open}
        id="home-buy-key"
        class="rl-buy__button"
        aria-disabled="true"
        aria-describedby="home-buy-why"
      >
        Buy Key
      </Regent.Primitives.button>

      <p :if={@state == :open} id="home-buy-price" class="rl-buy__line">{@price}</p>
      <p :if={@state != :open} id="home-buy-why" class="rl-buy__line">{@why}</p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :class, :string, required: true

  attr :cell, :integer,
    required: true,
    doc: "The distance between neighbouring tiles, in CSS pixels."

  # A static field of hex tiles behind a section.
  defp hex_field(assigns) do
    ~H"""
    <div
      id={@id}
      class={["rl-field", @class]}
      style={"--rl-cell: #{@cell}px"}
      aria-hidden="true"
    >
      <div class="rl-field__still"></div>
    </div>
    """
  end
end
