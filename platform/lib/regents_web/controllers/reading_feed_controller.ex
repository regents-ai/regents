defmodule RegentsWeb.ReadingFeedController do
  @moduledoc """
  RSS 2.0 syndication feeds for Regents Labs Articles (`/articles/feed.xml`) and
  Paper Pro Daily (`/paper-pro-daily/feed.xml`).
  """
  use RegentsWeb, :controller

  alias Regents.{Blog, PaperProDaily}
  alias RegentsWeb.PaperProDaily.Reading
  alias RegentsWeb.{PublicDocuments, PublicResponse}

  @feed_limit 50

  # XML body is constructed from published database records with strict XML 1.0 escaping.
  # sobelow_skip ["XSS.SendResp"]
  def articles_rss(conn, _params) do
    posts = fetch_articles()
    feed_url = PublicDocuments.url("/articles/feed.xml")
    site_url = PublicDocuments.url("/articles")

    items =
      Enum.map(posts, fn post ->
        link = PublicDocuments.url("/articles/#{post.slug}")

        summary =
          case Map.get(post, :description, "") do
            text when is_binary(text) and text != "" ->
              text

            _ ->
              "#{post.title}, by #{article_authors(post)}, in Regents Labs Articles."
          end

        %{
          title: post.title,
          link: link,
          guid: link,
          description: summary,
          pub_date: rfc822(post.date)
        }
      end)

    xml =
      build_rss(
        "Regents Labs Articles",
        "Essays, releases, and technical writeups from Regents Labs.",
        site_url,
        feed_url,
        items
      )

    send_rss(conn, xml)
  end

  # XML body is constructed from published database records with strict XML 1.0 escaping.
  # sobelow_skip ["XSS.SendResp"]
  def papers_rss(conn, _params) do
    papers = fetch_papers()
    feed_url = PublicDocuments.url("/paper-pro-daily/feed.xml")
    site_url = PublicDocuments.url("/paper-pro-daily")

    items =
      Enum.map(papers, fn paper ->
        link = Reading.url(paper)
        byline = Reading.byline(paper)

        description =
          [
            if(byline != "", do: "Authors: #{byline}."),
            "Analysis model: #{paper.author}.",
            "Source paper: #{paper.arxiv_url}"
          ]
          |> Enum.reject(&is_nil/1)
          |> Enum.join(" ")

        %{
          title: paper.title,
          link: link,
          guid: link,
          description: description,
          pub_date: rfc822(paper.date)
        }
      end)

    xml =
      build_rss(
        "Paper Pro Daily · Regents Labs",
        "Daily research papers reviewed with ChatGPT Pro across agentic systems, finance, security, and AI research.",
        site_url,
        feed_url,
        items
      )

    send_rss(conn, xml)
  end

  defp send_rss(conn, xml) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("access-control-allow-methods", "GET, HEAD, OPTIONS")
    |> PublicResponse.send_cached("application/rss+xml", xml)
  end

  defp fetch_articles do
    if Regents.Runtime.repo_started?() do
      case Blog.post_feed(page: [limit: @feed_limit]) do
        {:ok, %{results: posts}} -> posts
        _ -> []
      end
    else
      []
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      []
  end

  defp fetch_papers do
    if Regents.Runtime.repo_started?() do
      case PaperProDaily.paper_feed(page: [limit: @feed_limit]) do
        {:ok, %{results: papers}} -> papers
        _ -> []
      end
    else
      []
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error, Ecto.QueryError, Ash.Error.Unknown] ->
      []
  end

  defp article_authors(%{authors: authors}) when is_list(authors) and authors != [],
    do: Enum.map_join(authors, ", ", & &1.name)

  defp article_authors(%{author: author}) when is_binary(author), do: author
  defp article_authors(_), do: "Regents Labs"

  defp build_rss(title, description, site_url, feed_url, items) do
    last_build =
      case items do
        [%{pub_date: pub_date} | _] -> pub_date
        [] -> rfc822(Date.utc_today())
      end

    entries =
      Enum.map_join(items, "\n", fn item ->
        """
            <item>
              <title>#{escape(item.title)}</title>
              <link>#{escape(item.link)}</link>
              <guid isPermaLink="true">#{escape(item.guid)}</guid>
              <pubDate>#{item.pub_date}</pubDate>
              <description>#{escape(item.description)}</description>
            </item>\
        """
      end)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
      <channel>
        <title>#{escape(title)}</title>
        <link>#{escape(site_url)}</link>
        <description>#{escape(description)}</description>
        <language>en-us</language>
        <lastBuildDate>#{last_build}</lastBuildDate>
        <atom:link href="#{escape(feed_url)}" rel="self" type="application/rss+xml" />
    #{entries}
      </channel>
    </rss>
    """
  end

  defp rfc822(%Date{} = date) do
    date
    |> DateTime.new!(~T[12:00:00], "Etc/UTC")
    |> Calendar.strftime("%a, %d %b %Y %H:%M:%S +0000")
  end

  defp escape(text) when is_binary(text) do
    text
    |> String.replace(
      ~r/[^\x{09}\x{0A}\x{0D}\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u,
      ""
    )
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  defp escape(_), do: ""
end
