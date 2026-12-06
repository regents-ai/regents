defmodule RegentsWeb.Autolaunch.Journey do
  @moduledoc """
  Autolaunch's landing page: the scroll journey after the hero and the interactive
  market desk that closes it.

  The journey traces an order from a non-custodial wallet across Autolaunch's three
  onchain rails: Base tokenized stocks, Robinhood Chain 24/7 stocks, and Uniswap v4
  continuous clearing auctions with locked liquidity. Every stock count and market row
  is read from the compiled deployment catalogs already held in memory, with zero
  database calls on mount.
  """

  use Phoenix.Component

  alias Regents.Autolaunch.Earn.Catalog, as: EarnCatalog
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.Journey

  @rows 5

  # The desk's wires, drawn once for wide (640x448) and once for narrow (360x352):
  # the unsigned order to the desk and its signed confirmation back, plus each rail
  # plugged into the settlement rack and hanging loose before its chapter.
  @wires [
    wide: %{
      view: "0 0 640 448",
      order: "M104 168 C104 102 152 52 220 52",
      settled: "M220 52 C152 52 104 102 104 168",
      cables: [
        %{
          id: "base",
          plugged: "M419 143 C322 143 272 216 176 216",
          loose: "M176 216 C236 216 254 294 288 312",
          plug: {288, 312}
        },
        %{
          id: "robinhood",
          plugged: "M419 215 C322 215 272 228 176 228",
          loose: "M176 228 C246 228 270 306 316 322",
          plug: {316, 322}
        },
        %{
          id: "auction",
          plugged: "M419 287 C322 287 272 240 176 240",
          loose: "M176 240 C256 240 292 314 344 328",
          plug: {344, 328}
        }
      ]
    },
    narrow: %{
      view: "0 0 360 352",
      order: "M66 84 C66 52 70 36 80 36",
      settled: "M80 36 C70 36 66 52 66 84",
      cables: [
        %{
          id: "base",
          plugged: "M213 79 C166 79 158 124 116 124",
          loose: "M116 124 C142 124 140 192 150 210",
          plug: {150, 210}
        },
        %{
          id: "robinhood",
          plugged: "M213 133 C166 133 158 136 116 136",
          loose: "M116 136 C146 136 150 200 166 216",
          plug: {166, 216}
        },
        %{
          id: "auction",
          plugged: "M213 187 C166 187 158 148 116 148",
          loose: "M116 148 C150 148 162 206 182 220",
          plug: {182, 220}
        }
      ]
    }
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

  @doc "The Clearing section: six chapters beside the onchain settlement desk."
  def story(assigns) do
    ~H"""
    <Journey.story
      id="clearing"
      hook="AutolaunchJourney"
      title="How it clears"
      lede="From wallet signature to fair-price clearing, locked liquidity, and staker fees."
      class="alj"
    >
      <:chapter index="01" title="Wallet">
        <p>
          Every bid, swap, and launch begins in your own wallet. Autolaunch never holds your keys or takes custody.
        </p>
        <.go href="/autolaunch/portfolio">See portfolio</.go>
      </:chapter>
      <:chapter index="02" title="Base stocks">
        <p>
          Every tokenized stock names its issuer, chain, and contract address up front, routed across Base DEX venues.
        </p>
        <.go href="/autolaunch/stocks?chain=base">Base stocks</.go>
        <.go href="/autolaunch/trade">Open Trade</.go>
      </:chapter>
      <:chapter index="03" title="Robinhood 24/7">
        <p>
          Compare equal-notional Base and Robinhood Chain stock prices side by side. A spread is two single-chain swaps, never a bridge.
        </p>
        <.go href="/autolaunch/stocks?chain=robinhood">Robinhood stocks</.go>
      </:chapter>
      <:chapter index="04" title="Spreads & CCA">
        <p>
          Quote dual-chain spreads across both networks, or bid in Memestock and Revstake continuous clearing auctions where every winning bid pays one clearing price.
        </p>
        <.go href="/autolaunch/auctions">See auctions</.go>
      </:chapter>
      <:chapter index="05" title="Locked & earning">
        <p>
          Graduated pools lock their liquidity in Uniswap v4 for good, routing trading fees to stakers and REGENT staking while Earn compares live vaults at zero fee.
        </p>
        <.go href="/autolaunch/how-it-works#how-it-works-fees">See fees</.go>
        <.go :if={@reading.earn_enabled?} href="/autolaunch/earn">Compare yield</.go>
      </:chapter>
      <:chapter index="06" title="Agents">
        <p>
          Paired agents read live markets over hosted MCP, RSS, and SSE, then prepare unsigned transactions for your wallet to inspect and sign.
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
    assigns = assign(assigns, wires: @wires)

    ~H"""
    <div class="alj-pic">
      <svg
        :for={{size, wires} <- @wires}
        class={"alj-pic__wires alj-pic__wires--#{size}"}
        viewBox={wires.view}
      >
        <Journey.wire name="order" d={wires.order} comet />
        <g class="alj-answer" data-tone="auction">
          <Journey.wire name="pending" d={wires.settled} comet />
        </g>
        <g class="alj-answer" data-tone="vault">
          <Journey.wire name="settled" d={wires.settled} comet />
        </g>
        <g :for={cable <- wires.cables} class="alj-loose" data-mode={cable.id} data-tone={cable.id}>
          <Journey.wire name={cable.id <> "-loose"} d={cable.loose} />
          <circle class="alj-plug" cx={elem(cable.plug, 0)} cy={elem(cable.plug, 1)} r="4.5" />
        </g>
        <g :for={cable <- wires.cables} class="alj-cable" data-mode={cable.id} data-tone={cable.id}>
          <Journey.wire name={cable.id} d={cable.plugged} lit comet />
        </g>
      </svg>

      <div class="alj-intent"><span class="label">Order</span></div>

      <div class="alj-wallet">
        <span class="alj-glow alj-wallet__signing" data-tone="auction" data-lit>
          <Journey.lit />
        </span>
        <span class="alj-glow alj-wallet__locked" data-tone="vault" data-lit>
          <Journey.lit />
        </span>
        <Journey.cube class="alj-wallet__cube" size="3rem" />
        <span class="alj-wallet__name">Wallet</span>
      </div>

      <div class="alj-panel">
        <span class="label alj-panel__name">Autolaunch</span>
        <div :for={rail <- @reading.rails} class="alj-socket" data-mode={rail.id} data-tone={rail.id}>
          <span class="alj-socket__port">
            <span class="alj-glow" data-lit><Journey.lit /></span>
          </span>
          <span class="alj-socket__name">{rail.name}</span>
        </div>
      </div>

      <Journey.stream
        :for={rail <- @reading.rails}
        class="alj-feed"
        data-mode={rail.id}
        data-tone={rail.id}
      />

      <div class="alj-readout">
        <div class="alj-screen" data-screen="1" data-tone="auction">
          <span class="label alj-screen__label">Custody</span>
          <span class="alj-screen__state">Wallet signs</span>
        </div>
        <div
          :for={{rail, n} <- Enum.with_index(@reading.rails, 2)}
          class="alj-screen"
          data-screen={n}
          data-tone={rail.id}
        >
          <span class="alj-screen__head">
            <span class="label alj-screen__label">{rail.name}</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{rail.count}</span> {rail.unit}
            </span>
          </span>
          <.line row={List.first(rail.rows)} />
        </div>
        <div class="alj-screen" data-screen="5" data-tone="vault">
          <span class="alj-screen__head">
            <span class="label alj-screen__label">Liquidity</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{@reading.vaults_count}</span>
              vaults · v4 locked
            </span>
          </span>
          <span class="alj-chip" data-tone="vault">
            <span class="alj-glow" data-lit><Journey.lit /></span> Locked
          </span>
        </div>
        <div class="alj-screen" data-screen="6" data-tone="auction">
          <span class="alj-screen__head">
            <span class="label alj-screen__label">Agent MCP</span>
            <span class="alj-screen__count">
              <span class="alj-screen__figure" data-count>{@reading.stocks_total}</span> listed stocks
            </span>
          </span>
          <span class="alj-line">
            <span class="alj-line__title">Prepare unsigned tx</span>
            <span class="alj-line__note">/mcp · SSE</span>
            <span class="alj-chip">
              <span class="alj-glow" data-lit><Journey.lit /></span> Unsigned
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
