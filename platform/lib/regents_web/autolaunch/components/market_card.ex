defmodule RegentsWeb.Autolaunch.Components.MarketCard do
  @moduledoc false
  use Phoenix.Component

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [chain_chip: 1, chain_icon: 1, link_icon: 1, minimum_warning: 1]

  alias Regents.Autolaunch.{AuctionFigures, StoredImage, Token}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, BidPlaced}

  alias RegentsWeb.Autolaunch.{BidComponent, BidSettlementComponent, HomeMarket, Paths}
  alias RegentsWeb.Autolaunch.{SwapComponent, TokenDisplay, UsdValue}
  alias RegentsWeb.Components.TelemetryCard

  require Phoenix.LiveView

  @own_sites ["autolaunch.sh", "regents.sh"]
  @tips %{
    fdv:
      "What the whole token supply is worth at the price bidders pay right now. It rises as bids push the price up.",
    volume: "Everything bidders have put in so far."
  }
  @state_labels %{
    created: "Opening soon",
    active: "Live",
    ended: "Waiting to finish",
    graduated: "Graduated",
    failed: "Minimum not met"
  }
  @state_tones %{"Live" => "info", "Graduated" => "success", "Minimum not met" => "error"}
  @chain_options [{"all", "All chains"}, {"base", "Base"}, {"robinhood", "Robinhood"}]
  @status_options [
    {"all", "Any status"},
    {"created", "Opening soon"},
    {"active", "Live"},
    {"ended", "Waiting to finish"},
    {"graduated", "Graduated"},
    {"failed", "Minimum not met"}
  ]
  @verified_keys [x: "X", ens: "ENS", github: "GitHub"]
  @art_specs %{
    backed: %{
      px: 640,
      dim: 320,
      srcset: true,
      sizes: "(max-width: 42rem) calc(40vw - 32px), 320px"
    },
    card: %{
      px: 640,
      dim: 320,
      srcset: true,
      sizes: "(max-width: 22rem) calc(100vw - 76px), (max-width: 42rem) calc(50vw - 47px), 320px",
      alt_suffix: " token",
      fb_class: "home-coin__fallback",
      fb_label: "No token image"
    },
    list: %{px: 96, dim: 40, lazy: true},
    detail: %{
      px: 640,
      dim: 240,
      srcset: true,
      sizes: "(max-width: 42rem) 220px, 240px",
      alt_suffix: " token",
      high: true,
      fb_label: "No token image"
    },
    finished: %{px: 160, dim: 72, alt_suffix: " token", fb_label: "No token image"},
    modal: %{px: 160, dim: 56}
  }

  attr :kind, :atom, required: true, values: [:auction, :token]
  attr :record, :map, required: true
  attr :creator_connections, :map, default: %{}
  attr :trade_event, :string, default: nil
  attr :settle, :string, default: nil
  attr :rate, :any, default: nil
  attr :lead, :boolean, default: false
  attr :index, :integer, default: 0

  def explore_card(%{kind: kind, record: rec, rate: rate} = assigns) do
    v = view(kind, rec, assigns.creator_connections)
    assigns = assign(assigns, explore_assigns(kind, rec, v, rate, assigns.trade_event))

    ~H"""
    <article
      class={["home-coin", @v.color && "home-coin--tinted"]}
      style={tint(@v.color)}
      data-tcard
      data-card-tone={if !@v.color, do: TelemetryCard.tone_for(@index)}
      data-card-interactive
    >
      <.card_head v={@v} lead={@lead} />
      <div class="home-coin__metric">
        <TokenDisplay.price :if={@kind == :auction} amount={@v.metric.amount} unit={@v.metric.unit} />
        <.price_figure
          :if={@kind == :token}
          amount={@v.metric.amount}
          unit={@v.metric.unit}
          rate={@rate}
        />
        <span>{if @kind == :auction, do: "Clearing price", else: "Price"}</span>
      </div>
      <p :if={@kind == :token} class="home-coin__figure">Market cap: <span>{@mcap}</span></p>
      <.card_links v={@v} />
      <div :if={@kind == :auction} class="home-coin__figures">
        <div :if={@raise?} class="home-coin__raise">
          <p>
            <span>Bid volume</span>
            <Regent.Primitives.tip id={"volume-#{@f.id}"}>
              <:figure>{@f.volume}</:figure>{tip(:volume)}
            </Regent.Primitives.tip>
            <.minimum_warning id={"short-#{@f.id}"} from={@f.short_from}>
              · below minimum
            </.minimum_warning>
          </p>
        </div>
        <p class="home-coin__floor">
          <span class="visually-hidden">FDV </span>
          <Regent.Primitives.tip id={"fdv-#{@f.id}"}>
            <:figure>{@f.fdv}</:figure>{tip(:fdv, @f.unpriced)}
          </Regent.Primitives.tip>
        </p>
      </div>
      <div class="home-coin__actions">
        <.link
          navigate={@v.path}
          class="rg-button rg-button--secondary home-coin__action"
          aria-label={"Details for #{@v.name}"}
        >
          Details
        </.link>
        <.trade_btn :if={@btn} b={@btn} />
        <Regent.Primitives.button
          :if={@kind == :auction && @settle}
          class="home-coin__action"
          phx-click="open_settlement"
          phx-value-id={@v.record_id}
          aria-label={@settle}
          title={@settle}
        >
          {settle_word(@settle)}
        </Regent.Primitives.button>
      </div>
      <div
        :if={@kind == :auction}
        id={"time-bar-#{@f.id}"}
        class={["home-coin__time", "home-coin__time--#{String.downcase(@v.chain)}"]}
        role="img"
        aria-label={@bar.label}
        title={@bar.label}
        phx-hook=".AuctionTimer"
        data-mode="bar"
        data-opens-at={iso(@bar.opens_at)}
        data-ends-at={iso(@f.ends_at)}
      >
        <span :if={@bar.progress} data-telemetry-bar style={"width: #{@bar.progress}%"}></span>
      </div>
    </article>
    """
  end

  attr :auction, :map, required: true
  attr :rank, :integer, required: true
  attr :rate, :any, default: nil

  def backed_card(assigns) do
    v = view(:auction, assigns.auction, %{})
    assigns = assign(assigns, v: v, f: figures(assigns.auction, assigns.rate))

    ~H"""
    <.link
      navigate={@v.path}
      class="home-backed__card"
      data-card-tone={TelemetryCard.tone_for(max(@rank - 1, 0))}
      data-card-interactive
    >
      <span class="home-backed__art">
        <.token_art image={@v.image} name={@v.name} spec={:backed} high={@rank == 1} />
        <span class="home-backed__rank"><span class="visually-hidden">Rank </span>{@rank}</span>
      </span>
      <span class="home-backed__name">
        <strong title={@v.name}>{@v.name}</strong>
        <span class="home-backed__sep" aria-hidden="true">·</span>
        <small title={@v.symbol}>{@v.symbol}</small>
      </span>
      <span class="home-backed__figures"><span title={"#{@f.volume} raised"}>{@f.volume} raised</span><span>{@v.status}</span></span>
    </.link>
    """
  end

  defp token_art(assigns) do
    s = Map.fetch!(@art_specs, assigns.spec)
    high = Map.get(assigns, :high, Map.get(s, :high, false))
    lazy = Map.get(s, :lazy, assigns.spec in [:backed, :card] and not high)
    alt = if suf = s[:alt_suffix], do: "#{assigns.name}#{suf}", else: ""
    assigns = assign(assigns, s: s, high: high, lazy: lazy, alt: alt)

    ~H"""
    <img
      :if={present?(@image)}
      src={StoredImage.sized(@image, @s.px)}
      srcset={@s[:srcset] && StoredImage.choices(@image)}
      sizes={@s[:sizes]}
      alt={@alt}
      loading={@lazy && "lazy"}
      fetchpriority={@high && "high"}
      decoding="async"
      width={@s.dim}
      height={@s.dim}
      data-img-fallback="monogram"
    />
    <span
      hidden={present?(@image)}
      data-img-fallback-target
      class={@s[:fb_class]}
      aria-hidden={!@s[:fb_label] && "true"}
      aria-label={@s[:fb_label]}
    >
      {AutolaunchHelpers.monogram(@name)}
    </span>
    """
  end

  defp trade_btn(assigns) do
    ~H"""
    <Regent.Primitives.button
      variant={@b.variant}
      class={@b[:class]}
      phx-click={@b.event}
      phx-value-id={@b.id}
      disabled={@b.unavail != nil}
      title={@b.unavail || @b.label}
      aria-label={@b.label}
    >
      {@b.word}
    </Regent.Primitives.button>
    """
  end

  defp card_head(assigns) do
    pair = Enum.join([assigns.v.symbol | List.wrap(assigns.v.metric.unit)], " / ")
    assigns = assign(assigns, :pair, pair)

    ~H"""
    <.link navigate={@v.path} class="home-coin__main">
      <div class="home-coin__art">
        <.token_art image={@v.image} name={@v.name} spec={:card} high={@lead} />
      </div>
      <p class="home-coin__pair">
        <span class="home-coin__ticker" title={@pair}>{@v.symbol}<span :if={@v.metric.unit}> /<wbr /> {@v.metric.unit}</span></span>
        <.chain_chip chain={@v.chain} label={if @v.chain == "Robinhood", do: "RH", else: "Base"} />
      </p>
      <h2 class="home-coin__name" title={@v.name}>{@v.name}</h2>
    </.link>
    """
  end

  defp card_links(assigns) do
    assigns = assign(assigns, :wallet, assigns.v.creator_address && wallet_link(assigns.v))
    ~H'<div class="home-coin__links">
  <.card_socials connections={@v.connections} website={@v.website} wallet={@wallet} />
