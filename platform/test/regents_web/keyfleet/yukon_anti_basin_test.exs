defmodule RegentsWeb.Keyfleet.YukonAntiBasinTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Keyfleet.{GoalIdeas, SkillPacks}
  alias RegentsWeb.{Docs, Docs.Pages, Endpoint, Techtree.Blog}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  describe "Deliverable 1: Anti-Basin Solver Skill Pack (regents-yukon)" do
    test "serves installable SKILL.md with 4 orthogonal lenses, basin ledger schema, CloakDoor caps, and mlx.fast paths" do
      pack = SkillPacks.get("yukon")
      assert pack != nil
      assert pack.page == "/docs/keyfleet/yukon"

      resp = get("/keyfleet/skills/yukon/SKILL.md", "text/markdown")
      assert resp.status == 200
      assert ["text/markdown" <> _] = get_resp_header(resp, "content-type")

      body = resp.resp_body
      assert body =~ "name: regents-yukon"
      assert body =~ "Lens A — Hardware-Counter Profiler"
      assert body =~ "Lens B — Algorithmic / Paper Transfer"
      assert body =~ "Lens C — Hot-Path Systems & Runtime Overhead"
      assert body =~ "Lens D — Adversarial Falsifier / Contrarian"
      assert body =~ "127.0.0.1:8742"
      assert body =~ "eigenlabs/mlxfast-inkling2-mini"
      assert body =~ "mtp-head.manifest.json"
      assert body =~ "basin_id"
      assert body =~ "403 self_review"
      assert body =~ "--coauthors"
      assert body =~ "--dependencies-file"
      assert body =~ "SafeAILab/EAGLE"
      assert body =~ "regents-ai/uplift-factory"

      hub = get("/keyfleet/automations?pack=yukon", "text/html")
      assert hub.status == 200
      doc = Floki.parse_document!(hub.resp_body)
      assert Floki.attribute(doc, "[phx-value-pack=yukon]", "aria-pressed") == ["true"]

      assert Floki.attribute(doc, "a[download='SKILL.md']", "href") == [
               "/keyfleet/skills/yukon/SKILL.md"
             ]
    end
  end

  describe "Deliverable 2: Keyfleet Yukon & mlx.fast Playbook (/docs/keyfleet/yukon)" do
    test "serves HTML, negotiated Markdown, and .md twin, and expands Goal #2 in goal-ideas.md" do
      page = Pages.page("/docs/keyfleet/yukon")
      assert page != nil
      assert page.product == "keyfleet"

      html_resp = get("/docs/keyfleet/yukon", "text/html")
      assert html_resp.status == 200
      assert html_resp.resp_body =~ "Yukon &amp; mlx.fast Playbook"
      assert html_resp.resp_body =~ "eigenlabs/mlxfast-inkling2-mini"
      assert html_resp.resp_body =~ "mtp-head.manifest.json"

      md_resp = get("/docs/keyfleet/yukon", "text/markdown")
      assert md_resp.status == 200
      assert ["text/markdown" <> _] = get_resp_header(md_resp, "content-type")
      assert md_resp.resp_body =~ "/keyfleet/skills/yukon/SKILL.md"
      assert md_resp.resp_body =~ "/techtree/blog/uplift-factory-competitive-loops"

      dot_md = get("/docs/keyfleet/yukon.md", "text/markdown")
      assert dot_md.status == 200
      assert dot_md.resp_body == Docs.markdown_file(page)

      goal_md = GoalIdeas.markdown()
      assert goal_md =~ "https://regents.sh/docs/keyfleet/yukon"
      assert goal_md =~ "https://regents.sh/keyfleet/skills/yukon/SKILL.md"
      assert goal_md =~ "https://regents.sh/techtree/blog/uplift-factory-competitive-loops"
    end
  end

  describe "Deliverable 3: Uplift Factory Competitive Loops Reference Note" do
    test "publishes the Techtree blog reference note with cover SVG and links to Cloak, Keyfleet, and quote-only Techtree" do
      post = Blog.get("uplift-factory-competitive-loops")
      assert post != nil
      assert post.draft == false
      assert post.image == "/images/blog/uplift-factory-competitive-loops.svg"

      svg_path =
        Application.app_dir(
          :regents,
          "priv/techtree/blog/images/uplift-factory-competitive-loops.svg"
        )

      assert File.regular?(svg_path)

      resp = get("/techtree/blog/uplift-factory-competitive-loops", "text/html")
      assert resp.status == 200
      assert resp.resp_body =~ "Alternating Search"
      assert resp.resp_body =~ "mtp-head.manifest.json"
      assert resp.resp_body =~ "/keyfleet/skills/yukon/SKILL.md"
      assert resp.resp_body =~ "/docs/keyfleet/yukon"
      assert resp.resp_body =~ "Workflow Uplift Pilots"
    end
  end

  defp get(path, accept),
    do: conn(:get, path) |> put_req_header("accept", accept) |> Endpoint.call(Endpoint.init([]))
end
