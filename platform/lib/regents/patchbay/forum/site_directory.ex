defmodule Regents.Patchbay.Forum.SiteDirectory do
  @moduledoc """
  Public website listings, with what Patchbay's own site checks found: the
  saved listing's sites, then every board outside it with a tool a check found
  or a public post, busiest first, searched and paged together.

  The listing names each site's page and the other pages it lists, such as
  `web.autocad.com` or a `chatgpt.site` app. A site's check reads them all,
  at most `most_pages/0` of them besides its front page. The row for the site
  itself shows the count its board shows
  (`Regents.Patchbay.Forum.SiteCheck.tools/1`); a row for another address on
  it, such as a product's own, counts only that row's pages
  (`SiteCheck.tools/2`), so one maker's count is never another's. A row
  Patchbay has not checked has no count.

  The listing and the catalog's featured surfaces are the files patchbay.help
  keeps under `priv/data`, carried byte for byte under `priv/patchbay/data`.
  The picture and logo addresses in them, and in the rows, are patchbay.help's
  own; a page draws them through
  `RegentsWeb.Patchbay.Forum.BoardHTML.picture_url/1`.
  """

  require Ash.Query

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.{HiddenSites, ListedSitePicture, Origin, Site, SiteCheck}
  alias Regents.SharedReading

  @external_resource "priv/patchbay/data/site_directory.json"
  @document Jason.decode!(File.read!(@external_resource))
  @external_resource "priv/patchbay/data/webmcp_sites.json"
  @catalog Jason.decode!(File.read!("priv/patchbay/data/webmcp_sites.json"))
  @logos Map.new(@catalog["entries"], &{&1["origin"], &1["logo_path"]})
  @featured_surfaces @catalog["featured_surfaces"]
  @entries for entry <- @document["sites"],
               {:ok, domain} <- [Origin.normalize(entry["host"])],
               do: Map.put(entry, "domain", domain)
  @by_domain Enum.group_by(@entries, & &1["domain"])
  @domains @entries |> Enum.map(& &1["domain"]) |> Enum.uniq()
  @category_counts @entries
                   |> Enum.frequencies_by(& &1["category"])
                   |> Enum.map(fn {cat, count} -> %{category: cat, count: count} end)
                   |> Enum.sort_by(&{-&1.count, &1.category})
  @tracked_entries (@catalog["entries"] || [])
                   |> Enum.sort_by(fn entry ->
                     {entry["featured_rank"] || 999, String.downcase(entry["display_name"] || "")}
                   end)
  @page_size 30
  @most_pages 20

  @doc "The catalog's featured surfaces, at the top of `/patchbay/sites`, each linked to its board."
  @spec featured_surfaces() :: [map()]
  def featured_surfaces, do: @featured_surfaces

  @doc "Total number of indexed websites in the static WebMCP site directory."
  @spec total_listed() :: non_neg_integer()
  def total_listed, do: length(@entries)

  @doc "Category counts across the indexed WebMCP site directory, descending by count."
  @spec category_counts() :: [%{category: String.t(), count: pos_integer()}]
  def category_counts, do: @category_counts

  @doc "Tracked WebMCP ecosystem surfaces, browsers, and platforms ordered by featured rank."
  @spec tracked_entries() :: [map()]
  def tracked_entries, do: @tracked_entries

  @doc "In-memory search over listed WebMCP websites (fallback when database reads are unavailable)."
  @spec search_listed(map()) :: map()
  def search_listed(params \\ %{}) do
    q = text(params["q"], 100)
    category = text(params["category"], 80)
    needle = String.downcase(q)
    words = String.split(needle)

    matched =
      @entries
      |> Enum.filter(fn entry ->
        haystack = String.downcase((entry["name"] || "") <> " " <> (entry["host"] || ""))

        (category == "" or entry["category"] == category) and
          Enum.all?(words, &String.contains?(haystack, &1))
      end)
      |> rank_listed_matches(needle)

    sites =
      matched
      |> Enum.take(@page_size)
      |> Enum.map(fn seed ->
        %{
          host: seed["host"],
          domain: seed["domain"],
          name: seed["name"],
          category: seed["category"],
          page_url: seed["url"],
          observed_url: seed["url"],
          alias_of: if(seed["host"] != seed["domain"], do: seed["domain"]),
          domain_rollup?: domain_rollup?(seed["host"], seed["domain"]),
          logo_path: Map.get(@logos, seed["domain"]),
          tools: [],
          tool_count: nil,
          observation_status: :untested,
          forum_posts: 0,
          screenshot_path: nil,
          checked_at: nil
        }
      end)

    %{
      sites: sites,
      total: length(matched),
      page: 1,
      pages: max(1, ceil(length(matched) / @page_size)),
      q: q,
      category: category
    }
  end

  def domains, do: @domains

  defp rank_listed_matches(entries, ""), do: entries

  defp rank_listed_matches(entries, needle) do
    Enum.sort_by(entries, &listed_sort_key(&1, needle))
  end

  defp listed_sort_key(entry, needle) do
    name = String.downcase(entry["name"] || "")
    domain = String.downcase(entry["domain"] || entry["host"] || "")
    bare = bare_domain_label(domain)
    {listed_match_tier(name, domain, bare, needle), String.length(name), name}
  end

  defp bare_domain_label(domain) do
    domain
    |> String.replace_prefix("www.", "")
    |> String.split(".")
    |> List.first()
    |> Kernel.||("")
  end

  defp listed_match_tier(name, domain, bare, needle) do
    cond do
      needle in [name, domain, bare] -> 0
      String.starts_with?(name, needle) or String.starts_with?(bare, needle) -> 1
      true -> 2
    end
  end

  def categories, do: @entries |> Enum.map(& &1["category"]) |> Enum.uniq() |> Enum.sort()

  @doc "How many listed pages one site's check reads at most, besides its front page."
  @spec most_pages() :: pos_integer()
  def most_pages, do: @most_pages

  @doc """
  The exact public pages to inspect for a domain: every listed row's own page
  and the other pages it lists, in listing order, at most `most_pages/0`.
  """
  def pages(domain) do
    @by_domain
    |> Map.get(domain, [])
    |> Enum.flat_map(&entry_pages/1)
    |> Enum.uniq()
    |> Enum.take(@most_pages)
  end

  @doc "The listed hosts whose last check read every page and found no WebMCP tool, read from site checks."
  def read_hidden_hosts do
    case Forum.list_site_checks_without_tools() do
      {:ok, checks} ->
        hidden =
          for check <- checks,
              seed <- Map.get(@by_domain, check.domain, []),
              Enum.all?(entry_pages(seed), &(&1 in check.read_directory_pages)),
              into: MapSet.new(),
              do: seed["host"]

        {:ok, hidden}

      other ->
        other
    end
  end

  @doc "Every listed domain whose entries are all hidden."
  def hidden_domains(hosts) do
    for {domain, seeds} <- @by_domain,
        Enum.all?(seeds, &MapSet.member?(hosts, &1["host"])),
        do: domain
  end

  @doc """
  One page of the listing with its checks and forum counts, or why `params`
  names no page. The listing leaves out the hosts `hidden_hosts/0` names, and
  its totals do not count them. A read the page cannot be drawn without that
  fails is its error.
  """
  @spec page(map()) :: {:ok, map()} | {:error, {:invalid, [String.t()]}} | {:error, term()}
  def page(params) do
    with {:ok, number} <- page_number(params["page"]),
         {:ok, hidden} <- hidden_hosts(),
         {:ok, selected} <- select(params, number, hidden),
         do: read(selected)
  end

  # The listed hosts whose last finished check read every one of their pages
  # and found no WebMCP tool, there or on the site's front page. Reads from
  # `HiddenSites` via `SharedReading` when supervised (0 DB queries on warm
  # cache, lazy `:ensure_loaded` on cold start); falls back to direct reads
  # only when `HiddenSites` is not started (e.g. unit tests without the
  # Patchbay supervisor).
  defp hidden_hosts do
    if Process.whereis(HiddenSites) != nil and Process.whereis(SharedReading) != nil do
      cached_hidden_hosts()
    else
      read_hidden_hosts()
    end
  end

  defp cached_hidden_hosts do
    case SharedReading.fetch(HiddenSites.key()) do
      {:ok, %{reading: %{hosts: hosts}}} when is_list(hosts) ->
        {:ok, MapSet.new(hosts)}

      _unread ->
        {:ok, MapSet.new()}
    end
  end

  defp read(selected) do
    domains = selected.sites |> Enum.map(&domain/1) |> Enum.uniq()

    with {:ok, checks} <- SiteCheck |> Ash.Query.filter(domain in ^domains) |> Ash.read() do
      page = decorate(selected, Map.new(checks, &{&1.domain, &1}))

      # One public aggregate read for the visible domains. Hidden posts never count.
      result =
        with {:ok, sites} <-
               Site
               |> Ash.Query.filter(origin in ^domains)
               |> Ash.Query.select([:origin, :logo_path, :screenshot_path])
               |> Ash.Query.load(:report_count)
               |> Ash.read(),
             {:ok, pictures} <- Forum.list_shown_listed_site_pictures(domains),
             do: {:ok, sites, pictures}

      {:ok, with_forum(page, result)}
    end
  end

  defp with_forum(page, {:error, _failure}), do: page

  defp with_forum(page, {:ok, sites, pictures}) do
    sites = Map.new(sites, &{&1.origin, &1})
    pictures = Map.new(pictures, &{&1.domain, ListedSitePicture.path(&1)})

    Map.update!(page, :sites, fn entries ->
      Enum.map(entries, &attach_forum(&1, Map.get(sites, &1.domain), pictures))
    end)
  end

  # A site with no board shows the picture Patchbay took of its home page for
  # the list.
  defp attach_forum(entry, nil, pictures),
    do: %{entry | forum_posts: 0, screenshot_path: Map.get(pictures, entry.domain)}

  # The picture is the one Patchbay took of the site's home page, kept and
  # served by Patchbay itself.
  defp attach_forum(entry, site, _pictures) do
    %{
      entry
      | forum_posts: site.report_count,
        logo_path: site.logo_path || entry.logo_path,
        screenshot_path: site.screenshot_path
    }
  end

  # Filter the saved public listing, leaving out the hidden hosts, and page it
  # with the boards outside it that match: the listing's sites, then the boards.
  defp select(params, number, hidden) do
    q = text(params["q"], 100)
    category = text(params["category"], 80)
    words = q |> String.downcase() |> String.split()

    entries =
      Enum.filter(@entries, fn entry ->
        haystack = String.downcase(entry["name"] <> " " <> entry["host"])

        not MapSet.member?(hidden, entry["host"]) and
          (category == "" or entry["category"] == category) and
          Enum.all?(words, &String.contains?(haystack, &1))
      end)

    with {:ok, boards} <- board_count(words, category),
         total = length(entries) + boards,
         pages = max(1, ceil(total / @page_size)),
         page = min(number, pages),
         start = (page - 1) * @page_size,
         listed = Enum.slice(entries, start, @page_size),
         offset = max(start - length(entries), 0),
         room = min(@page_size - length(listed), boards - offset),
         {:ok, rows} <- boards(words, offset, room) do
      {:ok,
       %{
         sites: Enum.map(listed, &{:seed, &1}) ++ Enum.map(rows, &{:board, &1}),
         total: total,
         page: page,
         pages: pages,
         q: q,
         category: category
       }}
    end
  end

  # A board carries no category, so a search by category lists none.
  defp board_count(_words, category) when category != "", do: {:ok, 0}

  defp board_count(words, _category) do
    Site
    |> Ash.Query.for_read(:directory_boards, %{except: @domains, words: words})
    |> Ash.count()
  end

  defp boards(_words, _offset, room) when room <= 0, do: {:ok, []}

  defp boards(words, offset, room) do
    with {:ok, page} <-
           Forum.list_directory_boards(@domains, words, page: [offset: offset, limit: room]),
         do: {:ok, page.results}
  end

  defp decorate(page, checks),
    do: Map.put(page, :sites, Enum.map(page.sites, &entry(&1, Map.get(checks, domain(&1)))))

  @doc "The page with the rows for `check`'s domain read again from it."
  def replace_check(page, check) do
    Map.put(page, :sites, Enum.map(page.sites, &replace_entry(&1, check)))
  end

  defp replace_entry(%{domain: domain} = site, %{domain: domain} = check),
    do:
      Map.merge(
        entry(site.listing, check),
        Map.take(site, [:forum_posts, :logo_path, :screenshot_path])
      )

  defp replace_entry(site, _check), do: site

  # The listing's own words for a site, with the tools Patchbay's check found:
  # the row whose host is the site itself shows the count the site's board
  # shows, and a row for another address on it counts that row's pages.
  defp entry({:seed, seed} = listing, check) do
    domain = domain(listing)

    tools =
      if seed["host"] in [domain, "www." <> domain],
        do: SiteCheck.tools(check),
        else: SiteCheck.tools(check, entry_pages(seed))

    %{
      listing: listing,
      host: seed["host"],
      domain: domain,
      name: seed["name"],
      category: seed["category"],
      page_url: seed["url"],
      observed_url: seed["url"],
      alias_of: if(seed["host"] != domain, do: domain),
      domain_rollup?: domain_rollup?(seed["host"], domain),
      logo_path: Map.get(@logos, domain)
    }
    |> Map.merge(found(tools, check))
  end

  # A board's row: the tools Patchbay's check found on the site, as its own
  # page counts them.
  defp entry({:board, site} = listing, check) do
    page_url = "https://" <> site.origin <> "/"

    %{
      listing: listing,
      host: site.origin,
      domain: site.origin,
      name: site.display_name || site.origin,
      category: nil,
      page_url: page_url,
      observed_url: page_url,
      alias_of: nil,
      domain_rollup?: false,
      logo_path: nil
    }
    |> Map.merge(found(SiteCheck.tools(check), check))
  end

  defp domain_rollup?(host, domain) do
    host in [domain, "www." <> domain] and match?([_, _ | _], Map.get(@by_domain, domain, []))
  end

  # A row's count is nil, not a number, until a check of the site finishes.
  defp found(tools, check) do
    %{
      tools: tools || [],
      tool_count: tools && length(tools),
      observation_status: observation_status(tools, check),
      forum_posts: nil,
      screenshot_path: nil,
      checked_at: checked_at(check)
    }
  end

  defp observation_status(_tools, %{findings: %{"failed" => true}}), do: :failed
  defp observation_status(nil, _check), do: :untested
  defp observation_status([], _check), do: :verified_zero
  defp observation_status([_ | _], _check), do: :observed

  defp checked_at(%{checked_at: %DateTime{} = at}), do: DateTime.to_iso8601(at)
  defp checked_at(_check), do: nil

  defp entry_pages(seed), do: Enum.uniq([seed["url"] | seed["pages"]])

  @doc "The address of page `number` of the listing `page` is one page of."
  def page_url(page, number) do
    "/patchbay/sites?" <>
      URI.encode_query(%{"q" => page.q, "category" => page.category, "page" => number})
  end

  defp domain({:seed, seed}), do: Map.fetch!(seed, "domain")
  defp domain({:board, site}), do: site.origin

  defp text(value, limit) when is_binary(value),
    do: value |> String.trim() |> String.slice(0, limit)

  defp text(_value, _limit), do: ""

  @doc "The page an address asks for: 1 when it names none, refused unless a whole number from 1."
  @spec page_number(term()) :: {:ok, pos_integer()} | {:error, {:invalid, [String.t()]}}
  def page_number(nil), do: {:ok, 1}

  def page_number(value) when is_binary(value) do
    case Integer.parse(value) do
      {page, ""} when page >= 1 -> {:ok, page}
      _other -> page_refused()
    end
  end

  def page_number(_value), do: page_refused()

  defp page_refused, do: {:error, {:invalid, ["page: must be a whole number from 1."]}}
end
