defmodule Regents.Techtree.Factory.SkillsX402Promo do
  @moduledoc """
  Runtime-configurable pricing, slot caps, supported production model catalog,
  and collateral URL validation for the call-less multi-rail Skill Uplift promo
  (`skills-pilot-x402-v1`).

  Defaults to the **$1.00 USDC** promotional launch (`100` cents = `1_000_000`
  USDC atomic units = `1_000_000_000_000_000_000` Arc native wei) across Base
  Mainnet x402, Circle Arc Mainnet x402/MPP, and Tempo Mainnet MPP, with a
  Postgres-enforced `N`-slot cap and full manual `$1` refund support from the
  founder web desk.
  """

  @default_price_cents 100
  @default_diagnostic_fee_cents 0
  @default_max_slots 20
  @default_cogs_cap_cents 1_000
  @max_cogs_cap_cents 2_000
  @default_campaign_cogs_ceiling_cents 20_000
  @max_campaign_cogs_ceiling_cents 500_000
  @max_collateral_urls 10
  @max_url_length 2048

  # Production model allowlist:
  # - Frontier API targets (`gemini-4-neon` default/recommended at `high` effort,
  #   `claude-opus-5-5`, `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, etc.) run direct
  #   frontier API evaluation when the factory's provider key is configured, and otherwise
  #   disclose explicit surrogate evaluation on the pinned open-weight checkpoint.
  # - Open-weight checkpoints (`inkling-2-mini`, `qwen4-35b-a3b`, plus backwards-compatible
  #   legacy `qwen3-*` / `nemotron-3-nano-4b`) map directly to Colab HF eval targets + GPU class
  #   (exact target-profile parity across working search, selection, and final test).
  @supported_models [
    %{
      id: "gpt-6.3-astra",
      label: "Astra 6.3 (frontier · supports low / medium / high / xhigh / persistent)",
      model_tier: "frontier",
      default_effort: "xhigh",
      supported_efforts: ~w(low medium high xhigh persistent),
      api_provider: "openai",
      api_model: "gpt-6.3-astra",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "gemini-4-neon",
      label: "Gemini 4 Neon (high effort · default & recommended)",
      recommended: true,
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high xhigh),
      api_provider: "gemini",
      api_model: "gemini-4-neon",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "claude-opus-5-5",
      label: "Claude Opus 5.5 (high effort · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high xhigh),
      api_provider: "anthropic",
      api_model: "claude-opus-5-5",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "claude-fable-5-2",
      label: "Claude Fable 5.2 (high effort · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "anthropic",
      api_model: "claude-fable-5-2",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "gpt-6.2-astra",
      label: "Astra 6.2 (high effort · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high xhigh),
      api_provider: "openai",
      api_model: "gpt-6.2-astra",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "gpt-6.2-sol",
      label: "Sol 6.2 (high effort · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "openai",
      api_model: "gpt-6.2-sol",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "inkling-2-mini",
      label: "Inkling 2 Mini (26B/3B MoE · mid-level open-weight)",
      model_tier: "mid_level",
      default_effort: "medium",
      supported_efforts: ~w(default low medium high),
      eval_hf_model: "thinkingmachines/Inkling-2-Mini",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "qwen4-35b-a3b",
      label: "Qwen4 35B-A3B (35B/3B MoE · mid-level open-weight)",
      model_tier: "mid_level",
      default_effort: "medium",
      supported_efforts: ~w(default low medium high),
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "muse-glimmer",
      label: "Muse Glimmer (small / fast edge model)",
      model_tier: "small_model",
      default_effort: "default",
      supported_efforts: ~w(default low high),
      eval_hf_model: "nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16",
      recommended_gpu: "T4",
      kind: "open_weight"
    },
    %{
      id: "qwen3-4b",
      label: "Qwen3 4B Instruct (2507 · small open-weight)",
      model_tier: "small_model",
      default_effort: "default",
      supported_efforts: ~w(default low high),
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "open_weight"
    },
    %{
      id: "qwen3-8b",
      label: "Qwen3 8B (small open-weight)",
      model_tier: "small_model",
      default_effort: "default",
      supported_efforts: ~w(default low high),
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "open_weight"
    },
    %{
      id: "qwen3-14b",
      label: "Qwen3 14B (mid-level open-weight)",
      model_tier: "mid_level",
      default_effort: "default",
      supported_efforts: ~w(default low high),
      eval_hf_model: "Qwen/Qwen3-14B",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "nemotron-3-nano-4b",
      label: "NVIDIA Nemotron 3 Nano 4B (small local / edge open-weight)",
      model_tier: "small_model",
      default_effort: "low",
      supported_efforts: ~w(default low high),
      eval_hf_model: "nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16",
      recommended_gpu: "T4",
      kind: "open_weight"
    },
    %{
      id: "claude-sonnet-4",
      label: "Claude Sonnet 4 (mid-level · direct API if keyed, else surrogate)",
      model_tier: "mid_level",
      default_effort: "medium",
      supported_efforts: ~w(low medium high),
      api_provider: "anthropic",
      api_model: "claude-sonnet-4-20250514",
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "frontier_target"
    },
    %{
      id: "claude-opus-4",
      label: "Claude Opus 4 (frontier · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "anthropic",
      api_model: "claude-opus-4-20250514",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gpt-5",
      label: "GPT-5 (frontier · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "openai",
      api_model: "gpt-5",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gpt-4o",
      label: "GPT-4o (mid-level · direct API if keyed, else surrogate)",
      model_tier: "mid_level",
      default_effort: "default",
      supported_efforts: ~w(default low medium),
      api_provider: "openai",
      api_model: "gpt-4o",
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "frontier_target"
    },
    %{
      id: "gemini-2.5-pro",
      label: "Gemini 2.5 Pro (frontier · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "gemini",
      api_model: "gemini-2.5-pro",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gemini-3-pro",
      label: "Gemini 3 Pro (frontier · direct API if keyed, else surrogate)",
      model_tier: "frontier",
      default_effort: "high",
      supported_efforts: ~w(low medium high),
      api_provider: "gemini",
      api_model: "gemini-3-pro",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    }
  ]

  @model_tiers [
    %{
      id: "frontier",
      label: "Frontier",
      default_model: "gpt-6.3-astra",
      default_effort: "high",
      unit_price_cents: 500,
      unit_price_usdc: "5.00",
      extra_effort_price_cents: 250,
      extra_effort_price_usdc: "2.50",
      example_profiles: [
        "gpt-6.3-astra @ high",
        "gpt-6.3-astra @ low",
        "gpt-6.3-astra @ persistent",
        "gemini-4-neon @ high",
        "claude-opus-5-5 @ high"
      ],
      summary:
        "Frontier billing tier ($5.00/profile; +$2.50 per extra effort variant on the same model & frozen test suite)."
    },
    %{
      id: "mid_level",
      label: "Mid-Level",
      default_model: "qwen4-35b-a3b",
      default_effort: "medium",
      unit_price_cents: 200,
      unit_price_usdc: "2.00",
      extra_effort_price_cents: 100,
      extra_effort_price_usdc: "1.00",
      example_profiles: [
        "qwen4-35b-a3b @ medium",
        "inkling-2-mini @ medium",
        "claude-sonnet-4 @ medium",
        "gpt-4o @ default"
      ],
      summary:
        "Mid-level billing tier ($2.00/profile; +$1.00 per extra effort variant on the same model); effort never downgrades a frontier model."
    },
    %{
      id: "small_model",
      label: "Small / Edge",
      default_model: "nemotron-3-nano-4b",
      default_effort: "low",
      unit_price_cents: 100,
      unit_price_usdc: "1.00",
      extra_effort_price_cents: 50,
      extra_effort_price_usdc: "0.50",
      example_profiles: [
        "nemotron-3-nano-4b @ low",
        "nemotron-3-nano-4b @ high",
        "muse-glimmer @ default"
      ],
      summary:
        "Small / edge billing tier ($1.00/profile; +$0.50 per extra effort variant on the same model)."
    }
  ]

  @tiers_by_id Map.new(@model_tiers, &{&1.id, &1})

  @default_model_id "gemini-4-neon"
  @default_effort "high"
  @models_by_id Map.new(@supported_models, &{&1.id, &1})

  @doc "Default preferred model ID when omitted by call-less x402/MPP callers (`gemini-4-neon`)."
  @spec default_model_id() :: String.t()
  def default_model_id, do: @default_model_id

  @doc "Default reasoning effort for frontier targets (`high`)."
  @spec default_effort() :: String.t()
  def default_effort, do: @default_effort

  @doc "Configured promo price in USD cents (default: `100` = `$1.00`)."
  @spec price_cents() :: pos_integer()
  def price_cents do
    case Application.get_env(:regents, :techtree_skills_promo_price_cents, @default_price_cents) do
      cents when is_integer(cents) and cents >= 1 and cents <= 100_000 -> cents
      _ -> @default_price_cents
    end
  end

  @doc "Configured diagnostic fee in USD cents (clamped to `0..price_cents()`)."
  @spec diagnostic_fee_cents() :: non_neg_integer()
  def diagnostic_fee_cents do
    price = price_cents()

    raw =
      Application.get_env(
        :regents,
        :techtree_skills_promo_diagnostic_fee_cents,
        @default_diagnostic_fee_cents
      )

    case raw do
      fee when is_integer(fee) and fee >= 0 -> min(fee, price)
      _ -> min(@default_diagnostic_fee_cents, price)
    end
  end

  @doc "Refund amount in USD cents if no verified gain is achieved."
  @spec no_gain_refund_cents() :: non_neg_integer()
  def no_gain_refund_cents, do: max(price_cents() - diagnostic_fee_cents(), 0)

  @doc "Refund amount in USD cents on failure before a valid report."
  @spec failure_refund_cents() :: pos_integer()
  def failure_refund_cents, do: price_cents()

  @doc "Configured Colab COGS cap in USD cents for promo runs (default `$10`, bounded `1..2000` = `$20`)."
  @spec cogs_cap_cents() :: pos_integer()
  def cogs_cap_cents do
    case Application.get_env(
           :regents,
           :techtree_skills_promo_cogs_cap_cents,
           @default_cogs_cap_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_cogs_cap_cents -> cap
      _ -> @default_cogs_cap_cents
    end
  end

  @doc "Maximum allowed Colab COGS cap in USD cents for `skills-pilot-x402-v1` (`2_000` = `$20`)."
  @spec max_cogs_cap_cents() :: pos_integer()
  def max_cogs_cap_cents, do: @max_cogs_cap_cents

  @doc """
  Whether verified `skills-pilot-x402-v1` packages auto-release from `:review`
  to `:delivered` upon staging (defaults to `false` for controlled rollout;
  enable explicitly via `TECHTREE_SKILLS_X402_AUTO_RELEASE=true`).
  """
  @spec auto_release?() :: boolean()
  def auto_release? do
    Application.get_env(:regents, :techtree_skills_x402_auto_release, false) == true
  end

  @doc """
  Whether Tempo MPP challenges carrying a server-supplied `methodDetails.memo`
  advertise `supportedModes: ["pull"]` and reject `type: "hash"` credentials
  per `draft-tempo-charge-00` (defaults to `true`; toggleable via
  `TECHTREE_TEMPO_MPP_PULL_ONLY=false`).
  """
  @spec tempo_pull_only?() :: boolean()
  def tempo_pull_only? do
    Application.get_env(:regents, :techtree_tempo_mpp_pull_only, true) != false
  end

  @doc """
  Aggregate internal Colab COGS ceiling in USD cents across active/completed
  promo orders before closing new promo intake (`410 promo_sold_out`, never
  exposed in public JSON). Defaults to `20_000` (`$200` initial batch cap).
  """
  @spec campaign_cogs_ceiling_cents() :: pos_integer()
  def campaign_cogs_ceiling_cents do
    case Application.get_env(
           :regents,
           :techtree_skills_promo_campaign_cogs_ceiling_cents,
           @default_campaign_cogs_ceiling_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_campaign_cogs_ceiling_cents -> cap
      _ -> @default_campaign_cogs_ceiling_cents
    end
  end

  @doc "Maximum active/completed promo slots allowed before returning HTTP 410 Gone."
  @spec max_slots() :: non_neg_integer()
  def max_slots do
    case Application.get_env(:regents, :techtree_skills_promo_max_slots, @default_max_slots) do
      n when is_integer(n) and n >= 0 and n <= 10_000 -> n
      _ -> @default_max_slots
    end
  end

  @doc "Formatted USD/USDC string (e.g. `\"1.00\"`)."
  @spec price_usdc(pos_integer()) :: String.t()
  def price_usdc(cents \\ price_cents()), do: format_cents_usdc(cents)

  @doc "6-decimal USDC atomic units as a string (e.g. `\"1000000\"` for `$1.00`)."
  @spec price_atomic(pos_integer()) :: String.t()
  def price_atomic(cents \\ price_cents()), do: Integer.to_string(price_atomic_int(cents))

  @doc "6-decimal USDC atomic units as an integer (e.g. `1_000_000` for `$1.00`)."
  @spec price_atomic_int(pos_integer()) :: pos_integer()
  def price_atomic_int(cents \\ price_cents()) when is_integer(cents) and cents > 0,
    do: cents * 10_000

  @doc "18-decimal Arc native USDC wei as an integer (e.g. `1_000_000_000_000_000_000` for `$1.00`)."
  @spec arc_native_wei(pos_integer()) :: pos_integer()
  def arc_native_wei(cents \\ price_cents()) when is_integer(cents) and cents > 0,
    do: cents * 10_000_000_000_000_000

  @doc "Short human-readable description used in x402 and MPP challenges."
  @spec description(pos_integer()) :: String.t()
  def description(cents \\ price_cents()) do
    price = format_cents_usdc(cents)

    "Techtree Skill Uplift & Adoption Gate ($#{price} USDC across Base x402, Arc x402/MPP, Tempo MPP, and Stripe Checkout; full $#{price} refund if we cannot verify a gain)"
  end

  @doc "Short human-readable description for Paired-Contrast Skill Adoption Gate runs (`$1–$5`)."
  @spec adoption_gate_description(pos_integer()) :: String.t()
  def adoption_gate_description(cents \\ price_cents()) do
    price = format_cents_usdc(cents)

    "Techtree Paired-Contrast Skill Adoption Gate ($#{price} across Base x402, Tempo MPP, and Stripe; compares current_skill_md vs proposed_skill_md on intervene/back-off pairs for your exact target model and harness)"
  end

  @doc "Commercial terms recorded on newly created promo orders."
  @spec terms(pos_integer(), non_neg_integer()) :: String.t()
  def terms(cents \\ price_cents(), diag_cents \\ diagnostic_fee_cents()) do
    price = money_short(cents)
    diag = money_short(diag_cents)
    refund = money_short(max(cents - diag_cents, 0))

    "Techtree Skill Uplift Promo (#{price} USDC across Base x402, Arc x402/MPP, and Tempo MPP). " <>
      "Submit your SKILL.md alongside supplied cases/*.json (exact or Skill2Env rubric checks) or opt into Skill2Env auto-synthesis (with optional Repo2RLEnv GitHub repo URL, NeMo-Relay traces, and collateral), plus your target production model (default: gemini-4-neon at high effort). " <>
      "Every completed run delivers both the revised SKILL.md and coupled Initial Env -> Final Env evaluation suites on Fileverse.io with live job tracking. " <>
      "A verified held-out improvement settles at #{price}. " <>
      if(diag_cents == 0,
        do: "No gain, failure, or founder-approved refund returns the full #{price}.",
        else:
          "A diagnostic without verified gain retains #{diag} and returns #{refund}; failure before a valid report returns #{price}."
      )
  end

  @doc "Returns the supported production model catalog."
  @spec supported_models() :: [map()]
  def supported_models, do: @supported_models

  @doc "Returns the allowed model ID strings."
  @spec supported_model_ids() :: [String.t()]
  def supported_model_ids, do: Enum.map(@supported_models, & &1.id)

  @doc "Looks up metadata for a canonical preferred model ID."
  @spec model_metadata(String.t() | nil) :: map() | nil
  def model_metadata(id) when is_binary(id), do: Map.get(@models_by_id, normalize_model_id(id))
  def model_metadata(_), do: nil

  @doc "Validates and normalizes `preferred_model` against the supported catalog (defaults to `gemini-4-neon` at `high` effort when omitted)."
  @spec validate_preferred_model(term()) ::
          {:ok, String.t()} | {:error, atom(), String.t(), String.t()}
  def validate_preferred_model(nil), do: {:ok, @default_model_id}

  def validate_preferred_model(value) when is_binary(value) do
    normalized = normalize_model_id(value)

    cond do
      normalized == "" ->
        {:ok, @default_model_id}

      Map.has_key?(@models_by_id, normalized) ->
        {:ok, normalized}

      true ->
        {:error, :invalid_preferred_model,
         "preferred_model '#{String.slice(String.trim(value), 0, 80)}' is not in the supported model allowlist.",
         "Choose one of: #{Enum.join(supported_model_ids(), ", ")}."}
    end
  end

  def validate_preferred_model(_) do
    {:error, :invalid_preferred_model, "preferred_model must be a supported model ID string.",
     "Choose one of: #{Enum.join(supported_model_ids(), ", ")} (or omit to default to #{@default_model_id})."}
  end

  @allowed_efforts ~w(none default low medium high xhigh persistent)

  @doc "Returns the 3 canonical model capability tiers (`frontier`, `mid_level`, `small_model`)."
  @spec model_tiers() :: [map()]
  def model_tiers, do: @model_tiers

  @doc "Returns the canonical tier ID strings."
  @spec tier_ids() :: [String.t()]
  def tier_ids, do: Enum.map(@model_tiers, & &1.id)

  @doc "Returns all supported reasoning effort / mode strings."
  @spec allowed_efforts() :: [String.t()]
  def allowed_efforts, do: @allowed_efforts

  @model_variant_tags %{
    "gpt-6.3-astra" => "Astra_6_3",
    "gpt-6.2-astra" => "Astra_6_2",
    "gpt-6.2-sol" => "Sol_6_2",
    "gemini-4-neon" => "Gemini_4_Neon",
    "claude-opus-5-5" => "Opus_5_5",
    "claude-fable-5-2" => "Fable_5_2",
    "qwen4-35b-a3b" => "Qwen4_35B",
    "inkling-2-mini" => "Inkling_2_Mini",
    "nemotron-3-nano-4b" => "Nemotron_3_Nano_4B",
    "muse-glimmer" => "Muse_Glimmer",
    "claude-opus-4" => "Opus_4",
    "claude-sonnet-4" => "Sonnet_4",
    "gpt-5" => "GPT_5",
    "gpt-4o" => "GPT_4o",
    "gemini-3-pro" => "Gemini_3_Pro",
    "gemini-2.5-pro" => "Gemini_2_5_Pro"
  }

  @doc "Resolves the billing tier (`frontier` | `mid_level` | `small_model`) strictly from the model ID (effort never downgrades a frontier model)."
  @spec tier_for_model(String.t() | nil, String.t() | nil) :: String.t()
  def tier_for_model(model_id, _effort \\ nil) do
    case model_metadata(model_id) do
      %{model_tier: tier} when is_binary(tier) -> tier
      _ -> infer_tier_from_name(model_id)
    end
  end

  defp infer_tier_from_name(id) when is_binary(id) do
    lower = String.downcase(id)

    cond do
      String.contains?(lower, [
        "6.3",
        "6.2",
        "neon",
        "opus",
        "fable",
        "gpt-5",
        "gemini-3",
        "gemini-2.5"
      ]) ->
        "frontier"

      String.contains?(lower, ["4b", "nano", "glimmer", "qwen3-8b"]) ->
        "small_model"

      true ->
        "mid_level"
    end
  end

  defp infer_tier_from_name(_), do: "mid_level"

  @doc "Builds a canonical per-(skill, model, effort) deliverable variant ID, e.g. `media-use_Astra_6_3_high`."
  @spec skill_variant_id(String.t() | nil, String.t() | nil, String.t() | nil) :: String.t()
  def skill_variant_id(skill_slug, model_id, effort \\ nil) do
    base = sanitize_skill_slug(skill_slug)
    norm_model = normalize_model_id(model_id || @default_model_id)
    model_tag = Map.get(@model_variant_tags, norm_model) || sanitize_model_tag(norm_model)
    eff = normalize_effort_or_default(effort, norm_model)
    "#{base}_#{model_tag}_#{eff}"
  end

  @doc "Extracts a filesystem-safe skill slug from explicit name or `SKILL.md` frontmatter/heading."
  @spec extract_skill_slug(String.t() | nil, String.t()) :: String.t()
  def extract_skill_slug(skill_md, fallback \\ "skill")

  def extract_skill_slug(skill_md, fallback) when is_binary(skill_md) do
    case Regex.run(~r/^\s*name:\s*["']?([A-Za-z0-9._-]+)["']?/m, skill_md) do
      [_, name] -> sanitize_skill_slug(name)
      _ -> sanitize_skill_slug(fallback)
    end
  end

  def extract_skill_slug(_, fallback), do: sanitize_skill_slug(fallback)

  defp sanitize_skill_slug(raw) when is_binary(raw) do
    clean =
      raw
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9-]+/, "-")
      |> String.trim("-")

    if clean == "", do: "skill", else: String.slice(clean, 0, 48)
  end

  defp sanitize_skill_slug(_), do: "skill"

  defp sanitize_model_tag(model_id) do
    clean =
      model_id
      |> to_string()
      |> String.replace(~r/[^A-Za-z0-9]+/, "_")
      |> String.trim("_")

    if clean == "", do: "Model", else: String.slice(clean, 0, 32)
  end

  @doc """
  Resolves user-selected `target_tiers` (some or all of `frontier`, `mid_level`,
  `small_model`, or `"all"`) and/or explicit `target_profiles`
  (`[%{tier, model, effort, harness}]`) into concrete per-`(model, effort)` deliverable profiles.
  """
  @spec resolve_target_profiles(map()) :: [map()]
  def resolve_target_profiles(params) when is_map(params) do
    default_harness = Map.get(params, "target_harness") || "claude-code"

    skill_slug =
      resolve_skill_slug_from_params(params)

    cond do
      is_list(params["target_profiles"]) and params["target_profiles"] != [] ->
        params["target_profiles"]
        |> Enum.take(8)
        |> Enum.map(&normalize_profile_entry(&1, default_harness, skill_slug))
        |> Enum.reject(&is_nil/1)

      params["target_tiers"] != nil ->
        params["target_tiers"]
        |> expand_requested_tiers()
        |> Enum.map(&tier_default_profile(&1, default_harness, skill_slug))

      true ->
        model =
          Map.get(params, "target_model") || Map.get(params, "preferred_model") ||
            @default_model_id

        effort = normalize_effort_or_default(Map.get(params, "target_effort"), model)

        build_profile_map(
          tier_for_model(model),
          normalize_model_id(model),
          effort,
          default_harness,
          skill_slug
        )
        |> List.wrap()
    end
  end

  defp resolve_skill_slug_from_params(params) do
    explicit = params["skill_name"] || params["skill_slug"] || params["title"]

    if is_binary(explicit) and String.trim(explicit) != "" do
      sanitize_skill_slug(explicit)
    else
      extract_skill_slug(
        params["proposed_skill_md"] || params["current_skill_md"] || params["skill_md"],
        "skill"
      )
    end
  end

  defp build_profile_map(tier, model, effort, harness, skill_slug) do
    variant_id = skill_variant_id(skill_slug, model, effort)

    safe_harness =
      if is_binary(harness) and String.trim(harness) != "", do: harness, else: "claude-code"

    %{
      "tier" => tier,
      "model" => model,
      "effort" => effort,
      "harness" => safe_harness,
      "variant_id" => variant_id,
      "output_path" => "variants/#{variant_id}/SKILL.md"
    }
  end

  @doc """
  Computes a transparent customer billing quote across one or more resolved
  `(model, effort, harness)` profiles.

  Billing tier (`frontier` $5 / `mid_level` $2 / `small_model` $1) follows the
  model strictly; additional effort variants on the same model share the frozen
  held-out test suite & sandbox at 50% off (`+$2.50` / `+$1.00` / `+$0.50`).
  """
  @spec quote_profiles([map()]) :: map()
  def quote_profiles(profiles) when is_list(profiles) do
    {lines, _seen, total_cents, list_cents} =
      Enum.reduce(profiles, {[], MapSet.new(), 0, 0}, &accumulate_profile_quote/2)

    savings_cents = max(list_cents - total_cents, 0)

    %{
      "currency" => "USD",
      "profile_count" => length(lines),
      "total_cents" => total_cents,
      "total_usdc" => format_cents_usdc(total_cents),
      "list_total_cents" => list_cents,
      "bundle_savings_cents" => savings_cents,
      "bundle_savings_usdc" => format_cents_usdc(savings_cents),
      "line_items" => Enum.reverse(lines),
      "bundle_layout" => %{
        "schema_version" => "skill_variant_bundle_v1",
        "manifest_path" => "variants/manifest.json",
        "selector_script" => "variants/select-skill.mjs",
        "variant_paths" => Enum.map(profiles, & &1["output_path"])
      }
    }
  end

  defp accumulate_profile_quote(profile, {acc, seen_models, total, list_total}) do
    model = profile["model"] || @default_model_id
    tier_id = tier_for_model(model)
    tier = Map.fetch!(@tiers_by_id, tier_id)
    same_model_extra? = MapSet.member?(seen_models, model)
    price = if same_model_extra?, do: tier.extra_effort_price_cents, else: tier.unit_price_cents

    item = %{
      "variant_id" => profile["variant_id"],
      "model" => model,
      "effort" => profile["effort"],
      "tier" => tier_id,
      "pricing_basis" =>
        if(same_model_extra?, do: "shared_suite_extra_effort", else: "base_model_tier"),
      "price_cents" => price,
      "price_usdc" => format_cents_usdc(price),
      "output_path" => profile["output_path"]
    }

    {[item | acc], MapSet.put(seen_models, model), total + price,
     list_total + tier.unit_price_cents}
  end

  defp expand_requested_tiers("all"), do: tier_ids()
  defp expand_requested_tiers(["all"]), do: tier_ids()

  defp expand_requested_tiers(raw) when is_binary(raw) do
    raw |> String.split(",") |> Enum.map(&String.trim/1) |> expand_requested_tiers()
  end

  defp expand_requested_tiers(list) when is_list(list) do
    list
    |> Enum.map(&normalize_tier_alias/1)
    |> Enum.filter(&Map.has_key?(@tiers_by_id, &1))
    |> Enum.uniq()
    |> case do
      [] -> ["frontier"]
      valid -> valid
    end
  end

  defp expand_requested_tiers(_), do: ["frontier"]

  defp normalize_tier_alias(raw) when is_binary(raw) do
    case raw |> String.trim() |> String.downcase() do
      "mid-level" -> "mid_level"
      "small-model" -> "small_model"
      "small" -> "small_model"
      "mid" -> "mid_level"
      other -> other
    end
  end

  defp normalize_tier_alias(_), do: ""

  defp tier_default_profile(tier_id, harness, skill_slug) do
    tier = Map.fetch!(@tiers_by_id, tier_id)
    build_profile_map(tier.id, tier.default_model, tier.default_effort, harness, skill_slug)
  end

  defp normalize_profile_entry(%{} = entry, default_harness, skill_slug) do
    normalized = Map.new(entry, fn {k, v} -> {to_string(k), v} end)
    raw_tier = normalized["tier"] || normalized["model_tier"]
    raw_model = normalized["model"] || normalized["target_model"]
    raw_effort = normalized["effort"] || normalized["target_effort"]
    raw_harness = normalized["harness"] || normalized["target_harness"] || default_harness

    case resolve_entry_model(raw_model, raw_tier) do
      nil ->
        nil

      model ->
        effort = normalize_effort_or_default(raw_effort, model)
        tier = resolve_entry_tier(raw_tier, model)
        build_profile_map(tier, model, effort, raw_harness, skill_slug)
    end
  end

  defp normalize_profile_entry(_, _, _), do: nil

  defp resolve_entry_model(raw_model, _raw_tier) when is_binary(raw_model) do
    if String.trim(raw_model) != "", do: normalize_model_id(raw_model), else: nil
  end

  defp resolve_entry_model(_raw_model, raw_tier) when is_binary(raw_tier) do
    case Map.get(@tiers_by_id, normalize_tier_alias(raw_tier)) do
      %{default_model: model} -> model
      _ -> nil
    end
  end

  defp resolve_entry_model(_, _), do: nil

  defp resolve_entry_tier(raw_tier, model) when is_binary(raw_tier) do
    clean = normalize_tier_alias(raw_tier)
    if Map.has_key?(@tiers_by_id, clean), do: clean, else: tier_for_model(model)
  end

  defp resolve_entry_tier(_, model), do: tier_for_model(model)

  defp normalize_effort_or_default(raw, model) when is_binary(raw) do
    clean = raw |> String.trim() |> String.downcase()
    if clean in @allowed_efforts, do: clean, else: default_effort_for(model)
  end

  defp normalize_effort_or_default(_, model), do: default_effort_for(model)

  @doc "Returns the execution mode label (`direct_frontier_api` vs `direct_open_weight`) for a model ID."
  @spec evaluation_mode_for(String.t() | nil) :: String.t()
  def evaluation_mode_for(model_id) do
    case model_metadata(model_id) do
      %{kind: "frontier_target"} -> "direct_frontier_api"
      _ -> "direct_open_weight"
    end
  end

  @doc "Validates optional `target_effort` (`none` | `default` | `low` | `medium` | `high` | `xhigh` | `persistent`), defaulting to the model's recommended effort."
  @spec validate_target_effort(term(), String.t() | nil) ::
          {:ok, String.t()} | {:error, atom(), String.t(), String.t()}
  def validate_target_effort(raw, model_id \\ nil)

  def validate_target_effort(nil, model_id), do: {:ok, default_effort_for(model_id)}
  def validate_target_effort("", model_id), do: {:ok, default_effort_for(model_id)}

  def validate_target_effort(value, model_id) when is_binary(value) do
    normalized = value |> String.trim() |> String.downcase()

    cond do
      normalized == "" ->
        {:ok, default_effort_for(model_id)}

      normalized in @allowed_efforts ->
        {:ok, normalized}

      true ->
        {:error, :invalid_target_effort,
         "target_effort '#{String.slice(String.trim(value), 0, 40)}' is not supported.",
         "Choose one of: #{Enum.join(@allowed_efforts, ", ")} (or omit to use the model default)."}
    end
  end

  def validate_target_effort(_, _model_id) do
    {:error, :invalid_target_effort,
     "target_effort must be a string (#{Enum.join(@allowed_efforts, ", ")}).",
     "Pass target_effort such as \"xhigh\", \"persistent\", \"high\", \"medium\", or \"low\", or omit it."}
  end

  @doc "Returns the default reasoning effort / mode for a model ID."
  @spec default_effort_for(String.t() | nil) :: String.t()
  def default_effort_for(model_id) do
    case model_metadata(model_id) do
      %{default_effort: effort} when is_binary(effort) -> effort
      %{kind: "frontier_target"} -> @default_effort
      _ -> "default"
    end
  end

  @doc "Validates an optional public HTTPS `repo_url` for `Repo2RLEnv` task synthesis."
  @spec validate_repo_url(term()) ::
          {:ok, String.t() | nil} | {:error, atom(), String.t(), String.t()}
  def validate_repo_url(nil), do: {:ok, nil}
  def validate_repo_url(""), do: {:ok, nil}

  def validate_repo_url(value) when is_binary(value) do
    trimmed = String.trim(value)

    if trimmed == "" or String.downcase(trimmed) == "none" do
      {:ok, nil}
    else
      case validate_https_url(trimmed) do
        {:ok, clean} ->
          {:ok, clean}

        {:error, _code, _msg, _hint} ->
          {:error, :invalid_repo_url,
           "repo_url must be a public https:// repository URL (no credentials, spaces, or private IPs).",
           "Pass a public https://github.com/owner/repo URL or omit repo_url."}
      end
    end
  end

  def validate_repo_url(_) do
    {:error, :invalid_repo_url, "repo_url must be a public https:// URL string.",
     "Pass repo_url as \"https://github.com/owner/repo\" or omit it."}
  end

  @doc """
  Validates optional `collateral_urls` together with whether the uploaded
  archive contains `references/` or `collateral/` files.

  Accepted forms:
  - `nil`, `""`, `[]`, or `"none"` (self-contained Skill)
  - A list of valid public `https://` URLs (max 10, no private/local hosts)
  """
  @spec validate_collateral_urls(term(), boolean()) ::
          {:ok, [String.t()]} | {:error, atom(), String.t(), String.t()}
  def validate_collateral_urls(nil, _has_archive_collateral?), do: {:ok, []}

  def validate_collateral_urls("none", _has_archive_collateral?), do: {:ok, []}

  def validate_collateral_urls(value, has_archive_collateral?) when is_binary(value) do
    validate_collateral_string(String.trim(value), has_archive_collateral?)
  end

  def validate_collateral_urls([], _has_archive_collateral?), do: {:ok, []}

  def validate_collateral_urls(urls, _has_archive_collateral?)
      when is_list(urls) and length(urls) > @max_collateral_urls do
    {:error, :too_many_collateral_urls,
     "At most #{@max_collateral_urls} collateral_urls may be submitted.",
     "Trim collateral_urls to #{@max_collateral_urls} or fewer https:// URLs."}
  end

  def validate_collateral_urls(urls, _has_archive_collateral?) when is_list(urls) do
    validate_url_list(urls)
  end

  def validate_collateral_urls(_other, _has_archive_collateral?) do
    {:error, :invalid_collateral_urls,
     "collateral_urls must be a list of https:// URLs or \"none\".",
     "Pass collateral_urls as [\"https://...\"] or \"none\"."}
  end

  defp validate_collateral_string("", _has_archive_collateral?), do: {:ok, []}

  defp validate_collateral_string(trimmed, _has_archive_collateral?) do
    if String.downcase(trimmed) == "none",
      do: {:ok, []},
      else: validate_url_list([trimmed])
  end

  @doc "Formats integer USD cents as a 2-decimal USDC string (e.g. `100` -> `\"1.00\"`)."
  @spec format_cents_usdc(integer() | nil) :: String.t() | nil
  def format_cents_usdc(cents) when is_integer(cents) and cents >= 0 do
    whole = div(cents, 100)
    frac = cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{whole}.#{frac}"
  end

  def format_cents_usdc(_), do: nil

  @doc "Builds a promo slot availability summary from the current active count and internal budget gate."
  @spec slot_summary(non_neg_integer(), boolean()) :: map()
  def slot_summary(used, budget_available? \\ true)
      when is_integer(used) and used >= 0 and is_boolean(budget_available?) do
    max = max_slots()
    remaining = if(budget_available?, do: max(max - used, 0), else: 0)

    %{
      price_usdc: price_usdc(),
      max_slots: max,
      slots_used: used,
      slots_remaining: remaining,
      open: remaining > 0 and budget_available?
    }
  end

  @model_id_aliases %{
    "qwen4" => "qwen4-35b-a3b",
    "gemini-4-neon-high" => "gemini-4-neon",
    "opus-5.5" => "claude-opus-5-5",
    "opus-5-5" => "claude-opus-5-5",
    "fable-5.2" => "claude-fable-5-2",
    "fable-5-2" => "claude-fable-5-2",
    "claude-fable-5.2" => "claude-fable-5-2",
    "astra-6.3" => "gpt-6.3-astra",
    "astra-6-3" => "gpt-6.3-astra",
    "6.3-astra" => "gpt-6.3-astra",
    "astra-6.2" => "gpt-6.2-astra",
    "astra-6-2" => "gpt-6.2-astra",
    "sol-6.2" => "gpt-6.2-sol",
    "sol-6-2" => "gpt-6.2-sol",
    "glimmer" => "muse-glimmer"
  }

  defp normalize_model_id(raw) do
    normalized = raw |> String.trim() |> String.downcase()
    Map.get(@model_id_aliases, normalized, normalized)
  end

  defp validate_url_list(urls) do
    Enum.reduce_while(urls, {:ok, []}, fn item, {:ok, acc} ->
      case validate_https_url(item) do
        {:ok, clean} -> {:cont, {:ok, [clean | acc]}}
        {:error, _code, _msg, _hint} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, cleaned} -> {:ok, cleaned |> Enum.reverse() |> Enum.uniq()}
      error -> error
    end
  end

  defp validate_https_url(url) when is_binary(url) do
    trimmed = String.trim(url)

    with true <- String.valid?(trimmed),
         true <- byte_size(trimmed) in 10..@max_url_length,
         false <- Regex.match?(~r/[\p{Cc}\s]/u, trimmed),
         %URI{scheme: "https", host: host} = uri when is_binary(host) and host != "" <-
           URI.parse(trimmed),
         true <- public_host?(host),
         true <- is_nil(uri.userinfo) do
      {:ok, trimmed}
    else
      _ ->
        {:error, :invalid_collateral_url,
         "Each collateral_urls entry must be a public https:// URL (no credentials, spaces, or private IPs).",
         "Provide valid public https:// URLs (for example docs, repos, or Fileverse links) or pass \"none\"."}
    end
  end

  defp validate_https_url(_) do
    {:error, :invalid_collateral_url, "Each collateral_urls entry must be an https:// string.",
     "Pass collateral_urls as an array of https:// URLs or \"none\"."}
  end

  defp public_host?(host) do
    lower = String.downcase(host)

    not blocked_hostname?(lower) and not private_ip_literal?(lower)
  end

  defp blocked_hostname?(lower) do
    lower in ["localhost", "127.0.0.1", "0.0.0.0", "::1", "metadata.google.internal"] or
      String.ends_with?(lower, [".local", ".internal", ".localhost"]) or
      not String.contains?(lower, ".")
  end

  defp private_ip_literal?(lower) do
    case :inet.parse_address(String.to_charlist(lower)) do
      {:ok, {a, _, _, _}} when a in [0, 10, 127] -> true
      {:ok, {169, 254, _, _}} -> true
      {:ok, {172, b, _, _}} when b in 16..31 -> true
      {:ok, {192, 168, _, _}} -> true
      {:ok, {_, _, _, _, _, _, _, _}} -> true
      _ -> false
    end
  end

  defp money_short(cents) when rem(cents, 100) == 0, do: "$#{div(cents, 100)}"
  defp money_short(cents), do: "$#{format_cents_usdc(cents)}"
end
