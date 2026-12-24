defmodule Regents.GoldenPaths.PublicDistributionCloakReadingE2ETest do
  @moduledoc """
  Seeded-Postgres E2E and live Everystate TLA+ trace conformance suite for
  Golden Path #8 (`public-distribution-cloak-reading`).

  Seeds real PostgreSQL `Regents.Blog.Post` (draft, published, future-dated) and
  `Regents.PaperProDaily.Paper` (today vs future-dated) records and exercises
  real `RegentsWeb.Endpoint.call/2` requests across:
  - Draft and future post/paper isolation (`404` on `/articles/:slug`,
    `/paper-pro-daily/:anchor`, and `/api/v1/reading/*`, while published/today
    serve `200` across HTML, Markdown, and JSON).
  - Content negotiation on `/` and `/docs` with `Vary: accept`, variant-prefixed
    `W/"html-..."` / `W/"md-..."` ETags, zero cross-variant `304`, and matching
    Markdown `304`.
  - Health (`/healthz`, `/api/v1/health`), Cloak (`/cloak`, `/changelog/cloak`
    rendering `Mac 0.7.0 Beta (425)`), and `VisitLog.session/1` reading
    `conn.assigns[:visit]` and `conn.assigns[:product]`.
  - LaunchGate (`503` closed -> `200` open) and real observed Endpoint responses
    verified against `formal/public_distribution/models/PublicContentNegotiation.tla`.
  """

  use ExUnit.Case, async: false

  import Phoenix.ConnTest, only: [assert_error_sent: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.{Blog, PaperProDaily}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.{Endpoint, VisitLog}
  alias RegentsWeb.PaperProDaily.{Feed, Reading}
  alias RegentsWeb.Plugs.LaunchGate

  @moduletag :golden_path

  @sys %SystemActor{}
  @endpoint_opts Endpoint.init([])
  @png <<0x89, "PNG\r\n", 0x1A, "\n", 0, 0, 0, 13, "IHDR", 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0,
         0x90, 0x77, 0x53, 0xDE>>

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    prev_app_surfaces = Application.get_env(:regents, :app_surfaces)
    clear_caches!()

    on_exit(fn ->
      clear_caches!()

      if is_nil(prev_app_surfaces) do
        Application.delete_env(:regents, :app_surfaces)
      else
        Application.put_env(:regents, :app_surfaces, prev_app_surfaces)
      end
    end)

    :ok
  end

  describe "Reading publication boundaries, content negotiation, LaunchGate, and TLA+ conformance" do
    test "draft & future posts/papers return 404, published/today return 200, and content negotiation + LaunchGate conform to PublicContentNegotiation.tla" do
      trace =
        GoldenPathDB.in_rollback(fn ->
          today = Date.utc_today()
          future_date = Date.add(today, 2)
          uniq = System.unique_integer([:positive, :monotonic])

          draft_slug = "gp8-draft-#{uniq}"
          published_slug = "gp8-published-#{uniq}"
          future_slug = "gp8-future-#{uniq}"

          seed_post!(draft_slug, "GP8 Draft Article", today, true)
          seed_post!(published_slug, "GP8 Published Article", today, false)
          seed_post!(future_slug, "GP8 Future Article", future_date, false)

          today_paper =
            seed_paper!(
              today,
              "GP8 Published Paper #{uniq}",
              "https://arxiv.org/abs/2612.#{uniq}1",
              "https://chatgpt.com/share/gp8-today-#{uniq}"
            )

          future_paper =
            seed_paper!(
              future_date,
              "GP8 Future Paper #{uniq}",
              "https://arxiv.org/abs/2612.#{uniq}2",
              "https://chatgpt.com/share/gp8-future-#{uniq}"
            )

          clear_caches!()

          today_anchor = Reading.anchor(today_paper)
          future_anchor = Reading.anchor(future_paper)

          # --- Verify draft & future blog posts return 404 on HTML and API while published returns 200 ---
          for hidden_slug <- [draft_slug, future_slug] do
            {404, hidden_headers, _body} =
              assert_error_sent(404, fn ->
                call_endpoint(:get, "/articles/#{hidden_slug}", [{"accept", "text/html"}])
              end)

            assert vary_has_accept?(hidden_headers)

            api_404 =
              call_endpoint(:get, "/api/v1/reading/articles/#{hidden_slug}", [
                {"accept", "application/json"}
              ])

            assert api_404.status == 404
            assert %{"error" => %{"code" => "not_found"}} = Jason.decode!(api_404.resp_body)
          end

          pub_html = call_endpoint(:get, "/articles/#{published_slug}", [{"accept", "text/html"}])
          assert pub_html.status == 200
          assert pub_html.resp_body =~ "GP8 Published Article"
          assert vary_has_accept?(pub_html.resp_headers)

          pub_md =
            call_endpoint(:get, "/articles/#{published_slug}", [{"accept", "text/markdown"}])

          assert pub_md.status == 200
          assert content_type(pub_md) =~ "text/markdown"
          assert pub_md.resp_body =~ "GP8 Published Article"
          assert vary_has_accept?(pub_md.resp_headers)

          pub_api =
            call_endpoint(:get, "/api/v1/reading/articles/#{published_slug}", [
              {"accept", "application/json"}
            ])

          assert pub_api.status == 200
          assert %{"article" => %{"slug" => ^published_slug}} = Jason.decode!(pub_api.resp_body)

          articles_list =
            call_endpoint(:get, "/api/v1/reading/articles", [{"accept", "application/json"}])

          assert articles_list.status == 200

          listed_slugs =
            Enum.map(Jason.decode!(articles_list.resp_body)["articles"], & &1["slug"])

          assert published_slug in listed_slugs
          refute draft_slug in listed_slugs
          refute future_slug in listed_slugs

          # --- Verify future paper 404 on API and HTML, today paper 200 on HTML, MD, and API ---
          future_api =
            call_endpoint(:get, "/api/v1/reading/papers/#{future_paper.id}", [
              {"accept", "application/json"}
            ])

          assert future_api.status == 404
          assert %{"error" => %{"code" => "not_found"}} = Jason.decode!(future_api.resp_body)

          today_html =
            call_endpoint(:get, "/paper-pro-daily/#{today_anchor}", [{"accept", "text/html"}])

          assert today_html.status == 200
          assert today_html.resp_body =~ "GP8 Published Paper"
          assert vary_has_accept?(today_html.resp_headers)

          today_api =
            call_endpoint(:get, "/api/v1/reading/papers/#{today_paper.id}", [
              {"accept", "application/json"}
            ])

          assert today_api.status == 200
          assert %{"paper" => %{"id" => today_id}} = Jason.decode!(today_api.resp_body)
          assert today_id == today_paper.id

          papers_list =
            call_endpoint(:get, "/api/v1/reading/papers", [{"accept", "application/json"}])

          assert papers_list.status == 200
          listed_paper_ids = Enum.map(Jason.decode!(papers_list.resp_body)["papers"], & &1["id"])
          assert today_paper.id in listed_paper_ids
          refute future_paper.id in listed_paper_ids

          # --- Verify HTML/Markdown ETag & Vary isolation on BOTH `/` and `/docs` ---
          for path <- ["/", "/docs"] do
            html_conn = call_endpoint(:get, path, [{"accept", "text/html"}])
            assert html_conn.status == 200
            assert vary_has_accept?(html_conn.resp_headers)
            html_etag = resp_etag(html_conn)
            assert String.starts_with?(html_etag, ~s(W/"html-))

            md_with_html_etag =
              call_endpoint(:get, path, [
                {"accept", "text/markdown"},
                {"if-none-match", html_etag}
              ])

            assert md_with_html_etag.status == 200
            assert content_type(md_with_html_etag) =~ "text/markdown"
            assert vary_has_accept?(md_with_html_etag.resp_headers)
            md_etag = resp_etag(md_with_html_etag)
            assert String.starts_with?(md_etag, ~s(W/"md-))
            assert md_etag != html_etag

            md_304 =
              call_endpoint(:get, path, [
                {"accept", "text/markdown"},
                {"if-none-match", md_etag}
              ])

            assert md_304.status == 304
            assert md_304.resp_body == ""
            assert vary_has_accept?(md_304.resp_headers)
            assert resp_etag(md_304) == md_etag
          end

          # --- Record real Endpoint observations for PublicContentNegotiation.tla ---
          Application.put_env(:regents, :app_surfaces, false)
          refute LaunchGate.app_surfaces_enabled?()

          steps = [
            %{
              "state" => %{
                "launchGateOpen" => LaunchGate.app_surfaces_enabled?(),
                "utcDay" => 1,
                "respStatus" => 0,
                "crossVariant304" => false,
                "futurePaperVisible" => false,
                "gatedAppServedWhileClosed" => false
              }
            }
          ]

          # Step 1: Closed LaunchGate refuses `/app` with 503 and preserves `Vary: accept`.
          closed_app = call_endpoint(:get, "/app", [{"accept", "text/html"}])
          assert closed_app.status == 503
          assert vary_has_accept?(closed_app.resp_headers)

          steps =
            steps ++
              [
                %{
                  "action" => "ServeGatedApp",
                  "params" => ["html"],
                  "state" => %{
                    "respStatus" => closed_app.status,
                    "respVaryHasAccept" => vary_has_accept?(closed_app.resp_headers),
                    "gatedAppServedWhileClosed" => closed_app.status == 200
                  }
                }
              ]

          # Step 2: Future paper before UTC publication day returns 404 with `Vary: accept`.
          {future_status, future_headers, _future_body} =
            assert_error_sent(404, fn ->
              call_endpoint(:get, "/paper-pro-daily/#{future_anchor}", [{"accept", "text/html"}])
            end)

          assert future_status == 404
          assert vary_has_accept?(future_headers)

          steps =
            steps ++
              [
                %{
                  "action" => "ServePaper",
                  "params" => ["html"],
                  "state" => %{
                    "respStatus" => future_status,
                    "respVariant" => "none",
                    "respVaryHasAccept" => vary_has_accept?(future_headers),
                    "futurePaperVisible" => future_status == 200
                  }
                }
              ]

          # Step 3-5: Real `/docs` HTML -> MD with HTML ETag (200, never 304) -> MD with MD ETag (304).
          docs_html = call_endpoint(:get, "/docs", [{"accept", "text/html"}])
          docs_html_etag = resp_etag(docs_html)
          assert docs_html.status == 200

          docs_md_miss =
            call_endpoint(:get, "/docs", [
              {"accept", "text/markdown"},
              {"if-none-match", docs_html_etag}
            ])

          docs_md_etag = resp_etag(docs_md_miss)
          assert docs_md_miss.status == 200

          docs_md_hit =
            call_endpoint(:get, "/docs", [
              {"accept", "text/markdown"},
              {"if-none-match", docs_md_etag}
            ])

          assert docs_md_hit.status == 304

          steps =
            steps ++
              [
                %{
                  "action" => "ServePublicDoc",
                  "params" => ["html", "none"],
                  "state" => %{
                    "respStatus" => docs_html.status,
                    "respVariant" => observed_variant(docs_html),
                    "respEtagVariant" => etag_variant(docs_html_etag),
                    "respVaryHasAccept" => vary_has_accept?(docs_html.resp_headers)
                  }
                },
                %{
                  "action" => "ServePublicDoc",
                  "params" => ["md", "html"],
                  "state" => %{
                    "respStatus" => docs_md_miss.status,
                    "respVariant" => observed_variant(docs_md_miss),
                    "respEtagVariant" => etag_variant(docs_md_etag),
                    "respVaryHasAccept" => vary_has_accept?(docs_md_miss.resp_headers),
                    "crossVariant304" => docs_md_miss.status == 304
                  }
                },
                %{
                  "action" => "ServePublicDoc",
                  "params" => ["md", "md"],
                  "state" => %{
                    "respStatus" => docs_md_hit.status,
                    "respVariant" => "md",
                    "respEtagVariant" => etag_variant(resp_etag(docs_md_hit)),
                    "respVaryHasAccept" => vary_has_accept?(docs_md_hit.resp_headers),
                    "crossVariant304" => false
                  }
                }
              ]

          # Step 6-7: Advance UTC day to published paper boundary and serve `today_paper` as Markdown (200).
          today_md =
            call_endpoint(:get, "/paper-pro-daily/#{today_anchor}", [
              {"accept", "text/markdown"}
            ])

          assert today_md.status == 200
          assert content_type(today_md) =~ "text/markdown"
          assert today_md.resp_body =~ "GP8 Published Paper"
          assert vary_has_accept?(today_md.resp_headers)

          steps =
            steps ++
              [
                %{"action" => "AdvanceUtcMidnight", "state" => %{"utcDay" => 2}},
                %{
                  "action" => "ServePaper",
                  "params" => ["md"],
                  "state" => %{
                    "respStatus" => today_md.status,
                    "respVariant" => observed_variant(today_md),
                    "respEtagVariant" => etag_variant(resp_etag(today_md)),
                    "respVaryHasAccept" => vary_has_accept?(today_md.resp_headers),
                    "futurePaperVisible" => false
                  }
                }
              ]

          # Step 8-10: Open LaunchGate (`app_surfaces: true`), serve `/app` 200 HTML, then terminal RejectNoOp.
          Application.put_env(:regents, :app_surfaces, true)
          assert LaunchGate.app_surfaces_enabled?()

          open_app = call_endpoint(:get, "/app", [{"accept", "text/html"}])
          assert open_app.status == 200
          assert vary_has_accept?(open_app.resp_headers)
          assert etag_variant(resp_etag(open_app)) == "html"

          steps ++
            [
              %{
                "action" => "ToggleLaunchGate",
                "state" => %{"launchGateOpen" => LaunchGate.app_surfaces_enabled?()}
              },
              %{
                "action" => "ServeGatedApp",
                "params" => ["html"],
                "state" => %{
                  "respStatus" => open_app.status,
                  "respVariant" => observed_variant(open_app),
                  "respEtagVariant" => etag_variant(resp_etag(open_app)),
                  "respVaryHasAccept" => vary_has_accept?(open_app.resp_headers),
                  "gatedAppServedWhileClosed" => false
                }
              },
              %{
                "action" => "RejectNoOp",
                "state" => %{
                  "launchGateOpen" => LaunchGate.app_surfaces_enabled?(),
                  "utcDay" => 2
                }
              }
            ]
        end)

      assert :ok ==
               GoldenPathDB.assert_trace_conforms!("public-distribution-cloak-reading", trace)
    end
  end

  describe "Health endpoints, Cloak distribution pages, and VisitLog.session/1" do
    test "the Cloak release map, download and article are public while the apps are closed" do
      Application.put_env(:regents, :app_surfaces, false)
      page = call_endpoint(:get, "/cloak/releases", [{"accept", "text/html"}])
      assert page.status == 200
      assert vary_has_accept?(page.resp_headers)
      [hero, article] = String.split(page.resp_body, ~s(<article id="cloak-release"), parts: 2)
      assert hero =~ ~s(id="cloak-download")
      assert hero =~ ~s(name="twitter:card" content="summary_large_image")

      assert hero =~
               ~s(name="twitter:image" content="#{Endpoint.url()}/images/share/cloak-releases.jpg")

      assert hero =~
               ~s(property="og:image" content="#{Endpoint.url()}/images/share/cloak-releases.jpg")

      assert hero =~ "https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B"
      assert hero =~ "https://huggingface.co/google/gemma-4-12B-it"
      assert hero =~ "https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B"
      assert article =~ "Your laptop can buy AI in the morning and sell it at lunch"
      assert article =~ ~s(data-copy-url="/cloak/releases.md")
      assert article =~ "Copy Page as Markdown"
      assert article =~ "<video"
      [intro, rest] = String.split(article, "<video", parts: 2)
      [story, _] = String.split(rest, "</article>", parts: 2)
      assert intro =~ "local subagents"
      assert intro =~ "cloud subagents"
      assert story =~ "The next time you ask Astra"
      refute String.downcase(intro <> story) =~ "patchbay"

      md = call_endpoint(:get, "/cloak/releases", [{"accept", "text/markdown"}])
      assert md.status == 200
      assert content_type(md) =~ "text/markdown"
      assert md.resp_body =~ "![Cloak v0.12.0 market map]"
      assert md.resp_body =~ "[Meta](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B)"
      assert md.resp_body =~ "[IMD](https://explorer.imd.fun/)"
      [directory, _story] = String.split(md.resp_body, "\n---\n", parts: 2)

      rows =
        Regex.scan(
          ~r/^- \[([^\]\n]+)\]\((https:\/\/\S+)\)(?: \([^)\n]+\))? — (\S[^\n]+)$/m,
          directory,
          capture: :all_but_first
        )

      assert length(rows) == 82
      assert length(Enum.uniq_by(rows, &hd/1)) == 82
      assert directory =~ "[Nanocode](https://github.com/nanocodexyz/nanocode) (1.0.0)"
      assert directory =~ "[llama.cpp](https://github.com/ggml-org/llama.cpp) (b13595"

      assert directory =~
               "[Meta](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B) (Muse Glimmer 1.5 30B)"

      assert directory =~ "[Antseed](https://antseed.com/docs/local-ai/) (CLI 0.1.286+)"
      assert directory =~ "[Ethereum](https://ethereum.org/what-is-ether/) — "
      assert md.resp_body =~ "The next time you ask Astra"
      refute String.downcase(md.resp_body) =~ "patchbay"
      assert call_endpoint(:get, "/cloak/releases.md").resp_body == md.resp_body
    end

    test "serves /healthz, /api/v1/health, /cloak, and /changelog/cloak with Mac 0.7.0 Beta (425)" do
      healthz = call_endpoint(:get, "/healthz")
      assert healthz.status == 200
      assert healthz.resp_body == "ok"
      assert get_resp_header(healthz, "cache-control") == ["no-store"]

      api_health = call_endpoint(:get, "/api/v1/health", [{"accept", "application/json"}])
      assert api_health.status == 200
      payload = Jason.decode!(api_health.resp_body)
      assert payload["migrations_applied"] == true
      assert is_map(payload["products"])
      assert payload["status"] in ["ok", "degraded"]

      cloak_html = call_endpoint(:get, "/cloak", [{"accept", "text/html"}])
      assert cloak_html.status == 200
      assert cloak_html.resp_body =~ "Regents Cloak"
      assert cloak_html.resp_body =~ "One app for local AI,"
      assert cloak_html.resp_body =~ "confidential AI, and"
      assert cloak_html.resp_body =~ "agent-native P2P."
      assert cloak_html.resp_body =~ "82 integrations for your local agent to thrive"
      assert cloak_html.resp_body =~ "/images/cloak/films/player.js"
      assert cloak_html.resp_body =~ "/images/cloak/intro.mp4"
      assert cloak_html.resp_body =~ "/images/cloak/intro.en.vtt"
      assert vary_has_accept?(cloak_html.resp_headers)

      changelog_html = call_endpoint(:get, "/changelog/cloak", [{"accept", "text/html"}])
      assert changelog_html.status == 200
      assert changelog_html.resp_body =~ "Mac 0.7.0 Beta (425)"
      assert vary_has_accept?(changelog_html.resp_headers)

      changelog_md = call_endpoint(:get, "/changelog/cloak", [{"accept", "text/markdown"}])
      assert changelog_md.status == 200
      assert content_type(changelog_md) =~ "text/markdown"
      assert changelog_md.resp_body =~ "Mac 0.7.0 Beta (425)"
      assert vary_has_accept?(changelog_md.resp_headers)
    end

    test "VisitLog.session/1 reads conn.assigns[:visit] and conn.assigns[:product] and honors Sec-GPC" do
      browser_conn =
        conn(:get, "/cloak")
        |> put_req_header("accept", "text/html")
        |> VisitLog.call(VisitLog.init([]))

      assert is_binary(browser_conn.assigns[:visit])
      assert byte_size(browser_conn.assigns[:visit]) == 22
      assert browser_conn.assigns[:product] == "cloak"
      assert browser_conn.assigns[:gpc] == false

      assert VisitLog.session(browser_conn) == %{
               "visit" => browser_conn.assigns[:visit],
               "product" => "cloak",
               "gpc" => false
             }

      gpc_conn =
        conn(:get, "/cloak")
        |> put_req_header("accept", "text/html")
        |> put_req_header("sec-gpc", "1")
        |> VisitLog.call(VisitLog.init([]))

      assert gpc_conn.assigns[:visit] == nil
      assert gpc_conn.assigns[:product] == "cloak"
      assert gpc_conn.assigns[:gpc] == true

      assert VisitLog.session(gpc_conn) == %{
               "visit" => nil,
               "product" => "cloak",
               "gpc" => true
             }
    end
  end

  defp seed_post!(slug, title, date, draft?) do
    Blog.put_post!(
      %{
        slug: slug,
        title: title,
        description: "Seeded Golden Path 8 summary for #{slug}.",
        date: date,
        author: "Regents",
        author_x: "https://x.com/regents_sh",
        authors: [%{name: "Regents", x: "https://x.com/regents_sh"}],
        markdown: "# #{title}\n\nSeeded body content for #{slug}.",
        draft: draft?,
        cover: @png,
        cover_type: "image/png",
        cover_alt: "Seeded cover"
      },
      actor: @sys
    )
  end

  defp seed_paper!(date, title, arxiv_url, chatgpt_url) do
    PaperProDaily.put_paper!(
      %{
        date: date,
        title: title,
        authors: ["Ada Lovelace", "Alan Turing"],
        arxiv_url: arxiv_url,
        chatgpt_url: chatgpt_url,
        author: "ChatGPT Pro",
        answer: "# #{title}\n\nDetailed seeded research analysis.",
        picture: @png,
        picture_type: "image/png",
        picture_alt: "Seeded paper cover"
      },
      actor: @sys
    )
  end

  defp call_endpoint(method, path, headers \\ []) do
    n = System.unique_integer([:positive, :monotonic])
    ip = {10, rem(div(n, 65_536), 255), rem(div(n, 256), 256), rem(n, 256)}

    conn =
      Enum.reduce(headers, %{conn(method, path) | remote_ip: ip}, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, @endpoint_opts)
  end

  defp vary_has_accept?(headers) do
    headers
    |> Enum.filter(fn {k, _v} -> String.downcase(k) == "vary" end)
    |> Enum.flat_map(fn {_k, v} -> String.split(v, ",") end)
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.any?(&(&1 == "accept" or &1 == "*"))
  end

  defp content_type(conn), do: conn |> get_resp_header("content-type") |> List.first("")

  defp resp_etag(conn), do: conn |> get_resp_header("etag") |> List.first("")

  defp observed_variant(conn) do
    case content_type(conn) do
      "text/markdown" <> _ -> "md"
      "text/html" <> _ -> "html"
      _ -> "none"
    end
  end

  defp etag_variant(etag) do
    cond do
      String.starts_with?(etag, ~s(W/"html-)) -> "html"
      String.starts_with?(etag, ~s(W/"md-)) -> "md"
      etag == "" -> "none"
      true -> "shared"
    end
  end

  defp clear_caches! do
    if Process.whereis(Feed), do: Feed.delete_all!()

    if Process.whereis(:regents_public_read_cache) do
      Cachex.clear(:regents_public_read_cache)
    end

    :ok
  end
end
