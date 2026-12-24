defmodule RegentsWeb.SocialShareCardsTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Endpoint
  alias RegentsWeb.PaperProDaily.ShareCard
  alias RegentsWeb.PublicDocuments
  alias Vix.Vips.Image

  @static_dir Path.expand("../../priv/static", __DIR__)

  describe "every route serves a dedicated 1200x630 fast-loading share card (never /mark.png)" do
    test "PublicDocuments.metadata/3 resolves bespoke share cards for every route family and catch-all" do
      cases = [
        {"/", "/images/share/home", ".jpg", {1200, 630}},
        {"/cloak", "/images/share/cloak", ".jpg", {1200, 630}},
        {"/cloak/releases", "/images/share/cloak-releases", ".jpg", {1200, 630}},
        {"/cloak/guides/local-ai-and-library", "/images/share/cloak", ".jpg", {1200, 630}},
        {"/cloak/download", "/images/share/cloak-download", ".jpg", {1200, 630}},
        {"/cloak/download/mac", "/images/share/cloak-download", ".jpg", {1200, 630}},
        {"/cloak/install", "/images/share/cloak-download", ".jpg", {1200, 630}},
        {"/docs/cloak/reference", "/images/share/cloak", ".jpg", {1200, 630}},
        {"/changelog/cloak", "/images/share/cloak", ".jpg", {1200, 630}},
        {"/mobile", "/images/share/ios", ".jpg", {1200, 630}},
        {"/changelog/ios", "/images/share/ios", ".jpg", {1200, 630}},
        {"/docs/iphone", "/images/share/ios", ".jpg", {1200, 630}},
        {"/techtree", "/images/share/techtree", ".jpg", {1200, 630}},
        {"/techtree/app", "/images/share/techtree", ".jpg", {1200, 630}},
        {"/techtree/results", "/images/share/techtree", ".jpg", {1200, 630}},
        {"/changelog/techtree", "/images/share/techtree", ".jpg", {1200, 630}},
        {"/keyfleet", "/images/share/keyfleet", ".jpg", {1200, 630}},
        {"/keyfleet/app", "/images/share/keyfleet", ".jpg", {1200, 630}},
        {"/keyfleet/personal", "/images/share/keyfleet", ".jpg", {1200, 630}},
        {"/changelog/keyfleet", "/images/share/keyfleet", ".jpg", {1200, 630}},
        {"/patchbay", "/images/share/patchbay", ".jpg", {1200, 630}},
        {"/patchbay/app", "/images/share/patchbay", ".jpg", {1200, 630}},
        {"/patchbay/validate", "/images/share/patchbay", ".jpg", {1200, 630}},
        {"/changelog/patchbay", "/images/share/patchbay", ".jpg", {1200, 630}},
        {"/autolaunch", "/images/share/autolaunch", ".jpg", {1200, 630}},
        {"/autolaunch/stocks", "/images/share/autolaunch", ".jpg", {1200, 630}},
        {"/autolaunch/earn", "/images/share/autolaunch", ".jpg", {1200, 630}},
        {"/changelog/autolaunch", "/images/share/autolaunch", ".jpg", {1200, 630}},
        {"/siwa", "/images/share/siwa", ".jpg", {1200, 630}},
        {"/siwa/quickstart", "/images/share/siwa", ".jpg", {1200, 630}},
        {"/docs/siwa", "/images/share/siwa", ".jpg", {1200, 630}},
        {"/docs/pairing", "/images/share/siwa", ".jpg", {1200, 630}},
        {"/pair", "/images/share/siwa", ".jpg", {1200, 630}},
        {"/articles", "/images/share/articles", ".jpg", {1200, 630}},
        {"/docs", "/images/share/docs", ".jpg", {1200, 630}},
        {"/docs/mcp", "/images/share/docs", ".jpg", {1200, 630}},
        {"/changelog", "/images/share/changelog", ".jpg", {1200, 630}},
        {"/start", "/images/share/agents", ".jpg", {1200, 630}},
        {"/app", "/images/share/agents", ".jpg", {1200, 630}},
        {"/status", "/images/share/status", ".jpg", {1200, 630}},
        {"/pricing", "/images/share/pricing", ".jpg", {1200, 630}},
        {"/stake", "/images/share/stake", ".jpg", {1200, 630}},
        {"/redeem", "/images/share/redeem", ".jpg", {1200, 630}},
        {"/literature", "/images/literature/share", ".png", {2048, 1024}},
        {"/about", "/images/share/regents", ".jpg", {1200, 630}},
        {"/unlisted-future-route", "/images/share/regents", ".jpg", {1200, 630}}
      ]

      for {path, expected_fragment, expected_ext, expected_size} <- cases do
        meta = PublicDocuments.metadata(path, "Title", "Description")

        assert meta.share_image.url =~ expected_fragment,
               "route #{path} got #{meta.share_image.url}"

        assert String.ends_with?(meta.share_image.url, expected_ext),
               "route #{path} expected #{expected_ext}, got #{meta.share_image.url}"

        refute meta.share_image.url =~ "/mark", "route #{path} fell back to /mark.png"

        refute meta.share_image.url =~ "?vsn=",
               "route #{path} should use clean query-free share card URL"

        assert meta.share_image.size == expected_size, "route #{path} wrong size"
        assert is_binary(meta.share_image.alt) and byte_size(meta.share_image.alt) > 10

        static_rel = expected_fragment <> expected_ext
        full_path = Path.join(@static_dir, static_rel)

        assert File.exists?(full_path), "missing static file #{static_rel}"

        if expected_ext == ".jpg" do
          bytes = File.read!(full_path)
          assert <<0xFF, 0xD8, 0xFF, _rest::binary>> = bytes
          assert byte_size(bytes) < 150_000, "#{static_rel} is #{byte_size(bytes)} bytes"
        end
      end

      assert PublicDocuments.robots_txt() =~ "User-agent: Twitterbot"
    end

    test "homepage and app roots serve fast-loading 1200x630 JPEG cards, descriptive og:titles, and precomposed touch icon" do
      meta = PublicDocuments.metadata("/", "Regents", "Description")
      assert meta.title == "Regents"
      assert meta.social_title == "Regents Labs — Personal agents upgrade here."
      assert meta.share_image.url =~ "/images/share/home"
      assert String.ends_with?(meta.share_image.url, ".jpg")

      assert PublicDocuments.metadata("/cloak", "Cloak", "Desc").social_title ==
               "Cloak — Your computer can be your AI."

      cloak_page = PublicDocuments.page("/cloak")
      cloak_desc = Keyword.fetch!(cloak_page, :page_description)
      assert cloak_desc =~ "Mac, Windows, and Linux"
      assert cloak_desc =~ "Choose what you share with the cloud."
      assert cloak_desc =~ "Connect your agents directly with others."
      assert String.length(cloak_desc) <= 165

      cloak_dl_desc = Keyword.fetch!(PublicDocuments.page("/cloak/download"), :page_description)
      assert cloak_dl_desc =~ "Mac, Windows, and Linux"
      refute cloak_dl_desc =~ "iOS"
      refute cloak_dl_desc =~ "Android"
      assert cloak_dl_desc =~ "Taskmarket"
      assert String.length(cloak_dl_desc) <= 165

      for {route, expected_phrases} <- [
            {"/mobile", ["iPhone and Android", "offline AI", "Cloak"]},
            {"/keyfleet", ["shared workspace", "rooms", "notebooks"]},
            {"/siwa",
             [
               "signed AI agent requests",
               "without issuing per-agent API keys",
               "free on localhost"
             ]},
            {"/techtree", ["Skills, Models, and Evals", "before-and-after proof"]}
          ] do
        desc = Keyword.fetch!(PublicDocuments.page(route), :page_description)

        assert String.length(desc) <= 160,
               "expected concise social description on #{route}, got #{String.length(desc)} chars"

        for phrase <- expected_phrases do
          assert String.contains?(String.downcase(desc), String.downcase(phrase)),
                 "expected #{inspect(phrase)} in #{route} description: #{desc}"
        end
      end

      assert PublicDocuments.metadata("/keyfleet", "Keyfleet", "Desc").social_title ==
               "Keyfleet — Shared workspaces for your agents."

      assert PublicDocuments.metadata("/mobile", "Mobile", "Desc").social_title ==
               "Regents Mobile — Private AI in your pocket."

      assert PublicDocuments.metadata("/techtree", "Techtree", "Desc").social_title ==
               "Techtree — Provable uplift for your agents."

      assert PublicDocuments.metadata("/siwa", "SIWA", "Desc").social_title ==
               "SIWA — Sign in with your agent."

      for slug <-
            ~w(home regents cloak cloak-releases cloak-download techtree keyfleet patchbay autolaunch siwa ios) do
        jpg = File.read!(Path.join(@static_dir, "images/share/#{slug}.jpg"))
        {:ok, img} = Image.new_from_buffer(jpg)
        assert Image.width(img) == 1200
        assert Image.height(img) == 630

        fc_jpg = File.read!(Path.join(@static_dir, "images/share/fc/#{slug}.jpg"))
        {:ok, fc_img} = Image.new_from_buffer(fc_jpg)
        assert Image.width(fc_img) == 1200
        assert Image.height(fc_img) == 800
        assert byte_size(fc_jpg) < 160_000

        sq_jpg = File.read!(Path.join(@static_dir, "images/share/sq/#{slug}.jpg"))
        {:ok, sq_img} = Image.new_from_buffer(sq_jpg)
        assert Image.width(sq_img) == 600
        assert Image.height(sq_img) == 600
        assert byte_size(sq_jpg) < 80_000
      end

      assert meta.square_share_image.url =~ "/images/share/sq/home"
      assert meta.square_share_image.size == {600, 600}

      miniapp = Jason.decode!(meta.farcaster_embed.miniapp)
      frame = Jason.decode!(meta.farcaster_embed.frame)
      assert miniapp["version"] == "1"
      assert miniapp["imageUrl"] =~ "/images/share/fc/home"
      assert miniapp["button"]["title"] == "Open Regents"
      assert miniapp["button"]["action"]["type"] == "launch_miniapp"
      assert miniapp["button"]["action"]["splashImageUrl"] =~ "/images/share/splash/regents"
      assert frame["button"]["action"]["type"] == "launch_frame"

      conn =
        %{conn(:get, "/apple-touch-icon-precomposed.png") | remote_ip: {10, 246, 1, 1}}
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
      for {path, idx} <-
            Enum.with_index(
              [
                "/paper-pro-daily/share.png",
                "/paper-pro-daily/map/share.png",
                "/paper-pro-daily/map/share.png?topic=swarms",
                "/paper-pro-daily/map/share.png?topic=invalid_topic"
              ],
              2
            ) do
        conn =
          %{conn(:get, path) | remote_ip: {10, 246, 1, idx}}
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"
        assert get_resp_header(conn, "content-type") == ["image/png"]
        assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = conn.resp_body
      end
    end
  end
end
