defmodule RegentsWeb.Autolaunch.ShareVideo.MarketFilm do
  @moduledoc false

  import RegentsWeb.Autolaunch.ShareVideo.Canvas,
    only: [
      box_text: 2,
      decimal: 1,
      ease: 1,
      faded: 2,
      flat: 2,
      n: 1,
      pill_svg: 2,
      pill_svg: 3,
      progress: 3,
      stat_rows: 1,
      still_frame_svg: 1,
      still_words: 3,
      svg!: 1,
      text!: 3,
      tip_svg: 5
    ]

  alias RegentsWeb.Autolaunch.ShareCard.Draw
  alias RegentsWeb.Autolaunch.ShareVideo.{Canvas, MarketStory}
  alias RegentsWeb.Autolaunch.UsdValue
  alias Vix.Vips.Image

  @width 1080
  @field "#111110"
  @platinum "#e5e3d2"
  @muted "#9a988c"
  @tangerine "#ff5b19"
  @blue "#8fc3ff"
  @gold "#f5c84c"

  @x0 76
  @x1 1004
  @top 190
  @floor 700
  @high @top + 40
  @low @floor - 40
  @chart_y 110
  @chart_h 680
  @strip_y 846
  @logo 168
  @words_x 56 + 40 + @logo + 36
  @pill_h 42
  @line_from 12
  @line_to 210
  @pop 10

  @spec render(map()) :: {:ok, binary(), map()} | {:error, term()}
  def render(story) do
    film = prepare(story)
    Canvas.render(&frame(film, &1))
  end

  defp prepare(story) do
    prices = Enum.map(story.line, &elem(&1, 1)) ++ Enum.map(story.levels, & &1.price)
    {low, high} = Enum.min_max(prices)
    pad = if high > low, do: (high - low) * 0.06, else: max(high * 0.02, 0.01)

    %{
      story: story,
      range: {low - pad, high + pad},
      levels: Enum.with_index(story.levels, &level_words(&1, &2)),
      still: still(story),
      figures:
        stat_rows(Enum.map(story.figures, fn {l, v} -> {text!(l, 26, @muted), v, @platinum} end)),
      phase: phase(story)
    }
  end

  defp phase(story) do
    ticker = text!(story.ticker, 40, @platinum)
    since = "Since " <> (story.from |> DateTime.from_unix!() |> Calendar.strftime("%a %-d %b"))
    period = text!(since, 28, @muted)

    [
      {ticker, @x0, 52},
      {period, @x0 + Image.width(ticker) + 18,
       52 + Image.height(ticker) - Image.height(period) - 4}
    ]
  end

  defp level_words(level, index) do
    exp = RegentsWeb.Autolaunch.CoveredCallsFormat.at(level.expiry, "%a %-d %b")
    %{level: level, index: index, tag: text!("#{level.label} · #{exp}", 24, @field)}
  end

  defp still(story) do
    {:ok, logo} = Draw.stock_logo(story.ticker, @logo)
    badge = text!(story.badge, 24, @blue)
    pill_w = Image.width(badge) + 36
    initial = if !logo, do: text!(String.first(story.ticker), 76, @field)

    words =
      still_words(name(story.title), text!("$" <> story.symbol, 34, @muted), initial) ++
        [{badge, @words_x + 18, @strip_y + 196 + div(@pill_h - Image.height(badge), 2)}] ++
        legend(story)

    svg =
      still_frame_svg(%{
        top: @top,
        glow: @tangerine,
        logo: logo,
        chain: :base,
        pill: %{color: @blue, width: pill_w},
        mark_x: @words_x + pill_w + 12,
        extra_svg: legend_svg(story)
      })

    {:ok, still} = Image.copy_memory(flat(svg!(svg), words))
    still
  end

  defp name(words) do
    Enum.find_value([54, 48, 42], fn size ->
      layer = text!(words, size, @platinum)
      if Image.width(layer) <= 400, do: layer
    end) || text!(words, 36, @platinum)
  end

  defp legend(%{kind: :exposure}) do
    {ah, mh} = {text!("After hours", 26, @muted), text!("Market hours", 26, @muted)}
    right = @x1 - Image.width(mh)
    [{ah, right - 44 - Image.width(ah), 122}, {mh, right, 122}]
  end

  defp legend(_), do: []

  defp legend_svg(%{kind: :exposure}) do
    market_x = @x1 - Image.width(text!("Market hours", 26, @muted)) - 22
    after_x = market_x - 44 - Image.width(text!("After hours", 26, @muted))

    ~s|<circle cx="#{after_x}" cy="138" r="8" fill="#{@blue}"/>| <>
      ~s|<circle cx="#{market_x}" cy="138" r="8" fill="#{@tangerine}"/>|
  end

  defp legend_svg(_), do: ""

  defp frame(film, index) do
    story = film.story
    tip = story.from + ease(progress(index, @line_from, @line_to)) * (story.now - story.from)
    price = MarketStory.price_at(story.line, tip)
    {tip_x, tip_y} = {x(story, tip), y(film, price)}
    tag = text!(UsdValue.dollars(decimal(price)), 26, @field)
    tag_box = tag_box(tip_x, tip_y, tag)
    tip_color = color_at(story, tip)
    boxes = level_boxes(film, index)

    svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@chart_h}" viewBox="0 #{@chart_y} #{@width} #{@chart_h}">
      <defs>
        <linearGradient id="under" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#{@tangerine}" stop-opacity="0.22"/>
          <stop offset="1" stop-color="#{@tangerine}" stop-opacity="0.02"/>
        </linearGradient>
      </defs>
      #{levels_svg(film, index)}
      #{line_svg(film, tip)}
      #{dots_svg(film, tip, index)}
      #{tip_svg(tip_x, tip_y, tip_color, @field, index)}
      #{pill_svg(tag_box, tip_color)}
      #{Enum.map_join(boxes, "\n", fn {box, _, op} -> pill_svg(box, @blue, op) end)}
    </svg>
    """

    layers =
      [{svg!(svg), 0, @chart_y} | film.phase] ++
        Enum.map(boxes, fn {box, t, op} -> faded(box_text(box, t), op) end) ++
        [box_text(tag_box, tag) | film.figures]

    flat(film.still, layers)
  end

  defp x(story, at), do: @x0 + (at - story.from) / max(story.now - story.from, 1) * (@x1 - @x0)

  defp y(%{range: {lo, hi}}, price),
    do: @low - (price - lo) / max(hi - lo, 1.0e-12) * (@low - @high)

  defp line_svg(%{story: %{from: from}}, tip) when tip <= from, do: ""

  defp line_svg(film, tip) do
    story = film.story

    steps =
      story.bands
      |> Enum.flat_map(&[&1.from, &1.to])
      |> Enum.concat(Enum.map(story.line, &elem(&1, 0)))
      |> Enum.filter(&(&1 > story.from and &1 < tip))
      |> Enum.concat([story.from, tip])
      |> Enum.map(&(&1 * 1.0))
      |> Enum.sort()
      |> Enum.dedup()
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [from, to] ->
        %{
          from: x(story, from),
          to: x(story, to),
          y: y(film, MarketStory.price_at(story.line, from)),
          color: color_at(story, from)
        }
      end)

    under =
      "M#{n(@x0)} #{@floor} " <>
        Enum.map_join(steps, " ", &"L#{n(&1.from)} #{n(&1.y)} L#{n(&1.to)} #{n(&1.y)}") <>
        " L#{n(List.last(steps).to)} #{@floor} Z"

    fill = if story.kind == :exposure, do: "", else: ~s|<path d="#{under}" fill="url(#under)"/>|

    {strokes, _} =
      steps
      |> Enum.chunk_by(& &1.color)
      |> Enum.map_reduce(hd(steps).y, fn [first | _] = run, from_y ->
        path = Enum.map_join(run, " ", &"L#{n(&1.from)} #{n(&1.y)} L#{n(&1.to)} #{n(&1.y)}")

        {~s|<path d="M#{n(first.from)} #{n(from_y)} #{path}" fill="none" stroke="#{first.color}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>|,
         List.last(run).y}
      end)

    fill <> Enum.join(strokes, "\n")
  end

  defp color_at(%{kind: :exposure, bands: bands}, at) do
    case Enum.find(bands, &(&1.from <= at and at < &1.to)) do
      %{window: :after} -> @blue
      %{window: :market} -> @tangerine
      nil -> @muted
    end
  end

  defp color_at(_, _), do: @tangerine

  defp levels_svg(film, index) do
    Enum.map_join(film.levels, "\n", fn %{level: l, index: slot} ->
      ~s|<line x1="#{@x0}" y1="#{n(y(film, l.price))}" x2="#{@x1}" y2="#{n(y(film, l.price))}" stroke="#{@blue}" stroke-width="3" stroke-dasharray="10 10" opacity="#{n(rise(index, slot))}"/>|
    end)
  end

  defp level_boxes(film, index) do
    for %{level: l, index: slot, tag: tag} <- film.levels, op = rise(index, slot), op > 0.0 do
      {w, h} = {Image.width(tag) + 28, Image.height(tag) + 14}
      {%{x: @x1 - w, y: round(y(film, l.price)) - h - 6, w: w, h: h}, tag, op}
    end
  end

  defp rise(i, slot), do: progress(i, @line_to - 60 + slot * 12, @line_to - 60 + slot * 12 + @pop)

  defp dots_svg(%{story: story} = film, tip, index) do
    for {at, price} <- story.dots, at <= tip, into: "" do
      passed = round((at - story.from) / max(story.now - story.from, 1) * (@line_to - @line_from))
      grow = min(max((index - @line_from - passed) / @pop, 0.0), 1.0)

      ~s|<circle cx="#{n(x(story, at))}" cy="#{n(y(film, price))}" r="#{n(9 * grow)}" fill="#{@gold}" stroke="#{@field}" stroke-width="3"/>\n|
    end
  end

  defp tag_box(px, py, tag) do
    {w, h} = {Image.width(tag) + 28, Image.height(tag) + 14}
    left = if px + 24 + w > @width - 16, do: px - 24 - w, else: px + 24
    %{x: round(left), y: round(min(max(py - h / 2, @chart_y + 8), @floor - h - 8)), w: w, h: h}
  end
end
