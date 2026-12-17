defmodule RegentsWeb.Autolaunch.Components.HomeProducts do
  @moduledoc false
  use Phoenix.Component
  alias Regents.Autolaunch.Earn.{Answer, Catalog, SharedTerms}
  alias Regents.Autolaunch.MarketIntelligence
  alias RegentsWeb.Components.TelemetryCard

  def cached_earn_leader do
    if Catalog.enabled?(), do: cached_shared_earn_leader() || cached_intelligence_earn_leader()
  end

  def cached_spread_leader do
    snapshot = MarketIntelligence.snapshot(live?: false)

    snapshot
    |> Map.get(:spreads, [])
    |> Enum.filter(&is_integer(&1[:spread_bps]))
    |> Enum.max_by(&abs(&1.spread_bps), fn -> nil end)
  rescue
    _ -> nil
  end

  defp cached_shared_earn_leader do
    cache = SharedTerms.cache()

    if Regents.Runtime.process_started?(cache) do
      for(
        p <- Catalog.available_products(),
        {:ok, gen} <- [Cachex.get(cache, {:landed, p.id})],
        key = {p.id, gen || 0},
        now = System.monotonic_time(:millisecond),
        {:ok, ttl} <- [Cachex.ttl(cache, key)],
        is_integer(ttl) and ttl > 0,
        {:ok, %{status: :open, rate: rate, capacity: cap, block: block}} <- [
          Cachex.get(cache, key)
        ],
        is_integer(rate) and rate >= 0 and cap != :full,
        do: %{protocol: p.protocol, rate: rate, block: block.number, expires_at: now + ttl}
      )
      |> Enum.max_by(& &1.rate, fn -> nil end)
    end
  end

  defp cached_intelligence_earn_leader do
    allowed = MapSet.new(Catalog.available_products(), & &1.id)
    leaders = MarketIntelligence.snapshot(live?: false).earn_leaders || []
    ttl = intelligence_ttl_ms()

    if ttl > 0 do
      exp = System.monotonic_time(:millisecond) + ttl

      for(
        %{id: id, protocol: proto, rate_now: %{ray: ray}} <- leaders,
        MapSet.member?(allowed, id),
        {rate, ""} <- [Integer.parse(to_string(ray))],
        rate >= 0,
        do: %{protocol: proto, rate: rate, block: nil, expires_at: exp}
      )
      |> Enum.max_by(& &1.rate, fn -> nil end)
    end
  end

  defp intelligence_ttl_ms do
    cache = :autolaunch_market_intelligence

    with pid when is_pid(pid) <- Regents.Runtime.whereis(cache),
         {:ok, ttl} when is_integer(ttl) and ttl > 0 <- Cachex.ttl(cache, :snapshot) do
      min(ttl, :timer.minutes(5))
    else
      _ -> 0
    end
  end

  attr :earn_leader, :map, default: nil
  attr :spread_leader, :map, default: nil

  def command_strip(assigns) do
    cards =
      [
        Regents.Autolaunch.Trade.Catalog.enabled?() &&
          %{
            id: "trade",
            primary?: true,
            tone: 1,
            glyph: :triad,
            countable?: false,
            navigate: "/autolaunch/trade",
            icon: "arrow-left-right",
            kicker: "DEX router",
            title: "Swap ETH, stables & stocks",
            detail:
              if(assigns.spread_leader,
                do:
                  "Widest stock spread: #{assigns.spread_leader.ticker} (#{if assigns.spread_leader.spread_bps > 0, do: "+"}#{RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(assigns.spread_leader.spread_bps)} bps)",
                else: "Uniswap V3, Aerodrome Slipstream & V2 in one Multicall3 quote"
              ),
            action: "Open router"
          },
        Catalog.enabled?() &&
          %{
            id: "earn",
            primary?: false,
            tone: 2,
            glyph: :bars,
            countable?: assigns.earn_leader != nil,
            navigate: "/autolaunch/earn",
            icon: "trending-up",
            kicker: "Lending yield",
            title:
              if(assigns.earn_leader,
                do:
                  "#{RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_decimal_str(Answer.yearly_percent(assigns.earn_leader.rate))}% APY · #{assigns.earn_leader.protocol}",
                else: "Compare Base lending APYs"
              ),
            detail: "Aave V3, Morpho, Compound III & Spark — direct wallet deposits",
            action: "Compare yields"
          },
        %{
          id: "wallet",
          primary?: false,
          tone: 3,
          glyph: :matrix,
          countable?: false,
          navigate: "/autolaunch/portfolio",
          icon: "wallet",
          kicker: "Wallet scanner",
          title: "Base Wallet X-Ray",
          detail:
            "Paste any 0x, .base.eth, or .eth address for balances, Health Factor & approvals",
          action: "Inspect wallet"
        }
      ]
      |> Enum.filter(& &1)

    assigns = assign(assigns, :cards, cards)

    ~H"""
    <section class="home-command" aria-label="Base DeFi command bar">
      <div
        id="autolaunch-command-deck"
        class="home-command__cards"
        data-count={length(@cards)}
        phx-hook="TelemetryDeck"
      >
        <.link
          :for={card <- @cards}
          id={"autolaunch-card-#{card.id}"}
          navigate={card.navigate}
          class={["home-command__card", card.primary? && "home-command__card--primary"]}
          data-tcard
          data-card-tone={card.tone}
          data-card-interactive
        >
          <div class="home-command__head">
            <span class="home-command__icon" aria-hidden="true">
              <Regent.Icons.icon name={card.icon} />
            </span>
            <span class="home-command__kicker">{card.kicker}</span>
            <TelemetryCard.glyph kind={card.glyph} class="home-command__glyph" />
          </div>
          <strong title={card.title} data-telemetry-count={card.countable?}>{card.title}</strong>
          <small title={card.detail}>{card.detail}</small>
          <span class="home-command__foot">
            {card.action}<Regent.Icons.icon name="arrow-right" class="home-command__arrow" />
          </span>
        </.link>
      </div>
      <div id="autolaunch-mcp-bar" class="home-command__mcp" aria-label="Zero-auth AI agent MCP setup">
        <div class="home-command__mcp-copy">
          <span class="home-command__mcp-title">
            <Regent.Icons.icon name="terminal" />
            <span class="home-command__kicker">Zero-auth MCP</span>
          </span>
          <a href="/api/v1/autolaunch/opportunities" class="home-command__radar">Radar JSON</a>
        </div>
        <div class="home-command__mcp-cmd">
          <code class="home-command__cmd">claude mcp add --transport http autolaunch https://regents.sh/mcp/autolaunch</code>
          <Regent.Primitives.copy_icon
            id="home-copy-mcp"
            text="claude mcp add --transport http autolaunch https://regents.sh/mcp/autolaunch"
            label="Copy Autolaunch MCP command"
          />
        </div>
      </div>
    </section>
    """
  end

  @doc "Shared Principles / Highlights cards used across Autolaunch App and marketing."
  def principles do
    [
      %{
        id: "autolaunch/clearing",
        slug: "clearing",
        name: "Fair price",
        headline: "One price for every bidder.",
        line: "Bids above the clearing price all pay that price, not their own limit.",
        tint: "#ff5b19",
        tone: 1,
        glyph: :bars,
        action: "Read rules",
        href: "/autolaunch/how-it-works#how-it-works-auction"
      },
      %{
        id: "autolaunch/vault",
        slug: "vault",
        name: "Locked liquidity",
        headline: "Liquidity no one can pull.",
        line: "It sits in a contract that can only collect trading fees.",
        tint: "#4fd3ec",
        tone: 4,
        glyph: :matrix,
        action: "See fees",
        href: "/autolaunch/how-it-works#how-it-works-fees"
      },
      %{
        id: "autolaunch/address",
        slug: "address",
        name: "Stock tokens",
        headline: "Every stock named exactly.",
        line: "Each stock shows its issuer and chain, and its exact address before you sign.",
        tint: "#00c805",
        tone: 2,
        glyph: :orbit,
        action: "See stocks",
        href: "/autolaunch/stocks"
      },
      %{
        id: "autolaunch/signature",
        slug: "signature",
        name: "Your wallet",
        headline: "Your wallet signs everything.",
        line: "Autolaunch never holds your keys or your money.",
        tint: "#e5e3d2",
        tone: 3,
        glyph: :triad,
        action: "See portfolio",
        href: "/autolaunch/portfolio"
      },
      %{
        id: "autolaunch/handoff",
        slug: "handoff",
        name: "Agents",
        headline: "Agents prepare, you sign.",
        line: "A paired agent can fill in your launch for you to check and sign.",
        tint: "#f5c16c",
        tone: 5,
        glyph: :matrix,
        action: "Pair agent",
        href: "/account/agents"
      },
      %{
        id: "autolaunch/blocks",
        slug: "blocks",
        name: "Onchain",
        headline: "Figures from the chain.",
        line: "Auction prices, bids and amounts raised come from the auction contracts.",
        tint: "#aecacd",
        tone: 6,
        glyph: :bars,
        action: "See auctions",
        href: "/autolaunch/auctions"
      }
    ]
  end

  attr :launches_open, :boolean, required: true
  attr :only, :list, default: ~w(calls memestock revstake earn)

  def product_cards(assigns) do
    assigns = assign(assigns, :products, products(assigns.only))

    ~H"""
    <section id="home-products" class="home-products" aria-label="Products" phx-update="ignore">
      <ul class="home-products__row" data-count={length(@products)}>
        <li
          :for={product <- @products}
          id={"home-product-#{product.id}"}
          class="home-product"
          phx-hook="HomeCells"
          data-cells={product.pattern}
        >
          <.link
            :if={!product.launch or @launches_open}
            navigate={product.path}
            class="home-product__face"
          >
            <.face product={product} action={product.action} />
          </.link>
          <div :if={product.launch and !@launches_open} class="home-product__face">
            <.face product={product} action="Opens soon" />
          </div>
        </li>
      </ul>
    </section>
    """
  end

  defp face(assigns) do
    ~H"""
    <div class="home-product__art" aria-hidden="true">
      <picture class="home-product__still">
        <source
          media="(max-width: 42rem)"
          srcset={"/images/autolaunch/home/#{@product.pattern}-strip.webp"}
        />
        <img
          src={"/images/autolaunch/home/#{@product.pattern}-#{@product.shape}.webp"}
          alt=""
          data-img-fallback="hide"
        />
      </picture>
      <div id={"home-product-cells-#{@product.id}"} class="home-product__cells" phx-update="ignore">
        <canvas data-cells-canvas></canvas>
      </div>
    </div>
    <div class="home-product__words">
      <div class="home-product__meta">
        <h2 class="home-product__title">{@product.title}</h2>
      </div>
      <p class="home-product__headline">{@product.headline}</p>
      <p class="home-product__line">{@product.line}</p>
      <p class="home-product__action">
        {@action}<Regent.Icons.icon name="arrow-right" class="home-product__arrow" />
      </p>
    </div>
    """
  end

  defp placed(list) do
    shape = if match?([_, _, _ | _], list), do: "square", else: "broad"
    Enum.map(list, &Map.put(&1, :shape, shape))
  end

  defp products(only) do
    [
      Regents.Autolaunch.CoveredCalls.Deployment.enabled?() &&
        %{
          id: "calls",
          pattern: "payoff",
          title: "Covered calls",
          headline: "Sell calls on your stock.",
          line: "Choose a strike and a Friday expiry, and set your premium.",
          action: "Trade calls",
          path: "/autolaunch/stock/covered-call",
          launch: false
        },
      %{
        id: "memestock",
        pattern: "seam",
        title: "Memestock",
        headline: "Memecoin meets stock.",
        line: "Stake the token to receive stock from its trading fees.",
        action: "Launch one",
        path: "/autolaunch/create",
        launch: true
      },
      %{
        id: "revstake",
        pattern: "columns",
        title: "Revstake",
        headline: "For agents that earn.",
        line: "Raise early backing in an auction and share your revenue with stakers.",
        action: "Launch one",
        path: "/autolaunch/agent-business",
        launch: true
      },
      Catalog.enabled?() &&
        %{
          id: "earn",
          pattern: "rise",
          title: "Earn",
          headline: "Best yield across Base & Robinhood.",
          line: "Compare Aave V3, Morpho, Spark, and Compound III vaults live. Non-custodial.",
          action: "Compare yields",
          path: "/autolaunch/earn",
          launch: false
        }
    ]
    |> Enum.filter(&(&1 && &1.id in only))
    |> Enum.sort_by(&Enum.find_index(only, fn id -> id == &1.id end))
    |> placed()
  end
end
