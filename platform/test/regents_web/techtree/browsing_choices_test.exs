defmodule RegentsWeb.Techtree.BrowsingChoicesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Techtree.Network.AgentVersions
  alias Regents.Techtree.Train.Comparisons
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.{RunsLive, WalletBenchLive}

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  describe "AgentVersions.url/2" do
    test "carries publication and experiment coordinates including :open and rejects non-string map values" do
      assert AgentVersions.url(
               agent: "codex",
               before_sequence: 42,
               track: "post_crypto",
               lane: "environments",
               open: "c5-exp5-crypto-agility-rl"
             ) ==
               "/techtree/results?agent=codex&before_sequence=42&track=post_crypto&lane=environments&open=c5-exp5-crypto-agility-rl"

      assert AgentVersions.url(
               %{
                 "agent" => "codex",
                 "track" => "post_crypto",
                 "open" => "c5-exp5-crypto-agility-rl",
                 "limit" => ["not-a-string"],
                 "task" => "better"
               },
               "/techtree/results/sha256:abc"
             ) ==
               "/techtree/results/sha256:abc?agent=codex&track=post_crypto&open=c5-exp5-crypto-agility-rl"
    end
  end

  describe "RunsLive.Index preserved experiment choices" do
    test "keeps experiment filters and valid ?open= across patches and empty-state reset links" do
      connected_socket = %Phoenix.LiveView.Socket{transport_pid: self()}
      {:ok, socket} = RunsLive.Index.mount(%{}, %{}, connected_socket)

      {:noreply, socket} =
        RunsLive.Index.handle_params(
          %{
            "agent" => "hermes-agent",
            "track" => "post_crypto",
            "open" => "c7-cloak-pi-admission-solpi-z3"
          },
          "http://localhost/techtree/results?agent=hermes-agent&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3",
          socket
        )

      {:noreply, patched} =
        RunsLive.Index.handle_event("filter_experiments", %{"lane" => "environments"}, socket)

      assert patched.redirected ==
               {:live, :patch,
                %{
                  kind: :push,
                  to:
                    "/techtree/results?agent=hermes-agent&track=post_crypto&lane=environments&open=c7-cloak-pi-admission-solpi-z3"
                }}

      # No-match and unreadable reset links keep the experiment filters
      no_match_conn =
        %{
          Plug.Test.conn(
            :get,
            "/techtree/results?track=post_crypto&lane=environments&agent=no-such-harness"
          )
          | remote_ip: {10, 247, 1, 1}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert no_match_conn.status == 200
      {:ok, no_match_doc} = Floki.parse_document(no_match_conn.resp_body)

      assert Floki.attribute(Floki.find(no_match_doc, "#results-no-match a"), "href") == [
               "/techtree/results?track=post_crypto&lane=environments"
             ]

      unreadable_conn =
        %{
          Plug.Test.conn(:get, "/techtree/results?track=post_crypto&limit=not-a-number")
          | remote_ip: {10, 247, 1, 2}
        }
        |> Endpoint.call(Endpoint.init([]))

      assert unreadable_conn.status == 200
      {:ok, unreadable_doc} = Floki.parse_document(unreadable_conn.resp_body)

      assert Floki.attribute(Floki.find(unreadable_doc, "#results-unreadable a"), "href") == [
               "/techtree/results?track=post_crypto"
             ]
    end
  end

  describe "RunsLive.Show task filter URL persistence" do
    test "parses ?task= on handle_params and patches task filter while keeping list return URL" do
      base_socket = %Phoenix.LiveView.Socket{
        transport_pid: self(),
        assigns: %{__changed__: %{}, entry: %{bundle_digest: "sha256:deadbeef"}}
      }

      {:noreply, socket} =
        RunsLive.Show.handle_params(
          %{
            "agent" => "codex",
            "track" => "post_crypto",
            "open" => "c7-cloak-pi-admission-solpi-z3",
            "task" => "better"
          },
          "http://localhost/techtree/results/sha256:deadbeef?agent=codex&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3&task=better",
          base_socket
        )

      assert socket.assigns.task_filter == :better

      assert socket.assigns.results_path ==
               "/techtree/results?agent=codex&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3"

      assert socket.assigns.detail_url ==
               "/techtree/results/sha256:deadbeef?agent=codex&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3"

      {:noreply, worse_socket} =
        RunsLive.Show.handle_event("filter_tasks", %{"filter" => "worse"}, socket)

      assert worse_socket.redirected ==
               {:live, :patch,
                %{
                  kind: :push,
                  to:
                    "/techtree/results/sha256:deadbeef?agent=codex&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3&task=worse"
                }}

      {:noreply, all_socket} =
        RunsLive.Show.handle_event(
          "filter_tasks",
          %{"filter" => "all"},
          %{worse_socket | redirected: nil}
        )

      assert all_socket.redirected ==
               {:live, :patch,
                %{
                  kind: :push,
                  to:
                    "/techtree/results/sha256:deadbeef?agent=codex&track=post_crypto&open=c7-cloak-pi-admission-solpi-z3"
                }}
    end
  end

  describe "WalletBenchLive.Show return link preservation" do
    test "preserves test, view, and all query params on list_url and drops unrelated keys" do
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}}

      {:noreply, filtered} =
        WalletBenchLive.Show.handle_params(
          %{
            "test" => "install",
            "view" => "list",
            "all" => "",
            "result" => "ignored-id",
            "extra" => "ignored"
          },
          "http://localhost/techtree/wallet-bench/11111111-1111-1111-1111-111111111111",
          socket
        )

      assert filtered.assigns.list_url ==
               "/techtree/wallet-bench?test=install&view=list&all="

      {:noreply, bare} =
        WalletBenchLive.Show.handle_params(
          %{},
          "http://localhost/techtree/wallet-bench/11111111-1111-1111-1111-111111111111",
          socket
        )

      assert bare.assigns.list_url == "/techtree/wallet-bench"
    end
  end

  describe "Techtree sidebar Docs ordering and comparison selection" do
    test "places Docs after service links and selects Results on /techtree/train/:slug pages" do
      html =
        render_component(&AppSidebar.bar/1,
          path: "/techtree/train/demo",
          product: "techtree",
          section_path: "/techtree/results",
          extra_links: [{"Skills", "/techtree/services/skills"}],
          controls: []
        )

      doc = Floki.parse_fragment!(html)
      hrefs = Floki.find(doc, "#workspace-product-techtree a") |> Floki.attribute("href")

      assert Enum.find_index(hrefs, &(&1 == "/techtree/services/skills")) <
               Enum.find_index(hrefs, &(&1 == "/docs/techtree"))

      assert Floki.attribute(
               Floki.find(doc, ~s(#workspace-product-techtree a[href="/techtree/results"])),
               "aria-current"
             ) == ["location"]

      if comparison = List.first(Comparisons.list()) do
        conn =
          %{
            Plug.Test.conn(:get, "/techtree/train/#{comparison.slug}")
            | remote_ip: {10, 247, 1, 3}
          }
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200
        {:ok, page_doc} = Floki.parse_document(conn.resp_body)

        assert Floki.attribute(
                 Floki.find(
                   page_doc,
                   ~s(#workspace-product-techtree a[href="/techtree/results"])
                 ),
                 "aria-current"
               ) == ["location"]
      end
    end
  end
end
