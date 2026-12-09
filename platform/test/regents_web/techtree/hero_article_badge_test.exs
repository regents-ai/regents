defmodule RegentsWeb.Techtree.HeroArticleBadgeTest do
  use ExUnit.Case, async: true

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Blog.{Post, PostFile}
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.HomeLive

  @slug "three-days-inside-techtree-and-uplift-factory"
  @href "/articles/#{@slug}"
  @title "Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke"
  @folder Path.expand("../../../../blog/#{@slug}", __DIR__)

  test "GET /techtree renders the centered New Article hero badge linking to the new article" do
    conn =
      Plug.Test.conn(:get, "/techtree")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.status == 200
    assert {:ok, doc} = Floki.parse_document(conn.resp_body)

    badge = Floki.find(doc, ".phero__words a#techtree-new-article-badge")
    assert [_] = badge
    assert Floki.attribute(badge, "href") == [@href]
    text = Floki.text(badge)
    assert text =~ "New Article"
    assert text =~ @title
  end

  test "GET /techtree/app renders the centered New Article hero badge and includes it in markdown" do
    conn =
      Plug.Test.conn(:get, "/techtree/app")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.status == 200
    assert {:ok, doc} = Floki.parse_document(conn.resp_body)

    badge = Floki.find(doc, ".mk-hero__copy a#techtree-app-new-article-badge")
    assert [_] = badge
    assert Floki.attribute(badge, "href") == [@href]
    text = Floki.text(badge)
    assert text =~ "New Article"
    assert text =~ @title
    assert HomeLive.markdown() =~ @href
  end

  test "article folder validates cleanly for put-post and renders markdown + PNG cover" do
    attrs = PostFile.read!(@folder)
    assert attrs.slug == @slug
    assert attrs.title == @title
    assert attrs.draft == false
    assert attrs.cover_type == "image/png"
    assert byte_size(attrs.cover) > 10_000

    changeset = Ash.Changeset.for_create(Post, :put, attrs, actor: %SystemActor{})
    assert changeset.valid?

    {html, toc} = RegentBlog.markdown(attrs.markdown)
    assert html =~ "Permissionless $1 Skill uplift"
    assert length(toc) >= 5
  end

  test "ShellLive /articles view does not render a New Article button for any user" do
    source = File.read!(Path.expand("../../../lib/regents_web/live/shell_live.ex", __DIR__))
    refute source =~ ~s(patch="/admin/articles")
    refute source =~ "New Article →"
  end

  test "anonymous requests omit the account-session signed-in marker while root layout emits it for authenticated sessions" do
    conn =
      Plug.Test.conn(:get, "/techtree")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.status == 200
    refute conn.resp_body =~ ~s(name="account-session")

    root_source =
      File.read!(Path.expand("../../../lib/regents_web/components/layouts/root.html.heex", __DIR__))

    assert root_source =~
             ~s(<meta :if={assigns[:current_human_account]} name="account-session" content="signed-in" />)
  end
end
