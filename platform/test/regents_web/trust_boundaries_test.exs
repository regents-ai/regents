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

  describe "/cloak coding-agent-first positioning and section ordering" do
    test "leads with coding-agent secret blocking, 5-minute proof strip, and promotes CloakDoor above Go further" do
      resp = call_get("/cloak", "text/html", 10)
      assert resp.status == 200
      html = resp.resp_body

      for required <- [
            "Stop coding agents from leaking secrets.",
            "127.0.0.1:8742",
            "Download for Mac (~26 MB)",
            "5-Minute Claude Code / Codex Setup",
            ~s(href="/docs/cloak/claude-code"),
            ~s(href="/docs/trust-boundaries"),
            "Your first 5 minutes",
            "Connect",
            "Intercept",
            "400 secret_blocked",
            "0 bytes sent",
            "Inspect",
            "CloudRequestInspectorSheet",
            "Go further after setup"
          ] do
        assert String.contains?(html, required), "missing #{inspect(required)} on /cloak"
      end

      {proof_pos, _} = :binary.match(html, ~s(id="first-five-minutes"))
      {agent_pos, _} = :binary.match(html, ~s(id="agent"))
      {go_further_pos, _} = :binary.match(html, ~s(id="go-further"))
      {pricing_pos, _} = :binary.match(html, ~s(id="pricing"))

      assert proof_pos < agent_pos
      assert agent_pos < go_further_pos
      assert go_further_pos < pricing_pos

      md = Cloak.markdown()
      assert md =~ "Stop coding agents from leaking secrets."
      assert md =~ "## Your first 5 minutes"
      assert md =~ "/docs/trust-boundaries"
    end
  end

  describe "/ homepage and /app alignment" do
    test "homepage and /app align on coding-agent Cloak and before/after proof Techtree" do
      {:ok, socket} = HomeLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
      home_html = render_component(&HomeLive.render/1, socket.assigns)

      assert home_html =~ "Built for people running coding and work agents every day"

      assert home_html =~
               "Protect your coding agents on your Mac with Cloak, and prove real workflow uplift with Techtree."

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

  describe "/techtree single quote-only pilot offer" do
    test "serves quote-only Workflow Uplift Pilot above the fold and frames services under the hood on /techtree and /techtree/app" do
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
              "5 Founding Pilot Slots",
              "Fixed Cap Quoted Upfront",
              "100% artifact ownership",
              "Scope a Pilot (15 min)",
              "See Reproducible Before/After Proof",
              "Under the hood: delivery levers we choose from after your baseline",
              "/docs/trust-boundaries"
            ] do
          assert String.contains?(body, required), "missing #{inspect(required)} in #{label}"
        end
      end

      for {label, body} <- [
            {"/techtree", marketing_html},
            {"Techtree.HomeLive.markdown/0", md}
          ] do
        refute Regex.match?(~r/\$\s?\d/, body),
               "unexpected hardcoded dollar figure on quote-only surface #{label}"
      end

      {:ok, app_doc} = Floki.parse_document(app_html)

      for section_id <-
            ~w(#hero #pilot-offer #demonstration #process #services #factory #stack #begin) do
        section_text = app_doc |> Floki.find(section_id) |> Floki.text()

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
            "CloakDoor",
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
    test "scopes /api/v1/products/defend honestly and pairs with CloakDoor for agent egress control" do
      resp = call_get("/api/v1/products/defend", "application/json", 16)
      assert resp.status == 200
      body = Jason.decode!(resp.resp_body)
      product = body["product"]

      assert product["execution_location"] == "local_machine"

      encoded = Jason.encode!(product)

      assert encoded =~
               "Offline local execution (pair with CloakDoor for agent egress control)"

      assert encoded =~ "zero Regents network egress"
      assert encoded =~ "CloakDoor (127.0.0.1:8742)"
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
