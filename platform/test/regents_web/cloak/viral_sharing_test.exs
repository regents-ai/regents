defmodule RegentsWeb.Cloak.ViralSharingTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, PublicDocuments}

  alias RegentsWeb.Cloak.{
    CloakLive,
    FitLive,
    ShareCard,
    ShareCatalog,
    ShareFilm,
    ShareFilmController,
    StackLive
  }

  alias Vix.Vips.Image

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.EtsOwner), do: [], else: [Regents.EtsOwner]) ++
        if(Process.whereis(Regents.PubSub),
          do: [],
          else: [{Phoenix.PubSub, name: Regents.PubSub}]
        ) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  setup do
    ShareCard.clear_cache()
    ShareFilmController.clear_cache()

    on_exit(fn ->
      ShareCard.clear_cache()
      ShareFilmController.clear_cache()
    end)

    :ok
  end

  defp call_get(path, accept \\ "text/html") do
    octet = rem(System.unique_integer([:positive]), 250) + 1

    %{conn(:get, path) | remote_ip: {10, 248, 12, octet}}
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end

  describe "/cloak/fit & /cloak/fit/:profile hardware recommender" do
    test "GET /cloak/fit renders default profile, honest typical ranges, dynamic OG card, and UTM-free ShareDialog" do
      conn = call_get("/cloak/fit")
      assert conn.status == 200
      body = conn.resp_body

      assert body =~ "What can your Mac, GPU, or phone run locally?"
      assert body =~ "Apple M4 Max · 64 GB"
      assert body =~ "Qwen4-35B-A3B"
      assert body =~ "Inkling 2 Mini"
      assert body =~ "Gemma 4 26B A4B"
      assert body =~ "typical hardware reference ranges"
      assert body =~ ~s(property="og:image" content="http)
      assert body =~ "/cloak/share-card/fit/m4-max-64gb.png"
      assert body =~ ~s(name="twitter:image")
      assert body =~ "Open X to share"
      assert body =~ "Copy image"
      refute String.contains?(body, "utm_")
    end

    test "GET /cloak/fit/:profile succeeds for all 11 hardware profiles and returns 404 for unknown profile" do
      expected_slugs = ~w(
        m4-max-64gb
        m4-pro-24gb
        m4-16gb
        m3-max-128gb
        m3-pro-18gb
        m2-air-8gb
        mac-studio-192gb
        rtx-4090-24gb
        rtx-4070-12gb
        iphone-17-pro
        android-12gb
      )

      for slug <- expected_slugs do
        conn = call_get("/cloak/fit/#{slug}")
        assert conn.status == 200, "expected 200 for /cloak/fit/#{slug}"
        assert conn.resp_body =~ "/cloak/share-card/fit/#{slug}.png"
        refute conn.resp_body =~ "utm_"
      end

      assert_raise RegentsWeb.NotFoundError, fn ->
        call_get("/cloak/fit/unknown-hardware-999")
      end
    end

    test "FitLive select_profile event patches cleanly to the chosen hardware route" do
      base_socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :index}}
      {:ok, socket} = FitLive.mount(%{}, %{}, base_socket)
      {:noreply, socket} = FitLive.handle_params(%{}, "http://localhost/cloak/fit", socket)
      assert socket.assigns.profile.slug == "m4-max-64gb"

      {:noreply, patched} =
        FitLive.handle_event("select_profile", %{"profile" => "rtx-4090-24gb"}, socket)

      assert patched.redirected ==
               {:live, :patch, %{kind: :push, to: "/cloak/fit/rtx-4090-24gb"}}
    end
  end

  describe "/cloak/for/:slug surgical use-case routes" do
    test "serves all 5 allowlisted use-case pages with custom OG cards and clean X share intents" do
      cases = [
        {"claude-code", "Private Data Mask + daily spend caps for Claude Code &amp; Hermes"},
        {"anon-ai", "Tor + zero-knowledge cloud AI — no account, no IP"},
        {"idle-mac", "Earn while your Mac sleeps (Darkbloom · Antseed · Malibu)"},
        {"bio", "Explore proteins &amp; marimo notebooks offline on Apple Silicon"},
        {"benchmarks", "Signed local AI benchmarks for Apple Silicon &amp; GPUs"}
      ]

      for {slug, headline} <- cases do
        conn = call_get("/cloak/for/#{slug}")
        assert conn.status == 200, "expected 200 for /cloak/for/#{slug}"
        body = conn.resp_body

        assert body =~ headline
        assert body =~ "/cloak/share-card/for/#{slug}.png"
        assert body =~ ~s(property="og:image")
        assert body =~ ~s(name="twitter:image")
        assert body =~ "https://x.com/intent/post?"
        refute body =~ "utm_"
      end

      # Benchmarks use-case also links our 1080x1350 motion films
      bench_conn = call_get("/cloak/for/benchmarks")
      assert bench_conn.resp_body =~ "/cloak/share-film/benchmark/"
      assert bench_conn.resp_body =~ "/cloak/share-film/uplift/"
      assert bench_conn.resp_body =~ "/cloak/share-film/staking/"
    end

    test "returns 404 for unknown or private-funds slugs" do
      for invalid <- ~w(not-a-real-slug private-funds shielded-wallet user-prompts) do
        assert_raise RegentsWeb.NotFoundError, fn ->
          call_get("/cloak/for/#{invalid}")
        end
      end
    end
  end

  describe "/cloak/stack stateless allowlisted stack builder" do
    test "renders valid query-encoded stack and refuses XSS, SSRF, and arbitrary injection" do
      clean_path =
        "/cloak/stack?local=qwen4-35b&cloud=venice,near&agents=claude-code,hermes&work=darkbloom,bio"

      clean_conn = call_get(clean_path)
      assert clean_conn.status == 200
      assert clean_conn.resp_body =~ "Build your Cloak stack"

      assert clean_conn.resp_body =~
               "/cloak/share-card/stack.png?local=qwen4-35b&amp;cloud=venice,near&amp;agents=claude-code,hermes&amp;work=darkbloom,bio"

      refute clean_conn.resp_body =~ "utm_"

      # Attack payload with XSS, SSRF, and private-funds probe
      evil_query =
        URI.encode_query(%{
          "local" => "<script>alert(1)</script>,qwen4-35b",
          "cloud" => "http://169.254.169.254/latest,venice",
          "agents" => "javascript:alert(2),\" onmouseover=\"alert(3)",
          "work" => "private-funds,bio",
          "utm_source" => "evil"
        })

      evil_conn = call_get("/cloak/stack?" <> evil_query)
      assert evil_conn.status == 200
      body = evil_conn.resp_body

      assert body =~ "/cloak/share-card/stack.png?local=qwen4-35b&amp;cloud=venice&amp;work=bio"
      refute body =~ "<script>alert(1)</script>"
      refute body =~ "169.254.169.254"
      refute body =~ "javascript:alert(2)"
      refute body =~ "onmouseover="
      refute body =~ "private-funds"
      refute body =~ "utm_source"

      # Unit check on ShareCatalog.parse_stack/1
      parsed =
        ShareCatalog.parse_stack(%{
          "local" => "<svg onload=alert(1)>,qwen4-35b,inkling-2-mini,gemma4-26b,qwen35-4b",
          "cloud" => "venice,https://evil.test",
          "agents" => "hermes",
          "work" => "bio"
        })

      assert parsed.local == ["qwen4-35b", "inkling-2-mini", "gemma4-26b"]
      assert parsed.cloud == ["venice"]
      assert parsed.agents == ["hermes"]
      assert parsed.work == ["bio"]
    end

    test "StackLive toggle_item, clear_stack, and reset_default ignore unknown inputs" do
      base_socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :index}}
      {:ok, socket} = StackLive.mount(%{}, %{}, base_socket)
      {:noreply, socket} = StackLive.handle_params(%{}, "http://localhost/cloak/stack", socket)
      assert socket.assigns.selected_count == 8

      {:noreply, patched} =
        StackLive.handle_event(
          "toggle_item",
          %{"category" => "local", "slug" => "gemma4-26b"},
          socket
        )

      assert {:live, :patch, %{kind: :replace, to: to_path}} = patched.redirected
      assert to_path =~ "gemma4-26b"

      # Unknown category / slug does nothing
      {:noreply, untouched} =
        StackLive.handle_event(
          "toggle_item",
          %{"category" => "private_funds", "slug" => "<script>"},
          socket
        )

      assert untouched.redirected == nil

      {:noreply, cleared} = StackLive.handle_event("clear_stack", %{}, socket)
      assert cleared.assigns.selected_count == 0
    end
  end

  describe "Dynamic 1200x630 PNG share card endpoints" do
    test "serves valid 1200x630 PNGs for fit, for, and stack cards and 404s invalid slugs" do
      valid_paths = [
        "/cloak/share-card/fit/m4-max-64gb.png",
        "/cloak/share-card/fit/rtx-4090-24gb.png",
        "/cloak/share-card/fit/iphone-17-pro.png",
        "/cloak/share-card/for/claude-code.png",
        "/cloak/share-card/for/anon-ai.png",
        "/cloak/share-card/for/idle-mac.png",
        "/cloak/share-card/for/bio.png",
        "/cloak/share-card/for/benchmarks.png",
        "/cloak/share-card/stack.png?local=qwen4-35b&cloud=venice,near&agents=claude-code,hermes&work=darkbloom,bio",
        "/cloak/share-card/stack.png?local=<script>alert(1)</script>&cloud=venice"
      ]

      for path <- valid_paths do
        conn = call_get(path, "image/png")
        assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"
        assert get_resp_header(conn, "content-type") == ["image/png"]
        assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
        assert <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, _rest::binary>> = conn.resp_body

        {:ok, img} = Image.new_from_buffer(conn.resp_body)
        assert Image.width(img) == 1200
        assert Image.height(img) == 630
      end

      # ETS cache hit produces identical bytes
      first = call_get("/cloak/share-card/fit/m4-max-64gb.png", "image/png")
      second = call_get("/cloak/share-card/fit/m4-max-64gb.png", "image/png")
      assert second.status == 200
      assert second.resp_body == first.resp_body

      # Platform normalization on ShareCard and ShareFilm
      assert ShareCard.normalize_platform(nil) == "macOS"
      assert ShareCard.normalize_platform("windows") == "Windows"
      assert ShareCard.normalize_platform("linux") == "Linux"
      assert ShareCard.normalize_platform("<script>") == "macOS"

      win_card = call_get("/cloak/share-card/for/claude-code.png?platform=windows", "image/png")
      assert win_card.status == 200
      assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = win_card.resp_body

      # Invalid paths return 404
      for bad_path <- [
            "/cloak/share-card/fit/nonexistent.png",
            "/cloak/share-card/fit/m4-max-64gb.jpg",
            "/cloak/share-card/for/private-funds.png",
            "/cloak/share-card/for/bogus.png"
          ] do
        conn = call_get(bad_path, "image/png")
        assert conn.status == 404, "expected 404 for #{bad_path}, got #{conn.status}"
      end
    end
  end

  describe "ShareFilm (1080x1350 H.264 MP4 via ShareVideo.Canvas) and privacy boundary" do
    test "builds stories and renders crisp 1080x1350 frames for benchmark, uplift, and staking films" do
      for {kind, slug} <- [
            {:benchmark, "apple-m5-pro-64gb"},
            {:uplift, "cloak-shield-4b"},
            {:staking, "public-epochs"}
          ] do
        assert {:ok, story} = ShareFilm.story(kind, slug)
        assert story.kind == kind
        assert story.platform == "macOS"
        film = ShareFilm.prepare(story)

        for idx <- [0, 120, 250] do
          img = ShareFilm.frame(film, idx)
          assert Image.width(img) == 1080
          assert Image.height(img) == 1350
        end
      end

      # Privacy boundary: strictly refuse any private funds / wallet / prompt film kinds
      for forbidden <- ~w(private-funds shielded wallet railgun privacy-pools prompts) do
        assert {:error, :not_found} = ShareFilm.story(forbidden, "default")
      end

      assert {:error, :not_found} = ShareFilm.story(:benchmark, "not-a-machine-slug")
      assert {:error, :not_found} = ShareFilm.story(:uplift, "unknown-uplift")
      assert {:error, :not_found} = ShareFilm.story(:staking, "0xdeadbeef")
    end

    test "renders a real 1080x1350 H.264 MP4 through ShareVideo.Canvas when ffmpeg is present" do
      if System.find_executable("ffmpeg") do
        {:ok, story} = ShareFilm.story(:uplift, "cloak-shield-4b")
        assert {:ok, mp4, metrics} = ShareFilm.render(story)
        assert byte_size(mp4) > 20_000
        assert :binary.match(binary_part(mp4, 0, 32), "ftyp") != :nomatch
        assert metrics.bytes == byte_size(mp4)
      end
    end

    test "ShareFilmController validates slugs, caches MP4s, supports ?download=1, and rejects private kinds" do
      defmodule StubFilmRenderer do
        def render(story) do
          fake_mp4 = <<0, 0, 0, 24, "ftypisom", 0, 0, 2, 0>> <> story.cache_key
          {:ok, fake_mp4, %{ms: 1, bytes: byte_size(fake_mp4)}}
        end
      end

      prev = Application.fetch_env(:regents, :cloak_share_film_renderer)
      Application.put_env(:regents, :cloak_share_film_renderer, StubFilmRenderer)

      try do
        bench_conn = call_get("/cloak/share-film/benchmark/apple-m5-pro-64gb.mp4", "video/mp4")
        assert bench_conn.status == 200
        assert get_resp_header(bench_conn, "content-type") == ["video/mp4"]
        assert get_resp_header(bench_conn, "x-content-type-options") == ["nosniff"]
        assert :binary.match(bench_conn.resp_body, "ftyp") != :nomatch
        assert bench_conn.resp_body =~ "benchmark:apple-m5-pro-64gb:macOS"

        linux_conn =
          call_get(
            "/cloak/share-film/benchmark/apple-m5-pro-64gb.mp4?platform=linux",
            "video/mp4"
          )

        assert linux_conn.status == 200
        assert linux_conn.resp_body =~ "benchmark:apple-m5-pro-64gb:Linux"

        win_conn = call_get("/cloak/share-film/uplift.mp4?platform=windows", "video/mp4")
        assert win_conn.status == 200
        assert win_conn.resp_body =~ "uplift:cloak-shield-4b:Windows"

        # Invalid platform falls back safely to macOS
        fallback_conn =
          call_get("/cloak/share-film/staking.mp4?platform=<script>evil</script>", "video/mp4")

        assert fallback_conn.status == 200
        assert fallback_conn.resp_body =~ "staking:public-epochs:macOS"

        dl_conn = call_get("/cloak/share-film/uplift.mp4?download=1", "video/mp4")
        assert dl_conn.status == 200
        assert [disp] = get_resp_header(dl_conn, "content-disposition")
        assert disp =~ "attachment;"
        assert disp =~ "regents-uplift-cloak-shield-4b.mp4"

        stake_conn = call_get("/cloak/share-film/staking/public-epochs.mp4", "video/mp4")
        assert stake_conn.status == 200
        assert stake_conn.resp_body =~ "staking:public-epochs"

        for bad_film <- [
              "/cloak/share-film/private-funds/vault.mp4",
              "/cloak/share-film/wallet.mp4",
              "/cloak/share-film/benchmark/nonexistent.mp4",
              "/cloak/share-film/uplift/cloak-shield-4b.avi"
            ] do
          bad_conn = call_get(bad_film, "video/mp4")
          assert bad_conn.status == 404, "expected 404 for #{bad_film}, got #{bad_conn.status}"
        end
      after
        case prev do
          {:ok, old} -> Application.put_env(:regents, :cloak_share_film_renderer, old)
          :error -> Application.delete_env(:regents, :cloak_share_film_renderer)
        end
      end
    end
  end

  describe "Quiet share controls on /cloak & sitemap parity" do
    test "/cloak renders quiet UTM-free links to /cloak/fit, /cloak/stack, and all /cloak/for/:slug routes" do
      html = render_component(&CloakLive.page/1, %{})

      assert html =~ ~s(id="cloak-share-bar")
      assert html =~ ~s(href="/cloak/fit")
      assert html =~ ~s(href="/cloak/stack")

      for slug <- ~w(claude-code anon-ai idle-mac bio benchmarks) do
        assert html =~ ~s(href="/cloak/for/#{slug}")
      end

      refute html =~ "utm_"

      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/cloak/fit</loc>"
      assert sitemap =~ "/cloak/stack</loc>"
      assert sitemap =~ "/cloak/for/claude-code</loc>"
    end
  end
end
