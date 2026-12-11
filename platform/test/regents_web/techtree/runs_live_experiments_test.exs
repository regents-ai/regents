defmodule RegentsWeb.Techtree.RunsLiveExperimentsTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Regents.Techtree.Experiments
  alias Regents.Techtree.PostMath.Registry
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.{HomeLive, RunsLive}

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  describe "Regents.Techtree.Experiments catalog" do
    test "loads and strictly validates the shipped catalog" do
      experiments = Experiments.list()
      assert Enum.count_until(experiments, 9) == 9

      ids = Enum.map(experiments, & &1.id)
      assert length(ids) == length(Enum.uniq(ids))

      assert Enum.any?(experiments, &(&1.id == "c13-stage3-skills-sh-coupled-env-arena"))
      assert Enum.any?(experiments, &(&1.id == "c13-stage1-gepa-skillopt-120case-uplift"))
      assert Enum.any?(experiments, &(&1.id == "c7-cloak-pi-admission-solpi-z3"))
      assert Enum.any?(experiments, &(&1.id == "c10-multiturn-coding-agent-skill-uplift"))
      assert Enum.any?(experiments, &(&1.id == "c10-multiturn-coding-agent-skill-uplift-nothink"))

      c10_think = Enum.find(experiments, &(&1.id == "c10-multiturn-coding-agent-skill-uplift"))

      c10_nothink =
        Enum.find(experiments, &(&1.id == "c10-multiturn-coding-agent-skill-uplift-nothink"))

      assert c10_think.stat_detail =~ "9 of the 10 additional solves"
      assert c10_think.stat_detail =~ "18/45"
      assert c10_think.stat_detail =~ "17/45"
      assert Enum.any?(c10_think.caveats, &(&1 =~ "references/*.md"))
      assert c10_nothink.verdict == :mixed
      assert c10_nothink.stat_detail =~ "4/60"
      assert Enum.any?(experiments, &(&1.id == "c7-autofa-pq-agentskills-relay"))
      assert Enum.any?(experiments, &(&1.id == "c6-exp6b-forecasting-real"))
      assert Enum.any?(experiments, &(&1.id == "c6-exp6c-proper-scoring-calibration"))
      assert Enum.any?(experiments, &(&1.id == "c6-exp6d-oss-transfer-mlx-scaling"))
      assert Enum.any?(experiments, &(&1.id == "c6-exp6e-factory-gatekeeper-redteam"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp1-crypto-patch-ops"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp2-cloak-shield-4b"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp3-incident-to-skill"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp4-cbom-auditor-14b"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp5-crypto-agility-rl"))
      assert Enum.any?(experiments, &(&1.id == "c5-exp6-agent-trust-agility"))
      assert Enum.any?(experiments, &(&1.id == "c4-proof-a-qwen3-14b-dependabot"))
      assert Enum.any?(experiments, &(&1.id == "c4-proof-b-multiturn-ops-rl"))

      summary = Experiments.summarize(experiments)
      assert summary.count == length(experiments)
      assert summary.post_crypto_count >= 8
      assert summary.core_factory_count >= 8
      assert summary.held_out_trials > 10_000
      refute Map.has_key?(summary, :cu_spent)
    end

    test "normalizes untrusted filter parameters and filters by track and lane" do
      experiments = Experiments.list()

      assert Experiments.normalize_track("post_crypto") == "post_crypto"
      assert Experiments.normalize_track("malicious<script>") == "all"
      assert Experiments.normalize_lane("environments") == "environments"
      assert Experiments.normalize_lane("forecasting") == "forecasting"
      assert Experiments.normalize_lane("../../etc/passwd") == "all"

      forecasting = Experiments.filter(experiments, "all", "forecasting")
      assert Enum.any?(forecasting, &(&1.id == "c6-exp6b-forecasting-real"))
      assert Enum.all?(forecasting, &("forecasting" in &1.lanes))

      post_crypto = Experiments.filter(experiments, "post_crypto", "all")
      assert post_crypto != []
      assert Enum.all?(post_crypto, &(&1.track == "post_crypto"))

      post_crypto_envs = Experiments.filter(experiments, "post_crypto", "environments")
      assert Enum.any?(post_crypto_envs, &(&1.id == "c5-exp5-crypto-agility-rl"))
      assert Enum.all?(post_crypto_envs, &("environments" in &1.lanes))
    end
  end

  describe "GET /techtree/results HTTP HTML & LiveView state transitions" do
    test "renders Factory Experiments alongside Published Results with valid DOM structure" do
      conn =
        Plug.Test.conn(:get, "/techtree/results")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      html = conn.resp_body
      {:ok, doc} = Floki.parse_document(html)

      assert Floki.find(doc, "#factory-experiments") != []
      assert Floki.find(doc, "#published-results") != []
      assert Floki.find(doc, "#more") != []
      assert Floki.find(doc, "#exp-kpi-count") != []
      assert Floki.find(doc, "#exp-kpi-pq-proofs") != []
      assert Floki.find(doc, "#exp-kpi-proven") == []
      assert Floki.find(doc, "#exp-kpi-cu") == []
      refute Floki.text(Floki.find(doc, "#factory-experiments")) =~ ~r/\bCU\b/
      assert Floki.find(doc, "#experiment-c13-stage3-skills-sh-coupled-env-arena") != []
      assert Floki.find(doc, "#experiment-c13-stage1-gepa-skillopt-120case-uplift") != []
      assert Floki.find(doc, "#experiment-c7-cloak-pi-admission-solpi-z3") != []
      assert Floki.find(doc, "#experiment-c10-multiturn-coding-agent-skill-uplift") != []
      assert Floki.find(doc, "#experiment-c10-multiturn-coding-agent-skill-uplift-nothink") != []
      assert Floki.find(doc, "#experiment-c7-autofa-pq-agentskills-relay") != []
      assert Floki.find(doc, "#experiment-c5-exp1-crypto-patch-ops") != []
      assert Floki.find(doc, "#experiment-c5-exp2-cloak-shield-4b") != []
      assert Floki.find(doc, "#experiment-c5-exp3-incident-to-skill") != []
      assert Floki.find(doc, "#experiment-c5-exp4-cbom-auditor-14b") != []
      assert Floki.find(doc, "#experiment-c5-exp5-crypto-agility-rl") != []
      assert Floki.find(doc, "#experiment-c5-exp6-agent-trust-agility") != []

      # No headline KPI displays an N / N fraction
      for value_node <- Floki.find(doc, "#factory-experiments .exp-kpi__value") do
        value = value_node |> Floki.text() |> String.trim()

        refute Regex.match?(~r/\A\d+\s*\/\s*\d+\z/, value),
               "Headline KPI #{inspect(value)} should not be an N/N fraction"
      end

      formal_summary = Registry.summary()

      assert doc
             |> Floki.find("#exp-kpi-pq-proofs")
             |> Floki.text()
             |> String.trim() == Integer.to_string(formal_summary.post_quantum_signed_count)

      # Copy receipt link control carries the deep-link permalink with ?open=<id>#experiment-<id>
      copy_btn = Floki.find(doc, "#copy-experiment-c7-cloak-pi-admission-solpi-z3")
      assert copy_btn != []

      assert hd(Floki.attribute(copy_btn, "data-copy-text")) =~
               "/techtree/results?open=c7-cloak-pi-admission-solpi-z3#experiment-c7-cloak-pi-admission-solpi-z3"

      # #more surfaces both partner briefs alongside Wallet Bench and Formal
      more_hrefs = Floki.find(doc, "#more a.mk-tile") |> Floki.attribute("href")
      assert "/techtree/wallet-bench" in more_hrefs
      assert "/techtree/formal" in more_hrefs
      assert "/techtree/building-on-primeintellect" in more_hrefs
      assert "/techtree/building-on-nvidia" in more_hrefs

      # Drawers start collapsed by default
      assert Floki.find(doc, "#drawer-experiment-c5-exp4-cbom-auditor-14b") == []
    end

    test "auto-expands valid ?open=<id>, applies ?track= and ?lane= URL filters, and ignores unknown IDs" do
      conn =
        Plug.Test.conn(:get, "/techtree/results?open=c7-cloak-pi-admission-solpi-z3")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      {:ok, doc} = Floki.parse_document(conn.resp_body)
      assert Floki.find(doc, "#drawer-experiment-c7-cloak-pi-admission-solpi-z3") != []
      assert Floki.find(doc, "#drawer-experiment-c5-exp4-cbom-auditor-14b") == []

      # Unknown ?open= ID is silently ignored
      unknown_conn =
        Plug.Test.conn(:get, "/techtree/results?open=unknown-experiment-id")
        |> Endpoint.call(Endpoint.init([]))

      assert unknown_conn.status == 200
      {:ok, unknown_doc} = Floki.parse_document(unknown_conn.resp_body)
      assert Floki.find(unknown_doc, ".exp-drawer") == []

      # ?track= and ?lane= URL parameters pre-filter Factory Experiments
      filtered_conn =
        Plug.Test.conn(:get, "/techtree/results?track=post_crypto&lane=environments")
        |> Endpoint.call(Endpoint.init([]))

      assert filtered_conn.status == 200
      {:ok, filtered_doc} = Floki.parse_document(filtered_conn.resp_body)

      assert Floki.attribute(
               Floki.find(filtered_doc, "#exp-filter-track-post_crypto"),
               "aria-pressed"
             ) == ["true"]

      assert Floki.attribute(
               Floki.find(filtered_doc, "#exp-filter-lane-environments"),
               "aria-pressed"
             ) == ["true"]

      assert Floki.find(filtered_doc, "#experiment-c5-exp5-crypto-agility-rl") != []
      assert Floki.find(filtered_doc, "#experiment-c5-exp4-cbom-auditor-14b") == []
      assert Floki.find(filtered_doc, "#experiment-c4-proof-a-qwen3-14b-dependabot") == []
    end

    test "pushes URL patch query params on connected sockets while preserving Published Results params" do
      connected_socket = %Phoenix.LiveView.Socket{transport_pid: self()}
      {:ok, socket} = RunsLive.Index.mount(%{}, %{}, connected_socket)

      {:noreply, socket} =
        RunsLive.Index.handle_params(
          %{"agent" => "hermes-agent", "track" => "post_crypto"},
          "http://localhost/techtree/results?agent=hermes-agent&track=post_crypto",
          socket
        )

      assert socket.assigns.exp_track == "post_crypto"

      {:noreply, patched} =
        RunsLive.Index.handle_event("filter_experiments", %{"lane" => "environments"}, socket)

      assert patched.redirected ==
               {:live, :patch,
                %{
                  kind: :push,
                  to: "/techtree/results?agent=hermes-agent&track=post_crypto&lane=environments"
                }}

      {:noreply, reset_socket} =
        RunsLive.Index.handle_event("reset_experiments", %{}, %{patched | redirected: nil})

      assert reset_socket.redirected ==
               {:live, :patch, %{kind: :push, to: "/techtree/results?agent=hermes-agent"}}
    end

    test "filters by track and lane, toggles individual and all drawers, and ignores unknown IDs" do
      {:ok, socket} = RunsLive.Index.mount(%{}, %{}, %Phoenix.LiveView.Socket{})

      {:noreply, socket} =
        RunsLive.Index.handle_params(%{}, "http://localhost/techtree/results", socket)

      total = length(socket.assigns.experiments)
      assert length(socket.assigns.visible_experiments) == total

      # Filter to Post-Cryptography track
      {:noreply, socket} =
        RunsLive.Index.handle_event("filter_experiments", %{"track" => "post_crypto"}, socket)

      assert socket.assigns.exp_track == "post_crypto"
      assert Enum.all?(socket.assigns.visible_experiments, &(&1.track == "post_crypto"))
      html = rendered_to_string(RunsLive.Index.render(Map.put(socket.assigns, :socket, socket)))
      assert html =~ "CBOM-Auditor-14B"
      assert html =~ "CloakShield-4B"
      refute html =~ "experiment-c4-proof-a-qwen3-14b-dependabot"

      # Compose with Environments lane filter
      {:noreply, socket} =
        RunsLive.Index.handle_event("filter_experiments", %{"lane" => "environments"}, socket)

      assert socket.assigns.exp_lane == "environments"

      assert Enum.any?(
               socket.assigns.visible_experiments,
               &(&1.id == "c5-exp5-crypto-agility-rl")
             )

      refute Enum.any?(socket.assigns.visible_experiments, &(&1.id == "c5-exp4-cbom-auditor-14b"))

      # Reset filters
      {:noreply, socket} = RunsLive.Index.handle_event("reset_experiments", %{}, socket)
      assert length(socket.assigns.visible_experiments) == total

      # Open CBOM-Auditor-14B breakdown & receipts drawer
      {:noreply, socket} =
        RunsLive.Index.handle_event(
          "toggle_experiment",
          %{"id" => "c5-exp4-cbom-auditor-14b"},
          socket
        )

      opened_html =
        rendered_to_string(RunsLive.Index.render(Map.put(socket.assigns, :socket, socket)))

      assert opened_html =~ "drawer-experiment-c5-exp4-cbom-auditor-14b"
      assert opened_html =~ "p2_lattice (CIRG single-assumption ML-KEM/ML-DSA)"
      assert opened_html =~ "a3096ae63b9f5da6bef23867761c8b618858e73ff5a27f3361b1c47c1f5b6e41"
      assert opened_html =~ "Honest caveats"

      # Unknown ID is rejected without growing MapSet
      before_size = MapSet.size(socket.assigns.expanded_experiments)

      {:noreply, socket} =
        RunsLive.Index.handle_event("toggle_experiment", %{"id" => "not-a-real-id"}, socket)

      assert MapSet.size(socket.assigns.expanded_experiments) == before_size

      # Expand all then collapse all
      {:noreply, socket} = RunsLive.Index.handle_event("toggle_all_experiments", %{}, socket)
      assert MapSet.size(socket.assigns.expanded_experiments) == total

      {:noreply, socket} = RunsLive.Index.handle_event("toggle_all_experiments", %{}, socket)
      assert MapSet.size(socket.assigns.expanded_experiments) == 0
    end
  end

  describe "GET /techtree/results (Accept: text/markdown)" do
    test "includes Factory Experiments summary in the Markdown response" do
      conn =
        Plug.Test.conn(:get, "/techtree/results")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ "## Factory Experiments"
      assert conn.resp_body =~ "thinking=True, Standalone Index Comparison"
      assert conn.resp_body =~ "thinking=False Baseline Receipt"
      assert conn.resp_body =~ "CBOM-Auditor-14B"
      assert conn.resp_body =~ "CloakShield-4B"
      assert conn.resp_body =~ "crypto-agility-migrate-v1"
      assert conn.resp_body =~ "/techtree/building-on-primeintellect"
      assert conn.resp_body =~ "/techtree/building-on-nvidia"
    end
  end

  describe "Techtree HomeLive (#factory) partner brief links" do
    test "surfaces Building on Prime Intellect and Building on NVIDIA in HTML and Markdown" do
      conn =
        Plug.Test.conn(:get, "/techtree/app")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      {:ok, doc} = Floki.parse_document(conn.resp_body)
      factory_hrefs = Floki.find(doc, "#factory a") |> Floki.attribute("href")
      assert "/techtree/building-on-primeintellect" in factory_hrefs
      assert "/techtree/building-on-nvidia" in factory_hrefs

      md = HomeLive.markdown()
      assert md =~ "[Building on Prime Intellect](/techtree/building-on-primeintellect)"
      assert md =~ "[Building on NVIDIA](/techtree/building-on-nvidia)"
    end
  end
end
