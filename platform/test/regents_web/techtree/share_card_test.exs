defmodule RegentsWeb.Techtree.ShareCardTest do
  use ExUnit.Case, async: false

  alias Regents.Techtree.{Experiments, Network.Assessment, Train.Comparisons}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.ShareCard.{Film, Poster, Story}
  alias RegentsWeb.Techtree.ShareMedia

  setup_all do
    GoldenPathDB.ensure_started!()

    if is_nil(Process.whereis(ShareMedia)) do
      {:ok, _pid} = ShareMedia.start_link()
    end

    :ok
  end

  @improved_exp_id "c5-exp2-cloak-shield-4b"
  @verified_exp_id "c7-cloak-pi-admission-solpi-z3"
  @mixed_exp_id "c12-qwen4-envs-httpx-and-fastapi"

  @improved_train_slug "dependabot-nemotron-3-nano-4b"
  @inconclusive_train_slug "react-best-practices-nemotron-3-nano-4b"

  describe "Story gating for successful Techtree outputs" do
    test "builds stories for improved and verified experiments and rejects mixed ones" do
      experiments = Experiments.list()

      improved = Enum.find(experiments, &(&1.id == @improved_exp_id))
      verified = Enum.find(experiments, &(&1.id == @verified_exp_id))
      mixed = Enum.find(experiments, &(&1.id == @mixed_exp_id))

      assert {:ok, story} = Story.from_experiment(improved)
      assert story.kind == :experiment
      assert story.chart_kind == :bars
      assert length(story.arms) in 2..4
      assert story.share_path == "/techtree/share/experiment/#{@improved_exp_id}"
      assert story.post_text =~ story.share_path
      assert story.private_link? == false

      assert {:ok, v_story} = Story.from_experiment(verified)
      assert v_story.verdict == :verified

      assert :error == Story.from_experiment(mixed)
      assert :error == Story.fetch_public("experiment", @mixed_exp_id)
    end

    test "builds stories for improved Skill comparisons and rejects inconclusive ones" do
      {:ok, improved} = Comparisons.fetch(@improved_train_slug)
      {:ok, inconclusive} = Comparisons.fetch(@inconclusive_train_slug)

      assert {:ok, story} = Story.from_comparison(improved)
      assert story.kind == :train
      assert length(story.arms) == 2
      assert story.delta_pill =~ "+"
      assert story.share_path == "/techtree/share/train/#{@improved_train_slug}"

      assert :error == Story.from_comparison(inconclusive)
      assert :error == Story.fetch_public("train", @inconclusive_train_slug)
    end

    test "builds stories for improved non-withdrawn Results using verified Climb name only" do
      entry = sample_result_entry(withdrawn_at: nil, reason: :cleared_rule, wins: 8, losses: 1)

      assert {:ok, story} = Story.from_result(entry)
      assert story.kind == :result
      assert story.chart_kind == :result_tasks
      assert story.title == "Verified Climb Benchmark"
      refute story.title =~ "Unverified Publisher Label"
      assert story.result_chart.wins == 8
      assert story.result_chart.losses == 1
      assert story.kpi_top == {"Mean lift", "+0.25"}

      withdrawn =
        sample_result_entry(
          withdrawn_at: DateTime.utc_now(),
          reason: :cleared_rule,
          wins: 8,
          losses: 1
        )

      assert :error == Story.from_result(withdrawn)

      inconclusive =
        sample_result_entry(withdrawn_at: nil, reason: :unchanged, wins: 0, losses: 0)

      assert :error == Story.from_result(inconclusive)
    end

    test "builds stories and signed share tokens only for successful standing Projects" do
      project = sample_project(:improved)
      assert {:ok, story} = Story.from_project(project, owner_media: true)
      assert story.kind == :project
      assert story.private_link? == true
      assert story.share_path =~ "/techtree/share/p/"
      assert story.video_path == "/techtree/account/projects/#{project.id}/share.mp4"
      assert story.gif_path == "/techtree/account/projects/#{project.id}/share.gif"
      assert story.pass_bar == 80.0

      assert :error == Story.from_project(sample_project(:not_improved))
      assert :error == Story.from_project(sample_project(:inconclusive))
      assert :error == Story.from_project(Map.put(project, :withdrawn_at, DateTime.utc_now()))
      assert :error == Story.fetch_project_by_token("tampered-token")
    end
  end

  describe "Poster PNG and Film MP4/GIF rendering" do
    test "renders 1200x630 PNG poster, 1080x1350 H.264 MP4, and 480x600 animated GIF" do
      {:ok, story} = Story.fetch_public("experiment", @improved_exp_id)

      png = Poster.png(story)
      assert <<137, 80, 78, 71, 13, 10, 26, 10, _::binary>> = png
      {:ok, img} = Vix.Vips.Image.new_from_buffer(png)
      assert Vix.Vips.Image.width(img) == 1200
      assert Vix.Vips.Image.height(img) == 630

      assert {:ok, %{mp4: mp4, gif: gif, metrics: metrics}} = Film.render_both(story)
      assert byte_size(mp4) > 50_000
      assert :binary.match(binary_part(mp4, 0, 32), "ftyp") != :nomatch
      assert <<"GIF89a", _::binary>> = gif
      assert byte_size(gif) > 20_000
      assert metrics.mp4_bytes == byte_size(mp4)
      assert metrics.gif_bytes == byte_size(gif)
    end
  end

  describe "HTTP share links, player embed, downloads, and LiveView surfaces" do
    test "serves special social share link with OG video + X player tags and downloadable MP4/GIF" do
      ShareMedia.clear()

      conn =
        %{
          Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}")
          | remote_ip: {10, 249, 1, 1}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      html = conn.resp_body
      assert html =~ ~s(property="og:type" content="video.other")
      assert html =~ ~s(property="og:video")
      assert html =~ ~s(name="twitter:card" content="player")
      assert html =~ ~s(name="twitter:player")
      assert html =~ ~s(name="twitter:player:stream")
      assert html =~ "/techtree/share/experiment/#{@improved_exp_id}/share.mp4?download=1"
      assert html =~ "/techtree/share/experiment/#{@improved_exp_id}/share.gif?download=1"

      player_conn =
        %{
          Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/player")
          | remote_ip: {10, 249, 1, 2}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert player_conn.status == 200
      assert player_conn.resp_body =~ "<video"
      [csp] = Plug.Conn.get_resp_header(player_conn, "content-security-policy")
      assert csp =~ "https://x.com"
      assert csp =~ "https://twitter.com"
      assert Plug.Conn.get_resp_header(player_conn, "x-frame-options") == []

      png_conn =
        %{
          Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/share.png")
          | remote_ip: {10, 249, 1, 3}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert png_conn.status == 200
      assert <<137, 80, 78, 71, _::binary>> = png_conn.resp_body

      mp4_conn =
        %{
          Plug.Test.conn(
            :get,
            "/techtree/share/experiment/#{@improved_exp_id}/share.mp4?download=1"
          )
          | remote_ip: {10, 249, 1, 4}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert mp4_conn.status == 200
      [disp] = Plug.Conn.get_resp_header(mp4_conn, "content-disposition")
      assert disp =~ "attachment;"
      assert disp =~ ".mp4"
      assert :binary.match(binary_part(mp4_conn.resp_body, 0, 32), "ftyp") != :nomatch

      gif_conn =
        %{
          Plug.Test.conn(
            :get,
            "/techtree/share/experiment/#{@improved_exp_id}/share.gif?download=1"
          )
          | remote_ip: {10, 249, 1, 5}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert gif_conn.status == 200
      [gif_disp] = Plug.Conn.get_resp_header(gif_conn, "content-disposition")
      assert gif_disp =~ "attachment;"
      assert gif_disp =~ ".gif"
      assert <<"GIF89a", _::binary>> = gif_conn.resp_body
    end

    test "renders HTML share page and player cleanly when Accept is text/markdown, application/json, or ?_format=md" do
      cases = [
        {"/techtree/share/experiment/#{@improved_exp_id}", "text/markdown", 11},
        {"/techtree/share/experiment/#{@improved_exp_id}", "application/json", 12},
        {"/techtree/share/experiment/#{@improved_exp_id}?_format=md", nil, 13},
        {"/techtree/share/experiment/#{@improved_exp_id}/player", "text/markdown", 14},
        {"/techtree/share/experiment/#{@improved_exp_id}/player?_format=md", nil, 15}
      ]

      for {path, accept, octet} <- cases do
        conn = %{Plug.Test.conn(:get, path) | remote_ip: {10, 249, 1, octet}}
        conn = if accept, do: Plug.Conn.put_req_header(conn, "accept", accept), else: conn
        resp = Endpoint.call(conn, Endpoint.init([]))

        assert resp.status == 200
        [content_type] = Plug.Conn.get_resp_header(resp, "content-type")
        assert content_type =~ "text/html"
      end
    end

    test "returns 404 for non-successful outputs and tampered project tokens" do
      for path <- [
            "/techtree/share/experiment/#{@mixed_exp_id}",
            "/techtree/share/train/#{@inconclusive_train_slug}",
            "/techtree/share/p/not-a-valid-token"
          ] do
        assert_raise RegentsWeb.NotFoundError, fn ->
          %{
            Plug.Test.conn(:get, path)
            | remote_ip: {10, 249, 2, rem(System.unique_integer([:positive]), 250) + 1}
          }
          |> Endpoint.call(Endpoint.init([]))
        end
      end
    end

    test "wires ShareDialog onto /techtree/results and /techtree/train only for successful outputs" do
      results_conn =
        %{Plug.Test.conn(:get, "/techtree/results") | remote_ip: {10, 249, 3, 1}}
        |> Endpoint.call(Endpoint.init([]))

      assert results_conn.status == 200
      assert results_conn.resp_body =~ "share-experiment-#{@improved_exp_id}-open"
      assert results_conn.resp_body =~ "share-experiment-#{@verified_exp_id}-open"
      refute results_conn.resp_body =~ "share-experiment-#{@mixed_exp_id}-open"

      train_ok =
        %{
          Plug.Test.conn(:get, "/techtree/train/#{@improved_train_slug}")
          | remote_ip: {10, 249, 3, 2}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert train_ok.status == 200
      assert train_ok.resp_body =~ "share-train-#{@improved_train_slug}-open"
      assert train_ok.resp_body =~ "/techtree/share/train/#{@improved_train_slug}/share.png"

      train_inc =
        %{
          Plug.Test.conn(:get, "/techtree/train/#{@inconclusive_train_slug}")
          | remote_ip: {10, 249, 3, 3}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert train_inc.status == 200
      refute train_inc.resp_body =~ "share-train-#{@inconclusive_train_slug}-open"
    end

    test "R08: returns stable render_failed JSON without crashing when media render fails with a tuple reason" do
      defmodule TupleFailingShareRenderer do
        def render_both(_story), do: {:error, {:ffmpeg_failed, 1, "boom"}}
      end

      prev = Application.fetch_env(:regents, :share_media_renderer)
      Application.put_env(:regents, :share_media_renderer, TupleFailingShareRenderer)
      ShareMedia.clear()

      try do
        conn =
          %{
            Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/share.mp4")
            | remote_ip: {10, 249, 4, 1}
          }
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 500
        assert Plug.Conn.get_resp_header(conn, "cache-control") == ["no-store"]
        body = Jason.decode!(conn.resp_body)
        assert body["error"] == "render_failed"
        assert is_binary(body["message"])
      after
        ShareMedia.clear()

        case prev do
          {:ok, old} -> Application.put_env(:regents, :share_media_renderer, old)
          :error -> Application.delete_env(:regents, :share_media_renderer)
        end
      end
    end

    test "blocks non-social crawlers on uncached share media without rendering and enforces per-IP uncached rate cap" do
      defmodule StubShareRenderer do
        def render_both(_story) do
          {:ok, %{mp4: "0000ftypmp42stub", gif: "GIF89astub", metrics: %{ms: 1}}}
        end
      end

      prev = Application.fetch_env(:regents, :share_media_renderer)
      Application.put_env(:regents, :share_media_renderer, StubShareRenderer)
      ShareMedia.clear()

      try do
        bot_conn =
          %{
            Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/share.gif")
            | remote_ip: {10, 249, 5, 1}
          }
          |> Plug.Conn.put_req_header("user-agent", "Mozilla/5.0 (compatible; Bytespider)")
          |> Endpoint.call(Endpoint.init([]))

        assert bot_conn.status == 403
        assert Jason.decode!(bot_conn.resp_body)["error"] == "robots_disallowed"

        social_conn =
          %{
            Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/share.mp4")
            | remote_ip: {10, 249, 5, 2}
          }
          |> Plug.Conn.put_req_header("user-agent", "Twitterbot/1.0")
          |> Endpoint.call(Endpoint.init([]))

        assert social_conn.status == 200

        # Once cached, serving bytes is free even for crawlers.
        cached_bot =
          %{
            Plug.Test.conn(:get, "/techtree/share/experiment/#{@improved_exp_id}/share.gif")
            | remote_ip: {10, 249, 5, 1}
          }
          |> Plug.Conn.put_req_header("user-agent", "Googlebot/2.1")
          |> Endpoint.call(Endpoint.init([]))

        assert cached_bot.status == 200

        # Exhaust the 4-uncached-render budget per IP across distinct keys, then verify HTTP 429.
        ShareMedia.clear()
        ip = {10, 249, 5, 10}

        ip_key = RegentsWeb.ClientAddress.tag(%{Plug.Test.conn(:get, "/") | remote_ip: ip})

        for n <- 1..4 do
          assert {:ok, _} =
                   ShareMedia.fetch(%{cache_key: "rl-#{n}", kind: :experiment}, :mp4,
                     client_key: ip_key
                   )
        end

        assert {:error, :rate_limited} =
                 ShareMedia.fetch(%{cache_key: "rl-5", kind: :experiment}, :mp4,
                   client_key: ip_key
                 )

        limited_conn =
          %{
            Plug.Test.conn(:get, "/techtree/share/experiment/#{@verified_exp_id}/share.mp4")
            | remote_ip: ip
          }
          |> Endpoint.call(Endpoint.init([]))

        assert limited_conn.status == 429
        assert Plug.Conn.get_resp_header(limited_conn, "retry-after") == ["60"]
        assert Jason.decode!(limited_conn.resp_body)["error"] == "render_rate_limited"

        # Polling an in-flight async render (both mp4 and gif) from the same IP must
        # never burn extra rate quota or return HTTP 429 while the render is active.
        ShareMedia.clear()
        poll_ip = {10, 249, 5, 42}
        parent = self()

        defmodule SlowStubRenderer do
          def render_both(_story) do
            send(Process.whereis(:share_card_slow_test_owner), {:render_started, self()})

            receive do
              :release_render ->
                {:ok, %{mp4: "slow-mp4", gif: "slow-gif", metrics: %{duration_ms: 10}}}
            after
              5_000 -> {:error, :timeout}
            end
          end
        end

        Process.register(parent, :share_card_slow_test_owner)
        Application.put_env(:regents, :share_media_renderer, SlowStubRenderer)

        try do
          first_mp4 =
            %{
              Plug.Test.conn(
                :get,
                "/techtree/share/experiment/#{@improved_exp_id}/share.mp4?async=1"
              )
              | remote_ip: poll_ip
            }
            |> Endpoint.call(Endpoint.init([]))

          assert first_mp4.status == 202

          assert_receive {:render_started, worker_pid}, 2_000

          for _round <- 1..6 do
            mp4_poll =
              %{
                Plug.Test.conn(
                  :get,
                  "/techtree/share/experiment/#{@improved_exp_id}/share.mp4?async=1"
                )
                | remote_ip: poll_ip
              }
              |> Endpoint.call(Endpoint.init([]))

            gif_poll =
              %{
                Plug.Test.conn(
                  :get,
                  "/techtree/share/experiment/#{@improved_exp_id}/share.gif?async=1"
                )
                | remote_ip: poll_ip
              }
              |> Endpoint.call(Endpoint.init([]))

            assert mp4_poll.status == 202
            assert gif_poll.status == 202
          end

          send(worker_pid, :release_render)

          # Wait briefly for render_done to populate ETS, then verify both hit 200
          Enum.reduce_while(1..20, nil, fn _, _ ->
            c =
              %{
                Plug.Test.conn(
                  :get,
                  "/techtree/share/experiment/#{@improved_exp_id}/share.mp4?async=1"
                )
                | remote_ip: poll_ip
              }
              |> Endpoint.call(Endpoint.init([]))

            if c.status == 200 do
              {:halt, assert(c.resp_body == "slow-mp4")}
            else
              Process.sleep(15)
              {:cont, nil}
            end
          end)

          gif_done =
            %{
              Plug.Test.conn(
                :get,
                "/techtree/share/experiment/#{@improved_exp_id}/share.gif?async=1"
              )
              | remote_ip: poll_ip
            }
            |> Endpoint.call(Endpoint.init([]))

          assert gif_done.status == 200
          assert gif_done.resp_body == "slow-gif"
        after
          if Process.whereis(:share_card_slow_test_owner) == parent do
            Process.unregister(:share_card_slow_test_owner)
          end
        end
      after
        ShareMedia.clear()

        case prev do
          {:ok, old} -> Application.put_env(:regents, :share_media_renderer, old)
          :error -> Application.delete_env(:regents, :share_media_renderer)
        end
      end
    end
  end

  defp sample_result_entry(opts) do
    wins = Keyword.fetch!(opts, :wins)
    losses = Keyword.fetch!(opts, :losses)
    ties = 10 - wins - losses

    deltas =
      for i <- 1..10 do
        {b, c} =
          cond do
            i <= wins -> {0.5, 0.8}
            i <= wins + losses -> {0.7, 0.4}
            true -> {0.6, 0.6}
          end

        %{
          "task_hash" => "sha256:#{String.duplicate(Integer.to_string(rem(i, 10)), 64)}",
          "baseline_reward" => b,
          "candidate_reward" => c
        }
      end

    %{
      bundle_digest: "sha256:" <> String.duplicate("a", 64),
      accepted_at: ~U[2026-12-08 12:00:00Z],
      withdrawn_at: Keyword.fetch!(opts, :withdrawn_at),
      campaign_name: "Verified Climb Benchmark",
      skill_name: "Unverified Publisher Label",
      climb_reference: "demo@1",
      subject_harness: "hermes-agent",
      subject_harness_version: "0.4.0",
      subject_model: "qwen3-4b",
      baseline_mean: 0.50,
      candidate_mean: 0.75,
      absolute_delta: 0.25,
      wins: wins,
      ties: ties,
      losses: losses,
      task_count: 10,
      task_deltas: deltas,
      assessment: %Assessment{
        reason: Keyword.fetch!(opts, :reason),
        baseline_total: Decimal.new("5.0"),
        candidate_total: Decimal.new("7.5"),
        task_count: 10,
        minimum: Decimal.new("0.1"),
        wins: wins,
        losses: losses,
        ties: ties,
        model_build_unproven: false,
        rerun_of: nil,
        skill_changes: []
      }
    }
  end

  defp sample_project(verdict) do
    %{
      id: "11111111-2222-3333-4444-555555555555",
      title: "Support Triage Skill Uplift",
      line: :skills,
      verdict: verdict,
      withdrawn_at: nil,
      delivered_at: ~U[2026-12-08 12:00:00Z],
      package_sha256: String.duplicate("9", 64),
      manifest: %{
        "schema" => "uplift-package/1",
        "line" => "skills",
        "summary" => %{
          "original" => %{"solved" => 40, "attempts" => 100},
          "selected" => %{"candidate" => "skillopt", "solved" => 88, "attempts" => 100},
          "difference" => 48,
          "p_value" => 0.0001,
          "pass_bar" => 0.8,
          "pass_bar_met" => true,
          "regressions" => 0
        }
      }
    }
  end
end
