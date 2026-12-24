defmodule RegentsWeb.TrustBoundariesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext
  alias RegentsWeb.{Cloak, Docs, Endpoint, HomeLive, ProductDirectory, PublicDocuments}
  alias RegentsWeb.Cloak.CloakLive
  alias RegentsWeb.Docs.Pages
  alias RegentsWeb.RegentOpsLive
  alias RegentsWeb.Techtree.HomeLive, as: TechtreeHomeLive
  alias RegentsWeb.Techtree.Services

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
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

  defp call_get(path, accept, ip_octet) do
    %{conn(:get, path) | remote_ip: {10, 241, 19, ip_octet}}
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end

  defp assert_allowed_dollar_elements(doc, badge_selector, ledger_selector, article_href) do
    badge = Floki.find(doc, badge_selector)
    assert [_] = badge
    assert Floki.attribute(badge, "href") == [article_href]

    ledger = Floki.find(doc, ledger_selector)
    assert [_] = ledger
    assert Floki.text(ledger) =~ "Illustrative accounting example"
  end

  describe "/cloak hero, scroll journey, and Docs handoff" do
    test "leads with the centered Cloak headline and places scroll journey before blue showcase" do
      resp = call_get("/cloak", "text/html", 10)
      assert resp.status == 200
      html = resp.resp_body

      for required <- [
            "One app for local AI,",
            "confidential AI, and",
            "agent-native P2P.",
            "Download for Mac",
            "Watch the intro",
            ~s(id="cloak-journey"),
            ~s(class="cloak-stage"),
            "127.0.0.1:8742",
            ~s(href="/docs/cloak/claude-code"),
            ~s(href="/docs/trust-boundaries"),
            "Where to start",
            "Cost &amp; payment methods"
          ] do
        assert String.contains?(html, required), "missing #{inspect(required)} on /cloak"
      end

      for removed <- [
            ~s(id="cloak-setup-quickstart"),
            "5-Minute Claude Code / Codex Setup",
            ~s(id="first-five-minutes"),
            ~s(id="agent"),
            "Privacy Boundaries: separate secrets, style, and local files",
            "Direct cloud AI"
          ] do
        refute String.contains?(html, removed),
               "unexpected verbose block #{inspect(removed)} still on /cloak"
      end

      {hero_end_pos, _} = :binary.match(html, "</header>")
      {journey_pos, _} = :binary.match(html, ~s(id="cloak-journey"))
      {stage_pos, _} = :binary.match(html, ~s(class="cloak-stage"))
      {modes_pos, _} = :binary.match(html, ~s(id="modes"))
      {pricing_pos, _} = :binary.match(html, ~s(id="pricing"))

      assert hero_end_pos < journey_pos
      assert journey_pos < stage_pos
      assert stage_pos < modes_pos
      assert modes_pos < pricing_pos

      claude_docs_md = Docs.markdown(Pages.page("/docs/cloak/claude-code"))

      for moved_to_quickstart <- [
            "## Your First 5 Minutes",
            "BASE_URL=http://127.0.0.1:8742",
            "400 secret_blocked",
            "0 bytes sent",
            "CloudRequestInspectorSheet",
            "ANTHROPIC_BASE_URL",
            "http://127.0.0.1:8742/v1/chat/completions"
          ] do
        assert String.contains?(claude_docs_md, moved_to_quickstart),
               "missing #{inspect(moved_to_quickstart)} in /docs/cloak/claude-code"
      end

      ref_docs_md = Docs.markdown(Pages.page("/docs/cloak/reference"))
      assert ref_docs_md =~ "### Direct Cloud AI vs. With Cloak"
      assert ref_docs_md =~ "Universal Privacy Shield"
      assert ref_docs_md =~ "Local Rewriter"

      md = Cloak.markdown()
      assert md =~ "One app for local AI, confidential AI, and agent-native P2P."
      assert md =~ "## Your first 5 minutes"
      assert md =~ "/docs/trust-boundaries"
    end
  end

  describe "/ homepage and /app alignment" do
    test "homepage and /app align on coding-agent Cloak and before/after proof Techtree" do
      {:ok, socket} = HomeLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
      home_html = render_component(&HomeLive.render/1, socket.assigns)

      assert home_html =~ "Personal agents upgrade here."

      assert Keyword.fetch!(PublicDocuments.page("/"), :page_title) == "Regents"

      refute home_html =~
               "Local models and private payments are safer long-term. Use Cloak."

      refute home_html =~
               "Agents benefit from provably real uplift in their Skills / Models / Evals with Techtree."

      assert home_html =~ "Block leaked secrets from Claude Code &amp; Codex."
      assert home_html =~ "Improve one agent workflow with before/after proof."
      assert home_html =~ "Diagnose agent tools &amp; hand off local security fixes."

      control = %AccessContext.AccountControl{
        kind: :signed_out,
        label: "Sign in",
        profile_path: nil
      }

      app_html =
        render_component(&RegentOpsLive.page/1,
          status: :ready,
          account_control: control,
          account: nil,
          staking: nil,
          notice: nil,
          reading: false,
          keyfleet_activation: nil
        )

      assert app_html =~ "Localhost firewall for coding agents."
      assert app_html =~ "Protect Claude Code / Codex"
      assert app_html =~ "Improve one agent workflow—with proof."
      assert app_html =~ "Fixed-cap pilot: baseline one real workflow"
    end
  end

  describe "/techtree pilot and self-serve offers" do
    test "keeps the custom pilot quote-only alongside instant Skill Uplift on /techtree and /techtree/app" do
      marketing_resp = call_get("/techtree", "text/html", 11)
      assert marketing_resp.status == 200
      marketing_html = marketing_resp.resp_body

      app_resp = call_get("/techtree/app", "text/html", 12)
      assert app_resp.status == 200
      app_html = app_resp.resp_body

      md = TechtreeHomeLive.markdown()

      for {label, body} <- [
            {"/techtree", marketing_html},
            {"/techtree/app", app_html},
            {"Techtree.HomeLive.markdown/0", md}
          ] do
        for required <- [
              "Evaluate and improve one agent workflow.",
              "Task Success",
              "Cost per Successful Task",
              "100% artifact ownership",
              "Scope a Pilot (15 min)",
              "See Reproducible Before/After Proof",
              "Under the hood: delivery levers we choose from after your baseline",
              "/docs/trust-boundaries"
            ] do
          assert String.contains?(body, required), "missing #{inspect(required)} in #{label}"
        end
      end

      assert marketing_html =~ "fixed-cap custom pilot"

      for body <- [app_html, md] do
        assert body =~ "5 Founding Pilot Slots"
        assert body =~ "Fixed Cap Quoted Upfront"
      end

      # Only the article, accounting example and self-serve offer may name prices.
      article_href = "/articles/three-days-inside-techtree-and-uplift-factory"

      article_md_link =
        "[New Article: Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke](#{article_href})"

      {:ok, marketing_doc} = Floki.parse_document(marketing_html)

      assert_allowed_dollar_elements(
        marketing_doc,
        "a#techtree-new-article-badge",
        "aside#demonstrations-cost-ledger",
        article_href
      )

      stripped_marketing_html =
        marketing_doc
        |> Floki.filter_out("a#techtree-new-article-badge")
        |> Floki.filter_out("aside#demonstrations-cost-ledger")
        |> Floki.raw_html()

      self_serve = [
        "$1 Instant Skill Uplift",
        "Self-serve from $0.50 · 5 Pilot Slots",
        "Instant $1 Skill Uplift",
        "free $0 rule lint",
        "$1.00 — refunded automatically",
        "Improve a Skill ($1 · Instant)"
      ]

      without_self_serve =
        Enum.reduce(self_serve, String.replace(stripped_marketing_html, ~r/\s+/, " "), fn offer,
                                                                                          html ->
          assert html =~ offer
          String.replace(html, offer, "", global: false)
        end)

      assert String.contains?(md, article_md_link)
      stripped_md = String.replace(md, article_md_link, "", global: false)

      for {label, body} <- [
            {"/techtree", without_self_serve},
            {"Techtree.HomeLive.markdown/0", stripped_md}
          ] do
        refute Regex.match?(~r/\$\s?\d/, body),
               "unexpected hardcoded dollar figure on quote-only surface #{label}"
      end

      {:ok, app_doc} = Floki.parse_document(app_html)

      instant = Floki.find(app_doc, "a#techtree-app-instant-skill-cta")

      assert Floki.attribute(instant, "href") == [
               "/techtree/services/skills#skills-instant-checkout"
             ]

      assert String.trim(Floki.text(instant)) == "Improve a Skill ($1 · instant)"

      assert_allowed_dollar_elements(
        app_doc,
        "a#techtree-app-new-article-badge",
        "aside#demonstration-cost-ledger",
        article_href
      )

      for section_id <-
            ~w(#hero #pilot-offer #demonstration #process #services #factory #stack #begin) do
        section_text =
          app_doc
          |> Floki.find(section_id)
          |> Floki.filter_out("a#techtree-app-new-article-badge")
          |> Floki.filter_out("aside#demonstration-cost-ledger")
          |> Floki.filter_out("a#techtree-app-instant-skill-cta")
          |> Floki.text()

        refute Regex.match?(~r/\$\s?\d/, section_text),
               "unexpected hardcoded dollar figure in /techtree/app #{section_id}"
      end

      {pilot_pos, _} = :binary.match(marketing_html, ~s(id="pilot-offer"))
      {demos_pos, _} = :binary.match(marketing_html, ~s(id="demonstrations"))
      {process_pos, _} = :binary.match(marketing_html, ~s(id="process"))
      {services_pos, _} = :binary.match(marketing_html, ~s(id="services"))

      assert pilot_pos < demos_pos
      assert demos_pos < process_pos
      assert process_pos < services_pos

      {app_pilot_pos, _} = :binary.match(app_html, ~s(id="pilot-offer"))
      {app_demo_pos, _} = :binary.match(app_html, ~s(id="demonstration"))
      {app_process_pos, _} = :binary.match(app_html, ~s(id="process"))
      {app_services_pos, _} = :binary.match(app_html, ~s(id="services"))

      assert app_pilot_pos < app_demo_pos
      assert app_demo_pos < app_process_pos
      assert app_process_pos < app_services_pos

      refute String.contains?(
               marketing_html,
               "Bring one production agent workflow and 20–100 real examples."
             )

      factory_docs_md = Docs.markdown(Pages.page("/docs/techtree/factory"))

      assert factory_docs_md =~
               "bring one production agent workflow and 20–100 real examples for a managed pilot. We run a multi-repeat baseline, lock a held-out evaluation split, deliver reproducible before/after proof measuring Task Success and Cost per Successful Task, and hand over an adoption and rollback kit with one local rerun command."
    end
  end

  describe "/docs/trust-boundaries and /docs/trust-boundaries.md" do
    test "serves HTML, negotiated Markdown, and .md twin with evidence taxonomy, boundary matrix, and verification commands" do
      assert Pages.page("/docs/trust-boundaries") != nil

      html_resp = call_get("/docs/trust-boundaries", "text/html", 13)
      assert html_resp.status == 200
      assert html_resp.resp_body =~ "Canonical Evidence Taxonomy"
      assert html_resp.resp_body =~ "Threat-Model Boundary Matrix"

      md_resp = call_get("/docs/trust-boundaries.md", "text/markdown", 14)
      assert md_resp.status == 200
      assert get_resp_header(md_resp, "content-type") |> hd() =~ "text/markdown"
      assert get_resp_header(md_resp, "access-control-allow-origin") == ["*"]

      assert get_resp_header(md_resp, "link") |> hd() =~
               ~s(/docs/trust-boundaries>; rel="canonical")

      neg_resp = call_get("/docs/trust-boundaries", "text/markdown", 15)
      assert neg_resp.status == 200
      assert get_resp_header(neg_resp, "content-type") |> hd() =~ "text/markdown"

      for required <- [
            "Signed / Integrity Receipt",
            "Offline Local Execution",
            "Clean-Room Check Reproduction",
            "Environment Soundness Screening",
            "Held-Out Multi-Repeat Lift",
            "Per-Turn ZK / Tor Inference",
            "Cloak Incognito",
            "127.0.0.1:8742",
            "regents defend",
            "SIWA",
            "Techtree",
            "posture.enforced",
            "shasum -a 256",
            "codesign -dvv --strict",
            "cloak crypto-status --json",
            "regents defend reproduce",
            "regents techtree proof verify"
          ] do
        assert String.contains?(md_resp.resp_body, required),
               "missing #{inspect(required)} in /docs/trust-boundaries.md"
      end
    end
  end

  describe "/api/v1/products/defend and overstated-claim regressions" do
    test "scopes /api/v1/products/defend honestly and pairs with Cloak Incognito for agent egress control" do
      resp = call_get("/api/v1/products/defend", "application/json", 16)
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      product = body["product"]

      assert product["execution_location"] == "local_machine"

      encoded = Jason.encode!(product)

      assert encoded =~
               "Offline local execution (pair with Cloak Incognito for agent egress control)"

      assert encoded =~ "zero Regents network egress"
      assert encoded =~ "Cloak Incognito (127.0.0.1:8742)"
      refute encoded =~ "Source code never leaves your machine"
    end

    test "contains zero overstated trust phrases across public pages, API entries, and docs" do
      surfaces = [
        {"/cloak HTML", render_component(&CloakLive.page/1, %{})},
        {"/cloak MD", Cloak.markdown()},
        {"/api/v1/products/cloak", Jason.encode!(elem(ProductDirectory.fetch("cloak"), 1))},
        {"/api/v1/products/defend", Jason.encode!(elem(ProductDirectory.fetch("defend"), 1))},
        {"HomeLive.products", Jason.encode!(HomeLive.products())},
        {"Techtree.HomeLive.markdown", TechtreeHomeLive.markdown()},
        {"Techtree.Services", inspect(Services.all())},
        {"/about", PublicDocuments.document("/about").markdown},
        {"/llms.txt", PublicDocuments.llms()},
        {"/docs/cloak/reference", Docs.markdown(Pages.page("/docs/cloak/reference"))},
        {"/docs/cloak/claude-code", Docs.markdown(Pages.page("/docs/cloak/claude-code"))},
        {"/docs/cli", Docs.markdown(Pages.page("/docs/cli"))},
        {"/docs/mcp", Docs.markdown(Pages.page("/docs/mcp"))},
        {"/docs/webmcp", Docs.markdown(Pages.page("/docs/webmcp"))},
        {"/docs/trust-boundaries", Docs.markdown(Pages.page("/docs/trust-boundaries"))}
      ]

      forbidden = [
        "verified hack-free",
        "unlinkable zkapi",
        "source code never leaves your machine",
        "zero-leakage distillation",
        "local mode only (100% offline)"
      ]

      for {label, content} <- surfaces, phrase <- forbidden do
        refute String.contains?(String.downcase(content), phrase),
               "found overstated phrase #{inspect(phrase)} in #{label}"
      end
    end
  end
end
