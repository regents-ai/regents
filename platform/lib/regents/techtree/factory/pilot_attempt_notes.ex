defmodule Regents.Techtree.Factory.PilotAttemptNotes do
  @moduledoc "Verifies private search receipts before they can be shown to a founder or released."
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Projects.{Manifest, Package}

  @catalog_path Application.app_dir(:regents, "priv/techtree/attempt_note_catalog.json")
  @external_resource @catalog_path
  @catalog @catalog_path |> File.read!() |> Jason.decode!()
  @plan ~w(schema job_id order_id attempt_id started_at lane family family_attempt variant round hypothesis test metric test_inputs_sha256 incumbent_sha256 score_before)
  @result ~w(schema plan_sha256 status proposed_sha256 retained_sha256 retained_score score observations decision reason)
  @variant ~r/\A[a-z][a-z0-9_]{0,95}\z/
  @sha ~r/\A[0-9a-f]{64}\z/

  def valid?(trace, order, job) do
    notes = Map.get(trace, "attempt_notes", [])

    with true <- is_list(notes),
         {:ok, rows} <- unpack(notes, order, job),
         true <- unique_attempts?(rows),
         true <- consistent_sequence?(trace["rounds"], rows) do
      matches_rounds?(trace["rounds"], rows)
    else
      _ -> false
    end
  end

  def for_review(trace, order) do
    with {:ok, data} <- Jason.decode(trace),
         {:ok, rows} <- unpack(data["attempt_notes"] || [], order, order.external_job_id) do
      rows
    else
      _ -> []
    end
  end

  defp unpack(notes, order, job) when is_list(notes) do
    Enum.reduce_while(notes, {:ok, []}, fn row, {:ok, acc} ->
      case unpack_note(row, order, job) do
        {:ok, note} -> {:cont, {:ok, [note | acc]}}
        _ -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      error -> error
    end
  end

  defp unpack(_, _, _), do: :error

  defp unpack_note(%{"plan" => p, "result" => r} = packet, order, job)
       when map_size(packet) == 2 do
    with {:ok, plan, sha} <- decode(p),
         true <- valid_plan?(plan, order, job),
         {:ok, outcome, result_sha} <- outcome(r, plan, sha) do
      {:ok, %{plan: plan, result: outcome, plan_sha: sha, result_sha: result_sha}}
    end
  end

  defp unpack_note(_, _, _), do: :error

  defp decode(%{"body" => body, "sha256" => sha} = wrapper)
       when map_size(wrapper) == 2 and is_binary(body) do
    with true <- Package.sha256(body) == sha,
         {:ok, %{} = obj} <- Manifest.decode_unique(body, "attempt evidence"),
         do: {:ok, obj, sha}
  end

  defp decode(_), do: :error

  defp valid_plan?(plan, order, job) do
    lane = Order.bridge_kind(order.lane)

    valid_plan_identity?(plan, order, job, lane) and strategy?(plan, Map.fetch!(@catalog, lane)) and
      positive?(plan["round"]) and positive?(plan["family_attempt"]) and
      (is_nil(plan["score_before"]) or is_number(plan["score_before"])) and
      pattern?(plan["incumbent_sha256"], @sha) and pattern?(plan["test_inputs_sha256"], @sha)
  end

  defp strategy?(plan, catalog) do
    pattern?(plan["variant"], @variant) and is_binary(plan["hypothesis"]) and
      catalog["families"][plan["family"]] == plan["hypothesis"] and
      catalog["test"] == plan["test"] and catalog["metric"] == plan["metric"]
  end

  defp valid_plan_identity?(plan, order, job, lane) do
    keys?(plan, @plan) and plan["schema"] == "factory-attempt-plan/1" and
      plan["order_id"] == order.id and
      plan["job_id"] == job and plan["lane"] == lane and
      match?({:ok, _}, Ecto.UUID.cast(plan["attempt_id"])) and
      is_binary(plan["started_at"]) and
      match?({:ok, _, _}, DateTime.from_iso8601(plan["started_at"]))
  end

  defp outcome(nil, _, _), do: {:ok, nil, nil}

  defp outcome(packet, plan, plan_sha) do
    with {:ok, result, sha} <- decode(packet),
         true <-
           keys?(result, @result) and result["schema"] == "factory-attempt-result/1" and
             result["plan_sha256"] == plan_sha,
         true <-
           pattern?(result["proposed_sha256"], @sha) and pattern?(result["retained_sha256"], @sha),
         true <- justified?(plan, result) do
      {:ok, result, sha}
    end
  end

  defp justified?(p, %{"status" => "invalid_proposal"} = r),
    do:
      r["decision"] == "discard" and r["reason"] in ~w(invalid_format invalid_task) and
        is_nil(r["score"]) and r["observations"] == [] and unchanged?(p, r)

  defp justified?(p, %{"status" => "measured"} = r) do
    evidence?(p["lane"], r["score"], r["observations"]) and decision?(p, r)
  end

  defp justified?(_, _), do: false

  defp decision?(p, %{"decision" => "keep"} = r) do
    reason = r["reason"]

    improves? =
      if is_nil(p["score_before"]),
        do: reason in ~w(first_measured_candidate improved_incumbent),
        else: reason == "improved_incumbent" and r["score"] > p["score_before"]

    improves? and r["score"] == r["retained_score"] and
      p["incumbent_sha256"] != r["retained_sha256"]
  end

  defp decision?(p, %{"decision" => "discard", "reason" => "no_retained_improvement"} = r),
    do: unchanged?(p, r)

  defp decision?(_, _), do: false

  defp unchanged?(p, r),
    do: p["incumbent_sha256"] == r["retained_sha256"] and p["score_before"] == r["retained_score"]

  defp evidence?("skill", score, rows) when is_number(score) and is_list(rows) and rows != [] do
    Enum.all?(rows, &valid_skill_observation?/1) and
      unique_by?(rows, &{&1["case_id"], &1["repeat"]}) and
      Enum.sum(Enum.map(rows, & &1["score"])) == score
  end

  defp evidence?(lane, score, [row]) when is_number(score) and is_map(row) do
    observation_values?(lane, row) and metric?(lane, score, row)
  end

  defp evidence?(_, _, _), do: false

  defp observation_values?("environment", row) do
    Enum.all?(row, fn
      {"autofa_clean", value} -> is_boolean(value)
      {_key, value} -> is_number(value)
    end)
  end

  defp observation_values?(_lane, row), do: Enum.all?(Map.values(row), &is_number/1)

  defp valid_skill_observation?(%{"case_id" => id, "repeat" => repeat, "score" => score} = row) do
    map_size(row) == 3 and is_binary(id) and byte_size(id) in 1..256 and String.printable?(id) and
      positive?(repeat) and score in [0, 1]
  end

  defp valid_skill_observation?(_), do: false

  defp metric?("eval", score, row),
    do: keys?(row, ~w(accepted_controls submitted_cases)) and row["accepted_controls"] == score

  defp metric?("environment", score, row) do
    required = ~w(sound_tasks proposed_tasks)
    allowed = ~w(sound_tasks proposed_tasks repair_rounds autofa_clean)

    Enum.all?(required, &Map.has_key?(row, &1)) and
      Enum.all?(Map.keys(row), &(&1 in allowed)) and
      row["sound_tasks"] == score
  end

  defp metric?("model", score, row),
    do: keys?(row, ~w(nll base_nll validation_cases training_cases)) and score == -row["nll"]

  defp metric?("forecasting", score, row),
    do: keys?(row, ~w(crps wql mase coverage_80 origins)) and score == -row["crps"]

  defp metric?("model_climb", score, row),
    do:
      keys?(row, ~w(candidate_score parent_score delta_points benchmark_cases)) and
        score == row["delta_points"]

  defp metric?(_, _, _), do: false

  defp unique_attempts?(rows) do
    completed = Enum.filter(rows, & &1.result)
    unique_by?(rows, & &1.plan["attempt_id"]) and unique_by?(completed, & &1.plan["round"])
  end

  defp unique_by?(rows, key), do: MapSet.size(MapSet.new(rows, key)) == length(rows)

  defp consistent_sequence?(rounds, rows) do
    indexed = Map.new(rows, &{&1.plan["attempt_id"], &1})
    journal = Enum.filter(rounds, &is_map(&1["note"]))

    unique_by?(journal, & &1["round"]) and
      journal
      |> Enum.map(&indexed[&1["note"]["attempt_id"]])
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.all?(&consecutive?/1)
  end

  defp consecutive?([%{result: %{} = prev, plan: first}, %{plan: next}]) do
    next["round"] == first["round"] + 1 and next["score_before"] == prev["retained_score"] and
      next["incumbent_sha256"] == prev["retained_sha256"]
  end

  defp consecutive?(_), do: false

  defp matches_rounds?(rounds, rows) do
    indexed = Map.new(rows, &{&1.plan["attempt_id"], &1})
    Enum.all?(rounds, &round_matches?(&1, indexed))
  end

  defp round_matches?(%{"note" => ref} = round, indexed) when is_map(ref) do
    case indexed[ref["attempt_id"]] do
      %{result: %{} = result, plan: plan, result_sha: r, plan_sha: p} ->
        keys?(ref, ~w(attempt_id plan_sha256 result_sha256)) and
          ref["plan_sha256"] == p and ref["result_sha256"] == r and same_run?(round, plan, result)

      _ ->
        false
    end
  end

  defp round_matches?(round, _),
    do: Map.take(round, ~w(note family family_attempt variant score_before)) == %{}

  defp same_run?(round, plan, result) do
    Enum.all?(~w(family family_attempt variant score_before round), &(round[&1] == plan[&1])) and
      result["observations"] == round["observations"] and
      result["decision"] == "keep" == round["kept"] and
      result["score"] == Map.get(round, "observed_score", round["solved"])
  end

  defp keys?(map, keys),
    do: is_map(map) and map_size(map) == length(keys) and Enum.all?(keys, &Map.has_key?(map, &1))

  defp pattern?(value, regex), do: is_binary(value) and Regex.match?(regex, value)
  defp positive?(n), do: is_integer(n) and n > 0
end
