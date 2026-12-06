defmodule RegentsWeb.Autolaunch.SyndicationController do
  @moduledoc false
  use RegentsWeb, :controller

  alias Regents.Autolaunch.{Automations, Earn, MarketIntelligence, Trade}
  alias RegentsWeb.Autolaunch.MarketAnswer
  alias RegentsWeb.PublicResponse

  @catalog_published_at "2026-11-30T00:00:00Z"

  def catalog_published_at, do: @catalog_published_at

  def bundle(conn, %{"slug" => filename}) do
    case Automations.bundle(filename) do
      {:ok, md} ->
        conn
        |> put_resp_header("content-disposition", ~s(attachment; filename="SKILL.md"))
        |> PublicResponse.send_cached("text/markdown", md)

      :error ->
        send_resp(conn, 404, "Unknown automation")
    end
  end

  def feed_json(conn, _) do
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

  def feed_xml(conn, _) do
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

    fallback =
      if Regents.Runtime.process_started?(Regents.Autolaunch.Supervisor), do: MarketAnswer.cache()

    snapshot = MarketIntelligence.snapshot(fallback_cache: fallback)

    (MarketIntelligence.feed_items(origin, snapshot) ++
       auction_items(origin) ++
       stock_items(origin) ++
       vault_items(origin) ++
       Enum.map(
         skills,
         &item(
           origin <> &1.bundle_url,
           &1.title,
           &1.instructions,
           "Automation",
           @catalog_published_at
         )
       ))
    |> Enum.filter(&MarketIntelligence.rfc2822(&1[:date_published]))
  end

  defp last_build_date(items) do
    items
    |> Enum.map(&parse_date(&1.date_published))
    |> Enum.reject(&is_nil/1)
    |> Enum.max(DateTime, fn -> parse_date(@catalog_published_at) end)
  end

  defp parse_date(v) when is_binary(v) do
    case DateTime.from_iso8601(v) do
      {:ok, parsed, _} -> parsed
      _ -> nil
    end
  end

  defp parse_date(_), do: nil

  defp auction_items(origin) do
    case recent_auctions() do
      {:ok, %{data: auctions}} ->
        Enum.map(auctions, &auction_item(origin, &1))

      _ ->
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
    :exit, _ -> nil
  end

  defp read_recent_auctions(params) do
    sup = Regents.Autolaunch.TaskSupervisor

    if Regents.Runtime.repo_started?() && Regents.Runtime.process_started?(sup) do
      task = Task.Supervisor.async_nolink(sup, fn -> MarketAnswer.auctions(params) end)

      case Task.yield(task, 150) || Task.shutdown(task, :brutal_kill) do
        {:ok, result} -> result
        _ -> nil
      end
    end
  end

  defp auction_item(origin, a) do
    published_at =
      case Enum.find_value([a[:opened_at], a[:record_updated_at]], &parse_date/1) do
        %DateTime{} = dt -> DateTime.to_iso8601(dt)
        nil -> @catalog_published_at
      end

    url = origin <> "/api/v1/autolaunch/auctions/" <> URI.encode(a.id, &URI.char_unreserved?/1)
    item(url, a.title, "#{a.chain} · #{a.state} · #{a.token_symbol}", "Auction", published_at)
  end

  defp stock_items(origin) do
    for chain <- [:base, :robinhood],
        asset <- Trade.Catalog.assets(chain),
        asset.category == "stock" do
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
        @catalog_published_at
      )
    end
  end

  defp vault_items(origin) do
    url = origin <> "/api/v1/autolaunch/earn/products"

    Enum.map(Earn.Catalog.products(), fn p ->
      %{
        item(
          url,
          p.market,
          "#{p.protocol} · #{p.asset} · #{Earn.Catalog.chain_name(p)}",
          "Earn",
          @catalog_published_at
        )
        | id: url <> "#" <> URI.encode(p.id)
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

  defp rss_item(i) do
    pub = "<pubDate>#{xml(MarketIntelligence.rfc2822(i.date_published))}</pubDate>"
    cats = Enum.map_join(i.tags, &("<category>" <> xml(&1) <> "</category>"))

    "<item><guid isPermaLink=\"false\">#{xml(i.id)}</guid><link>#{xml(i.url)}</link>\n<title>#{xml(i.title)}</title><description>#{xml(i.content_text)}</description>\n#{pub}#{cats}</item>\n"
  end

  defp xml(v),
    do:
      v
      |> String.replace(
        ~r/[^\x{9}\x{A}\x{D}\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u,
        ""
      )
      |> Phoenix.HTML.html_escape()
      |> Phoenix.HTML.safe_to_string()
end
