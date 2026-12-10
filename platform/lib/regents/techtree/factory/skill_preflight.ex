defmodule Regents.Techtree.Factory.SkillPreflight do
  @moduledoc """
  Zero-compute preflight assessment for Skill Uplift orders:
  - Deterministic 3-way split preview (`working / choosing / final`)
  - Statistical power tier (`smoke_test`, `directional`, `confirmatory`)
  - `SKILL.md` context-length check (guards against prompt truncation)
  - Requested `preferred_model` -> canonical HF target model + parity status
  - Verifier sanity flags (`oracle`, `no-op`, `split-leakage`) when reported
  """

  alias Regents.Techtree.Factory.{Order, SkillsX402Promo}

  @recommended_min_cases 12
  @smoke_max_cases 5
  @max_safe_skill_tokens 3_000

  @doc "Builds a customer-safe preflight contract from raw inputs."
  @spec assess(keyword() | map()) :: map()
  def assess(opts) when is_list(opts), do: opts |> Map.new() |> assess()

  def assess(opts) when is_map(opts) do
    case_count = opts[:case_count] || opts["case_count"]
    skill_md = opts[:skill_md] || opts["skill_md"]
    preferred_model = opts[:preferred_model] || opts["preferred_model"]
    live_progress = opts[:live_progress] || opts["live_progress"] || %{}
    setup = opts[:setup] || opts["setup"] || %{}

    lp_preflight =
      if is_map(live_progress["preflight"]), do: live_progress["preflight"], else: %{}

    resolved = resolve_model_spec(preferred_model)

    active_model =
      live_progress["target_model"] ||
        lp_preflight["resolved_model"] ||
        setup["model"]

    model_parity = compute_model_parity(resolved, active_model, lp_preflight["model_matched"])

    effective_case_count =
      case_count ||
        lp_preflight["case_count"] ||
        split_total(setup["split"])

    split =
      lp_preflight["split"] ||
        setup["split"] ||
        if(is_integer(effective_case_count) and effective_case_count > 0,
          do: split_preview(effective_case_count),
          else: nil
        )

    power = power_assessment(effective_case_count, split)
    skill_tokens = estimate_tokens(skill_md) || lp_preflight["skill_tokens_est"]

    max_length_ok =
      cond do
        is_boolean(lp_preflight["max_length_ok"]) -> lp_preflight["max_length_ok"]
        is_integer(skill_tokens) -> skill_tokens <= @max_safe_skill_tokens
        true -> nil
      end

    %{
      case_count: effective_case_count,
      recommended_min_cases: @recommended_min_cases,
      split: split,
      power_tier: power.tier,
      power_label: power.label,
      power_note: power.note,
      underpowered: power.tier == "smoke_test",
      requested_model: resolved.requested_id,
      resolved_model: resolved.hf_model,
      resolved_model_label: resolved.label,
      recommended_gpu: live_progress["gpu"] || lp_preflight["gpu"] || resolved.recommended_gpu,
      active_model: active_model,
      model_parity: model_parity,
      skill_tokens_est: skill_tokens,
      max_safe_skill_tokens: @max_safe_skill_tokens,
      max_length_ok: max_length_ok,
      verifier_checks: %{
        oracle_ok: lp_preflight["oracle_ok"],
        nop_ok: lp_preflight["nop_ok"],
        leakage_ok: lp_preflight["leakage_ok"]
      }
    }
  end

  @doc "Builds a preflight summary directly from a Factory `Order` and optional intake inspection."
  @spec from_order(Order.t(), map() | nil, map() | nil) :: map()
  def from_order(%Order{} = order, intake \\ nil, manifest \\ nil) do
    assess(%{
      case_count: if(is_map(intake), do: intake[:case_count] || intake["case_count"]),
      skill_md: if(is_map(intake), do: intake[:skill_md] || intake["skill_md"]),
      preferred_model: order.preferred_model,
      live_progress: order.live_progress || %{},
      setup: if(is_map(manifest), do: manifest["setup"])
    })
  end

  @doc "Deterministic 3-way working / choosing / final split preview matching Uplift Factory."
  @spec split_preview(pos_integer()) :: %{
          required(String.t()) => non_neg_integer()
        }
  def split_preview(n) when is_integer(n) and n >= 3 do
    final = max(1, div(n, 3))
    choosing = max(1, div(n - final, 2))
    working = max(1, n - final - choosing)
    %{"working" => working, "choosing" => choosing, "final" => final}
  end

  def split_preview(n) when is_integer(n) and n > 0,
    do: %{"working" => n, "choosing" => 0, "final" => 0}

  defp power_assessment(nil, _split) do
    %{
      tier: "pending",
      label: "Pending archive check",
      note: "Attach SKILL.md and >= 3 cases (>= 12 recommended for full held-out significance)."
    }
  end

  defp power_assessment(n, split) when is_integer(n) and n <= @smoke_max_cases do
    split_txt = format_split(split)

    %{
      tier: "smoke_test",
      label: "Smoke-test power",
      note:
        "#{cases_label(n)}#{split_txt}: validates pipeline mechanics, but cannot confirm statistical significance. Submit >= #{@recommended_min_cases} cases for a full held-out verdict."
    }
  end

  defp power_assessment(n, split) when is_integer(n) and n < @recommended_min_cases do
    split_txt = format_split(split)

    %{
      tier: "directional",
      label: "Directional power",
      note:
        "#{cases_label(n)}#{split_txt}: large accuracy lifts can register, while moderate lifts may read inconclusive. >= #{@recommended_min_cases} cases recommended."
    }
  end

  defp power_assessment(n, split) when is_integer(n) do
    split_txt = format_split(split)

    %{
      tier: "confirmatory",
      label: "Confirmatory power",
      note: "#{cases_label(n)}#{split_txt}: sized for held-out significance testing."
    }
  end

  defp cases_label(1), do: "1 case"
  defp cases_label(n), do: "#{RegentFormat.add_delimiters(Integer.to_string(n))} cases"

  defp format_split(%{"working" => w, "choosing" => c, "final" => f})
       when is_integer(w) and is_integer(c) and is_integer(f),
       do:
         " (#{RegentFormat.add_delimiters(Integer.to_string(w))} working / #{RegentFormat.add_delimiters(Integer.to_string(c))} choosing / #{RegentFormat.add_delimiters(Integer.to_string(f))} held-out)"

  defp format_split(_), do: ""

  defp split_total(%{"working" => w, "choosing" => c, "final" => f})
       when is_integer(w) and is_integer(c) and is_integer(f),
       do: w + c + f

  defp split_total(_), do: nil

  defp resolve_model_spec(preferred_model) do
    id =
      case preferred_model do
        m when is_binary(m) and m != "" -> String.trim(m)
        _ -> SkillsX402Promo.default_model_id()
      end

    catalog = SkillsX402Promo.supported_models()

    case Enum.find(catalog, fn item ->
           hf = item[:eval_hf_model] || item[:hf_model] || item.id
           item.id == id or String.downcase(hf) == String.downcase(id)
         end) do
      nil ->
        %{
          requested_id: id,
          hf_model: id,
          label: id,
          recommended_gpu: "L4"
        }

      entry ->
        %{
          requested_id: entry.id,
          hf_model: entry[:eval_hf_model] || entry[:hf_model] || entry.id,
          label: entry.label,
          recommended_gpu: entry.recommended_gpu
        }
    end
  end

  defp compute_model_parity(_resolved, _active, true), do: "verified"
  defp compute_model_parity(_resolved, _active, false), do: "mismatch"

  defp compute_model_parity(_resolved, nil, _), do: "pending"
  defp compute_model_parity(_resolved, "", _), do: "pending"

  defp compute_model_parity(resolved, active_model, _) when is_binary(active_model) do
    a = String.downcase(String.trim(active_model))
    hf = String.downcase(resolved.hf_model)
    req = String.downcase(resolved.requested_id)

    if a == hf or a == req or String.contains?(a, req) or String.contains?(hf, a) do
      "verified"
    else
      "mismatch"
    end
  end

  defp estimate_tokens(text) when is_binary(text) and text != "",
    do: max(1, div(byte_size(text) + 3, 4))

  defp estimate_tokens(_), do: nil
end
