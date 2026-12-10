defmodule RegentsWeb.Techtree.BreakUiFixesTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentsWeb.Techtree.{
    AdoptionCard,
    CampaignFacts,
    CoreComponents,
    Format,
    ResultAssessment,
    TrainCopy,
    WalletBenchCopy
  }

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
  end
end
