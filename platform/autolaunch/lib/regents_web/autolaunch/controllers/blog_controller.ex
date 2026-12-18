defmodule RegentsWeb.Autolaunch.Blog do
  @moduledoc false
  use RegentBlog.Catalog, root: Application.app_dir(:regents, "priv/autolaunch/blog")
end

defmodule RegentsWeb.Autolaunch.BlogController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentsWeb.Autolaunch.{Blog, BreakUiFixtures, PublicDocuments}
  alias RegentsWeb.Live.Session

  @page_size 24

  def index(conn, params) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    all_posts =
      if BreakUiFixtures.active?(break_mode),
        do: BreakUiFixtures.blog_posts(break_mode),
        else: Blog.all()

    total = length(all_posts)
    total_pages = max(div(total + @page_size - 1, @page_size), 1)
    page_num = params |> Map.get("page") |> parse_page() |> min(total_pages)
    offset = (page_num - 1) * @page_size
    page_posts = all_posts |> Enum.drop(offset) |> Enum.take(@page_size)
    preserved = Map.take(params, ["data", "dir"])

    render(
      conn,
      :index,
      [
        posts: page_posts,
        total_posts: total,
        page_num: page_num,
        total_pages: total_pages,
        page_start: if(total == 0, do: 0, else: offset + 1),
        page_end: offset + length(page_posts),
        preserved_params: preserved
      ] ++ frame(conn) ++ PublicDocuments.page("/autolaunch/blog")
    )
  end

  def show(conn, %{"slug" => slug}) do
    case Blog.get(slug) do
      nil ->
        conn
        |> put_status(:not_found)
        |> render(:not_found, frame(conn) ++ PublicDocuments.page(:missing_post))

      post ->
        render(
          conn,
          :show,
          frame(conn) ++ [page_title: post.title, page_description: post.description, post: post]
        )
    end
  end

  defp parse_page(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n >= 1 -> n
      _ -> 1
    end
  end

  defp parse_page(_), do: 1

  defp frame(conn),
    do: [
      current_path: conn.request_path,
      account_control: Session.account_control_for(conn.assigns[:current_human_account])
    ]
end

defmodule RegentsWeb.Autolaunch.BlogHTML do
  @moduledoc false
  use RegentsWeb, :html
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers

  def index(assigns) do
    posts = Map.get(assigns, :posts, [])
    total = Map.get(assigns, :total_posts, length(posts))

    assigns
    |> Map.put(:view, :index)
    |> Map.put_new(:total_posts, total)
    |> Map.put_new(:page_num, 1)
    |> Map.put_new(:total_pages, 1)
    |> Map.put_new(:page_start, if(posts == [], do: 0, else: 1))
    |> Map.put_new(:page_end, length(posts))
    |> Map.put_new(:preserved_params, %{})
    |> page()
  end

  def show(assigns), do: page(Map.put(assigns, :view, :show))
  def not_found(assigns), do: page(Map.put(assigns, :view, :not_found))

  defp page(assigns) do
    ~H"""
    <div id="blog-content">
      <section
        :if={@view == :index}
        class="rg-blog rg-sheet rg-blog--gallery"
        data-regent-blog
        aria-labelledby="blog-title"
      >
        <div class="rg-blog__index">
          <h1 id="blog-title">Blog</h1>
          <div :if={@posts != []} class="rg-blog__timeline">
            <ol class="rg-blog__list" role="list">
              <li :for={post <- @posts} class="rg-blog__entry">
                <a href={"/autolaunch/blog/#{post.slug}"}>
                  <time
                    :if={AutolaunchHelpers.valid_timestamp?(post.date)}
                    class="rg-figure"
                    datetime={Date.to_iso8601(post.date)}
                  >
                    {Calendar.strftime(post.date, "%b %-d, %Y")}
                  </time>
                  <span :if={!AutolaunchHelpers.valid_timestamp?(post.date)} class="rg-figure">—</span>
                  <h2 title={post.title}>{post.title}</h2>
                  <p
                    :if={is_binary(post.description) and post.description != ""}
                    title={post.description}
                  >
                    {post.description}
                  </p>
                </a>
              </li>
            </ol>
          </div>
          <h2 :if={@posts == []} class="rg-blog__empty">Nothing here yet</h2>
          <nav
            :if={@total_posts > length(@posts)}
            class="market-list__more"
            aria-label="Blog pagination"
          >
            <p>
              Showing {AutolaunchHelpers.grouped_int(@page_start)}–{AutolaunchHelpers.grouped_int(
                @page_end
              )} of {AutolaunchHelpers.grouped_int(@total_posts)} {AutolaunchHelpers.pluralize(
                @total_posts,
                "post",
                "posts"
              )}.
            </p>
            <div class="market-list__routes">
              <a
                :if={@page_num > 1}
                href={page_href(@page_num - 1, @preserved_params)}
                class="rg-button rg-button--secondary"
              >
                Previous
              </a>
              <a
                :if={@page_num < @total_pages}
                href={page_href(@page_num + 1, @preserved_params)}
                class="rg-button rg-button--secondary"
              >
                Next
              </a>
            </div>
          </nav>
        </div>
      </section>
      <Regent.Blog.article :if={@view == :show} post={@post} name="Blog" path="/autolaunch/blog" />
      <Regent.Blog.not_found :if={@view == :not_found} name="Blog" path="/autolaunch/blog" />
    </div>
    """
  end

  defp page_href(page_num, preserved) do
    params =
      if page_num <= 1,
        do: preserved,
        else: Map.put(preserved, "page", Integer.to_string(page_num))

    if map_size(params) == 0,
      do: "/autolaunch/blog",
      else: "/autolaunch/blog?" <> URI.encode_query(params)
  end
end
