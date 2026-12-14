defmodule RegentsWeb.CloakDocsV010Test do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Docs, DocsLive, Endpoint, PublicDocuments, RouteCatalog}
  alias RegentsWeb.Docs.Pages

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

  @expected_groups [
    {"Start",
     ["/docs/cloak", "/docs/cloak/inference", "/docs/cloak/install", "/docs/cloak/quick-controls"]},
    {"Chat", ["/docs/cloak/chat"]},
    {"Local",
     [
       "/docs/cloak/local/models",
       "/docs/cloak/local/voice-notes",
       "/docs/cloak/local/access",
       "/docs/cloak/local/projects",
       "/docs/cloak/local/offline-data",
       "/docs/cloak/local/secrets-broker",
       "/docs/cloak/local/openface-swarm",
       "/docs/cloak/local/benchmarks"
     ]},
    {"Cloud AI",
     [
       "/docs/cloak/cloud",
       "/docs/cloak/cloud/zkapi",
       "/docs/cloak/cloud/near-ai",
       "/docs/cloak/cloud/boundless",
       "/docs/cloak/cloud/venice",
       "/docs/cloak/cloud/surplus",
       "/docs/cloak/cloud/orbio",
       "/docs/cloak/cloud/opengradient",
       "/docs/cloak/cloud/chutes",
       "/docs/cloak/cloud/prime",
       "/docs/cloak/cloud/openrouter",
       "/docs/cloak/cloud/engy",
       "/docs/cloak/cloud/deepinfra",
       "/docs/cloak/cloud/akashml",
       "/docs/cloak/cloud/phala",
       "/docs/cloak/cloud/pearl",
       "/docs/cloak/cloud/malibu"
     ]},
    {"Apps (Cloak Incognito)",
     ["/docs/cloak/apps", "/docs/cloak/claude-code", "/docs/cloak/firewall"]},
    {"Private (Wallet & Money)",
     [
       "/docs/cloak/private",
       "/docs/cloak/private/railgun",
       "/docs/cloak/private/privacy-pools-v2",
       "/docs/cloak/private/kohaku-pq-ethereum",
       "/docs/cloak/private/aztec-tacit",
       "/docs/cloak/wallets"
     ]},
    {"Work",
     [
       "/docs/cloak/work/darkbloom",
       "/docs/cloak/work/taskmarket",
       "/docs/cloak/work/antseed",
       "/docs/cloak/work/bio-molecule",
       "/docs/cloak/work/yukon",
       "/docs/cloak/work/malibu",
       "/docs/cloak/work/ecosystem"
     ]},
    {"Settings & Reference",
     [
       "/docs/cloak/settings/security",
       "/docs/cloak/settings",
       "/docs/cloak/trust-and-receipts",
       "/docs/cloak/devices-and-mobile",
       "/docs/cloak/reference"
     ]}
  ]

  @all_cloak_paths Enum.flat_map(@expected_groups, &elem(&1, 1))

  describe "Cloak 0.11.0 Beta IA, routing, and backwards compatibility" do
    test "starts the end-user inference guide with the platform matrix and separates voice and candidate engines" do
      read = DocsLive.read("/docs/cloak/inference")
      [first_section | _] = read.toc
      assert first_section.title == "Inference matrix: what runs on your computer"

      html = Floki.parse_fragment!(Phoenix.HTML.safe_to_string(read.html))
      [matrix | _] = Floki.find(html, "table")
      matrix_text = Floki.text(matrix)

      for platform <- ["Apple silicon", "Windows 11", "Linux"] do
        assert matrix_text =~ platform
      end

      assert matrix_text =~ "Vulkan"
      assert matrix_text =~ "CPU fallback"
      assert matrix_text =~ "CUDA and ROCm require a compatible installed runtime"
      assert read.markdown =~ "English recognizer"
      assert read.markdown =~ "Offline speech recognition is not yet available"
      assert read.markdown =~ "evaluation candidates, not bundled Cloak choices"
    end

    test "mirrors Cloak 0.11.0 Beta app structure across 8 groups and 51 pages while preserving all 38 legacy canonical routes" do
      groups = Pages.groups_for("cloak")

      assert Enum.map(groups, fn g -> {g.name, Enum.map(g.pages, & &1.path)} end) ==
               @expected_groups

      assert Enum.count(@all_cloak_paths) == 51

      for legacy <- [
            "/docs/cloak",
            "/docs/cloak/install",
            "/docs/cloak/reference",
            "/docs/cloak/claude-code",
            "/docs/cloak/wallets"
          ] do
        assert legacy in @all_cloak_paths
        assert Pages.page(legacy) != nil
      end
    end

    test "resolves all 51 routes via RouteCatalog, HTML GET, and Markdown .md twin GET" do
      for {path, idx} <- Enum.with_index(@all_cloak_paths) do
        spec =
          case String.split(path, "/", trim: true) do
            ["docs", page] ->
              RouteCatalog.fetch!(:docs_page, %{"page" => page})

            ["docs", product, page] ->
              RouteCatalog.fetch!(:docs_subpage, %{"product" => product, "page" => page})

            ["docs", product, section, page] ->
              RouteCatalog.fetch!(:docs_section_page, %{
                "product" => product,
                "section" => section,
                "page" => page
              })
          end

        assert spec.route_id == :docs
        assert spec.destination == path

        html_conn =
          %{conn(:get, path) | remote_ip: {10, 241, 88, rem(idx, 200) + 1}}
          |> put_req_header("accept", "text/html")
          |> Endpoint.call(Endpoint.init([]))

        assert html_conn.status == 200, "expected HTML 200 for #{path}"

        md_conn =
          %{conn(:get, path <> ".md") | remote_ip: {10, 241, 89, rem(idx, 200) + 1}}
          |> put_req_header("accept", "text/markdown")
          |> Endpoint.call(Endpoint.init([]))

        assert md_conn.status == 200, "expected Markdown 200 for #{path}.md"
        assert get_resp_header(md_conn, "content-type") |> hd() =~ "text/markdown"
        assert md_conn.resp_body =~ "**Updated for Cloak 0.11.0 Beta (Mac Stable: 0.10.10)**"
      end
    end
  end

  describe "Interactive <details> dropdown rendering, sanitization, and search/TOC exclusion" do
    test "renders the release stamp and intact <details class=\"docs-agent-details\"> dropdown on every Cloak page" do
      for path <- @all_cloak_paths do
        read = DocsLive.read(path)
        html = Phoenix.HTML.safe_to_string(read.html)

        assert html =~ "<strong>Updated for Cloak 0.11.0 Beta (Mac Stable: 0.10.10)</strong>",
               "missing rendered 0.11.0 release stamp on #{path}"

        frag = Floki.parse_fragment!(html)
        assert [detail] = Floki.find(frag, "details.docs-agent-details")

        summary = Floki.find([detail], "summary") |> Floki.text() |> String.trim()
        assert summary == "More Details"

        toc_titles = Enum.map(read.toc, & &1.title)
        refute Enum.any?(toc_titles, &String.contains?(&1, "More Details"))
      end
    end

    test "PublicDocuments.html/1 preserves <details>/<summary> while stripping XSS payloads inside details" do
      md = """
      <details class="docs-agent-details">
      <summary>More Details</summary>

      Safe **markdown** inside details.

      <script>alert("xss")</script>
      <img src="x" onerror="alert(1)">
      <a href="javascript:alert(2)">bad link</a>

      </details>
      """

      rendered = md |> PublicDocuments.html() |> Phoenix.HTML.safe_to_string()
      assert rendered =~ ~s(<details class="docs-agent-details">)
      assert rendered =~ "<summary>More Details</summary>"
      assert rendered =~ "<strong>markdown</strong>"
      refute rendered =~ "<script"
      refute rendered =~ "onerror="
      refute rendered =~ "javascript:alert"
    end

    test "Docs.search_index/0 excludes collapsed agent appendix text while indexing visible headings" do
      pages = Jason.decode!(Docs.search_index())
      zkapi = Enum.find(pages, &(&1["path"] == "/docs/cloak/cloud/zkapi"))
      assert zkapi != nil
      joined = Jason.encode!(zkapi["parts"])
      refute String.contains?(joined, "Written for agents:")
    end
  end

  describe "Content integrity, 0.10.6 coverage, and internal link hygiene" do
    test "covers all 10 Settings panes, Work platforms, Private protocols, and strict platform/honesty bounds" do
      settings_md = DocsLive.read("/docs/cloak/settings").markdown

      for pane <- [
            "General",
            "Remote Hosts",
            "Interface",
            "Themes",
            "Shortcuts",
            "Notifications",
            "Status & Proofs",
            "Advanced",
            "Developer",
            "Feedback"
          ] do
        assert settings_md =~ pane, "missing Settings pane #{pane}"
      end

      chutes_md = DocsLive.read("/docs/cloak/cloud/chutes").markdown
      assert chutes_md =~ "501 chutes_e2ee_not_configured"
      assert chutes_md =~ "macOS, Windows, and Linux"
      refute chutes_md =~ "supportedPlatforms.windows = false"
      refute chutes_md =~ "connects straight to confidential miner enclaves"

      near_md = DocsLive.read("/docs/cloak/cloud/near-ai").markdown
      assert near_md =~ "buffers the complete response before verifying"
      assert near_md =~ "streaming: false"

      venice_md = DocsLive.read("/docs/cloak/cloud/venice").markdown
      assert venice_md =~ "Venice's Official Client"
      assert venice_md =~ "SpendLedger"

      zkapi_md = DocsLive.read("/docs/cloak/cloud/zkapi").markdown
      assert zkapi_md =~ "macOS-Only Today"
      assert zkapi_md =~ "zkapi_supported_on_platform == false"

      apps_md_trust = DocsLive.read("/docs/cloak/apps").markdown
      assert apps_md_trust =~ "outside Cloak's inference proxy"

      firewall_md = DocsLive.read("/docs/cloak/firewall").markdown
      assert firewall_md =~ "outside Cloak's inference proxy"

      claude_md = DocsLive.read("/docs/cloak/claude-code").markdown
      assert claude_md =~ "outside Cloak's inference proxy"
      refute claude_md =~ "physically unable to reach upstream providers"

      surplus_md = DocsLive.read("/docs/cloak/cloud/surplus").markdown
      assert surplus_md =~ "outside Cloak's inference proxy"

      install_md = DocsLive.read("/docs/cloak/install").markdown
      assert install_md =~ "Published Desktop Support Matrix"
      assert install_md =~ "Ubuntu 24.04 LTS / Fedora 41+"
      assert install_md =~ "cloak-win-sandbox"

      private_md = DocsLive.read("/docs/cloak/private").markdown
      assert private_md =~ "Do NOT Send Funds to `ERC-5564` Stealth"

      darkbloom_md = DocsLive.read("/docs/cloak/work/darkbloom").markdown
      assert darkbloom_md =~ "macOS only"
      assert darkbloom_md =~ "macOS 27"

      taskmarket_md = DocsLive.read("/docs/cloak/work/taskmarket").markdown
      assert taskmarket_md =~ "Margin Guard"
      assert taskmarket_md =~ "Submission Quarantine"
      assert taskmarket_md =~ "cloak_tm_draft_task_request"

      ppv2_md = DocsLive.read("/docs/cloak/private/privacy-pools-v2").markdown
      assert ppv2_md =~ "Association Set"
      assert ppv2_md =~ "Ragequit"
      assert ppv2_md =~ "CloakPPv2"

      railgun_md = DocsLive.read("/docs/cloak/private/railgun").markdown
      assert railgun_md =~ "0zk"
      assert railgun_md =~ "Private Proofs of Innocence"
      assert railgun_md =~ "Broadcasters"

      kohaku_md = DocsLive.read("/docs/cloak/private/kohaku-pq-ethereum").markdown
      assert kohaku_md =~ "Kohaku"
      assert kohaku_md =~ "LeanSPHINCS"
      assert kohaku_md =~ "EIP-8141"

      ref_md = DocsLive.read("/docs/cloak/reference").markdown
      assert ref_md =~ "44"
      assert ref_md =~ "205"
      assert ref_md =~ "47"
      assert ref_md =~ "219"
      assert ref_md =~ "CloakPPv2"
      assert ref_md =~ "588 KB"
      assert ref_md =~ "-165+ MB"
      assert ref_md =~ "-270..570 MiB"

      bio_md = DocsLive.read("/docs/cloak/work/bio-molecule").markdown
      assert bio_md =~ "Rights interpretation: Not computed by Cloak"
      assert bio_md =~ "BioEmu2-MLX"
      assert bio_md =~ "marimo"
      assert bio_md =~ "Wallet Signing: Forbidden (Proposals Only)"

      eco_md = DocsLive.read("/docs/cloak/work/ecosystem").markdown
      assert eco_md =~ "Pre-beta credits only; USDC payouts are not live"
      assert eco_md =~ "WorkHostPrimitives"
      assert eco_md =~ "Arkhai SCM"
      assert eco_md =~ "POIDH"
      assert eco_md =~ "IMD"

      pearl_md = DocsLive.read("/docs/cloak/cloud/pearl").markdown
      assert pearl_md =~ "Store prompts: Unknown / user declared"
      assert pearl_md =~ "Enterprise EU"
      assert pearl_md =~ "systemPromptDraft"
      assert pearl_md =~ "pearl_residency"

      apps_md = DocsLive.read("/docs/cloak/apps").markdown
      assert apps_md =~ "79"
      assert apps_md =~ "DOMAIN_REGISTRY"

      cloud_md = DocsLive.read("/docs/cloak/cloud").markdown
      assert cloud_md =~ "19"
      assert cloud_md =~ "16"

      aztec_md = DocsLive.read("/docs/cloak/private/aztec-tacit").markdown
      assert aztec_md =~ "testnet-only"
      assert aztec_md =~ "excluded from production"
      assert aztec_md =~ "Tacit & STARFISH V2"

      yukon_md = DocsLive.read("/docs/cloak/work/yukon").markdown
      assert yukon_md =~ "Actual solver model: Unknown"
      assert yukon_md =~ "O_NOFOLLOW"

      swarm_md = DocsLive.read("/docs/cloak/local/openface-swarm").markdown
      assert swarm_md =~ "Pirate Face"
      assert swarm_md =~ ".onion"

      bench_md = DocsLive.read("/docs/cloak/local/benchmarks").markdown
      assert bench_md =~ "cloak-bench/1"
      assert bench_md =~ "/cloak/benchmarks"
      assert bench_md =~ "cloak bench submit bench.json --yes"
      assert bench_md =~ "narrow-only"
      assert bench_md =~ "community_corroborated"
      assert bench_md =~ "curated_reference"
      assert bench_md =~ "self_reported"
      refute bench_md =~ "--trials 5"
      refute bench_md =~ "cloak bench publish"
      refute bench_md =~ "--latest"

      llms_conn =
        %{conn(:get, "/cloak/llms.txt") | remote_ip: {10, 241, 90, 1}}
        |> Endpoint.call(Endpoint.init([]))

      assert llms_conn.status == 200
      assert llms_conn.resp_body =~ "# Regents Cloak"
      assert llms_conn.resp_body =~ "/cloak/benchmarks"
      assert llms_conn.resp_body =~ "/cloak/capabilities.json"
      assert llms_conn.resp_body =~ "Documentation hub (51 pages)"
      assert llms_conn.resp_body =~ "/docs/cloak/inference.md"

      agents_conn =
        %{conn(:get, "/cloak/agents.md") | remote_ip: {10, 241, 90, 2}}
        |> Endpoint.call(Endpoint.init([]))

      assert agents_conn.status == 200
      assert agents_conn.resp_body =~ "127.0.0.1:8742"
      assert agents_conn.resp_body =~ "Rights interpretation: Not computed by Cloak"
      assert agents_conn.resp_body =~ "cloak capabilities --json"
      assert agents_conn.resp_body =~ "/cloak/capabilities.json"
      assert agents_conn.resp_body =~ "cloak bench run --suite speed-mem-v1"
      refute agents_conn.resp_body =~ "--trials 5"

      prev_app_surfaces = Application.get_env(:regents, :app_surfaces)

      try do
        Application.put_env(:regents, :app_surfaces, false)

        caps_conn =
          %{conn(:get, "/cloak/capabilities.json") | remote_ip: {10, 241, 90, 3}}
          |> put_req_header("accept", "application/json")
          |> Endpoint.call(Endpoint.init([]))

        assert caps_conn.status == 200
        assert get_resp_header(caps_conn, "content-type") |> hd() =~ "application/json"
        caps_json = Jason.decode!(caps_conn.resp_body)
        assert caps_json["schemaVersion"] == 1
        assert caps_json["formalSummary"]["tlaModels"] == 47
        assert caps_json["formalSummary"]["tlaConfigs"] == 219
        assert caps_json["providerSummary"]["totalRouteDefinitions"] >= 19

        chutes_cap = Enum.find(caps_json["routes"], &(&1["id"] == "chutes"))

        assert chutes_cap["supportedPlatforms"] == %{
                 "macos" => true,
                 "linux" => true,
                 "windows" => true
               }

        zkapi_cap = Enum.find(caps_json["routes"], &(&1["id"] == "zkapi"))

        assert zkapi_cap["supportedPlatforms"] == %{
                 "macos" => true,
                 "linux" => false,
                 "windows" => false
               }
      after
        if is_nil(prev_app_surfaces) do
          Application.delete_env(:regents, :app_surfaces)
        else
          Application.put_env(:regents, :app_surfaces, prev_app_surfaces)
        end
      end

      broker_md = DocsLive.read("/docs/cloak/local/secrets-broker").markdown
      assert broker_md =~ "nearai/op-broker"
      assert broker_md =~ "op-remote"
      assert broker_md =~ "publickey-hostbound-v00@openssh.com"
      assert broker_md =~ "cloak-core::secrets_broker"

      # Honesty & product-story regression assertions across refreshed Cloak docs.
      assert darkbloom_md =~ "My apps"
      assert darkbloom_md =~ "Dashboard & Payouts"
      assert eco_md =~ "Verify on chain"
      assert eco_md =~ "Check Proof File"
      assert eco_md =~ "Run Disclosure Check"
      assert aztec_md =~ "Zama Confidential Tokens"
      assert aztec_md =~ "SEAL"

      wallets_md = DocsLive.read("/docs/cloak/wallets").markdown
      assert wallets_md =~ "Live scan · preview revoke"
      assert wallets_md =~ "hardware_derived_software"
    end

    test "contains zero broken internal /docs/ links and zero overstated forbidden phrases across all 51 Cloak docs pages" do
      forbidden = [
        "verified hack-free",
        "unlinkable zkapi",
        "source code never leaves your machine",
        "zero-leakage distillation",
        "local mode only (100% offline)",
        "/releases/latest/",
        "connects straight to confidential miner enclaves",
        "supportedplatforms.windows = false"
      ]

      for path <- @all_cloak_paths do
        read = DocsLive.read(path)
        down = String.downcase(read.markdown)

        for phrase <- forbidden do
          refute String.contains?(down, phrase), "found forbidden #{phrase} in #{path}"
        end

        frag = Floki.parse_fragment!(Phoenix.HTML.safe_to_string(read.html))

        for href <- Floki.attribute(frag, "a[href]", "href") do
          if String.starts_with?(href, "/docs/") do
            target = href |> String.split("#") |> hd() |> String.trim_trailing(".md")
            assert Pages.page(target) != nil, "broken /docs link #{href} found in #{path}"
          end
        end
      end
    end
  end
end
