defmodule RegentsWeb.Autolaunch.SyndicationController do
  @moduledoc "JSON Feed and RSS views of the same public auctions, markets, vaults and skills."
  use RegentsWeb, :controller

  alias Regents.Autolaunch.{Automations, Earn, MarketIntelligence, Trade}
  alias RegentsWeb.Autolaunch.MarketAnswer
  alias RegentsWeb.PublicResponse

  # Stock, Earn vault and automation entries are a committed catalog, not live
  # observations. They carry the day that catalog shipped (the multi-venue
  # Trade router, multi-protocol Earn aggregator and automations playbooks all
  # landed on 30 November 2026) so every item has an honest, stable date and
  # never looks fresher on each 30-second poll. Live spreads, yields, calls and
  # auctions carry their own observation times and so sort ahead of these.
  @catalog_published_at "2026-11-30T00:00:00Z"

  @doc false
  def catalog_published_at, do: @catalog_published_at

  def bundle(conn, %{"slug" => filename}) do
    case Automations.bundle(filename) do
      {:ok, markdown} ->
        conn
        |> put_resp_header("content-disposition", ~s(attachment; filename="SKILL.md"))
        |> PublicResponse.send_cached("text/markdown", markdown)

      :error ->
        send_resp(conn, 404, "Unknown automation")
    end
  end

  def feed_json(conn, _params) do
    origin = RegentsWeb.Endpoint.url()

    feed = %{
      version: "https://jsonfeed.org/version/1.1",
      title: "Autolaunch",
      home_page_url: origin <> "/autolaunch",
      feed_url: origin <> "/api/v1/autolaunch/feed.json",
      items: items(origin)
    }

    send_feed(conn, "application/feed+json", Jason.encode!(feed))
  end

  def feed_xml(conn, _params) do
    origin = RegentsWeb.Endpoint.url()
    feed_items = items(origin)
    entries = Enum.map_join(feed_items, &rss_item/1)
    build_date = MarketIntelligence.rfc2822(last_build_date(feed_items))

    rss = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0"><channel>
    <title>Autolaunch</title><link>#{xml(origin)}/autolaunch</link>
    <description>Auctions, stock markets, Earn vaults and recurring agent reads.</description>
    <lastBuildDate>#{xml(build_date)}</lastBuildDate>
    #{entries}</channel></rss>
    """

    send_feed(conn, "application/rss+xml", rss)
  end

  defp send_feed(conn, media, body) do
    conn
    |> register_before_send(&put_resp_header(&1, "cache-control", "public, max-age=30"))
    |> PublicResponse.send_cached(media, body)
  end

  defp items(origin) do
    {:ok, %{automations: skills}} = Automations.list()

    # The public market cache is supervised on serving nodes. Offline readers
    # can still supply observations through the dedicated intelligence cache.
    fallback =
      if Regents.Runtime.process_started?(Regents.Autolaunch.Supervisor), do: MarketAnswer.cache()

    snapshot = MarketIntelligence.snapshot(fallback_cache: fallback)

    (MarketIntelligence.feed_items(origin, snapshot) ++
       auction_items(origin) ++
       stock_items(origin, @catalog_published_at) ++
       vault_items(origin, @catalog_published_at) ++
       Enum.map(skills, fn skill ->
         item(
           origin <> skill.bundle_url,
           skill.title,
           skill.instructions,
           "Automation",
           @catalog_published_at
         )
       end))
    # A live reading without an observation time cannot say when it was true.
    |> Enum.filter(&MarketIntelligence.rfc2822(&1[:date_published]))
  end

  # The channel last changed when its newest item did.
  defp last_build_date(items) do
    items
    |> Enum.map(&parse_date(&1.date_published))
    |> Enum.reject(&is_nil/1)
    |> Enum.max(DateTime, fn -> parse_date(@catalog_published_at) end)
  end

  defp parse_date(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, parsed, _offset} -> parsed
      _invalid -> nil
    end
  end

  defp parse_date(_value), do: nil

  defp auction_items(origin) do
    case recent_auctions() do
      {:ok, %{data: auctions}} ->
        Enum.map(auctions, &auction_item(origin, &1))

      _unavailable ->
        [
          item(
            origin <> "/autolaunch/auctions",
            "Auction markets",
            "Latest auction data is unavailable.",
            "Auction",
            @catalog_published_at
          )
        ]
    end
  end

  defp recent_auctions do
    cache = MarketAnswer.cache()
    params = %{"limit" => "20", "sort" => "newest"}

    if Regents.Runtime.process_started?(cache) do
      case Cachex.get(cache, params) do
        {:ok, nil} -> read_recent_auctions(params)
        cached -> cached
      end
    end
  catch
    :exit, _restarting -> nil
  end

  defp read_recent_auctions(params) do
    supervisor = Regents.Autolaunch.TaskSupervisor

    if Regents.Runtime.repo_started?() && Regents.Runtime.process_started?(supervisor) do
      task = Task.Supervisor.async_nolink(supervisor, fn -> MarketAnswer.auctions(params) end)

      case Task.yield(task, 150) || Task.shutdown(task, :brutal_kill) do
        {:ok, result} -> result
        _unavailable -> nil
      end
    end
  end

  # An auction is dated by when it opened; one not open yet by when its record
  # last changed (it is created then, and only the chain readers touch it).
  defp auction_item(origin, auction) do
    published_at =
      [auction[:opened_at], auction[:record_updated_at]]
      |> Enum.find_value(@catalog_published_at, &parse_date/1)
      |> then(fn
        %DateTime{} = date -> DateTime.to_iso8601(date)
        fallback -> fallback
      end)

    item(
      origin <>
        "/api/v1/autolaunch/auctions/" <> URI.encode(auction.id, &URI.char_unreserved?/1),
      auction.title,
      "#{auction.chain} · #{auction.state} · #{auction.token_symbol}",
      "Auction",
      published_at
    )
  end

  defp stock_items(origin, published_at) do
    [:base, :robinhood]
    |> Enum.flat_map(&Trade.Catalog.assets/1)
    |> Enum.filter(&(&1.category == "stock"))
    |> Enum.map(fn asset ->
      currency = if asset.chain == :base, do: "USDC", else: "USDG"

      url =
        origin <>
          "/api/v1/autolaunch/trade/quote?" <>
          URI.encode_query(chain: asset.chain, sell: currency, buy: asset.symbol, amount: "100")

      item(
        url,
        asset.symbol,
        "#{asset.name} on #{Trade.Catalog.chain_name(asset.chain)}. Read the current 100 #{currency} quote.",
        "Stock",
        published_at
      )
    end)
  end

  defp vault_items(origin, published_at) do
    Enum.map(Earn.Catalog.products(), fn product ->
      url = origin <> "/api/v1/autolaunch/earn/products"

      %{
        item(
          url,
          product.market,
          "#{product.protocol} · #{product.asset} · #{Earn.Catalog.chain_name(product)}",
          "Earn",
          published_at
        )
        | id: url <> "#" <> URI.encode(product.id)
      }
    end)
  end

  defp item(url, title, content, tag, date_published),
    do: %{
      id: url,
      url: url,
      title: title,
      content_text: content,
      tags: [tag],
      date_published: date_published
    }

  defp rss_item(item) do
    pub_date = "<pubDate>#{xml(MarketIntelligence.rfc2822(item.date_published))}</pubDate>"
    categories = Enum.map_join(item.tags, &("<category>" <> xml(&1) <> "</category>"))

    """
    <item><guid isPermaLink="false">#{xml(item.id)}</guid><link>#{xml(item.url)}</link>
    <title>#{xml(item.title)}</title><description>#{xml(item.content_text)}</description>
    #{pub_date}#{categories}</item>
    """
  end

  defp xml(value) do
    value
    |> String.replace(
      ~r/[^\x{9}\x{A}\x{D}\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u,
      ""
    )
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
