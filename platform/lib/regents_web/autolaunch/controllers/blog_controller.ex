defmodule RegentsWeb.Autolaunch.Blog do
  @moduledoc false
  use RegentBlog.Catalog, root: Application.app_dir(:regents, "priv/autolaunch/blog")
end

defmodule RegentsWeb.Autolaunch.BlogController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentsWeb.Autolaunch.{Blog, BreakUiFixtures, PublicDocuments}
  alias RegentsWeb.Live.Session

  def index(conn, params) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    posts =
      if BreakUiFixtures.active?(break_mode),
        do: BreakUiFixtures.blog_posts(break_mode),
        else: Blog.all()

    render(
      conn,
      :index,
      [posts: posts] ++ frame(conn) ++ PublicDocuments.page("/autolaunch/blog")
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

  defp frame(conn),
    do: [
      current_path: conn.request_path,
      account_control: Session.account_control_for(conn.assigns[:current_human_account])
    ]
end

defmodule RegentsWeb.Autolaunch.BlogHTML do
  @moduledoc false
  use RegentsWeb, :html

  def index(assigns) do
    posts = Map.get(assigns, :posts, [])
    page_posts = Enum.take(posts, 24)
    page(assigns |> Map.put(:view, :index) |> Map.put(:posts, page_posts) |> Map.put(:total_posts, length(posts)))
  end

  def show(assigns), do: page(Map.put(assigns, :view, :show))
  def not_found(assigns), do: page(Map.put(assigns, :view, :not_found))

  defp page(assigns) do
    assigns = Map.put_new(assigns, :total_posts, length(Map.get(assigns, :posts, [])))

    ~H"""
    <div id="blog-content">
      <Regent.Blog.gallery :if={@view == :index} posts={@posts} name="Blog" path="/autolaunch/blog" />
      <p :if={@view == :index && @total_posts > length(@posts)} class="market-list__more">
        Showing latest {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(length(@posts))} of {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(@total_posts)} posts.
      </p>
      <Regent.Blog.article :if={@view == :show} post={@post} name="Blog" path="/autolaunch/blog" />
      <Regent.Blog.not_found :if={@view == :not_found} name="Blog" path="/autolaunch/blog" />
    </div>
    """
  end
end
