defmodule RegentsWeb.Autolaunch.Journey do
  @moduledoc """
  Autolaunch's landing page: the bespoke vgpu + Anime.js 5 scroll journey
  (`#clearing`) and the interactive closing market desk (`#markets-demo`).

  Traces an order from a local non-custodial key signature across Base tokenized
  stocks, 24/7 Robinhood Chain equities (compared side by side with zero bridge),
  Uniswap v4 Continuous Clearing Auctions (where every winning bid pays one fair
  uniform price), locked onchain liquidity routing fees back to stakers, and
  autonomous agent MCP/SSE quoting. All counts and stock rows come from compiled
  in-memory catalogs with zero database calls on mount.
  """

  use Phoenix.Component

  alias Regents.Autolaunch.Earn.Catalog, as: EarnCatalog
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.Journey

  @rows 5

  # Architectural vector conduits for wide (768x576) and narrow (360x360) stages.
  # Every wire routes strictly through clean horizontal/vertical gutters so no conduit
  # ever crosses a card surface or label.
  @wires [
    wide: %{
      view: "0 0 768 576",
      sign_base: "M164 130 L164 158",
      sign_rh: "M240 130 L240 138 Q240 144 246 144 L548 144 Q554 144 554 150 L554 158",
      spread: "M326 220 L442 220",
      to_cca: "M196 282 L196 288 Q196 293 201 293 L257 293 Q262 293 262 298 L262 304",
      to_vault: "M488 372 L506 372",
      agent_bus: "M604 130 L604 158",
      agent_cca: "M554 282 L554 288 Q554 293 549 293 L424 293 Q418 293 418 298 L418 304"
    },
    narrow: %{
      view: "0 0 360 360",
      sign_base: "M80 72 L80 84",
      sign_rh: "M140 72 L140 75 Q140 78 144 78 L256 78 Q260 78 260 81 L260 84",
      spread: "M142 124 L218 124",
      to_cca: "M80 166 L80 170 Q80 172 84 172 L114 172 Q118 172 118 175 L118 178",
      to_vault: "M216 220 L224 220",
      agent_bus: "M284 72 L284 84",
      agent_cca: "M284 166 L284 170 Q284 172 280 172 L182 172 Q178 172 178 175 L178 178"
    }
  ]

  # Eight limit-bid columns for the Chapter 4 Continuous Clearing Auction chamber.
  # The six bids above 0.56 (the uniform clearing threshold) compress cleanly to 0.56
  # as the clearing laser descends; the two bids below stay unfilled and dim.
  @cca_bids [
    %{id: 1, limit: "0.94", win: true, label: "$1.42"},
    %{id: 2, limit: "0.86", win: true, label: "$1.36"},
    %{id: 3, limit: "0.80", win: true, label: "$1.31"},
    %{id: 4, limit: "0.73", win: true, label: "$1.25"},
    %{id: 5, limit: "0.66", win: true, label: "$1.19"},
    %{id: 6, limit: "0.59", win: true, label: "$1.14"},
    %{id: 7, limit: "0.38", win: false, label: "$0.92"},
    %{id: 8, limit: "0.24", win: false, label: "$0.81"}
  ]

  @typedoc "One market line: symbol/title, route note in mono, chain or venue meta, and link."
  @type row :: %{
          title: String.t(),
          note: String.t(),
          meta: String.t() | nil,
          href: String.t()
        }

  @typedoc "One rail: its id, label, formatted count, unit, CTA, and top rows."
  @type rail :: %{
          id: String.t(),
          name: String.t(),
          count: String.t(),
          unit: String.t(),
          cta_label: String.t(),
          cta_href: String.t(),
          rows: [row()]
        }

  @doc "The catalog data Autolaunch's journey and demo draw, read in memory at mount."
  @spec reading() :: %{
          rails: [rail()],
          stocks_total: String.t(),
          pairs_count: String.t(),
          vaults_count: String.t(),
          earn_enabled?: boolean()
        }
  def reading do
    base_stocks = Enum.filter(TradeCatalog.assets(:base), &(&1.category == "stock"))
    rh_stocks = Enum.filter(TradeCatalog.assets(:robinhood), &(&1.category == "stock"))
    pairs = TradeCatalog.stock_pairs()
    vaults = safe_earn_products()

    %{
      rails: [
        rail(
          "base",
          "Base",
          length(base_stocks),
          "routed stocks",
          "Browse Base stocks",
          "/autolaunch/stocks?chain=base",
          stock_rows(base_stocks, "Base · 8453", "/autolaunch/stocks?chain=base")
        ),
        rail(
          "robinhood",
          "Robinhood",
          length(rh_stocks),
          "24/7 stocks",
          "Browse Robinhood stocks",
          "/autolaunch/stocks?chain=robinhood",
          stock_rows(rh_stocks, "Robinhood · 4663", "/autolaunch/stocks?chain=robinhood")
        ),
        rail(
          "auction",
          "Spreads",
          length(pairs),
          "dual-chain pairs",
          "Open Trade",
          "/autolaunch/trade",
          pair_rows(pairs)
        )
      ],
      stocks_total: TokenDisplay.count(length(base_stocks) + length(rh_stocks)),
      pairs_count: TokenDisplay.count(length(pairs)),
      vaults_count: TokenDisplay.count(length(vaults)),
      earn_enabled?: EarnCatalog.enabled?()
    }
  end

  defp rail(id, name, count, unit, cta_label, cta_href, rows) do
    %{
      id: id,
      name: name,
      count: TokenDisplay.count(count),
      unit: unit,
      cta_label: cta_label,
      cta_href: cta_href,
      rows: rows
    }
  end

  defp stock_rows(stocks, chain_label, base_href) do
    stocks
    |> Enum.take(@rows)
    |> Enum.map(fn stock ->
      %{
        title: stock.name,
        note: stock.symbol,
        meta: chain_label,
        href: base_href
      }
    end)
  end

  defp pair_rows(pairs) do
    pairs
    |> Enum.take(@rows)
    |> Enum.map(fn pair ->
      %{
        title: pair.ticker,
        note: "#{pair.base_symbol} ↔ #{pair.robinhood_symbol}",
        meta: "Base ↔ RH",
        href: "/autolaunch/trade"
      }
    end)
  end

  defp safe_earn_products do
    case Application.get_env(:regents, :earn_products) do
      list when is_list(list) -> list
      _missing -> []
    end
  end

  attr :reading, :map, required: true

  @doc "The Clearing section: six chapters beside the vgpu clearing instrument."
  def story(assigns) do
    ~H"""
    <Journey.story
      id="clearing"
      hook="AutolaunchJourney"
      title="How it clears"
      lede="Non-custodial stocks across Base and 24/7 Robinhood Chain, fair-price Uniswap v4 auctions, and locked liquidity."
      class="alj"
    >
      <:chapter index="01" title="Your keys">
        <p>
          Every bid, swap, and launch is signed directly by your browser wallet or local agent key. Autolaunch never takes custody or pools private keys.
        </p>
        <.go href="/autolaunch/portfolio">See portfolio</.go>
      </:chapter>
      <:chapter index="02" title="Base stocks">
        <p>
          Trade live tokenized equities on Base with verified issuer metadata and contract addresses up front, routed natively across Aerodrome and Uniswap v4.
        </p>
        <.go href="/autolaunch/stocks?chain=base">Base stocks</.go>
        <.go href="/autolaunch/trade">Open Trade</.go>
      </:chapter>
      <:chapter index="03" title="24/7 markets">
        <p>
          Mirror major stocks around the clock on Robinhood Chain with no closing bell. Compare equal-notional spreads against Base as two direct swaps — never a bridge.
        </p>
        <.go href="/autolaunch/stocks?chain=robinhood">Robinhood stocks</.go>
      </:chapter>
      <:chapter index="04" title="Fair clearing">
        <p>
          New launches clear through Uniswap v4 Continuous Clearing Auctions: bids pool across blocks and every winning bidder pays one uniform clearing price — eliminating sniper MEV.
        </p>
        <.go href="/autolaunch/auctions">See auctions</.go>
      </:chapter>
      <:chapter index="05" title="Locked pools">
        <p>
          Graduated pools lock liquidity onchain in Uniswap v4 for good, streaming trading fees back to stakers and REGENT holders while Earn compares live vaults at zero fee.
        </p>
        <.go href="/autolaunch/how-it-works#how-it-works-fees">See fees</.go>
        <.go :if={@reading.earn_enabled?} href="/autolaunch/earn">Compare yield</.go>
      </:chapter>
      <:chapter index="06" title="Agent desk">
        <p>
          Autonomous agents read live spreads, run preflight quotes, and subscribe to real-time feeds over MCP, CLI, RSS, and SSE — preparing unsigned transactions for your wallet to sign.
        </p>
        <.go href="/docs/autolaunch">Read docs</.go>
      </:chapter>
      <:stage>
        <.picture reading={@reading} />
      </:stage>
    </Journey.story>
    """
  end

  attr :href, :string, required: true
  slot :inner_block, required: true

  defp go(assigns) do
    ~H"""
    <a class="go" href={@href}>
      {render_slot(@inner_block)} <Regent.Icons.icon name="chevron-right" class="icon" />
    </a>
    """
  end

  attr :reading, :map, required: true

  defp picture(assigns) do
    base_rail = Enum.find(assigns.reading.rails, &(&1.id == "base"))
    rh_rail = Enum.find(assigns.reading.rails, &(&1.id == "robinhood"))
    spread_rail = Enum.find(assigns.reading.rails, &(&1.id == "auction"))

    assigns =
      assign(assigns,
        wires: @wires,
        base_rail: base_rail,
        rh_rail: rh_rail,
        spread_rail: spread_rail,
        cca_bids: @cca_bids
      )

    ~H"""
    <div class="alj-pic">
      <Journey.gpu_stage id="alj-gpu" scene="autolaunch" class="alj-gpu" />

      <svg
        :for={{size, wires} <- @wires}
        class={"alj-pic__wires alj-pic__wires--#{size}"}
        viewBox={wires.view}
      >
        <g class="alj-wire-base" data-tone="base">
          <Journey.wire name="sign-base" d={wires.sign_base} lit comet />
        </g>
        <g class="alj-wire-rh" data-tone="robinhood">
          <Journey.wire name="sign-rh" d={wires.sign_rh} lit comet />
        </g>
        <g class="alj-wire-spread" data-tone="auction">
          <Journey.wire name="spread" d={wires.spread} lit comet />
          <Journey.wire name="to-cca" d={wires.to_cca} lit comet />
        </g>
        <g class="alj-wire-vault" data-tone="vault">
          <Journey.wire name="to-vault" d={wires.to_vault} lit comet />
        </g>
        <g class="alj-wire-agent" data-tone="auction">
          <Journey.wire name="agent-bus" d={wires.agent_bus} lit comet />
          <Journey.wire name="agent-cca" d={wires.agent_cca} lit comet />
        </g>
      </svg>

      <div class="alj-signer">
        <span class="alj-glow alj-signer__lit" data-tone="auction" data-lit><Journey.lit /></span>
        <span class="alj-glow alj-signer__settled" data-tone="vault" data-lit><Journey.lit /></span>
        <div class="alj-signer__head">
          <Journey.cube class="alj-signer__cube" size="2rem" />
          <div class="alj-signer__meta">
            <span class="alj-eyebrow">Non-Custodial Signer</span>
            <code class="alj-mono">Wallet / SIWA Key</code>
          </div>
        </div>
        <div class="alj-signer__pills">
          <span class="alj-pill" data-tone="auction">You sign locally</span>
          <span class="alj-pill alj-pill--vault" data-tone="vault">Onchain settled</span>
        </div>
      </div>

      <div class="alj-mcp" data-tone="auction">
        <span class="alj-glow alj-mcp__lit" data-lit><Journey.lit /></span>
        <div class="alj-mcp__head">
          <span class="alj-eyebrow">Agent Desk</span>
          <span class="alj-count"><strong data-count>{@reading.stocks_total}</strong> listed</span>
        </div>
        <code class="alj-mono">/mcp · /stream · CLI</code>
        <div class="alj-mcp__tags">
          <span class="alj-tag-sm">27 MCP tools</span>
          <span class="alj-tag-sm">Unsigned tx</span>
        </div>
      </div>

      <div class="alj-rails">
        <div class="alj-rail alj-rail--base" data-mode="base" data-tone="base">
          <span class="alj-glow alj-rail__lit" data-lit><Journey.lit /></span>
          <div class="alj-rail__head">
            <span class="alj-eyebrow">Base · 8453</span>
            <span class="alj-count">
              <strong data-count>{@base_rail.count}</strong> stocks
            </span>
          </div>
          <div class="alj-tickers">
            <span :for={row <- Enum.take(@base_rail.rows, 3)} class="alj-ticker">
              <span class="alj-ticker__sym">{row.note}</span>
              <span class="alj-ticker__venue">DEX</span>
            </span>
          </div>
          <span class="alj-rail__foot">Aerodrome · Uniswap v4 · Verified issuers</span>
        </div>

        <div class="alj-bridge" data-tone="auction">
          <span class="alj-bridge__num"><strong data-count>{@reading.pairs_count}</strong> pairs</span>
          <span class="alj-bridge__sub">2 swaps · no bridge</span>
        </div>

        <div class="alj-rail alj-rail--rh" data-mode="robinhood" data-tone="robinhood">
          <span class="alj-glow alj-rail__lit" data-lit><Journey.lit /></span>
          <div class="alj-rail__head">
            <span class="alj-eyebrow">Robinhood · 24/7</span>
            <span class="alj-count">
              <strong data-count>{@rh_rail.count}</strong> stocks
            </span>
          </div>
          <div class="alj-tickers">
            <span :for={row <- Enum.take(@rh_rail.rows, 3)} class="alj-ticker">
              <span class="alj-ticker__sym">{row.note}</span>
              <span class="alj-ticker__venue">24/7</span>
            </span>
          </div>
          <span class="alj-rail__foot">Continuous trading · Equal-notional spreads</span>
        </div>
      </div>

      <div class="alj-cca" data-tone="auction">
        <span class="alj-glow alj-cca__lit" data-lit><Journey.lit /></span>
        <div class="alj-cca__head">
          <span class="alj-eyebrow">Uniswap v4 · Continuous Clearing</span>
          <span class="alj-cca__tag">One uniform clearing price</span>
        </div>
        <div class="alj-cca__chamber">
          <div class="alj-cca__laser">
            <span class="alj-cca__laser-label">Clearing · Zero MEV</span>
          </div>
          <div class="alj-cca__bars">
            <div
              :for={bid <- @cca_bids}
              class="alj-bid"
              data-win={bid.win}
              style={"--bid-h: #{bid.limit}"}
            >
              <span class="alj-bid__ghost"></span>
              <span class="alj-bid__bar"></span>
            </div>
          </div>
        </div>
      </div>

      <div class="alj-vault" data-tone="vault">
        <span class="alj-glow alj-vault__lit" data-lit><Journey.lit /></span>
        <div class="alj-vault__head">
          <span class="alj-eyebrow">Locked LP Vault</span>
          <span class="alj-count"><strong data-count>{@reading.vaults_count}</strong> vaults</span>
        </div>
        <div class="alj-vault__lock">
          <svg class="alj-lock-svg" viewBox="0 0 36 36" aria-hidden="true">
            <path
              class="alj-lock__shackle"
              data-lock-part="shackle"
              d="M11 16 V11 C11 7.1 14.1 4 18 4 C21.9 4 25 7.1 25 11 V16"
            />
            <rect class="alj-lock__body" x="7" y="16" width="22" height="16" rx="3" />
            <circle class="alj-lock__dot" cx="18" cy="24" r="2.5" />
          </svg>
          <div class="alj-vault__meters">
            <div class="alj-meter">
              <span class="alj-meter__label">Staker fees</span>
              <span class="alj-meter__track">
                <span class="alj-meter__fill alj-meter__fill--fees"></span>
              </span>
            </div>
            <div class="alj-meter">
              <span class="alj-meter__label">LP locked · 0% Earn fee</span>
              <span class="alj-meter__track">
                <span class="alj-meter__fill alj-meter__fill--lp"></span>
              </span>
            </div>
          </div>
        </div>
      </div>

      <div class="alj-readout">
        <div class="alj-screen" data-screen="1" data-tone="auction">
          <span class="alj-screen__head">
            <span class="alj-eyebrow">Custody model</span>
            <span class="alj-screen__badge" data-tone="auction">Non-custodial</span>
          </span>
          <span class="alj-screen__copy">
            Your wallet or local SIWA agent signs directly — zero pooled custody.
          </span>
        </div>

        <div
          :for={{rail, n} <- Enum.with_index(@reading.rails, 2)}
          class="alj-screen"
          data-screen={n}
          data-tone={rail.id}
        >
          <span class="alj-screen__head">
            <span class="alj-eyebrow">{rail.name} rail</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{rail.count}</span> {rail.unit}
            </span>
          </span>
          <.line row={List.first(rail.rows)} />
        </div>

        <div class="alj-screen" data-screen="5" data-tone="vault">
          <span class="alj-screen__head">
            <span class="alj-eyebrow">Locked liquidity</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{@reading.vaults_count}</span>
              Earn vaults · v4 LP locked
            </span>
          </span>
          <span class="alj-line">
            <span class="alj-line__title">Graduated pools lock liquidity &amp; route fees to stakers</span>
            <span class="alj-line__note">0% Earn fee</span>
            <span class="alj-chip" data-tone="vault">
              <span class="alj-glow" data-lit><Journey.lit /></span> Locked
            </span>
          </span>
        </div>

        <div class="alj-screen" data-screen="6" data-tone="auction">
          <span class="alj-screen__head">
            <span class="alj-eyebrow">Agent execution</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{@reading.stocks_total}</span> listed stocks
            </span>
          </span>
          <span class="alj-line">
            <span class="alj-line__title">Hosted MCP, CLI &amp; public SSE stream</span>
            <span class="alj-line__note">Unsigned tx</span>
            <span class="alj-chip" data-tone="auction">
              <span class="alj-glow" data-lit><Journey.lit /></span> Verified
            </span>
          </span>
        </div>
      </div>
    </div>
    """
  end

  attr :row, :map, required: true

  @doc "One market line: name/ticker, mono symbol note, and chain label."
  def line(%{row: nil} = assigns) do
    ~H"""
    <span class="alj-line alj-line--empty">Catalog loading</span>
    """
  end

  def line(assigns) do
    ~H"""
    <span class="alj-line">
      <span class="alj-line__title">{@row.title}</span>
      <span class="alj-line__note">{@row.note}</span>
      <span :if={@row.meta} class="alj-line__meta">{@row.meta}</span>
    </span>
    """
  end
end
