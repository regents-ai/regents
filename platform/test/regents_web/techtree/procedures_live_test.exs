defmodule RegentsWeb.Techtree.ProceduresLiveTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias RegentsWeb.{ContentSecurityPolicy, Endpoint, PublicDocuments}
  alias RegentsWeb.Plugs.ProceduresCsp
  alias RegentsWeb.Techtree.{HomeLive, Layouts, ProceduresLive, ProceduresPaper}

  describe "ProceduresPaper compiled artifacts and discovery registration" do
    test "exposes verified 9-page PDF, canonical LaTeX source, and full Markdown edition" do
      meta = ProceduresPaper.metadata()

      assert meta.pages == 9
      assert meta.pdf_bytes > 50_000
      assert byte_size(meta.pdf_sha256) == 64
      assert String.starts_with?(ProceduresPaper.pdf_binary(), "%PDF-")
      assert ProceduresPaper.latex() =~ "\\documentclass"
      assert ProceduresPaper.latex() =~ "Coupled Skill + Environment Uplift"
      assert ProceduresPaper.latex() =~ "Vercel Racing League"
      assert ProceduresPaper.latex() =~ "1.742528"

      assert ProceduresPaper.markdown() =~
               "# Techtree + Uplift Factory: Co-Evolving Agent Skills and Evaluation Environments"

      assert ProceduresPaper.markdown() =~ "Coupled Skill + Environment Uplift"
      assert ProceduresPaper.markdown() =~ "`GEPA` Pareto"
      assert ProceduresPaper.markdown() =~ "`Skill2Env`"
      assert ProceduresPaper.markdown() =~ "92.5–100.0%"
      assert ProceduresPaper.markdown() =~ "81.04%"
      assert ProceduresPaper.markdown() =~ "Vercel Racing League (VRC"
      assert ProceduresPaper.markdown() =~ "Yukon `mlx.fast`"
      assert ProceduresPaper.markdown() =~ "33 byte-distinct texts"
      assert ProceduresPaper.rendered_html() =~ "<h2 id=\"blog-section-"
      assert ProceduresPaper.rendered_html() =~ ~s(<table class="results-ledger">)
    end

    test "registers description, sitemap, and llms.txt discovery links" do
      assert Layouts.description("/techtree/procedures") =~ "whitepaper"

      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/techtree/procedures</loc>"

      llms = RegentsWeb.Techtree.PublicDocuments.llms("https://regents.sh")
      assert llms =~ "https://regents.sh/techtree/procedures"
      assert llms =~ "https://regents.sh/techtree/procedures.pdf"
      assert llms =~ "https://regents.sh/techtree/procedures.md"
      assert llms =~ "https://regents.sh/techtree/procedures.tex"
    end

    test "procedures CSP permits same-origin PDF framing while keeping default-src none" do
      csp = ContentSecurityPolicy.procedures()
      assert csp =~ "default-src 'none'"
      assert csp =~ ~r/frame-src[^;]*'self'/
      assert csp =~ "object-src 'self'"
    end
  end

  describe "Prominent Experimental Procedures Paper CTAs on /techtree and /techtree/app" do
    test "GET /techtree renders a prominent Experimental Procedures Paper button to /techtree/procedures" do
      conn =
        Plug.Test.conn(:get, "/techtree")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-procedures-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/procedures"]
      assert Floki.text(cta) =~ "Experimental Procedures Paper"
    end

    test "GET /techtree/app renders a prominent Experimental Procedures Paper button to /techtree/procedures" do
      conn =
        Plug.Test.conn(:get, "/techtree/app")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-app-procedures-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/procedures"]
      assert Floki.text(cta) =~ "Experimental Procedures Paper"
      assert HomeLive.markdown() =~ "[Experimental Procedures Paper](/techtree/procedures)"
    end
  end

  describe "GET /techtree/procedures page, Markdown negotiation, and raw artifact endpoints" do
    test "GET /techtree/procedures renders inline PDF viewer, Download PDF, Copy as Markdown, and Copy as LaTeX" do
      conn =
        Plug.Test.conn(:get, "/techtree/procedures")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      csp = Plug.Conn.get_resp_header(conn, "content-security-policy") |> List.first()
      assert csp =~ ~r/frame-src[^;]*'self'/

      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      assert Floki.find(doc, "#procedures-opening h1") |> Floki.text() =~
               "Experimental Procedures Paper"

      download_btn = Floki.find(doc, "#procedures-download-pdf")
      assert Floki.attribute(download_btn, "href") == ["/techtree/procedures.pdf?download=1"]

      open_btn = Floki.find(doc, "#procedures-open-pdf")
      assert Floki.attribute(open_btn, "href") == ["/techtree/procedures.pdf"]

      copy_md = Floki.find(doc, "#procedures-copy-markdown")
      assert Floki.attribute(copy_md, "data-copy-url") == ["/techtree/procedures.md"]
      assert Floki.text(copy_md) =~ "Copy as Markdown"

      copy_tex = Floki.find(doc, "#procedures-copy-latex")
      assert Floki.attribute(copy_tex, "data-copy-url") == ["/techtree/procedures.tex"]
      assert Floki.text(copy_tex) =~ "Copy as LaTeX"

      iframe = Floki.find(doc, "iframe#procedures-pdf-frame")
      assert [_] = iframe
      assert Floki.attribute(iframe, "src") == ["/techtree/procedures.pdf#view=FitH"]
    end

    test "supports ?view=markdown and ?view=latex query views and LiveView select_view events" do
      md_conn =
        Plug.Test.conn(:get, "/techtree/procedures?view=markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert {:ok, md_doc} = Floki.parse_document(md_conn.resp_body)
      assert Floki.find(md_doc, "#procedures-markdown-article") != []
      assert Floki.text(md_doc) =~ "Six-Pillar Evaluation & Adoption Standard"

      tex_conn =
        Plug.Test.conn(:get, "/techtree/procedures?view=latex")
        |> Endpoint.call(Endpoint.init([]))

      assert tex_conn.status == 200
      assert {:ok, tex_doc} = Floki.parse_document(tex_conn.resp_body)
      assert Floki.find(tex_doc, "#procedures-latex-source") != []
      assert Floki.text(tex_doc) =~ "\\documentclass"

      {:ok, socket} = ProceduresLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
      assert socket.assigns.view == "pdf"

      {:noreply, md_socket} = ProceduresLive.handle_params(%{"view" => "markdown"}, "", socket)
      assert md_socket.assigns.view == "markdown"

      {:noreply, tex_socket} =
        ProceduresLive.handle_event("select_view", %{"view" => "latex"}, md_socket)

      assert tex_socket.redirected ==
               {:live, :patch, %{kind: :push, to: "/techtree/procedures?view=latex"}}

      {:noreply, pdf_socket} =
        ProceduresLive.handle_event("select_view", %{"view" => "pdf"}, md_socket)

      assert pdf_socket.redirected == {:live, :patch, %{kind: :push, to: "/techtree/procedures"}}

      rendered =
        md_socket.assigns
        |> Map.put(:current_path, "/techtree/procedures")
        |> ProceduresLive.render()
        |> rendered_to_string()

      assert rendered =~ "procedures-markdown-article"
    end

    test "GET /techtree/procedures with Accept: text/markdown returns the complete paper Markdown" do
      conn =
        Plug.Test.conn(:get, "/techtree/procedures")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~ "text/markdown"

      assert conn.resp_body =~
               "# Techtree + Uplift Factory: Co-Evolving Agent Skills and Evaluation Environments"

      assert conn.resp_body =~ "Coupled Skill + Environment Uplift"
      assert conn.resp_body =~ "Vercel Racing League (VRC"
      assert conn.resp_body =~ "Every Techtree page answers as Markdown"
    end

    test "GET /techtree/procedures.pdf serves inline PDF frameable by same origin and attachment on ?download=1" do
      conn =
        Plug.Test.conn(:get, "/techtree/procedures.pdf")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert Plug.Conn.get_resp_header(conn, "content-type") == ["application/pdf"]
      assert Plug.Conn.get_resp_header(conn, "x-frame-options") == ["SAMEORIGIN"]

      assert Plug.Conn.get_resp_header(conn, "content-security-policy") == [
               "default-src 'none'; frame-ancestors 'self'"
             ]

      assert Plug.Conn.get_resp_header(conn, "content-disposition") |> List.first() =~ "inline;"
      assert String.starts_with?(conn.resp_body, "%PDF-")

      dl_conn =
        Plug.Test.conn(:get, "/techtree/procedures.pdf?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert dl_conn.status == 200

      assert Plug.Conn.get_resp_header(dl_conn, "content-disposition") |> List.first() =~
               "attachment;"
    end

    test "GET /techtree/procedures.tex and /techtree/procedures.md serve canonical sources and support ?download=1" do
      tex_conn =
        Plug.Test.conn(:get, "/techtree/procedures.tex")
        |> Endpoint.call(Endpoint.init([]))

      assert tex_conn.status == 200
      assert Plug.Conn.get_resp_header(tex_conn, "content-type") |> List.first() =~ "text/plain"
      assert tex_conn.resp_body == ProceduresPaper.latex()

      tex_dl =
        Plug.Test.conn(:get, "/techtree/procedures.tex?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert Plug.Conn.get_resp_header(tex_dl, "content-disposition") |> List.first() =~
               "attachment; filename=\"techtree-experimental-procedures-paper.tex\""

      md_conn =
        Plug.Test.conn(:get, "/techtree/procedures.md")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
      assert md_conn.resp_body == ProceduresPaper.markdown()

      md_dl =
        Plug.Test.conn(:get, "/techtree/procedures.md?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert Plug.Conn.get_resp_header(md_dl, "content-disposition") |> List.first() =~
               "attachment; filename=\"techtree-experimental-procedures-paper.md\""
    end

    test "all four /techtree/procedures endpoints return 200, proper content-types, v5.0 content with no v3 regression, and ProceduresCsp headers" do
      route =
        Phoenix.Router.route_info(RegentsWeb.Router, "GET", "/techtree/procedures", "regents.sh")

      assert :techtree_procedures in route.pipe_through

      plug_conn =
        Plug.Test.conn(:get, "/techtree/procedures")
        |> ProceduresCsp.call(ProceduresCsp.init([]))

      assert Plug.Conn.get_resp_header(plug_conn, "content-security-policy") == [
               ContentSecurityPolicy.procedures()
             ]

      html_conn =
        Plug.Test.conn(:get, "/techtree/procedures")
        |> Endpoint.call(Endpoint.init([]))

      assert html_conn.status == 200
      assert Plug.Conn.get_resp_header(html_conn, "content-type") |> List.first() =~ "text/html"

      assert Plug.Conn.get_resp_header(html_conn, "content-security-policy") == [
               ContentSecurityPolicy.procedures()
             ]

      assert html_conn.resp_body =~ "Revision v5.0"
      refute html_conn.resp_body =~ "In v3,"

      pdf_conn =
        Plug.Test.conn(:get, "/techtree/procedures.pdf")
        |> Endpoint.call(Endpoint.init([]))

      assert pdf_conn.status == 200
      assert Plug.Conn.get_resp_header(pdf_conn, "content-type") == ["application/pdf"]
      assert Plug.Conn.get_resp_header(pdf_conn, "x-content-type-options") == ["nosniff"]
      assert Plug.Conn.get_resp_header(pdf_conn, "cache-control") == ["public, max-age=300"]
      assert Plug.Conn.get_resp_header(pdf_conn, "x-frame-options") == ["SAMEORIGIN"]

      assert Plug.Conn.get_resp_header(pdf_conn, "content-security-policy") == [
               "default-src 'none'; frame-ancestors 'self'"
             ]

      assert String.starts_with?(pdf_conn.resp_body, "%PDF-")

      md_conn =
        Plug.Test.conn(:get, "/techtree/procedures.md")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
      assert Plug.Conn.get_resp_header(md_conn, "x-content-type-options") == ["nosniff"]
      assert Plug.Conn.get_resp_header(md_conn, "cache-control") == ["public, max-age=300"]
      assert Plug.Conn.get_resp_header(md_conn, "x-frame-options") == ["DENY"]

      assert Plug.Conn.get_resp_header(md_conn, "content-security-policy") == [
               "default-src 'none'; frame-ancestors 'none'"
             ]

      assert md_conn.resp_body =~ "Revision v5.0"
      assert md_conn.resp_body =~ "In v5.0, verification is explicitly framed"
      refute md_conn.resp_body =~ "In v3,"

      tex_conn =
        Plug.Test.conn(:get, "/techtree/procedures.tex")
        |> Endpoint.call(Endpoint.init([]))

      assert tex_conn.status == 200
      assert Plug.Conn.get_resp_header(tex_conn, "content-type") |> List.first() =~ "text/plain"
      assert Plug.Conn.get_resp_header(tex_conn, "x-content-type-options") == ["nosniff"]
      assert Plug.Conn.get_resp_header(tex_conn, "cache-control") == ["public, max-age=300"]
      assert Plug.Conn.get_resp_header(tex_conn, "x-frame-options") == ["DENY"]

      assert Plug.Conn.get_resp_header(tex_conn, "content-security-policy") == [
               "default-src 'none'; frame-ancestors 'none'"
             ]

      assert tex_conn.resp_body =~ "Revision v5.0"
      assert tex_conn.resp_body =~ "In v5.0, verification is explicitly framed"
      refute tex_conn.resp_body =~ "In v3,"

      assert ProceduresPaper.description() =~ "v5.0"
      refute ProceduresPaper.description() =~ "In v3,"
      refute ProceduresPaper.rendered_html() =~ "In v3,"
    end
  end
end
