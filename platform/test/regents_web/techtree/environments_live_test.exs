defmodule RegentsWeb.Techtree.EnvironmentsLiveTest do
  use ExUnit.Case, async: true

  alias RegentsWeb.{Endpoint, PublicDocuments}
  alias RegentsWeb.Techtree.{EnvironmentsLive, FrontierExchange, HomeLive, Layouts}

  describe "FrontierExchange compiled catalog and discovery registration" do
    test "exposes verified COGS-free catalog, SHA-256 digest, and category filters" do
      catalog = FrontierExchange.catalog()
      assert catalog["schema"] == "techtree.frontier_exchange.v1"
      assert byte_size(FrontierExchange.sha256()) == 64

      all_packs = FrontierExchange.packs("all")
      assert length(all_packs) >= 3
      assert length(FrontierExchange.packs("frontier_self_play")) >= 1
      assert length(FrontierExchange.packs("trace_refinery")) >= 1
      assert length(FrontierExchange.packs("harness_uplift")) >= 1

      raw_json = FrontierExchange.json_binary()
      refute raw_json =~ "compute_units_used"
      refute raw_json =~ "spent_usd"
      refute raw_json =~ "cost_cents"

      md = FrontierExchange.markdown()
      assert md =~ "# Techtree Frontier RL Environment Exchange"
      assert md =~ "Frontier ZPD Self-Play"
      assert md =~ "Privacy-Preserving Trace Refinery"
      assert md =~ "4-Layer Harness Uplift"
    end

    test "registers description, sitemap, and llms.txt discovery links" do
      assert Layouts.description("/techtree/environments") =~ "Frontier RL Environment Exchange"
      assert PublicDocuments.sitemap() =~ "/techtree/environments</loc>"

      llms = RegentsWeb.Techtree.PublicDocuments.llms("https://regents.sh")
      assert llms =~ "https://regents.sh/techtree/environments"
      assert llms =~ "https://regents.sh/techtree/environments.json"
      assert llms =~ "https://regents.sh/techtree/environments.md"
    end
  end

  describe "Prominent Frontier Environment Exchange CTAs on /techtree and /techtree/app" do
    test "GET /techtree renders CTA button to /techtree/environments" do
      conn = Plug.Test.conn(:get, "/techtree") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-exchange-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/environments"]
      assert Floki.text(cta) =~ "Frontier Environment Exchange"
    end

    test "GET /techtree/app renders CTA button to /techtree/environments" do
      conn = Plug.Test.conn(:get, "/techtree/app") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-app-exchange-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/environments"]
      assert Floki.text(cta) =~ "Frontier Environment Exchange"
      assert HomeLive.markdown() =~ "[Frontier Environment Exchange](/techtree/environments)"
    end
  end

  describe "GET /techtree/environments, Markdown negotiation, and raw artifact endpoints" do
    test "GET /techtree/environments renders two-sided exchange cards, telemetry strip, and pack ledger" do
      conn = Plug.Test.conn(:get, "/techtree/environments") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      assert Floki.find(doc, "#exchange-opening h1") |> Floki.text() =~
               "Frontier RL Environment Exchange"

      assert [_] = Floki.find(doc, "#exchange-side-diffusion")
      assert [_] = Floki.find(doc, "#exchange-side-training")
      assert [_] = Floki.find(doc, "#exchange-download-json")
      assert [_] = Floki.find(doc, "#exchange-copy-json")
      assert [_] = Floki.find(doc, "#exchange-copy-markdown")
      assert Floki.find(doc, "#exchange-packs-table tbody tr") |> length() >= 3
    end

    test "GET /techtree/environments?category=frontier_self_play filters packs cleanly" do
      conn =
        Plug.Test.conn(:get, "/techtree/environments?category=frontier_self_play")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)
      rows = Floki.find(doc, "#exchange-packs-table tbody tr")
      assert length(rows) == 2
      assert Floki.text(rows) =~ "Opus 5.5 Transitive Policy-Interval DAG"
      assert Floki.text(rows) =~ "Frontier ZPD Self-Play"
    end

    test "GET /techtree/environments with Accept: text/markdown returns Markdown edition" do
      conn =
        Plug.Test.conn(:get, "/techtree/environments")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~ "text/markdown"
      assert conn.resp_body =~ EnvironmentsLive.markdown()
    end

    test "GET /techtree/environments.json and /techtree/environments.md serve exact downloadable artifacts" do
      json_conn =
        Plug.Test.conn(:get, "/techtree/environments.json?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert json_conn.status == 200
      assert Plug.Conn.get_resp_header(json_conn, "content-type") |> List.first() =~ "application/json"
      assert Plug.Conn.get_resp_header(json_conn, "content-disposition") |> List.first() =~ "attachment"
      assert {:ok, decoded} = Jason.decode(json_conn.resp_body)
      assert decoded["schema"] == "techtree.frontier_exchange.v1"

      md_conn =
        Plug.Test.conn(:get, "/techtree/environments.md")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
      assert md_conn.resp_body =~ "# Techtree Frontier RL Environment Exchange"
    end
  end
end
