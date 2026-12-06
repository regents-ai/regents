defmodule RegentsWeb.Autolaunch.Components.MarketCard do
  @moduledoc false
  use Phoenix.Component

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [chain_chip: 1, chain_icon: 1, link_icon: 1, minimum_warning: 1]

  alias Regents.Autolaunch.{AuctionFigures, StoredImage, Token}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, BidPlaced}

  alias RegentsWeb.Autolaunch.{
    BidComponent,
    BidSettlementComponent,
    HomeMarket,
    Paths,
    SwapComponent,
    TokenDisplay,
    UsdValue
  }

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

  attr :kind, :atom, required: true, values: [:auction, :token]
  attr :record, :map, required: true
  attr :creator_connections, :map, default: %{}
  attr :trade_event, :string, default: nil
  attr :settle, :string, default: nil
  attr :rate, :any, default: nil
  attr :lead, :boolean, default: false

  def explore_card(%{kind: :auction} = assigns) do
    figures = figures(assigns.record, assigns.rate)

    assigns =
      assign(assigns,
        view: view(:auction, assigns.record, assigns.creator_connections),
        figures: figures,
        bar: time_bar(assigns.record, figures),
        raise?: assigns.record.kind == :agent
      )

    ~H"""
    <article class={["home-coin", @view.color && "home-coin--tinted"]} style={tint(@view.color)}>
      <.card_head view={@view} lead={@lead} />
      <div class="home-coin__metric">
        <TokenDisplay.price amount={@view.metric.amount} unit={@view.metric.unit} /><span>Clearing price</span>
      </div>
      <.card_links view={@view} />
      <div class="home-coin__figures">
        <div :if={@raise?} class="home-coin__raise">
          <p>
            <span>Bid volume</span>
            <Regent.Primitives.tip id={"volume-#{@figures.id}"}>
              <:figure>{@figures.volume}</:figure>{tip(:volume)}
            </Regent.Primitives.tip>
            <.minimum_warning id={"short-#{@figures.id}"} from={@figures.short_from}>
              · below minimum
            </.minimum_warning>
          </p>
        </div>
        <p class="home-coin__floor">
          <span class="visually-hidden">FDV </span><Regent.Primitives.tip id={"fdv-#{@figures.id}"}>
            <:figure>{@figures.fdv}</:figure>{tip(:fdv, @figures.unpriced)}
          </Regent.Primitives.tip>
        </p>
      </div>
      <div class="home-coin__actions">
        <.link
          navigate={@view.path}
          class="rg-button rg-button--secondary home-coin__action"
          aria-label={"Details for #{@view.name}"}
        >Details</.link>
        <.trade_btn
          :if={@trade_event && @view.bid}
          class="home-coin__action"
          event={@trade_event}
          id={@view.record_id}
          unavailable={@view.bid.unavailable}
          label={"Bid on #{@view.name}"}
        >
          Bid
        </.trade_btn>
        <Regent.Primitives.button
          :if={@settle}
          class="home-coin__action"
          phx-click="open_settlement"
          phx-value-id={@view.record_id}
          aria-label={@settle}
          title={@settle}
        >{settle_word(@settle)}</Regent.Primitives.button>
      </div>
      <div
        id={"time-bar-#{@figures.id}"}
        class={["home-coin__time", "home-coin__time--#{String.downcase(@view.chain)}"]}
        role="img"
        aria-label={@bar.label}
        title={@bar.label}
        phx-hook=".AuctionTimeBar"
        data-opens-at={@bar.opens_at && DateTime.to_iso8601(@bar.opens_at)}
        data-ends-at={@figures.ends_at && DateTime.to_iso8601(@figures.ends_at)}
      >
        <span :if={@bar.progress} style={"width: #{@bar.progress}%"}></span>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".AuctionTimeBar">
        export default {
          mounted() { this.tick() },
          updated() { this.tick() },
          destroyed() { clearTimeout(this.timer) },
          tick() {
            clearTimeout(this.timer)
            if (!this.el.dataset.endsAt) return
            const end = Date.parse(this.el.dataset.endsAt)
            const open = Date.parse(this.el.dataset.opensAt)
            const minutes = Math.max(Math.floor((end - Date.now()) / 60000), 0)
            const d = Math.floor(minutes / 1440)
            const rest = `${Math.floor((minutes % 1440) / 60)}h ${minutes % 60}m`
            const label = minutes === 0 ? "Live, ending" : `Live, ${d > 0 ? `${d}d ${rest}` : rest} left`
            this.el.setAttribute("aria-label", label)
            this.el.title = label
            const fill = this.el.firstElementChild
            if (fill && open < end) {
              fill.style.width = `${Math.min(Math.max((Date.now() - open) / (end - open), 0), 1) * 100}%`
            }
            this.timer = setTimeout(() => this.tick(), 1000 - (Date.now() % 1000))
          }
        }
      </script>
    </article>
    """
  end

  def explore_card(%{kind: :token} = assigns) do
    view = view(:token, assigns.record, assigns.creator_connections)

    assigns =
      assign(assigns,
        view: view,
        market_cap:
          money(assigns.record.market_cap, assigns.rate, view.metric.unit) || "No price yet"
      )

    ~H"""
    <article class={["home-coin", @view.color && "home-coin--tinted"]} style={tint(@view.color)}>
      <.card_head view={@view} lead={@lead} />
      <div class="home-coin__metric">
        <.price_figure amount={@view.metric.amount} unit={@view.metric.unit} rate={@rate} /><span>Price</span>
      </div>
      <p class="home-coin__figure">Market cap: <span>{@market_cap}</span></p>
      <.card_links view={@view} />
      <div class="home-coin__actions">
        <.link
          navigate={@view.path}
          class="rg-button rg-button--secondary home-coin__action"
          aria-label={"Details for #{@view.name}"}
        >Details</.link>
        <.trade_btn
          :if={@trade_event && @view.buy}
          class="home-coin__action"
          event={@trade_event}
          id={@view.record_id}
          unavailable={@view.buy.unavailable}
          label={"Buy #{@view.name}"}
        >
          Buy
        </.trade_btn>
      </div>
    </article>
    """
  end

  attr :auction, :map, required: true
  attr :rank, :integer, required: true
  attr :rate, :any, default: nil

  def backed_card(assigns) do
    assigns =
      assign(assigns,
        view: view(:auction, assigns.auction, %{}),
        figures: figures(assigns.auction, assigns.rate)
      )

    ~H"""
    <.link navigate={@view.path} class="home-backed__card">
      <span class="home-backed__art">
        <img
          :if={present?(@view.image)}
          src={StoredImage.sized(@view.image, 640)}
          srcset={StoredImage.choices(@view.image)}
          sizes="(max-width: 42rem) calc(40vw - 32px), 320px"
          alt=""
          loading={@rank > 1 && "lazy"}
          fetchpriority={@rank == 1 && "high"}
          decoding="async"
          width="320"
          height="320"
        />
        <span :if={!present?(@view.image)} aria-hidden="true">{String.first(@view.name || "?")}</span>
        <span class="home-backed__rank"><span class="visually-hidden">Rank </span>{@rank}</span>
      </span>
      <span class="home-backed__name"><strong>{@view.name}</strong><small>{@view.symbol}</small></span>
      <span class="home-backed__figures"><span>{@figures.volume} raised</span><span>{@view.status}</span></span>
    </.link>
    """
  end

  defp trade_btn(assigns) do
    assigns = assign_new(assigns, :variant, fn -> nil end) |> assign_new(:class, fn -> nil end)

    ~H"""
    <Regent.Primitives.button
      variant={@variant || "primary"}
      class={@class}
      phx-click={@event}
      phx-value-id={@id}
      disabled={@unavailable != nil}
      title={@unavailable}
      aria-label={@label}
    >{render_slot(@inner_block)}</Regent.Primitives.button>
    """
  end

  defp card_head(assigns) do
    assigns =
      assign(
        assigns,
        :pair,
        Enum.join([assigns.view.symbol | List.wrap(assigns.view.metric.unit)], " / ")
      )

    ~H"""
    <.link navigate={@view.path} class="home-coin__main">
      <div class="home-coin__art">
        <img
          :if={present?(@view.image)}
          src={StoredImage.sized(@view.image, 640)}
          srcset={StoredImage.choices(@view.image)}
          sizes="(max-width: 22rem) calc(100vw - 76px), (max-width: 42rem) calc(50vw - 47px), 320px"
          alt={"#{@view.name} token"}
          loading={!@lead && "lazy"}
          fetchpriority={@lead && "high"}
          decoding="async"
          width="320"
          height="320"
        />
        <span :if={!present?(@view.image)} class="home-coin__fallback" aria-label="No token image">{String.first(
          @view.name || "?"
        )}</span>
      </div>
      <p class="home-coin__pair">
        <span class="home-coin__ticker" title={@pair}>{@view.symbol}<span :if={@view.metric.unit}> /<wbr /> {@view.metric.unit}</span></span>
        <.chain_chip
          chain={@view.chain}
          label={if @view.chain == "Robinhood", do: "RH", else: "Base"}
        />
      </p>
      <h2 class="home-coin__name">{@view.name}</h2>
    </.link>
    """
  end

  defp card_links(assigns) do
    assigns = assign(assigns, :wallet, assigns.view.creator_address && wallet_link(assigns.view))

    ~H"""
    <div class="home-coin__links">
      <.card_socials connections={@view.connections} website={@view.website} wallet={@wallet} />
    </div>
    """
  end

  defp time_bar(%{state: :created}, f), do: %{progress: 0, opens_at: nil, label: f.status}

  defp time_bar(%{state: :active} = a, %{ends_at: %DateTime{}} = f),
    do: %{
      progress: f.progress,
      opens_at: a.opened_at,
      label: if(f.status == "Ending", do: "Live, ending", else: "Live, #{f.status} left")
    }

  defp time_bar(%{state: :active}, f), do: %{progress: nil, opens_at: nil, label: f.status}
  defp time_bar(_, f), do: %{progress: 100, opens_at: nil, label: f.status}

  attr :kind, :string, required: true, values: ["auctions", "tokens"]
  attr :options, :map, required: true

  def list_tools(assigns) do
    assigns =
      assign(assigns,
        verified: assigns.options.x or assigns.options.ens or assigns.options.github,
        chain_options: @chain_options,
        status_options: @status_options
      )

    ~H"""
    <div class="market-list__tools">
      <form
        id={"#{@kind}-filter-form"}
        class="market-list__filters"
        phx-change="filter"
        phx-submit="filter"
      >
        <label class="rg-pill-select">
          <span class="visually-hidden">Chain</span>
          <select name="chain" aria-label="Chain">
            <option :for={{v, l} <- @chain_options} value={v} selected={@options.chain == v}>
              {l}
            </option>
          </select>
        </label>
        <label :if={@kind == "auctions"} class="rg-pill-select">
          <span class="visually-hidden">Status</span>
          <select name="state" aria-label="Status">
            <option :for={{v, l} <- @status_options} value={v} selected={@options.state == v}>
              {l}
            </option>
          </select>
        </label>
        <details
          id={"#{@kind}-verified"}
          class={["rg-pill-select market-list__verified-menu", @verified && "is-active"]}
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
        >
          <summary>Verified</summary>
          <fieldset {RegentsWeb.Motion.panel("menu")}>
            <legend>Creator has verified</legend>
            <label :for={{key, label} <- [x: "X", ens: "ENS", github: "GitHub"]}>
              <input type="hidden" name={key} value="false" />
              <input type="checkbox" name={key} value="true" checked={Map.fetch!(@options, key)} />
              {label}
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

  attr :directory_options, :map, default: %{}
  attr :records, :list, required: true
  attr :rates, :any, required: true
  attr :creators, :map, required: true
  attr :loading, :boolean, default: false
  attr :trade_event, :string, default: nil
  attr :settle, :map, default: %{}

  def auction_list(assigns) do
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
          <.auction_list_row
            :for={record <- @records}
            directory_options={@directory_options}
            view={view(:auction, record, connections_for(record, @creators))}
            figures={figures(record, figure_rate(@rates, record))}
            rate={figure_rate(@rates, record)}
            trade_event={@trade_event}
            settle={@settle[record.id]}
          />
          <.skeleton_rows
            :if={@loading && @records == []}
            prefix="auctions"
            colspan={if @trade_event, do: "8", else: "7"}
          />
        </tbody>
      </table>
    </div>
    """
  end

  defp skeleton_rows(assigns) do
    ~H"""
    <tr
      :for={index <- 1..6}
      id={"#{@prefix}-loading-#{index}"}
      class="market-list__skeleton"
      aria-hidden="true"
    >
      <td colspan={@colspan}><span class="loading-block"></span></td>
    </tr>
    """
  end

  defp tip(figure), do: Map.fetch!(@tips, figure)
  defp tip(figure, nil), do: tip(figure)

  defp tip(figure, unit),
    do:
      "#{tip(figure)} There is no dollar price for #{unit} right now, so it is shown in #{unit}."

  defp auction_list_row(assigns) do
    ~H"""
    <tr class="market-list__row">
      <.list_token
        name={@view.name}
        symbol={@view.symbol}
        unit={@view.metric.unit}
        image={@view.image}
        chain={@view.chain}
        path={HomeMarket.path(@directory_options, %{}, @view.path)}
        detail={byline(@view)}
      />
      <td class="market-list__quick">
        <.link
          :if={@view.token_path}
          navigate={@view.token_path}
          class="rg-button rg-button--secondary market-list__buy"
          aria-label={"Buy #{@view.name}"}
        ><span class="rg-button__label">Buy</span></.link>
        <Regent.Primitives.button
          :if={@settle}
          phx-click="open_settlement"
          phx-value-id={@view.record_id}
          aria-label={@settle}
        >{settle_word(@settle)}<span class="market-list__rest">{settle_rest(@settle)}</span></Regent.Primitives.button>
      </td>
      <td><.price_figure amount={@view.metric.amount} unit={@view.metric.unit} rate={@rate} /></td>
      <td>
        {@figures.volume}
        <.minimum_warning id={"short-#{@figures.id}"} from={@figures.short_from} tag="small">
          Below minimum
        </.minimum_warning>
      </td>
      <td>{@figures.fdv}</td>
      <td class="market-list__status"><.status_figure figures={@figures} chain={@view.chain} /></td>
      <td :if={@trade_event} class="market-list__action">
        <.trade_btn
          :if={@view.bid}
          variant="secondary"
          event={@trade_event}
          id={@view.record_id}
          unavailable={@view.bid.unavailable}
          label={"Bid on #{@view.name}"}
        >
          Bid
        </.trade_btn>
      </td>
      <td class="market-list__key">
        <span :if={@figures.state in [:graduated, :failed]}><small>Price</small>
        <.price_figure amount={@view.metric.amount} unit={@view.metric.unit} rate={@rate} /></span>
        <span :if={@figures.state not in [:graduated, :failed]}><small>Raised</small> {@figures.volume}</span>
      </td>
    </tr>
    """
  end

  defp settle_word(s), do: s |> String.split(" ", parts: 2) |> hd()

  defp settle_rest(s) do
    case String.split(s, " ", parts: 2) do
      [_, rest] -> " " <> rest
      [_] -> nil
    end
  end

  defp byline(v),
    do: [v.creator && "by #{v.creator}", v.age] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")

  attr :directory_options, :map, default: %{}
  attr :records, :list, required: true
  attr :rates, :any, required: true
  attr :creators, :map, required: true
  attr :loading, :boolean, default: false
  attr :trade_event, :string, default: nil

  def token_list(assigns) do
    ~H"""
    <div class="market-list__scroll">
      <table class="market-list__table market-list__table--tokens">
        <caption class="visually-hidden">Tokens</caption>
        <thead>
          <tr>
            <th scope="col">Token</th>
            <th scope="col">Price</th>
            <th scope="col">Market cap</th>
            <th :if={@trade_event} scope="col"><span class="visually-hidden">Buy</span></th>
          </tr>
        </thead>
        <tbody>
          <.token_list_row
            :for={token <- @records}
            directory_options={@directory_options}
            token={token}
            connections={connections_for(token, @creators)}
            rate={figure_rate(@rates, token.auction)}
            trade_event={@trade_event}
          />
          <.skeleton_rows
            :if={@loading && @records == []}
            prefix="tokens"
            colspan={if @trade_event, do: "4", else: "3"}
          />
        </tbody>
      </table>
    </div>
    """
  end

  defp token_list_row(assigns) do
    view = view(:token, assigns.token, assigns.connections)

    assigns =
      assign(assigns,
        view: view,
        market_cap:
          money(assigns.token.market_cap, assigns.rate, view.metric.unit) || "No price yet"
      )

    ~H"""
    <tr class="market-list__row">
      <.list_token
        name={@view.name}
        symbol={@view.symbol}
        unit={@view.metric.unit}
        image={@view.image}
        chain={@view.chain}
        path={HomeMarket.path(@directory_options, %{}, @view.path)}
        detail={byline(@view)}
      />
      <td><.price_figure amount={@token.price_quote} unit={@view.metric.unit} rate={@rate} /></td>
      <td>{@market_cap}</td>
      <td :if={@trade_event} class="market-list__action">
        <.trade_btn
          :if={@view.buy}
          variant="secondary"
          event={@trade_event}
          id={@view.record_id}
          unavailable={@view.buy.unavailable}
          label={"Buy #{@view.name}"}
        >
          Buy
        </.trade_btn>
      </td>
    </tr>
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
      <.link :if={@path} navigate={@path} class="market-list__token"><.list_token_contents {assigns} /></.link>
      <span :if={!@path} class="market-list__token"><.list_token_contents {assigns} /></span>
    </th>
    """
  end

  defp list_token_contents(assigns) do
    assigns = assign_new(assigns, :detail, fn -> nil end)

    ~H"""
    <span class="market-list__art">
      <img
        :if={present?(@image)}
        src={StoredImage.sized(@image, 96)}
        alt=""
        loading="lazy"
        decoding="async"
        width="40"
        height="40"
      />
      <span :if={!present?(@image)} aria-hidden="true">{String.first(@name || "?")}</span>
      <.chain_icon
        chain={if @chain == "Robinhood", do: :robinhood, else: :base}
        class="market-list__chain"
      />
    </span>
    <span class="market-list__label">
      <span class="market-list__name">
        <strong>{@name}</strong>
        <small><.token_pair symbol={@symbol} unit={@unit} /></small>
      </span>
      <small :if={present?(@detail)} class="market-list__detail">{@detail}</small>
    </span>
    """
  end

  defp token_pair(assigns) do
    ~H"""
    {@symbol}<span :if={@unit} class="token-pair__unit"> / {@unit}</span>
    """
  end

  attr :amount, :string, default: nil
  attr :unit, :string, default: nil
  attr :rate, :any, default: nil

  def price_figure(assigns) do
    price = decimal(assigns.amount)

    assigns =
      assign(
        assigns,
        :usd,
        price && assigns.rate && UsdValue.dollars(Decimal.mult(price, assigns.rate))
      )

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

  defp figures(a, rate) do
    %{
      fdv: money(a.fdv, rate, a.quote_token_symbol) || "No price yet",
      volume: volume(a),
      unpriced: if(is_nil(rate), do: a.quote_token_symbol),
      short_from: AuctionFigures.minimum_warning_from(a),
      progress: time_progress(a),
      opens_at: live_field(a, :opened_at),
      ends_at: live_field(a, :estimated_end_at),
      status: figure_status(a),
      outcome: outcome(a),
      state: a.state,
      id: a.id
    }
  end

  defp volume(a),
    do:
      money(a.bid_volume_usd, Decimal.new(1)) || money(a.bid_volume, nil, a.quote_token_symbol) ||
        "Not counted yet"

  def money(amount, rate, unit \\ nil)

  def money(%Decimal{} = amount, nil, unit),
    do: String.trim("#{TokenDisplay.short(amount)} #{unit}")

  def money(%Decimal{} = amount, rate, _), do: UsdValue.dollars(Decimal.mult(amount, rate))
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

  defp time_progress(_), do: nil
  defp live_field(%{state: :active} = a, key), do: if(match?(%DateTime{}, a[key]), do: a[key])
  defp live_field(_, _), do: nil

  defp figure_status(%{state: :active, estimated_end_at: %DateTime{} = e}),
    do: time_left(max(DateTime.diff(e, DateTime.utc_now()), 0))

  defp figure_status(%{state: :graduated} = a), do: ended("Graduated", a)
  defp figure_status(%{state: :failed} = a), do: ended("Minimum not met", a)
  defp figure_status(%{state: s}), do: state_label(s)
  defp time_left(s) when s < 60, do: "Ending"

  defp time_left(s) do
    days = div(s, 86_400)
    rest = "#{div(rem(s, 86_400), 3600)}h #{div(rem(s, 3600), 60)}m"
    if days > 0, do: "#{days}d #{rest}", else: rest
  end

  defp ended(label, %{estimated_end_at: %DateTime{} = e}), do: "#{label} #{ended_ago(e)}"
  defp ended(label, _), do: label
  defp outcome(%{state: :graduated}), do: %{fill: 100, label: "Graduated"}
  defp outcome(%{state: :failed}), do: %{fill: nil, label: "Minimum not met"}
  defp outcome(_), do: nil

  attr :id, :string, required: true
  attr :auction, :map, required: true

  def auction_status(assigns) do
    a = assigns.auction

    assigns =
      assign(assigns,
        figures: %{
          id: assigns.id,
          progress: time_progress(a),
          opens_at: live_field(a, :opened_at),
          ends_at: live_field(a, :estimated_end_at),
          status: figure_status(a),
          outcome: outcome(a),
          state: a.state
        },
        chain: if(RobinhoodLab.chain?(a.chain_id), do: "Robinhood", else: "Base")
      )

    ~H"""
    <.status_figure figures={@figures} chain={@chain} />
    """
  end

  defp status_figure(assigns) do
    ~H"""
    <span
      :if={@figures.ends_at}
      id={"time-left-#{@figures.id}"}
      phx-hook=".AuctionTimeLeft"
      data-opens-at={@figures.opens_at && DateTime.to_iso8601(@figures.opens_at)}
      data-ends-at={DateTime.to_iso8601(@figures.ends_at)}
    >
      <span
        class={["auction-figures__time", "auction-figures__time--#{String.downcase(@chain)}"]}
        aria-hidden="true"
      >
        <span :if={@figures.progress} style={"width: #{@figures.progress}%"}></span>
      </span>
      <small>{@figures.status}</small>
    </span>
    <.outcome_figure :if={@figures.outcome} figures={@figures} />
    <span
      :if={!@figures.ends_at && !@figures.outcome}
      class="auction-state"
      data-state={@figures.state}
    >{@figures.status}</span>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".AuctionTimeLeft">
      export default {
        mounted() { this.tick() },
        updated() { this.tick() },
        destroyed() { clearTimeout(this.timer) },
        tick() {
          clearTimeout(this.timer)
          const end = Date.parse(this.el.dataset.endsAt)
          const open = Date.parse(this.el.dataset.opensAt)
          const minutes = Math.max(Math.floor((end - Date.now()) / 60000), 0)
          const d = Math.floor(minutes / 1440)
          const rest = `${Math.floor((minutes % 1440) / 60)}h ${minutes % 60}m`
          this.el.querySelector("small").textContent = minutes === 0 ? "Ending" : d > 0 ? `${d}d ${rest}` : rest
          const fill = this.el.querySelector(".auction-figures__time > span")
          if (fill && open < end) {
            fill.style.width = `${Math.min(Math.max((Date.now() - open) / (end - open), 0), 1) * 100}%`
          }
          this.timer = setTimeout(() => this.tick(), 1000 - (Date.now() % 1000))
        }
      }
    </script>
    """
  end

  defp outcome_figure(assigns) do
    ~H"""
    <span class="auction-outcome" data-state={@figures.state} title={@figures.status}>
      <span class="auction-figures__time" aria-hidden="true">
        <span :if={@figures.outcome.fill} style={"width: #{@figures.outcome.fill}%"}></span>
      </span>
      <small><Regent.Icons.icon :if={@figures.state == :graduated} name="check" />{@figures.outcome.label}</small>
    </span>
    """
  end

  attr :record, :map, required: true
  attr :trade_path, :string, default: nil
  attr :status, :string, default: nil
  slot :price_note

  def detail_card(assigns) do
    view = view(:auction, assigns.record, %{})
    shown_status = assigns.status || view.status
    assigns = assign(assigns, view: view, shown_status: shown_status)

    ~H"""
    <section
      id="coin-overview"
      class={["market-identity", @view.color && "market-identity--tinted"]}
      style={tint(@view.color)}
      phx-hook={@view.color && "ImageGradient"}
      aria-label="Coin overview"
    >
      <canvas
        :if={@view.color}
        id="coin-overview-gradient"
        class="market-identity__gradient"
        phx-update="ignore"
        aria-hidden="true"
      ></canvas>
      <div class="market-identity__image">
        <img
          :if={present?(@view.image)}
          src={StoredImage.sized(@view.image, 640)}
          srcset={StoredImage.choices(@view.image)}
          sizes="(max-width: 42rem) 220px, 240px"
          alt={"#{@view.name} token"}
          width="240"
          height="240"
          fetchpriority="high"
          decoding="async"
        />
        <span :if={!present?(@view.image)} aria-label="No token image">{String.first(
          @view.name || "?"
        )}</span>
      </div>
      <div class="market-identity__body">
        <p class="market-identity__symbol">
          <.token_pair symbol={@view.symbol} unit={@view.metric.unit} />
        </p>
        <div class="market-identity__meta">
          <.chain_chip chain={@view.chain} label={@view.chain} />
          <Regent.Primitives.status
            tone={state_tone(@shown_status)}
            class={if @shown_status == "Graduated", do: "market-graduated"}
          >
            {@shown_status}
          </Regent.Primitives.status>
          <span :if={@view.age}>{@view.age}</span>
        </div>
        <div class="market-identity__price">
          <span>{@view.metric_label}</span><TokenDisplay.price
            amount={@view.metric.amount}
            unit={@view.metric.unit}
            fallback={@view.metric.empty}
          />
          {render_slot(@price_note)}
        </div>
        <.link
          :if={@trade_path}
          navigate={@trade_path}
          class="rg-button rg-button--primary market-identity__trade"
        ><span class="rg-button__label">Trade {@view.symbol}
        <span class="market-identity__trade-arrow" aria-hidden="true">→</span></span></.link>
        <p :if={!@trade_path && present?(@view.description)} class="market-identity__description">
          {@view.description}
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

    assigns =
      assign(assigns,
        view: view(:auction, a, assigns.connections),
        volume: volume(a),
        starting: money(a.fdv, rate, a.quote_token_symbol) || "No price yet",
        current: money(assigns.market_cap, rate, a.quote_token_symbol) || "No price yet"
      )

    ~H"""
    <section
      id="auction-finished"
      class={["auction-finished", @view.color && "auction-finished--tinted"]}
      style={tint(@view.color)}
      aria-labelledby="auction-finished-title"
    >
      <div class="auction-finished__next">
        <h2 id="auction-finished-title">Auction is Finished</h2>
        <.link navigate={@view.token_path} class="rg-button rg-button--primary auction-finished__go"><span class="rg-button__label">Buy, claim or sell {@view.symbol}</span></.link>
      </div>
      <div class="auction-finished__token">
        <span class="auction-finished__art">
          <img
            :if={present?(@view.image)}
            src={StoredImage.sized(@view.image, 160)}
            alt={"#{@view.name} token"}
            width="72"
            height="72"
            decoding="async"
          />
          <span :if={!present?(@view.image)} aria-label="No token image">{String.first(
            @view.name || "?"
          )}</span>
        </span>
        <div class="auction-finished__who">
          <p class="auction-finished__name">
            <strong>{@view.name}</strong>
            <span class="auction-finished__pair"><.token_pair
              symbol={@view.symbol}
              unit={@view.metric.unit}
            /></span>
          </p>
          <.creator
            auction={@auction}
            connections={@connections}
            class="auction-finished__creator"
          />
          <.card_socials connections={@view.connections} website={@view.website} />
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

  attr :connections, :list, required: true
  attr :website, :string, default: nil
  attr :wallet, :map, default: nil

  defp card_socials(assigns) do
    conns =
      Enum.map(assigns.connections, fn c ->
        %{
          icon: c.kind,
          url: c.url,
          text: c.handle,
          label: "#{c.label} #{c.handle}",
          title: c.handle,
          rel: "noopener noreferrer"
        }
      end)

    web =
      case web_link(assigns.website) do
        nil ->
          []

        l ->
          [
            %{
              icon: :web,
              url: l.url,
              text: l.label,
              label: nil,
              title: l.label,
              rel: "noopener noreferrer nofollow"
            }
          ]
      end

    wal =
      case assigns.wallet do
        nil ->
          []

        w ->
          [
            %{
              icon: :wallet,
              url: w.url,
              text: nil,
              label: "Creator wallet #{w.short}",
              title: w.address,
              rel: "noopener noreferrer"
            }
          ]
      end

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
      ><.link_icon kind={l.icon} /><span :if={l.text}>{l.text}</span></a>
    </div>
    """
  end

  defp wallet_link(%{creator_address: addr, chain: chain}),
    do: %{
      address: addr,
      short: RegentFormat.short_address(addr),
      url: BidPlaced.address_url(if(chain == "Robinhood", do: :robinhood, else: :base), addr)
    }

  defp view(:auction, a, conns) do
    %{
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
      creator: creator_text(a, conns),
      creator_address: a.creator_address,
      age: auction_age(a),
      connections: connection_list(conns),
      bid:
        if(a.state not in [:ended, :graduated, :failed],
          do: %{unavailable: closed_before_deployment()}
        ),
      record_id: a.id,
      chain: if(RobinhoodLab.chain?(a.chain_id), do: "Robinhood", else: "Base")
    }
  end

  defp view(:token, %{auction: a} = token, conns) do
    rh? = RobinhoodLab.chain?(a.chain_id)
    pres = Token.presentation(token)
    unit = if rh?, do: a.quote_token_symbol, else: SwapComponent.entry_symbol(a)

    %{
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
      creator: creator_text(a, conns),
      creator_address: a.creator_address,
      age: ago(Map.get(token, :graduated_at) || Map.get(token, :inserted_at)),
      connections: connection_list(conns),
      buy: if(!rh?, do: %{unavailable: closed_before_deployment()}),
      record_id: token.id,
      chain: if(rh?, do: "Robinhood", else: "Base")
    }
  end

  def creator_name(auction, connections) do
    case connection_list(connections) do
      [a | _] ->
        %{text: a.handle, url: a.url, title: "#{a.label} #{a.handle}, ownership checked"}

      [] ->
        creator_wallet(auction)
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

  defp creator_text(a, conns), do: with(%{text: t} <- creator_name(a, conns), do: t)
  def connections_for(record, creators), do: AutolaunchHelpers.connections_for(record, creators)
  def state_label(state), do: Map.fetch!(@state_labels, state)
  defp state_tone(status), do: Map.get(@state_tones, status, "neutral")

  defp closed_before_deployment,
    do: if(Regents.Autolaunch.Prelaunch.read_only?(), do: "Opens soon")

  defp tint(nil), do: nil
  defp tint(color), do: "--image-color: #{color}"

  defp metric(amount, unit, empty),
    do: %{amount: present(amount, nil), unit: present(unit, nil), empty: empty}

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
      {kind, label, base, handle} =
        case key do
          :ens -> {:ens, "ENS", "https://app.ens.domains/", name}
          :github -> {:github, "GitHub", "https://github.com/", name}
          :company -> {:x, "Company X", "https://x.com/", "@" <> name}
          _ -> {:x, "X", "https://x.com/", "@" <> name}
        end

      [
        %{
          kind: kind,
          username: name,
          label: label,
          handle: handle,
          url: base <> URI.encode_www_form(name)
        }
      ]
    end
  end

  defp connection(_, _), do: []

  defp ended_ago(end_at) do
    now = DateTime.utc_now()
    RegentFormat.relative_time(Enum.min([end_at, now], DateTime), now)
  end

  defp ago(nil), do: nil
  defp ago(at), do: RegentFormat.relative_time(at, DateTime.utc_now())

  defp auction_age(%{state: s, estimated_end_at: %DateTime{} = e})
       when s in [:ended, :graduated, :failed],
       do: "Ended #{ended_ago(e)}"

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

    pool =
      if RobinhoodLab.chain?(a.chain_id),
        do: %{launch: %{chain: :robinhood, auction: a}, currency: a.quote_token_symbol},
        else: %{launch: %{chain: :base, auction: a}, currency: SwapComponent.entry_symbol(a)}

    assigns = assign(assigns, presentation: Token.presentation(assigns.token), pool: pool)

    ~H"""
    <.modal_window id={@id} record_id={@token.id} close_label="Close swap form">
      <:title>
        <h2 id={@id <> "-title"}>Trade <span class="ticker">{@presentation.symbol}</span></h2>
      </:title>
      <div
        id={@id <> "-buttons"}
        phx-hook="SiteButtons"
        phx-mounted={Phoenix.LiveView.JS.ignore_attributes("data-input")}
      >
        <.live_component
          module={SwapComponent}
          id={@id <> "-input"}
          launch={@pool.launch}
          symbol={@presentation.symbol}
          image={@presentation.image}
          currency={@pool.currency}
          start_direction={@direction}
          authenticated={@authenticated}
          current_human_id={@current_human_id}
          session_lease={@session_lease}
          portfolio={@portfolio}
        />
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
    ~H"""
    <.modal_window id={@id} record_id={@auction.id} close_label="Close bid form">
      <:title>
        <.modal_auction_title id={@id <> "-title"} auction={@auction}>Bid on</.modal_auction_title>
      </:title>
      <.live_component
        module={BidComponent}
        id={@id <> "-input"}
        auction={@auction}
        page={@page}
        authenticated={@authenticated}
        current_human_id={@current_human_id}
        session_lease={@session_lease}
      />
    </.modal_window>
    """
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
    ~H"""
    <.modal_window id={@id} record_id={@auction.id} close_label="Close bid form">
      <:title>
        <.modal_auction_title id={@id <> "-title"} auction={@auction}>
          {if @ended, do: "Your bids on", else: "Bid on"}
        </.modal_auction_title>
      </:title>
      <.live_component
        module={BidComponent}
        chain={:robinhood}
        id={@id <> "-input"}
        auction={@auction.auction_address}
        launch={@auction}
        ended={@ended}
        stake_path={@stake_path}
        token_symbol={@auction.token_symbol}
        page={@page}
        observed={@observed}
        authenticated={@authenticated}
        current_human_id={@current_human_id}
        session_lease={@session_lease}
      />
    </.modal_window>
    """
  end

  attr :id, :string, required: true
  attr :position, :map, required: true
  attr :authenticated, :boolean, default: false
  attr :current_human_id, :integer, default: nil
  attr :session_lease, :map, default: nil

  def settlement_modal(assigns) do
    ~H"""
    <.modal_window id={@id} record_id={@position.id} close_label="Close">
      <:title>
        <.modal_auction_title id={@id <> "-title"} auction={@position.auction}>
          Your bid on
        </.modal_auction_title>
      </:title>
      <.live_component
        module={BidSettlementComponent}
        id={@id <> "-input"}
        position={@position}
        authenticated={@authenticated}
        current_human_id={@current_human_id}
        session_lease={@session_lease}
      />
    </.modal_window>
    """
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

  defp modal_auction_title(assigns) do
    ~H"""
    <div class="token-swap-modal__title">
      <span class="token-swap-modal__art">
        <img
          :if={@auction.image}
          src={StoredImage.sized(@auction.image, 160)}
          alt=""
          decoding="async"
          width="56"
          height="56"
        />
        <span :if={!@auction.image} aria-hidden="true">{String.first(@auction.title)}</span>
      </span>
      <h2 id={@id}>{render_slot(@inner_block)} <span class="token-name">{@auction.title}</span></h2>
    </div>
    """
  end
end
