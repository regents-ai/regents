defmodule RegentsWeb.SocialShareCardsTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Endpoint
  alias RegentsWeb.PaperProDaily.ShareCard
  alias RegentsWeb.PublicDocuments
  alias Vix.Vips.Image

  @static_dir Path.expand("../../priv/static", __DIR__)

  describe "every route serves a dedicated 1200x630 vGPU X share card (never /mark.png)" do
    test "PublicDocuments.metadata/3 resolves bespoke share cards for every route family" do
      cases = [
        {"/", "/images/share/home", {1200, 630}},
        {"/cloak", "/images/share/cloak", {1200, 630}},
        {"/cloak/download", "/images/share/cloak-download", {1200, 630}},
        {"/cloak/download/mac", "/images/share/cloak-download", {1200, 630}},
        {"/cloak/install", "/images/share/cloak-download", {1200, 630}},
        {"/docs/cloak/reference", "/images/share/cloak", {1200, 630}},
        {"/changelog/cloak", "/images/share/cloak", {1200, 630}},
        {"/ios", "/images/share/ios", {1200, 630}},
        {"/changelog/ios", "/images/share/ios", {1200, 630}},
        {"/docs/iphone", "/images/share/ios", {1200, 630}},
        {"/techtree", "/images/share/techtree", {1200, 630}},
        {"/techtree/results", "/images/share/techtree", {1200, 630}},
        {"/changelog/techtree", "/images/share/techtree", {1200, 630}},
        {"/keyfleet", "/images/share/keyfleet", {1200, 630}},
        {"/keyfleet/personal", "/images/share/keyfleet", {1200, 630}},
        {"/changelog/keyfleet", "/images/share/keyfleet", {1200, 630}},
        {"/patchbay", "/images/share/patchbay", {1200, 630}},
        {"/patchbay/validate", "/images/share/patchbay", {1200, 630}},
        {"/changelog/patchbay", "/images/share/patchbay", {1200, 630}},
        {"/autolaunch", "/images/share/autolaunch", {1200, 630}},
        {"/autolaunch/earn", "/images/share/autolaunch", {1200, 630}},
        {"/changelog/autolaunch", "/images/share/autolaunch", {1200, 630}},
        {"/articles", "/images/share/articles", {1200, 630}},
        {"/docs", "/images/share/docs", {1200, 630}},
        {"/docs/mcp", "/images/share/docs", {1200, 630}},
        {"/changelog", "/images/share/changelog", {1200, 630}},
        {"/start", "/images/share/agents", {1200, 630}},
        {"/siwa", "/images/share/agents", {1200, 630}},
        {"/app", "/images/share/agents", {1200, 630}},
        {"/status", "/images/share/status", {1200, 630}},
        {"/pricing", "/images/share/pricing", {1200, 630}},
        {"/stake", "/images/share/stake", {1200, 630}},
        {"/redeem", "/images/share/redeem", {1200, 630}},
        {"/literature", "/images/literature/share", {2048, 1024}},
        {"/about", "/images/share/home", {1200, 630}},
        {"/unlisted-future-route", "/images/share/home", {1200, 630}}
      ]

      for {path, expected_fragment, expected_size} <- cases do
        meta = PublicDocuments.metadata(path, "Title", "Description")

        assert meta.share_image.url =~ expected_fragment,
               "route #{path} got #{meta.share_image.url}"

        refute meta.share_image.url =~ "/mark", "route #{path} fell back to /mark.png"

        refute meta.share_image.url =~ "?vsn=",
               "route #{path} should use clean query-free PNG URL"

        assert meta.share_image.size == expected_size, "route #{path} wrong size"
        assert is_binary(meta.share_image.alt) and byte_size(meta.share_image.alt) > 10

        ext =
          case Path.extname(URI.parse(meta.share_image.url).path || "") do
            ".jpg" -> ".jpg"
            _ -> ".png"
          end

        static_rel = expected_fragment <> ext

        assert File.exists?(Path.join(@static_dir, static_rel)),
               "missing static file #{static_rel}"
      end

      assert PublicDocuments.robots_txt() =~ "User-agent: Twitterbot"
    end

    test "homepage serves fast-loading 1200x630 JPEG share card, descriptive og:title, and precomposed touch icon" do
      meta = PublicDocuments.metadata("/", "Regents", "Description")
      assert meta.title == "Regents"
      assert meta.social_title == "Regents Labs — Personal agents upgrade here."
      assert meta.share_image.url =~ "/images/share/home"
      assert String.ends_with?(meta.share_image.url, ".jpg")

      jpg_path = Path.join(@static_dir, "images/share/home.jpg")
      jpg = File.read!(jpg_path)
      assert <<0xFF, 0xD8, 0xFF, _rest::binary>> = jpg
      assert byte_size(jpg) < 150_000

      {:ok, img} = Image.new_from_buffer(jpg)
      assert Image.width(img) == 1200
      assert Image.height(img) == 630

      conn =
        conn(:get, "/apple-touch-icon-precomposed.png")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") == ["image/png"]
      assert hd(get_resp_header(conn, "cache-control")) =~ "max-age="
    end

    test "Paper Pro Daily feed, map, topic-filtered map, and individual paper share cards render valid 1200x630 PNGs" do
      clusters = [
        %{key: "swarms", label: "Agent Teams", count: 22},
        %{key: "harnesses", label: "Harnesses", count: 14}
      ]

      sample_results = [
        %{id: "1", title: "Coordinating Multi-Agent Swarms with Verifiable Task Graphs"},
        %{id: "2", title: "Emergent Delegation Protocols in Large Coding Agent Teams"}
      ]

      for png <- [
            ShareCard.page(125),
            ShareCard.map(%{
              graph: %{clusters: clusters},
              results: sample_results,
              filters: %{topic: nil}
            }),
            ShareCard.map(%{
              graph: %{clusters: clusters},
              results: sample_results,
              filters: %{topic: "swarms"}
            }),
            ShareCard.paper(%{
              title: "Coordinating Multi-Agent Swarms with Verifiable Task Graphs",
              authors: ["A. Researcher", "B. Builder"],
              date: ~D[2026-12-07]
            })
          ] do
        assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = png
        {:ok, img} = Image.new_from_buffer(png)
        assert Image.width(img) == 1200
        assert Image.height(img) == 630
      end
    end

    test "PublicDocuments.page({:paper_map, ...}) populates dynamic topic title, description, and share_image URL" do
      exploration = %{
        graph: %{clusters: [%{key: "swarms", label: "Agent Teams", count: 2}]},
        results: [%{id: "1", title: "Paper 1"}, %{id: "2", title: "Paper 2"}],
        filters: %{topic: "swarms"}
      }

      assigns = Map.new(PublicDocuments.page({:paper_map, exploration}))
      assert assigns.page_title == "Agent Teams (2 papers) · Paper Pro Daily Map"
      assert assigns.page_description =~ "2 curated AI research papers in Agent Teams"
      assert assigns.share_image.url =~ "/paper-pro-daily/map/share.png?"
      assert assigns.share_image.url =~ "topic=swarms"
      assert assigns.share_image.size == {1200, 630}
    end

    test "GET /paper-pro-daily/share.png and GET /paper-pro-daily/map/share.png return 200 image/png" do
      for path <- [
            "/paper-pro-daily/share.png",
            "/paper-pro-daily/map/share.png",
            "/paper-pro-daily/map/share.png?topic=swarms",
            "/paper-pro-daily/map/share.png?topic=invalid_topic"
          ] do
        conn =
          conn(:get, path)
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"
        assert get_resp_header(conn, "content-type") == ["image/png"]
        assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = conn.resp_body
      end
    end
  end
end
