defmodule RegentsWeb.Autolaunch.ShareCard do
  @moduledoc false

  use Phoenix.Component
  use RegentsWeb, :verified_routes

  import RegentsWeb.Autolaunch.ShareCard.Draw

  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, MarketCard}
  alias RegentsWeb.Autolaunch.{Paths, PublicDocuments}
  alias RegentsWeb.Autolaunch.ShareCard.{Cache, MarketPictures}
  alias RegentsWeb.Autolaunch.ShareVideo.MarketStory
  alias Vix.Vips.{Image, Operation}

  @width 1200
  @height 630
  @border 20
  @mark_x 56
  @mark_y 48
  @mark_h 32
  @strip_x 48
  @strip_w 584
  @inset 40
  @logo 112
  @logo_x @strip_x + @inset
  @words_x @logo_x + @logo + 28
  @words_right @strip_x + @strip_w - @inset
  @logo_top 24
  @name_top 22
  @ticker_top 90
  @chain_top 152
  @stats_top 214
  @row_h 62
  @line_gap 20
  @line_h 56
  @body_top 104
  @body_bottom @height - @border - 16
  @art_h 260
  @art_x 700
  @chain_mark_h 28
  @pill_h 42

  @field "#111110"
  @strip "#1c1c1a"
  @edge "#2e2d29"
  @platinum "#e5e3d2"
  @muted "#9a988c"
  @tangerine "#ff5b19"
  @powder "#aecacd"
  @blue "#8fc3ff"

  @mark_box {31, 46, 178, 106}
  @mark_squares [{31, 46}, {103, 46}, {175, 46}] ++
                  for(y <- [82, 118], x <- [31, 67, 103, 139, 175], do: {x, y})

  @spec meta(struct()) :: map()
  def meta(auction) do
    %{
      title: "#{auction.title} (#{auction.token_symbol}) auction on Autolaunch",
      description:
        "Bid on #{auction.token_symbol} on #{chain_name(chain(auction))}. Everyone pays the same price.",
      url: Paths.auction_url(auction),
      image: auction_image_url(auction, DateTime.utc_now()),
      image_alt: "#{auction.title} (#{auction.token_symbol}) auction figures on Autolaunch",
      record: Paths.auction_record_url(auction)
    }
    |> then(&Map.put(&1, :structured_data, PublicDocuments.auction_data(auction, &1)))
  end

  @spec market_meta(:covered_calls | :exposure, String.t()) :: map()
  def market_meta(kind, subject) do
    path =
      if kind == :covered_calls,
        do: "/autolaunch/stock/covered-call",
        else: "/autolaunch/stock/isolated-afters"

    [page_title: title, page_description: description] = PublicDocuments.page(path)

    %{
      title: "#{title} on Autolaunch",
      description: description,
      url:
        if(kind == :covered_calls,
          do: url(~p"/autolaunch/stock/covered-call"),
          else: url(~p"/autolaunch/stock/isolated-afters?#{[series: subject]}")
        ),
      image: market_image_url(kind, subject, DateTime.utc_now()),
      image_alt: "#{title} on Autolaunch: the stock's price and where the market stands"
    }
  end

  @spec how_it_works_meta() :: map()
  def how_it_works_meta do
    %{
      title: "How Autolaunch works",
      description:
        "Supply, trading fees and staking rewards for every Autolaunch token, Revstake and Memestock.",
      url: url(~p"/autolaunch/how-it-works"),
      image: url(~p"/images/autolaunch/og-how-it-works.png"),
      image_alt:
        "How Autolaunch works: Revstake has 100 billion tokens priced in REGENT; Memestock has 1 billion tokens paired with a stock."
    }
  end

  @spec token_meta(struct(), struct()) :: map()
  def token_meta(auction, token) do
    %{
      title: "#{auction.title} (#{auction.token_symbol}) on Autolaunch",
      description:
        "Trade and stake #{auction.token_symbol} on #{chain_name(chain(auction))}. Graduated from an Autolaunch auction.",
      url: Paths.token_url(auction),
      image: token_image_url(auction, DateTime.utc_now()),
      image_alt: "#{auction.title} (#{auction.token_symbol}) token figures on Autolaunch",
      record: Paths.token_record_url(token)
    }
    |> then(&Map.put(&1, :structured_data, PublicDocuments.token_data(auction, &1)))
  end

  @spec auction_image_url(struct(), DateTime.t()) :: String.t()
  def auction_image_url(a, now), do: Paths.auction_image_url(a, auction_version(a, now))

  @spec token_image_url(struct(), DateTime.t()) :: String.t()
  def token_image_url(a, now), do: Paths.token_image_url(a, bucket(now))

  @spec market_image_url(:covered_calls | :exposure, String.t(), DateTime.t()) :: String.t()
  def market_image_url(kind, subject, now), do: Paths.market_image_url(kind, subject, bucket(now))

  defp auction_version(%{state: s}, _) when s in [:graduated, :failed], do: Atom.to_string(s)
  defp auction_version(_, now), do: bucket(now)

  attr :share, :map, default: nil
  attr :title, :string, required: true
  attr :description, :string, required: true
  attr :path, :string, required: true

  def head(assigns) do
    share = assigns.share || site_meta(assigns)

    assigns =
      assign(assigns,
        share: share,
        record: share[:record],
        width: @width,
        height: @height,
        markdown: PublicDocuments.markdown?(assigns.path),
        structured_data: share[:structured_data] || PublicDocuments.structured_data()
      )

    ~H"""
    <link :if={@record} rel="alternate" type="application/json" href={@record} />
    <Regent.AgentMetadata.head
      title={@share.title}
      description={@share.description}
      canonical={@share.url}
      site_name="Autolaunch"
      site_type="app"
      image={@share.image}
      image_width={@width}
      image_height={@height}
      image_alt={@share.image_alt}
      twitter_site="@regents_sh"
      markdown={@markdown}
      agent_guide={url(~p"/llms.txt")}
      sitemap={url(~p"/sitemap.xml")}
      service_description={url(~p"/openapi.json")}
      structured_data={@structured_data}
    />
    """
  end

  defp site_meta(a) do
    %{
      title: a.title,
      description: a.description,
      url: PublicDocuments.url(a.path),
      image: url(~p"/images/autolaunch/og-image.png"),
      image_alt:
        "Autolaunch: onchain stocks for agents. DeFi for agents, with Revstake and Memestock."
    }
  end

  @spec auction_png(struct(), DateTime.t()) :: {:ok, binary()} | {:error, term()}
  def auction_png(auction, now) do
    Cache.fetch({:auction, auction.id}, auction_version(auction, now), fn ->
      rate = rate(auction)

      clearing =
        if is_binary(auction.current_clearing_price),
          do: Decimal.new(auction.current_clearing_price, max_digits: :infinity)

      with {:ok, points} <- Regents.Autolaunch.auction_price_points(auction.id, actor: nil),
           {:ok, face} <- launch(auction) do
        draw(face, %{
          badge: {countdown(auction, now), @blue},
          stats: [
            {"FDV", money(auction.fdv, rate, auction), @platinum},
            {"Price", money(clearing, rate, auction), @platinum}
          ],
          creator: creator(auction),
          line: line(points, auction.current_clearing_price)
        })
      end
    end)
  end

  @spec token_png(struct(), struct(), DateTime.t()) :: {:ok, binary()} | {:error, term()}
  def token_png(auction, token, now) do
    Cache.fetch({:token, auction.id}, bucket(now), fn ->
      rate = rate(auction)
      price = token.price_quote && Decimal.new(token.price_quote, max_digits: :infinity)

      with {:ok, face} <- launch(auction) do
        draw(face, %{
          badge: {"Graduated", @powder},
          stats: [
            {"FDV", money(token.market_cap, rate, auction), @platinum},
            {"Price", money(price, rate, auction), @platinum}
          ],
          creator: creator(auction),
          line: nil
        })
      end
    end)
  end

  @spec market_png(:covered_calls | :exposure, String.t(), DateTime.t()) ::
          {:ok, binary()} | {:error, term()}
  def market_png(kind, subject, now) do
    MarketPictures.fetch({kind, subject}, bucket(now), fn ->
      with {:ok, story} <- MarketStory.read(kind, subject, nil),
           {:ok, logo} <- stock_logo(story.ticker, @logo) do
        draw(
          %{
            chain: :base,
            color: @tangerine,
            logo: logo,
            name: story.title,
            name_sizes: [52, 46, 40, 34, 30],
            ticker: "$" <> story.symbol,
            symbol: story.ticker
          },
          %{
            badge: {story.badge, @blue},
            stats: Enum.map(story.figures, fn {l, v} -> {l, v, @platinum} end),
            creator: nil,
            line: MarketStory.samples(story, 80)
          }
        )
      end
    end)
  end

  defp countdown(auction, now) do
    case standing(auction, now) do
      {"Time left", left, _} -> "Ends in " <> left
      {_, s, _} -> s
    end
  end

  defp creator(auction) do
    conns =
      AutolaunchHelpers.connections_for(
        auction,
        AutolaunchHelpers.creator_connections_for([auction])
      )

    with %{text: text} <- MarketCard.creator_name(auction, conns), do: plain(text)
  end

  defp line(points, current) do
    prices = Enum.map(points, &Decimal.to_float(&1.clearing_price))

    cur =
      if current,
        do: [current |> Decimal.new(max_digits: :infinity) |> Decimal.to_float()],
        else: []

    case prices ++ cur do
      [_, _ | _] = list -> list
      _ -> nil
    end
  end

  defp launch(a) do
    with {:ok, logo} <- logo(a, @logo) do
      {:ok,
       %{
         chain: chain(a),
         color: color(a.image_color),
         logo: logo,
         name: plain(a.title),
         name_sizes: [52, 46, 40],
         ticker: ticker(a),
         symbol: a.token_symbol
       }}
    end
  end

  defp draw(%{chain: chain, color: color, logo: logo} = face, card) do
    with {:ok, words} <- words(face, card),
         layout = layout(words, card.line, chain),
         {:ok, {canvas, _}} <- Operation.svgload_buffer(svg(chain, color, logo, card, layout)),
         {:ok, picture} <- place(canvas, words, layout, logo),
         do: Image.write_to_buffer(picture, ".png")
  end

  defp words(face, card) do
    stats = Enum.reject(card.stats, &is_nil(elem(&1, 1)))
    {badge, badge_color} = card.badge

    with {:ok, site} <- layer("autolaunch.sh", 30, @muted),
         {:ok, badge} <- layer(badge, 24, badge_color),
         {:ok, initial} <- initial(face.symbol),
         {:ok, stats} <- stat_layers(stats) do
      {:ok,
       %{
         site: site,
         ticker: face.ticker,
         badge: {badge, badge_color},
         initial: initial,
         stats: stats,
         name: face.name,
         name_sizes: face.name_sizes,
         creator: card.creator
       }}
    end
  end

  defp stat_layers(stats) do
    Enum.reduce_while(Enum.reverse(stats), {:ok, []}, fn {label, value, color}, {:ok, done} ->
      with {:ok, label} <- layer(label, 28, @muted),
           {:ok, value} <-
             figure_ok(value, color, @words_right - @logo_x - Image.width(label) - 24, [
               40,
               36,
               32
             ]) do
        {:cont, {:ok, [{label, value} | done]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp layout(words, line, chain) do
    stats_bottom = @stats_top + length(words.stats) * @row_h
    strip_h = stats_bottom + if(line, do: @line_gap + @line_h + 28, else: 24)
    {badge, _} = words.badge

    %{
      top: @body_top + div(@body_bottom - @body_top - strip_h, 2),
      strip_h: strip_h,
      rows: length(words.stats),
      line_top: stats_bottom + @line_gap,
      badge_w: Image.width(badge) + 36,
      chain_w: mark_width(chain, @chain_mark_h)
    }
  end

  defp place(canvas, words, layout, logo) do
    top = layout.top
    max_w = @words_right - @words_x

    with {:ok, name} <-
           if(words.name == "",
             do: {:ok, nil},
             else: sized(words.name, @platinum, max_w, words.name_sizes)
           ),
         {:ok, ticker} <- sized(words.ticker, @muted, max_w, [34, 30, 28]),
         {:ok, creator} <- creator_words(words.creator, layout) do
      {badge, _} = words.badge

      ([
         {words.site, {site_x(), @mark_y + div(@mark_h - Image.height(words.site), 2)}},
         {ticker, {@words_x, top + @ticker_top}},
         {badge, {@logo_x + 18, top + @chain_top + div(@pill_h - Image.height(badge), 2)}}
       ] ++
         if(name, do: [{name, {@words_x, top + @name_top}}], else: []) ++
         if(creator,
           do: [
             {creator,
              {@words_right - Image.width(creator),
               top + @chain_top + div(@pill_h - Image.height(creator), 2)}}
           ],
           else: []
         ) ++
         if(!logo and match?(%Image{}, words.initial),
           do: [
             {words.initial,
              {@logo_x + div(@logo - Image.width(words.initial), 2),
               top + @logo_top + div(@logo - Image.height(words.initial), 2)}}
           ],
           else: []
         ) ++
         stats_at(words.stats, top))
      |> composite(canvas)
    end
  end

  defp stats_at(stats, top) do
    stats
    |> Enum.with_index()
    |> Enum.flat_map(fn {{label, value}, i} ->
      mid = top + @stats_top + i * @row_h + div(@row_h, 2)

      [
        {label, {@logo_x, mid - div(Image.height(label), 2)}},
        {value, {@words_right - Image.width(value), mid - div(Image.height(value), 2)}}
      ]
    end)
  end

  defp creator_words(nil, _), do: {:ok, nil}

  defp creator_words(creator, l),
    do:
      sized(
        "by " <> creator,
        @muted,
        @words_right - (@logo_x + 18 + l.badge_w + 6 + l.chain_w + 20),
        [28, 26, 24]
      )

  defp composite(parts, canvas) do
    Enum.reduce_while(parts, {:ok, canvas}, fn {layer, {x, y}}, {:ok, pic} ->
      case Operation.composite2(pic, layer, :VIPS_BLEND_MODE_OVER, x: x, y: y) do
        {:ok, pic} -> {:cont, {:ok, pic}}
        error -> {:halt, error}
      end
    end)
  end

  defp site_x do
    {_, _, w, h} = @mark_box
    @mark_x + round(@mark_h * w / h) + 20
  end

  defp svg(chain, color, logo, card, layout) do
    {_, badge_color} = card.badge
    top = layout.top
    chain_y = top + @chain_top
    {cx, cy} = {@logo_x + div(@logo, 2), top + @logo_top + div(@logo, 2)}

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}">
      <defs>
        <radialGradient id="glow" cx="#{cx / @width}" cy="#{cy / @height}" r="0.6">
          <stop offset="0" stop-color="#{color}" stop-opacity="0.14"/><stop offset="1" stop-color="#{color}" stop-opacity="0"/>
        </radialGradient>
        <linearGradient id="under" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#{@tangerine}" stop-opacity="0.28"/><stop offset="1" stop-color="#{@tangerine}" stop-opacity="0"/>
        </linearGradient>
        <clipPath id="round"><circle cx="#{cx}" cy="#{cy}" r="#{div(@logo, 2)}"/></clipPath>
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{@tangerine}"/>
      <rect x="#{@border}" y="#{@border}" width="#{@width - 2 * @border}" height="#{@height - 2 * @border}" rx="36" fill="#{@field}"/>
      <rect x="#{@border}" y="#{@border}" width="#{@width - 2 * @border}" height="#{@height - 2 * @border}" rx="36" fill="url(#glow)"/>
      #{mark_svg(@mark_x, @mark_y, @mark_h, 1)}
      #{mark_svg(@art_x, div(@height - @art_h, 2), @art_h, 0.12)}
      <rect x="#{@strip_x}" y="#{top}" width="#{@strip_w}" height="#{layout.strip_h}" rx="40" fill="#{@strip}" stroke="#{@edge}" stroke-width="2"/>
      #{if logo, do: ~s|<image x="#{@logo_x}" y="#{top + @logo_top}" width="#{@logo}" height="#{@logo}" clip-path="url(#round)" href="data:image/png;base64,#{Base.encode64(logo)}"/>|, else: ~s|<circle cx="#{cx}" cy="#{cy}" r="#{div(@logo, 2)}" fill="#{color}"/>|}
      <rect x="#{@logo_x}" y="#{chain_y}" width="#{layout.badge_w}" height="#{@pill_h}" rx="#{div(@pill_h, 2)}" fill="none" stroke="#{badge_color}" stroke-width="2"/>
      <image x="#{@logo_x + 18 + layout.badge_w + 6}" y="#{chain_y + div(@pill_h - @chain_mark_h, 2)}" width="#{mark_width(chain, @chain_mark_h)}" height="#{@chain_mark_h}" href="data:image/svg+xml;base64,#{Base.encode64(chain_mark(chain))}"/>
      #{Enum.map_join(0..(layout.rows - 1)//1, &~s|<rect x="#{@logo_x}" y="#{top + @stats_top + &1 * @row_h}" width="#{@words_right - @logo_x}" height="2" fill="#{@edge}"/>|)}
      #{line_svg(card.line, top + layout.line_top)}
    </svg>
    """
  end

  defp mark_svg(x, y, height, opacity) do
    {left, top, _, box_h} = @mark_box

    sq =
      Enum.map_join(@mark_squares, fn {sx, sy} ->
        ~s|<rect x="#{sx}" y="#{sy}" width="34" height="34"/>|
      end)

    ~s|<g fill="#{@tangerine}" fill-opacity="#{opacity}" transform="translate(#{x} #{y}) scale(#{height / box_h}) translate(#{-left} #{-top})">#{sq}</g>|
  end

  defp line_svg(nil, _), do: ""

  defp line_svg(prices, top) do
    {low, high} = Enum.min_max(prices)
    {bottom, left, width} = {top + @line_h, @logo_x, @words_right - @logo_x}
    step = width / (length(prices) - 1)

    path =
      prices
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {p, i} ->
        py =
          if high == low, do: top + @line_h / 2, else: top + @line_h * (high - p) / (high - low)

        "#{Float.round((left + i * step) * 1.0, 1)},#{Float.round(py * 1.0, 1)}"
      end)

    """
    <polygon points="#{left},#{bottom} #{path} #{left + width},#{bottom}" fill="url(#under)"/>
    <polyline points="#{path}" fill="none" stroke="#{@tangerine}" stroke-width="4" stroke-linejoin="round" stroke-linecap="round"/>
    """
  end

  defp initial(symbol) do
    case symbol |> plain() |> String.first() do
      nil -> {:ok, nil}
      letter -> layer(String.upcase(letter), 56, @field)
    end
  end
end
