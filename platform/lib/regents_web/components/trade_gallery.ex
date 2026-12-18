defmodule RegentsWeb.Components.TradeGallery do
  @moduledoc false
  use Phoenix.Component

  alias Regents.Autolaunch.{CoveredCalls, Exposure, Options, Prelaunch, Trade}

  # This list also supplies the Trade flyout and the searchable links.
  def sections do
    strategies = [
      CoveredCalls.Deployment.enabled?() &&
        product(
          "Covered Calls",
          "/autolaunch/stock/covered-call",
          "chart-candlestick",
          "Set a strike and Friday expiry for stock you hold, or browse open calls.",
          :calls
        ),
      Options.Config.enabled?() &&
        product(
          "Options",
          "/autolaunch/options",
          "layers",
          "Compare calls and puts, preview outcomes and track exercise deadlines.",
          :options
        ),
      Exposure.Deployment.enabled?() &&
        product(
          "After-hours",
          "/autolaunch/stock/isolated-afters",
          "clock",
          "Check after-hours stock exposure and market availability."
        )
    ]

    markets = [
      product(
        "Stocks Directory",
        "/autolaunch/stocks",
        "panels-top-left",
        "Find stock tokens, issuers and liquidity pools."
      )
    ]

    tools =
      if Trade.Catalog.enabled?() do
        [
          product(
            "Swap",
            "/autolaunch/trade?tab=swap",
            "arrow-left-right",
            "Compare routes and swap tokens on either chain."
          ),
          product(
            "Spreads & Planner",
            "/autolaunch/trade?tab=spreads",
            "chart-no-axes-combined",
            "Compare prices across chains and plan a trade."
          ),
          product(
            "Automations & MCP",
            "/autolaunch/trade?tab=automations",
            "bot",
            "Set up recurring market checks for your agent."
          )
        ]
      else
        []
      end

    launchpad = [
      product("Auctions", "/autolaunch/auctions", "gavel", "Browse upcoming and live auctions."),
      product(
        "Launched Tokens",
        "/autolaunch/tokens",
        "coins",
        "Explore tokens after their auctions."
      )
    ]

    create =
      if Prelaunch.read_only?() do
        []
      else
        [
          product(
            "Launch Memestock",
            "/autolaunch/create",
            "rocket",
            "Pair a new token with an onchain stock."
          ),
          product(
            "Launch Revstake",
            "/autolaunch/agent-business",
            "briefcase-business",
            "Share business revenue with stakers."
          )
        ]
      end

    [
      {"Stock strategies", Enum.filter(strategies, & &1)},
      {"Markets", markets ++ tools},
      {"Launchpad", launchpad ++ create}
    ]
    |> Enum.reject(fn {_, products} -> products == [] end)
  end

  defp product(title, path, icon, description, art \\ nil),
    do: %{title: title, path: path, icon: icon, description: description, art: art}

  def gallery(assigns) do
    assigns = assign(assigns, groups: sections())

    ~H"""
    <div class="trade-gallery" id="trade-gallery">
      <header class="trade__intro">
        <h1>Trade</h1>
        <p>Explore onchain stocks, trading tools and launches on Base and Robinhood.</p>
      </header>
      <section :for={{title, products} <- @groups} aria-label={title}>
        <h2>{title}</h2>
        <div class="trade-gallery__grid" data-count={length(products)}>
          <.link
            :for={item <- products}
            navigate={item.path}
            class="trade-gallery__link"
            data-art={item.art}
          >
            <span class="trade-gallery__symbol">
              <Regent.Icons.icon name={item.icon} />
            </span>
            <Regent.Icons.icon name="arrow-up-right" class="trade-gallery__arrow" />
            <.illustration :if={item.art} kind={item.art} />
            <strong>{item.title}</strong>
            <span class="trade-gallery__description">{item.description}</span>
          </.link>
        </div>
      </section>
    </div>
    """
  end

  defp illustration(assigns) do
    ~H"""
    <svg class="trade-gallery__art" viewBox="0 0 150 78" fill="none" aria-hidden="true">
      <g :if={@kind == :calls}>
        <path
          :for={i <- 0..15}
          d={"M#{8+i*9} 71 V#{max(14,68-i*6)}"}
          stroke="currentColor"
          stroke-width="4"
          opacity=".17"
        />
        <path d="M8 14H141M89 14V72" stroke="currentColor" stroke-dasharray="2 4" opacity=".6" />
        <path
          class="trade-gallery__stroke"
          pathLength="1"
          d="M8 68 89 14H143"
          stroke="currentColor"
          stroke-width="2.5"
        />
        <circle cx="89" cy="14" r="4.5" fill="currentColor" />
      </g>
      <g :if={@kind == :options} stroke="currentColor">
        <path :for={n <- -4..4} d={"M9 39 C66 39 85 #{39+n*7} 138 #{39+n*7}"} opacity=".25" />
        <path
          class="trade-gallery__stroke"
          pathLength="1"
          d="M9 39 C66 39 85 11 138 11 M9 39 C66 39 85 67 138 67"
          stroke-width="2.5"
        />
        <circle :for={y <- [11, 67]} cx="138" cy={y} r="4" fill="currentColor" />
        <circle cx="9" cy="39" r="4" fill="currentColor" />
      </g>
    </svg>
    """
  end
end
