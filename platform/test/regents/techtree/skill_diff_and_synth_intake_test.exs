defmodule Regents.Techtree.SkillDiffAndSynthIntakeTest do
  @moduledoc """
  Regression tests for:
  - R06: Unified diff patch rendering skips file headers outside hunks while
    preserving removed/added lines inside hunks that resemble file headers
    (`----`, `---help`, `+++foo`, `++++`).
  - R07: Readers (`Package.inspect_skills_intake/2`, `SkillDiff`,
    `Factory.get_order_artifacts_for_insight/1`, and `OrderTrackLive`) honor
    accepted `synthesize_env: true` archives containing `< 3` starter cases
    without an embedded `env_request.json`, preserving original bytes & digest.
  """
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, SkillDiff}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Techtree.OrderTrackLive

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  defp make_tgz(entries) do
    path =
      Path.join(System.tmp_dir!(), "skill-diff-r07-#{System.unique_integer([:positive])}.tar.gz")

    try do
      :ok =
        :erl_tar.create(
          String.to_charlist(path),
          Enum.map(entries, fn {entry_path, body} -> {String.to_charlist(entry_path), body} end),
          [:compressed]
        )

      File.read!(path)
    after
      File.rm(path)
    end
  end

  describe "R06: SkillDiff.from_patch/2 unified diff header vs hunk content state" do
    test "skips file headers outside hunks and preserves ----, --help, and +++ lines inside hunks" do
      patch = """
      --- a/SKILL.md
      +++ b/SKILL.md
      @@ -1,4 +1,4 @@
       # CLI Skill
      ----
      ---help
       keep me
      +++foo
      ++++
      --- a/OTHER.md
      +++ b/OTHER.md
      @@ -1,1 +1,1 @@
      -old
      +new
      """

      diff = SkillDiff.from_patch(patch)

      assert diff.mode == :patch
      assert diff.changed? == true
      assert diff.stats.removed_lines == 3
      assert diff.stats.added_lines == 3
      assert diff.stats.unchanged_lines == 2

      del_texts = for r <- diff.unified_lines, r.kind == :del, do: r.text
      ins_texts = for r <- diff.unified_lines, r.kind == :ins, do: r.text
      all_texts = Enum.map(diff.unified_lines, & &1.text)

      assert del_texts == ["---", "--help", "old"]
      assert ins_texts == ["++foo", "+++", "new"]
      refute Enum.any?(all_texts, &String.contains?(&1, "a/SKILL.md"))
      refute Enum.any?(all_texts, &String.contains?(&1, "b/SKILL.md"))
      refute Enum.any?(all_texts, &String.contains?(&1, "a/OTHER.md"))
      refute Enum.any?(all_texts, &String.contains?(&1, "b/OTHER.md"))
    end
  end

  describe "R07: readers accept synthesized-env archives with < 3 starter cases and no env_request.json" do
    test "Package and SkillDiff preserve digest, metadata, starter cases, and diff when allow_synthesized_env is true" do
      original_skill = "# Deploy Skill\nRun migrations before rollout.\n"
      revised_skill = "# Deploy Skill\nWait for migrator exit code 0 before rollout.\n"

      case_1 =
        Jason.encode!(%{
          "prompt" => "How should migrations run before rollout?",
          "answer" => "Wait for exit code 0",
          "wrong" => "Run --rm and deploy immediately"
        })

      case_2 =
        Jason.encode!(%{
          "prompt" => "What happens on nonzero migration exit?",
          "answer" => "Abort before fly deploy",
          "wrong" => "Continue rollout"
        })

      tgz =
        make_tgz([
          {"SKILL.md", original_skill},
          {"cases/c1.json", case_1},
          {"cases/c2.json", case_2}
        ])

      expected_sha = Base.encode16(:crypto.hash(:sha256, tgz), case: :lower)

      # Without allow_synthesized_env, < 3 cases and no env_request.json is rejected.
      assert {:error, _} = Package.inspect_skills_intake(tgz)
      assert %{} == SkillDiff.extract_intake_cases(tgz)

      # With allow_synthesized_env: true, original bytes & digest are preserved, env_mode is synthesized_skill2env,
      # and both starter cases and original SKILL.md are readable.
      assert {:ok, inspection} = Package.inspect_skills_intake(tgz, allow_synthesized_env: true)
      assert inspection.sha256 == expected_sha
      assert inspection.size == byte_size(tgz)
      assert inspection.env_mode == "synthesized_skill2env"
      assert inspection.case_count == 2
      assert inspection.skill_md == original_skill

      cases = SkillDiff.extract_intake_cases(tgz, allow_synthesized_env: true)
      assert Map.keys(cases) |> Enum.sort() == ["c1", "c2"]
      assert cases["c1"].prompt == "How should migrations run before rollout?"
      assert cases["c2"].prompt == "What happens on nonzero migration exit?"

      diff =
        SkillDiff.build_for_delivery(
          manifest: %{"selected_skill_md" => revised_skill},
          material_archive: tgz,
          allow_synthesized_env: true
        )

      assert diff.mode == :full
      assert diff.original_md == original_skill
      assert diff.revised_md == revised_skill
      assert diff.changed? == true
    end

    test "Order artifacts reader and OrderTrackLive render metadata, starter cases, and diff for external synthesize_env orders" do
      GoldenPathDB.in_rollback(fn ->
        prev_read_only = Application.fetch_env(:regents, :read_only)
        Application.put_env(:regents, :read_only, false)

        try do
          account = GoldenPathDB.seed_human_account()
          human = Human.for_account(account)

          original_skill = "# Synth Skill\nCheck preconditions first.\n"

          tgz =
            make_tgz([
              {"SKILL.md", original_skill},
              {"cases/starter_a.json",
               Jason.encode!(%{
                 "prompt" => "Starter prompt A",
                 "answer" => "Exact answer A",
                 "wrong" => "Wrong answer A"
               })},
              {"cases/starter_b.json",
               Jason.encode!(%{
                 "prompt" => "Starter prompt B",
                 "answer" => "Exact answer B",
                 "wrong" => "Wrong answer B"
               })}
            ])

          assert {:ok, order} =
                   Factory.open_skills_promo(
                     %{
                       request_id: Ecto.UUID.generate(),
                       material_archive: tgz,
                       preferred_model: "gemini-4-neon",
                       target_effort: "high",
                       synthesize_env: true
                     },
                     actor: human
                   )

          assert Order.synthesized_env?(order)

          # get_order_artifacts_for_insight must select :runbook so ProjectsLive & FileversePublishWorker see synthesized_env? == true
          assert {:ok, artifacts} = Factory.get_order_artifacts_for_insight(order.id)
          assert Order.synthesized_env?(artifacts)

          socket = %Phoenix.LiveView.Socket{
            endpoint: RegentsWeb.Endpoint,
            assigns: %{
              __changed__: %{},
              flash: %{},
              access_context: %{principal: {:human, account}}
            }
          }

          {:ok, mounted} = OrderTrackLive.mount(%{"id" => order.id}, %{}, socket)
          assert mounted.assigns.auth_mode == :owner
          assert mounted.assigns.preflight.env_mode == "synthesized_skill2env"
          assert mounted.assigns.preflight.case_count == 2

          assert Map.keys(mounted.assigns.intake_cases) |> Enum.sort() == [
                   "starter_a",
                   "starter_b"
                 ]

          html = render_component(&OrderTrackLive.render/1, mounted.assigns)
          assert html =~ "Skill2Env auto-synthesis"
          assert html =~ order.title
        after
          case prev_read_only do
            {:ok, old} -> Application.put_env(:regents, :read_only, old)
            :error -> Application.delete_env(:regents, :read_only)
          end
        end
      end)
    end
  end
end
