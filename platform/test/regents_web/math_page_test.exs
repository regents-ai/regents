defmodule RegentsWeb.MathPageTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias RegentsWeb.{Endpoint, PublicDocuments}

  test "GET /math renders inside the Regents header system as Math Results without BigKey Lab branding" do
    conn = Endpoint.call(conn(:get, "/math"), Endpoint.init([]))
    assert conn.status == 200

    body = conn.resp_body
    assert body =~ ~s(data-brand="platform")
    assert body =~ ~s(data-product="regents")
    assert body =~ ~s(property="og:title" content="Regents · Math Results")
    assert body =~ ~s(<h1 id="math-title">Math Results</h1>)
    refute body =~ "BigKey Lab"

    doc = Floki.parse_document!(body)
    assert Floki.text(Floki.find(doc, "title")) =~ "Math Results"

    # Company dropdown in the Regents header includes Math Results alongside Daily Research, Changelog, System Status.
    company_links = Floki.find(doc, "#menu-reading .menu__column--span a.menu__link")
    company_hrefs = Floki.attribute(company_links, "href")
    assert "/math" in company_hrefs
    assert "/paper-pro-daily" in company_hrefs

    math_link =
      Enum.find(company_links, fn el -> Floki.attribute(el, "href") == ["/math"] end)

    assert String.trim(Floki.text(math_link)) == "Math Results"

    # Mobile sheet also carries Math Results under Company.
    sheet_links = Floki.find(doc, ".sheet__link")

    assert Enum.any?(sheet_links, fn el ->
             Floki.attribute(el, "href") == ["/math"] and
               String.trim(Floki.text(el)) == "Math Results"
           end)

    # Refactored papers ledger exposes all 5 studies and offline reproducibility bundles.
    for href <- [
          "/math/assets/role_dependent_causal_transfer.pdf",
          "/math/assets/role_dependent_causal_transfer.md",
          "/math/assets/role_dependent_causal_transfer_release.zip",
          "/math/assets/paper_a.pdf",
          "/math/assets/paper_b.pdf",
          "/math/assets/paper_c.pdf",
          "/math/assets/paper.pdf",
          "/math/assets/bigkey_artifacts.tar.gz"
        ] do
      assert body =~ ~s(href="#{href}")
    end

    paper_titles =
      doc
      |> Floki.find(".math-papers__list .math-paper-row__title")
      |> Enum.map(&String.trim(Floki.text(&1)))

    assert List.last(paper_titles) ==
             "Role-Dependent Causal Transfer Across Language Models Under Disjoint Calibration"

    assert body =~ "Exposed-Cut Subspace Extraction and Controlled Gate-Mix Auditing"
    assert body =~ "Finite-Parameter BK-VGB ⇔ BK-SIO Duality"
    assert body =~ "Global Tangent-Bundle Cryptanalysis of Orthogonal Tensor-Product Obfuscation"
    assert body =~ "Time-Bounded Full-Access Big-Key Obfuscation"

    # Interactive verification workbench views and live JS engines remain wired.
    for id <- [
          "view-si-wbka",
          "view-barak",
          "view-budget",
          "view-so3",
          "view-ledger",
          "wb-xray-tbody",
          "budget-reset-btn",
          "budget-compare-chart"
        ] do
      assert body =~ ~s(id="#{id}")
    end

    for script <- [
          "/math/assets/charts.js",
          "/math/assets/challenge_data.js",
          "/math/app.js"
        ] do
      assert body =~ ~s(src="#{script}")
    end

    assert PublicDocuments.sitemap() =~ "/math</loc>"
  end

  test "GET /math static scripts and paper PDFs are served from priv/math" do
    for path <- [
          "/math/app.js",
          "/math/assets/charts.js",
          "/math/assets/challenge_data.js",
          "/math/assets/role_dependent_causal_transfer.pdf",
          "/math/assets/role_dependent_causal_transfer.md",
          "/math/assets/role_dependent_causal_transfer_release.zip",
          "/math/assets/transfer_figures/fig3_stage5_coverage.png",
          "/math/assets/paper_a.pdf",
          "/math/assets/bigkey_artifacts.tar.gz"
        ] do
      conn = Endpoint.call(conn(:get, path), Endpoint.init([]))
      assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"
    end

    md_conn =
      Endpoint.call(
        conn(:get, "/math/assets/role_dependent_causal_transfer.md"),
        Endpoint.init([])
      )

    assert md_conn.status == 200
    assert md_conn.resp_body =~ "Sean Brennan"
  end
end
