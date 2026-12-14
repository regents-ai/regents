defmodule RegentsWeb.Techtree.SkillCheckLiveTest do
  use ExUnit.Case, async: true

  alias Regents.Techtree.SkillCheck
  alias Regents.Techtree.SkillCheck.Result
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillCheckLive

  @example_path Application.app_dir(:regents, "priv/techtree/public/skill-check/comparison.json")

  defp example_json do
    @example_path |> File.read!() |> Jason.decode!()
  end

  describe "Regents.Techtree.SkillCheck.Result.parse/1 parity guards" do
    test "parses the bundled Forge comparison example cleanly" do
      assert {:ok, result} = Result.parse(example_json())
      assert result.skill.name == "tdd"
      assert result.verdict == :improved
      assert result.counts == %{wins: 3, losses: 0, ties: 3, unresolved: 0, graded: 6, planned: 6}
      assert [_, _, _, _, _, _] = result.tasks
    end

    test "accepts JSON integer rewards and agent_seconds and normalizes them to floats" do
      data =
        example_json()
        |> Map.put("mean_delta", 1)
        |> put_in(["baseline", "mean_reward"], 0)
        |> put_in(["baseline", "agent_seconds"], 0)
        |> put_in(["candidate", "mean_reward"], 1)
        |> put_in(["candidate", "agent_seconds"], 42)
        |> put_in(["held_out", "baseline_mean_reward"], 0)
        |> put_in(["held_out", "candidate_mean_reward"], 1)
        |> put_in(["held_out", "mean_delta"], 1)
        |> update_in(["pairs", Access.at(0)], fn pair ->
          Map.merge(pair, %{"baseline_reward" => 0, "candidate_reward" => 1})
        end)

      assert {:ok, result} = Result.parse(data)
      assert result.mean_delta === 1.0
      assert result.baseline.mean_reward === 0.0
      assert result.baseline.agent_seconds === 0.0
      assert result.candidate.mean_reward === 1.0
      assert result.candidate.agent_seconds === 42.0
      assert result.held_out.mean_delta === 1.0
    end

    test "accepts zero-graded comparison when mean rewards are nil" do
      zero_part = %{
        "baseline_mean_reward" => nil,
        "candidate_mean_reward" => nil,
        "mean_delta" => nil,
        "losses" => 0,
        "pairs_graded" => 0,
        "pairs_planned" => 0,
        "task_ids" => [],
        "ties" => 0,
        "unresolved" => 0,
        "verdict" => "inconclusive",
        "wins" => 0
      }

      data =
        example_json()
        |> Map.merge(%{
          "mean_delta" => nil,
          "wins" => 0,
          "losses" => 0,
          "ties" => 0,
          "unresolved" => 0,
          "pairs_graded" => 0,
          "pairs_planned" => 0,
          "pairs" => [],
          "verdict" => "inconclusive",
          "held_out" => zero_part,
          "study" => zero_part
        })
        |> put_in(["baseline", "mean_reward"], nil)
        |> put_in(["candidate", "mean_reward"], nil)

      assert {:ok, result} = Result.parse(data)
      assert result.counts.graded == 0
      assert result.counts.planned == 0
      assert result.tasks == []
    end

    test "rejects pairs_graded exceeding pairs_planned in overall, held_out, and study" do
      base = example_json()

      assert :error =
               base
               |> Map.merge(%{"pairs_graded" => 7, "wins" => 4})
               |> Result.parse()

      assert :error =
               base
               |> update_in(["held_out"], &Map.merge(&1, %{"pairs_graded" => 4, "wins" => 2}))
               |> Result.parse()

      assert :error =
               base
               |> update_in(["study"], &Map.merge(&1, %{"pairs_graded" => 4, "wins" => 3}))
               |> Result.parse()
    end

    test "rejects inconsistent tally sums (wins + losses + ties != pairs_graded)" do
      base = example_json()

      assert :error = Map.put(base, "wins", 99) |> Result.parse()
      assert :error = put_in(base, ["held_out", "wins"], 2) |> Result.parse()
      assert :error = put_in(base, ["study", "losses"], 1) |> Result.parse()
    end

    test "rejects graded + unresolved != pairs_planned across all scopes" do
      base = example_json()

      assert :error = Map.put(base, "unresolved", 1) |> Result.parse()
      assert :error = put_in(base, ["held_out", "unresolved"], 1) |> Result.parse()
      assert :error = put_in(base, ["study", "unresolved"], 1) |> Result.parse()
    end

    test "rejects whitespace-only strings in text fields" do
      base = example_json()

      assert :error = Map.put(base, "summary", "   \n\t ") |> Result.parse()
      assert :error = put_in(base, ["candidate_skill", "name"], "   ") |> Result.parse()
      assert :error = Map.put(base, "comparison_id", "  ") |> Result.parse()
      assert :error = Map.put(base, "not_established", ["   "]) |> Result.parse()
      assert :error = put_in(base, ["comparability", "violations"], ["\t"]) |> Result.parse()
      assert :error = put_in(base, ["pairs", Access.at(0), "task_id"], " ") |> Result.parse()
    end

    test "rejects invalid sha256 digest formats" do
      base = example_json()

      assert :error =
               put_in(base, ["candidate_skill", "digest"], "sha256:not-hex") |> Result.parse()

      assert :error =
               put_in(base, ["baseline_skill"], %{"name" => "old", "digest" => "md5:1234"})
               |> Result.parse()

      assert :error =
               put_in(base, ["tasks_from", "collection_digest"], "sha256:ABC123")
               |> Result.parse()

      assert :error =
               put_in(base, ["comparability", "baseline_configuration_digest"], "bad")
               |> Result.parse()
    end

    test "rejects zero or negative attempt numbers in regressions" do
      base = example_json()

      assert :error =
               Map.put(base, "regressions", [
                 %{"task_id" => "t1", "attempts_lost" => [0], "attempts_won" => []}
               ])
               |> Result.parse()

      assert :error =
               Map.put(base, "regressions", [
                 %{"task_id" => "t1", "attempts_lost" => [1], "attempts_won" => [-1]}
               ])
               |> Result.parse()

      assert {:ok, parsed} =
               Map.put(base, "regressions", [
                 %{"task_id" => "t1", "attempts_lost" => [1], "attempts_won" => [2]}
               ])
               |> Result.parse()

      assert [%{task_id: "t1", attempts_lost: [1], attempts_won: [2]}] = parsed.regressions
    end
  end

  describe "Regents.Techtree.SkillCheck.open/1 URL allowlist" do
    test "rejects disallowed hosts, schemes, ports, userinfo, and bare origins without network" do
      for invalid <- [
            "",
            "   ",
            "http://raw.githubusercontent.com/regents-ai/regents/main/comparison.json",
            "https://example.com/comparison.json",
            "https://user:pass@raw.githubusercontent.com/regents-ai/regents/main/comparison.json",
            "https://raw.githubusercontent.com:8443/regents-ai/regents/main/comparison.json",
            "https://raw.githubusercontent.com",
            "https://raw.githubusercontent.com/",
            "https://gist.githubusercontent.com/"
          ] do
        assert {:error, :not_opened} = SkillCheck.open(invalid),
               "expected :not_opened for #{inspect(invalid)}"
      end
    end
  end

  describe "Hosted /techtree/skill-check HTML and Markdown routes" do
    test "GET /techtree/skill-check renders bundled example and migrated regents-ai/regents link" do
      conn =
        Plug.Test.conn(:get, "/techtree/skill-check")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)
      assert Floki.find(doc, "#skill-check-verdict") != []

      assert conn.resp_body =~
               "https://github.com/regents-ai/regents/tree/main/techtree/skill-check"

      assert conn.resp_body =~ "tdd"
    end

    test "failed ?src= reading shows warning notice and clears example score in Markdown and LiveView" do
      reading = SkillCheckLive.reading("https://example.com/bad.json")
      assert {:error, message} = reading
      assert message =~ "raw HTTPS address"

      md = SkillCheckLive.markdown(reading)
      assert md =~ "# Skill Check"
      assert md =~ message
      refute md =~ "## Scores"

      conn =
        Plug.Test.conn(:get, "/techtree/skill-check?src=https://example.com/bad.json")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert Plug.Conn.get_resp_header(conn, "content-type") |> hd() =~ "text/markdown"
      assert conn.resp_body =~ message
      refute conn.resp_body =~ "## Scores"
    end
  end
end
