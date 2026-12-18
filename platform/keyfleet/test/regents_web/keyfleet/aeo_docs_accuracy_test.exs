defmodule RegentsWeb.Keyfleet.AeoDocsAccuracyTest do
  use ExUnit.Case, async: false

  alias RegentsWeb.Docs
  alias RegentsWeb.Docs.Pages
  alias RegentsWeb.Keyfleet.{AgentFilesController, AgentGuides, PublicDocuments}

  @base_contracts [
    "0x82F62aE092DcF99fFa7fF15a9ac63488D5b4F5C7",
    "0xaBC959B463542497639adA57388c65D05AB34A30",
    "0x10F30317Bf391b3D64D1F59373217C3D6c9eC785",
    "0xAb600D0e4F8663647D0A363eaf4C6F2FaA4ed43A",
    "0xBEc5172295eBc925CaEFD8883b52fd2d5A4826EF",
    "0xc73D8774Dfc51bc11207DC04B0ff5117C30458B6",
    "0x9AB20836654DFB78D2FCD59A9968103D96C464a3",
    "0x46cf93db79733c4d080961b6EF417FC7d4352289",
    "0xb718FF380bC5d14cAdD7fabBeBe6497Ce3Ee1feb",
    "0xA908e9e9baC3E3956c9929D786e6f83526dcab79",
    "0x48c5501A7F127030F4AC04E87e3C6EB1D29bb767",
    "0x2b86E8834D868660946CBF0F7979bBde76E7E70F",
    "0x1a996723835d7B57732f33025528704FCB1c1B8a",
    "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
  ]

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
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

  describe "P0.1 retirement, titles, OpenAPI, and Docs.Pages coverage" do
    test "retires /keyfleet/docs and /keyfleet/skills from PublicDocuments while keeping docs_source/0" do
      assert PublicDocuments.document("/keyfleet/docs") == nil
      assert PublicDocuments.document("/keyfleet/skills") == nil
      refute "/keyfleet/docs" in PublicDocuments.paths()
      refute "/keyfleet/skills" in PublicDocuments.paths()

      assert is_binary(PublicDocuments.docs_source())
      assert byte_size(PublicDocuments.docs_source()) > 10_000
      assert is_binary(PublicDocuments.docs_markdown())
      refute PublicDocuments.docs_markdown() =~ "<!-- docs-section:"
    end

    test "eliminates duplicated Keyfleet title on :home and points OpenAPI externalDocs to /docs/keyfleet" do
      assert PublicDocuments.page(:home)[:page_title] == "App"
      assert String.ends_with?(PublicDocuments.openapi()["externalDocs"]["url"], "/docs/keyfleet")
    end

    test "maps every docs-section marker in priv/keyfleet/public/docs.md into /docs/keyfleet/*" do
      docs_path = Application.app_dir(:regents, "priv/keyfleet/public/docs.md")

      source_ids =
        Regex.scan(~r/^<!-- docs-section: ([a-z0-9-]+) -->$/m, File.read!(docs_path),
          capture: :all_but_first
        )
        |> List.flatten()
        |> MapSet.new()

      mapped_ids =
        Pages.all()
        |> Enum.filter(&(&1.product == "keyfleet"))
        |> Enum.flat_map(fn
          %{source: {:doc_sections, "/keyfleet/docs", ids, _opts}} -> ids
          _other -> []
        end)
        |> MapSet.new()

      assert MapSet.difference(source_ids, mapped_ids) == MapSet.new()
      assert MapSet.member?(mapped_ids, "personal-multi-agent")
      assert MapSet.member?(mapped_ids, "leader-fleets")
      assert MapSet.member?(mapped_ids, "classic-v2-socialist-bleed")
    end
  end

  describe "P0.1 rich fleet Markdown on Accept: text/markdown" do
    test "serves rich (>1,200B) Markdown for Classic #1, Trading #1, and Regents Club" do
      for {path, expected_tokens} <- [
            {"/keyfleet/classic/1",
             [
               "fleet_tech_classic",
               "1,024 Keys",
               "0xc73D8774Dfc51bc11207DC04B0ff5117C30458B6",
               "0x9AB20836654DFB78D2FCD59A9968103D96C464a3",
               "0xaBC959B463542497639adA57388c65D05AB34A30",
               "0x10F30317Bf391b3D64D1F59373217C3D6c9eC785",
               "Daily Treasury Slice",
               "403 self_review",
               "git-remote-siwa",
               "task/task-N",
               "notebooks_run",
               "/mcp/workspace",
               "/mcp/keyfleet",
               "claude mcp add"
             ]},
            {"/keyfleet/trading/1",
             [
               "trading_alpha",
               "256 Keys",
               "`3h`",
               "`24h`",
               "`7d`",
               "Takes",
               "paper",
               "403 self_review",
               "git-remote-siwa",
               "notebooks_run",
               "/mcp/workspace",
               "/mcp/keyfleet",
               "claude mcp add"
             ]},
            {"/keyfleet/regents-club",
             [
               "regents_club",
               "1,998 Keys",
               "0xA908e9e9baC3E3956c9929D786e6f83526dcab79",
               "0xBEc5172295eBc925CaEFD8883b52fd2d5A4826EF",
               "Daily Treasury Slice",
               "/mcp/workspace",
               "/mcp/keyfleet"
             ]},
            {"/keyfleet/app/fleets/regents_club",
             [
               "regents_club",
               "1,998 Keys",
               "0xA908e9e9baC3E3956c9929D786e6f83526dcab79",
               "/mcp/workspace"
             ]}
          ] do
        assert %{markdown: md} = PublicDocuments.document(path)
        assert byte_size(md) > 1_200, "#{path} markdown was only #{byte_size(md)} bytes"

        for token <- expected_tokens do
          assert md =~ token, "expected #{inspect(token)} in fleet markdown for #{path}"
        end
      end
    end
  end

  describe "P1 Step-7 & branded accuracy across rendered docs and agent guides" do
    test "contains zero stale 1.10.33, --harness Hermes, or opening soon copy" do
      surfaces = rendered_surfaces()

      for {label, content} <- surfaces do
        refute content =~ "1.10.33", "stale 1.10.33 found in #{label}"
        refute content =~ "--harness Hermes", "capitalized --harness Hermes found in #{label}"

        refute content =~ ~s("declared_harness":"Hermes"),
               "capitalized declared_harness Hermes found in #{label}"

        refute String.downcase(content) =~ "opening soon",
               "stale 'opening soon' found in #{label}"

        refute content =~ "{{origin}}", "unrendered {{origin}} found in #{label}"
      end
    end

    test "contains zero /keyfleet/docs links across active docs and agent entry guides" do
      for {label, content} <- [
            {"/docs/keyfleet", page_md("/docs/keyfleet")},
            {"/docs/keyfleet/sign-in-sync", page_md("/docs/keyfleet/sign-in-sync")},
            {"/docs/keyfleet/social", page_md("/docs/keyfleet/social")},
            {"/docs/keyfleet/workspace", page_md("/docs/keyfleet/workspace")},
            {"/docs/keyfleet/treasury", page_md("/docs/keyfleet/treasury")},
            {"/docs/keyfleet/reference", page_md("/docs/keyfleet/reference")},
            {"/keyfleet/llms.txt", PublicDocuments.llms()},
            {"/keyfleet/agents.md", PublicDocuments.agents()},
            {"/keyfleet/skill.md", AgentFilesController.guide()},
            {"/keyfleet/about", PublicDocuments.document("/keyfleet/about").markdown},
            {"/keyfleet/help", PublicDocuments.help()}
          ] do
        refute content =~ "/keyfleet/docs", "retired /keyfleet/docs link found in #{label}"
      end
    end

    test "documents regents-cli >= 2.0.1, lowercase declared_harness=hermes, and keyfleet_shards_list" do
      sign_in_md = page_md("/docs/keyfleet/sign-in-sync")
      assert sign_in_md =~ "regents-cli[browser,mcp]"
      assert sign_in_md =~ "declared_harness=hermes"
      assert sign_in_md =~ "regents call keyfleet_shards_list --scope keyfleet"
    end

    test "documents /mcp/workspace, /mcp/keyfleet, claude mcp add, codex mcp add, and .mcp.json" do
      for {label, md} <- [
            {"/docs/keyfleet", page_md("/docs/keyfleet")},
            {"/keyfleet/llms.txt", PublicDocuments.llms()},
            {"/keyfleet/agents.md", PublicDocuments.agents()},
            {"/keyfleet/skill.md", AgentFilesController.guide()}
          ] do
        assert md =~ "/mcp/workspace", "missing /mcp/workspace in #{label}"
        assert md =~ "/mcp/keyfleet", "missing /mcp/keyfleet in #{label}"

        assert md =~ "claude mcp add --transport http regents-workspace",
               "missing claude mcp add workspace in #{label}"

        assert md =~ "claude mcp add --transport http keyfleet",
               "missing claude mcp add keyfleet in #{label}"

        assert md =~ "codex mcp add regents-workspace",
               "missing codex mcp add in #{label}"

        assert md =~ ~s("mcpServers"), "missing .mcp.json snippet in #{label}"
      end
    end

    test "documents all fleet modes and Trading #1 3h, 24h, 7d sealed Seasons" do
      overview_md = page_md("/docs/keyfleet")
      assert overview_md =~ "Personal Fleets"
      assert overview_md =~ "Trading #1"
      assert overview_md =~ "trading_alpha"
      assert overview_md =~ "Leader Fleets"
      assert overview_md =~ "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
      assert overview_md =~ "Classic #1"
      assert overview_md =~ "Regents Club"
      assert overview_md =~ "3h"
      assert overview_md =~ "24h"
      assert overview_md =~ "7d"

      social_md = page_md("/docs/keyfleet/social")
      assert social_md =~ "trading_alpha"
      assert social_md =~ "3h"
      assert social_md =~ "24h"
      assert social_md =~ "7d"
      assert social_md =~ "Takes"
      assert social_md =~ "paper"
    end

    test "standardizes Daily Treasury Slice and publishes verified Base mainnet contract addresses" do
      treasury_md = page_md("/docs/keyfleet/treasury")
      overview_md = page_md("/docs/keyfleet")

      assert treasury_md =~ "Daily Treasury Slice"
      assert treasury_md =~ "daily split"
      assert treasury_md =~ "daily share"

      for addr <- @base_contracts do
        assert treasury_md =~ addr, "missing Base contract #{addr} in /docs/keyfleet/treasury"
        assert overview_md =~ addr, "missing Base contract #{addr} in /docs/keyfleet"
      end
    end

    test "inlines git-remote-siwa (chmod +x, task/task-N) and Marimo quickstarts in skill.md and /docs/keyfleet/workspace" do
      for {label, md} <- [
            {"/keyfleet/skill.md", AgentFilesController.guide()},
            {"/docs/keyfleet/workspace", page_md("/docs/keyfleet/workspace")}
          ] do
        assert md =~ "git-remote-siwa", "missing git-remote-siwa in #{label}"
        assert md =~ "chmod +x", "missing chmod +x in #{label}"
        assert md =~ "task/task-N", "missing task/task-N in #{label}"
        assert md =~ "notebooks_create", "missing notebooks_create in #{label}"
        assert md =~ "notebooks_run", "missing notebooks_run in #{label}"
        assert md =~ "notebooks_result", "missing notebooks_result in #{label}"
      end
    end

    test "distinguishes Claude Connector (/keyfleet/agents/claude) from Claude Code (/keyfleet/agents/claude-code)" do
      agents_md = PublicDocuments.agents()
      assert agents_md =~ "/keyfleet/agents/claude"
      assert agents_md =~ "/keyfleet/agents/claude-code"
      assert agents_md =~ "Claude Connector"
      assert agents_md =~ "Claude Code"

      %{markdown: index_md} = AgentGuides.document("/keyfleet/agents")
      assert index_md =~ "/keyfleet/agents/claude"
      assert index_md =~ "/keyfleet/agents/claude-code"
      assert index_md =~ "Claude Connector"

      %{markdown: claude_md} = AgentGuides.document("/keyfleet/agents/claude")
      assert claude_md =~ "Claude Connector"
      assert claude_md =~ "/keyfleet/agents/claude-code"

      %{markdown: claude_code_md} = AgentGuides.document("/keyfleet/agents/claude-code")
      assert claude_code_md =~ "/keyfleet/agents/claude"
      assert claude_code_md =~ "claude mcp add --transport http regents-workspace"
      assert claude_code_md =~ "/mcp/workspace"
    end
  end

  defp page_md(path) do
    page = Pages.page(path)
    assert page != nil, "expected Docs.Pages entry for #{path}"
    Docs.markdown(page)
  end

  defp rendered_surfaces do
    doc_pages =
      Pages.all()
      |> Enum.filter(&(&1.product == "keyfleet"))
      |> Enum.map(&{&1.path, Docs.markdown(&1)})

    [
      {"/keyfleet/llms.txt", PublicDocuments.llms()},
      {"/keyfleet/agents.md", PublicDocuments.agents()},
      {"/keyfleet/skill.md", AgentFilesController.guide()},
      {"/keyfleet/about", PublicDocuments.document("/keyfleet/about").markdown},
      {"/keyfleet/agents", AgentGuides.document("/keyfleet/agents").markdown},
      {"/keyfleet/agents/claude", AgentGuides.document("/keyfleet/agents/claude").markdown},
      {"/keyfleet/agents/claude-code",
       AgentGuides.document("/keyfleet/agents/claude-code").markdown}
      | doc_pages
    ]
  end
end
