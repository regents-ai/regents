defmodule RegentsWeb.Autolaunch.Components.AuctionNext do
  @moduledoc false
  use Phoenix.Component
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [minimum_warning: 1]
  alias Phoenix.LiveView.JS

  alias Regents.Autolaunch.{
    AuctionBook,
    AuctionFigures,
    AuctionSnapshot,
    BidActions,
    BidPrice,
    LaunchChain
  }

  alias Regents.Autolaunch.Stocks.Amounts
  alias RegentsWeb.Autolaunch.Components.BidPlaced
  alias RegentsWeb.Autolaunch.TokenDisplay

  @million Decimal.new(1_000_000)
  @all_mps 10_000_000
  @rungs 8
  @bid_reach Decimal.new(4)
  @handle_floor_steps 24
  @next_prices 3
  @steps [
    created: "Created",
    open: "Bidding open",
    ended: "Bidding ended",
    finishing: "Finishing",
    pool_ready: "Pool ready"
  ]
  @status_words %{
    done: ", done",
    current: ", now",
    failed: ", the auction ended here",
    next: ", still to come"
  }
  @standings %{
    {:in, false} => "Above the price: buying at the price every block",
    {:sharing, false} => "At the price: shares what higher bids leave",
    {:outbid, false} => "Below the price: no longer buying",
    {:in, true} => "Above the final price: bought every block",
    {:sharing, true} => "At the final price: shared what higher bids left",
    {:outbid, true} => "Below the final price: stopped buying"
  }

  attr :stage, :atom, required: true
  attr :facts, :map, required: true

  def stage_rail(assigns) do
    assigns = assign(assigns, :steps, rail(assigns.stage))

    ~H"""
    <div class="auction-next-stage">
      <ol class="auction-next-rail" aria-label="Where this auction is">
        <li
          :for={{{_, label, status}, i} <- Enum.with_index(@steps, 1)}
          class="auction-next-rail__step"
          data-status={status}
          aria-current={status == :current && "step"}
        >
          <span class="auction-next-rail__mark" aria-hidden="true">{mark(status, i)}</span>
          <span class="auction-next-rail__label">{label}<span class="visually-hidden">{status_word(
            status
          )}</span></span>
        </li>
      </ol>
      <dl class="auction-next-facts" aria-label="What bidders can do now">
        <div data-on={to_string(@facts.refunds_open == true)}>
          <dt>Refunds</dt><dd>{if @facts.refunds_open, do: "Open", else: "Not open"}</dd>
        </div>
        <div data-on={to_string(@facts.claims_open == true)}>
          <dt>Claims</dt><dd>{if @facts.claims_open, do: "Open", else: "Not yet"}</dd>
        </div>
        <div data-on={to_string(@facts.liquidity_locked == true)}>
          <dt>
            Pool liquidity
            <Regent.Primitives.tip id="auction-next-locked-tip" label="About pool liquidity">
              Whether every position of the auction's pool is held by the locker, so its liquidity cannot be pulled.
            </Regent.Primitives.tip>
          </dt>
          <dd>{locked_word(@facts.liquidity_locked)}</dd>
        </div>
      </dl>
    </div>
    """
  end

  defp status_word(status), do: Map.fetch!(@status_words, status)
  defp locked_word(true), do: "Locked"
  defp locked_word(false), do: "Not locked"
  defp locked_word(nil), do: "No pool yet"

  defp rail(:failed),
    do:
      Enum.map(Enum.take(@steps, 3), fn {k, l} -> {k, l, :done} end) ++
        [{:failed, "Minimum not reached", :failed}]

  defp rail(stage) do
    current = Enum.find_index(@steps, &(elem(&1, 0) == stage))

    Enum.with_index(@steps, fn {k, l}, i ->
      {k, l,
       cond do
         i < current -> :done
         i == current -> :current
         true -> :next
       end}
    end)
  end

  defp mark(:done, _), do: "✓"
  defp mark(:failed, _), do: "!"
  defp mark(_, i), do: i

  attr :snapshot, :map, required: true
  attr :auction, :map, required: true
  attr :raised, :string, default: nil
  attr :symbol, :string, required: true
  attr :token_symbol, :string, required: true
  attr :chain, :atom, required: true

  def figures(assigns) do
    assigns =
      assign(assigns,
        ends_at: ends_at(assigns.snapshot, assigns.chain),
        short_from: AuctionFigures.minimum_warning_from(assigns.auction)
      )

    ~H"""
    <dl class="auction-next-figures">
      <div class="auction-next-figure">
        <dt>
          {if @ends_at, do: "Price now", else: "Final price"} · per 1M {@token_symbol}
          <Regent.Primitives.tip id="auction-next-price-tip" label="About the price">
            {if @ends_at,
              do:
                "The auction starts at a floor price and goes up over time, with each block clearing at the highest price where demand exceeds supply.",
              else:
                "The price the last block of bidding cleared at. Every winning bid pays this price for its tokens."}
          </Regent.Primitives.tip>
        </dt>
        <dd>
          <strong
            id="auction-next-price"
            class="auction-next-figure__value"
            phx-hook="MotionCount"
            data-variant={RegentsWeb.Motion.standard("count")}
          >
            <TokenDisplay.price amount={per_million(@snapshot.clearing)} unit={@symbol} />
          </strong>
          <Regent.Primitives.disclosure
            id="auction-next-exact"
            summary="Exact"
            class="auction-next-figure__note"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <p><TokenDisplay.price amount={@snapshot.clearing} unit={@symbol} /> per token.</p>
            <p>Read from the chain at block {grouped(@snapshot.block.number)}.</p>
            <p>{ending(@snapshot)}</p>
          </Regent.Primitives.disclosure>
        </dd>
      </div>
      <div :if={@raised} class="auction-next-figure">
        <dt>Raised</dt>
        <dd>
          <strong
            id="auction-next-raised"
            class="auction-next-figure__value"
            phx-hook="MotionCount"
            data-variant={RegentsWeb.Motion.standard("count")}
          >
            <TokenDisplay.price amount={@raised} unit={@symbol} />
          </strong>
          <span class="auction-next-figure__note">Spent by bids so far.</span>
        </dd>
      </div>
      <div class="auction-next-figure">
        <dt>{if @ends_at, do: "Bidding ends", else: "Bidding ended"}</dt>
        <dd>
          <strong
            :if={@ends_at}
            id="auction-next-countdown"
            class="auction-next-figure__value"
            phx-hook=".Countdown"
            phx-update="ignore"
            data-ends-at={@ends_at}
          >
            {countdown(@ends_at - System.os_time(:millisecond))}
          </strong>
          <strong :if={!@ends_at} class="auction-next-figure__value">Ended</strong>
          <span class="auction-next-figure__block">Block {grouped(@snapshot.blocks.end)}</span>
          <span class="auction-next-figure__short">
            <.minimum_warning id="auction-next-minimum" from={@short_from}>
              Below the
              <TokenDisplay.price amount={AuctionFigures.minimum_units(@auction)} unit={@symbol} />
              minimum
              <Regent.Primitives.tip id="auction-next-minimum-tip" label="About the minimum">
                If bidding ends below the minimum, every bidder can withdraw their whole bid.
              </Regent.Primitives.tip>
            </.minimum_warning>
          </span>
        </dd>
      </div>
    </dl>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Countdown">
      const pad = (value) => String(value).padStart(2, "0")
      const words = (left) => {
        if (left <= 0) return "Ending now"
        const minutes = Math.floor(left / 60000)
        if (minutes < 1) return "Under 1m"
        const days = Math.floor(minutes / 1440)
        const hours = Math.floor((minutes % 1440) / 60)
        const rest = minutes % 60
        if (days > 0) return `${days}d ${pad(hours)}h ${pad(rest)}m`
        if (hours > 0) return `${hours}h ${pad(rest)}m`
        return `${rest}m`
      }
      export default {
        mounted() { this.tick(); this.timer = setInterval(() => this.tick(), 1000) },
        destroyed() { clearInterval(this.timer) },
        tick() {
          const text = words(Number(this.el.dataset.endsAt) - Date.now())
          if (this.el.textContent !== text) this.el.textContent = text
        }
      }
    </script>
    """
  end

  defp ends_at(%{clock: c, blocks: %{end: f}}, _) when c >= f, do: nil

  defp ends_at(%{clock: c, blocks: %{end: f}}, chain),
    do: System.os_time(:millisecond) + round(LaunchChain.seconds(chain, f - c) * 1000)

  defp countdown(left) when left <= 0, do: "Ending now"

  defp countdown(left) do
    m = div(left, 60_000)
    {d, h, r} = {div(m, 1440), div(rem(m, 1440), 60), rem(m, 60)}

    cond do
      m < 1 -> "Under 1m"
      d > 0 -> "#{d}d #{pad(h)}h #{pad(r)}m"
      h > 0 -> "#{h}h #{pad(r)}m"
      true -> "#{r}m"
    end
  end

  defp pad(v), do: v |> Integer.to_string() |> String.pad_leading(2, "0")

  defp ending(%{clock: c, blocks: %{end: f}}) when c >= f,
    do: "The auction's clock is at block #{grouped(c)}."

  defp ending(%{clock: c, blocks: %{end: f}}),
    do: "#{grouped(f - c)} blocks away. The time is estimated from block times."

  attr :id, :string, required: true

  def how_to_bid(assigns) do
    ~H"""
    <section id={@id} class="auction-next-card auction-next-howto" aria-labelledby={"#{@id}-title"}>
      <header class="auction-next-card__head">
        <h2 id={"#{@id}-title"}>Bidding</h2>
      </header>
      <ul class="auction-next-howto__list">
        <li>You set a total budget and the max price you would pay for a token.</li>
        <li>Your budget is spread across all remaining blocks and spent over time, like a TWAP.</li>
        <li>
          Each block where the price is below your max price, part of your budget buys tokens. Once the price passes your max price, the rest stops buying.
        </li>
      </ul>
      <p class="auction-next-howto__advice">
        <strong>Bid early with your real max budget and your real max price.</strong>
        Your max price means you never buy a single token above what you are willing to pay, and
        waiting only gets you a worse average price. Everyone buys at the same rates, with no
        advantage for advanced users or MEV bots.
      </p>
      <.link navigate="/autolaunch/how-it-works#how-it-works-auction" class="auction-next-link">How the auction works</.link>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :snapshot, :map, required: true
  attr :points, :list, required: true
  attr :bids, :list, default: []
  attr :draft, :string, default: nil
  attr :at, :integer, default: nil
  attr :symbol, :string, required: true
  attr :token_symbol, :string, required: true

  def filmstrip(assigns) do
    assigns =
      assign(assigns,
        film: film(assigns),
        ended: assigns.snapshot.clock >= assigns.snapshot.blocks.end
      )

    ~H"""
    <section id={@id} class="auction-next-card auction-next-film" aria-labelledby={"#{@id}-title"}>
      <header class="auction-next-film__head">
        <h2 id={"#{@id}-title"}>Price</h2>
        <p class="auction-next-film__subtitle">Per 1M {@token_symbol}</p>
      </header>
      <p class="auction-next-lead">
        {if @ended,
          do:
            "The line is the price each block recorded; the bars are the supply each stage releases.",
          else:
            "The line is the price each block recorded, the dashed line is your max price, and the bars are the supply each stage releases."}
      </p>
      <div class="auction-next-film__plot">
        <span class="auction-next-film__axis auction-next-film__axis--top"><TokenDisplay.price
          amount={per_million(@film.top)}
          unit={@symbol}
        /></span>
        <span class="auction-next-film__axis auction-next-film__axis--zero">0</span>
        <div class="auction-next-film__canvas">
          <svg
            viewBox="0 0 600 200"
            preserveAspectRatio="none"
            role="img"
            aria-labelledby={"#{@id}-summary"}
          >
            <rect
              class="auction-next-film__future"
              x={@film.now_x}
              y="0"
              width={600 - @film.now_x}
              height="200"
            />
            <path :if={@film.area} class="auction-next-film__area" d={@film.area} />
            <path
              :if={@film.line}
              class="auction-next-film__price"
              d={@film.line}
              vector-effect="non-scaling-stroke"
            />
            <line
              :for={m <- @film.marks}
              class="auction-next-film__bid"
              data-above={to_string(m.above)}
              x1={m.x1}
              x2={m.x2}
              y1={m.y}
              y2={m.y}
              vector-effect="non-scaling-stroke"
            />
            <line
              :if={@film.draft_y}
              class="auction-next-film__draft"
              x1="0"
              x2="600"
              y1={@film.draft_y}
              y2={@film.draft_y}
              vector-effect="non-scaling-stroke"
            />
            <line
              class="auction-next-film__now"
              x1={@film.now_x}
              x2={@film.now_x}
              y1="0"
              y2="200"
              vector-effect="non-scaling-stroke"
            />
            <line
              :if={@film.scrub}
              class="auction-next-film__scrub"
              x1={@film.scrub.x}
              x2={@film.scrub.x}
              y1="0"
              y2="200"
              vector-effect="non-scaling-stroke"
            />
          </svg>
          <span
            :if={@film.scrub}
            class="auction-next-film__dot"
            style={"left: #{@film.scrub.x / 6}%; top: #{@film.scrub.y / 2}%"}
            aria-hidden="true"
          ></span>
        </div>
      </div>
      <p class="auction-next-film__band-label">
        Supply released per block, by schedule stage
        <Regent.Primitives.tip id={"#{@id}-band-tip"} label="About the supply schedule">
          Every CCA bid is split across all blocks for the remaining auction, in step with how much of the supply each block releases.
        </Regent.Primitives.tip>
      </p>
      <svg
        class="auction-next-film__band"
        viewBox="0 0 600 48"
        preserveAspectRatio="none"
        aria-hidden="true"
      >
        <rect
          :for={bar <- @film.bars}
          class={"auction-next-film__bar auction-next-film__bar--#{bar.kind}"}
          x={bar.x}
          y={48 - bar.h}
          width={bar.w}
          height={bar.h}
        />
      </svg>
      <p :for={lump <- @film.lumps} class="auction-next-source">
        Block {grouped(lump.block)} releases {lump.share} of the supply at once.
      </p>
      <div class="auction-next-film__ends">
        <span>Opened · block {grouped(@snapshot.blocks.start)}</span>
        <span>{if @ended, do: "Ended", else: "Ends"} · block {grouped(@snapshot.blocks.end)}</span>
      </div>
      <ul class="auction-next-legend" role="list">
        <li class="auction-next-legend__price">Recorded price</li>
        <li :if={@film.marks != []} class="auction-next-legend__bid">
          Bids' maximum prices
          <Regent.Primitives.tip id={"#{@id}-bids-tip"} label="About the bid marks">
            Each mark is one placed bid's maximum price, at the block it was placed. A mark on the top edge is above the chart.
          </Regent.Primitives.tip>
        </li>
        <li :if={@film.draft_y} class="auction-next-legend__draft">Your draft maximum</li>
        <li
          :if={!@film.draft_y && !@ended}
          class="auction-next-legend__draft auction-next-legend--off"
        >
          Your draft maximum (type one in the bid form)
        </li>
        <li class="auction-next-legend__released">Released so far</li>
        <li :if={!@ended} class="auction-next-legend__upcoming">Still to release</li>
      </ul>
      <form
        :if={@film.count > 0}
        id={"#{@id}-scrub"}
        class="auction-next-film__scrubber"
        phx-change="scrub"
        phx-submit="scrub"
      >
        <label for={"#{@id}-checkpoint"}>Replay the recorded prices
        <span>Price {@film.index + 1} of {@film.count}</span></label>
        <input
          id={"#{@id}-checkpoint"}
          type="range"
          name="checkpoint"
          min="0"
          max={@film.count - 1}
          step="1"
          value={@film.index}
          aria-valuetext={"Price #{@film.index + 1} of #{@film.count}, block #{grouped(@film.scrub.block)}"}
        />
      </form>
      <p id={"#{@id}-summary"} class="auction-next-film__reading" aria-live="polite">
        {summary(@film, @symbol, @token_symbol)}
      </p>
      <p :if={@draft && @film.draft_note} class="auction-next-note" data-tone={@film.draft_note.tone}>
        {@film.draft_note.text}
      </p>
      <button :if={@at} type="button" class="auction-next-link" phx-click="scrub_now">Back to the latest price</button>
      <p class="auction-next-source">
        Prices: each one the auction recorded, from its events on the chain. Schedule: read from the auction at block {grouped(
          @snapshot.block.number
        )}. No future price is drawn.
      </p>
      <Regent.Primitives.disclosure id={"#{@id}-table"} summary="Table">
        <table class="auction-next-table">
          <caption>Recorded prices, per 1M {@token_symbol}</caption>
          <thead>
            <tr>
              <th scope="col">Block</th><th scope="col">Price per 1M</th><th scope="col">
                Sold so far
              </th><th scope="col">Supply released by then</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={p <- @points}>
              <td>{grouped(p.clock_block)}</td>
              <td><TokenDisplay.price amount={per_million(p.clearing_price)} unit={@symbol} /></td>
              <td><TokenDisplay.price amount={plain(p.sold)} unit={@symbol} /></td>
              <td>{share(AuctionSnapshot.released_mps(@snapshot.schedule, p.clock_block))}</td>
            </tr>
          </tbody>
        </table>
        <table class="auction-next-table">
          <caption>Release schedule</caption>
          <thead>
            <tr>
              <th scope="col">Blocks</th><th scope="col">Share of supply per block</th><th scope="col">
                Share of supply in this stage
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={s <- @snapshot.schedule}>
              <td>{grouped(s.from)} to {grouped(s.to)}</td>
              <td>{share(s.mps)}</td>
              <td>{share(s.mps * (s.to - s.from))}</td>
            </tr>
          </tbody>
        </table>
      </Regent.Primitives.disclosure>
    </section>
    """
  end

  defp film(%{snapshot: snap, points: points, bids: bids, draft: draft, at: at}) do
    %{start: start, end: finish} = snap.blocks
    span = max(finish - start, 1)
    x = &Float.round(min(max(&1 - start, 0), span) * 600 / span, 2)
    now = snap.clock |> max(start) |> min(finish)
    steps = Enum.map(points, &{&1.clock_block, &1.clearing_price})
    draft = draft_decimal(draft)

    base =
      Enum.max(
        [exact(snap.clearing) | Enum.map(steps, &elem(&1, 1))] ++ List.wrap(draft),
        Decimal
      )

    top =
      bids
      |> Enum.map(& &1.max_price)
      |> Enum.filter(&Decimal.lt?(&1, Decimal.mult(base, @bid_reach)))
      |> Enum.max(Decimal, fn -> base end)
      |> Decimal.max(base)
      |> Decimal.mult(Decimal.new("1.15"))
      |> then(&if(Decimal.gt?(&1, 0), do: &1, else: Decimal.new(1)))

    y = &Float.round(200 - Decimal.to_float(Decimal.div(Decimal.mult(&1, 200), top)), 2)

    tallest =
      snap.schedule
      |> Enum.reject(&(&1.to - &1.from == 1))
      |> Enum.map(& &1.mps)
      |> Enum.max(fn -> 1 end)
      |> max(1)

    count = length(points)
    index = if at, do: min(at, count - 1), else: count - 1
    line = price_line(steps, x, y, now)

    %{
      top: plain(top),
      now_x: x.(now),
      line: line,
      area: line && "#{line} L#{x.(now)},200 L#{x.(elem(hd(steps), 0))},200 Z",
      draft_y: draft && y.(draft),
      marks: marks(bids, x, y, top),
      draft_note: draft && draft_note(draft, snap),
      bars: bars(snap.schedule, x, snap.clock, tallest),
      lumps:
        for(
          %{from: f, to: t, mps: m} <- snap.schedule,
          t - f == 1 and m > tallest,
          do: %{block: f, share: share(m)}
        ),
      count: count,
      index: index,
      scrub: scrub(points, index, x, y, snap.schedule)
    }
  end

  defp marks(bids, x, y, top) do
    Enum.map(bids, fn %{clock_block: b, max_price: mp} ->
      at = x.(b)
      above = Decimal.gt?(mp, top)

      %{
        x1: Float.round(max(at - 4, 0.0), 2),
        x2: Float.round(min(at + 4, 600.0), 2),
        y: if(above, do: 1.0, else: y.(mp)),
        above: above
      }
    end)
  end

  defp price_line([], _, _, _), do: nil

  defp price_line(steps, x, y, now) do
    {segs, last_y} =
      Enum.map_reduce(steps, nil, fn {b, p}, prev ->
        {px, py} = {x.(b), y.(p)}
        {if(prev, do: "L#{px},#{prev} L#{px},#{py}", else: "M#{px},#{py}"), py}
      end)

    Enum.join(segs, " ") <> " L#{x.(now)},#{last_y}"
  end

  defp bars(schedule, x, clock, tallest) do
    Enum.flat_map(schedule, fn %{from: f, to: t, mps: m} ->
      h = Float.round(min(max(m * 44 / tallest, if(m > 0, do: 2.0, else: 0.0)), 44.0), 2)

      for {kind, a, b} <- [{:released, f, min(t, clock)}, {:upcoming, max(f, clock), t}], b > a do
        w = max(Float.round(x.(b) - x.(a) - 0.6, 2), 2.0)
        %{kind: kind, x: min(x.(a), 600 - w), w: w, h: h}
      end
    end)
  end

  defp scrub([], _, _, _, _), do: nil

  defp scrub(points, index, x, y, schedule) do
    p = Enum.at(points, index)

    %{
      block: p.clock_block,
      x: x.(p.clock_block),
      y: y.(p.clearing_price),
      price: plain(p.clearing_price),
      sold: plain(p.sold),
      released: share(AuctionSnapshot.released_mps(schedule, p.clock_block))
    }
  end

  defp summary(%{scrub: nil}, _, _),
    do: "No price recorded yet. The first one appears once the auction records a bid."

  defp summary(%{scrub: s}, sym, tsym),
    do:
      "At block #{grouped(s.block)} the price was #{TokenDisplay.short(per_million(s.price))} #{sym} per 1M #{tsym}, " <>
        "#{TokenDisplay.short(s.sold)} #{sym} had been spent on tokens, and the schedule had released #{s.released} of the supply."

  defp draft_note(draft, %{clearing: clearing}) do
    if Decimal.gt?(draft, exact(clearing)),
      do: %{
        tone: "above",
        text:
          "Your draft maximum is above the price now. What it buys still depends on how bidding goes from here."
      },
      else: %{
        tone: "below",
        text:
          "Your draft maximum is at or below the price now, so a bid at it would not buy tokens."
      }
  end

  attr :id, :string, required: true
  attr :snapshot, :map, required: true
  attr :draft, :string, default: nil
  attr :symbol, :string, required: true
  attr :token_symbol, :string, required: true
  attr :bid_form, :string, required: true

  def ladder(assigns) do
    assigns = assign(assigns, view: ladder_view(assigns), handle: handle_view(assigns))

    ~H"""
    <section id={@id} class="auction-next-card auction-next-ladder" aria-labelledby={"#{@id}-title"}>
      <header class="auction-next-card__head">
        <h2 id={"#{@id}-title"}>Waiting bids</h2>
        <Regent.Primitives.status>Price per 1M {@token_symbol}</Regent.Primitives.status>
      </header>
      <p class="auction-next-lead">
        Each row is a maximum price bids are waiting at. "More bidding needed" is how much
        more would have to be bid before the price reaches that row. It is a picture of now,
        not a forecast.
      </p>
      <p class="auction-next-lead">
        The price stays at the floor until there is enough demand to buy out the entire auction
        at the floor or higher. At that point every bid above the floor pushes the clearing
        price up, again spread across all remaining blocks. Simple supply and demand.
      </p>
      <div :if={@snapshot.price_to_beat} class="auction-next-ladder__beat">
        <span>To start buying now, bid at least
        <strong><TokenDisplay.price amount={per_million(@snapshot.price_to_beat)} unit={@symbol} /></strong>
        per 1M</span>
        <Regent.Primitives.button
          type="button"
          variant="secondary"
          phx-click={
            "use_price"
            |> JS.push(value: %{price: @snapshot.price_to_beat}, target: "##{@bid_form}")
            |> JS.focus(to: "##{@bid_form}-max-fdv")
          }
        >Use this price</Regent.Primitives.button>
      </div>
      <form
        :if={@handle}
        id={"#{@id}-handle"}
        class="auction-next-handle"
        phx-change="price_handle"
        phx-submit="price_handle"
      >
        <label for={"#{@id}-handle-step"}>Your price limit</label>
        <input
          id={"#{@id}-handle-step"}
          type="range"
          name="step"
          min="0"
          max={@handle.steps}
          step="1"
          value={@handle.at}
          phx-throttle="120"
          aria-describedby={"#{@id}-handle-reading"}
          aria-valuetext={@handle.words}
        />
        <dl id={"#{@id}-handle-reading"} class="auction-next-handle__reading">
          <div>
            <dt>
              Counts as
              <Regent.Primitives.tip id={"#{@id}-handle-tip"} label="About the price grid">
                The auction only takes prices on its grid. A maximum between two grid prices counts as the lower one.
              </Regent.Primitives.tip>
            </dt>
            <dd>
              <span :if={@handle.effective}><TokenDisplay.price
                amount={per_million(@handle.effective)}
                unit={@symbol}
              /> per 1M</span>
              <span :if={!@handle.effective}>Drag or use the arrow keys</span>
            </dd>
          </div>
          <div>
            <dt>Next allowed prices</dt>
            <dd>
              <span :for={price <- @handle.next} class="auction-next-handle__next"><TokenDisplay.price
                amount={per_million(price)}
                unit={@symbol}
              /></span>
            </dd>
          </div>
          <div data-tone={@handle.buys && "on"}>
            <dt>At this limit</dt><dd>{handle_buys(@handle.buys)}</dd>
          </div>
        </dl>
      </form>
      <ol class="auction-next-ladder__rows" role="list">
        <li :if={@view.hidden > 0} class="auction-next-ladder__more">
          {@view.hidden} higher {if @view.hidden == 1, do: "price", else: "prices"} in the table below
        </li>
        <li class="auction-next-ladder__head" aria-hidden="true">
          <span>Price per 1M</span><span>Bidding here</span><span>More bidding needed</span>
        </li>
        <li :for={row <- @view.rows} class="auction-next-ladder__row" data-kind={row.kind}>
          <span class="auction-next-ladder__price"><TokenDisplay.price
            amount={per_million(row.price)}
            unit={@symbol}
          /><small :if={row.kind == :draft}>Your draft maximum</small></span>
          <span class="auction-next-ladder__bidding">
            <span class="auction-next-ladder__bar" aria-hidden="true"><span style={"width: #{row.width}%"}></span></span>
            <span :if={row.bidding}><TokenDisplay.price amount={row.bidding} unit={@symbol} /></span>
            <span :if={!row.bidding}>—</span>
          </span>
          <span class="auction-next-ladder__needed">
            <small class="auction-next-ladder__needed-label">More bidding needed</small>
            <TokenDisplay.price amount={row.needed} unit={@symbol} fallback="Reached" />
          </span>
        </li>
        <li class="auction-next-ladder__now">
          <span>Price now</span><span><TokenDisplay.price
            amount={per_million(@snapshot.clearing)}
            unit={@symbol}
          /></span>
        </li>
      </ol>
      <p :if={@view.rows == []} class="auction-next-note">No bids are waiting above the price now.</p>
      <p :if={@view.draft_below} class="auction-next-note" data-tone="below">
        Your draft maximum is at or below the price now, so it is not on the ladder.
      </p>
      <p :if={!@snapshot.ladder.complete?} class="auction-next-note">
        Only the lowest 1,000 prices were read; higher ones are not shown.
      </p>
      <p class="auction-next-source">
        Worked out from the auction's state as it last recorded it, at block {grouped(
          @snapshot.ladder.state.checkpoint_block
        )}. Bids placed since then count once the auction records again.
      </p>
      <Regent.Primitives.disclosure
        :if={@snapshot.ladder.rungs != []}
        id={"#{@id}-table"}
        summary="Table"
      >
        <table class="auction-next-table">
          <caption>Prices bids are waiting at, lowest first</caption>
          <thead>
            <tr>
              <th scope="col">Price per 1M</th><th scope="col">Bidding here</th><th scope="col">
                More bidding needed
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={rung <- @snapshot.ladder.rungs}>
              <td><TokenDisplay.price amount={per_million(rung.price)} unit={@symbol} /></td>
              <td><TokenDisplay.price amount={rung.bidding} unit={@symbol} /></td>
              <td><TokenDisplay.price amount={rung.needed} unit={@symbol} fallback="Reached" /></td>
            </tr>
          </tbody>
        </table>
        <p :if={@snapshot.ladder.more > 0} class="auction-next-note">
          {grouped(@snapshot.ladder.more)} more {if @snapshot.ladder.more == 1,
            do: "price is",
            else: "prices are"} higher than these.
        </p>
      </Regent.Primitives.disclosure>
    </section>
    """
  end

  defp ladder_view(%{snapshot: snap, draft: draft}) do
    rungs = snap.ladder.rungs
    shown = Enum.take(rungs, @rungs)
    dq96 = draft_q96(draft, snap.decimals)
    above? = is_integer(dq96) and dq96 > snap.ladder.state.clearing_q96

    rows =
      Enum.map(
        shown,
        &%{
          kind: :rung,
          price_q96: &1.price_q96,
          price: &1.price,
          bidding: &1.bidding,
          needed: zero_nil(&1.needed)
        }
      )

    rows =
      if above?,
        do: [
          %{
            kind: :draft,
            price_q96: dq96,
            price: draft,
            bidding: nil,
            needed: zero_nil(AuctionSnapshot.needed_at(dq96, snap))
          }
          | rows
        ],
        else: rows

    widest =
      rows
      |> Enum.map(&(&1.bidding && exact(&1.bidding)))
      |> Enum.reject(&is_nil/1)
      |> Enum.max(Decimal, fn -> Decimal.new(0) end)

    %{
      hidden: length(rungs) - length(shown),
      draft_below: is_integer(dq96) and not above?,
      rows:
        rows
        |> Enum.sort_by(& &1.price_q96, :desc)
        |> Enum.map(&Map.put(&1, :width, ratio_pct(&1.bidding, widest)))
    }
  end

  defp handle_view(%{snapshot: %{price_to_beat_q96: nil}}), do: nil

  defp handle_view(%{
         snapshot: %{price_to_beat_q96: low, tick_spacing_q96: sp, max_bid_price_q96: cap} = snap,
         draft: draft
       }) do
    eff =
      with q when is_integer(q) <- draft_q96(draft, snap.decimals), do: div(min(q, cap), sp) * sp

    high = [snap.ladder.highest_q96, eff, low] |> Enum.reject(&is_nil/1) |> Enum.max()

    steps =
      ((high - low) * 5) |> div(4 * sp) |> max(@handle_floor_steps) |> min(div(cap - low, sp))

    at = if eff && eff >= low, do: min(div(eff - low, sp), steps), else: 0
    above = if eff, do: max(eff + sp, low), else: low
    price = eff && BidPrice.decimal(eff, snap.decimals)

    %{
      steps: steps,
      at: at,
      effective: price,
      next:
        for(
          n <- 0..(@next_prices - 1),
          above + n * sp <= cap,
          do: BidPrice.decimal(above + n * sp, snap.decimals)
        ),
      buys: eff && eff >= low,
      words:
        if(price,
          do: "#{TokenDisplay.short(per_million(price))} per 1M, step #{at} of #{steps}",
          else: "No limit drafted yet"
        )
    }
  end

  defp handle_buys(nil), do: "No limit set yet"
  defp handle_buys(true), do: "Buys while the price is below it"
  defp handle_buys(false), do: "Would not buy: not above the price now"

  def handle_price(
        %{price_to_beat_q96: low, tick_spacing_q96: sp, max_bid_price_q96: cap} = snap,
        step
      )
      when is_integer(low) do
    case Integer.parse(step) do
      {n, ""} when n >= 0 and low + n * sp <= cap -> {:ok, AuctionBook.typed(low + n * sp, snap)}
      _ -> :error
    end
  end

  def handle_price(_, _), do: :error
  defp ratio_pct(nil, _), do: 0

  defp ratio_pct(num, denom) do
    denom = exact(denom)

    if Decimal.gt?(denom, 0),
      do:
        num
        |> exact()
        |> Decimal.mult(100)
        |> Decimal.div(denom)
        |> Decimal.round(1)
        |> Decimal.to_float(),
      else: 0
  end

  defp zero_nil(nil), do: nil
  defp zero_nil(amount), do: if(Decimal.eq?(exact(amount), 0), do: nil, else: amount)

  attr :id, :string, required: true
  attr :receipt, :map, required: true
  attr :wallet, :string, default: nil
  attr :symbol, :string, required: true
  attr :token_symbol, :string, required: true
  attr :claim_block, :integer, required: true

  def receipt(assigns) do
    r = assigns.receipt

    assigns =
      assign(assigns,
        used_share: if(r.state == :buying, do: ratio_pct(r.used, r.deposited), else: 0)
      )

    ~H"""
    <article id={@id} class="auction-next-receipt" aria-label={"Bid #{@receipt.id}"}>
      <header class="auction-next-receipt__head">
        <strong><TokenDisplay.price amount={@receipt.deposited} unit={@symbol} /> put in</strong>
        <span class="auction-next-receipt__id">Bid #{@receipt.id}</span>
      </header>
      <div :if={@receipt.state == :buying}>
        <div
          class="auction-next-receipt__bar"
          role="img"
          aria-label={"#{@used_share}% used on tokens, the rest unspent"}
        >
          <span style={"width: #{@used_share}%"}></span>
        </div>
        <dl class="auction-next-receipt__split">
          <div>
            <dt>Used on tokens so far</dt><dd>
              <TokenDisplay.price amount={@receipt.used} unit={@symbol} />
            </dd>
          </div>
          <div>
            <dt>
              Unspent
              <Regent.Primitives.tip id={"#{@id}-unspent-tip"} label="About unspent">
                Each block where the clearing price is lower than your max price, you receive tokens for a portion of your budget. If your max price is exceeded, the rest of your budget stops buying.
              </Regent.Primitives.tip>
            </dt>
            <dd>
              <TokenDisplay.price amount={@receipt.unspent} unit={@symbol} /><small>Not automatically withdrawable</small>
            </dd>
          </div>
        </dl>
        <p :if={@receipt.outcome == :open} class="auction-next-note">
          This counts only if the auction reaches its minimum. If it doesn't, the whole bid comes back.
        </p>
      </div>
      <p
        :if={note = state_note(@receipt)}
        class="auction-next-note"
        data-tone={@receipt.state == :stopped && "below"}
      >
        {note}
      </p>
      <dl class="auction-next-receipt__rows">
        <div :if={@receipt.state == :buying}>
          <dt>Tokens so far</dt><dd>
            <TokenDisplay.tokens amount={@receipt.tokens} unit={@token_symbol} />
          </dd>
        </div>
        <div>
          <dt>Maximum price per 1M</dt><dd>
            <TokenDisplay.price amount={per_million(@receipt.max_price)} unit={@symbol} />
          </dd>
        </div>
        <div :if={@receipt.outcome != :failed}>
          <dt>Standing</dt><dd>{standing_text(@receipt.standing, @receipt.bidding_ended?)}</dd>
        </div>
        <div>
          <dt>Owner</dt>
          <dd>
            <Regent.Primitives.address id={"#{@id}-owner"} address={@receipt.owner} variant="compact" />
            <small>{owner_note(@receipt.owner, @wallet)}</small>
          </dd>
        </div>
        <div :if={@receipt.outcome != :failed}>
          <dt>Claiming tokens</dt><dd>{claiming(@receipt.outcome, @claim_block)}</dd>
        </div>
        <div :if={@receipt.outcome != :failed}>
          <dt>Getting unspent money back</dt>
          <dd>
            {if @receipt.state == :withdrawn,
              do: "Already returned when the bid was withdrawn.",
              else:
                "When the bid is withdrawn: after bidding ends, or earlier once the price passes this bid's maximum."}
          </dd>
        </div>
      </dl>
      <p class="auction-next-source">Read from the chain at block {grouped(@receipt.block)}.</p>
    </article>
    """
  end

  defp state_note(%{state: :sharing}),
    do:
      "This bid's maximum is the price now, so it shares what higher bids leave. Its exact split is settled when it is withdrawn."

  defp state_note(%{state: :stopped}),
    do:
      "This bid's maximum is below the price now, so it has stopped buying. How much of it was used is settled when it is withdrawn."

  defp state_note(%{state: :refund}),
    do:
      "The auction ended below its minimum, so this bid bought no tokens. All of it comes back when it is withdrawn."

  defp state_note(%{state: :withdrawn, exited_block: b}),
    do: "This bid was withdrawn at block #{grouped(b)}."

  defp state_note(_), do: nil
  defp standing_text(s, ended?), do: Map.fetch!(@standings, {s, ended?})

  defp claiming(:open, b),
    do: "If the minimum is reached, once the pool is ready, from block #{grouped(b)}"

  defp claiming(_, b), do: "Once the pool is ready, from block #{grouped(b)}"
  defp owner_note(_, nil), do: "Only this wallet can claim or withdraw this bid."

  defp owner_note(owner, wallet),
    do:
      if(String.downcase(owner) == String.downcase(wallet),
        do: "Your signed-in wallet.",
        else: "Not your signed-in wallet: only this wallet can claim or withdraw this bid."
      )

  attr :id, :string, required: true
  attr :checked, :any, required: true
  attr :number, :string, default: ""
  attr :symbol, :string, required: true
  attr :token_symbol, :string, required: true
  attr :wallet, :string, default: nil
  attr :claim_block, :integer, required: true

  def check_bid(assigns) do
    ~H"""
    <section id={@id} class="auction-next-card" aria-labelledby={"#{@id}-title"}>
      <header class="auction-next-card__head">
        <h2 id={"#{@id}-title"}>Bid lookup</h2>
      </header>
      <p class="auction-next-lead">
        A bid is a total budget with a max price, not a fixed number of tokens. Enter a bid's
        number to see how much of it the auction has used and what is left.
      </p>
      <form id={"#{@id}-form"} class="auction-next-check" phx-submit="check_bid">
        <label for={"#{@id}-number"}>Bid number</label>
        <input
          id={"#{@id}-number"}
          type="number"
          name="bid"
          min="0"
          step="1"
          inputmode="numeric"
          value={@number}
          required
        />
        <Regent.Primitives.button type="submit" variant="secondary">Check</Regent.Primitives.button>
      </form>
      <p :if={@checked && @checked.loading} class="auction-next-note" role="status">
        Reading the bid…
      </p>
      <p :if={@checked && @checked.failed} class="auction-next-note" role="status">
        {check_failed(@checked.failed, @number)}
      </p>
      <.receipt
        :if={@checked && @checked.ok? && @checked.result}
        id={"#{@id}-receipt"}
        receipt={@checked.result}
        wallet={@wallet}
        symbol={@symbol}
        token_symbol={@token_symbol}
        claim_block={@claim_block}
      />
    </section>
    """
  end

  defp check_failed({:error, :bid_not_found}, n), do: "This auction has no bid #{n} yet."
  defp check_failed({:error, :invalid_bid_number}, _), do: "Enter a whole number, such as 0."
  defp check_failed(_, _), do: "This bid could not be read just now. Try again."
  defp per_million(nil), do: nil

  defp per_million(p),
    do: p |> exact() |> Decimal.mult(@million) |> Decimal.normalize() |> plain()

  defp draft_decimal(nil), do: nil

  defp draft_decimal(d) do
    with {dec, ""} <- Decimal.parse(d), true <- Decimal.gt?(dec, 0), do: dec, else: (_ -> nil)
  end

  defp draft_q96(nil, _), do: nil

  defp draft_q96(d, dec) do
    case BidActions.price_q96(d, dec) do
      {:ok, q} -> q
      _ -> nil
    end
  end

  defp share(mps) do
    v = mps * 100 / @all_mps

    cond do
      v == 0 -> "0%"
      v < 0.01 -> "under 0.01%"
      true -> "#{:erlang.float_to_binary(v, decimals: 2)}%"
    end
  end

  defp exact(%Decimal{} = d), do: d
  defp exact(t) when is_binary(t), do: Decimal.new(t, max_digits: :infinity)
  defp plain(%Decimal{} = d), do: Decimal.to_string(d, :normal)
  defp plain(t) when is_binary(t), do: t
  defp grouped(nil), do: "—"
  defp grouped(b), do: b |> Integer.to_string() |> Amounts.grouped()

  attr :history, Phoenix.LiveView.AsyncResult, required: true

  def history_note(assigns) do
    ~H"""
    <p :if={@history.failed} class="auction-history__failed" role="status">
      {if @history.ok?,
        do: "The bids could not be read again just now, so these are the last ones read.",
        else: "The bids could not be read just now."}
      <Regent.Primitives.button phx-click="retry_history" variant="secondary">Try again</Regent.Primitives.button>
    </p>
    """
  end

  attr :id, :string, required: true
  attr :bids, :list, required: true
  attr :symbol, :string, required: true
  attr :block, :integer, required: true
  attr :start_block, :integer, required: true
  attr :end_block, :integer, required: true
  attr :chain, :atom, required: true, values: LaunchChain.chains()
  attr :test_chain, :boolean, required: true

  def auction_activity(assigns) do
    now = assigns.block |> max(assigns.start_block) |> min(assigns.end_block)
    span = max(assigns.end_block - assigns.start_block, 1)

    assigns =
      assign(assigns,
        elapsed: min(div((now - assigns.start_block) * 100, span), 100),
        marks:
          Enum.map(
            assigns.bids,
            &Float.round(min(max(&1.clock_block - assigns.start_block, 0) * 100 / span, 100), 2)
          ),
        newest: Enum.reverse(assigns.bids),
        ended: assigns.block >= assigns.end_block
      )

    ~H"""
    <section id={@id} class="auction-history" aria-label="Bids and timeline">
      <.auction_tabs id={"#{@id}-tabs"} label="Bids and timeline" class="auction-tabs--large">
        <:tab label="Activity">
          <div :if={@bids != []} class="auction-history__bids">
            <p class="auction-history__note">
              {if length(@bids) == 1, do: "1 bid", else: "#{length(@bids)} bids"}{if !@ended,
                do: " so far"}, newest first.
            </p>
            <div class="auction-history__table">
              <table>
                <thead>
                  <tr>
                    <th
                      :for={h <- ["Wallet", "When", "Paid", "Bid", "Most per token", "Block"]}
                      scope="col"
                    >
                      {h}
                    </th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={b <- @newest}>
                    <td>
                      <Regent.Primitives.address
                        id={"#{@id}-bidder-#{b.transaction_hash}"}
                        address={b.bidder}
                        chain={if @test_chain, do: "test", else: Atom.to_string(@chain)}
                      />
                    </td>
                    <td>
                      <time datetime={DateTime.to_iso8601(b.occurred_at)}>{RegentFormat.relative_time(
                        b.occurred_at,
                        DateTime.utc_now()
                      )}</time>
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.display_amount, :normal)}
                        unit={b.display_symbol}
                      />
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.amount, :normal)}
                        unit={@symbol}
                      />
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.max_price, :normal)}
                        unit={@symbol}
                      />
                    </td>
                    <td>
                      <a
                        :if={!@test_chain}
                        href={BidPlaced.transaction_url(@chain, b.transaction_hash)}
                        target="_blank"
                        rel="noopener noreferrer"
                        aria-label={"View this bid's transaction on #{BidPlaced.explorer(@chain)}"}
                      >{grouped(b.clock_block)}</a>
                      <span :if={@test_chain}>{grouped(b.clock_block)}</span>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
          <p :if={@bids == []} class="auction-history__note">No bids yet.</p>
        </:tab>
        <:tab label="Timeline">
          <div class="auction-history__timeline">
            <div
              class="auction-history__track"
              role="img"
              aria-label={"#{@elapsed}% of bidding time has passed; #{length(@bids)} bids so far"}
            >
              <span class="auction-history__elapsed" style={"width: #{@elapsed}%"}></span>
              <span :for={m <- @marks} class="auction-history__mark" style={"left: #{m}%"}></span>
              <span class="auction-history__now" style={"left: #{@elapsed}%"}></span>
            </div>
            <div class="auction-history__ends">
              <span>Opened at block {grouped(@start_block)}</span>
              <span>{closing(@block, @end_block, @chain, @test_chain)}</span>
            </div>
            <p class="auction-history__note">
              {@elapsed}% of the bidding time has passed. Each mark is a bid; the line shows where bidding is now.
            </p>
          </div>
        </:tab>
      </.auction_tabs>
    </section>
    """
  end

  defp closing(b, eb, _, _) when b >= eb, do: "Bidding ended at block #{grouped(eb)}"
  defp closing(_, eb, _, true), do: "Ends at block #{grouped(eb)}"

  defp closing(b, eb, c, false),
    do: "Ends at block #{grouped(eb)}, in #{LaunchChain.time_estimate(c, eb - b)}"

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :class, :string, default: nil

  slot :tab, required: true do
    attr :label, :string, required: true
  end

  slot :aside

  defp auction_tabs(assigns) do
    assigns = assign(assigns, :tabs, Enum.with_index(assigns.tab))

    ~H"""
    <div id={@id} class={["auction-tabs", @class]}>
      <div class="auction-tabs__bar">
        <div role="tablist" aria-label={@label} class="auction-tabs__list">
          <button
            :for={{tab, i} <- @tabs}
            type="button"
            role="tab"
            id={"#{@id}-tab-#{i}"}
            class="auction-tabs__tab"
            aria-controls={"#{@id}-panel-#{i}"}
            aria-selected={to_string(i == 0)}
            phx-click={chosen_tab(@id, i, length(@tabs))}
          >{tab.label}</button>
        </div>
        {render_slot(@aside)}
      </div>
      <div class="auction-tabs__panels">
        <div
          :for={{tab, i} <- @tabs}
          role="tabpanel"
          id={"#{@id}-panel-#{i}"}
          class="auction-tabs__panel"
          aria-labelledby={"#{@id}-tab-#{i}"}
          hidden={i != 0}
        >
          {render_slot(tab)}
        </div>
      </div>
    </div>
    """
  end

  defp chosen_tab(id, choice, count) do
    Enum.reduce(0..(count - 1), %JS{}, fn
      ^choice, js ->
        js
        |> JS.set_attribute({"aria-selected", "true"}, to: "##{id}-tab-#{choice}")
        |> JS.remove_attribute("hidden", to: "##{id}-panel-#{choice}")

      other, js ->
        js
        |> JS.set_attribute({"aria-selected", "false"}, to: "##{id}-tab-#{other}")
        |> JS.set_attribute({"hidden", ""}, to: "##{id}-panel-#{other}")
    end)
  end

  attr :id, :string, required: true
  slot :inner_block, required: true

  def details_window(assigns) do
    ~H"""
    <div
      id={@id}
      popover
      class="auction-details-window"
      {RegentsWeb.Motion.panel("sheet")}
      role="dialog"
      aria-modal="true"
      aria-label="Full auction details"
    >
      <.auction_tabs id={"#{@id}-tabs"} label="Full auction details">
        <:tab label="Details">
          <div class="auction-details-window__details">{render_slot(@inner_block)}</div>
        </:tab>
        <:tab label="How it works">
          <div class="auction-how">
            <p>
              Tokens are released a little at a time while bidding is open, and everyone buying at that moment pays the same price.
            </p>
            <ol class="auction-how__steps">
              <li>
                <h3>Choose your budget and the most you'll pay</h3>
                <p>
                  Enter the most you want to spend, and a max FDV: the most the whole token supply may be worth while your bid keeps buying.
                </p>
              </li>
              <li>
                <h3>Your bid buys as tokens are released</h3>
                <p>
                  As bidding goes on, tokens go to the bids that pay the current price or more, and they all pay that one price. The price rises only when bids ask for more tokens than are being released. Your bid stops buying once the price passes the most you'll pay.
                </p>
              </li>
              <li>
                <h3>Claim your tokens and what you didn't spend</h3>
                <p>
                  When bidding ends, claim the tokens your bid bought, then withdraw the part it didn't spend. If the auction doesn't reach its minimum, withdraw your whole bid.
                </p>
              </li>
            </ol>
            <p class="auction-how__note">
              Outbid while bidding is still open? You keep what your bid bought. Once the auction has reached its minimum and recorded a price above your bid, you can get the rest back early.
            </p>
          </div>
        </:tab>
        <:aside>
          <button
            type="button"
            class="auction-details-window__close"
            popovertarget={@id}
            popovertargetaction="hide"
            aria-label="Close"
          >×</button>
        </:aside>
      </.auction_tabs>
    </div>
    """
  end
end
