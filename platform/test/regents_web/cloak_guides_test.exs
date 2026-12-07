defmodule RegentsWeb.CloakGuidesTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn, only: [get_resp_header: 2]

  alias Regents.Cloak.GuideOptions
  alias RegentsWeb.{Cloak, Endpoint, PublicDocuments}
  alias RegentsWeb.Cloak.{Guides, GuidesLive}

  @endpoint Endpoint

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

  describe "Regents.Cloak Ash domain & GuideOptions" do
    test "lists guides and fetches the Privacy Pools v2 guide via Ash domain code interface" do
      guides = Regents.Cloak.list_guides!()
      assert Enum.any?(guides, &(&1.slug == "privacy-pools-v2-per-tx-tor"))

      assert {:ok, guide} = Regents.Cloak.get_guide("privacy-pools-v2-per-tx-tor")
      assert guide.supports_math?
      assert {:error, _} = Regents.Cloak.get_guide("does-not-exist")
    end

    test "normalizes USDT to USDC when Base network is chosen via Ash change" do
      opts = Regents.Cloak.configure_guide_options!(%{network: :base, asset: :usdt})
      assert opts.network == :base
      assert opts.asset == :usdc
      assert GuideOptions.posture(opts) == :strongest

      eth_opts = Regents.Cloak.configure_guide_options!(%{network: :ethereum, asset: :usdt})
      assert eth_opts.network == :ethereum
      assert eth_opts.asset == :usdt

      watch_opts = Regents.Cloak.configure_guide_options!(%{wallet_source: :viewing_key})
      assert GuideOptions.posture(watch_opts) == :read_only
    end

    test "round-trips non-default query parameters cleanly" do
      opts =
        Regents.Cloak.configure_guide_options!(%{
          install_method: :dmg,
          wallet_source: :import_seed,
          network: :sepolia,
          asset: :eth,
          multi_rpc_quorum: true
        })

      query = GuideOptions.to_query_params(opts)
      assert query["install"] == "dmg"
      assert query["wallet"] == "import_seed"
      assert query["network"] == "sepolia"
      assert query["asset"] == "eth"
      assert query["quorum"] == "true"

      reparsed =
        query |> GuideOptions.params_from_query() |> Regents.Cloak.configure_guide_options!()

      assert reparsed == opts
    end
  end

  describe "/cloak/guides HTML, LiveView Ash toggle events, and Markdown endpoints" do
    test "renders /cloak/guides hub and /cloak links to /cloak/guides" do
      hub_conn = build_conn() |> get("/cloak/guides")
      assert hub_conn.status == 200
      assert hub_conn.resp_body =~ "Cloak Guides"
      assert hub_conn.resp_body =~ "Running Privacy Pools v2 in Regents Cloak"
      assert hub_conn.resp_body =~ "Copy for Agent"
      assert hub_conn.resp_body =~ "/cloak/guides/privacy-pools-v2-per-tx-tor"

      cloak_conn = build_conn() |> get("/cloak")
      assert cloak_conn.status == 200
      assert cloak_conn.resp_body =~ "/cloak/guides"
    end

    test "renders interactive Privacy Pools v2 guide for default and query-tailored Ash options" do
      default_conn = build_conn() |> get("/cloak/guides/privacy-pools-v2-per-tx-tor")
      assert default_conn.status == 200
      html = default_conn.resp_body

      assert html =~ "Copy for Agent"
      assert html =~ "Copy Markdown"
      assert html =~ "View as Markdown"
      assert html =~ "Ask AI"
      assert html =~ "regents-ai/tap/regents-cloak"
      assert html =~ "IsolateSOCKSAuth"
      assert html =~ "data-math-style"
      assert html =~ "settings-connections.webp"

      dmg_conn =
        build_conn()
        |> get(
          "/cloak/guides/privacy-pools-v2-per-tx-tor?install=dmg&wallet=import_seed&quorum=true&math=false"
        )

      assert dmg_conn.status == 200
      assert dmg_conn.resp_body =~ "shasum"
      assert dmg_conn.resp_body =~ "install-window.webp"
      assert dmg_conn.resp_body =~ "Balanced path"
      assert dmg_conn.resp_body =~ "Multi-RPC Quorum Enabled"
      refute dmg_conn.resp_body =~ "cg-math-card"

      watch_conn =
        build_conn()
        |> get("/cloak/guides/privacy-pools-v2-per-tx-tor?wallet=viewing_key")

      assert watch_conn.status == 200
      assert watch_conn.resp_body =~ "Viewing Key mode (read-only ASP tracking)"
      assert watch_conn.resp_body =~ "Read-only watch path"
    end

    test "LiveView handle_event updates Ash GuideOptions and normalizes Base + USDT cleanly" do
      base_socket = %Phoenix.LiveView.Socket{
        endpoint: Endpoint,
        assigns: %{__changed__: %{}, live_action: :show, flash: %{}}
      }

      {:ok, socket} = GuidesLive.mount(%{}, %{}, base_socket)

      {:noreply, socket} =
        GuidesLive.handle_params(
          %{"slug" => "privacy-pools-v2-per-tx-tor", "network" => "ethereum", "asset" => "usdt"},
          "https://regents.sh/cloak/guides/privacy-pools-v2-per-tx-tor",
          socket
        )

      assert socket.assigns.options.network == :ethereum
      assert socket.assigns.options.asset == :usdt

      # Switching to Base triggers Ash NormalizeGuideAsset (usdt -> usdc)
      {:noreply, socket} =
        GuidesLive.handle_event(
          "set_option",
          %{"field" => "network", "choice" => "base"},
          socket
        )

      assert socket.assigns.options.network == :base
      assert socket.assigns.options.asset == :usdc
      assert socket.assigns.asset_normalized_note =~ "USDT normalized to USDC"
      assert socket.assigns.agent_prompt =~ "network: \"base\""

      assert {:live, :patch, %{to: "/cloak/guides/privacy-pools-v2-per-tx-tor"}} =
               socket.redirected

      # Replaying handle_params after push_patch preserves the Ash normalization notice
      {:noreply, socket} =
        GuidesLive.handle_params(
          %{"slug" => "privacy-pools-v2-per-tx-tor"},
          "https://regents.sh/cloak/guides/privacy-pools-v2-per-tx-tor",
          %{socket | redirected: nil}
        )

      assert socket.assigns.asset_normalized_note =~ "USDT normalized to USDC"

      # Toggle multi_rpc_quorum on (and subsequent patch clears the one-shot note)
      {:noreply, socket} =
        GuidesLive.handle_event(
          "toggle_option",
          %{"field" => "multi_rpc_quorum"},
          %{socket | redirected: nil}
        )

      assert socket.assigns.options.multi_rpc_quorum == true
      assert socket.assigns.asset_normalized_note == nil
      assert socket.assigns.markdown =~ "Multi-RPC Quorum (Enabled)"

      assert {:live, :patch, %{to: "/cloak/guides/privacy-pools-v2-per-tx-tor?quorum=true"}} =
               socket.redirected

      # Reset defaults
      {:noreply, socket} =
        GuidesLive.handle_event("reset_options", %{}, %{socket | redirected: nil})

      assert socket.assigns.options.install_method == :homebrew
      assert socket.assigns.options.multi_rpc_quorum == false
    end

    test "serves tailored Markdown at /cloak/guides/:slug.md and PublicDocuments" do
      conn =
        build_conn()
        |> get(
          "/cloak/guides/privacy-pools-v2-per-tx-tor.md?install=dmg&wallet=hardware_usb&network=ethereum&asset=usdt"
        )

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "text/markdown"
      assert conn.resp_body =~ "install_method: \"dmg\""
      assert conn.resp_body =~ "wallet_source: \"hardware_usb\""
      assert conn.resp_body =~ "network: \"ethereum\""
      assert conn.resp_body =~ "asset: \"usdt\""
      assert conn.resp_body =~ "USB Hardware Wallet (Ledger / Trezor)"
      assert conn.resp_body =~ "USDT → ppUSDT"

      index_conn = build_conn() |> get("/cloak/guides.md")
      assert index_conn.status == 200
      assert index_conn.resp_body =~ "# Regents Cloak Guides"

      assert %{markdown: doc_md} =
               PublicDocuments.document("/cloak/guides/privacy-pools-v2-per-tx-tor")

      assert doc_md =~ "Running Privacy Pools v2 in Regents Cloak"

      assert Guides.render_markdown("$C = \\mathrm{Poseidon}(v)$")
             |> Phoenix.HTML.safe_to_string() =~ "data-math-style"

      assert Cloak.release_checksums().tag != ""
    end
  end
end