</div>'
  end

  defp explore_assigns(:auction, rec, v, rate, ev) do
    f = figures(rec, rate)

    [
      v: v,
      f: f,
      bar: time_bar(rec, f),
      raise?: rec.kind == :agent,
      mcap: nil,
      btn:
        action_btn(
          ev,
          v.bid,
          v.record_id,
          "Bid on #{v.name}",
          "Bid",
          "primary",
          "home-coin__action"
        )
    ]
  end

  defp explore_assigns(:token, rec, v, rate, ev),
    do: [
      v: v,
      f: nil,
      bar: nil,
      raise?: false,
      mcap: money(rec.market_cap, rate, v.metric.unit) || "No price yet",
      btn:
        action_btn(ev, v.buy, v.record_id, "Buy #{v.name}", "Buy", "primary", "home-coin__action")
    ]

  defp action_btn(ev, action, id, label, word, variant, class \\ nil)

  defp action_btn(ev, %{unavailable: u}, id, label, word, variant, class)
       when is_binary(ev),
       do: %{
         event: ev,
         id: id,
         unavail: u,
         label: label,
         word: word,
         variant: variant,
         class: class
       }

  defp action_btn(_, _, _, _, _, _, _), do: nil

  defp time_bar(%{state: :created}, f), do: %{progress: 0, opens_at: nil, label: f.status}

  defp time_bar(%{state: :active} = a, %{ends_at: %DateTime{}} = f) do
    label =
      case f.status do
        "Ended" -> "Ended"
        "Ending" -> "Live, ending"
        status -> "Live, #{status} left"
      end

    %{progress: f.progress, opens_at: a.opened_at, label: label}
  end

  defp time_bar(%{state: :active}, f), do: %{progress: nil, opens_at: nil, label: f.status}
  defp time_bar(_, f), do: %{progress: 100, opens_at: nil, label: f.status}

  attr :kind, :string, required: true, values: ["auctions", "tokens"]
  attr :options, :map, required: true

  def list_tools(assigns) do
    o = assigns.options

    assigns =
      assign(assigns,
        verified: o.x or o.ens or o.github,
        chains: @chain_options,
        statuses: @status_options,
        vkeys: @verified_keys
      )

    ~H"""
    <div class="market-list__tools">
      <form
        id={"#{@kind}-filter-form"}
        class="market-list__filters"
        phx-change="filter"
        phx-submit="filter"
      >
        <.filter_select name="chain" label="Chain" opts={@chains} value={@options.chain} />
        <.filter_select
          :if={@kind == "auctions"}
          name="state"
          label="Status"
          opts={@statuses}
          value={@options.state}
        />
        <details
          id={"#{@kind}-verified"}
          class={["rg-pill-select market-list__verified-menu", @verified && "is-active"]}
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
        >
          <summary>Verified</summary>
          <fieldset {RegentsWeb.Motion.panel("menu")}>
            <legend>Creator has verified</legend>
            <label :for={{key, label} <- @vkeys}>
              <input type="hidden" name={key} value="false" />
              <input type="checkbox" name={key} value="true" checked={Map.fetch!(@options, key)} />{label}
            </label>
            <small>Shows {@kind} whose creator has every one you tick.</small>
          </fieldset>
        </details>
      </form>
      <.link
        :if={@options.q != ""}
        patch={HomeMarket.path(@options, %{q: ""}, "/autolaunch/#{@kind}")}
      >Clear “{@options.q}”</.link>
    </div>
    """
  end

  defp filter_select(assigns) do
    ~H"""
    <label class="rg-pill-select">
      <span class="visually-hidden">{@label}</span>
      <select name={@name} aria-label={@label}>
        <option :for={{v, l} <- @opts} value={v} selected={@value == v}>{l}</option>
      </select>
    </label>
    """
  end

  def market_list(%{kind: k} = a) when k in [:auction, "auctions"], do: auction_list(a)
  def market_list(a), do: token_list(a)

  attr :directory_options, :map, default: %{}
  attr :records, :list, required: true
  attr :rates, :any, required: true
  attr :creators, :map, required: true
  attr :loading, :boolean, default: false
  attr :trade_event, :string, default: nil
  attr :settle, :map, default: %{}
  attr :limit, :integer, default: 25
  attr :more_event, :string, default: nil

  def auction_list(assigns) do
    limit = Map.get(assigns, :limit, 25)
    total = length(assigns.records)
    visible_records = Enum.take(assigns.records, limit)

    rows =
      Enum.map(visible_records, fn r ->
        rate = figure_rate(assigns.rates, r)
        v = view(:auction, r, connections_for(r, assigns.creators))

        %{
          v: v,
          f: figures(r, rate),
          rate: rate,
          settle: assigns.settle[r.id],
          path: HomeMarket.path(assigns.directory_options, %{}, v.path)
        }
      end)

    assigns =
      assign(assigns, rows: rows, total_records: total, shown_records: length(visible_records))

    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table market-list__table--auctions">
        <caption class="visually-hidden">Auctions</caption>
        <thead>
          <tr>
            <th scope="col">Token</th>
            <th scope="col"><span class="visually-hidden">Buy or take your bid</span></th>
            <th scope="col">Price</th>
            <th scope="col">
              Raised
              <Regent.Primitives.tip id="auctions-volume" label="About raised">
                {tip(:volume)}
              </Regent.Primitives.tip>
            </th>
            <th scope="col">
              Market cap
              <Regent.Primitives.tip id="auctions-fdv" label="About market cap">
                {tip(:fdv)}
              </Regent.Primitives.tip>
            </th>
            <th scope="col">Status</th>
            <th :if={@trade_event} scope="col"><span class="visually-hidden">Bid</span></th>
            <th scope="col" class="market-list__key">
              <span class="visually-hidden">Raised so far, or the price once finished</span>
            </th>
          </tr>
        </thead>
        <tbody>
          <.auction_row :for={r <- @rows} r={r} ev={@trade_event} />
          <.skeleton_rows
            :if={@loading && @records == []}
            prefix="auctions"
            colspan={if @trade_event, do: "8", else: "7"}
          />
        </tbody>
      </table>
    </div>
    <div :if={@total_records > @shown_records} class="market-list__more">
      <p>
        Showing 1–{AutolaunchHelpers.grouped_int(@shown_records)} of {AutolaunchHelpers.grouped_int(
          @total_records
        )} {AutolaunchHelpers.pluralize(@total_records, "auction", "auctions")}.
      </p>
      <Regent.Primitives.button
        :if={@more_event}
        type="button"
        variant="secondary"
        phx-click={@more_event}
      >
        Show more
      </Regent.Primitives.button>
    </div>
    """
  end

  defp skeleton_rows(assigns) do
    ~H"""
    <tr
      :for={i <- 1..6}
      id={"#{@prefix}-loading-#{i}"}
      class="market-list__skeleton"
      aria-hidden="true"
    >
      <td colspan={@colspan}><span class="loading-block"></span></td>
    </tr>
    """
  end

  defp tip(figure), do: Map.fetch!(@tips, figure)
  defp tip(figure, nil), do: tip(figure)

  defp tip(f, u),
    do: "#{tip(f)} There is no dollar price for #{u} right now, so it is shown in #{u}."

  defp auction_row(%{r: %{v: v} = r, ev: ev} = assigns) do
    assigns =
      assign(assigns,
        v: v,
        f: r.f,
        btn: action_btn(ev, v.bid, v.record_id, "Bid on #{v.name}", "Bid", "secondary")
      )

    ~H"""
    <tr class="market-list__row">
      <.list_token {list_token_attrs(@v, @r.path)} />
      <td class="market-list__quick">
        <.link
          :if={@v.token_path}
          navigate={@v.token_path}
          class="rg-button rg-button--secondary market-list__buy"
          aria-label={"Buy #{@v.name}"}
        >
          <span class="rg-button__label">Buy</span>
        </.link>
        <Regent.Primitives.button
          :if={@r.settle}
          phx-click="open_settlement"
          phx-value-id={@v.record_id}
          aria-label={@r.settle}
        >
          {settle_word(@r.settle)}<span class="market-list__rest">{settle_rest(@r.settle)}</span>
        </Regent.Primitives.button>
      </td>
      <td><.price_figure amount={@v.metric.amount} unit={@v.metric.unit} rate={@r.rate} /></td>
      <td>
        {@f.volume}
        <.minimum_warning id={"short-#{@f.id}"} from={@f.short_from} tag="small">
          Below minimum
        </.minimum_warning>
      </td>
      <td>{@f.fdv}</td>
      <td class="market-list__status"><.status_figure f={@f} chain={@v.chain} /></td>
      <td :if={@ev} class="market-list__action"><.trade_btn :if={@btn} b={@btn} /></td>
      <td class="market-list__key">
        <span :if={@f.state in [:graduated, :failed]}><small>Price</small><.price_figure
          amount={@v.metric.amount}
          unit={@v.metric.unit}
          rate={@r.rate}
        /></span>
        <span :if={@f.state not in [:graduated, :failed]}><small>Raised</small> {@f.volume}</span>
      </td>
    </tr>
    """
  end

  defp settle_parts(s), do: String.split(s, " ", parts: 2)
  defp settle_word(s), do: hd(settle_parts(s))
  defp settle_rest(s), do: settle_parts(s) |> Enum.at(1) |> then(&(&1 && " " <> &1))

  defp byline(v),
    do: [v.creator && "by #{v.creator}", v.age] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")

  attr :directory_options, :map, default: %{}
  attr :records, :list, required: true
  attr :rates, :any, required: true
  attr :creators, :map, required: true
  attr :loading, :boolean, default: false
  attr :trade_event, :string, default: nil
  attr :limit, :integer, default: 25
  attr :more_event, :string, default: nil

  def token_list(assigns) do
    limit = Map.get(assigns, :limit, 25)
    total = length(assigns.records)
    visible_records = Enum.take(assigns.records, limit)

    rows =
      Enum.map(visible_records, fn t ->
        rate = figure_rate(assigns.rates, t.auction)
        v = view(:token, t, connections_for(t, assigns.creators))

        %{
          v: v,
          price: t.price_quote,
          rate: rate,
          mcap: money(t.market_cap, rate, v.metric.unit) || "No price yet",
          btn:
            action_btn(
              assigns.trade_event,
              v.buy,
              v.record_id,
              "Buy #{v.name}",
              "Buy",
              "secondary"
            ),
          path: HomeMarket.path(assigns.directory_options, %{}, v.path)
        }
      end)

    assigns =
      assign(assigns, rows: rows, total_records: total, shown_records: length(visible_records))

    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table market-list__table--tokens">
        <caption class="visually-hidden">Tokens</caption>
        <thead>
          <tr>
            <th scope="col">Token</th><th scope="col">Price</th><th scope="col">Market cap</th>
            <th :if={@trade_event} scope="col"><span class="visually-hidden">Buy</span></th>
          </tr>
        </thead>
        <tbody>
          <tr :for={r <- @rows} class="market-list__row">
            <.list_token {list_token_attrs(r.v, r.path)} />
            <td><.price_figure amount={r.price} unit={r.v.metric.unit} rate={r.rate} /></td>
            <td>{r.mcap}</td>
            <td :if={@trade_event} class="market-list__action">
              <.trade_btn :if={r.btn} b={r.btn} />
            </td>
          </tr>
          <.skeleton_rows
            :if={@loading && @records == []}
            prefix="tokens"
            colspan={if @trade_event, do: "4", else: "3"}
          />
        </tbody>
      </table>
    </div>
    <div :if={@total_records > @shown_records} class="market-list__more">
      <p>
        Showing 1–{AutolaunchHelpers.grouped_int(@shown_records)} of {AutolaunchHelpers.grouped_int(
          @total_records
        )} {AutolaunchHelpers.pluralize(@total_records, "token", "tokens")}.
      </p>
      <Regent.Primitives.button
        :if={@more_event}
        type="button"
        variant="secondary"
        phx-click={@more_event}
      >
        Show more
      </Regent.Primitives.button>
    </div>
    """
  end

  attr :name, :string, required: true
  attr :symbol, :string, required: true
  attr :unit, :string, default: nil
  attr :image, :string, default: nil
  attr :chain, :string, required: true, values: ["Base", "Robinhood"]
  attr :path, :string, default: nil
  attr :detail, :string, default: nil

  def list_token(assigns) do
    ~H"""
    <th scope="row">
      <.link :if={@path} navigate={@path} class="market-list__token"><.list_token_body {assigns} /></.link>
      <span :if={!@path} class="market-list__token"><.list_token_body {assigns} /></span>
    </th>
    """
  end

  defp list_token_body(assigns) do
    assigns = assign_new(assigns, :detail, fn -> nil end)

    ~H"""
    <span class="market-list__art">
      <.token_art image={@image} name={@name} spec={:list} />
      <.chain_icon
        chain={if @chain == "Robinhood", do: :robinhood, else: :base}
        class="market-list__chain"
      />
    </span>
    <span class="market-list__label">
      <span class="market-list__name">
        <strong title={@name}>{@name}</strong>
        <small title={"#{@symbol}#{if @unit, do: " / #{@unit}"}"}><.token_pair
          symbol={@symbol}
          unit={@unit}
        /></small>
      </span>
      <small :if={present?(@detail)} class="market-list__detail" title={@detail}>{@detail}</small>
    </span>
    """
  end

  defp token_pair(assigns),
    do: ~H'{@symbol}<span :if={@unit} class="token-pair__unit"> / {@unit}</span>'

  attr :amount, :string, default: nil
  attr :unit, :string, default: nil
  attr :rate, :any, default: nil

  def price_figure(assigns) do
    p = decimal(assigns.amount)

    assigns =
      assign(assigns, :usd, p && assigns.rate && UsdValue.dollars(Decimal.mult(p, assigns.rate)))

    ~H"""
    <span :if={@usd}>{@usd}</span>
    <TokenDisplay.price :if={!@usd} amount={@amount} unit={@unit} />
    """
  end

  def price_length(amount, unit, rate) do
    with %Decimal{} = p <- decimal(amount), do: p |> money(rate, unit) |> String.length()
  end

  def assign_figure_rates(socket),
    do: Phoenix.LiveView.assign_async(socket, :rates, fn -> {:ok, %{rates: UsdValue.rates()}} end)

  def figure_rate(%{ok?: true, result: rates}, auction), do: UsdValue.auction_rate(rates, auction)
  def figure_rate(_, _), do: nil

  defp list_token_attrs(v, path),
    do: %{
      name: v.name,
      symbol: v.symbol,
      unit: v.metric.unit,
      image: v.image,
      chain: v.chain,
      path: path,
      detail: byline(v)
    }

  defp figures(a, rate),
    do:
      Map.merge(status_map(a.id, a), %{
        fdv: money(a.fdv, rate, a.quote_token_symbol) || "No price yet",
        volume: volume(a),
        unpriced: if(is_nil(rate), do: a.quote_token_symbol),
        short_from: AuctionFigures.minimum_warning_from(a)
      })

  defp status_map(id, a),
    do: %{
      id: id,
      progress: time_progress(a),
      opens_at: live_field(a, :opened_at),
      ends_at: live_field(a, :estimated_end_at),
      status: figure_status(a),
      outcome: outcome(a),
      state: a.state
    }

  defp volume(a),
    do:
      money(a.bid_volume_usd, Decimal.new(1)) || money(a.bid_volume, nil, a.quote_token_symbol) ||
        "Not counted yet"

  def money(amount, rate, unit \\ nil)
  def money(%Decimal{} = amt, nil, unit), do: String.trim("#{TokenDisplay.short(amt)} #{unit}")
  def money(%Decimal{} = amt, rate, _), do: UsdValue.dollars(Decimal.mult(amt, rate))
  def money(_, _, _), do: nil

  defp decimal(v) when is_binary(v) do
    case Decimal.parse(String.trim(v), max_digits: :infinity) do
      {%Decimal{} = d, ""} -> d
      _ -> nil
    end
  end

  defp decimal(_), do: nil

  defp time_progress(%{
         state: :active,
         opened_at: %DateTime{} = o,
         estimated_end_at: %DateTime{} = e
       }) do
    if AutolaunchHelpers.valid_timestamp?(o) and AutolaunchHelpers.valid_timestamp?(e) do
      total = DateTime.diff(e, o)

      if total > 0,
        do:
          DateTime.utc_now()
          |> DateTime.diff(o)
          |> Kernel.*(100)
          |> div(total)
          |> min(100)
          |> max(0)
    end
  end

  defp time_progress(_), do: nil

  defp live_field(%{state: :active} = a, key) do
    case Map.get(a, key) do
      %DateTime{} = dt -> if AutolaunchHelpers.valid_timestamp?(dt), do: dt
      _ -> nil
    end
  end

  defp live_field(_, _), do: nil

  defp figure_status(%{state: :active, estimated_end_at: %DateTime{} = e}) do
    if AutolaunchHelpers.valid_timestamp?(e),
      do: time_left(DateTime.diff(e, DateTime.utc_now())),
      else: state_label(:active)
  end

  defp figure_status(%{state: :graduated} = a), do: ended("Graduated", a)
  defp figure_status(%{state: :failed} = a), do: ended("Minimum not met", a)
  defp figure_status(%{state: s}), do: state_label(s)
  defp time_left(s) when s <= 0, do: "Ended"
  defp time_left(s) when s < 60, do: "Ending"

  defp time_left(s) do
    {days, rest} = {div(s, 86_400), "#{div(rem(s, 86_400), 3600)}h #{div(rem(s, 3600), 60)}m"}
    if days > 0, do: "#{AutolaunchHelpers.grouped_int(days)}d #{rest}", else: rest
  end

  defp ended(label, %{estimated_end_at: %DateTime{} = e}) do
    if AutolaunchHelpers.valid_timestamp?(e), do: "#{label} #{ended_ago(e)}", else: label
  end

  defp ended(label, _), do: label
  defp outcome(%{state: :graduated}), do: %{fill: 100, label: "Graduated"}
  defp outcome(%{state: :failed}), do: %{fill: nil, label: "Minimum not met"}
  defp outcome(_), do: nil
  defp iso(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp iso(_), do: nil

  attr :id, :string, required: true
  attr :auction, :map, required: true

  def auction_status(assigns) do
    a = assigns.auction
    assigns = assign(assigns, f: status_map(assigns.id, a), chain: chain_name(a.chain_id))
    ~H"<.status_figure f={@f} chain={@chain} />"
  end

  defp status_figure(assigns) do
    ~H"""
    <span
      :if={@f.ends_at}
      id={"time-left-#{@f.id}"}
      phx-hook=".AuctionTimer"
      data-mode="left"
      data-opens-at={iso(@f.opens_at)}
      data-ends-at={iso(@f.ends_at)}
    >
      <span
        class={["auction-figures__time", "auction-figures__time--#{String.downcase(@chain)}"]}
        aria-hidden="true"
      >
        <span :if={@f.progress} style={"width: #{@f.progress}%"}></span>
      </span>
      <small>{@f.status}</small>
    </span>
    <span :if={@f.outcome} class="auction-outcome" data-state={@f.state} title={@f.status}>
      <span class="auction-figures__time" aria-hidden="true">
        <span :if={@f.outcome.fill} style={"width: #{@f.outcome.fill}%"}></span>
      </span>
      <small><Regent.Icons.icon :if={@f.state == :graduated} name="check" />{@f.outcome.label}</small>
    </span>
    <span :if={!@f.ends_at && !@f.outcome} class="auction-state" data-state={@f.state}>{@f.status}</span>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".AuctionTimer">
      const timers = new Set()
      let sharedInterval = null

      function stopIfEmpty() {
        if (timers.size === 0 && sharedInterval !== null) {
          clearInterval(sharedInterval)
          sharedInterval = null
        }
      }

      function renderTimer(el) {
        if (!el.dataset.endsAt) return false
        const end = Date.parse(el.dataset.endsAt), open = Date.parse(el.dataset.opensAt)
        if (Number.isNaN(end)) return false
        const now = Date.now()
        const fill = el.dataset.mode === "bar" ? el.firstElementChild : el.querySelector(".auction-figures__time > span")
        if (now >= end) {
          if (el.dataset.mode === "bar") {
            el.setAttribute("aria-label", "Ended"); el.title = "Ended"
          } else {
            const small = el.querySelector("small")
            if (small) small.textContent = "Ended"
          }
          if (fill && open < end) fill.style.width = "100%"
          return false
        }
        const mins = Math.floor((end - now) / 60000)
        const d = Math.floor(mins / 1440), rest = `${Math.floor((mins % 1440) / 60)}h ${mins % 60}m`
        const span = d > 0 ? `${d.toLocaleString()}d ${rest}` : rest
        if (el.dataset.mode === "bar") {
          const l = mins === 0 ? "Live, ending" : `Live, ${span} left`
          el.setAttribute("aria-label", l); el.title = l
        } else {
          const small = el.querySelector("small")
          if (small) small.textContent = mins === 0 ? "Ending" : span
        }
        if (fill && open < end) fill.style.width = `${Math.min(Math.max((now - open) / (end - open), 0), 1) * 100}%`
        return true
      }

      function syncTimer(el) {
        if (renderTimer(el)) {
          timers.add(el)
          if (sharedInterval === null) sharedInterval = setInterval(tickAll, 1000)
        } else {
          timers.delete(el)
          stopIfEmpty()
        }
      }

      function tickAll() {
        for (const el of timers) {
          if (!el.isConnected || !renderTimer(el)) timers.delete(el)
        }
        stopIfEmpty()
      }

      export default {
        mounted() { syncTimer(this.el) },
        updated() { syncTimer(this.el) },
        destroyed() {
          timers.delete(this.el)
          stopIfEmpty()
        }
      }
    </script>
    """
  end

  attr :record, :map, required: true
  attr :trade_path, :string, default: nil
  attr :status, :string, default: nil
  slot :price_note

  def detail_card(assigns) do
    v = view(:auction, assigns.record, %{})
    assigns = assign(assigns, v: v, shown: assigns.status || v.status)

    ~H"""
    <section
      id="coin-overview"
      class={["market-identity", @v.color && "market-identity--tinted"]}
      style={tint(@v.color)}
      phx-hook={@v.color && "ImageGradient"}
      aria-label="Coin overview"
    >
      <canvas
        :if={@v.color}
        id="coin-overview-gradient"
        class="market-identity__gradient"
        phx-update="ignore"
        aria-hidden="true"
      ></canvas>
      <div class="market-identity__image">
        <.token_art image={@v.image} name={@v.name} spec={:detail} />
      </div>
      <div class="market-identity__body">
        <p class="market-identity__symbol">
          <.token_pair symbol={@v.symbol} unit={@v.metric.unit} />
        </p>
        <div class="market-identity__meta">
          <.chain_chip chain={@v.chain} label={@v.chain} />
          <Regent.Primitives.status
            tone={state_tone(@shown)}
            class={if @shown == "Graduated", do: "market-graduated"}
          >
            {@shown}
          </Regent.Primitives.status>
          <span :if={@v.age}>{@v.age}</span>
        </div>
        <div class="market-identity__price">
          <span>{@v.metric_label}</span>
          <TokenDisplay.price
            amount={@v.metric.amount}
            unit={@v.metric.unit}
            fallback={@v.metric.empty}
          />
          {render_slot(@price_note)}
        </div>
        <.link
          :if={@trade_path}
          navigate={@trade_path}
          class="rg-button rg-button--primary market-identity__trade"
        >
          <span class="rg-button__label">Trade {@v.symbol}
          <span class="market-identity__trade-arrow" aria-hidden="true">→</span></span>
        </.link>
        <p :if={!@trade_path && present?(@v.description)} class="market-identity__description">
          {@v.description}
        </p>
      </div>
    </section>
    """
  end

  attr :auction, :map, required: true
  attr :market_cap, :any, required: true
  attr :connections, :map, default: nil
  attr :rate, :any, default: nil

  def finished_auction(assigns) do
    a = assigns.auction
    rate = if assigns.rate == :test_network, do: nil, else: assigns.rate
    sym = a.quote_token_symbol

    assigns =
      assign(assigns,
        v: view(:auction, a, assigns.connections),
        volume: volume(a),
        starting: money(a.fdv, rate, sym) || "No price yet",
        current: money(assigns.market_cap, rate, sym) || "No price yet"
      )

    ~H"""
    <section
      id="auction-finished"
      class={["auction-finished", @v.color && "auction-finished--tinted"]}
      style={tint(@v.color)}
      aria-labelledby="auction-finished-title"
    >
      <div class="auction-finished__next">
        <h2 id="auction-finished-title">Auction is Finished</h2>
        <.link navigate={@v.token_path} class="rg-button rg-button--primary auction-finished__go">
          <span class="rg-button__label">Buy, claim or sell {@v.symbol}</span>
        </.link>
      </div>
      <div class="auction-finished__token">
        <span class="auction-finished__art"><.token_art
          image={@v.image}
          name={@v.name}
          spec={:finished}
        /></span>
        <div class="auction-finished__who">
          <p class="auction-finished__name">
            <strong>{@v.name}</strong>
            <span class="auction-finished__pair"><.token_pair
              symbol={@v.symbol}
              unit={@v.metric.unit}
            /></span>
          </p>
          <.creator auction={@auction} connections={@connections} class="auction-finished__creator" />
          <.card_socials connections={@v.connections} website={@v.website} />
        </div>
      </div>
      <dl class="auction-finished__figures">
        <div>
          <dt>Total bid volume</dt><dd>{@volume}</dd>
        </div>
        <div>
          <dt>
            Starting market cap
            <Regent.Primitives.tip id="auction-finished-starting" label="About starting market cap">
              The auction's final price times the token's whole supply.
            </Regent.Primitives.tip>
          </dt>
          <dd>{@starting}</dd>
        </div>
        <div>
          <dt>Current market cap</dt><dd>{@current}</dd>
        </div>
      </dl>
    </section>
    """
  end

  defp card_socials(assigns) do
    conns =
      Enum.map(
        assigns.connections,
        &social(
          &1.kind,
          &1.url,
          &1.handle,
          "#{&1.label} #{&1.handle}",
          &1.handle,
          "noopener noreferrer"
        )
      )

    web =
      if l = web_link(assigns[:website]),
        do: [social(:web, l.url, l.label, nil, l.label, "noopener noreferrer nofollow")],
        else: []

    wal =
      if w = assigns[:wallet],
        do: [
          social(
            :wallet,
            w.url,
            nil,
            "Creator wallet #{w.short}",
            w.address,
            "noopener noreferrer"
          )
        ],
        else: []

    assigns = assign(assigns, :links, Enum.take(conns ++ web ++ wal, 6))

    ~H"""
    <div :if={@links != []} class="launchpad-card__socials" aria-label="Creator links">
      <a
        :for={l <- @links}
        href={l.url}
        title={l.title}
        aria-label={l.label}
        target="_blank"
        rel={l.rel}
      >
        <.link_icon kind={l.icon} /><span :if={l.text}>{l.text}</span>
      </a>
    </div>
    """
  end

  defp social(icon, url, text, label, title, rel),
    do: %{icon: icon, url: url, text: text, label: label, title: title, rel: rel}

  defp wallet_link(%{creator_address: addr, chain: chain}) do
    net = if chain == "Robinhood", do: :robinhood, else: :base

    %{
      address: addr,
      short: RegentFormat.short_address(addr),
      url: BidPlaced.address_url(net, addr)
    }
  end

  defp view(:auction, a, conns) do
    shared_view(a, a.id, conns, %{
      name: a.title,
      symbol: a.token_symbol,
      description: present(a.summary, "Auction details are recorded onchain."),
      image: a.image,
      color: a.image_color,
      website: a.website,
      status: state_label(a.state),
      metric_label: "Clearing price",
      metric: metric(a.current_clearing_price, a.quote_token_symbol, "No price yet"),
      path: Paths.auction(a),
      token_path: if(a.state == :graduated, do: Paths.token(a)),
      age: auction_age(a),
      bid:
        if(a.state not in [:ended, :graduated, :failed],
          do: %{unavailable: closed_before_deployment()}
        )
    })
  end

  defp view(:token, %{auction: a} = token, conns) do
    rh? = RobinhoodLab.chain?(a.chain_id)
    pres = Token.presentation(token)
    unit = if rh?, do: a.quote_token_symbol, else: SwapComponent.entry_symbol(a)

    shared_view(a, token.id, conns, %{
      name: pres.name,
      symbol: pres.symbol,
      description: present(pres.summary, "Graduated token"),
      image: pres.image,
      color: pres.image_color,
      website: pres.website,
      status: "Graduated",
      metric_label: "Price",
      metric: metric(token.price_quote, unit, "No price yet"),
      path: Paths.token(a),
      age: ago(Map.get(token, :graduated_at) || Map.get(token, :inserted_at)),
      buy: if(!rh?, do: %{unavailable: closed_before_deployment()})
    })
  end

  defp shared_view(a, id, conns, extra),
    do:
      Map.merge(
        %{
          creator: creator_text(a, conns),
          creator_address: a.creator_address,
          connections: connection_list(conns),
          record_id: id,
          chain: chain_name(a.chain_id)
        },
        extra
      )

  def creator_name(auction, connections) do
    case connection_list(connections) do
      [a | _] -> %{text: a.handle, url: a.url, title: "#{a.label} #{a.handle}, ownership checked"}
      [] -> creator_wallet(auction)
    end
  end

  defp creator_wallet(%{creator_address: addr, chain_id: cid}) when is_binary(addr) do
    chain = if RobinhoodLab.chain?(cid), do: :robinhood, else: :base

    %{
      text: RegentFormat.short_address(addr),
      url: BidPlaced.address_url(chain, addr),
      title: addr
    }
  end

  defp creator_wallet(_), do: nil

  attr :auction, :map, required: true
  attr :connections, :map, default: nil
  attr :class, :string, default: nil

  def creator(assigns) do
    assigns = assign(assigns, :name, creator_name(assigns.auction, assigns.connections))

    ~H"""
    <p :if={@name} class={["creator-label", @class]}>
      by
      <a href={@name.url} title={@name.title} target="_blank" rel="noopener noreferrer">{@name.text}</a>
    </p>
    """
  end

  defp chain_name(cid), do: if(RobinhoodLab.chain?(cid), do: "Robinhood", else: "Base")
  defp creator_text(a, conns), do: with(%{text: t} <- creator_name(a, conns), do: t)
  def connections_for(record, creators), do: AutolaunchHelpers.connections_for(record, creators)
  def state_label(state), do: Map.fetch!(@state_labels, state)
  defp state_tone(status), do: Map.get(@state_tones, status, "neutral")

  defp closed_before_deployment,
    do: if(Regents.Autolaunch.Prelaunch.read_only?(), do: "Opens soon")

  defp tint(nil), do: nil
  defp tint(color), do: "--image-color: #{color}"

  defp metric(amt, unit, empty),
    do: %{amount: present(amt, nil), unit: present(unit, nil), empty: empty}

  def connection_list(conns) when is_map(conns) do
    [:x, :profile, :company, :ens, :github]
    |> Enum.flat_map(&connection(&1, Map.get(conns, &1)))
    |> Enum.uniq_by(& &1.url)
  end

  def connection_list(_), do: []

  defp connection(key, %{username: name} = entry) when is_binary(name) and name != "" do
    if Map.has_key?(entry, :verified_at) and not match?(%DateTime{}, entry.verified_at) do
      []
    else
      {kind, label, base, pfx} =
        case key do
          :ens -> {:ens, "ENS", "https://app.ens.domains/", ""}
          :github -> {:github, "GitHub", "https://github.com/", ""}
          :company -> {:x, "Company X", "https://x.com/", "@"}
          _ -> {:x, "X", "https://x.com/", "@"}
        end

      [
        %{
          kind: kind,
          username: name,
          label: label,
          handle: pfx <> name,
          url: base <> URI.encode_www_form(name)
        }
      ]
    end
  end

  defp connection(_, _), do: []

  defp ended_ago(end_at) do
    if AutolaunchHelpers.valid_timestamp?(end_at) do
      now = DateTime.utc_now()
      RegentFormat.relative_time(Enum.min([end_at, now], DateTime), now)
    end
  end

  defp ago(nil), do: nil

  defp ago(at) do
    if AutolaunchHelpers.valid_timestamp?(at),
      do: RegentFormat.relative_time(at, DateTime.utc_now())
  end

  defp auction_age(%{state: s, estimated_end_at: %DateTime{} = e})
       when s in [:ended, :graduated, :failed] do
    if text = ended_ago(e), do: "Ended #{text}"
  end

  defp auction_age(a), do: ago(Map.get(a, :inserted_at) || Map.get(a, :opened_at))

  def web_link(url) when is_binary(url) do
    case URI.parse(String.trim(url)) do
      %URI{scheme: s, host: h} = uri when s in ["http", "https"] and h not in [nil, ""] ->
        host = String.downcase(h)

        if !Enum.any?(@own_sites, &(host == &1 or String.ends_with?(host, "." <> &1))),
          do: %{
            url: URI.to_string(uri),
            label: String.trim_leading(h, "www.") <> String.trim_trailing(uri.path || "", "/")
          }

      _ ->
        nil
    end
  end

  def web_link(_), do: nil
  defp present?(v), do: is_binary(v) and String.trim(v) != ""
  defp present(v, fallback), do: if(present?(v), do: v, else: fallback)

  attr :id, :string, required: true
  attr :token, :map, required: true
  attr :direction, :atom, default: :buy, values: [:buy, :sell]
  attr :authenticated, :boolean, default: false
  attr :current_human_id, :integer, default: nil
  attr :session_lease, :map, default: nil
  attr :portfolio, :boolean, default: true

  def swap_modal(assigns) do
    a = assigns.token.auction
    rh? = RobinhoodLab.chain?(a.chain_id)
    p = Token.presentation(assigns.token)

    comp =
      modal_comp(SwapComponent, assigns,
        launch: %{chain: if(rh?, do: :robinhood, else: :base), auction: a},
        symbol: p.symbol,
        image: p.image,
        currency: if(rh?, do: a.quote_token_symbol, else: SwapComponent.entry_symbol(a)),
        start_direction: assigns.direction,
        portfolio: assigns.portfolio
      )

    assigns = assign(assigns, p: p, comp: comp)

    ~H"""
    <.modal_window id={@id} record_id={@token.id} close_label="Close swap form">
      <:title>
        <h2 id={@id <> "-title"}>Trade <span class="ticker">{@p.symbol}</span></h2>
      </:title>
      <div
        id={@id <> "-buttons"}
        phx-hook="SiteButtons"
        phx-mounted={Phoenix.LiveView.JS.ignore_attributes("data-input")}
      >
        <.live_component {@comp} />
      </div>
    </.modal_window>
    """
  end

  def tradable?(%{auction: a}, rh_swap?),
    do:
      if(RobinhoodLab.chain?(a.chain_id),
        do: rh_swap?,
        else: not is_nil(SwapComponent.entry_symbol(a))
      )

  attr :id, :string, required: true
  attr :auction, :map, required: true
  attr :authenticated, :boolean, default: false
  attr :current_human_id, :integer, default: nil
  attr :session_lease, :map, default: nil
  attr :page, :atom, default: nil, values: [nil, :portfolio]

  def bid_modal(assigns) do
    assigns =
      assign(assigns,
        comp: modal_comp(BidComponent, assigns, auction: assigns.auction, page: assigns.page),
        record_id: assigns.auction.id,
        close_label: "Close bid form",
        verb: "Bid on"
      )

    auction_modal(assigns)
  end

  attr :id, :string, required: true
  attr :auction, :map, required: true
  attr :ended, :string, default: nil
  attr :stake_path, :string, default: nil
  attr :authenticated, :boolean, default: false
  attr :current_human_id, :integer, default: nil
  attr :session_lease, :map, default: nil
  attr :page, :atom, default: nil, values: [nil, :portfolio]
  attr :observed, :integer, required: true

  def robinhood_bid_modal(assigns) do
    a = assigns.auction

    assigns =
      assign(assigns,
        comp:
          modal_comp(BidComponent, assigns,
            chain: :robinhood,
            auction: a.auction_address,
            launch: a,
            ended: assigns.ended,
            stake_path: assigns.stake_path,
            token_symbol: a.token_symbol,
            page: assigns.page,
            observed: assigns.observed
          ),
        record_id: a.id,
        close_label: "Close bid form",
        verb: if(assigns.ended, do: "Your bids on", else: "Bid on")
      )

    auction_modal(assigns)
  end

  attr :id, :string, required: true
  attr :position, :map, required: true
  attr :authenticated, :boolean, default: false
  attr :current_human_id, :integer, default: nil
  attr :session_lease, :map, default: nil

  def settlement_modal(assigns) do
    assigns =
      assign(assigns,
        comp: modal_comp(BidSettlementComponent, assigns, position: assigns.position),
        auction: assigns.position.auction,
        record_id: assigns.position.id,
        close_label: "Close",
        verb: "Your bid on"
      )

    auction_modal(assigns)
  end

  defp auction_modal(assigns) do
    ~H"""
    <.modal_window id={@id} record_id={@record_id} close_label={@close_label}>
      <:title><.modal_title id={@id <> "-title"} auction={@auction} verb={@verb} /></:title>
      <.live_component {@comp} />
    </.modal_window>
    """
  end

  defp modal_comp(mod, a, extra) do
    Map.new(
      [
        module: mod,
        id: a.id <> "-input",
        authenticated: a.authenticated,
        current_human_id: a.current_human_id,
        session_lease: a.session_lease
      ] ++ extra
    )
  end

  defp modal_window(assigns) do
    ~H"""
    <dialog
      id={@id}
      class="token-swap-modal"
      phx-hook="AutolaunchSwapDialog"
      {RegentsWeb.Motion.panel("sheet", ["open"])}
      data-record-id={@record_id}
      aria-labelledby={@id <> "-title"}
      aria-modal="true"
    >
      <header class="token-swap-modal__header">
        {render_slot(@title)}
        <Regent.Primitives.button variant="quiet" data-close-swap aria-label={@close_label}>Close</Regent.Primitives.button>
      </header>
      {render_slot(@inner_block)}
    </dialog>
    """
  end

  defp modal_title(assigns) do
    ~H"""
    <div class="token-swap-modal__title">
      <span class="token-swap-modal__art"><.token_art
        image={@auction.image}
        name={@auction.title}
        spec={:modal}
      /></span>
      <h2 id={@id}>{@verb} <span class="token-name">{@auction.title}</span></h2>
    </div>
    """
  end
end
