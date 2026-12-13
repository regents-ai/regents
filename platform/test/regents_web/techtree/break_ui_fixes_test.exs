defmodule RegentsWeb.Techtree.BreakUiFixesTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentsWeb.Techtree.{
    AdoptionCard,
    BreakUiFixtures,
    CampaignFacts,
    CoreComponents,
    Format,
    OrderTrackLive,
    OrdersLive,
    ResultAssessment,
    ServiceLive,
    Services,
    TrainCopy,
    WalletBenchCopy
  }

  alias Regents.Techtree.Factory.SkillPreflight
  alias RegentsWeb.AdminPilotsLive
  alias RegentsWeb.Techtree.Components.{ShareDialog, SkillInsights, UpliftProcess}

  describe "Format numeric, byte, duration, and date guards" do
    test "formats integers, floats, currency, and byte rollups cleanly" do
      assert Format.int(1_000_000) == "1,000,000"
      assert Format.int(-998_716) == "-998,716"
      assert Format.number(0.1 + 0.2, 4) == "0.3"
      assert Format.number(12_345.6789, 2) == "12,345.68"

      assert Format.usd(1_234_567.89) == "$1,234,567.89"
      assert Format.usd_decimal(Decimal.new("12345678.90")) == "$12,345,678.90"
      assert Format.usd_decimal(Decimal.new("0.004")) == "under $0.01"
      assert Format.cents(123_456) == "$1,234.56"

      assert Format.bytes(0) == "0 bytes"
      assert Format.bytes(1) == "1 byte"
      assert Format.bytes(1_536) == "1.5 KB"
      assert Format.bytes(1_572_864) == "1.5 MB"
      assert Format.bytes(1_288_490_189) == "1.20 GB"
    end

    test "rolls durations >= 60m up to hours and days" do
      assert Format.duration_elapsed(45) == "45s"
      assert Format.duration_elapsed(142) == "2m 22s"
      assert Format.duration_elapsed(7_200) == "2h"
      assert Format.duration_elapsed(4_622_400) == "53d 12h"

      assert Format.duration_compact(45) == "45s"
      assert Format.duration_compact(180) == "3m"
      assert Format.duration_compact(5_400) == "1h 30m"
      assert Format.duration_compact(4_622_400) == "53d 12h"
      assert WalletBenchCopy.duration(4_622_400) == "53d 12h"
    end

    test "guards epoch sentinels (< 2020-01-01) and marks future dates cleanly" do
      refute Format.valid_timestamp?(~U[1970-01-01 00:00:00Z])
      refute Format.valid_timestamp?(~D[1970-01-01])
      assert Format.format_date(~D[1970-01-01]) == "—"
      assert Format.format_datetime(~U[1970-01-01 00:00:00Z]) == "—"
      assert Format.format_iso_at("1970-01-01T00:00:00Z") == nil
      assert Format.format_iso_at("not-a-timestamp") == nil

      assert Format.format_date(~D[2026-04-12]) == "12 Apr 2026"
      assert Format.format_iso_at("2026-04-12T15:30:00Z") == "12 Apr 2026, 15:30 UTC"

      future_day = Date.add(Date.utc_today(), 30)
      assert String.starts_with?(Format.format_date(future_day), "Scheduled ")
      refute String.starts_with?(Format.format_date(future_day, allow_future?: true), "Scheduled ")
    end

    test "clamps percentages and guards zero denominators" do
      assert Format.clamp_pct(142.333) == 100.0
      assert Format.clamp_pct(-12.5) == 0.0
      assert Format.share_pct(5, 0) == 0.0
      assert Format.share_pct(15, 10) == 100.0
      assert TrainCopy.percent(%{solved: 0, attempts: 0}) == "0%"
      assert TrainCopy.percent(%{solved: 15, attempts: 10}) == "100%"
    end

    test "paginates lists cleanly and clamps out-of-range pages" do
      page1 = Format.paginate(Enum.to_list(1..100), 1, 25)
      assert page1.paginated?
      assert page1.total == 100
      assert page1.total_pages == 4
      assert page1.start_index == 1
      assert page1.end_index == 25
      assert length(page1.items) == 25

      page99 = Format.paginate(Enum.to_list(1..100), "99", 25)
      assert page99.page == 4
      assert page99.start_index == 76
      assert page99.end_index == 100
    end
  end

  describe "Pluralization agreement across Techtree copy modules" do
    test "uses singular nouns at count == 1" do
      assert Format.plural(1, "case", "cases") == "1 case"
      assert Format.plural(0, "case", "cases") == "0 cases"
      assert Format.plural(1_000, "case", "cases") == "1,000 cases"

      assert CampaignFacts.membership_words(%{"mode" => "committed", "count" => 1}) ==
               "1 task, fixed before either run"

      assert ResultAssessment.runs_words(1) == "1 run"
      assert ResultAssessment.runs_words(1_200) == "1,200 runs"

      assert TrainCopy.difference(%{
               final: %{original: %{solved: 1, attempts: 2}, improved: %{solved: 2, attempts: 2}}
             }) == "+1 attempt"

      eval_rows =
        AdoptionCard.rows(%{
          line: :evals,
          verdict: :pass_bar_met,
          manifest: %{"rerun_test" => %{"scorer" => "exact", "cases" => [%{"id" => "c1"}]}}
        })

      assert Enum.any?(eval_rows, &(&1.text =~ "1 held-out case"))

      env_rows =
        AdoptionCard.rows(%{
          line: :environments,
          verdict: :completed,
          manifest: %{"rerun_test" => %{"tasks" => ["t1"], "sound_bar" => 1.5}}
        })

      assert Enum.any?(env_rows, &(&1.text =~ "1 soundness-verified Harbor task"))
      assert Enum.any?(env_rows, &(&1.text =~ "100%"))

      ruling = %{
        "outcome" => "PASS",
        "criteria" => %{"C1" => %{"value" => "true"}}
      }

      assert WalletBenchCopy.verdict_line(ruling) == "Pass. 1 of 1 check met."
      assert WalletBenchCopy.dollars(Decimal.new("12345678.90")) == "$12,345,678.90"
      assert WalletBenchCopy.score(%{"criteria" => %{}, "outcome" => "PASS"}) == 5.0
    end
  end

  describe "UI component overflow, pagination, and fallback guards" do
    test "case_flip_matrix caps visible tag pills at 4 with expandable details and paginates large sets" do
      tags = Enum.map(1..19, &"very_long_failure_signal_tag_#{&1}")

      cases =
        Enum.map(1..60, fn i ->
          %{
            "id" => "case-#{i}",
            "original_solved" => 0,
            "selected_solved" => 1,
            "repeats" => 1,
            "failure_tags" => if(i == 1, do: tags, else: ["regression"])
          }
        end)

      html =
        render_component(&SkillInsights.case_flip_matrix/1, %{
          id: "test-cases",
          cases: cases,
          page: 1,
          page_size: 25
        })

      assert html =~ "Showing 1–25 of 60 cases"
      assert html =~ "id=\"test-cases-pager\""
      assert html =~ "class=\"skill-tags__more\""
      assert html =~ "+15"
      refute html =~ ">case-26<"
    end

    test "pager hides when total fits on a single page" do
      small = Format.paginate([1, 2, 3], 1, 25)
      html = render_component(&CoreComponents.pager/1, %{id: "p1", pagination: small, event: "go"})
      assert String.trim(html) == ""
    end

    test "ShareDialog omits empty img src and wires data-img-fallback on valid posters" do
      base_story = %{
        eyebrow: "TEST",
        alt: "Poster",
        share_path: "/techtree/share/train/demo",
        post_text: "Demo",
        private_link?: false,
        video_path: "/video.mp4",
        gif_path: "/video.gif",
        filename_base: "demo"
      }

      empty_html =
        render_component(&ShareDialog.share_dialog/1, %{
          id: "share-empty",
          story: Map.put(base_story, :poster_path, "")
        })

      refute empty_html =~ "<img"

      present_html =
        render_component(&ShareDialog.share_dialog/1, %{
          id: "share-ok",
          story: Map.put(base_story, :poster_path, "/poster.png")
        })

      assert present_html =~ "data-img-fallback=\"hide\""
    end

    test "UpliftProcess.from_project caps rendered map leaves while keeping exact total counts" do
      cases =
        Enum.map(1..100, fn i ->
          %{
            "id" => "c-#{i}",
            "original_solved" => 0,
            "selected_solved" => 1,
            "repeats" => 1
          }
        end)

      model =
        UpliftProcess.from_project(%{
          id: "proj-1",
          line: :skills,
          title: "Huge project",
          verdict: :improved,
          package_sha256: String.duplicate("a", 64),
          manifest: %{"cases" => cases, "success" => "Improve pass rate"}
        })

      assert model.counts.total == 100
      assert model.counts.verified == 100
      rendered_leaves = Enum.flat_map(model.branches, & &1.leaves)
      assert length(rendered_leaves) == 24
    end

    test "SkillPreflight guards against false-positive model mismatch when active matches resolved" do
      verified =
        SkillPreflight.assess(%{
          preferred_model: "nvidia/custom-70b-fp8",
          live_progress: %{
            "target_model" => "nvidia/custom-70b-fp8",
            "preflight" => %{"model_matched" => false}
          }
        })

      assert verified.model_parity == "verified"

      mismatch =
        SkillPreflight.assess(%{
          preferred_model: "nvidia/custom-70b-fp8",
          live_progress: %{
            "target_model" => "nvidia/nemotron-4b-instruct",
            "preflight" => %{"model_matched" => false}
          }
        })

      assert mismatch.model_parity == "mismatch"
    end

    test "env_evolution_card formats floats, KB sizes, plurals, and thousands separators cleanly" do
      env = %{
        "frozen_final_sha256" => String.duplicate("a", 64),
        "frozen_final_untouched" => true,
        "skillevaluator_score_before" => 0.30000000000000004,
        "skillevaluator_score_after" => 99.99999999,
        "regression_probes_added" => 1_284,
        "initial" => %{
          "qualified_cases" => 1,
          "splits" => %{"working" => 1_284, "selection" => 1_284, "frozen_final" => 1_000_000},
          "size" => %{"compressed_bytes" => 1_284_567}
        },
        "final" => %{
          "size" => %{"compressed_bytes" => 2_560_000},
          "regression_probes" => [
            %{"id" => "probe-1", "category" => "boundary", "targeted_rule" => "r1", "checks_count" => 1_284}
          ]
        }
      }

      html = render_component(&SkillInsights.env_evolution_card/1, %{id: "evo", env_evolution: env})

      assert html =~ "1 qualified task (1,284/1,284/1,000,000) · 1,254.46 KB"
      assert html =~ "+1,284 boundary probes"
      assert html =~ "2,500 KB"
      assert html =~ "0.3 → 100 / 100"
      refute html =~ "0.30000000000000004"
      refute html =~ "2.5e3"
      assert SkillInsights.human_env_mode("synthesized_skill2env") == "Skill2Env auto-synthesis"
    end

    test "AdminPilotsLive paginates 1,000-row huge mode and formats worst/one modes cleanly" do
      {:ok, base_socket} =
        AdminPilotsLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{
          assigns: %{__changed__: %{}, live_action: :index, flash: %{}}
        })

      huge_assigns =
        base_socket.assigns
        |> Map.merge(BreakUiFixtures.admin_pilots_index_assigns(:huge, %{}))

      huge_html = render_component(&AdminPilotsLive.render/1, huge_assigns)
      assert huge_html =~ "Showing 1–25 of 1,000 orders"
      assert huge_html =~ "Showing 1–25 of 200 outreach entries"
      assert huge_html =~ "Showing 1–25 of 200 enquiries"
      assert huge_html =~ "1,284 quarantined Stripe webhooks"
      refute huge_html =~ "webhook(s)"

      {:noreply, page2_socket} =
        AdminPilotsLive.handle_event(
          "orders_page",
          %{"page" => "2"},
          %{base_socket | assigns: huge_assigns}
        )

      page2_html = render_component(&AdminPilotsLive.render/1, page2_socket.assigns)
      assert page2_html =~ "Showing 26–50 of 1,000 orders"

      worst_assigns =
        base_socket.assigns
        |> Map.merge(BreakUiFixtures.admin_pilots_index_assigns(:worst, %{}))

      worst_html = render_component(&AdminPilotsLive.render/1, worst_assigns)
      assert worst_html =~ "4 paid jobs"
      assert worst_html =~ "1,284 quarantined Stripe webhooks"
      assert worst_html =~ "0 / 3"
      assert worst_html =~ "1,000,000"
      refute worst_html =~ "-3 / 3"
      refute worst_html =~ "paid job(s)"
      refute worst_html =~ "webhook(s)"

      one_assigns =
        base_socket.assigns
        |> Map.merge(BreakUiFixtures.admin_pilots_index_assigns(:one, %{}))

      one_html = render_component(&AdminPilotsLive.render/1, one_assigns)
      assert one_html =~ "1 paid job"
      assert one_html =~ "1 quarantined Stripe webhook"

      {:ok, show_base} =
        AdminPilotsLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{
          assigns: %{__changed__: %{}, live_action: :show, flash: %{}}
        })

      worst_show_html =
        render_component(
          &AdminPilotsLive.render/1,
          Map.merge(show_base.assigns, BreakUiFixtures.admin_pilots_show_assigns(:worst, "any"))
        )

      refute worst_show_html =~ "1970"
      refute worst_show_html =~ "No refund due."
      assert worst_show_html =~ "Starting score 0.3."
      assert worst_show_html =~ "Observed score 0.3."
      assert worst_show_html =~ "Retained score 1."
      assert worst_show_html =~ "0.3 → 100 / 100"
      assert worst_show_html =~ "2,500 KB"
      assert worst_show_html =~ "1.20 GB"
      assert worst_show_html =~ "Skill2Env auto-synthesis"
      assert worst_show_html =~ "Refund due"

      one_show_html =
        render_component(
          &AdminPilotsLive.render/1,
          Map.merge(show_base.assigns, BreakUiFixtures.admin_pilots_show_assigns(:one, "any"))
        )

      assert one_show_html =~ "1 byte"
      refute one_show_html =~ "1 bytes"
      refute one_show_html =~ "2026-01-01T07:32:01Z"
    end

    test "OrdersLive detail renders a single consistent refund line and real model mismatch" do
      {:ok, base_socket} =
        OrdersLive.mount(%{}, %{"client_tag" => "test"}, %Phoenix.LiveView.Socket{
          assigns: %{__changed__: %{}, live_action: :show, flash: %{}}
        })

      assigns =
        base_socket.assigns
        |> Map.put(:access_context, BreakUiFixtures.dev_access_context(base_socket))
        |> Map.put(:signed_out_reason, nil)
        |> Map.merge(
          BreakUiFixtures.orders_show_assigns(:worst, "00000001-0000-4000-8000-000000000001")
        )

      html = render_component(&OrdersLive.render/1, assigns)

      assert html =~ "Stripe refund queued: $425.00 to your card via Stripe."
      refute html =~ "Refund due: $425.00"
      assert html =~ "nvidia/nemotron-4b-instruct"
      assert html =~ "Skill2Env auto-synthesis"
    end

    test "OrderTrackLive clamps impossible solved/attempts totals and formats stages" do
      assigns =
        %{
          diff_mode: "side_by_side",
          case_filter: "all",
          cases_page: 1,
          subscribed_order_id: nil,
          break_ui_mode: :worst,
          flash: %{}
        }
        |> Map.merge(BreakUiFixtures.order_track_assigns(:worst, "break-ui-order"))

      html = render_component(&OrderTrackLive.render/1, assigns)
      assert html =~ "100.0% (100/100)"
      refute html =~ "(142/100)"
      assert html =~ "tt-dir-arrow"
      assert html =~ "Skill2Env auto-synthesis"
    end

    test "ServiceLive paginates 200 experiments and clamps impossible >100% pass scores" do
      {:ok, base_socket} =
        ServiceLive.mount(%{}, %{"client_tag" => "test"}, %Phoenix.LiveView.Socket{
          assigns: %{__changed__: %{}, live_action: :skills, flash: %{}}
        })

      huge_assigns =
        base_socket.assigns
        |> Map.put(:access_context, BreakUiFixtures.dev_access_context(base_socket))
        |> Map.put(:signed_in?, false)
        |> Map.merge(BreakUiFixtures.service_assigns(:huge, Services.fetch!(:skills)))

      huge_html = render_component(&ServiceLive.render/1, huge_assigns)
      assert huge_html =~ "Showing 1–25 of 200 experiments"
      assert huge_html =~ "id=\"skill-experiments-pager\""

      worst_assigns =
        base_socket.assigns
        |> Map.put(:access_context, BreakUiFixtures.dev_access_context(base_socket))
        |> Map.put(:signed_in?, false)
        |> Map.merge(BreakUiFixtures.service_assigns(:worst, Services.fetch!(:skills)))

      worst_html = render_component(&ServiceLive.render/1, worst_assigns)
      assert worst_html =~ "100/100"
      refute worst_html =~ "142/100"
    end
  end
end
