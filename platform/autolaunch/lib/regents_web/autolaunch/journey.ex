defmodule RegentsWeb.Autolaunch.Journey do
  @moduledoc """
  Autolaunch's landing page: the Regent-block scroll journey (`#clearing`) and
  the interactive closing market desk (`#markets-demo`).

  Built on the same calm physical bench grammar as Techtree: a standalone hero
  Regent signer cube with a swappable settlement cartridge, open Base and 24/7
  Robinhood equity block trays, a synchronized Uniswap v4 Continuous Clearing
  chamber, open typographic gauges with an onchain padlock, and a closing Agent
  Desk pack with a companion Regent agent cube. All counts and rows come from
  in-memory catalogs with zero database calls on mount.
  """

  use Phoenix.Component

  alias Regents.Autolaunch.Earn.Catalog, as: EarnCatalog
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.Journey

  @rows 5

  # Architectural vector conduits for wide (768x576) and narrow (360x356) benches.
  @wires [
    wide: %{
      view: "0 0 768 576",
      feed_base: "M228 110 C264 110, 286 206, 314 206",
      feed_rh: "M228 286 C264 286, 286 228, 314 228",
      to_cca: "M388 218 L468 218",
      out_clear: "M590 212 C602 212, 598 178, 608 178",
      out_vault: "M590 218 C602 218, 598 258, 608 258"
    },
    narrow: %{
      view: "0 0 360 356",
      feed_base: "M140 72 C164 72, 168 64, 184 64",
      feed_rh: "M140 166 C166 166, 170 76, 184 76",
      to_cca: "M206 88 L206 106",
      out_clear: "M206 184 L206 194",
      out_vault: "M206 184 C206 190, 298 188, 298 194"
    }
  ]

  @order_tiles Enum.to_list(1..12)

  # Eight limit-bid columns for the Chapter 4 Continuous Clearing Auction chamber.
  # The six bids above 0.56 compress in lockstep with the clearing laser down to 0.56.
  @cca_bids [
    %{id: 1, limit: "0.94", win: true},
    %{id: 2, limit: "0.86", win: true},
    %{id: 3, limit: "0.80", win: true},
    %{id: 4, limit: "0.73", win: true},
    %{id: 5, limit: "0.66", win: true},
    %{id: 6, limit: "0.59", win: true},
    %{id: 7, limit: "0.38", win: false},
    %{id: 8, limit: "0.24", win: false}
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
          unit_for_list(base_stocks, "routed stock", "routed stocks"),
          "Browse Base stocks",
          "/autolaunch/stocks?chain=base",
          stock_rows(base_stocks, "Base · 8453", "/autolaunch/stocks?chain=base")
        ),
        rail(
          "robinhood",
          "Robinhood",
          length(rh_stocks),
          unit_for_list(rh_stocks, "24/7 stock", "24/7 stocks"),
          "Browse Robinhood stocks",
          "/autolaunch/stocks?chain=robinhood",
          stock_rows(rh_stocks, "Robinhood · 4663", "/autolaunch/stocks?chain=robinhood")
        ),
        rail(
          "auction",
          "Spreads",
          length(pairs),
          unit_for_list(pairs, "dual-chain pair", "dual-chain pairs"),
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

  defp unit_for_list([_], singular, _plural), do: singular
  defp unit_for_list(_items, _singular, plural), do: plural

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

  @doc "The Clearing section: six chapters beside the Regent-block clearing bench."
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
    empty_rail = %{count: 0, rows: []}
    base_rail = Enum.find(assigns.reading.rails, &(&1.id == "base")) || empty_rail
    rh_rail = Enum.find(assigns.reading.rails, &(&1.id == "robinhood")) || empty_rail

    assigns =
      assign(assigns,
        wires: @wires,
        base_rail: base_rail,
        rh_rail: rh_rail,
        order_tiles: @order_tiles,
        cca_bids: @cca_bids
      )

    ~H"""
    <div class="alj-pic">
      <Journey.gpu_stage id="alj-gpu" scene="autolaunch" class="alj-gpu" />

      <svg
        :for={{size, wires} <- @wires}
        class={"alj-wires alj-wires--#{size}"}
        viewBox={wires.view}
        aria-hidden="true"
      >
        <g class="alj-w-base" data-tone="base">
          <Journey.wire name="feed-base" d={wires.feed_base} comet />
        </g>
        <g class="alj-w-rh" data-tone="robinhood">
          <Journey.wire name="feed-rh" d={wires.feed_rh} comet />
        </g>
        <g class="alj-w-cca" data-tone="auction">
          <Journey.wire name="to-cca" d={wires.to_cca} comet />
          <Journey.wire name="out-clear" d={wires.out_clear} comet />
        </g>
        <g class="alj-w-vault" data-tone="vault">
          <Journey.wire name="out-vault" d={wires.out_vault} comet />
        </g>
      </svg>

      <%!-- Open left dual-chain equity trays (zero card walls, pure tactile blocks). --%>
      <div class="alj-tray">
        <div class="alj-bank alj-bank--base" data-tone="base">
          <p class="alj-bank__head">
            <span class="alj-label">Base · 8453</span>
            <span class="alj-tally" data-count>{@base_rail.count}</span>
          </p>
          <div class="alj-tile-grid">
            <span :for={_idx <- @order_tiles} class="alj-tile">
              <span class="alj-tile__flash"></span>
            </span>
          </div>
          <% base_tickers = Enum.map_join(Enum.take(@base_rail.rows, 3), " · ", & &1.note) %>
          <p class="alj-bank__tickers" title={base_tickers}>
            {base_tickers}
          </p>
        </div>

        <% spread_note =
          "#{@reading.pairs_count} #{plural(@reading.pairs_count, "pair", "pairs")} · 2 swaps, no bridge" %>
        <p class="alj-spread-note" data-tone="auction" title={spread_note}>
          <strong data-count>{@reading.pairs_count}</strong> {plural(
            @reading.pairs_count,
            "pair",
            "pairs"
          )} · 2 swaps, no bridge
        </p>

        <div class="alj-bank alj-bank--rh" data-tone="robinhood">
          <p class="alj-bank__head">
            <span class="alj-label">Robinhood · 24/7</span>
            <span class="alj-tally" data-count>{@rh_rail.count}</span>
          </p>
          <div class="alj-tile-grid">
            <span :for={_idx <- @order_tiles} class="alj-tile">
              <span class="alj-tile__flash"></span>
            </span>
          </div>
          <% rh_tickers = Enum.map_join(Enum.take(@rh_rail.rows, 3), " · ", & &1.note) %>
          <p class="alj-bank__tickers" title={rh_tickers}>
            {rh_tickers}
          </p>
        </div>
      </div>

      <%!-- Hero Regent logo cube + swappable non-custodial key cartridge. --%>
      <Journey.cube class="alj-cube" />
      <span class="alj-cart alj-cart--local" data-tone="auction">
        <Journey.lit />
        <span class="alj-cart__label">Wallet / SIWA Key</span>
      </span>
      <span class="alj-cart alj-cart--settled" data-tone="vault">
        <Journey.lit />
        <span class="alj-cart__label">Onchain Settled</span>
      </span>
      <p class="alj-signer-name">
        <span class="alj-signer-name__title">Your Signer</span>
        <span class="alj-signer-name__sub">Non-custodial</span>
      </p>

      <%!-- Open sculptural Uniswap v4 Continuous Clearing Auction chamber. --%>
      <div class="alj-cca" data-tone="auction">
        <Journey.lit />
        <div class="alj-cca__laser">
          <span class="alj-cca__laser-tag">1 Price</span>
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
      <p class="alj-cca-name">v4 CCA Clearing</p>

      <%!-- Open right typographic gauges + animated padlock (zero heavy boxes). --%>
      <div class="alj-gauge alj-gauge--clear" data-tone="auction">
        <span class="alj-label">Clearing</span>
        <span class="alj-gauge__figure">
          <strong>1 Price</strong>
          <span>Zero MEV</span>
        </span>
        <span class="alj-meter">
          <span class="alj-meter__fill alj-meter__fill--clear"></span>
        </span>
      </div>

      <div class="alj-gauge alj-gauge--vault" data-tone="vault">
        <span class="alj-label">Locked LP</span>
        <span class="alj-gauge__figure">
          <svg class="alj-lock-svg" viewBox="0 0 24 24" aria-hidden="true">
            <path
              class="alj-lock__shackle"
              data-lock-part="shackle"
              d="M7 11 V8 C7 5.2 9.2 3 12 3 C14.8 3 17 5.2 17 8 V11"
            />
            <rect class="alj-lock__body" x="4.5" y="11" width="15" height="10" rx="2.5" />
          </svg>
          <strong data-count>{@reading.vaults_count}</strong>
          <span>{plural(@reading.vaults_count, "vault", "vaults")}</span>
        </span>
        <span class="alj-meter">
          <span class="alj-meter__fill alj-meter__fill--vault"></span>
        </span>
      </div>

      <p class="alj-verdict" data-tone="vault">
        <Journey.lit />Locked
      </p>

      <%!-- Chapter 6: Agent Desk pack with companion Regent agent cube + tactile /mcp keycap. --%>
      <div class="alj-pack" data-tone="auction">
        <Journey.lit />
        <span class="alj-label">Agent desk</span>
        <div class="alj-pack__body">
          <Journey.cube class="alj-pack__cube" />
          <div class="alj-pack__meta">
            <span class="alj-pack__title">
              <strong data-count>{@reading.stocks_total}</strong> {plural(
                @reading.stocks_total,
                "listed stock",
                "listed stocks"
              )}
            </span>
            <span class="alj-pack__sub" title="27 MCP tools · Unsigned tx · SSE stream">27 MCP tools · Unsigned tx · SSE stream</span>
          </div>
        </div>
      </div>
      <span class="alj-key">
        <Regent.Icons.icon name="terminal" class="icon" />/mcp
      </span>

      <%!-- Quiet open bottom telemetry strip (data-screen="1..6" preserved). --%>
      <div class="alj-readout">
        <div class="alj-screen" data-screen="1" data-tone="auction">
          <span class="alj-screen__head">
            <span class="alj-label">Custody model</span>
            <span class="alj-screen__badge" data-tone="auction">Non-custodial</span>
          </span>
          <span
            class="alj-screen__copy"
            title="Your wallet or local SIWA agent signs directly — zero pooled custody."
          >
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
            <span class="alj-label">{rail.name} rail</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{rail.count}</span> {rail_unit(
                rail.count,
                rail.unit
              )}
            </span>
          </span>
          <.line row={List.first(rail.rows)} />
        </div>

        <div class="alj-screen" data-screen="5" data-tone="vault">
          <span class="alj-screen__head">
            <span class="alj-label">Locked liquidity</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{@reading.vaults_count}</span>
              {plural(@reading.vaults_count, "Earn vault", "Earn vaults")} · v4 LP locked
            </span>
          </span>
          <span class="alj-line">
            <span
              class="alj-line__title"
              title="Graduated pools lock liquidity & route fees to stakers"
            >Graduated pools lock liquidity &amp; route fees to stakers</span>
            <span class="alj-line__note">0% Earn fee</span>
            <span class="alj-chip" data-tone="vault">Locked</span>
          </span>
        </div>

        <div class="alj-screen alj-screen--pack" data-screen="6" data-tone="auction">
          <span class="alj-screen__head">
            <span class="alj-label">Agent execution</span>
            <span class="alj-screen__count">Hosted MCP, CLI &amp; SSE · Unsigned tx</span>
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
      <span class="alj-line__title" title={@row.title}>{@row.title}</span>
      <span class="alj-line__note" title={@row.note}>{@row.note}</span>
      <span :if={@row.meta} class="alj-line__meta" title={@row.meta}>{@row.meta}</span>
    </span>
    """
  end

  defp plural("1", s, _p), do: s
  defp plural(1, s, _p), do: s
  defp plural(_, _s, p), do: p

  defp rail_unit(count, unit) when count in [1, "1"] and is_binary(unit) do
    case unit do
      "routed stocks" -> "routed stock"
      "24/7 stocks" -> "24/7 stock"
      "dual-chain pairs" -> "dual-chain pair"
      other -> other
    end
  end

  defp rail_unit(_count, unit), do: unit
end
