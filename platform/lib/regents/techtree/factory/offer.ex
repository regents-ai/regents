defmodule Regents.Techtree.Factory.Offer do
  @moduledoc false

  @offers %{
    skills: {"skills-pilot-v3", 14_900, 1_000},
    evals: {"evals-pilot-v3", 39_900, 3_000},
    environments: {"environments-pilot-v3", 89_900, 7_500},
    models: {"models-pilot-v3", 149_000, 6_000},
    forecasting: {"forecasting-pilot-v3", 179_000, 5_000},
    model_climb: {"model-climb-pilot-v1", 249_000, 25_000}
  }
  @intake %{
    skills:
      ~S(Upload a .tar.gz up to 5 MiB containing SKILL.md beside cases/. Include at least three files with distinct prompts. Each has exactly these fields: {"prompt":"What is 2+2?","answer":"4","wrong":"5"}. The correct answer must have no surrounding whitespace, and the wrong answer must differ.),
    evals:
      "Upload description.md and at least ten distinct cases/<id>.json examples. Each contains exactly prompt and answer text, with no surrounding whitespace on the answer.",
    environments:
      "Upload a SKILL.md or self-contained repository for the environment. Exclude symlinks, submodules, Git LFS pointers and secrets. Specify the task, known-good solution and expected no-op result.",
    models:
      "Upload description.md and at least 30 distinct cases/<id>.json files, each with exactly prompt and answer text. Allow up to 8,000 characters per prompt and 2,000 per single-line answer, without surrounding whitespace.",
    forecasting:
      "Upload description.md and series.csv with ISO timestamps and finite numeric targets. Include at least 60 rows per series in strictly increasing time order. You may include series_id. Exclude future information.",
    model_climb:
      "Upload description.md and at least three distinct cases/<id>.json benchmark tasks, each with prompt and answer text (no surrounding whitespace on the answer), plus the pinned parent baseline reference in description.md."
  }

  def lanes, do: [:skills, :evals, :environments, :models, :forecasting, :model_climb]
  def ids, do: Enum.map(@offers, fn {_lane, {id, _, _}} -> id end)

  def details(lane, tier) when is_binary(lane) do
    case Enum.find(lanes(), &(Atom.to_string(&1) == lane)) do
      nil -> nil
      atom -> details(atom, tier)
    end
  end

  def details(lane, tier) do
    with {offer, price, cap} <- Map.get(@offers, lane) do
      {price, cap} =
        if lane == :models and tier in [:moe, "moe"], do: {299_000, 25_000}, else: {price, cap}

      %{
        offer: offer,
        price_cents: price,
        cogs_max_cents: cap,
        intake: @intake[lane],
        terms: tier_description(lane, tier) <> acceptance(lane)
      }
    end
  end

  def snapshot(lane, tier, fee) do
    with %{} = data <- details(lane, tier),
         :ok <- valid_tier(lane, tier),
         {:ok, fee} <- diagnostic(lane, fee, data.price_cents) do
      {:ok,
       data
       |> Map.put(:diagnostic_fee_cents, fee)
       |> Map.put(:terms, tier_description(lane, tier) <> terms(lane, data.price_cents, fee))}
    else
      nil -> {:error, "Choose a supported factory lane."}
      error -> error
    end
  end

  defp tier_description(:models, tier) when tier in ["moe", :moe],
    do: "The agreed model tier is 20B–35B mixture of experts. "

  defp tier_description(:models, _), do: "The agreed model tier is 3B–14B specialist. "
  defp tier_description(_, _), do: ""

  defp valid_tier(:models, tier) when tier in ["standard", "moe"], do: :ok
  defp valid_tier(:models, _), do: {:error, "Choose the standard or MoE model tier."}
  defp valid_tier(_, tier) when tier in [nil, ""], do: :ok
  defp valid_tier(_, _), do: {:error, "Only Models orders have a model tier."}

  defp diagnostic(:skills, fee, _) when fee in [nil, 2000], do: {:ok, 2000}
  defp diagnostic(:skills, _, _), do: {:error, "The Skills diagnostic fee is fixed at $20."}

  defp diagnostic(_, fee, price) when is_integer(fee) and fee >= 0 and fee <= price,
    do: {:ok, fee}

  defp diagnostic(_, _, _),
    do: {:error, "Enter a diagnostic fee between zero and the full prepaid price."}

  defp acceptance(:skills),
    do:
      "Submit a Skill scoring below 90% on the agreed benchmark. At 90% or above on the working cases, rewriting stops and you receive a rerunnable baseline diagnostic. We use exact answers over three trials per case. About half the cases guide revisions, one quarter selects a revision, and the remaining quarter tests it against the original at a 75% pass bar. A verified held-out improvement qualifies for the full price. A saturated baseline, no improvement or an inconclusive comparison qualifies for the diagnostic fee."

  defp acceptance(:evals),
    do:
      "Acceptance means delivery of the agreed, rerunnable evaluation suite, pinned scorer and baseline. A working evaluation suite can report that the tested model missed its pass bar."

  defp acceptance(:environments),
    do:
      "Acceptance means delivery of the agreed runnable environment and verified tasks. An insufficient-task finding is a diagnostic."

  defp acceptance(:models),
    do:
      "Acceptance requires a verified specialist model improvement on the agreed held-out benchmark, with the reproducible report."

  defp acceptance(:forecasting),
    do:
      "Acceptance requires a verified improvement over the agreed forecast baseline on held-out data using the agreed proper score."

  defp acceptance(:model_climb),
    do:
      "Acceptance requires a cryptographically signed Model Climb proof showing a verified held-out improvement over the pinned parent baseline."

  def terms(lane, price, fee) do
    "The prepaid maximum is #{money(price)} USDC, including compute, retries and transaction fees. " <>
      acceptance(lane) <>
      " An accepted delivery costs #{money(price)}. A valid diagnostic without an accepted deliverable costs #{money(fee)} and returns #{money(price - fee)}. Failure before a valid report returns the full #{money(price)}."
  end

  def skills_x402_terms do
    "Call-less x402 v2 Skill Uplift on Base USDC. " <> terms(:skills, 14_900, 2_000)
  end

  defp money(cents) when rem(cents, 100) == 0, do: "$#{div(cents, 100)}"

  defp money(cents),
    do: "$#{div(cents, 100)}.#{String.pad_leading(Integer.to_string(rem(cents, 100)), 2, "0")}"

  def accepted?(:skills, verdict), do: verdict == :improved
  def accepted?(:models, verdict), do: verdict == :improved
  def accepted?(:forecasting, verdict), do: verdict == :improved
  def accepted?(:model_climb, verdict), do: verdict == :improved
  def accepted?(:evals, verdict), do: verdict in [:pass_bar_met, :pass_bar_not_met]
  def accepted?(:environments, verdict), do: verdict == :completed
end
