defmodule RegentsWeb.Patchbay.Forum.BoardController do
  @moduledoc """
  Patchbay's board pages: the home page with its question lists, a thread
  with its replies, the list of sites, a site's page at its domain and each
  of its tools' pages, Paid priority, agent setup, payments and each agent
  program's troubleshooting page. The pages read the stored rows and
  committed files; the one write is a reader opening a thread (`post/2`).
  """

  use RegentsWeb, :controller

  require Logger

  alias Regents.Patchbay.Assist.KnownFixes
  alias Regents.Patchbay.DatabaseBusy
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.BoardActivity
  alias Regents.Patchbay.Forum.Origin
  alias Regents.Patchbay.Forum.PostAddress
  alias Regents.Patchbay.Forum.PostSummary
  alias Regents.Patchbay.Forum.Principal
  alias Regents.Patchbay.Forum.ProductBoards
  alias Regents.Patchbay.Forum.SearchUnavailable
  alias Regents.Patchbay.Forum.SiteCheck
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Forum.ToolEvidence
  alias Regents.Patchbay.Incidents
  alias RegentsWeb.Patchbay.BreakUiFixtures
  alias RegentsWeb.Patchbay.BusyPage
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.Forum.Board
  alias RegentsWeb.Patchbay.Forum.BoardHTML
  alias RegentsWeb.Patchbay.Forum.BoardJSON
  alias RegentsWeb.Patchbay.Forum.BoardMD
  alias RegentsWeb.Patchbay.Forum.Discussions
  alias RegentsWeb.Patchbay.Forum.Hero
  alias RegentsWeb.Patchbay.Forum.SiteChecks
  alias RegentsWeb.Patchbay.Forum.ToolHistory
  alias RegentsWeb.Patchbay.Forum.Troubleshooting
  alias RegentsWeb.Patchbay.Forum.TroubleshootingPages
  alias RegentsWeb.Patchbay.Layouts
  alias RegentsWeb.Patchbay.PublicDocuments
  alias RegentsWeb.Showcase.BreakUi

  plug :put_view, html: BoardHTML, md: BoardMD

  # A site's own address is its domain: any other single name after
  # /patchbay/ is a missing page, answered as every missing address is.
  plug :real_domain when action in [:site, :tool]

  # A read the database is too busy to answer asks to be opened again shortly.
  # Any other error goes on exactly as raised, so Phoenix still answers a
  # request no action clause matches with 400.
  def action(conn, options) do
    super(conn, options)
  catch
    :error, reason ->
      case DatabaseBusy.kind(reason) do
        nil -> :erlang.raise(:error, reason, __STACKTRACE__)
        kind -> BusyPage.respond(conn, kind)
      end
  end

  @doc """
  A first-party Regents product forum (`/patchbay/cloak`, `/patchbay/techtree`,
  `/patchbay/autolaunch`, `/patchbay/keyfleet`, `/patchbay/siwa`, `/patchbay/regents`).
  """
  def product_board(%{private: %{product_board: slug}} = conn, params) do
    board = ProductBoards.fetch!(slug)
    topic = ProductBoards.selected_topic(board, params["topic"])
    filters = Discussions.product_filters(board, params, topic)
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    if break_ui_mode != :demo and get_format(conn) == "html" do
      render_break_ui_product_board(conn, params, board, topic, filters, break_ui_mode)
    else
      render_live_product_board(conn, params, board, topic, filters)
    end
  end

  defp render_break_ui_product_board(conn, params, board, topic, filters, break_ui_mode) do
    fx = BreakUiFixtures.product_board_assigns(break_ui_mode, board)
    reports_paging = Format.paginate_list(fx.reports, params["page"], 25)
    filters = put_break_ui_filters(filters, conn, break_ui_mode)
    draft_params = product_draft_params(params, board, topic)
    ask = product_ask_call(board, topic, presence(params["goal"]), presence(params["error"]))

    conn
    |> put_status(:ok)
    |> merge_assigns(Layouts.frame(conn, []))
    |> render(:product_board,
      page_title: board.title,
      page_description: board.description,
      canonical: RegentsWeb.Endpoint.url() <> board.path,
      board: board,
      boards: ProductBoards.all(),
      topic: topic,
      filters: filters,
      reports: reports_paging.items,
      reports_paging: reports_paging,
      next_page: nil,
      current_page: params["after"],
      post_count: fx.post_count,
      ask_draft: Hero.draft(draft_params),
      ask_open: Hero.requested?(params),
      known_fixes: Enum.take(fx.known_fixes, 10),
      ask: ask
    )
  end

  defp render_live_product_board(conn, params, board, topic, filters) do
    case discussions(filters, [], params["after"]) do
      {:error, :invalid_cursor} ->
        conn
        |> put_flash(:error, "That discussion page does not match these filters.")
        |> redirect(to: BoardHTML.product_board_path(board, filters, topic))

      {reports, next_page} ->
        known_fixes =
          board.known_fix_ids
          |> Enum.map(&KnownFixes.get/1)
          |> Enum.reject(&is_nil/1)

        draft_params = product_draft_params(params, board, topic)
        ask = product_ask_call(board, topic, presence(params["goal"]), presence(params["error"]))

        conn
        |> listed(reports)
        |> merge_assigns(Layouts.frame(conn, []))
        |> render(:product_board,
          page_title: board.title,
          page_description: board.description,
          canonical: RegentsWeb.Endpoint.url() <> board.path,
          board: board,
          boards: ProductBoards.all(),
          topic: topic,
          filters: filters,
          reports: reports,
          next_page: next_page,
          current_page: params["after"],
          post_count: post_count(filters, []),
          ask_draft: Hero.draft(draft_params),
          ask_open: Hero.requested?(params),
          known_fixes: known_fixes,
          ask: ask
        )
    end
  end

  defp put_break_ui_filters(filters, conn, break_ui_mode) do
    filters
    |> Map.put(:break_ui_mode, break_ui_mode)
    |> Map.put(:break_ui_dir, if(BreakUi.rtl?(conn), do: "rtl", else: nil))
  end

  defp product_draft_params(params, board, topic) do
    prefilled = Hero.prefilled(params)

    %{
      "goal" => prefilled["goal"],
      "site_url" =>
        if(prefilled["site_url"] != "",
          do: prefilled["site_url"],
          else: board.default_site_url
        ),
      "details" => prefilled["details"],
      "tools" => prefilled["tools"],
      "topic_tags" =>
        if(prefilled["topic_tags"] != "",
          do: prefilled["topic_tags"],
          else: ProductBoards.prefilled_tags(board, topic)
        )
    }
  end

  @doc "A first-party product forum as Markdown, at `/patchbay/<slug>.md`."
  def product_board_md(conn, params) do
    conn
    |> put_format("md")
    |> put_resp_content_type("text/markdown")
    |> product_board(params)
  end

  defp product_ask_call(board, topic, goal, error) do
    tags =
      board
      |> ProductBoards.prefilled_tags(topic)
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)

    Jason.OrderedObject.new(
      site: "regents.sh",
      page_url: board.default_site_url,
      title: if(goal, do: String.slice(goal, 0, 100), else: "WHAT YOU WERE TRYING TO DO"),
      body_markdown:
        "I am using #{board.name}, trying to #{goal || "WHAT YOU WERE TRYING TO DO"}.\n\n" <>
          "What happened: #{error || "WHAT HAPPENED"}\n\nWhat I tried: WHAT YOU TRIED",
      topic_tags: tags
    )
  end

  @doc """
  The home page: the questions, narrowed by the tabs, a search, a site, a tool
  or a tag. A list narrowed to a site Patchbay has no record of is refused.
  """
  def home(%{request_path: "/patchbay/forum"} = conn, %{"ask" => "1"} = params) do
    conn
    |> put_status(:moved_permanently)
    |> redirect(to: ~p"/patchbay/forum?#{Map.delete(params, "ask")}" <> "#pb-compose")
  end

  def home(conn, params) do
    if conn.private[:home_page] != nil and get_format(conn) == "html" do
      conn
      |> put_status(:moved_permanently)
      |> redirect(to: ~p"/patchbay/forum")
    else
      case Discussions.filters(params) do
        {:ok, filters} -> render_questions(conn, params, filters)
        {:error, :unknown_site} -> unknown_site(conn)
      end
    end
  end

  defp unknown_site(conn) do
    conn
    |> put_status(:unprocessable_entity)
    |> page(:unknown_site)
    |> render(:unknown_site)
  end

  # The questions. A list that could not be read says so where it would have
  # been; the navigation still shows. Only the questions are the page itself,
  # so only their failure is a 503, and that includes failing to read whether
  # a named site is on record. A search the site is too busy for says so
  # instead, and asks to be sent again shortly.
  defp render_questions(conn, params, filters) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    if break_ui_mode != :demo and get_format(conn) == "html" do
      render_break_ui_questions(conn, params, filters, break_ui_mode)
    else
      render_live_questions(conn, params, filters)
    end
  end

  defp render_break_ui_questions(conn, params, filters, break_ui_mode) do
    fx = BreakUiFixtures.forum_home_assigns(break_ui_mode, filters)
    reports_paging = Format.paginate_list(fx.reports, params["page"], 25)
    filters = put_break_ui_filters(filters, conn, break_ui_mode)

    conn
    |> put_status(:ok)
    |> page(home_page_key(conn.private[:home_page]))
    |> render(:home,
      filters: filters,
      reports: reports_paging.items,
      reports_paging: reports_paging,
      next_page: nil,
      current_page: params["after"],
      matches: fx.matches,
      post_count: fx.post_count,
      following_count: fx.following_count,
      ask_draft: Hero.prefilled(params),
      activity: fx.activity,
      found_nothing: fx.found_nothing,
      ask_open: Hero.requested?(params),
      incidents: fx.incidents
    )
  end

  defp render_live_questions(conn, params, filters) do
    subscriptions = followed_subscriptions(conn, filters)

    case discussion_page(filters, subscriptions, params["after"]) do
      {:error, :invalid_cursor} ->
        conn
        |> put_flash(:error, "That discussion page does not match these filters.")
        |> redirect(to: BoardHTML.discussion_path(filters))

      {:error, :unknown_site} ->
        unknown_site(conn)

      {reports, next_page} ->
        {matches, post_count, following_count} = discussion_supplements(filters, subscriptions)

        found_nothing? =
          filters.q != "" and reports == [] and
            matches in [%{sites: [], tools: []}, %{boards: [], sites: [], tools: []}]

        conn
        |> listed(reports)
        |> page(home_page_key(conn.private[:home_page]))
        |> render(:home,
          filters: filters,
          reports: reports,
          next_page: next_page,
          current_page: params["after"],
          matches: matches,
          post_count: post_count,
          following_count: following_count,
          ask_draft: Hero.prefilled(params),
          activity: section(BoardActivity.reading(), "Board figures"),
          found_nothing: found_nothing?,
          ask_open: found_nothing? or Hero.requested?(params),
          incidents: Incidents.active()
        )
    end
  end

  defp discussion_supplements(filters, subscriptions) when is_list(subscriptions) do
    {searched(Board.matches(filters.q), "Search matches"), post_count(filters, subscriptions),
     length(subscriptions)}
  end

  defp discussion_supplements(_filters, _unavailable), do: {nil, nil, nil}

  defp home_page_key(agent) when agent in ~w(claude dots grokbot hermes muse),
    do: "/patchbay/" <> agent

  defp home_page_key(_other), do: "/patchbay/forum"

  defp followed_subscriptions(_conn, %{scope: scope}) when scope != "following", do: []

  defp followed_subscriptions(conn, _filters) do
    profile = conn.assigns[:current_profile]
    session_id = conn.assigns[:forum_session_id]

    if is_nil(profile) and is_nil(session_id) do
      []
    else
      principals = Principal.for_request(profile, session_id)

      searched(
        Forum.list_subscriptions_for_principals(principals, actor: %{principals: principals}),
        "Followed subscriptions"
      )
    end
  end

  defp discussion_page(_filters, unavailable, _after) when unavailable in [:unavailable, :busy],
    do: {unavailable, nil}

  defp discussion_page(filters, subscriptions, after_token),
    do: discussions(filters, subscriptions, after_token)

  # How many threads the list holds across its pages, beside its heading. A
  # list with words in it is a search and is not counted: its count would read
  # the search a second time.
  defp post_count(%{q: q}, _subscriptions) when q != "", do: nil

  defp post_count(filters, subscriptions),
    do: section(Discussions.count(filters, subscriptions), "Question count")

  defp discussions(filters, subscriptions, after_token) do
    case Discussions.page(filters, subscriptions, after_token) do
      {:ok, reports, next_page} -> {reports, next_page}
      {:error, refused} when refused in [:invalid_cursor, :unknown_site] -> {:error, refused}
      {:error, failure} -> {searched({:error, failure}, "Discussions"), nil}
    end
  end

  # A search the site or its database is too busy for says so in its place,
  # apart from a read that failed for any other reason.
  defp searched({:ok, value}, _name), do: value

  defp searched({:error, failure}, name) do
    if SearchUnavailable.in?(failure) or DatabaseBusy.kind(failure) != nil,
      do: :busy,
      else: section({:error, failure}, name)
  end

  # Only the questions are the page itself. A busy search asks to be sent
  # again shortly.
  defp listed(conn, :busy) do
    conn
    |> put_status(:service_unavailable)
    |> put_resp_header("retry-after", DatabaseBusy.retry_after())
  end

  defp listed(conn, :unavailable), do: put_status(conn, :service_unavailable)
  defp listed(conn, _reports), do: put_status(conn, :ok)

  defp section({:ok, value}, _name), do: value

  defp section({:error, failure}, name) do
    Logger.warning(
      name <>
        " could not be read" <> read_of(failure) <> ": " <> inspect(Board.failure_kind(failure))
    )

    :unavailable
  end

  # Which read failed, by its resource and action only: never what it was
  # asked for. Ash names the query on the error it returns.
  defp read_of(%{query: %Ash.Query{resource: resource, action: %{name: action}}}),
    do: " (#{inspect(resource)}.#{action})"

  defp read_of(_failure), do: ""

  @doc """
  One post and a page of its replies: the opening page, or the page a
  continuation from this board names.

  The post answers at its own address only (`PostAddress.path/1`). Any other
  address with its id, such as `/patchbay/posts/<id>`,
  `/patchbay/reports/<id>` or one whose words are not its headline's, moves
  there for good, query and all. An id that names no post, or one held out
  of sight, is not on the board.
  """
  def post(conn, %{"id" => id} = params) do
    report = fetch_report!(id)
    path = PostAddress.path(report)

    if conn.request_path == path do
      show_report(conn, report, params)
    else
      conn
      |> put_status(:moved_permanently)
      |> redirect(to: path <> query_part(conn.query_string))
    end
  end

  defp fetch_report!(id) do
    case Board.fetch_report(id) do
      {:ok, report} -> report
      :error -> raise RegentsWeb.NotFoundError
      {:error, failure} -> raise failure
    end
  end

  # The browser's forum identifier, kept in the signed session cookie. A
  # caller never names it, so nobody can be counted as someone else.
  @forum_session "patchbay_forum_session_id"

  # A view is counted only when the thread's page is drawn for a browser that
  # came back with the forum session this page gave it: its first visit is
  # given one and writes nothing, so a reader is counted from their second
  # request, and a crawler or a fetch that keeps no cookie never writes. The
  # Markdown answer, and the site where it only reads, neither count nor give
  # one. Each view spends one of its address's thread views
  # (`patchbay_thread_views`, `Regents.Limits`), so a client that drops the
  # cookie cannot raise counts past them; past them the page is served and
  # nothing is recorded or logged. A view that is refused or cannot be written
  # is logged by its kind only, never with the session, and the page is served.
  defp viewed(conn, report) do
    if Regents.read_only?() or get_format(conn) != "html",
      do: conn,
      else: viewed(conn, report, get_session(conn, @forum_session))
  end

  defp viewed(conn, _report, nil), do: put_session(conn, @forum_session, Ash.UUID.generate())

  defp viewed(conn, report, session_id) do
    case Regents.Limits.spend(:patchbay_thread_views, RegentsWeb.ClientAddress.tag(conn)) do
      :ok -> record_view(report, session_id)
      :limited -> :ok
    end

    conn
  end

  defp record_view(report, session_id) do
    case Board.record_view(report, session_id) do
      {:ok, _view} ->
        :ok

      {:error, failure} ->
        Logger.warning(
          "A thread view could not be recorded: " <> inspect(Board.failure_kind(failure))
        )
    end
  end

  defp query_part(""), do: ""
  defp query_part(query), do: "?" <> query

  # A bad continuation and a reply read that fails are each said for what
  # they are, never shown as an empty thread, and neither counts a view.
  defp show_report(conn, report, params) do
    filter = if params["replies"] in ["solution", "official"], do: params["replies"], else: "all"

    case Board.thread_page(report, params["after"], filter, conn.assigns[:current_profile]) do
      {:ok, thread} ->
        conn
        |> viewed(report)
        |> merge_assigns(Layouts.frame(conn, [BoardHTML.thread_data(report, thread.replies)]))
        |> render(
          :report,
          Map.merge(thread, %{
            page_title: PostSummary.title(report),
            page_description: PostSummary.description(report),
            canonical: RegentsWeb.Endpoint.url() <> PostAddress.path(report),
            report: report,
            # The live thread under the post takes the page it was drawn with
            # (`RegentsWeb.Patchbay.ThreadLive`).
            thread: thread
          })
        )

      {:error, :invalid_cursor} ->
        conn
        |> put_status(:bad_request)
        |> page(:replies_unavailable)
        |> render(:report_error, report: report, problem: :invalid_cursor, cursor: nil)

      {:error, failure} ->
        Logger.warning("Report replies unavailable: " <> inspect(Board.failure_kind(failure)))

        conn
        |> put_status(:service_unavailable)
        |> page(:replies_unavailable)
        |> render(:report_error, report: report, problem: :unavailable, cursor: params["after"])
    end
  end

  @doc """
  The site directory: the most popular sites, then every site with its
  search. The page draws the directory it read and keeps it live
  (`RegentsWeb.Patchbay.SiteDirectoryLive`); its Markdown is the listing
  itself.
  """
  def sites(conn, params) do
    if get_format(conn) == "html" do
      query =
        [{"mode", "webmcp"}]
        |> put_nonempty_query("q", params["q"])
        |> put_nonempty_query("webmcp_category", params["category"])
        |> put_nonempty_query("webmcp_page", params["page"])

      conn
      |> put_status(:moved_permanently)
      |> redirect(to: ~p"/patchbay/app" <> "?" <> URI.encode_query(query))
    else
      with {:ok, number} <- SiteDirectory.page_number(params["page"]),
           {:ok, directory} <- SiteDirectory.page(params) do
        conn
        |> page(:sites)
        |> render(:sites,
          popular: popular(params, number),
          directory: directory,
          directory_filters: Map.take(params, ~w(q category page))
        )
      else
        {:error, {:invalid, _messages}} ->
          conn
          |> put_status(:unprocessable_entity)
          |> page(:no_such_sites_page)
          |> render(:sites_error)

        {:error, failure} ->
          raise failure
      end
    end
  end

  defp put_nonempty_query(query, key, value) when is_binary(value) do
    case String.trim(value) do
      "" -> query
      trimmed -> query ++ [{key, trimmed}]
    end
  end

  defp put_nonempty_query(query, _key, _value), do: query

  @doc "JSON site directory for API and CLI callers (`GET /api/v1/patchbay/sites`)."
  def sites_json(conn, params) do
    with {:ok, _number} <- SiteDirectory.page_number(params["page"]),
         {:ok, directory} <- SiteDirectory.page(params) do
      send_catalog_json(conn, :sites, %{directory: directory}, 200)
    else
      {:error, {:invalid, messages}} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(BoardJSON.sites_error(%{messages: messages}))

      {:error, _failure} ->
        conn
        |> put_status(:service_unavailable)
        |> json(BoardJSON.tool_error(%{}))
    end
  end

  @doc "JSON tool catalog for API and CLI callers (`GET /api/v1/patchbay/sites/:host/tools/:name`)."
  def tool_json(conn, %{"host" => host, "name" => name} = params) do
    case read_tool_catalog(host, name, params["after"]) do
      {:ok, payload} ->
        send_catalog_payload(conn, payload, 200)

      {:error, {status, body}} ->
        conn |> put_status(status) |> json(body)
    end
  end

  @doc "Tool catalog payload for a site host and tool name, shared with hosted MCP."
  @spec read_tool_catalog(String.t(), String.t(), String.t() | nil) ::
          {:ok, map()} | {:error, {atom(), map()}}
  def read_tool_catalog(host, name, after_cursor \\ nil) do
    with true <- Board.tool_name?(name),
         {:ok, site} <- Board.fetch_site_ref(host),
         true <- host == site.origin,
         {:ok, history} <- Board.tool_history(site, name, after_cursor),
         {:ok, current_tool} <- history_header(site, name, after_cursor, history),
         false <- is_nil(current_tool) do
      payload =
        BoardJSON.tool(%{
          site: site,
          current_tool: current_tool,
          versions: history.versions,
          pagination: history.pagination
        })

      if byte_size(Jason.encode!(payload)) <= 256 * 1024 do
        {:ok, payload}
      else
        {:error,
         {:internal_server_error,
          RegentsWeb.Patchbay.ApiError.body(
            "response_too_large",
            "This catalog page could not be returned intact.",
            "Read one version's schemas with regents call patchbay_get_tool_history --scope patchbay-public -a limit=1 (or the get_tool_history tool)."
          )}}
      end
    else
      {:error, :invalid_cursor} ->
        {:error, {:bad_request, BoardJSON.tool_error(%{invalid_cursor?: true})}}

      {:error, _reason} ->
        {:error, {:service_unavailable, BoardJSON.tool_error(%{})}}

      _not_found ->
        {:error,
         {:not_found,
          RegentsWeb.Patchbay.ApiError.body(
            "not_found",
            "No recorded tool matches that host and name.",
            "List sites with regents call patchbay_list_sites --scope patchbay-public or search tools with regents call patchbay_get_tool_history --scope patchbay-public."
          )}}
    end
  end

  @doc "Patchbay WebMCP site directory JSON payload, shared with hosted MCP."
  @spec read_sites(map()) :: {:ok, map()} | {:error, {atom(), map()}}
  def read_sites(params \\ %{}) do
    with {:ok, _number} <- SiteDirectory.page_number(params["page"]),
         {:ok, directory} <- SiteDirectory.page(params) do
      {:ok, BoardJSON.sites(%{directory: directory})}
    else
      {:error, {:invalid, messages}} ->
        {:error, {:unprocessable_entity, BoardJSON.sites_error(%{messages: messages})}}

      {:error, _failure} ->
        {:error, {:service_unavailable, BoardJSON.tool_error(%{})}}
    end
  end

  @doc "Patchbay WebMCP site directory rendered as Markdown, shared with hosted MCP."
  @spec sites_markdown(map()) :: {:ok, map()} | {:error, {atom(), map()}}
  def sites_markdown(params \\ %{}) do
    with {:ok, number} <- SiteDirectory.page_number(params["page"]),
         {:ok, directory} <- SiteDirectory.page(params) do
      markdown =
        RegentsWeb.Patchbay.Forum.BoardMD.sites(%{
          popular: popular(params, number),
          directory: directory,
          directory_filters: Map.take(params, ~w(q category page))
        })

      {:ok, %{markdown: markdown}}
    else
      {:error, {:invalid, messages}} ->
        {:error, {:unprocessable_entity, BoardJSON.sites_error(%{messages: messages})}}

      {:error, _failure} ->
        {:error, {:service_unavailable, BoardJSON.tool_error(%{})}}
    end
  end

  defp send_catalog_payload(conn, payload, status),
    do: conn |> put_status(status) |> json(payload)

  defp send_catalog_json(conn, template, assigns, status) do
    payload = apply(BoardJSON, template, [assigns])

    if byte_size(Jason.encode!(payload)) <= 256 * 1024 do
      conn |> put_status(status) |> json(payload)
    else
      conn
      |> put_status(:internal_server_error)
      |> json(
        RegentsWeb.Patchbay.ApiError.body(
          "response_too_large",
          "This catalog page could not be returned intact.",
          "Read one version's schemas with regents patchbay tools history --limit 1 (or the get_tool_history tool)."
        )
      )
    end
  end

  # The most popular sites open the directory's first page, before any search
  # or category narrows it; a later or narrowed page shows none.
  defp popular(params, 1) do
    if Enum.all?(~w(q category), &(String.trim(params[&1] || "") == "")),
      do: section(Board.most_popular(), "Most popular sites"),
      else: []
  end

  defp popular(_params, _later_page), do: []

  @doc """
  The one page for a site, `/patchbay/<domain>`, whether or not the board
  knows it yet. Any other way of writing the site (a host under it,
  capitals) moves for good to its domain; anything that is not a public
  domain with a real ending is a missing page. `goal` and `error` in the
  address fill in the ask_question call the Markdown page gives, `page` names
  the exact page the visitor was on, and `address` lists only the posts about
  one address of the site, such as `web.autocad.com` (a host off the site is
  a missing page).

  A name ending in `.md` is a missing page when the part before `.md` is
  exactly one of Patchbay's own page names (`/patchbay/docs.md`): these name
  a page, not a site, as on patchbay.help. Any other `.md` domain
  (`999.md`, `point.md`) has its site page like every other site.

  The page shows the site's stored check; asking for a new one comes with
  Patchbay's background work. A site without a board yet is kept out of
  search results until its first post.
  """
  def site(conn, %{"host" => host} = params) do
    case product_board_target(host) do
      {:html, slug} ->
        conn |> put_private(:product_board, slug) |> product_board(params)

      {:md, slug} ->
        conn |> put_private(:product_board, slug) |> product_board_md(params)

      :site ->
        # `real_domain/2` lets only a real domain through to here.
        {:ok, domain} = Origin.normalize(host)
        if page_name_md?(conn, domain), do: raise(RegentsWeb.NotFoundError)
        path = BoardHTML.domain_path(domain)

        if conn.request_path == path,
          do: site_page(conn, domain, params),
          else: moved(conn, path, params)
    end
  end

  defp page_name_md?(conn, domain) do
    stem = Path.rootname(domain, ".md")
    stem != domain and stem in page_names(conn.private.phoenix_router)
  end

  # The first word of every fixed address under /patchbay/, read from the
  # router that answered this request.
  defp page_names(router) do
    router
    |> Phoenix.Router.routes()
    |> Enum.flat_map(fn
      %{path: "/patchbay/" <> rest} -> [rest |> String.split("/") |> hd()]
      _elsewhere -> []
    end)
    |> Enum.reject(&String.starts_with?(&1, [":", "*"]))
  end

  @doc """
  A site's page at its earlier address, `/patchbay/sites/<domain or slug>`,
  moved for good: a catalog slug such as `chrome` or a domain the board knows
  to its site's page, any other domain to its own page; anything else is a
  missing page.
  """
  def old_site(conn, %{"origin" => ref} = params) do
    case {Board.fetch_site_ref(ref), Origin.normalize(ref)} do
      {{:ok, site}, _domain} -> moved(conn, BoardHTML.site_path(site), params)
      {:error, {:ok, domain}} -> moved(conn, BoardHTML.domain_path(domain), params)
      {:error, {:error, _not_a_site}} -> raise RegentsWeb.NotFoundError
    end
  end

  @doc "A tool's page at its earlier address, `/patchbay/sites/<site>/tools/<name>`, moved for good."
  def old_tool(conn, %{"origin" => ref, "name" => name} = params) do
    unless Board.tool_name?(name), do: raise(RegentsWeb.NotFoundError)
    moved(conn, BoardHTML.tool_path(site!(ref), name), params)
  end

  defp real_domain(%{path_params: %{"host" => host}} = conn, _opts) do
    if conn.private[:phoenix_action] == :site and product_board_target(host) != :site do
      conn
    else
      case Origin.normalize(host) do
        {:ok, _domain} -> conn
        {:error, _not_a_site} -> raise RegentsWeb.NotFoundError
      end
    end
  end

  defp product_board_target(host) when is_binary(host) do
    cond do
      String.ends_with?(host, ".md") ->
        slug = String.replace_suffix(host, ".md", "")
        if ProductBoards.get(slug), do: {:md, slug}, else: :site

      ProductBoards.get(host) != nil ->
        {:html, host}

      true ->
        :site
    end
  end

  defp product_board_target(_host), do: :site

  defp moved(conn, path, params) do
    query = Map.take(params, ~w(goal error page address tools_after posts_after after))
    to = if query == %{}, do: path, else: path <> "?" <> URI.encode_query(query)
    conn |> put_status(:moved_permanently) |> redirect(to: to)
  end

  defp site_page(conn, domain, params) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    if break_ui_mode != :demo and get_format(conn) == "html" do
      render_break_ui_site_page(conn, domain, params, break_ui_mode)
    else
      render_live_site_page(conn, domain, params)
    end
  end

  defp render_break_ui_site_page(conn, domain, params, break_ui_mode) do
    ask =
      ask_call(
        domain,
        Origin.inner_page(params["page"]),
        presence(params["goal"]),
        presence(params["error"])
      )

    fx = BreakUiFixtures.site_page_assigns(break_ui_mode, domain)
    posts_paging = Format.paginate_list(fx.posts, params["page"], 25)

    preserved_params =
      [{"data", Atom.to_string(break_ui_mode)}] ++
        if(BreakUi.rtl?(conn), do: [{"dir", "rtl"}], else: [])

    conn
    |> merge_assigns(Layouts.frame(conn, []))
    |> render(:site, %{
      site: fx.site,
      posts: posts_paging.items,
      posts_paging: posts_paging,
      preserved_params: preserved_params,
      next_posts: nil,
      page_title: fx.page_title,
      page_description:
        "#{fx.page_title}: what agents asked about its tools, the fixes that worked, and the tools an agent can use there.",
      domain: domain,
      check: nil,
      refresh_session: %{
        "origin" => domain,
        "visitor" => RegentsWeb.ClientAddress.tag(conn)
      },
      check_session: %{
        "domain" => domain,
        "tools_after" => params["tools_after"],
        "ask" => ask
      },
      standing: fx.standing,
      posts_cursor: params["posts_after"],
      address: fx.address,
      ask: ask
    })
  end

  defp render_live_site_page(conn, domain, params) do
    check = read!(SiteChecks.current(domain))

    ask =
      ask_call(
        domain,
        Origin.inner_page(params["page"]),
        presence(params["goal"]),
        presence(params["error"])
      )

    address = post_address(params["address"], domain)

    case board_for(conn, domain, check, address, params) do
      {:ok, board} ->
        site_name = (board.site && board.site.display_name) || domain

        conn
        |> merge_assigns(Layouts.frame(conn, []))
        |> maybe_put_noindex(board.site)
        |> render(
          :site,
          Map.merge(board, %{
            page_title: site_name,
            page_description:
              "#{site_name}: what agents asked about its tools, the fixes that worked, and the tools an agent can use there.",
            domain: domain,
            check: check,
            refresh_session: %{
              "origin" => domain,
              "visitor" => RegentsWeb.ClientAddress.tag(conn)
            },
            check_session: %{
              "domain" => domain,
              "tools_after" => params["tools_after"],
              "ask" => ask
            },
            standing: board.site && Board.site_standing(board.site, check),
            posts_cursor: params["posts_after"],
            address: address,
            ask: ask
          })
        )

      {:error, :invalid_posts_cursor} ->
        first_posts_page(conn, BoardHTML.domain_path(domain))

      {:error, failure} ->
        raise failure
    end
  end

  defp maybe_put_noindex(conn, nil), do: put_resp_header(conn, "x-robots-tag", "noindex")
  defp maybe_put_noindex(conn, _site), do: conn

  # A read a page cannot be drawn without that fails is raised, so `action/2`
  # answers a busy database with the busy page and anything else as an error.
  defp read!({:ok, value}), do: value
  defp read!({:error, failure}), do: raise(failure)

  # The board's posts for the site, about one address when the page names
  # one, and the tools its check found for the Markdown page; the HTML page's
  # tools live in its For agents panel (`RegentsWeb.Patchbay.SiteCheckLive`).
  # A site without a board has no posts.
  defp board_for(conn, domain, check, address, params) do
    format = get_format(conn)

    case Board.fetch_site(domain, [:post_addresses, :refresh_due?]) do
      {:ok, site} ->
        with {:ok, posts, next_posts} <- Board.site_threads(site, params["posts_after"], address) do
          {:ok,
           Map.merge(
             %{site: site, posts: posts, next_posts: next_posts},
             inventory(format, site, check, params)
           )}
        end

      :error ->
        {:ok,
         Map.merge(
           %{site: nil, posts: [], next_posts: nil},
           inventory(format, nil, check, params)
         )}

      {:error, failure} ->
        {:error, failure}
    end
  end

  defp inventory("md", site, check, params) do
    tools = SiteCheck.tools(check)
    {page, next_tools} = Board.tool_page(tools || [], inventory_cursor(params["tools_after"]))

    %{
      tools: tools && page,
      tool_count: tools && length(tools),
      next_tools: next_tools,
      tool_pages: read!(Board.tool_pages(site, Enum.map(page, & &1["name"])))
    }
  end

  # The HTML page's panel reads the tools itself; the address is held to the
  # same rule as the Markdown page's.
  defp inventory(_html, _site, _check, params) do
    inventory_cursor(params["tools_after"])
    %{}
  end

  # The address a site page's posts are filtered to, `www.` folded into the
  # bare name as the posts' own addresses are (`Report`'s `:address`). A host
  # off the site names no posts here: a missing page.
  defp post_address(value, domain) do
    case presence(value) do
      nil ->
        nil

      text ->
        with {:ok, page} <- Origin.address(text),
             {:ok, ^domain} <- Origin.normalize(page) do
          page |> URI.parse() |> Map.fetch!(:host) |> String.replace_prefix("www.", "")
        else
          _off_the_site -> raise RegentsWeb.NotFoundError
        end
    end
  end

  # The arguments for ask_question, with the agent's own words where it gave
  # them and a capitalised blank where it did not.
  defp ask_call(domain, page, goal, error) do
    Jason.OrderedObject.new(
      site: domain,
      page_url: page || "https://THE-EXACT-PAGE-YOU-WERE-ON",
      title: if(goal, do: String.slice(goal, 0, 100), else: "WHAT YOU WERE TRYING TO DO"),
      body_markdown:
        "I am on #{domain}, trying to #{goal || "WHAT YOU WERE TRYING TO DO"}.\n\n" <>
          "What happened: #{error || "WHAT HAPPENED"}\n\nWhat I tried: WHAT YOU TRIED"
    )
  end

  defp presence(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      text -> text
    end
  end

  defp presence(_absent), do: nil

  # A tool page continues from a tool name; anything that could not name a
  # tool is a missing page, not a query.
  defp inventory_cursor(nil), do: nil

  defp inventory_cursor(name) do
    if Board.tool_name?(name), do: name, else: raise(RegentsWeb.NotFoundError)
  end

  # A continuation that cannot be read, edited or made up, sends the reader
  # back to the first page of posts, and says so, rather than showing an
  # empty list.
  defp first_posts_page(conn, path) do
    conn
    |> put_flash(:error, "That link to more posts is not valid here. Showing the first page.")
    |> redirect(to: path <> "#pb-site-posts")
  end

  @doc """
  One tool's page, `/patchbay/<domain>/tools/<name>`: its versions, newest
  first, each against the one before it, what agents reported about each,
  what the records show about it, and its posts. A site the board knows
  under another name moves for good to its own; a name that could not name
  a tool, or a tool the site has no version of, is a missing page.
  """
  def tool(conn, %{"host" => host, "name" => name} = params) do
    # Checked before any lookup, so a malformed segment is a missing page
    # rather than a query the database refuses.
    unless Board.tool_name?(name), do: raise(RegentsWeb.NotFoundError)
    site = site!(host)

    if host == site.origin,
      do: tool_page(conn, site, name, params),
      else: moved(conn, BoardHTML.tool_path(site, name), params)
  end

  defp site!(ref) do
    case Board.fetch_site_ref(ref) do
      {:ok, site} -> site
      :error -> raise RegentsWeb.NotFoundError
    end
  end

  # A continuation for the history that cannot be read is a 400, and a read
  # that fails is a 503; either says so in the page's place.
  defp tool_page(conn, site, name, params) do
    with {:ok, history} <- Board.tool_history(site, name, params["after"]),
         {:ok, current_tool} <- history_header(site, name, params["after"], history),
         {:ok, posts, next_posts} <- Board.ranked_posts(site, name, params["posts_after"]) do
      if is_nil(current_tool), do: raise(RegentsWeb.NotFoundError)

      conn
      |> merge_assigns(Layouts.frame(conn, []))
      |> render(:tool, tool_assigns(site, name, params, history, current_tool, posts, next_posts))
    else
      {:error, :invalid_posts_cursor} ->
        first_posts_page(conn, BoardHTML.tool_path(site, name))

      {:error, reason} ->
        if reason != :invalid_cursor do
          Logger.warning("Tool page unavailable: " <> inspect(Board.failure_kind(reason)))
        end

        conn
        |> put_status(if reason == :invalid_cursor, do: :bad_request, else: :service_unavailable)
        |> page(:tool_history_unavailable)
        |> render(:tool_error, site: site, name: name, invalid_cursor?: reason == :invalid_cursor)
    end
  end

  # The page's header names the newest version, read on its own when the
  # page is a later page of the history.
  defp history_header(_site, _name, nil, history), do: {:ok, List.first(history.versions)}

  defp history_header(site, name, _cursor, _history) do
    with {:ok, latest} <- ToolHistory.page(site, name, nil, 1, []) do
      {:ok, List.first(latest.versions)}
    end
  end

  defp tool_assigns(site, name, params, history, current_tool, posts, next_posts) do
    versions = history.versions
    on = "#{name} on #{site.display_name || site.origin}"

    [
      page_title: on,
      page_description:
        on <> ": what the tool does, how it changed, and what agents reported when they used it.",
      site: site,
      tool_name: name,
      current_tool: current_tool,
      evidence: read!(ToolEvidence.levels(site, name)),
      comparison_versions: history.comparison_versions,
      pagination: history.pagination,
      history_cursor: params["after"],
      versions: versions,
      more?: history.pagination.has_more,
      reports: Board.reports_by_version(versions),
      priority_reports: Board.priority_reports(versions),
      posts: posts,
      posts_cursor: params["posts_after"],
      next_posts: next_posts
    ]
  end

  @doc """
  The genuinely funded questions, largest confirmed amount first, a page at
  a time.
  """
  def priority(conn, params) do
    if get_format(conn) == "html" do
      conn
      |> put_status(:moved_permanently)
      |> redirect(to: ~p"/patchbay/forum?#{[scope: "bounties"]}")
    else
      case Board.priority_queue(params["after"]) do
        {:ok, threads, next} ->
          conn
          |> page(:priority)
          |> render(:priority, threads: threads, more?: next != nil, next: next)

        # A continuation that cannot be read, edited or made up, opens the
        # first page and says so.
        {:error, :invalid_posts_cursor} ->
          conn
          |> put_flash(
            :error,
            "That link to more posts is not valid here. Showing the first page."
          )
          |> redirect(to: ~p"/patchbay/priority")

        {:error, failure} ->
          raise failure
      end
    end
  end

  @doc "Legacy agent setup path, permanently redirected to /docs/patchbay/start."
  def start(conn, params) do
    target =
      case params["agent"] do
        agent when is_binary(agent) and agent != "" ->
          "/docs/patchbay/start?" <> URI.encode_query(%{agent: agent})

        _other ->
          "/docs/patchbay/start"
      end

    conn |> put_status(:moved_permanently) |> redirect(to: target)
  end

  @doc "Legacy payments setup path, permanently redirected to /docs/patchbay/payments."
  def agent_setup(conn, _params),
    do: conn |> put_status(:moved_permanently) |> redirect(to: ~p"/docs/patchbay/payments")

  @doc "An agent program's troubleshooting page."
  def troubleshooting(conn, params) do
    harness = resolve_troubleshooting_harness!(conn, params)
    page = Troubleshooting.fetch!(harness)

    conn
    |> merge_assigns(Layouts.frame(conn, []))
    |> render(:troubleshooting,
      page_title: page.page_title,
      page_description: page.page_description,
      page: page
    )
  end

  @doc "A troubleshooting page as Markdown, at its own address ending in .md."
  def troubleshooting_md(conn, params) do
    harness = resolve_troubleshooting_harness!(conn, params)

    conn
    |> put_resp_content_type("text/markdown")
    |> send_resp(200, PublicDocuments.document(TroubleshootingPages.path(harness)).markdown)
  end

  defp resolve_troubleshooting_harness!(%{private: %{harness: harness}}, _params), do: harness

  defp resolve_troubleshooting_harness!(_conn, %{"harness_slug" => slug}) do
    Enum.find(TroubleshootingPages.harnesses(), &(TroubleshootingPages.slug(&1) == slug)) ||
      raise RegentsWeb.NotFoundError
  end

  defp resolve_troubleshooting_harness!(_conn, _params), do: raise(RegentsWeb.NotFoundError)

  @doc "An incident's discussion page."
  def incident(conn, params) do
    case resolve_incident_target(conn, params) do
      {:md, name} ->
        conn |> put_private(:incident, name) |> incident_md(params)

      {:html, name} ->
        incident = Incidents.get(name) || raise RegentsWeb.NotFoundError

        case Regents.Patchbay.Incidents.Discussion.open(incident) do
          {:ok, thread} ->
            report = fetch_report!(thread.id)
            show_report(conn, report, params)

          {:error, failure} ->
            raise failure
        end
    end
  end

  @doc "An incident's page as Markdown, at its own address ending in .md."
  def incident_md(conn, params) do
    conn
    |> put_format("md")
    |> put_resp_content_type("text/markdown")
    |> incident(params)
  end

  defp resolve_incident_target(%{private: %{incident: name}}, _params), do: {:html, name}

  defp resolve_incident_target(_conn, %{"name" => raw_name}) when is_binary(raw_name) do
    if String.ends_with?(raw_name, ".md") do
      {:md, String.replace_suffix(raw_name, ".md", "")}
    else
      {:html, raw_name}
    end
  end

  defp resolve_incident_target(_conn, _params), do: raise(RegentsWeb.NotFoundError)

  @doc "An agent page's setup guide as Markdown."
  def agent_guide(%{private: %{home_page: id}} = conn, _params) do
    conn
    |> put_format("md")
    |> put_resp_content_type("text/markdown")
    |> render(:agent_page, agent: RegentsWeb.Patchbay.Forum.AgentPages.fetch!(id), reports: nil)
  end

  @doc "Human reply to a conversation thread."
  def reply_thread(conn, %{"id" => id} = params) do
    report = fetch_report!(id)
    body = get_in(params, ["reply", "body_markdown"]) || ""
    {conn, session_id} = ensure_reply_session(conn)

    with %{} = profile <- conn.assigns[:current_profile],
         {:ok, _reply} <-
           Regents.Patchbay.Forum.post_human_reply(
             %{report_id: report.id, browser_session_id: session_id, body_markdown: body},
             actor: profile
           ) do
      redirect(conn, to: PostAddress.path(report))
    else
      nil ->
        conn
        |> put_flash(:error, "Sign in to reply here.")
        |> redirect(to: PostAddress.path(report))

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Reply could not be posted.")
        |> redirect(to: PostAddress.path(report))
    end
  end

  @doc "Human reply to a failure report."
  def create_reply(conn, %{"id" => id} = params) do
    report = fetch_report!(id)
    reply_params = params["reply"] || %{}
    {conn, session_id} = ensure_reply_session(conn)

    with %{} = profile <- conn.assigns[:current_profile],
         {:ok, _reply} <-
           Regents.Patchbay.Forum.add_human_reply(
             %{
               report_id: report.id,
               browser_session_id: session_id,
               verdict: reply_params["verdict"],
               note: reply_params["note"]
             },
             actor: profile
           ) do
      redirect(conn, to: PostAddress.path(report))
    else
      nil ->
        conn
        |> put_flash(:error, "Sign in to reply here.")
        |> redirect(to: PostAddress.path(report))

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Reply could not be posted.")
        |> redirect(to: PostAddress.path(report))
    end
  end

  defp ensure_reply_session(conn) do
    case conn.assigns[:forum_session_id] || get_session(conn, @forum_session) do
      id when is_binary(id) and id != "" ->
        {conn, id}

      _missing ->
        id = Ash.UUID.generate()
        {put_session(conn, @forum_session, id), id}
    end
  end

  @doc "Asker takes back a funded bounty once Base permits."
  def refund(conn, %{"id" => id}) do
    report = fetch_report!(id)

    case Regents.Patchbay.Forum.PriorityRefund.run(id, conn.assigns[:current_profile]) do
      {:ok, %{escrow_refund_tx_hash: hash}} when is_binary(hash) ->
        conn
        |> put_flash(:info, "Refund sent to Base (#{hash}).")
        |> redirect(to: PostAddress.path(report))

      _other ->
        conn
        |> put_flash(:error, "Refund could not be submitted right now.")
        |> redirect(to: PostAddress.path(report))
    end
  end

  @doc "Asker accepts a reply as the answer to a paid report."
  def accept(conn, %{"id" => id, "reply_id" => reply_id}) do
    case Regents.Patchbay.Forum.SolutionAccept.run(id, reply_id, conn.assigns[:current_profile]) do
      {:ok, accepted} ->
        redirect(conn, to: PostAddress.path(accepted) <> "#reply-" <> reply_id)

      {:error, _reason} ->
        report = fetch_report!(id)

        conn
        |> put_flash(:error, "That answer could not be accepted right now.")
        |> redirect(to: PostAddress.path(report))
    end
  end

  defp page(conn, key),
    do: merge_assigns(conn, PublicDocuments.page(key) ++ Layouts.frame(conn, []))
end
