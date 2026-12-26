defmodule RegentsWeb.CloakHardeningTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Cloak, Docs, Endpoint, ProductDirectory, PublicDocuments, SearchLive}
  alias RegentsWeb.Cloak.CloakLive

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    # Exercise the pinned fallbacks even when a newer release is already cached.
    table = :regents_cloak_metadata_cache
    Regents.EtsOwner.ensure_table(table)
    refresh = [:latest_release_refresh_at, :platform_releases_refresh_at]
    keys = [:latest_release, :platform_releases_live, :platform_releases_etag | refresh]
    saved = Enum.flat_map(keys, &:ets.take(table, &1))
    now = System.monotonic_time(:millisecond)
    :ets.insert(table, Enum.map(refresh, &{&1, now}))

    on_exit(fn ->
      Regents.EtsOwner.ensure_table(table)
      Enum.each(keys, &:ets.delete(table, &1))
      :ets.insert(table, saved)
    end)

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

  describe "A1: Immutable release tag & checksums" do
    test "fallback release pins DMG, SHA256SUMS.txt, release page, and hash to one immutable tag" do
      rel = Cloak.fallback_release(:mac)

      assert Regex.match?(~r/\A\d+\.\d+\.\d+-\d+\z/, rel.tag)
      refute String.contains?(String.downcase(rel.tag), "latest")

      assert rel.dmg_url ==
               "https://github.com/regents-ai/cloak/releases/download/#{rel.tag}/#{rel.dmg_filename}"

      assert rel.sums_url ==
               "https://github.com/regents-ai/cloak/releases/download/#{rel.tag}/SHA256SUMS.txt"

      assert rel.release_url == "https://github.com/regents-ai/cloak/releases/tag/#{rel.tag}"
      assert Cloak.download_url(rel) == rel.dmg_url
      assert Regex.match?(~r/\A[0-9a-f]{64}\z/, rel.dmg_sha256)

      refute String.contains?(rel.dmg_url, "/releases/latest/")
      refute String.contains?(rel.sums_url, "/releases/latest/")
      refute String.contains?(rel.release_url, "/releases/latest/")
    end

    test "parse_release_checksums/1 accepts valid immutable tag metadata and rejects moving/malformed payloads" do
      valid_hash = String.duplicate("a", 64)

      assert {:ok, parsed} =
               Cloak.parse_release_checksums(%{
                 "tag" => "0.2.8-310",
                 "release" => "0.2.8",
                 "dmg_filename" => "Regents-Cloak-0.2.8-310.dmg",
                 "dmg_sha256" => String.upcase(valid_hash),
                 "team_id" => "367G3Z7G3J"
               })

      assert parsed.dmg_url ==
               "https://github.com/regents-ai/cloak/releases/download/0.2.8-310/Regents-Cloak-0.2.8-310.dmg"

      assert parsed.sums_url ==
               "https://github.com/regents-ai/cloak/releases/download/0.2.8-310/SHA256SUMS.txt"

      assert parsed.release_url == "https://github.com/regents-ai/cloak/releases/tag/0.2.8-310"
      assert parsed.dmg_sha256 == valid_hash

      assert :error =
               Cloak.parse_release_checksums(%{
                 "tag" => "latest",
                 "release" => "0.2.8",
                 "dmg_filename" => "Regents-Cloak-0.2.8.dmg",
                 "dmg_sha256" => valid_hash
               })

      assert :error =
               Cloak.parse_release_checksums(%{
                 "tag" => "../evil",
                 "release" => "0.2.8",
                 "dmg_filename" => "Regents-Cloak-0.2.8.dmg",
                 "dmg_sha256" => valid_hash
               })

      assert :error =
               Cloak.parse_release_checksums(%{
                 "tag" => "0.2.8-310",
                 "release" => "0.2.8",
                 "dmg_filename" => "../../bad.dmg",
                 "dmg_sha256" => valid_hash
               })

      assert :error =
               Cloak.parse_release_checksums(%{
                 "tag" => "0.2.8-310",
                 "release" => "0.2.8",
                 "dmg_filename" => "Regents-Cloak-0.2.8-310.dmg",
                 "dmg_sha256" => "not-a-sha256"
               })
    end

    test "Cloak Markdown and install Markdown never emit /releases/latest/ links" do
      rel = Cloak.release_checksums()
      cloak_md = Cloak.markdown()
      hub_md = Cloak.download_hub_markdown()
      install_md = Cloak.install_markdown()

      refute String.contains?(hub_md, "/releases/latest/")
      assert String.contains?(hub_md, rel.tag)
      assert String.contains?(hub_md, rel.dmg_sha256)
      assert String.contains?(hub_md, "# Download Regents Cloak")

      mac_beta = Cloak.mac_beta_release()
      assert mac_beta.tag == "#{mac_beta.version}-#{mac_beta.build}"
      assert mac_beta.dmg_filename == "Regents-Cloak-#{mac_beta.tag}.dmg"
      assert String.contains?(hub_md, mac_beta.dmg_size_label)
      assert Regex.match?(~r/\A[0-9a-f]{64}\z/, mac_beta.dmg_sha256)
      assert String.contains?(hub_md, mac_beta.tag)
      assert String.contains?(hub_md, mac_beta.dmg_sha256)
      assert String.contains?(hub_md, mac_beta.feed_url)

      win = Cloak.windows_beta_release()
      assert win.tag == "windows-#{win.version}"
      assert Regex.match?(~r/\A[0-9a-f]{64}\z/, win.exe_sha256)
      assert Regex.match?(~r/\A[0-9a-f]{64}\z/, win.msi_sha256)
      assert String.contains?(hub_md, win.tag)
      assert String.contains?(hub_md, win.exe_url)
      assert String.contains?(hub_md, win.exe_sha256)

      lin = Cloak.linux_beta_release()
      assert lin.tag == "linux-#{lin.version}"
      assert String.contains?(hub_md, lin.tag)
      assert String.contains?(hub_md, lin.deb_x64_url)
      assert String.contains?(hub_md, lin.deb_x64_sha256)
      assert String.contains?(hub_md, lin.rpm_x64_url)
      assert String.contains?(hub_md, lin.appimage_x64_url)
      assert String.contains?(hub_md, lin.deb_arm64_url)
      assert String.contains?(hub_md, lin.rpm_arm64_url)

      assert String.contains?(hub_md, "Windows 11")
      refute String.contains?(hub_md, "26 MB")
      refute String.contains?(cloak_md, "26 MB")
      refute String.contains?(install_md, "26 MB")
      refute String.contains?(install_md, "~112 MB")
      assert String.contains?(install_md, mac_beta.dmg_size_label)

      releases = Cloak.platform_releases(rel)
      assert Map.keys(releases) |> Enum.sort() == ~w(linux mac windows)

      assert Enum.all?(releases, fn
               {"mac", r} -> r.channel == "Stable"
               {_, r} -> r.channel == "Beta"
             end)

      hub_html = render_component(&CloakLive.download_hub/1, checksums: rel)
      assert hub_html =~ "Download Cloak"
      assert hub_html =~ "cloak-hub-hero-cta"
      assert hub_html =~ "Free, open-source app (MIT). Optional cloud services charge for usage."
      assert hub_html =~ "What to expect on first run"
      assert hub_html =~ "Use offline Local AI"
      assert hub_html =~ "Connect an existing AI tool"
      assert hub_html =~ "macOS"
      assert hub_html =~ "Windows"
      assert hub_html =~ "Windows 11"
      assert hub_html =~ win.exe_url
      assert hub_html =~ win.msi_url
      assert hub_html =~ win.release_url
      assert hub_html =~ "Linux"
      assert hub_html =~ "cloak-hub-linux-arch-x64"
      assert hub_html =~ "cloak-hub-linux-arch-arm64"
      assert hub_html =~ lin.deb_x64_url
      assert hub_html =~ lin.rpm_x64_url
      assert hub_html =~ lin.appimage_x64_url
      assert hub_html =~ lin.rpm_arm64_url
      assert hub_html =~ "AppImage is x64 only"
      assert hub_html =~ lin.release_url
      refute hub_html =~ "In development"
      assert hub_html =~ "Homebrew"
      assert hub_html =~ "Did I obtain the intended release?"
      assert hub_html =~ "What happens to my requests?"
      assert hub_html =~ "What protection applies to my existing tools?"
      assert hub_html =~ "50 TLA+ formal models"
      assert hub_html =~ "/cloak/download/mac"
      assert hub_html =~ "/cloak/install#verify"
      refute hub_html =~ "/releases/latest/"

      updates_html =
        render_component(&CloakLive.download_hub/1,
          checksums: rel,
          modal: :updates,
          modal_platform: "Windows"
        )

      assert updates_html =~ "cloak-hub-updates-modal"
      assert updates_html =~ "Get Windows release updates"
      assert updates_html =~ "subscribe_cloak_updates"

      refute String.contains?(cloak_md, "/releases/latest/")
      refute String.contains?(install_md, "/releases/latest/")
      assert String.contains?(cloak_md, rel.dmg_url)
      assert String.contains?(cloak_md, rel.sums_url)
      assert String.contains?(install_md, rel.dmg_url)
      assert String.contains?(install_md, rel.sums_url)
      assert String.contains?(install_md, rel.dmg_sha256)
    end
  end

  describe "A2: /app Markdown 200" do
    test "GET /app with Accept: text/markdown returns 200 public Markdown directory" do
      original = Application.get_env(:regents, :app_surfaces)
      Application.put_env(:regents, :app_surfaces, true)

      on_exit(fn ->
        if is_nil(original),
          do: Application.delete_env(:regents, :app_surfaces),
          else: Application.put_env(:regents, :app_surfaces, original)
      end)

      conn =
        conn(:get, "/app")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert [content_type | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(content_type, "text/markdown")

      assert Enum.any?(
               get_resp_header(conn, "vary"),
               &String.contains?(String.downcase(&1), "accept")
             )

      assert String.contains?(conn.resp_body, "# Regents Labs — App Overview")
      assert String.contains?(conn.resp_body, "Cloak")
      assert String.contains?(conn.resp_body, "/api/v1/products")

      meta = PublicDocuments.metadata("/app", "Overview", "Test")
      assert meta.markdown? == true
    end
  end

  describe "A3 & A5: Shared Cloak taxonomy, version sync, and honest privacy boundaries" do
    test "/api/v1/products/cloak derives the four modes and live version from RegentsWeb.Cloak and conforms to OpenAPI Product schema" do
      rel = Cloak.release_checksums()
      {:ok, entry} = ProductDirectory.fetch("cloak")

      assert entry.slug == "cloak"
      assert entry.headline == Enum.join(Cloak.heading(), " ")
      assert entry.summary == Cloak.subtitle()
      assert String.contains?(entry.kicker, Cloak.version_label(rel))
      assert String.contains?(entry.launch_notice, rel.tag)

      assert Enum.map(entry.cards, & &1.name) == [
               "Local AI",
               "Private Cloud AI",
               "P2P, Onchain and AI Apps",
               "Desktop Wallet"
             ]

      schema =
        PublicDocuments.openapi()
        |> get_in(["components", "schemas", "Product"])

      allowed_keys = schema |> Map.fetch!("properties") |> Map.keys() |> MapSet.new()
      required_keys = schema |> Map.fetch!("required") |> MapSet.new()
      entry_keys = entry |> Map.keys() |> Enum.map(&Atom.to_string/1) |> MapSet.new()

      assert MapSet.subset?(required_keys, entry_keys)
      assert MapSet.subset?(entry_keys, allowed_keys)

      # Verify HTTP JSON endpoint returns the exact synchronized payload
      conn =
        conn(:get, "/api/v1/products/cloak")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      product_json = Map.fetch!(body, "product")

      assert Enum.map(product_json["cards"], & &1["name"]) == [
               "Local AI",
               "Private Cloud AI",
               "P2P, Onchain and AI Apps",
               "Desktop Wallet"
             ]

      assert String.contains?(product_json["kicker"], Cloak.version_label(rel))
    end

    test "Cloak landing does not promote Post-Math" do
      html = render_component(&CloakLive.page/1, %{})

      assert String.contains?(html, ~s(id="cloak-heading"))
      assert String.contains?(html, ~s(id="cloak-download"))
      refute String.contains?(String.downcase(html), "post-math")
      refute String.contains?(html, "ML-DSA-65")
      refute String.contains?(html, "/patchbay/validate?tab=crypto")
    end

    test "CloakLive HTML renders pinned tag links, CopyCommand fallback hooks, and honest privacy layers" do
      rel = Cloak.release_checksums()

      page_html = render_component(&CloakLive.page/1, %{})

      download_html =
        render_component(&CloakLive.download/1, %{
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: "",
          release_tag: rel.tag
        })

      install_html = render_component(&CloakLive.install/1, %{})

      for html <- [page_html, download_html, install_html] do
        refute String.contains?(html, "/releases/latest/")
        assert String.contains?(html, ~s(phx-hook="CopyCommand"))
        refute String.contains?(html, ~s(phx-hook=".CopyCommand"))
        refute String.contains?(html, ~s(phx-hook=".CopyDownloadCommand"))
      end

      for html <- [download_html, install_html] do
        assert String.contains?(html, rel.sums_url)
        assert String.contains?(html, rel.dmg_sha256)
      end

      assert String.contains?(page_html, ~s(href="/cloak/install"))
      assert String.contains?(download_html, ~s(data-download-url="#{rel.dmg_url}"))
      assert String.contains?(download_html, ~s(href="#{rel.dmg_url}"))
      assert String.contains?(page_html, "Private Data Mask")
      assert String.contains?(page_html, "NewmeanPII")
      assert String.contains?(page_html, "Local Mode")
      refute String.contains?(page_html, "not yet neural NER")
    end

    test "Cloak landing Markdown, docs reference, wallets doc, and product directory separate privacy layers honestly" do
      rel = Cloak.release_checksums()
      version = Cloak.version_label(rel)
      cloak_md = Cloak.markdown()
      ref_md = Docs.markdown(Docs.Pages.page("/docs/cloak/reference"))
      wallets_md = Docs.markdown(Docs.Pages.page("/docs/cloak/wallets"))
      {:ok, product} = ProductDirectory.fetch("cloak")

      for text <- [cloak_md, ref_md] do
        assert String.contains?(text, "Local Rewriter")
        assert String.contains?(text, "Universal Privacy Shield")
        assert String.contains?(text, "NewmeanPII")
        assert String.contains?(text, "degraded-regex-only")
        assert String.contains?(text, "Local Mode only")
        refute String.contains?(text, "not yet neural NER")
      end

      assert String.contains?(ref_md, version)
      assert String.contains?(ref_md, rel.tag)
      assert String.contains?(ref_md, rel.sums_url)
      assert String.contains?(wallets_md, version)
      assert String.contains?(wallets_md, rel.tag)
      refute String.contains?(ref_md, "v0.2.6 Beta")
      refute String.contains?(wallets_md, "v0.2.6 Beta")

      joined_product = Jason.encode!(product)
      assert String.contains?(joined_product, "Local Rewriter")
      assert String.contains?(joined_product, "Universal Privacy Shield")
      assert String.contains?(joined_product, "NewmeanPII")
      assert String.contains?(joined_product, "degraded-regex-only")
      assert String.contains?(joined_product, "Local Mode only")
      refute String.contains?(joined_product, "not yet neural NER")
    end

    test "Cloak v0.6.0 copy stays grounded in published features across HTML, docs, /about, and /llms.txt" do
      page_html = render_component(&CloakLive.page/1, %{})
      page_down = String.downcase(page_html)

      for required <- [
            "One app for local AI,",
            "confidential AI, and",
            "agent-native P2P.",
            "82 integrations for your local agent to thrive",
            "Inspired by Vitalik",
            "Grok Build",
            "Quote the renewal clause",
            "Darkbloom Earn",
            "Antseed",
            "RAILGUN",
            "Privacy Pools v2",
            "Shielded wallets need separate backups",
            "Private Cloud",
            "Anthropic &amp; OpenAI",
            "Claude Code",
            "OpenCode",
            "Goose",
            "Private Data Mask",
            "NewmeanPII",
            "Spend Guardrails",
            "Relay.link",
            "Trust &amp; Proofs",
            "Local Voice Notes",
            ".cloakvault",
            "Private AI starts here",
            ~s(href="/cloak/download")
          ] do
        assert String.contains?(page_html, required), "missing #{inspect(required)} on /cloak"
      end

      for moved_off_landing <- [
            ~s(id="cloak-copy-claude"),
            ~s(id="cloak-copy-curl"),
            ~s(id="first-five-minutes"),
            ~s(id="cloak-setup-quickstart")
          ] do
        refute String.contains?(page_html, moved_off_landing),
               "expected #{inspect(moved_off_landing)} to live in Docs, not /cloak"
      end

      for excluded <- [
            ~s(href="/mobile"),
            "56–64 tok/s",
            "not yet neural ner",
            "tinfoil",
            "firecrawl",
            "your agents want privacy"
          ] do
        refute String.contains?(page_down, excluded), "unexpected #{inspect(excluded)} on /cloak"
      end

      about_md = PublicDocuments.document("/about").markdown
      ref_md = Docs.markdown(Docs.Pages.page("/docs/cloak/reference"))
      claude_code_md = Docs.markdown(Docs.Pages.page("/docs/cloak/claude-code"))
      wallets_md = Docs.markdown(Docs.Pages.page("/docs/cloak/wallets"))
      meta = PublicDocuments.page("/cloak")

      assert String.contains?(claude_code_md, "ANTHROPIC_BASE_URL")
      assert String.contains?(claude_code_md, "http://127.0.0.1:8742/v1/chat/completions")
      assert String.contains?(claude_code_md, "cloak crypto-status")
      assert String.contains?(claude_code_md, "400 secret_blocked")
      assert String.contains?(claude_code_md, "CloudRequestInspectorSheet")
      assert String.contains?(ref_md, "Direct Cloud AI vs. With Cloak")

      assert String.contains?(
               Docs.markdown(Docs.Pages.page("/docs/cloak")),
               "inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)"
             )

      llms_conn =
        conn(:get, "/llms.txt")
        |> put_req_header("accept", "text/plain")
        |> Endpoint.call(Endpoint.init([]))

      assert llms_conn.status == 200
      llms_md = llms_conn.resp_body

      for text <- [about_md, llms_md, ref_md, wallets_md] do
        refute String.contains?(String.downcase(text), "not yet neural ner")
      end

      assert String.contains?(about_md, "Universal Privacy Shield")
      assert String.contains?(llms_md, "Universal Privacy Shield")
      assert String.contains?(ref_md, "503 neural_pii_unavailable")
      assert String.contains?(ref_md, "503 spend_ledger_corrupted")
      assert String.contains?(wallets_md, ".cloakvault")
      assert String.contains?(wallets_md, "5042")

      cloak_desc = Keyword.fetch!(meta, :page_description)

      assert cloak_desc ==
               "Run AI locally on Mac, Windows, and Linux. Choose what you share with the cloud. Connect your agents directly with others."

      assert String.length(cloak_desc) <= 165

      assert Keyword.fetch!(meta, :page_title) == "Cloak"

      # Canonical Security Profiles only; zero legacy profile drift
      for text <- [page_html, Cloak.markdown(), ref_md, about_md, llms_md] do
        refute String.contains?(text, "Local Only + Downloads")
        refute String.contains?(text, "Anon Private Cloud")
      end

      assert String.contains?(page_html, "Cost &amp; payment methods")
      assert String.contains?(Cloak.markdown(), "## Cost & payment methods")
    end

    test "Cloak emits SoftwareApplication JSON-LD, serves /pricing HTML & Markdown, serves /docs/cloak/claude-code, and keeps sitemap clean" do
      rel = Cloak.release_checksums()
      sd = Cloak.structured_data(rel)
      software = Enum.find(sd["@graph"], &(&1["@type"] == "SoftwareApplication"))
      assert software != nil
      assert software["name"] == "Regents Cloak"
      assert software["alternateName"] == ["Cloak", "Cloak Incognito"]
      assert software["softwareVersion"] == "#{rel.release} Stable"
      assert software["license"] == "https://opensource.org/licenses/MIT"
      assert software["downloadUrl"] == Cloak.download_url(rel)
      assert software["offers"]["price"] == "0"
      assert "https://github.com/regents-ai/cloak" in software["sameAs"]

      for path <- ["/cloak", "/cloak/install", "/cloak/download/mac"] do
        resp =
          conn(:get, path)
          |> put_req_header("accept", "text/html")
          |> Endpoint.call(Endpoint.init([]))

        assert resp.status == 200
        assert resp.resp_body =~ ~s("@type":"SoftwareApplication")
        assert resp.resp_body =~ "Regents Cloak"
      end

      pricing_html =
        conn(:get, "/pricing")
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert pricing_html.status == 200
      assert pricing_html.resp_body =~ "Regents Cloak cost"

      pricing_md =
        conn(:get, "/pricing")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert pricing_md.status == 200
      assert pricing_md.resp_body =~ "Regents Cloak cost & payment methods"

      claude_doc = Docs.markdown(Docs.Pages.page("/docs/cloak/claude-code"))

      for required <- [
            "127.0.0.1:8742",
            "ANTHROPIC_AUTH_TOKEN",
            "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1",
            "8 MiB",
            "4,096",
            "Local Mac only",
            "/Applications/Cloak.app/Contents/MacOS/cloak",
            "secret_blocked",
            "X-Cloak-Privacy-Mode: degraded-regex-only"
          ] do
        assert String.contains?(claude_doc, required),
               "missing #{inspect(required)} in /docs/cloak/claude-code"
      end

      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/pricing</loc>"
      assert sitemap =~ "/docs/cloak/claude-code</loc>"
      refute sitemap =~ "/autolaunch/docs</loc>"
      assert sitemap =~ "/docs/autolaunch</loc>"

      # Every URL in sitemap carries a real <lastmod> date
      urls = Regex.scan(~r/<url>.*?<\/url>/, sitemap) |> List.flatten()
      assert length(urls) > 20
      assert Enum.all?(urls, &String.contains?(&1, "<lastmod>"))

      assert PublicDocuments.metadata("/autolaunch/docs", "Docs", "Desc").canonical =~
               "/docs/autolaunch"
    end
  end

  describe "A6: Search ranking and /capabilities.json private_write_available parity" do
    test "searching Cloak from /app ranks /cloak first and /patchbay/cloak second ahead of docs" do
      {:ok, docs_hits} = Docs.search_matches("Cloak")
      ranked = SearchLive.rank("Cloak", "regents", docs_hits)

      assert [first, second | _rest] = ranked
      assert first.path == "/cloak"
      assert first.label == "Cloak"
      assert second.path == "/patchbay/cloak"

      top_four = Enum.take(ranked, 4)
      assert Enum.all?(top_four, &(&1.product == "cloak" or &1.path == "/patchbay/cloak"))
    end

    test "searching Cloak from /patchbay ranks /patchbay/cloak first and /cloak second" do
      {:ok, docs_hits} = Docs.search_matches("Cloak")
      ranked = SearchLive.rank("Cloak", "patchbay", docs_hits)

      assert [first, second | _rest] = ranked
      assert first.path == "/patchbay/cloak"
      assert second.path == "/cloak"
    end

    test "GET /capabilities.json private_write_available matches actual tool flags" do
      conn =
        conn(:get, "/capabilities.json")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)

      has_private_write? =
        Enum.any?(body["tools"], fn tool ->
          (tool["state_changing"] == true or tool["effect"] == "write") and
            tool["authentication"] != "public"
        end)

      assert has_private_write? == true
      assert body["private_write_available"] == true
    end

    test "GET /changelog/cloak serves Mac 0.10.8 Beta (774) through 0.10.0 Beta (636) and legacy 0.9.x/0.8.x/0.7.x releases in HTML and Markdown" do
      html_conn =
        conn(:get, "/changelog/cloak")
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert html_conn.status == 200
      assert html_conn.resp_body =~ "Mac 0.11.5 Stable (1517)"
      assert html_conn.resp_body =~ "Windows &amp; Linux 0.11.5 Beta"
      assert html_conn.resp_body =~ "Mac 0.11.4 Stable (1496)"
      assert html_conn.resp_body =~ "Windows &amp; Linux 0.11.4 Beta"
      assert html_conn.resp_body =~ "Mac 0.11.3 Stable (1474)"
      assert html_conn.resp_body =~ "Windows &amp; Linux 0.11.3 Beta"
      assert html_conn.resp_body =~ "Mac 0.11.2 Stable (1414)"
      assert html_conn.resp_body =~ "Mac 0.11.2 Beta (1398)"
      assert html_conn.resp_body =~ "DeepSeek-V4.1-Flash-1214"
      assert html_conn.resp_body =~ "Mac 0.11.1 Stable (1277)"
      assert html_conn.resp_body =~ "Mac 0.11.0 Beta (1188)"
      assert html_conn.resp_body =~ "Mac 0.11.0 Beta (985)"
      assert html_conn.resp_body =~ "Mac 0.10.10 Stable (919)"
      assert html_conn.resp_body =~ "Mac 0.10.8 Beta (774)"
      assert html_conn.resp_body =~ "Mac 0.10.7 Beta (743)"
      assert html_conn.resp_body =~ "Mac 0.10.6 Beta (728)"
      assert html_conn.resp_body =~ "Mac 0.10.5 Beta (722)"
      assert html_conn.resp_body =~ "Desktop 0.10.4 Beta (710)"
      assert html_conn.resp_body =~ "Desktop 0.10.3 Beta (683)"
      assert html_conn.resp_body =~ "Desktop 0.10.2 Beta (678)"
      assert html_conn.resp_body =~ "Mac 0.10.1 Beta (660)"
      assert html_conn.resp_body =~ "Mac 0.10.0 Beta (636)"
      assert html_conn.resp_body =~ "Qwen4-35B-A3B"
      assert html_conn.resp_body =~ "Private Data Mask"
      assert html_conn.resp_body =~ "Mac 0.9.6 Beta (594)"
      assert html_conn.resp_body =~ "Mac 0.9.5 Beta (584)"
      assert html_conn.resp_body =~ "Windows 0.9.4 Beta"
      assert html_conn.resp_body =~ "Linux 0.9.4 Beta"
      assert html_conn.resp_body =~ "Mac 0.9.4 Beta (570)"
      assert html_conn.resp_body =~ "Linux 0.9.1 Beta"
      assert html_conn.resp_body =~ "Windows 0.9.1 Beta"
      assert html_conn.resp_body =~ "Mac 0.9.3 Beta (553)"
      assert html_conn.resp_body =~ "Mac 0.9.2 Beta (548)"
      assert html_conn.resp_body =~ "Mac 0.9.1 Beta (535)"
      assert html_conn.resp_body =~ "Mac 0.9.0 Beta (517)"
      assert html_conn.resp_body =~ "Mac 0.8.0 Beta (502)"
      assert html_conn.resp_body =~ "Windows 0.7.3 Beta 1"
      assert html_conn.resp_body =~ "Mac 0.7.2 Beta (451)"
      assert html_conn.resp_body =~ "15 verified formal models (66 configs)"

      md_conn =
        conn(:get, "/changelog/cloak")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert md_conn.resp_body =~ "Mac 0.11.5 Stable (1517)"
      assert md_conn.resp_body =~ "Windows & Linux 0.11.5 Beta"
      assert md_conn.resp_body =~ "Mac 0.11.4 Stable (1496)"
      assert md_conn.resp_body =~ "Windows & Linux 0.11.4 Beta"
      assert md_conn.resp_body =~ "Mac 0.11.3 Stable (1474)"
      assert md_conn.resp_body =~ "Windows & Linux 0.11.3 Beta"
      assert md_conn.resp_body =~ "Mac 0.11.2 Stable (1414)"
      assert md_conn.resp_body =~ "Mac 0.11.2 Beta (1398)"
      assert md_conn.resp_body =~ "DeepSeek-V4.1-Flash-1214"
      assert md_conn.resp_body =~ "Mac 0.11.1 Stable (1277)"
      assert md_conn.resp_body =~ "Mac 0.11.0 Beta (1188)"
      assert md_conn.resp_body =~ "Mac 0.11.0 Beta (985)"
      assert md_conn.resp_body =~ "Mac 0.10.10 Stable (919)"
      assert md_conn.resp_body =~ "Mac 0.10.8 Beta (774)"
      assert md_conn.resp_body =~ "Mac 0.10.7 Beta (743)"
      assert md_conn.resp_body =~ "Mac 0.10.6 Beta (728)"
      assert md_conn.resp_body =~ "Mac 0.10.5 Beta (722)"
      assert md_conn.resp_body =~ "Desktop 0.10.4 Beta (710)"
      assert md_conn.resp_body =~ "Desktop 0.10.3 Beta (683)"
      assert md_conn.resp_body =~ "Desktop 0.10.2 Beta (678)"
      assert md_conn.resp_body =~ "Mac 0.10.1 Beta (660)"
      assert md_conn.resp_body =~ "Mac 0.10.0 Beta (636)"
      assert md_conn.resp_body =~ "Mac 0.9.6 Beta (594)"
      assert md_conn.resp_body =~ "Mac 0.9.5 Beta (584)"
      assert md_conn.resp_body =~ "Windows 0.9.4 Beta"
      assert md_conn.resp_body =~ "Linux 0.9.4 Beta"
      assert md_conn.resp_body =~ "Mac 0.9.4 Beta (570)"
      assert md_conn.resp_body =~ "Linux 0.9.1 Beta"
      assert md_conn.resp_body =~ "Windows 0.9.1 Beta"
      assert md_conn.resp_body =~ "Mac 0.9.3 Beta (553)"
      assert md_conn.resp_body =~ "Mac 0.9.2 Beta (548)"
      assert md_conn.resp_body =~ "Mac 0.9.1 Beta (535)"
      assert md_conn.resp_body =~ "Mac 0.9.0 Beta (517)"
      assert md_conn.resp_body =~ "Mac 0.8.0 Beta (502)"
      assert md_conn.resp_body =~ "Windows 0.7.3 Beta 1"
      assert md_conn.resp_body =~ "Mac 0.7.2 Beta (451)"
    end

    test "fallback Cloak releases match published checksums and /server.json links GitHub repository" do
      rel = Cloak.fallback_release(:mac)
      assert rel.tag == "0.11.10-1710"
      assert rel.release == "0.11.10"
      assert rel.channel == "Stable"

      assert rel.dmg_sha256 ==
               "2e619cce045bb2f015ebca64e49c60d53950bdb63c69ff78d53d6a5d385d254f"

      mac_beta = Cloak.mac_beta_release()
      assert mac_beta.version == "0.12.0-beta.1"
      assert mac_beta.build == "2581"
      assert mac_beta.channel == "Beta"
      assert mac_beta.tag == "0.12.0-beta.1-2581"

      assert mac_beta.dmg_sha256 ==
               "243f4f0ae718b2fc236cc8ebf7057395b23a9197451f589bd5644e0de8ec8f69"

      assert mac_beta.app_binary_sha256 ==
               "7d45f932bda52a8fd78ba444b3dbe0ac77a87b318931031ed6a3e52c64a5e86b"

      assert mac_beta.cdhash == "8708d6b2f7c8d46cbade341813747a0b2e0a3440"
      assert mac_beta.delta_filename == nil
      assert mac_beta.dmg_size_label == "133 MB"
      assert mac_beta.delta_size_label == nil
      assert mac_beta.feed_url =~ "beta-appcast.xml"

      win = Cloak.fallback_release(:windows)
      assert win.version == "0.11.5"
      assert win.channel == "Beta"
      assert win.tag == "windows-0.11.5"

      assert win.exe_sha256 ==
               "6c53bceb99fd6ec62b50e13208c4acd8e797724f64902771d314fa3f70b6fa24"

      assert win.msi_sha256 ==
               "8e6ef5b4ff2e73c31cf88b22138ba7cb3d34aae78bd0352307cf9a1d2e3a1ab2"

      assert win.update_feed_url =~ "windows/beta-update.json"

      lin = Cloak.fallback_release(:linux)
      assert lin.version == "0.11.5"
      assert lin.channel == "Beta"
      assert lin.tag == "linux-0.11.5"

      assert lin.deb_x64_sha256 ==
               "aaafdf9c6eda1d520d0110d8dbc7683045bd99ba65ae57b0ecdca4c2968272ae"

      assert lin.rpm_x64_sha256 ==
               "5e5c5fe55a824235b09511c1ea31b8a0d878255d0fec451af21cd7409fc66e48"

      assert lin.appimage_x64_sha256 ==
               "4d2648f9d5d8c9872a5b42ddf3bedc8aefaad7409e58d06ae244b4e8bd131437"

      assert lin.deb_arm64_sha256 ==
               "6913e0019c61ca541934800abcf163c25ac08e03778c7207d715bc9adb54c372"

      assert lin.rpm_arm64_sha256 ==
               "b32faa13b087a5f0423cec394e496d5a4efd59aa6d5daf2cf910cd2d102abbe6"

      current = Cloak.release_checksums()
      install_md = Cloak.install_markdown()
      assert install_md =~ current.tag
      assert install_md =~ current.dmg_sha256
      assert install_md =~ mac_beta.tag
      assert install_md =~ mac_beta.dmg_sha256
      assert install_md =~ mac_beta.cdhash

      conn =
        conn(:get, "/server.json")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["name"] == "io.github.regents-ai/regents"
      assert body["repository"]["url"] == "https://github.com/regents-ai/regents"
      assert body["repository"]["source"] == "github"
      assert Enum.any?(body["remotes"], &(&1["url"] =~ "/mcp/autolaunch"))
      assert Enum.any?(body["remotes"], &(&1["url"] =~ "/mcp/docs"))
    end

    test "Cloak only offers desktop apps on its download page and in Markdown" do
      android = Cloak.android_beta_release()
      assert android.tag == "v3.0.0-beta.9"
      assert Regex.match?(~r/\A[0-9a-f]{64}\z/, android.apk_sha256)
      ios = Cloak.ios_beta_release()
      assert ios.testflight_url == "https://testflight.apple.com/join/3m3VVGjF"

      assert Map.keys(Cloak.platform_releases()) |> Enum.sort() == ~w(linux mac windows)

      for os <- ["ios", "android"] do
        html = render_component(&CloakLive.download_hub/1, visitor_os: os)

        assert Regex.scan(~r/data-hub-os-btn="(\w+)"/, html, capture: :all_but_first) ==
                 [["mac"], ["windows"], ["linux"]]

        for text <- [html, Cloak.download_hub_markdown(), Cloak.markdown()] do
          refute text =~ android.apk_url
          refute text =~ android.apk_sha256
          refute text =~ android.release_url
          refute text =~ ios.testflight_url
          refute text =~ "TestFlight"
          refute text =~ "cloak-hub-qr"
          refute text =~ "iPhone"
          refute text =~ "Android"
        end
      end
    end

    test "Cloak and its release page match the download to the visitor’s OS" do
      cases = [
        {"Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0)", nil, "Download for Mac",
         "/cloak/download/mac", "Apple silicon, macOS 26+"},
        {"Mozilla/5.0 (Windows NT 10.0; Win64; x64)", ~s("Windows"), "Download for Windows",
         Cloak.windows_beta_release().exe_url, "Windows 11 x64"},
        {"Mozilla/5.0 (X11; Linux x86_64)", ~s("Linux"), "Download for Linux", "/cloak/download",
         "Ubuntu, Debian, Fedora, Arch), x64 &amp; ARM64"},
        {"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", nil, "Available for Desktop",
         "/cloak/download#platforms", "Mac, Windows, and Linux"},
        {"Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X)", nil, "Available for Desktop",
         "/cloak/download#platforms", "Mac, Windows, and Linux"},
        {"Mozilla/5.0 (Linux; Android 15; Pixel 9)", ~s("Android"), "Available for Desktop",
         "/cloak/download#platforms", "Mac, Windows, and Linux"}
      ]

      for {ua, ch_platform, expected_label, expected_href, expected_facts} <- cases,
          path <- ["/cloak", "/cloak/releases"] do
        req =
          conn(:get, path)
          |> put_req_header("accept", "text/html")
          |> put_req_header("user-agent", ua)

        req =
          if ch_platform,
            do: put_req_header(req, "sec-ch-ua-platform", ch_platform),
            else: req

        resp = Endpoint.call(req, Endpoint.init([]))
        assert resp.status == 200
        {:ok, doc} = Floki.parse_document(resp.resp_body)

        for selector <- ["#cloak-download", "#sheet .sheet__top .btn--primary"] do
          [link] = Floki.find(doc, selector)
          assert Floki.attribute(link, "href") == [expected_href]
          assert String.trim(Floki.text(link)) == expected_label
        end

        if path == "/cloak" do
          assert resp.resp_body =~ expected_facts
          assert resp.resp_body =~ "Other OS Versions"
          refute resp.resp_body =~ "Free macOS, Windows &amp; Linux app · MIT open source"
          assert resp.resp_body =~ ~s(id="cloak-hero-platforms")

          assert Regex.scan(~r/data-os-badge="(\w+)"/, resp.resp_body, capture: :all_but_first) ==
                   [["mac"], ["windows"], ["linux"]]

          refute resp.resp_body =~ "Download for iPhone"
          refute resp.resp_body =~ "Download for Android"
          assert resp.resp_body =~ "/images/cloak/cloak-app-tour.mp4"
          assert resp.resp_body =~ "/images/cloak/cloak-app-local.jpg"
          assert resp.resp_body =~ "cloak-stage-tab-local"
          assert resp.resp_body =~ "cloak-stage-tab-cloud"
          assert resp.resp_body =~ "cloak-stage-tab-work"
        end
      end
    end

    test "GET /cloak/capabilities.json serves synced capability manifest and Cloak docs enforce honesty boundaries" do
      resp =
        conn(:get, "/cloak/capabilities.json")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert resp.status == 200
      manifest = Jason.decode!(resp.resp_body)
      pinned = "priv/cloak/capability-manifest.v1.json" |> File.read!() |> Jason.decode!()
      assert manifest["schemaVersion"] == 2
      assert manifest["releases"] == pinned["releases"]
      assert manifest["releases"]["macos"]["channel"] == "stable"
      assert manifest["formalSummary"]["tlaModels"] == 50
      assert manifest["formalSummary"]["tlaConfigs"] == 233
      assert manifest["providerSummary"]["localRouteCount"] == 1
      assert manifest["providerSummary"]["totalRouteDefinitions"] >= 20

      assert Enum.any?(
               manifest["capabilities"],
               &(&1["id"] == "exact_effect_approval_binding_v3")
             )

      # Locked founder hero headline must stay intact.
      assert Cloak.heading() == [
               "One app for local AI,",
               "confidential AI, and",
               "agent-native P2P."
             ]

      # Flagship route stories section renders all 18 verified human+agent route stories with honest status bounds.
      page_html = render_component(&CloakLive.page/1, %{})
      assert page_html =~ ~s(id="cloak-route-stories")
      assert page_html =~ "What you can do in Cloak"
      assert Enum.count(Cloak.route_stories()) == 18

      for story <- Cloak.route_stories() do
        assert page_html =~ ~s(id="cloak-story-#{story.id}")
        assert page_html =~ story.title
        assert page_html =~ story.href
      end

      assert Cloak.markdown() =~ "## What you can do in Cloak"
      refute String.contains?(page_html, "ML-DSA-65")

      # New consolidation docs pages render cleanly with zero overstated claims.
      for path <- [
            "/docs/cloak/trust-and-receipts",
            "/docs/cloak/work/malibu",
            "/docs/cloak/work/arkhai",
            "/docs/cloak/work/imd",
            "/docs/cloak/work/poidh",
            "/docs/cloak/devices-and-mobile"
          ] do
        doc_resp =
          conn(:get, path)
          |> put_req_header("accept", "text/html")
          |> Endpoint.call(Endpoint.init([]))

        assert doc_resp.status == 200
        refute String.downcase(doc_resp.resp_body) =~ "zero-secret-leak proof"
        refute String.downcase(doc_resp.resp_body) =~ "lock-free c-abi"
        refute String.downcase(doc_resp.resp_body) =~ "zero third-party cloud"
      end
    end

    test "parse_github_releases/2 and parse_sha256sums/1 validate live Windows/Linux releases and reject malformed/draft/moving payloads" do
      sha_a = String.duplicate("a", 64)
      sha_b = String.duplicate("b", 64)
      sha_c = String.duplicate("c", 64)
      sha_d = String.duplicate("d", 64)
      sha_e = String.duplicate("e", 64)
      sha_f = String.duplicate("f", 64)
      sha_1 = String.duplicate("1", 64)

      sums =
        Cloak.parse_sha256sums("""
        #{sha_c}  Regents.Cloak_0.11.2_amd64.deb
        #{sha_d} *Regents.Cloak-0.11.2-1.x86_64.rpm
        #{sha_e}  Regents.Cloak_0.11.2_amd64.AppImage
        #{sha_f}  Regents.Cloak_0.11.2_arm64.deb
        #{sha_1}  Regents.Cloak-0.11.2-1.aarch64.rpm
        not-a-hash  ../evil.deb
        """)

      assert map_size(sums) == 5
      assert sums["Regents.Cloak_0.11.2_amd64.deb"] == sha_c
      assert sums["Regents.Cloak-0.11.2-1.x86_64.rpm"] == sha_d
      refute Map.has_key?(sums, "../evil.deb")

      payload = [
        %{
          "tag_name" => "windows-9.9.9",
          "draft" => true,
          "prerelease" => false,
          "assets" => [
            %{
              "name" => "Regents.Cloak_9.9.9_x64-setup.exe",
              "size" => 240_000_000,
              "digest" => "sha256:#{sha_a}"
            },
            %{
              "name" => "Regents.Cloak_9.9.9_x64_en-US.msi",
              "size" => 300_000_000,
              "digest" => "sha256:#{sha_b}"
            }
          ]
        },
        %{
          "tag_name" => "windows-0.11.2",
          "draft" => false,
          "prerelease" => true,
          "assets" => [
            %{
              "name" => "Regents.Cloak_0.11.2_x64-setup.exe",
              "size" => 246_454_087,
              "digest" => "sha256:#{String.upcase(sha_a)}",
              "browser_download_url" => "https://evil.example/setup.exe"
            },
            %{
              "name" => "Regents.Cloak_0.11.2_x64_en-US.msi",
              "size" => 307_130_368,
              "digest" => "sha256:#{sha_b}",
              "browser_download_url" => "https://evil.example/app.msi"
            }
          ]
        },
        %{
          "tag_name" => "linux-0.11.2",
          "draft" => false,
          "prerelease" => true,
          "assets" => [
            %{"name" => "Regents.Cloak_0.11.2_amd64.deb", "size" => 114_953_692},
            %{"name" => "Regents.Cloak-0.11.2-1.x86_64.rpm", "size" => 114_948_922},
            %{"name" => "Regents.Cloak_0.11.2_amd64.AppImage", "size" => 169_069_048},
            %{"name" => "Regents.Cloak_0.11.2_arm64.deb", "size" => 106_334_078},
            %{"name" => "Regents.Cloak-0.11.2-1.aarch64.rpm", "size" => 106_330_104}
          ]
        }
      ]

      assert {:ok, %{windows: win, linux: lin}} =
               Cloak.parse_github_releases(payload, %{"linux-0.11.2" => sums})

      assert win.tag == "windows-0.11.2"
      assert win.version == "0.11.2"
      assert win.channel == "Beta"
      assert win.exe_sha256 == sha_a
      assert win.msi_sha256 == sha_b
      assert win.exe_size_label == "235 MB"
      assert win.msi_size_label == "293 MB"

      assert win.exe_url ==
               "https://github.com/regents-ai/cloak/releases/download/windows-0.11.2/Regents.Cloak_0.11.2_x64-setup.exe"

      refute win.exe_url =~ "evil.example"
      refute win.exe_url =~ "/releases/latest/"

      assert lin.tag == "linux-0.11.2"
      assert lin.version == "0.11.2"
      assert lin.channel == "Beta"
      assert lin.deb_x64_sha256 == sha_c
      assert lin.rpm_x64_sha256 == sha_d
      assert lin.appimage_x64_sha256 == sha_e
      assert lin.deb_arm64_sha256 == sha_f
      assert lin.rpm_arm64_sha256 == sha_1
      assert lin.deb_x64_size_label == "110 MB"
      assert lin.appimage_x64_size_label == "161 MB"

      assert lin.deb_x64_url ==
               "https://github.com/regents-ai/cloak/releases/download/linux-0.11.2/Regents.Cloak_0.11.2_amd64.deb"

      for bad <- [
            [],
            [
              %{
                "tag_name" => "windows-latest",
                "draft" => false,
                "assets" => [
                  %{
                    "name" => "Regents.Cloak_0.11.2_x64-setup.exe",
                    "size" => 100,
                    "digest" => "sha256:#{sha_a}"
                  },
                  %{
                    "name" => "Regents.Cloak_0.11.2_x64_en-US.msi",
                    "size" => 100,
                    "digest" => "sha256:#{sha_b}"
                  }
                ]
              }
            ],
            [
              %{
                "tag_name" => "windows-0.11.2",
                "draft" => false,
                "assets" => [
                  %{
                    "name" => "../evil-setup.exe",
                    "size" => 100,
                    "digest" => "sha256:#{sha_a}"
                  },
                  %{
                    "name" => "Regents.Cloak_0.11.2_x64_en-US.msi",
                    "size" => 100,
                    "digest" => "sha256:#{sha_b}"
                  }
                ]
              }
            ],
            [
              %{
                "tag_name" => "windows-0.11.2",
                "draft" => false,
                "assets" => [
                  %{
                    "name" => "Regents.Cloak_0.11.2_x64-setup.exe",
                    "size" => 0,
                    "digest" => "sha256:#{sha_a}"
                  },
                  %{
                    "name" => "Regents.Cloak_0.11.2_x64_en-US.msi",
                    "size" => 100,
                    "digest" => "sha256:short"
                  }
                ]
              }
            ]
          ] do
        assert Cloak.parse_github_releases(bad) == :error
      end
    end

    test "ETag is never persisted or sent on parse failure, sums failure, or partial platform maps, and LiveView pushes updated Windows/Linux DOM diffs" do
      table = :regents_cloak_metadata_cache
      Regents.EtsOwner.ensure_table(table, [:named_table, :public, :set, read_concurrency: true])

      prev_cache = :ets.lookup(table, :platform_releases_live)
      prev_etag = :ets.lookup(table, :platform_releases_etag)

      sha = String.duplicate("a", 64)

      win_rel = %{
        "tag_name" => "windows-0.11.9",
        "draft" => false,
        "prerelease" => true,
        "assets" => [
          %{
            "name" => "Regents.Cloak_0.11.9_x64-setup.exe",
            "size" => 246_454_087,
            "digest" => "sha256:#{sha}"
          },
          %{
            "name" => "Regents.Cloak_0.11.9_x64_en-US.msi",
            "size" => 307_130_368,
            "digest" => "sha256:#{sha}"
          }
        ]
      }

      lin_rel = %{
        "tag_name" => "linux-0.11.9",
        "draft" => false,
        "prerelease" => true,
        "assets" => [
          %{
            "name" => "Regents.Cloak_0.11.9_amd64.deb",
            "size" => 114_953_692,
            "digest" => "sha256:#{sha}"
          },
          %{
            "name" => "Regents.Cloak-0.11.9-1.x86_64.rpm",
            "size" => 114_948_922,
            "digest" => "sha256:#{sha}"
          },
          %{
            "name" => "Regents.Cloak_0.11.9_amd64.AppImage",
            "size" => 169_069_048,
            "digest" => "sha256:#{sha}"
          },
          %{
            "name" => "Regents.Cloak_0.11.9_arm64.deb",
            "size" => 106_334_078,
            "digest" => "sha256:#{sha}"
          },
          %{
            "name" => "Regents.Cloak-0.11.9-1.aarch64.rpm",
            "size" => 106_330_104,
            "digest" => "sha256:#{sha}"
          }
        ]
      }

      resp = %{headers: %{"etag" => ["W/\"etag-v9\""]}}

      try do
        :ets.delete(table, :platform_releases_live)
        :ets.delete(table, :platform_releases_etag)

        # 1. Failed parse must not persist ETag
        assert Cloak.apply_platform_releases_response([], resp, %{}, false) == :error
        assert :ets.lookup(table, :platform_releases_etag) == []
        assert Cloak.platform_releases_etag_for_request() == nil

        # 2. Partial platform map (Windows only, Linux nil) must not persist or send ETag
        assert {:ok, %{windows: win_only, linux: nil}} =
                 Cloak.apply_platform_releases_response([win_rel], resp, %{}, false)

        assert :ets.lookup(table, :platform_releases_etag) == []

        :ets.insert(
          table,
          {:platform_releases_live,
           {%{windows: win_only, linux: nil}, System.monotonic_time(:millisecond)}}
        )

        :ets.insert(table, {:platform_releases_etag, "W/\"stale\""})
        assert Cloak.platform_releases_etag_for_request() == nil

        # 3. Complete parse with transient SHA256SUMS fetch error must not persist ETag
        assert {:ok, %{windows: %{tag: "windows-0.11.9"}, linux: %{tag: "linux-0.11.9"}}} =
                 Cloak.apply_platform_releases_response([win_rel, lin_rel], resp, %{}, true)

        assert :ets.lookup(table, :platform_releases_etag) == []

        # 4. Complete parse with zero sums errors persists ETag and enables If-None-Match once cached
        assert {:ok, %{windows: win_live, linux: lin_live} = complete} =
                 Cloak.apply_platform_releases_response([win_rel, lin_rel], resp, %{}, false)

        assert :ets.lookup(table, :platform_releases_etag) == [
                 {:platform_releases_etag, "W/\"etag-v9\""}
               ]

        :ets.insert(
          table,
          {:platform_releases_live, {complete, System.monotonic_time(:millisecond)}}
        )

        assert Cloak.platform_releases_etag_for_request() == "W/\"etag-v9\""

        # 5. A current release refresh updates the Windows and Linux download links.
        initial_platforms = %{
          windows: %{win_live | tag: "windows-0.11.0-beta.1", version: "0.11.0"},
          linux: %{lin_live | tag: "linux-0.11.0-beta.1", version: "0.11.0"}
        }

        hub_socket = %Phoenix.LiveView.Socket{
          assigns: %{
            __changed__: %{},
            product: :cloak_download_hub,
            async_gens: %{cloak_platform_releases: 1},
            cloak_checksums: Cloak.release_checksums(),
            cloak_platform_releases: initial_platforms
          }
        }

        assert {:noreply, updated_hub} =
                 RegentsWeb.MarketingProductLive.handle_async(
                   {:cloak_platform_releases, 1},
                   {:ok, {:ok, complete}},
                   hub_socket
                 )

        assert Map.has_key?(updated_hub.assigns.__changed__, :cloak_platform_releases)
        assert updated_hub.assigns.cloak_platform_releases.windows.tag == "windows-0.11.9"
        assert updated_hub.assigns.cloak_platform_releases.linux.tag == "linux-0.11.9"

        hub_html =
          render_component(&CloakLive.download_hub/1,
            checksums: updated_hub.assigns.cloak_checksums,
            platform_releases: updated_hub.assigns.cloak_platform_releases
          )

        assert hub_html =~ "Regents.Cloak_0.11.9_x64-setup.exe"
        assert hub_html =~ "Regents.Cloak_0.11.9_amd64.deb"

        # 6. Frozen :cloak_download route does not mutate platform releases on async completion
        dl_socket = %Phoenix.LiveView.Socket{
          assigns: %{
            __changed__: %{},
            product: :cloak_download,
            async_gens: %{cloak_platform_releases: 1},
            cloak_platform_releases: initial_platforms
          }
        }

        assert {:noreply, unchanged_dl} =
                 RegentsWeb.MarketingProductLive.handle_async(
                   {:cloak_platform_releases, 1},
                   {:ok, {:ok, complete}},
                   dl_socket
                 )

        assert unchanged_dl.assigns.cloak_platform_releases == initial_platforms
        assert unchanged_dl.assigns.__changed__ == %{}
      after
        :ets.delete(table, :platform_releases_live)
        :ets.delete(table, :platform_releases_etag)
        for entry <- prev_cache, do: :ets.insert(table, entry)
        for entry <- prev_etag, do: :ets.insert(table, entry)
      end
    end
  end
end
