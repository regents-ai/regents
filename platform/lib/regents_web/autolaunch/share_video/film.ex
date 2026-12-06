defmodule RegentsWeb.Autolaunch.ShareVideo.Film do
  @moduledoc false

  import RegentsWeb.Autolaunch.ShareVideo.Canvas,
    only: [
      box_text: 2,
      decimal: 1,
      ease: 1,
      faded: 2,
      fit!: 4,
      flat: 2,
      n: 1,
      pill_svg: 2,
      progress: 3,
      stat_rows: 1,
      step_value: 2,
      still_frame_svg: 1,
      still_words: 3,
      svg!: 1,
      text!: 3,
      tip_svg: 5
    ]

  alias RegentsWeb.Autolaunch.ShareCard.Draw
  alias RegentsWeb.Autolaunch.ShareVideo.Canvas
  alias RegentsWeb.Autolaunch.TokenDisplay
  alias Vix.Vips.Image

  @width 1080
  @frames 300
  @field "#111110"
  @strip "#1c1c1a"
  @platinum "#e5e3d2"
  @muted "#9a988c"
  @tangerine "#ff5b19"
  @blue "#8fc3ff"
  @gold "#f5c84c"
  @green "#3ddc84"
  @red "#ff4d4d"

  @border 28
  @x0 76
  @x1 1004
  @top 150
  @floor 700
  @high @top + 70
  @low @floor - 40
  @chart_y 110
  @chart_h 680
  @auction_share 0.32
  @samples 180
  @strip_y 846
  @logo 168
  @words_x 56 + 40 + @logo + 36
  @pill_h 42
  @pill_y @strip_y + 196
  @chain_mark_h 26
  @words_w 340

  @auction_from 10
  @auction_to 100
  @trading_from 112
  @trading_to 222
  @pop 8
  @note_hold 40
  @note_fade 10

  @spec render(map()) :: {:ok, binary(), map()} | {:error, term()}
  def render(story) do
    film = prepare(story)
    Canvas.render(&frame(film, &1))
  end

  defp prepare(story) do
    auction? = match?([_ | _], story.auction_line)
    graduates? = match?([_ | _], story.trade_line)
    graduated_at = if graduates?, do: story.trade_line |> hd() |> elem(0), else: story.now
    started_at = if auction?, do: story.auction_line |> hd() |> elem(0), else: graduated_at
    series = if graduates?, do: smooth(story.trade_line, graduated_at, story.now), else: []
    prices = Enum.map(story.auction_line, &elem(&1, 1)) ++ Enum.map(series, &elem(&1, 1))

    film = %{
      story: story,
      auction?: auction?,
      graduates?: graduates?,
      started_at: started_at,
      graduated_at: graduated_at,
      series: series,
      range: Enum.min_max(prices),
      stake: story.stake
    }

    film =
      Map.merge(film, %{
        stake_frame: story.stake && first_frame(film, story.stake.at),
        earnings_h: story.stake && earnings_height(film),
        labels: labels(film),
        stills: stills(story),
        mark_w: Draw.mark_width(Draw.chain(story.auction), @chain_mark_h),
        words: words(story)
      })

    Map.put(film, :marks, film |> marks(story.marks) |> placed(film))
  end

  defp earnings_height(film) do
    lowest =
      film.series
      |> Enum.filter(&(elem(&1, 0) >= film.stake.at))
      |> Enum.map(&y(film, elem(&1, 1)))
      |> Enum.max(fn -> @floor end)

    max(min(0.25 * (@floor - @top), @floor - lowest - 44), 40)
  end

  defp first_frame(film, at), do: Enum.find(0..(@frames - 1), @frames, &(tip(film, &1) >= at))

  defp smooth(line, from, to) do
    steps =
      for i <- 0..(@samples - 1) do
        at = from + (to - from) * i / (@samples - 1)
        {at, step_value(line, at)}
      end

    values = List.to_tuple(Enum.map(steps, &elem(&1, 1)))
    last = @samples - 1

    Enum.with_index(steps, fn
      {at, _}, 0 ->
        {at, line |> hd() |> elem(1)}

      {at, _}, ^last ->
        {at, line |> List.last() |> elem(1)}

      {at, _}, i ->
        win = for j <- max(i - 7, 0)..min(i + 7, last), do: elem(values, j)
        {at, Enum.sum(win) / length(win)}
    end)
  end

  defp marks(film, marks) do
    marks
    |> Enum.filter(&(&1.at >= film.started_at))
    |> Enum.take(-16)
    |> Enum.with_index(fn mark, order ->
      price = price_at(film, mark.at)
      fdv = money(film.story, price * film.story.supply)

      %{
        at: mark.at,
        order: order,
        frame: first_frame(film, mark.at),
        x: x(film, mark.at),
        y: y(film, price),
        color: if(mark.side == :buy, do: @green, else: @red),
        letter: text!(if(mark.side == :buy, do: "B", else: "S"), 18, @field),
        note: text!("#{mark.verb} #{mark.amount} · #{fdv} FDV", 24, @platinum)
      }
    end)
  end

  defp labels(film) do
    format = if film.story.now - film.started_at >= 4 * 86_400, do: "%b %-d", else: "%b %-d %H:%M"

    {from, shares} =
      if film.graduates?,
        do: {film.graduated_at, [0.0, 0.34, 0.67, 1.0]},
        else: {film.started_at, [0.34, 0.67, 1.0]}

    times =
      if(film.auction?, do: [film.started_at], else: []) ++
        for(s <- shares, do: from + (film.story.now - from) * s)

    times
    |> Enum.reduce([], fn at, kept ->
      px = x(film, at)

      case kept do
        [%{x: last} | _] when px - last < 170 ->
          kept

        _ ->
          stamp = at |> round() |> DateTime.from_unix!() |> Calendar.strftime(format)
          [%{at: at, x: px, frame: first_frame(film, at), layer: text!(stamp, 24, @muted)} | kept]
      end
    end)
    |> Enum.reverse()
  end

  defp words(story) do
    %{
      phases: %{
        auction: text!("Auction", 40, @blue),
        trading: text!("Trading", 40, @tangerine),
        staked: story.stake && text!("Staked · earning " <> story.earn_symbol, 40, @gold)
      },
      graduated: text!("Graduated", 24, @field),
      stake:
        story.stake &&
          text!("You staked #{amount(story.stake.first)} #{story.token_symbol}", 24, @field),
      labels: %{
        market: [text!("FDV", 26, @muted), text!("Price", 26, @muted)],
        staked: [text!("Staked", 26, @muted), text!("Earned", 26, @muted)]
      }
    }
  end

  defp stills(story) do
    auction = story.auction
    chain = Draw.chain(auction)
    color = Draw.color(auction.image_color)
    {:ok, logo} = Draw.logo(auction, @logo)

    base_words =
      still_words(
        name(Draw.plain(auction.title)),
        fit!(story.ticker, 34, @muted, @words_w),
        !logo && initial(auction.token_symbol)
      )

    for {kind, pill_words, pill_color} <- [
          {:auction, "Auction", @blue},
          {:graduated, "Graduated", @tangerine},
          {:running, nil, nil}
        ],
        into: %{} do
      {badge, pill} = still_pill(pill_words, pill_color)
      mark_x = if pill, do: @words_x + pill.width + 24, else: @words_x

      svg =
        still_frame_svg(%{
          top: @top,
          glow: color,
          logo: logo,
          clip_logo?: true,
          chain: chain,
          pill: pill,
          mark_x: mark_x
        })

      {:ok, still} = Image.copy_memory(flat(svg!(svg), base_words ++ badge))
      {kind, still}
    end
  end

  defp still_pill(nil, _), do: {[], nil}

  defp still_pill(words, color) do
    badge = text!(words, 24, color)

    {[{badge, @words_x + 18, @pill_y + div(@pill_h - Image.height(badge), 2)}],
     %{color: color, width: Image.width(badge) + 36}}
  end

  defp name(""), do: nil

  defp name(words) do
    {:ok, layer} = Draw.sized(words, @platinum, 400, [54, 48, 42])
    layer
  end

  defp initial(symbol) do
    with letter when is_binary(letter) <- symbol |> Draw.plain() |> String.first(),
         do: text!(String.upcase(letter), 76, @field)
  end

  defp frame(film, index) do
    tip = tip(film, index)
    graduated? = film.graduates? and tip >= film.graduated_at
    staked? = film.stake != nil and tip >= film.stake.at
    price = price_at(film, tip)
    {tip_x, tip_y} = {x(film, tip), y(film, price)}
    tag = text!("#{money(film.story, price * film.story.supply)} FDV", 26, @field)
    tag_color = if graduated?, do: @tangerine, else: @blue
    {earned, earned_tag, earned_box} = earnings(film, tip, tip_x, staked?)

    taken =
      showing_notes(film, index) ++
        if(staked?, do: Enum.reject([stake_box(film), earned_box], &is_nil/1), else: [])

    tag_box = tag_box(tip_x, tip_y, tag, taken)

    svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@chart_h}" viewBox="0 #{@chart_y} #{@width} #{@chart_h}">
      <defs>
        <linearGradient id="blue" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#{@blue}" stop-opacity="0.16"/><stop offset="1" stop-color="#{@blue}" stop-opacity="0.02"/></linearGradient>
        <linearGradient id="tangerine" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#{@tangerine}" stop-opacity="0.26"/><stop offset="1" stop-color="#{@tangerine}" stop-opacity="0.02"/></linearGradient>
        <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#{@gold}" stop-opacity="0.30"/><stop offset="1" stop-color="#{@gold}" stop-opacity="0.04"/></linearGradient>
      </defs>
      #{staircase_svg(film, tip)}
      #{graduation_svg(film, index, graduated?)}
      #{trading_svg(film, tip)}
      #{earnings_svg(film, tip, staked?)}
      #{stake_svg(film, index, staked?)}
      #{marks_svg(film, index)}
      #{notes_svg(film, index)}
      #{tip_svg(tip_x, tip_y, tag_color, @field, index)}
      #{pill_svg(tag_box, tag_color)}
      #{if earned_box, do: pill_svg(earned_box, @gold), else: ""}
    </svg>
    """

    layers =
      [{svg!(svg), 0, @chart_y} | top_row(film, staked?, graduated?)] ++
        label_layers(film, index) ++
        mark_layers(film, index) ++
        graduated_layers(film, index, graduated?) ++
        if(staked?, do: [box_text(stake_box(film), film.words.stake)], else: []) ++
        [box_text(tag_box, tag)] ++
        if(earned_box, do: [box_text(earned_box, earned_tag)], else: []) ++
        stat_layers(film, price, earned, staked?, index) ++
        countdown_layers(film, tip)

    flat(still(film, graduated?), layers)
  end

  defp still(%{stills: s}, true), do: s.graduated
  defp still(%{graduates?: true, stills: s}, false), do: s.auction
  defp still(%{stills: s}, false), do: s.running

  defp earnings(%{stake: nil}, _, _, _), do: {nil, nil, nil}
  defp earnings(film, tip, _, false), do: {earned(film, tip), nil, nil}

  defp earnings(film, tip, tip_x, true) do
    earned = earned(film, tip)
    tag = text!("#{amount(earned)} #{film.story.earn_symbol}", 24, @field)
    box = box_beside({tip_x, earned_y(film, tip)}, tag, 14)
    stake = stake_box(film)
    {earned, tag, if(meet?(box, stake), do: %{box | y: stake.y - box.h - 8}, else: box)}
  end

  defp tip(%{graduates?: false} = f, i),
    do:
      f.started_at + ease(progress(i, @auction_from, @trading_to)) * (f.story.now - f.started_at)

  defp tip(f, i) do
    from = if f.auction?, do: @trading_from, else: @auction_from

    cond do
      f.auction? and i <= @auction_to ->
        f.started_at +
          ease(progress(i, @auction_from, @auction_to)) * (f.graduated_at - f.started_at)

      i < from ->
        f.graduated_at

      true ->
        f.graduated_at + ease(progress(i, from, @trading_to)) * (f.story.now - f.graduated_at)
    end
  end

  defp pop(p) do
    p = min(max(p, 0.0), 1.0)
    1 + 2.70158 * :math.pow(p - 1, 3) + 1.70158 * :math.pow(p - 1, 2)
  end

  defp price_at(f, at),
    do:
      if(at < f.graduated_at or not f.graduates?,
        do: step_value(f.story.auction_line, at),
        else: between(f.series, at)
      )

  defp between(points, at) do
    case Enum.split_while(points, &(elem(&1, 0) < at)) do
      {[], [{_, v} | _]} ->
        v

      {before, []} ->
        before |> List.last() |> elem(1)

      {before, [{b, vb} | _]} ->
        {a, va} = List.last(before)
        va + (vb - va) * (at - a) / (b - a)
    end
  end

  defp x(film, at) do
    plot = @x1 - @x0

    auction_w =
      if(film.auction?, do: if(film.graduates?, do: plot * @auction_share, else: plot), else: 0)

    if at <= film.graduated_at and film.auction?,
      do: @x0 + (at - film.started_at) / max(film.graduated_at - film.started_at, 1) * auction_w,
      else:
        @x0 + auction_w +
          (at - film.graduated_at) / max(film.story.now - film.graduated_at, 1) *
            (plot - auction_w)
  end

  defp y(%{range: {lo, lo}}, _), do: (@high + @low) / 2
  defp y(%{range: {lo, hi}}, p), do: @high + (hi - p) / (hi - lo) * (@low - @high)

  defp earned(f, at), do: between(f.stake.earned_curve, at) * f.stake.earned

  defp earned_y(f, at),
    do:
      @floor -
        if(f.stake.earned > 0, do: earned(f, at) / f.stake.earned, else: 0.0) * f.earnings_h

  defp staircase_svg(%{auction?: false}, _), do: ""

  defp staircase_svg(film, tip) do
    until = min(tip, film.graduated_at)

    case Enum.filter(film.story.auction_line, &(elem(&1, 0) <= until)) do
      [] ->
        ""

      [{first_at, first_price} | _] = shown ->
        steps =
          shown
          |> Enum.chunk_every(2, 1)
          |> Enum.map_join(" ", fn
            [_, {na, np}] -> "H#{n(x(film, na))} V#{n(y(film, np))}"
            [_] -> "H#{n(x(film, until))}"
          end)

        line = "M#{n(x(film, first_at))} #{n(y(film, first_price))} #{steps}"

        """
        <path d="#{line} V#{@floor} H#{n(x(film, first_at))} Z" fill="url(#blue)"/>
        <path d="#{line}" fill="none" stroke="#{@blue}" stroke-width="4" stroke-linejoin="round" stroke-linecap="round"/>
        """
    end
  end

  defp graduation_svg(%{auction?: true} = film, index, true) do
    gx = n(x(film, film.graduated_at))
    %{w: w, h: h} = graduated_box(film)

    """
    <line x1="#{gx}" y1="#{@top + 28}" x2="#{gx}" y2="#{@floor}" stroke="#{@tangerine}" stroke-width="2" stroke-dasharray="8 8" opacity="0.8"/>
    <g transform="translate(#{gx} #{@top + 9}) scale(#{n(pop((index - @auction_to) / @pop))})">
      <rect x="#{-w / 2}" y="#{-h / 2}" width="#{w}" height="#{h}" rx="#{h / 2}" fill="#{@tangerine}"/>
    </g>
    """
  end

  defp graduation_svg(_, _, _), do: ""

  defp graduated_layers(%{auction?: true} = film, index, true)
       when index >= @auction_to + div(@pop, 2) do
    words = film.words.graduated

    [
      {words, round(x(film, film.graduated_at)) - div(Image.width(words), 2),
       @top + 9 - div(Image.height(words), 2)}
    ]
  end

  defp graduated_layers(_, _, _), do: []

  defp trading_svg(film, tip) when tip <= film.graduated_at, do: ""

  defp trading_svg(film, tip) do
    points =
      for({at, price} <- film.series, at < tip, do: {x(film, at), y(film, price)}) ++
        [{x(film, tip), y(film, price_at(film, tip))}]

    curve_fill_svg(points, "tangerine", @tangerine)
  end

  defp earnings_svg(_, _, false), do: ""

  defp earnings_svg(film, tip, true) do
    from = film.stake.at

    points =
      [
        {x(film, from), @floor * 1.0}
        | for(
            {at, _} <- film.series,
            at > from and at < tip,
            do: {x(film, at), earned_y(film, at)}
          )
      ] ++
        [{x(film, tip), earned_y(film, tip)}]

    curve_fill_svg(points, "gold", @gold)
  end

  defp curve_fill_svg(points, grad, stroke) do
    line = curve(points)
    {first_x, _} = hd(points)
    {last_x, _} = List.last(points)

    """
    <path d="#{line} L#{n(last_x)} #{@floor} L#{n(first_x)} #{@floor} Z" fill="url(##{grad})"/>
    <path d="#{line}" fill="none" stroke="#{stroke}" stroke-width="4" stroke-linejoin="round" stroke-linecap="round"/>
    """
  end

  defp curve([{px, py}]), do: "M#{n(px)} #{n(py)}"

  defp curve(points) do
    padded = List.to_tuple([hd(points)] ++ points ++ [List.last(points), List.last(points)])
    {px, py} = hd(points)

    segs =
      for i <- 1..(length(points) - 1) do
        {{x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}} =
          {elem(padded, i - 1), elem(padded, i), elem(padded, i + 1), elem(padded, i + 2)}

        "C#{n(x1 + (x2 - x0) / 6)} #{n(y1 + (y2 - y0) / 6)} #{n(x2 - (x3 - x1) / 6)} #{n(y2 - (y3 - y1) / 6)} #{n(x2)} #{n(y2)}"
      end

    "M#{n(px)} #{n(py)} " <> Enum.join(segs, " ")
  end

  defp stake_svg(_, _, false), do: ""

  defp stake_svg(film, index, true) do
    {sx, sy} = {x(film, film.stake.at), y(film, price_at(film, film.stake.at))}
    scale = pop((index - film.stake_frame) / @pop)

    """
    <line x1="#{n(sx)}" y1="#{n(sy)}" x2="#{n(sx)}" y2="#{@floor}" stroke="#{@gold}" stroke-width="3" stroke-dasharray="7 7"/>
    <circle cx="#{n(sx)}" cy="#{n(sy)}" r="#{n(11 * scale)}" fill="#{@gold}" stroke="#{@field}" stroke-width="3"/>
    #{pill_svg(stake_box(film), @gold)}
    """
  end

  defp stake_box(film) do
    sx = x(film, film.stake.at)
    w = Image.width(film.words.stake) + 28

    %{
      x: if(sx + 12 + w > @width - 16, do: sx - 12 - w, else: sx + 12),
      y: @floor - 54,
      w: w,
      h: 38
    }
  end

  defp marks_svg(film, index) do
    for m <- film.marks, m.frame <= index, into: "" do
      ~s|<circle cx="#{n(m.x)}" cy="#{n(m.y)}" r="#{n(15 * pop((index - m.frame) / @pop))}" fill="#{m.color}" stroke="#{@field}" stroke-width="3"/>\n|
    end
  end

  defp mark_layers(film, index) do
    letters =
      for m <- film.marks,
          index - m.frame >= div(@pop, 2) and not covered?(m, film.marks, index) do
        {m.letter, round(m.x) - div(Image.width(m.letter), 2),
         round(m.y) - div(Image.height(m.letter), 2)}
      end

    notes =
      for m <- film.marks,
          op = note_opacity(m, index),
          op > 0,
          do: faded(box_text(m.box, m.note), op)

    letters ++ notes
  end

  defp covered?(m, marks, index) do
    Enum.any?(marks, fn later ->
      later.order > m.order and later.frame <= index and
        :math.sqrt(:math.pow(later.x - m.x, 2) + :math.pow(later.y - m.y, 2)) < 24
    end)
  end

  defp notes_svg(film, index) do
    for m <- film.marks, op = note_opacity(m, index), op > 0, into: "" do
      ~s|<rect x="#{n(m.box.x)}" y="#{n(m.box.y)}" width="#{m.box.w}" height="#{m.box.h}" rx="12" fill="#{@strip}" stroke="#{m.color}" stroke-width="2" opacity="#{n(op)}"/>\n|
    end
  end

  defp note_opacity(m, index) do
    age = index - m.frame

    cond do
      age < 0 -> 0.0
      age < @pop -> age / @pop
      age < @pop + @note_hold -> 1.0
      true -> max(1.0 - (age - @pop - @note_hold) / @note_fade, 0.0)
    end
  end

  defp placed(marks, film) do
    taken = if film.auction? and film.graduates?, do: [graduated_box(film)], else: []

    {placed, _} =
      Enum.map_reduce(marks, taken, fn mark, acc ->
        showing = Enum.filter(acc, &overlaps_in_time?(&1, mark))
        boxes = note_boxes(mark)
        box = Enum.find(boxes, &clear?(&1, showing)) || hd(boxes)
        {Map.put(mark, :box, box), [Map.put(box, :frame, mark.frame) | acc]}
      end)

    placed
  end

  defp note_boxes(mark) do
    {w, h} = {Image.width(mark.note) + 28, 40}
    bx = min(max(mark.x - w / 2, 16), @width - 16 - w)

    above =
      Stream.iterate(mark.y - 30 - h, &(&1 - h - 6)) |> Enum.take_while(&(&1 >= @chart_y + 4))

    below = Stream.iterate(mark.y + 26, &(&1 + h + 6)) |> Enum.take_while(&(&1 + h <= @floor - 4))
    Enum.map(above ++ below, &%{x: bx, y: &1, w: w, h: h})
  end

  defp overlaps_in_time?(%{frame: f}, m), do: abs(f - m.frame) < @pop + @note_hold + @note_fade
  defp overlaps_in_time?(_, _), do: true
  defp clear?(box, taken), do: not Enum.any?(taken, &meet?(box, &1))

  defp meet?(a, b),
    do:
      a.x < b.x + b.w + 6 and b.x < a.x + a.w + 6 and a.y < b.y + b.h + 6 and b.y < a.y + a.h + 6

  defp graduated_box(film) do
    w = Image.width(film.words.graduated) + 28
    %{x: x(film, film.graduated_at) - w / 2, y: @top + 9 - 19, w: w, h: 38}
  end

  defp tag_box(px, py, tag, notes) do
    {w, h} = {Image.width(tag) + 28, 40}

    boxes =
      for top <- [py - 26 - h, py + 18],
          left <- [px + 18, px - 18 - w],
          left >= 16 and left + w <= @width - 16 and top >= @chart_y + 4 and top + h <= @floor,
          do: %{x: left, y: top, w: w, h: h}

    Enum.find(boxes, &clear?(&1, notes)) || hd(boxes)
  end

  defp showing_notes(film, index),
    do: for(m <- film.marks, note_opacity(m, index) > 0, do: m.box)

  defp box_beside({px, py}, words, gap) do
    w = Image.width(words) + 28

    %{
      x: if(px + gap + w > @width - 16, do: px - gap - w, else: px + gap),
      y: min(py + 8, @floor - 44),
      w: w,
      h: 38
    }
  end

  defp top_row(film, staked?, graduated?) do
    phase =
      cond do
        staked? -> film.words.phases.staked
        graduated? -> film.words.phases.trading
        true -> film.words.phases.auction
      end

    [{phase, @border + 36, 60}]
  end

  defp label_layers(film, index) do
    for l <- film.labels, l.frame <= index do
      shown = min((index - l.frame + 1) / @pop, 1.0)
      w = Image.width(l.layer)

      faded(
        {l.layer, round(min(max(l.x - w / 2, @x0 - 16), @x1 + 16 - w)),
         @floor + 14 + round(10 * (1 - shown))},
        shown
      )
    end
  end

  defp stat_layers(film, _price, earned, true, index) do
    story = film.story
    counted = film.stake.staked * min((index - film.stake_frame) / 18, 1.0)
    [staked, earned_label] = film.words.labels.staked

    stat_rows([
      {staked, "#{amount(counted)} #{story.token_symbol}", @gold},
      {earned_label, "#{amount(earned)} #{story.earn_symbol}", @gold}
    ])
  end

  defp stat_layers(film, price, _, false, _) do
    [fdv_label, price_label] = film.words.labels.market

    stat_rows([
      {fdv_label, money(film.story, price * film.story.supply), @platinum},
      {price_label, money(film.story, price), @platinum}
    ])
  end

  defp countdown_layers(%{graduates?: true}, _), do: []

  defp countdown_layers(film, tip) do
    words =
      case Draw.standing(film.story.auction, DateTime.from_unix!(round(tip))) do
        {"Time left", left, _} -> "Ends in " <> left
        {_, standing, _} -> standing
      end

    badge = text!(words, 24, @blue)
    width = Image.width(badge) + 36
    bx = @words_x + film.mark_w + 24

    pill =
      svg!(
        ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{@pill_h}"><rect x="1" y="1" width="#{width - 2}" height="#{@pill_h - 2}" rx="#{div(@pill_h, 2) - 1}" fill="none" stroke="#{@blue}" stroke-width="2"/></svg>|
      )

    [{pill, bx, @pill_y}, {badge, bx + 18, @pill_y + div(@pill_h - Image.height(badge), 2)}]
  end

  defp money(story, value), do: Draw.money(decimal(value), story.rate, story.auction)
  defp amount(value), do: TokenDisplay.short(decimal(value))
end
