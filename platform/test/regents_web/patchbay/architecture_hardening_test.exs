defmodule RegentsWeb.Patchbay.ArchitectureHardeningTest do
  use ExUnit.Case, async: false

  require Ash.Query

  alias Phoenix.LiveView.{Lifecycle, Socket}
  alias RegentAgents.Agent, as: PairingAgent
  alias RegentAgents.{PairedAgent, PairingCode, Person}
  alias Regents.Account.AccessContext
  alias Regents.Patchbay.Agents.Actor
  alias Regents.Patchbay.Assist
  alias Regents.Patchbay.Assist.{Decision, Run}
  alias Regents.Patchbay.Commerce.{AgenticMarketStore, Catalog}
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.{HiddenSites, SiteDirectory, SolutionCard}
  alias Regents.Patchbay.Members
  alias Regents.Patchbay.Offers

  alias Regents.Patchbay.Offers.{
    AdvertiserRule,
    Campaign,
    Lease,
    Placement,
    Receipt,
    Review,
    Serving
  }

  alias Regents.Patchbay.OperatorWallet
  alias Regents.Patchbay.Payments.CreditEscrowWorker
  alias Regents.Patchbay.Probes.CatalogStore
  alias Regents.Patchbay.TelemetryBoard
  alias Regents.SharedReading
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Patchbay.AgentTools
  alias RegentsWeb.Patchbay.AppLive
  alias RegentsWeb.Patchbay.CurrentProfile
  alias RegentsWeb.Patchbay.FixCheckLimit

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  def handle_repo_query(_event, _measurements, metadata, {parent, ref}) do
    send(parent, {ref, :query, metadata[:source], metadata[:query]})
  end

  defp count_repo_queries(fun) when is_function(fun, 0) do
    ref = make_ref()
    handler_id = {__MODULE__, ref}

    :telemetry.attach(
      handler_id,
      [:regents, :repo, :query],
      &__MODULE__.handle_repo_query/4,
      {self(), ref}
    )

    try do
      result = fun.()
      queries = drain_queries(ref, [])
      {result, queries}
    after
      :telemetry.detach(handler_id)
    end
  end

  defp drain_queries(ref, acc) do
    receive do
      {^ref, :query, source, query} -> drain_queries(ref, [{source, query} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp ensure_process_started(name, spec) do
    case Process.whereis(name) do
      nil -> start_supervised!(spec)
      pid -> pid
    end
  end

  defp seed_paired_patchbay_actor!(human_account, name) do
    agent_wallet = GoldenPathDB.unique_wallet("b")
    person = %Person{privy_user_id: human_account.privy_user_id}
    {:ok, %PairingCode.Issued{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    {:ok, %PairedAgent{} = pairing} =
      RegentAgents.pair_agent(code, name, :claude_code,
        actor: %PairingAgent{wallet: agent_wallet}
      )

    beneficiary = CurrentProfile.member_for_account(human_account)

    # Test fixture: seed wallet-backed member profile before exercising policy checks.
    {:ok, agent_profile} =
      Members.upsert_from_wallet(%{wallet_address: agent_wallet}, authorize?: false)

    Actor.new(agent_profile, beneficiary, human_account, pairing)
  end

  describe "Rank 1: OTP supervision idempotency, ETS survival, and bounded FixCheckLimit" do
    test "OperatorWallet.attach/0 is idempotent across repeated supervisor restarts" do
      assert :ok == OperatorWallet.attach()
      assert :ok == OperatorWallet.attach()
    end

    test "CatalogStore and AgenticMarketStore ETS snapshots survive GenServer restarts" do
      catalog_pid = ensure_process_started(CatalogStore, {CatalogStore, serving?: false})

      market_pid =
        ensure_process_started(AgenticMarketStore, {AgenticMarketStore, serving?: false})

      on_exit(fn ->
        if :ets.whereis(:patchbay_catalog_probes) != :undefined do
          :ets.delete(:patchbay_catalog_probes, "arch-test-svc")
        end

        if Process.whereis(AgenticMarketStore), do: AgenticMarketStore.clear()
      end)

      :ok =
        CatalogStore.put_all(%{
          "arch-test-svc" => %{
            status: "healthy",
            latency_ms: 42,
            checked_at: DateTime.to_iso8601(DateTime.utc_now())
          }
        })

      {:ok, _snap} =
        AgenticMarketStore.put_snapshot(%{
          services: [%{"slug" => "arch-test-am", "name" => "Arch Test"}],
          total: 1,
          source: "test"
        })

      assert CatalogStore.get("arch-test-svc").status == "healthy"
      assert AgenticMarketStore.snapshot().total == 1

      # Killing both GenServers does not drop ETS tables owned by Regents.EtsOwner.
      for pid <- [catalog_pid, market_pid], Process.alive?(pid) do
        ref = Process.monitor(pid)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^ref, :process, ^pid, :killed}, 1_000
      end

      assert CatalogStore.get("arch-test-svc").status == "healthy"
      assert AgenticMarketStore.snapshot().total == 1
    end

    test "FixCheckLimit tracks misses in O(1), sweeps expired rows, bounds per-visitor URLs, and sheds load at max_entries" do
      _pid = ensure_process_started(FixCheckLimit, FixCheckLimit)
      prev_cfg = Application.get_env(:regents, FixCheckLimit)

      on_exit(fn ->
        if prev_cfg == nil do
          Application.delete_env(:regents, FixCheckLimit)
        else
          Application.put_env(:regents, FixCheckLimit, prev_cfg)
        end

        if :ets.whereis(FixCheckLimit) != :undefined do
          :ets.delete_all_objects(FixCheckLimit)
        end
      end)

      :ets.delete_all_objects(FixCheckLimit)
      base = 1_800_000_000_000

      assert {:ok, 1} == FixCheckLimit.missed("v1", "https://a.example", base)
      # Duplicate URL does not increment count or extend window.
      assert {:ok, 1} == FixCheckLimit.missed("v1", "https://a.example", base + 1_000)
      assert {:ok, 2} == FixCheckLimit.missed("v1", "https://b.example", base + 2_000)
      assert {:ok, 3} == FixCheckLimit.missed("v1", "https://c.example", base + 3_000)
      assert {:wait, 3600} == FixCheckLimit.missed("v1", "https://d.example", base + 4_000)
      assert {:wait, 3600} == FixCheckLimit.draw("v1", base + 4_000)

      # Extra misses after hitting the wait do not grow the per-visitor URL map unboundedly.
      assert {:wait, 3600} == FixCheckLimit.missed("v1", "https://e.example", base + 5_000)
      assert [{_, urls, _}] = :ets.lookup(FixCheckLimit, {:misses, "v1"})
      assert map_size(urls) == 4

      # Sweeping past expiry reclaims both :misses and :waiting rows.
      deleted = FixCheckLimit.sweep(base + :timer.hours(2))
      assert deleted >= 2
      assert 0 == FixCheckLimit.misses("v1", base + :timer.hours(2))

      # Bounded table sheds load with {:wait, 60} when full of live entries.
      :ets.delete_all_objects(FixCheckLimit)
      Application.put_env(:regents, FixCheckLimit, max_entries: 2)
      assert :ok == FixCheckLimit.draw("cap-1", base)
      assert :ok == FixCheckLimit.draw("cap-2", base)
      assert {:wait, 60} == FixCheckLimit.draw("cap-3", base)
      assert {:wait, 60} == FixCheckLimit.missed("cap-4", "https://full.example", base)
    end

    test "supervised Patchbay cache modules contain zero unsupervised Task.start calls" do
      root = Path.expand("../../../lib/regents/patchbay", __DIR__)

      for rel <- [
            "probes/catalog_store.ex",
            "commerce/agentic_market_store.ex",
            "commerce/reviews_402_store.ex",
            "security/cve_index.ex",
            "forum/catalog_sync.ex"
          ] do
        src = File.read!(Path.join(root, rel))
        refute src =~ "Task.start(", "#{rel} still calls unsupervised Task.start/1"
      end
    end
  end

  describe "Rank 2: Hot-path DB and CPU de-amplification" do
    test "CurrentProfile skips DB queries on LiveView events when access_context is unchanged and re-syncs on change" do
      GoldenPathDB.in_rollback(fn ->
        account1 = GoldenPathDB.seed_human_account()
        account2 = GoldenPathDB.seed_human_account()

        base_socket = %Socket{
          id: "phx-arch-test",
          endpoint: RegentsWeb.Endpoint,
          transport_pid: self(),
          private: %{lifecycle: %Lifecycle{}, live_temp: %{}},
          assigns: %{
            __changed__: %{},
            access_context: AccessContext.human(account1)
          }
        }

        {{:cont, mounted}, initial_queries} =
          count_repo_queries(fn ->
            CurrentProfile.on_mount(:default, %{}, %{}, base_socket)
          end)

        assert mounted.assigns.current_profile != nil
        assert initial_queries != []

        # Re-running the attached handle_event hook with the same access_context hits 0 DB queries.
        event_hook = hd(mounted.private.lifecycle.handle_event)

        {{:cont, after_event}, repeat_queries} =
          count_repo_queries(fn ->
            event_hook.function.("noop", %{}, mounted)
          end)

        assert repeat_queries == []
        assert after_event.assigns.current_profile.id == mounted.assigns.current_profile.id

        # Switching to another account re-syncs current_profile cleanly.
        switched =
          Phoenix.Component.assign(
            after_event,
            :access_context,
            AccessContext.human(account2)
          )

        {:cont, resynced} = event_hook.function.("noop", %{}, switched)
        assert resynced.assigns.current_profile.id != mounted.assigns.current_profile.id

        # Signing out clears current_profile with 0 DB queries.
        signed_out =
          Phoenix.Component.assign(
            resynced,
            :access_context,
            AccessContext.anonymous()
          )

        {{:cont, cleared}, signout_queries} =
          count_repo_queries(fn ->
            event_hook.function.("noop", %{}, signed_out)
          end)

        assert signout_queries == []
        assert cleared.assigns.current_profile == nil
      end)
    end

    test "SiteDirectory reads hidden hosts from SharedReading cache without scanning site_checks" do
      GoldenPathDB.in_rollback(fn ->
        _sr = ensure_process_started(SharedReading, SharedReading)
        _hs = ensure_process_started(HiddenSites, HiddenSites)

        on_exit(fn ->
          if Process.whereis(SharedReading) do
            SharedReading.clear_kind(:hidden_sites)
          end
        end)

        # Warm the SharedReading entry directly so HiddenSites is loaded with a known hidden host.
        :ok =
          SharedReading.put(HiddenSites.key(), %{hosts: ["target.com"], domains: ["target.com"]})

        SharedReading.mark_loaded(:hidden_sites, true)

        {{:ok, page}, queries} =
          count_repo_queries(fn ->
            SiteDirectory.page(%{"q" => "target"})
          end)

        refute Enum.any?(page.sites, &(&1.host == "target.com"))

        # Confirm zero full-table "without tools" scans ran on site_checks.
        refute Enum.any?(queries, fn {_src, sql} ->
                 is_binary(sql) and String.contains?(sql, "tool_count = 0")
               end)
      end)
    end

    test "Catalog merged cache and TelemetryBoard ETS cache avoid redundant DB scans and invalidate cleanly" do
      GoldenPathDB.in_rollback(fn ->
        Catalog.clear_cache()
        TelemetryBoard.invalidate()

        {first_services, first_summary} = Catalog.all_with_summary()
        assert Enum.count_until(first_services, 15) == 15
        assert first_summary.services == length(first_services)

        # Second call reuses the ETS merged cache.
        assert :ets.whereis(:patchbay_catalog_merged) != :undefined
        {second_services, _} = Catalog.all_with_summary()
        assert length(second_services) == length(first_services)

        # Warm TelemetryBoard snapshot caches DB reads; second snapshot executes 0 DB queries.
        {snap1, first_queries} = count_repo_queries(fn -> TelemetryBoard.snapshot() end)
        assert snap1.kpis.webmcp_sites == 4008
        assert first_queries != []

        {snap2, cached_queries} = count_repo_queries(fn -> TelemetryBoard.snapshot() end)
        assert cached_queries == []
        assert snap2.kpis == snap1.kpis

        # Explicit invalidation forces a fresh rebuild.
        :ok = TelemetryBoard.invalidate()
        {_snap3, rebuilt_queries} = count_repo_queries(fn -> TelemetryBoard.snapshot() end)
        assert rebuilt_queries != []
      end)
    end

    test "AppLive debounces burst {:cve_updated, id} messages into one timer" do
      socket = %Socket{
        id: "phx-app-debounce",
        endpoint: RegentsWeb.Endpoint,
        assigns: %{__changed__: %{}, cve_refresh_timer: nil}
      }

      {:noreply, s1} = AppLive.handle_info({:cve_updated, "cve-1"}, socket)
      ref1 = s1.assigns.cve_refresh_timer
      assert is_reference(ref1)

      {:noreply, s2} = AppLive.handle_info({:cve_updated, "cve-2"}, s1)
      ref2 = s2.assigns.cve_refresh_timer
      assert is_reference(ref2)
      assert ref2 != ref1
      assert Process.read_timer(ref1) == false
      assert is_integer(Process.read_timer(ref2))

      _ = Process.cancel_timer(ref2)
    end
  end

  describe "Rank 3: State-machine, moderation, and serialized operator nonce invariants" do
    test "Forum.moderate/4 retires published SolutionCards when a Report thread is quarantined" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        member = CurrentProfile.member_for_account(account)
        moderator = CurrentProfile.member_for_account(GoldenPathDB.seed_human_account())
        prev_mods = Application.get_env(:regents, :moderator_wallets)

        on_exit(fn ->
          if prev_mods == nil,
            do: Application.delete_env(:regents, :moderator_wallets),
            else: Application.put_env(:regents, :moderator_wallets, prev_mods)
        end)

        Application.put_env(:regents, :moderator_wallets, [moderator.wallet_address])
        {:ok, site} = Forum.register_site("https://regents.sh")

        {:ok, report} =
          Forum.changeset_to_ask_question(
            %{
              site_id: site.id,
              browser_session_id: Ash.UUID.generate(),
              title: "Moderation card retirement check",
              body_markdown: "Verify SolutionCard invalidates when thread is quarantined.",
              topic_tags: ["webmcp"],
              thread_kind: :help_needed
            },
            actor: member,
            private_arguments: %{author_kind: :human}
          )
          |> Forum.submit_changeset()

        {:ok, reply} =
          Forum.changeset_to_post_reply(
            %{
              report_id: report.id,
              browser_session_id: Ash.UUID.generate(),
              body_markdown: "Try setting Accept: application/json."
            },
            actor: member,
            private_arguments: %{author_kind: :human}
          )
          |> Forum.submit_changeset()

        {:ok, card} =
          SolutionCard
          |> Ash.Changeset.for_create(:derive, %{
            thread_id: report.id,
            source_reply_id: reply.id,
            problem_summary: "Missing Accept header",
            proposed_steps: "Send Accept: application/json",
            source_digest:
              Base.encode16(:crypto.hash(:sha256, reply.body_markdown), case: :lower),
            source_author_profile_id: member.id,
            reviewed_by_profile_id: member.id
          })
          |> Ash.create(authorize?: false)

        assert card.status == :published

        assert {:ok, _moderated} =
                 Forum.moderate(report, :quarantine, "spam thread", moderator)

        reloaded =
          SolutionCard
          |> Ash.Query.filter(id == ^card.id)
          |> Ash.read_one!(authorize?: false)

        assert reloaded.status == :invalidated
      end)
    end

    test "Assist.Decision enforces owner-only paired agent access, fix_page scoping, and single-report lock" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        other_account = GoldenPathDB.seed_human_account()
        owner_agent = seed_paired_patchbay_actor!(owner_account, "Owner Agent")
        other_agent = seed_paired_patchbay_actor!(other_account, "Other Agent")

        {:ok, run} =
          Run
          |> Ash.Changeset.for_create(
            :open_agent_free,
            %{
              request: %{
                "site_url" => "https://example.com",
                "goal" => "Check status",
                "error" => "402 error",
                "sign_in" => :none,
                "believed_calls" => []
              },
              grant: :agent
            },
            actor: owner_agent
          )
          |> Ash.create()

        decision =
          Assist.record_decision!(
            %{
              site: "example.com",
              goal: "Check status",
              error: "402 error",
              asked_from: :fix,
              assist_run_id: run.id,
              choice: "none_fits",
              confidence: 0.5,
              model: "test-model"
            },
            authorize?: false
          )

        # Fix page actor can read its own decision, never another decision.
        assert {:ok, %Decision{id: id}} =
                 Assist.get_decision(decision.id,
                   actor: %{role: :fix_page, decision_id: decision.id}
                 )

        assert id == decision.id

        assert {:ok, nil} ==
                 Assist.get_decision(decision.id,
                   actor: %{role: :fix_page, decision_id: Ash.UUID.generate()}
                 )

        # Cross-account paired agent cannot read or report owner_agent's decision.
        assert {:ok, nil} == Assist.get_decision(decision.id, actor: other_agent)

        assert {:error, %Ash.Error.Forbidden{}} =
                 Assist.report_decision(decision, :worked, actor: other_agent)

        # Owning paired agent can read and report once; second report fails on :reported_at.
        assert {:ok, %Decision{id: owner_read_id}} =
                 Assist.get_decision(decision.id, actor: owner_agent)

        assert owner_read_id == decision.id

        assert {:ok, %Decision{result: :worked} = reported} =
                 Assist.report_decision(decision, :worked, actor: owner_agent)

        assert reported.reported_at != nil

        assert {:error, %Ash.Error.Invalid{errors: [%{field: :reported_at}]}} =
                 Assist.report_decision(reported, :did_not_work, actor: owner_agent)
      end)
    end

    test "CreditEscrowWorker is serialized on :patchbay_fees queue" do
      assert CreditEscrowWorker.__opts__()[:queue] == :patchbay_fees
    end
  end

  describe "Rank 4: Read-only replica safety and Domain -> Web plane isolation" do
    test "Offers.Serving.serve/2 executes zero DB writes in read-only mode and returns deterministic ro: delivery_id" do
      GoldenPathDB.in_rollback(fn ->
        prev_read_only = Application.get_env(:regents, :read_only)
        prev_offers = Application.get_env(:regents, Offers)
        market = GoldenPathDB.unique_wallet("f")
        account = GoldenPathDB.seed_human_account()
        member = CurrentProfile.member_for_account(account)
        advertiser = account.wallet_address
        tx1 = "0x" <> String.duplicate("1", 64)
        tx2 = "0x" <> String.duplicate("2", 64)
        block_hash = "0x" <> String.duplicate("3", 64)
        source_id = Offers.hash("general")
        policy_hash = Offers.policy_hash()
        chain_id = Offers.chain().chain_id

        on_exit(fn ->
          if prev_read_only == nil,
            do: Application.delete_env(:regents, :read_only),
            else: Application.put_env(:regents, :read_only, prev_read_only)

          if prev_offers == nil,
            do: Application.delete_env(:regents, Offers),
            else: Application.put_env(:regents, Offers, prev_offers)
        end)

        Application.put_env(
          :regents,
          Offers,
          Keyword.put(prev_offers || [], :market_address, market)
        )

        {:ok, placement} =
          Placement
          |> Ash.Changeset.for_create(:record, %{
            chain_id: chain_id,
            market: market,
            transaction_hash: tx1,
            log_index: 0,
            block_number: 1_000,
            block_hash: block_hash,
            placement_id: 901,
            source_id: source_id,
            capacity: 2,
            duration_seconds: 86_400,
            min_bump_bps: 1_000,
            floor_usdc: 1_000_000,
            policy_hash: policy_hash,
            metadata_uri: "https://regents.sh/patchbay/offers/sources/general",
            source_origin: "general"
          })
          |> Ash.create(authorize?: false)

        {:ok, campaign} =
          Campaign
          |> Ash.Changeset.for_create(
            :write,
            %{
              advertiser: advertiser,
              title: "Read-Only Offer",
              body: "Safe serving on read-only replicas without DB writes.",
              link: "https://regents.sh/patchbay",
              audience: :all,
              sites: [],
              tags: [],
              kinds: [],
              requires: [],
              excluded_wallets: []
            },
            actor: member
          )
          |> Ash.create(authorize?: false)

        {:ok, _rule} =
          AdvertiserRule
          |> Ash.Changeset.for_create(:set, %{wallet: advertiser, verdict: :accepted})
          |> Ash.create(authorize?: false)

        {:ok, _review} =
          Review
          |> Ash.Changeset.for_create(
            :approve,
            %{campaign_id: campaign.campaign_id, reason: "test"},
            actor: member
          )
          |> Ash.create(authorize?: false)

        {:ok, _lease} =
          Lease
          |> Ash.Changeset.for_create(:record, %{
            chain_id: chain_id,
            market: market,
            transaction_hash: tx2,
            log_index: 0,
            block_number: 1_001,
            block_hash: block_hash,
            placement_id: placement.placement_id,
            slot: 0,
            buyer: advertiser,
            campaign_id: campaign.campaign_id,
            paid_usdc: 1_000_000,
            starts_at: DateTime.add(DateTime.utc_now(), -3600, :second),
            ends_at: DateTime.add(DateTime.utc_now(), 3600, :second),
            nonce: 1
          })
          |> Ash.create(authorize?: false)

        Application.put_env(:regents, :read_only, true)

        request = %{
          about: :general,
          task: %{tags: [], kind: nil},
          surface: :json,
          context: "/patchbay/app"
        }

        reader = %{kind: :visitor, id: "ro-visitor-1", wallet: nil, evidence: []}

        {offers, queries} =
          count_repo_queries(fn ->
            Serving.serve(request, reader)
          end)

        assert [offer] = offers
        assert String.starts_with?(offer.delivery_id, "ro:")
        assert offer.delivered_date == Date.utc_today()

        refute Enum.any?(queries, fn {_src, sql} ->
                 is_binary(sql) and String.contains?(sql, "INSERT INTO")
               end)

        # Deterministic across repeated reads on the same day.
        assert [offer2] = Serving.serve(request, reader)
        assert offer2.delivery_id == offer.delivery_id
      end)
    end

    test "Offers.Receipt signs without static RegentsWeb coupling and lib/regents/patchbay has zero RegentsWeb AST refs" do
      payload = %{
        campaign_id: "0x" <> String.duplicate("a", 64),
        placement_id: 1,
        slot: 0,
        surface: "json",
        context: "/patchbay/app",
        delivered_date: "2026-12-21"
      }

      token = Receipt.sign_delivery(payload)
      assert String.starts_with?(token, "0x")
      assert :ok == Receipt.verify_delivery(payload, token)
      assert {:error, :invalid_receipt} == Receipt.verify_delivery(%{payload | slot: 1}, token)

      domain_root = Path.expand("../../../lib/regents/patchbay", __DIR__)

      web_refs =
        Path.wildcard(Path.join(domain_root, "**/*.ex"))
        |> Enum.filter(fn path ->
          ast = Code.string_to_quoted!(File.read!(path))

          {_ast, found?} =
            Macro.prewalk(ast, false, fn
              {:__aliases__, _, [:RegentsWeb | _]} = node, _acc -> {node, true}
              node, acc -> {node, acc}
            end)

          found?
        end)

      assert web_refs == [],
             "Expected 0 RegentsWeb.* AST references in lib/regents/patchbay, got: #{inspect(web_refs)}"
    end
  end

  describe "Rank 5: Cross-client Hosted MCP <-> tool_manifest.json <-> docs parity" do
    test "canonical Patchbay tool names align across Hosted MCP and tool_manifest.json with zero banned copy" do
      hosted =
        AshAi.Info.tools(AgentTools)
        |> MapSet.new(&Atom.to_string(&1.name))

      manifest =
        :regents
        |> Application.app_dir("priv/patchbay/tool_manifest.json")
        |> File.read!()
        |> Jason.decode!()

      by_hosted =
        manifest["tools"]
        |> Enum.filter(& &1["hosted_name"])
        |> Map.new(&{&1["hosted_name"], &1})

      for canonical <- [
            "patchbay_get_help",
            "patchbay_read_offers",
            "patchbay_read_wallet_bench",
            "patchbay_list_critical_cves",
            "patchbay_list_playbooks",
            "patchbay_get_known_fixes"
          ] do
        assert MapSet.member?(hosted, canonical), "Hosted MCP missing #{canonical}"
        entry = Map.get(by_hosted, canonical)
        assert entry != nil, "tool_manifest.json missing hosted_name #{canonical}"
        assert entry["webmcp_name"] == canonical
        assert get_in(entry, ["interfaces", "webmcp"]) == canonical
        assert get_in(entry, ["interfaces", "mcp"]) == canonical
      end

      docs_root = Path.expand("../../..", __DIR__)

      for rel <- [
            "lib/regents_web/patchbay/pages_md/docs.md.eex",
            "lib/regents_web/patchbay/pages_md/webmcp.md.eex",
            "lib/regents_web/patchbay/forum/board_md/agent_setup.md.eex",
            "priv/patchbay/public/docs_agents.md"
          ] do
        body = File.read!(Path.join(docs_root, rel))

        refute Regex.match?(~r/fail[- ]closed|failing closed/i, body),
               "Found banned public copy in #{rel}"
      end
    end
  end
end
