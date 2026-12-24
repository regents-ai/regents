defmodule Regents.Techtree.Factory.LiveTelemetry do
  @moduledoc """
  Customer-safe sanitizer, normalizer, and chart helper for Techtree Uplift
  Factory `live_progress` payloads streamed from `uplift-factory` OrderBridge.

  Guarantees that internal compute-unit, Colab credit, and COGS-cent accounting
  keys never enter `order.live_progress` or any customer-facing API/UI surface,
  while preserving rich round-by-round search trajectories, plateau diagnostics,
  model parity metadata, and verifier preflight checks.
  """

  alias Regents.Techtree.Factory.AdoptionGate

  @blocked_key_fragments ~w(
    cent
    cogs
    cost
    spend
    usd
    credit
    billing
    margin
    price
    budget_cents
    cap_cents
    accounted_cents
    cu_
    _cu
  )

  @blocked_exact_keys MapSet.new([
                        "cu",
                        "total_cu",
                        "colab_cu",
                        "internal_cost",
                        "actual_cost",
                        "estimated_cost",
                        "peak_cents",
                        "first_gain_cents",
                        "round_cents",
                        "estimated_cents_cumulative",
                        "cents_per_pp_to_date",
                        "post_peak_wasted_cents",
                        "ninety_five_pct_gain_cents",
                        "recommended_cap_cents"
                      ])

  @max_events 40
  @max_rounds 60

  @stage_order %{
    "requested" => 1,
    "checking" => 2,
    "intake" => 2,
    "quoted" => 3,
    "accepted" => 3,
    "awaiting_payment" => 4,
    "paid" => 5,
    "claimed" => 6,
    "preflight" => 7,
    "data_hygiene" => 7,
    "skill_check" => 7,
    "skillevaluator" => 7,
    "scoring_check" => 8,
    "split" => 8,
    "env_synthesis" => 8,
    "skill2env" => 8,
    "repo2rlenv" => 8,
    "initial_env" => 8,
    "baseline" => 9,
    "no_skill_baseline" => 9,
    "strategy_routing" => 9,
    "skill_colab" => 10,
    "search" => 10,
    "gepa_pareto" => 10,
    "skillopt" => 10,
    "uplift" => 10,
    "training" => 10,
    "selection" => 11,
    "choosing" => 11,
    "screening" => 11,
    "final_test" => 12,
    "heldout" => 12,
    "final_env" => 13,
    "regression_probes" => 13,
    "auditor" => 13,
    "flaw_gate" => 13,
    "packaging" => 13,
    "review" => 14,
    "delivered" => 15
  }

  @doc "Returns true if a key looks like internal cost/COGS/CU telemetry."
  @spec internal_cost_key?(term()) :: boolean()
  def internal_cost_key?(key) when is_atom(key), do: internal_cost_key?(Atom.to_string(key))

  def internal_cost_key?(key) when is_binary(key) do
    lower = String.downcase(key)

    MapSet.member?(@blocked_exact_keys, lower) or
      Enum.any?(@blocked_key_fragments, &String.contains?(lower, &1))
  end

  def internal_cost_key?(_), do: false

  @doc "Merges a new progress heartbeat into an order's existing `live_progress` map."
  @spec merge(map() | nil, map(), atom(), String.t()) :: map()
  def merge(existing, attrs, order_state, now_iso)
      when is_map(attrs) and is_binary(now_iso) do
    existing = ensure_map(existing)
    existing_events = ensure_list(existing["events"])
    stage = resolve_stage(attrs, existing, order_state)
    message = resolve_message(attrs, stage)
    event = build_heartbeat_event(stage, message, now_iso, attrs)
    merged_rounds = merge_rounds(existing["rounds"], attrs)
    plateau = sanitize_plateau(field(attrs, :plateau), merged_rounds, attrs, existing["plateau"])

    existing
    |> Map.put("stage", stage)
    |> Map.put("message", message)
    |> Map.put("updated_at", now_iso)
    |> put_numeric_telemetry(attrs)
    |> put_string_telemetry(attrs)
    |> maybe_put_non_empty("rounds", merged_rounds)
    |> maybe_put_map("plateau", plateau)
    |> maybe_put_sanitized_map("env_evolution", field(attrs, :env_evolution))
    |> maybe_put_sanitized_map(
      "specialization_verification",
      field(attrs, :specialization_verification)
    )
    |> maybe_put_sanitized_map("three_arm_scores", field(attrs, :three_arm_scores))
    |> maybe_put_sanitized_map("stats", field(attrs, :stats))
    |> maybe_put_adoption_gate(field(attrs, :adoption_gate_v1) || field(attrs, :adoption_gate))
    |> maybe_put_preflight(field(attrs, :preflight) || field(attrs, :verifier_checks))
    |> Map.put("events", Enum.take(existing_events ++ [event], -@max_events))
    |> strip_internal_keys()
  end

  defp ensure_map(val) when is_map(val), do: val
  defp ensure_map(_val), do: %{}

  defp ensure_list(val) when is_list(val), do: val
  defp ensure_list(_val), do: []

  defp resolve_stage(attrs, existing, order_state) do
    attrs
    |> field(:stage)
    |> to_trimmed_string(80) || existing["stage"] || Atom.to_string(order_state)
  end

  defp resolve_message(attrs, stage) do
    attrs
    |> field(:message)
    |> to_trimmed_string(500) || "Running #{stage}."
  end

  defp build_heartbeat_event(stage, message, now_iso, attrs) do
    %{"stage" => stage, "message" => message, "at" => now_iso}
    |> maybe_put_num("attempt", field(attrs, :attempt))
    |> maybe_put_num("max_attempts", field(attrs, :max_attempts))
    |> maybe_put_num("baseline_score", field(attrs, :baseline_score))
    |> maybe_put_num("best_score", field(attrs, :best_score))
    |> maybe_put_num("elapsed_seconds", field(attrs, :elapsed_seconds))
  end

  defp put_numeric_telemetry(progress, attrs) do
    progress
    |> maybe_put_num("attempt", field(attrs, :attempt))
    |> maybe_put_num("max_attempts", field(attrs, :max_attempts))
    |> maybe_put_num("baseline_score", field(attrs, :baseline_score))
    |> maybe_put_num("baseline_attempts", field(attrs, :baseline_attempts))
    |> maybe_put_num("baseline_rate", field(attrs, :baseline_rate))
    |> maybe_put_num("best_score", field(attrs, :best_score))
    |> maybe_put_num("best_rate", field(attrs, :best_rate))
    |> maybe_put_num("elapsed_seconds", field(attrs, :elapsed_seconds))
  end

  defp put_string_telemetry(progress, attrs) do
    target_model =
      field(attrs, :target_model) || field(attrs, :eval_model) || field(attrs, :eval_hf_model)

    progress
    |> maybe_put_string("stop_reason", field(attrs, :stop_reason), 80)
    |> maybe_put_string("target_model", target_model, 160)
    |> maybe_put_string("target_harness", field(attrs, :target_harness), 64)
    |> maybe_put_string("skill_mode", field(attrs, :skill_mode), 32)
    |> maybe_put_string("proposer_model", field(attrs, :proposer_model), 160)
    |> maybe_put_string("gpu", field(attrs, :gpu), 32)
    |> maybe_put_string("search_mode", field(attrs, :search_mode), 48)
    |> maybe_put_string("eval_mode", field(attrs, :eval_mode), 32)
    |> maybe_put_string("target_effort", field(attrs, :target_effort), 24)
    |> maybe_put_string("env_mode", field(attrs, :env_mode), 40)
    |> maybe_put_string("evaluation_mode", field(attrs, :evaluation_mode), 40)
    |> maybe_put_string("detailed_verdict", field(attrs, :detailed_verdict), 48)
  end

  @doc "Recursively strips any internal cost/COGS/CU keys from a map or list."
  @spec strip_internal_keys(term()) :: term()
  def strip_internal_keys(map) when is_map(map) and not is_struct(map) do
    Enum.reduce(map, %{}, &put_sanitized_entry/2)
  end

  def strip_internal_keys(list) when is_list(list), do: Enum.map(list, &strip_internal_keys/1)
  def strip_internal_keys(other), do: other

  defp put_sanitized_entry({k, v}, acc) do
    key_str = if is_atom(k), do: Atom.to_string(k), else: to_string(k)
    put_sanitized_key_value(key_str, v, acc)
  end

  defp put_sanitized_key_value("adoption_gate_v1", v, acc) do
    case AdoptionGate.sanitize(v) do
      %{} = clean -> Map.put(acc, "adoption_gate_v1", clean)
      nil -> acc
    end
  end

  defp put_sanitized_key_value(key_str, v, acc) do
    if internal_cost_key?(key_str), do: acc, else: Map.put(acc, key_str, strip_internal_keys(v))
  end

  @doc "Granular numeric progress rank (0..15) combining `order.state` and `live_progress[\"stage\"]`."
  @spec stage_rank(atom(), map() | nil) :: non_neg_integer()
  def stage_rank(order_state, live_progress \\ nil) do
    base = Map.get(@stage_order, Atom.to_string(order_state), 0)

    live_stage =
      case live_progress do
        %{"stage" => s} when is_binary(s) and s != "" ->
          s |> String.trim() |> String.downcase()

        _ ->
          nil
      end

    live_rank = if live_stage, do: Map.get(@stage_order, live_stage, 0), else: 0

    cond do
      order_state == :delivered -> 15
      order_state == :review -> max(base, 14)
      order_state in [:running, :paid] -> max(base, live_rank)
      true -> base
    end
  end

  @doc "Estimated customer-visible completion percentage (0..100)."
  @spec progress_percent(atom(), map() | nil) :: non_neg_integer()
  def progress_percent(order_state, live_progress \\ nil) do
    cond do
      order_state == :delivered ->
        100

      order_state in [:cancelled, :failed, :refused, :expired] ->
        rank = stage_rank(order_state, live_progress)
        min(95, round(rank / 15 * 100))

      true ->
        rank = stage_rank(order_state, live_progress)
        base = round(rank / 15 * 100)

        # Within active search rounds (stage rank 10), nudge progress smoothly.
        with 10 <- rank,
             %{"attempt" => attempt, "max_attempts" => max_a}
             when is_number(attempt) and is_number(max_a) and max_a > 0 <- live_progress do
          frac = min(1.0, max(0.0, attempt / max_a))
          round(60 + frac * 14)
        else
          _ -> min(98, base)
        end
    end
  end

  @doc "Compact customer-safe rollup of `live_progress` for API/MCP/CLI responses."
  @spec summary(atom(), map() | nil) :: map()
  def summary(order_state, live_progress) do
    lp = if is_map(live_progress), do: strip_internal_keys(live_progress), else: %{}
    rounds = if is_list(lp["rounds"]), do: lp["rounds"], else: []

    %{
      stage: lp["stage"] || Atom.to_string(order_state),
      message: lp["message"],
      progress_percent: progress_percent(order_state, lp),
      attempt: lp["attempt"],
      max_attempts: lp["max_attempts"],
      baseline_score: lp["baseline_score"],
      baseline_rate:
        normalize_rate(lp["baseline_rate"], lp["baseline_score"], lp["baseline_attempts"]),
      best_score: lp["best_score"],
      best_rate: normalize_rate(lp["best_rate"], lp["best_score"], lp["baseline_attempts"]),
      rounds_completed: length(rounds),
      stop_reason: lp["stop_reason"] || get_in(lp, ["plateau", "stop_reason"]),
      target_model: lp["target_model"],
      target_harness: lp["target_harness"],
      skill_mode: lp["skill_mode"],
      target_effort: lp["target_effort"],
      env_mode: lp["env_mode"],
      evaluation_mode: lp["evaluation_mode"],
      detailed_verdict: lp["detailed_verdict"],
      three_arm_scores: lp["three_arm_scores"],
      stats: lp["stats"],
      env_evolution: lp["env_evolution"],
      specialization_verification: lp["specialization_verification"],
      adoption_gate_v1: lp["adoption_gate_v1"],
      gpu: lp["gpu"],
      search_mode: lp["search_mode"],
      elapsed_seconds: lp["elapsed_seconds"],
      updated_at: lp["updated_at"]
    }
  end

  @doc """
  Computes SVG polyline and marker coordinates for the live Score-vs-Round chart.
  Returns `nil` when no round trajectory data is available yet.
  """
  @spec chart_series(map() | nil) :: map() | nil
  def chart_series(nil), do: nil

  def chart_series(live_progress) when is_map(live_progress) do
    points = build_chart_points(ensure_list(live_progress["rounds"]))

    case points do
      [] -> nil
      _ -> build_chart_payload(points, live_progress)
    end
  end

  defp build_chart_points(rounds) do
    rounds
    |> Enum.with_index(1)
    |> Enum.map(&chart_point/1)
    |> Enum.filter(&(is_number(&1.working_pct) or is_number(&1.best_pct)))
  end

  defp chart_point({item, idx}) do
    working = to_pct(item["working_rate"] || item["working_score"])
    best = to_pct(item["best_working_rate"] || item["best_score"] || working)
    kept? = item["kept"] == true

    %{
      round: item["round"] || idx,
      family: item["family"],
      kept: kept?,
      status: item["status"] || if(kept?, do: "improved", else: "explored"),
      working_pct: working,
      best_pct: best,
      selection_pct: to_pct(item["selection_rate"] || item["selection_score"]),
      marginal_gain_pp: item["marginal_gain_pp"],
      cumulative_gain_pp: item["cumulative_gain_pp"],
      skill_token_delta: item["skill_token_delta"],
      summary: item["summary"]
    }
  end

  defp build_chart_payload(points, live_progress) do
    baseline_pct = chart_baseline_pct(live_progress)

    dims = %{
      width: 560.0,
      height: 160.0,
      pad_x: 32.0,
      pad_top: 14.0,
      plot_w: 496.0,
      plot_h: 122.0
    }

    series = prepend_baseline_point(points, baseline_pct)
    coords = project_chart_coords(series, dims)
    best_polyline = Enum.map_join(coords, " ", fn c -> "#{c.x},#{c.y_best}" end)
    bottom_y = Float.round(dims.pad_top + dims.plot_h, 1)

    area_polygon =
      "#{hd(coords).x},#{bottom_y} #{best_polyline} #{List.last(coords).x},#{bottom_y}"

    peak = peak_chart_coord(coords)

    stop_reason =
      live_progress["stop_reason"] || get_in(live_progress, ["plateau", "stop_reason"])

    %{
      width: trunc(dims.width),
      height: trunc(dims.height),
      pad_x: trunc(dims.pad_x),
      bottom_y: bottom_y,
      rounds_count: length(points),
      baseline_pct: if(is_number(baseline_pct), do: Float.round(baseline_pct * 1.0, 1)),
      baseline_y: baseline_y(baseline_pct, dims),
      peak_round: peak.round,
      peak_pct: peak.best_pct,
      peak_x: peak.x,
      peak_y: peak.y_best,
      stop_reason: stop_reason,
      stop_label: stop_reason_label(stop_reason),
      best_polyline: best_polyline,
      area_polygon: area_polygon,
      coords: coords
    }
  end

  defp chart_baseline_pct(live_progress) do
    to_pct(
      live_progress["baseline_rate"] ||
        normalize_rate(nil, live_progress["baseline_score"], live_progress["baseline_attempts"])
    )
  end

  defp prepend_baseline_point(points, baseline_pct) when is_number(baseline_pct) do
    [
      %{
        round: 0,
        family: "baseline",
        kept: true,
        status: "baseline",
        working_pct: baseline_pct,
        best_pct: baseline_pct,
        selection_pct: nil,
        marginal_gain_pp: 0.0,
        cumulative_gain_pp: 0.0,
        skill_token_delta: 0,
        summary: "Baseline measurement"
      }
      | points
    ]
  end

  defp prepend_baseline_point(points, _baseline_pct), do: points

  defp project_chart_coords(series, dims) do
    total_n = length(series)

    series
    |> Enum.with_index()
    |> Enum.map(&project_chart_point(&1, total_n, dims))
  end

  defp project_chart_point({pt, idx}, total_n, dims) do
    x = chart_x(idx, total_n, dims)
    best_val = clamp_pct(pt.best_pct || pt.working_pct || 0.0)
    work_val = clamp_pct(pt.working_pct || best_val)
    y_best = dims.pad_top + (1.0 - best_val / 100.0) * dims.plot_h
    y_work = dims.pad_top + (1.0 - work_val / 100.0) * dims.plot_h

    Map.merge(pt, %{
      x: Float.round(x, 1),
      y_best: Float.round(y_best, 1),
      y_work: Float.round(y_work, 1),
      best_pct: Float.round(best_val, 1),
      working_pct: Float.round(work_val, 1)
    })
  end

  defp chart_x(_idx, total_n, dims) when total_n <= 1, do: dims.pad_x + dims.plot_w / 2
  defp chart_x(idx, total_n, dims), do: dims.pad_x + idx / (total_n - 1) * dims.plot_w

  defp baseline_y(pct, dims) when is_number(pct),
    do: Float.round(dims.pad_top + (1.0 - clamp_pct(pct) / 100.0) * dims.plot_h, 1)

  defp baseline_y(_pct, _dims), do: nil

  defp peak_chart_coord(coords) do
    coords
    |> Enum.reject(&(&1.round == 0))
    |> Enum.max_by(& &1.best_pct, fn -> List.last(coords) end)
  end

  @doc "Human-friendly explanation for a Skill search stopping condition."
  @spec stop_reason_label(String.t() | nil) :: String.t() | nil
  def stop_reason_label(nil), do: nil
  def stop_reason_label(""), do: nil

  def stop_reason_label(reason) when is_binary(reason) do
    case String.downcase(String.trim(reason)) do
      "plateau" -> "Stopped at uplift plateau — further rounds added no verified gain."
      "target_met" -> "Stopped early — target accuracy bar cleared."
      "perfect" -> "Stopped early — 100% solved on working split."
      "budget_cap" -> "Completed full search budget."
      "round_cap" -> "Completed scheduled search rounds."
      "completed" -> "Search rounds completed."
      other -> String.replace(other, "_", " ") |> String.capitalize()
    end
  end

  defp merge_rounds(existing_rounds, attrs) do
    existing = existing_rounds || []
    incoming = resolve_incoming_rounds(existing, attrs)
    Enum.take(incoming, -@max_rounds)
  end

  defp resolve_incoming_rounds(existing, attrs) do
    rounds = field(attrs, :rounds)
    curve = field(attrs, :curve)
    round_update = field(attrs, :round_update)

    cond do
      is_list(rounds) -> sanitize_round_list(rounds)
      is_list(curve) -> sanitize_round_list(curve)
      is_map(round_update) -> apply_round_update(existing, round_update)
      true -> existing
    end
  end

  defp sanitize_round_list(list) do
    Enum.flat_map(list, fn item ->
      case sanitize_round(item) do
        nil -> []
        entry -> [entry]
      end
    end)
  end

  defp apply_round_update(existing, update) do
    case sanitize_round(update) do
      nil -> existing
      entry -> upsert_round(existing, entry)
    end
  end

  defp upsert_round(existing, %{"round" => r} = entry) when is_integer(r) do
    existing
    |> Enum.reject(&(Map.get(&1, "round") == r))
    |> Kernel.++([entry])
    |> Enum.sort_by(&Map.get(&1, "round", 0))
  end

  defp upsert_round(existing, entry), do: existing ++ [entry]

  defp sanitize_round(item) when is_map(item) do
    clean = strip_internal_keys(item)
    round_no = to_int(clean["round"])

    if is_integer(round_no) and round_no >= 0 do
      %{
        "round" => round_no
      }
      |> maybe_put_string("family", clean["family"], 64)
      |> maybe_put_string("variant", clean["variant"], 64)
      |> maybe_put_bool("kept", clean["kept"])
      |> maybe_put_string("status", clean["status"], 40)
      |> maybe_put_num("working_score", clean["working_score"] || clean["observed_score"])
      |> maybe_put_num("working_rate", clean["working_rate"])
      |> maybe_put_num("best_working_rate", clean["best_working_rate"])
      |> maybe_put_num("selection_score", clean["selection_score"])
      |> maybe_put_num("selection_rate", clean["selection_rate"])
      |> maybe_put_num("marginal_gain_pp", clean["marginal_gain_pp"])
      |> maybe_put_num("cumulative_gain_pp", clean["cumulative_gain_pp"])
      |> maybe_put_num("skill_token_delta", clean["skill_token_delta"])
      |> maybe_put_num(
        "elapsed_seconds",
        clean["elapsed_seconds"] || clean["elapsed_seconds_cumulative"]
      )
      |> maybe_put_string("summary", clean["summary"], 280)
      |> maybe_put_tags("failure_tags", clean["failure_tags"])
    else
      nil
    end
  end

  defp sanitize_round(_), do: nil

  defp sanitize_plateau(incoming, rounds, attrs, existing_plateau) do
    base = base_plateau_map(incoming, existing_plateau)
    stop = to_trimmed_string(field(attrs, :stop_reason) || base["stop_reason"], 80)

    peak_round =
      to_int(base["peak_reached_round"] || base["peak_round"]) || infer_peak_round(rounds)

    first_gain_round = to_int(base["first_gain_round"]) || infer_first_gain_round(rounds)

    result =
      %{}
      |> maybe_put_num("peak_round", peak_round)
      |> maybe_put_num("first_gain_round", first_gain_round)
      |> maybe_put_num("rounds_measured", plateau_rounds_measured(rounds, base))
      |> maybe_put_num("total_gain_pp", plateau_total_gain_pp(base["total_gain_pp"], rounds))
      |> maybe_put_string("stop_reason", stop, 80)
      |> maybe_put_bool("plateaued", stop == "plateau" or base["plateaued"] == true)

    if map_size(result) == 0, do: nil, else: result
  end

  defp base_plateau_map(incoming, _existing) when is_map(incoming),
    do: strip_internal_keys(incoming)

  defp base_plateau_map(_incoming, existing) when is_map(existing),
    do: strip_internal_keys(existing)

  defp base_plateau_map(_incoming, _existing), do: %{}

  defp plateau_rounds_measured([_ | _] = rounds, _base), do: length(rounds)
  defp plateau_rounds_measured([], base), do: base["rounds_measured"]

  defp plateau_total_gain_pp(val, _rounds) when is_number(val), do: Float.round(val * 1.0, 2)
  defp plateau_total_gain_pp(_val, rounds), do: infer_total_gain_pp(rounds)

  defp infer_peak_round([]), do: nil

  defp infer_peak_round(rounds) do
    case Enum.filter(rounds, &(&1["kept"] == true)) do
      [] -> nil
      kept -> kept |> List.last() |> Map.get("round")
    end
  end

  defp infer_first_gain_round([]), do: nil

  defp infer_first_gain_round(rounds) do
    case Enum.find(rounds, fn r ->
           r["kept"] == true and is_number(r["marginal_gain_pp"]) and r["marginal_gain_pp"] > 0
         end) do
      nil -> nil
      r -> r["round"]
    end
  end

  defp infer_total_gain_pp([]), do: nil

  defp infer_total_gain_pp(rounds) do
    case List.last(rounds) do
      %{"cumulative_gain_pp" => g} when is_number(g) -> Float.round(g * 1.0, 2)
      _ -> nil
    end
  end

  defp maybe_put_preflight(map, preflight) when is_map(preflight) do
    clean =
      preflight
      |> strip_internal_keys()
      |> Map.take([
        "case_count",
        "split",
        "power_tier",
        "power_note",
        "max_length_ok",
        "skill_tokens_est",
        "oracle_ok",
        "nop_ok",
        "leakage_ok",
        "model_matched",
        "requested_model",
        "resolved_model",
        "target_effort",
        "target_harness",
        "skill_mode",
        "env_mode",
        "case_format",
        "evaluation_mode",
        "repo_url",
        "skillevaluator_score",
        "gpu"
      ])

    if map_size(clean) == 0 do
      map
    else
      existing = if is_map(map["preflight"]), do: map["preflight"], else: %{}
      Map.put(map, "preflight", Map.merge(existing, clean))
    end
  end

  defp maybe_put_preflight(map, _), do: map

  defp normalize_rate(rate, _score, _attempts) when is_number(rate) do
    if rate > 1.0, do: Float.round(rate / 100.0, 4), else: Float.round(rate * 1.0, 4)
  end

  defp normalize_rate(_rate, score, attempts)
       when is_number(score) and is_number(attempts) and attempts > 0 do
    Float.round(score / attempts, 4)
  end

  defp normalize_rate(_rate, score, _attempts)
       when is_number(score) and score >= 0 and score <= 1 do
    Float.round(score * 1.0, 4)
  end

  defp normalize_rate(_, _, _), do: nil

  defp to_pct(nil), do: nil
  defp to_pct(val) when is_number(val) and val <= 1.0 and val >= 0.0, do: val * 100.0
  defp to_pct(val) when is_number(val), do: val * 1.0
  defp to_pct(_), do: nil

  defp clamp_pct(v), do: min(100.0, max(0.0, v * 1.0))

  defp field(map, key) when is_atom(key),
    do: Map.get(map, key) || Map.get(map, Atom.to_string(key))

  defp to_trimmed_string(val, max_len) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> String.slice(trimmed, 0, max_len)
    end
  end

  defp to_trimmed_string(_, _), do: nil

  defp to_int(val) when is_integer(val), do: val
  defp to_int(val) when is_float(val), do: trunc(val)

  defp to_int(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp to_int(_), do: nil

  defp maybe_put_num(map, key, val) when is_integer(val) or is_float(val),
    do: Map.put(map, key, val)

  defp maybe_put_num(map, _key, _val), do: map

  defp maybe_put_bool(map, key, val) when is_boolean(val), do: Map.put(map, key, val)
  defp maybe_put_bool(map, _key, _val), do: map

  defp maybe_put_string(map, key, val, max_len) do
    case to_trimmed_string(val, max_len) do
      nil -> map
      trimmed -> Map.put(map, key, trimmed)
    end
  end

  defp maybe_put_non_empty(map, key, [_ | _] = list), do: Map.put(map, key, list)
  defp maybe_put_non_empty(map, _key, []), do: map

  defp maybe_put_map(map, _key, nil), do: map
  defp maybe_put_map(map, key, m) when is_map(m), do: Map.put(map, key, m)

  defp maybe_put_adoption_gate(map, nil), do: map

  defp maybe_put_adoption_gate(map, raw) when is_map(raw) do
    case AdoptionGate.sanitize(raw) do
      %{} = clean -> Map.put(map, "adoption_gate_v1", clean)
      nil -> map
    end
  end

  defp maybe_put_adoption_gate(map, _other), do: map

  defp maybe_put_sanitized_map(map, _key, nil), do: map

  defp maybe_put_sanitized_map(map, key, m) when is_map(m) do
    clean = strip_internal_keys(m)

    if map_size(clean) == 0 do
      map
    else
      existing = if is_map(map[key]), do: map[key], else: %{}
      Map.put(map, key, Map.merge(existing, clean))
    end
  end

  defp maybe_put_sanitized_map(map, _key, _other), do: map

  defp maybe_put_tags(map, key, tags) when is_list(tags) do
    clean =
      tags
      |> Enum.map(&to_trimmed_string(&1, 48))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.take(8)

    if clean == [], do: map, else: Map.put(map, key, clean)
  end

  defp maybe_put_tags(map, _key, _), do: map
end
