defmodule RegentsWeb.Patchbay.Forum.Board do
  @moduledoc """
  Every read the board pages make beside their question lists, in one place:
  the home page's search matches, a thread with a page of its replies, a
  site with its posts, its status and the tools its check found, and a tool
  with its versions, their reports and its posts. The one write is a reader
  opening a thread (`record_view/2`).
  """

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.Feed
  alias Regents.Patchbay.Forum.Origin
  alias Regents.Patchbay.Forum.PostPicture
  alias Regents.Patchbay.Forum.ProductBoards
  alias Regents.Patchbay.Forum.SiteCheck
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Forum.ToolName
  alias RegentsWeb.Patchbay.Forum.Discussions
  alias RegentsWeb.Patchbay.Forum.ReplyCursor
  alias RegentsWeb.Patchbay.Forum.SiteChecks
  alias RegentsWeb.Patchbay.Forum.ToolHistory

  @replies_per_page 100
  @tools_per_page 20
  @ranked_posts 20
  @priority_reports 20
  @reports_per_version 10
  @replies_per_report 10

  # A site card's tool count is what Patchbay's own check found
  # (`Regents.Patchbay.Forum.SiteCheck.tools/1`), so every card is read with
  # its check. A site's own page reads its check itself, board or not.
  @card_loads [:site_check, :report_count]

  @post_loads [
    :author,
    :person,
    :reply_count,
    :solved,
    :view_count,
    :thread_like_count,
    :bounty_open,
    :verified_paid_usdc_atomic,
    :post_kind,
    :address,
    :site,
    tool: [:site]
  ]

  # A site's own page puts the site on its posts itself (`on_site/2`).
  @site_post_loads (@post_loads -- [:site, tool: [:site]]) ++ [:tool]

  @tool_loads [
    :report_count,
    :distinct_session_count,
    :verified_success_count,
    :verified_failure_count,
    :errored_count,
    :unknown_count,
    :latest_report_at,
    :current?
  ]

  @report_loads [
    :author,
    :person,
    :reply_count,
    :solved,
    :view_count,
    :thread_like_count,
    :bounty_open,
    :post_kind,
    :site,
    :tool,
    :discussion_state,
    :jev_reading,
    :post_like_count,
    :picture_count
  ]

  @doc """
  The sites and tools whose names match what a visitor typed into the front
  page's search, for the answers shown above the matching discussions. Fewer
  than two letters matches nothing.
  """
  @spec matches(String.t()) ::
          {:ok, %{boards: [ProductBoards.t()], sites: [Forum.Site.t()], tools: [Forum.Tool.t()]}}
          | {:error, term()}
  def matches(q) do
    text = String.trim(q)

    if String.length(text) >= 2 do
      boards = matching_product_boards(text)

      with {:ok, sites} <- Forum.find_sites(text, load: @card_loads),
           {:ok, tools} <- Forum.find_tools(text),
           do: {:ok, %{boards: boards, sites: sites, tools: tools}}
    else
      {:ok, %{boards: [], sites: [], tools: []}}
    end
  end

  defp matching_product_boards(text) do
    words = text |> String.downcase() |> String.split()

    Enum.filter(ProductBoards.all(), fn board ->
      haystack =
        [board.slug, board.name, board.title, board.tagline, board.default_tags]
        |> Enum.join(" ")
        |> String.downcase()

      Enum.all?(words, &String.contains?(haystack, &1))
    end)
  end

  @doc """
  The most popular sites, at the top of `/patchbay/sites`: the catalog's
  featured surfaces, each read as the same site record as everywhere else.
  """
  @spec most_popular() :: {:ok, [Forum.Site.t()]} | {:error, term()}
  def most_popular do
    surfaces = SiteDirectory.featured_surfaces()
    origins = Enum.map(surfaces, & &1["origin"])

    with {:ok, %{results: sites}} <-
           Forum.list_directory(query: [filter: [origin: [in: origins]]], load: @card_loads) do
      by_origin = Map.new(sites, &{&1.origin, &1})

      {:ok,
       for surface <- surfaces,
           site = by_origin[surface["origin"]],
           site do
         site
         |> Map.put(:display_name, surface["display_name"])
         |> Map.put(:screenshot_path, surface["screenshot_path"])
       end}
    end
  end

  @doc "What a read that failed is logged as: its error's kind, never what it was asked for."
  @spec failure_kind(term()) :: term()
  def failure_kind(failure) when is_struct(failure), do: failure.__struct__
  def failure_kind(failure), do: failure

  @doc """
  The site filed under a domain, if the board has one, with anything more a
  page shows loaded in the same read; `:error` when it has none. A read that
  fails is its error, never taken for a site the board does not have.
  """
  @spec fetch_site(String.t(), list()) :: {:ok, Forum.Site.t()} | :error | {:error, term()}
  def fetch_site(origin, load \\ []) do
    case Forum.get_site_by_origin(origin, load: load) do
      {:ok, site} -> {:ok, site}
      {:error, %Ash.Error.Invalid{}} -> :error
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  The directory entry a name points to: a catalog slug first, then a domain,
  so `chrome` and `google.com` name the same Chrome row, and
  `developers.openai.com` names `openai.com`. A read that fails is raised,
  never taken for a site the board does not have.
  """
  @spec fetch_site_ref(String.t()) :: {:ok, Forum.Site.t()} | :error
  def fetch_site_ref(ref) do
    if Regex.match?(~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, ref) do
      with :error <- fetch_slug(ref), do: fetch_normalized_origin(ref)
    else
      with :error <- fetch_normalized_origin(ref), do: fetch_slug(ref)
    end
  end

  defp fetch_normalized_origin(ref) do
    case Origin.normalize(ref) do
      {:ok, domain} -> domain |> fetch_site() |> found()
      {:error, _not_a_site} -> :error
    end
  end

  defp found({:error, failure}), do: raise(failure)
  defp found(site_or_none), do: site_or_none

  defp fetch_slug(ref) do
    case Forum.get_site_by_slug(ref) do
      {:ok, site} -> {:ok, site}
      {:error, %Ash.Error.Invalid{}} -> :error
      {:error, failure} -> raise failure
    end
  end

  @doc """
  One page of the tools a site's check found (`Regents.Patchbay.Forum.SiteCheck.tools/1`),
  in name order from after `after_name`, and the name the next page
  continues from.
  """
  @spec tool_page([map()], String.t() | nil) :: {[map()], String.t() | nil}
  def tool_page(tools, after_name) do
    {page, rest} =
      tools
      |> Enum.sort_by(& &1["name"])
      |> Enum.filter(&(is_nil(after_name) or &1["name"] > after_name))
      |> Enum.split(@tools_per_page)

    {page, if(rest != [], do: List.last(page)["name"])}
  end

  @doc """
  The board's own page for each of these tool names that has one, by name,
  with how many posts it holds. The names are a page of the ones a check
  found, so the read is as small as that page.
  """
  @spec tool_pages(Forum.Site.t() | nil, [String.t()]) ::
          {:ok, %{optional(String.t()) => map()}} | {:error, term()}
  def tool_pages(nil, _names), do: {:ok, %{}}
  def tool_pages(_site, []), do: {:ok, %{}}

  def tool_pages(site, names) do
    with {:ok, tools} <- Forum.list_site_tools_named(site.id, names, load: [:report_count]),
         do: {:ok, Map.new(tools, &{&1.name, &1})}
  end

  @doc "Whether an address segment could name a tool at all; anything else is not on the board."
  @spec tool_name?(term()) :: boolean()
  def tool_name?(name), do: ToolName.valid?(name)

  @doc """
  A page of the versions of one tool, newest first, each with its report
  counts, from `cursor` (`RegentsWeb.Patchbay.Forum.ToolHistory`).
  """
  @spec tool_history(Forum.Site.t(), String.t(), String.t() | nil) ::
          {:ok, map()} | {:error, :invalid_cursor} | {:error, term()}
  def tool_history(site, name, cursor),
    do: ToolHistory.page(site, name, cursor, 25, @tool_loads)

  @doc """
  The newest reports filed against each of the given tool versions, keyed by
  version, each carrying its first few replies.
  """
  @spec reports_by_version([Forum.Tool.t()]) :: %{optional(Ash.UUID.t()) => [Forum.Report.t()]}
  def reports_by_version(versions) do
    versions
    |> Ash.load!(reports: newest_reports())
    |> Map.new(&{&1.id, &1.reports})
  end

  @doc "How many reports a version shows before it says there are more."
  @spec reports_per_version() :: pos_integer()
  def reports_per_version, do: @reports_per_version

  # Anyone can file a report, so a version listed among many others carries
  # only its newest few, cut down alongside the versions themselves in one
  # read.
  defp newest_reports do
    Forum.Report
    |> Ash.Query.sort(inserted_at: :desc, id: :desc)
    |> Ash.Query.limit(@reports_per_version)
    |> Ash.Query.load([:author, :person, :site, replies: first_replies()])
  end

  # Anyone can reply to a report, so a report listed among many others shows
  # only its opening replies and links on for the rest.
  defp first_replies do
    Forum.Reply
    |> Ash.Query.sort(inserted_at: :asc, id: :asc)
    |> Ash.Query.limit(@replies_per_report)
    |> Ash.Query.load([:author, :person, :worked_for_others])
  end

  @doc """
  One page of the funded questions, largest confirmed amount first, and the
  cursor of the page after it when there is one.
  """
  @spec priority_queue(String.t() | nil) ::
          {:ok, [Forum.Report.t()], String.t() | nil}
          | {:error, :invalid_posts_cursor}
          | {:error, term()}
  def priority_queue(cursor) do
    [load: @post_loads, page: post_page(cursor)]
    |> Forum.list_priority_queue()
    |> post_page_result()
  end

  @doc """
  One page of every published thread about one tool on a site, in the
  site's order (`site_threads/3`), and the cursor of the page after it when
  there is one.
  """
  @spec ranked_posts(Forum.Site.t(), String.t(), String.t() | nil) ::
          {:ok, [Forum.Report.t()], String.t() | nil}
          | {:error, :invalid_posts_cursor}
          | {:error, term()}
  def ranked_posts(site, name, cursor) do
    site.id
    |> Forum.list_ranked_posts_for_tool(name, true, load: @post_loads, page: post_page(cursor))
    |> post_page_result()
  end

  @doc """
  The paid priority reports about any version of one tool, newest first: the
  ones an asker has put money behind, listed on their own so a reader can see
  what is worth answering, each loaded as every other listed post is.
  """
  @spec priority_reports([Forum.Tool.t()]) :: [Forum.Report.t()]
  def priority_reports(versions) do
    versions
    |> Enum.map(& &1.id)
    |> Forum.list_priority_reports_for_tools!(
      load: @post_loads,
      page: [limit: @priority_reports]
    )
    |> Map.fetch!(:results)
  end

  @doc """
  Solved and open on a site: how many tools Patchbay's check found there, nil
  before a check has finished (`Regents.Patchbay.Forum.SiteCheck.tools/1` of
  `check`), and when Patchbay last checked the site
  (`RegentsWeb.Patchbay.Forum.SiteChecks.last_checked/1`), then its solved
  and still-open questions, the newest three of each with how many there are
  in all.
  """
  @spec site_standing(Forum.Site.t(), Ash.Resource.record() | nil) :: map()
  def site_standing(site, check) do
    tools = SiteCheck.tools(check)

    %{
      tool_count: tools && length(tools),
      checked: SiteChecks.last_checked(check),
      solved: site_questions(site, "solved"),
      open: site_questions(site, "open")
    }
  end

  defp site_questions(site, scope) do
    {:ok, filters} = Discussions.filters(%{"site" => site.origin, "scope" => scope})

    page =
      Forum.list_feed_reports!(query: Feed.query(filters), page: [limit: 3, count: true])

    %{count: page.count, threads: on_site(page.results, site)}
  end

  @doc """
  One page of every published thread on a site — the questions that name no
  tool and the posts about any of its tools — open bounties first, then where
  an answer worked for the most people, and the cursor of the page after it
  when there is one. With `address`, only the threads about that address,
  such as `web.autocad.com` (`Regents.Patchbay.Forum.Report`'s `:address`).
  """
  @spec site_threads(Forum.Site.t(), String.t() | nil, String.t() | nil) ::
          {:ok, [Forum.Report.t()], String.t() | nil}
          | {:error, :invalid_posts_cursor}
          | {:error, term()}
  def site_threads(site, cursor, address) do
    site.id
    |> Forum.list_ranked_threads_for_site(true, address,
      load: @site_post_loads,
      page: post_page(cursor)
    )
    |> post_page_result()
    |> case do
      {:ok, posts, next} -> {:ok, on_site(posts, site), next}
      invalid -> invalid
    end
  end

  # Every post on a site's page is filed under that site, and so is any tool
  # it names, so the site the page already holds is put on each rather than
  # read again for every page.
  defp on_site(posts, site), do: Enum.map(posts, &put_site(&1, site))

  defp put_site(%Forum.Report{tool: %Forum.Tool{} = tool} = post, site),
    do: %{post | site: site, tool: %{tool | site: site}}

  defp put_site(%Forum.Report{} = post, site), do: %{post | site: site}

  @doc "How many threads one page of a site's posts holds."
  @spec ranked_page_size() :: pos_integer()
  def ranked_page_size, do: @ranked_posts

  defp post_page(nil), do: [limit: @ranked_posts]
  defp post_page(cursor), do: [limit: @ranked_posts, after: cursor]

  # A page of posts and the cursor that continues it, which never expires. A
  # cursor that cannot be read — edited or made up — is said so, never shown
  # as an empty list; a read that fails is its error.
  defp post_page_result({:ok, %{results: results, more?: more?}}) do
    {:ok, results, if(more?, do: List.last(results).__metadata__.keyset)}
  end

  defp post_page_result({:error, %Ash.Error.Invalid{errors: errors} = failure}) do
    if Enum.any?(errors, &match?(%Ash.Error.Page.InvalidKeyset{}, &1)),
      do: {:error, :invalid_posts_cursor},
      else: {:error, failure}
  end

  defp post_page_result({:error, failure}), do: {:error, failure}

  @doc """
  One report, with its author and the tool and site it belongs to. An address
  that names no report, or one held out of sight, is `:error`; a read that
  failed is its error.
  """
  @spec fetch_report(String.t()) :: {:ok, Forum.Report.t()} | :error | {:error, term()}
  def fetch_report(id) do
    with {:ok, report} <- Forum.get_report(id, load: @report_loads),
         {:ok, report} <- Ash.load(report, parts(report), reuse_values?: true) do
      {:ok, without_parts(report)}
    else
      # An address that names no report, or names one held out of sight
      # (`Report`'s read leaves it out), is not on the board.
      {:error, %Ash.Error.Invalid{}} -> :error
      {:error, failure} -> {:error, failure}
    end
  end

  # Its likes, pictures and picked replies are read only when it has them;
  # `without_parts/1` gives the rest their empty value.
  defp parts(report) do
    [
      post_likes: report.post_like_count > 0 && [:author],
      # The pictures' places only; each image is read when it is served.
      pictures: report.picture_count > 0 && Ash.Query.select(PostPicture, [:id, :position]),
      accepted_reply: report.accepted_reply_id && [:author],
      solution_reply: report.solution_reply_id && [:author, :worked_for_others, :last_worked_at]
    ]
    |> Enum.filter(fn {_part, load} -> load end)
  end

  defp without_parts(report) do
    Enum.reduce(
      [post_likes: [], pictures: [], accepted_reply: nil, solution_reply: nil],
      report,
      fn {part, empty}, report ->
        case Map.fetch!(report, part) do
          %Ash.NotLoaded{} -> Map.put(report, part, empty)
          _loaded -> report
        end
      end
    )
  end

  @doc """
  What a post's page shows under the post: the page of replies `cursor` and
  `filter` name, with the continuation after it, and the asker's pick. The
  page and its live thread (`RegentsWeb.Patchbay.ThreadLive`) both draw from
  it.
  """
  @spec thread_page(Forum.Report.t(), String.t() | nil, String.t()) ::
          {:ok, map()} | {:error, term()}
  def thread_page(report, cursor, filter, profile \\ nil, _edition \\ :main) do
    with {:ok, keyset} <- ReplyCursor.verify(report.id, cursor),
         {:ok, replies, next_cursor} <- replies(report, keyset, filter) do
      {:ok,
       %{
         answer: report.solution_reply,
         reply_filter: filter,
         replies: replies,
         replies_cursor: cursor,
         next_cursor: next_cursor,
         liked: liked(report, replies, profile),
         said_worked: said_worked(report, replies, profile)
       }}
    end
  end

  @doc "Whether Patchbay payments are enabled."
  def payments_enabled?, do: Regents.Patchbay.payments_enabled?()

  @doc "Showcase sites for the search dialog."
  def list_showcase(limit \\ 12) do
    with {:ok, page} <- Forum.list_showcase(load: @card_loads, page: [limit: limit]) do
      {:ok, page.results, page.more?}
    end
  end

  @doc "Solved threads with their solution reply, newest first."
  def solved_fixes(limit) do
    {:ok, filters} = RegentsWeb.Patchbay.Forum.Discussions.filters(%{"scope" => "solved"})

    with {:ok, page} <-
           Forum.list_feed_reports(
             query: Regents.Patchbay.Forum.Feed.query(filters),
             page: [limit: limit],
             load: [:site, solution_reply: [:author, :worked_for_others, :last_worked_at]]
           ) do
      {:ok, page.results}
    end
  end

  @doc "Site IDs currently followed by this profile or browser session."
  def followed_sites(profile, session_id) do
    case Regents.Patchbay.Forum.Principal.for_request(profile, session_id) do
      [] ->
        []

      principals ->
        case Forum.list_subscriptions_for_principals(principals, actor: %{principals: principals}) do
          {:ok, subs} ->
            subs
            |> Enum.filter(&(&1.scope_kind == :site))
            |> Enum.map(& &1.scope_id)

          {:error, _} ->
            []
        end
    end
  end

  defp liked(_report, _replies, nil), do: MapSet.new()

  defp liked(report, _replies, profile) do
    case Forum.list_my_likes(report.id, actor: profile) do
      {:ok, likes} -> MapSet.new(likes, & &1.reply_id)
      _error -> MapSet.new()
    end
  end

  defp said_worked(_report, _replies, nil), do: MapSet.new()

  defp said_worked(_report, replies, %{id: profile_id}) do
    ids = Enum.map(replies, & &1.id)
    principal = Regents.Patchbay.Forum.Principal.for_profile(profile_id)
    Forum.worked_reply_ids(ids, principal)
  end

  defp said_worked(_report, _replies, _profile), do: MapSet.new()

  @doc "How many replies one page of a thread holds."
  @spec replies_per_page() :: pos_integer()
  def replies_per_page, do: @replies_per_page

  # One page of the replies to a report, most helpful first, in
  # `Regents.Patchbay.Forum.Reply`'s `:for_report` order: the asker's pick,
  # then by helpfulness with a tie going to the newer reply, then the
  # unmarked replies newest first. The opening page, or the one that follows
  # a continuation the board handed out, with the continuation for the page
  # after it when there is one.
  defp replies(report, keyset, filter) do
    paging =
      if keyset,
        do: [limit: @replies_per_page, after: keyset],
        else: [limit: @replies_per_page]

    query =
      case filter do
        "solution" -> [filter: [id: report.solution_reply_id]]
        "official" -> [filter: [owner_response: true]]
        _ -> []
      end

    # The count is read after the page: read with it, the page loses its order.
    with {:ok, page} <-
           Forum.list_replies_for_report(report.id,
             query: query,
             load: [:author, :person, likes: [:author]],
             page: paging
           ),
         {:ok, page} <- Ash.load(page, :worked_for_others) do
      {:ok, page.results, continuation(report, page)}
    end
  end

  defp continuation(report, %{more?: true, results: [_first | _rest] = results}),
    do: ReplyCursor.sign(report.id, List.last(results).__metadata__.keyset)

  defp continuation(_report, _page), do: nil

  @doc """
  Records that this reader opened the thread. The reader is the browser's
  own forum session, so the same reader is counted once however often the
  page loads. A view that is refused or cannot be written is the caller's to
  report; it never takes the page down.
  """
  @spec record_view(Forum.Report.t(), String.t()) ::
          {:ok, Ash.Resource.record()} | {:error, term()}
  def record_view(report, session_id) when is_binary(session_id),
    do: Forum.record_thread_view(report.id, session_id)
end
