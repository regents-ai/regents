defmodule Regents.Techtree.Factory.PilotTrace do
  @moduledoc false

  alias Regents.Techtree.Projects.Package
  @max_bytes 2 * 1024 * 1024
  @top ~w(schema order_id job_id steps attempts rounds budget)
  @customer_rows %{
    "steps" => ~w(id kind started_at finished_at),
    "attempts" => ~w(step_id case_set case_id arm repeat outcome score started_at finished_at),
    "rounds" => ~w(round solved attempts kept started_at finished_at)
  }
  @legacy_rows %{
    "steps" => ~w(id kind started_at finished_at cost_cents),
    "attempts" =>
      ~w(step_id case_set case_id arm repeat outcome score started_at finished_at cost_cents),
    "rounds" => ~w(round solved attempts kept started_at finished_at)
  }
  @measurements %{
    evals: ~w(accepted_controls submitted_cases autofa_clean),
    environments: ~w(sound_tasks proposed_tasks repair_rounds autofa_clean),
    forecasting: ~w(crps wql mase coverage_80 origins),
    models: ~w(nll base_nll validation_cases training_cases),
    model_climb: ~w(candidate_score parent_score delta_points benchmark_cases)
  }
  @budget ~w(cap_cents reserved_cents accounted_cents stop_reason)
  @budget_optional ~w(session_seconds max_cents_per_hour max_lifetime_seconds)
  @customer_budget ~w(stop_reason)
  @customer_budget_optional ~w(session_seconds max_lifetime_seconds)

  def availability(_, nil), do: :ok

  def availability(nil, reason)
      when reason in ~w(complete_trace_exceeds_size_limit attempt_evidence_mismatch), do: :ok

  def availability(_, _), do: {:error, "Unrecognized or conflicting trace availability."}

  def validate(nil, _, _), do: {:ok, nil, nil}

  def validate(text, order, job) when is_binary(text) and byte_size(text) <= @max_bytes do
    with {:ok, %{"order_id" => id, "job_id" => ^job} = trace} <-
           Regents.Techtree.Projects.Manifest.decode_unique(text, "trace"),
         true <- id == order.id,
         true <- Regents.Techtree.Factory.PilotAttemptNotes.valid?(trace, order, job),
         true <- valid_trace_shape?(trace, order) do
      {:ok, text, Package.sha256(text)}
    else
      _ -> {:error, "The trace does not match this order, job, budget and export format."}
    end
  end

  def validate(_, _, _), do: {:error, "The trace must be JSON text up to 2 MiB."}

  @doc """
  Strips internal compute-cost and budget-cap fields from a stored trace JSON
  document before serving it to a customer or paired agent, failing closed if
  malformed or if any cost/cents key remains.
  """
  def customer_bytes(text) when is_binary(text) and byte_size(text) <= @max_bytes do
    with {:ok, %{} = trace} <- Jason.decode(text),
         sanitized = scrub_customer_trace(trace),
         false <- contains_cost_key?(sanitized) do
      {:ok, Jason.encode!(sanitized)}
    else
      _ -> {:error, "File unavailable."}
    end
  end

  def customer_bytes(_), do: {:error, "File unavailable."}

  defp valid_trace_shape?(trace, order) do
    (trace_format?(trace, order.lane, @customer_rows) and customer_budget?(trace["budget"])) or
      (trace_format?(trace, order.lane, @legacy_rows) and
         budget?(trace["budget"]) and trace["budget"]["cap_cents"] == order.cogs_cap_cents)
  end

  defp trace_format?(%{"schema" => "skills-run-trace/1"} = trace, :skills, row_spec) do
    exact_keys?(Map.delete(trace, "attempt_notes"), @top) and
      Enum.all?(row_spec, fn {key, fields} ->
        if(key == "rounds",
          do: is_list(trace[key]) and Enum.all?(trace[key], &row?(without_plan(&1), fields)),
          else: rows?(trace[key], fields)
        )
      end)
  end

  defp trace_format?(
         %{"schema" => "factory-run-trace/1", "line" => line} = trace,
         lane,
         row_spec
       ) do
    keys = Map.get(@measurements, lane)

    keys && line == Atom.to_string(lane) &&
      exact_keys?(Map.delete(trace, "attempt_notes"), ["line" | @top]) &&
      rows?(trace["steps"], row_spec["steps"]) && rows?(trace["attempts"], row_spec["attempts"]) &&
      is_list(trace["rounds"]) && Enum.all?(trace["rounds"], &metrics?(without_plan(&1), keys))
  end

  defp trace_format?(_, _, _), do: false

  defp without_plan(round) when is_map(round),
    do: Map.drop(round, ~w(family family_attempt variant score_before note))

  defp without_plan(other), do: other

  defp metrics?(%{"observations" => observations} = round, keys) when is_list(observations) do
    row?(
      Map.delete(round, "observations"),
      ~w(round metric observed_score kept started_at finished_at)
    ) and
      Enum.all?(observations, &observation?(&1, keys))
  end

  defp metrics?(_, _), do: false

  defp observation?(map, keys) when is_map(map),
    do:
      map_size(map) > 0 and
        Enum.all?(map, fn {key, value} ->
          key in keys and
            (is_number(value) or (key == "autofa_clean" and is_boolean(value)))
        end)

  defp observation?(_, _), do: false

  def failure(nil, _order), do: {:ok, nil}

  def failure(status, order) when is_map(status) do
    if budget?(status) and status["cap_cents"] == order.cogs_cap_cents,
      do: {:ok, status},
      else: {:error, "Invalid factory cost accounting."}
  end

  def failure(_, _), do: {:error, "Invalid factory cost accounting."}

  defp budget?(budget) when is_map(budget) do
    {sessions, budget} = Map.pop(budget, "sessions", [])
    {restarts, budget} = Map.pop(budget, "restarts", 0)
    {extra, required} = Map.split(budget, @budget_optional)

    is_integer(restarts) and restarts >= 0 and
      rows?(sessions, ~w(index reserved_cents accounted_cents seconds stop_confirmed)) and
      row?(required, @budget) and
      Enum.all?(Map.values(extra), &(is_nil(&1) or (is_number(&1) and &1 >= 0)))
  end

  defp budget?(_), do: false

  defp customer_budget?(budget) when is_map(budget) do
    {sessions, budget} = Map.pop(budget, "sessions", [])
    {restarts, budget} = Map.pop(budget, "restarts", 0)
    {extra, required} = Map.split(budget, @customer_budget_optional)

    is_integer(restarts) and restarts >= 0 and
      rows?(sessions, ~w(index seconds stop_confirmed)) and
      row?(required, @customer_budget) and
      Enum.all?(Map.values(extra), &(is_nil(&1) or (is_number(&1) and &1 >= 0)))
  end

  defp customer_budget?(_), do: false

  @cost_keys ~w(
    cost_cents
    cap_cents
    reserved_cents
    accounted_cents
    max_cents_per_hour
    compute_units
    compute_units_used
    balance_before_cu
    balance_after_cu
    usage_rate
    usage_rate_per_hr
    max_cu
    colab
  )

  defp scrub_customer_trace(value) when is_map(value) do
    value
    |> Map.drop(@cost_keys)
    |> Map.new(fn {k, v} -> {k, scrub_customer_trace(v)} end)
  end

  defp scrub_customer_trace(value) when is_list(value),
    do: Enum.map(value, &scrub_customer_trace/1)

  defp scrub_customer_trace(value), do: value

  defp contains_cost_key?(value) when is_map(value) do
    Enum.any?(value, fn {key, nested} ->
      key_str = key |> to_string() |> String.downcase()

      key_str in @cost_keys or
        String.ends_with?(key_str, "_cents") or String.contains?(key_str, "cost") or
        String.contains?(key_str, "cents") or
        String.starts_with?(key_str, "compute_units") or String.ends_with?(key_str, "_cu") or
        key_str in ~w(colab max_cu max_cents_per_hour usage_rate usage_rate_per_hr balance_before_cu balance_after_cu) or
        contains_cost_key?(nested)
    end)
  end

  defp contains_cost_key?(value) when is_list(value),
    do: Enum.any?(value, &contains_cost_key?/1)

  defp contains_cost_key?(_), do: false

  defp exact_keys?(map, fields), do: Enum.sort(Map.keys(map)) == Enum.sort(fields)
  defp rows?(rows, fields) when is_list(rows), do: Enum.all?(rows, &row?(&1, fields))
  defp rows?(_, _), do: false

  defp row?(
         %{"observations" => rows} = row,
         ~w(round solved attempts kept started_at finished_at) = fields
       ) do
    rows?(rows, ~w(case_id repeat score)) and row?(Map.delete(row, "observations"), fields)
  end

  defp row?(row, fields) when is_map(row),
    do: exact_keys?(row, fields) and Enum.all?(row, &value?/1)

  defp row?(_, _), do: false

  defp value?({key, value}) when key in ~w(started_at finished_at) and is_binary(value),
    do: match?({:ok, _, _}, DateTime.from_iso8601(value))

  defp value?({key, value})
       when key in ~w(repeat score round solved attempts cost_cents cap_cents reserved_cents accounted_cents index seconds),
       do: is_nil(value) or (is_number(value) and value >= 0)

  defp value?({key, value}) when key in ["stop_confirmed", "kept"],
    do: is_boolean(value) or is_nil(value)

  defp value?({"observed_score", value}), do: is_nil(value) or is_number(value)

  defp value?({_, nil}), do: true

  defp value?({_, value}) when is_binary(value),
    do: byte_size(value) <= 256 and String.printable?(value)

  defp value?(_), do: false
end
