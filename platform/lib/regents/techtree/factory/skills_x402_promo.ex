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
      id: "gemini-4-neon",
      label: "Gemini 4 Neon (high effort · default & recommended)",
      recommended: true,
      default_effort: "high",
      api_provider: "gemini",
      api_model: "gemini-4-neon",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "claude-opus-5-5",
      label: "Claude Opus 5.5 (high effort · direct API if keyed, else surrogate)",
      default_effort: "high",
      api_provider: "anthropic",
      api_model: "claude-opus-5-5",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "claude-fable-5-2",
      label: "Claude Fable 5.2 (high effort · direct API if keyed, else surrogate)",
      default_effort: "high",
      api_provider: "anthropic",
      api_model: "claude-fable-5-2",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "gpt-6.2-astra",
      label: "Astra 6.2 (high effort · direct API if keyed, else surrogate)",
      default_effort: "high",
      api_provider: "openai",
      api_model: "gpt-6.2-astra",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "gpt-6.2-sol",
      label: "Sol 6.2 (high effort · direct API if keyed, else surrogate)",
      default_effort: "high",
      api_provider: "openai",
      api_model: "gpt-6.2-sol",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "frontier_target"
    },
    %{
      id: "inkling-2-mini",
      label: "Inkling 2 Mini (26B/3B MoE · latest open-weight)",
      eval_hf_model: "thinkingmachines/Inkling-2-Mini",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "qwen4-35b-a3b",
      label: "Qwen4 35B-A3B (35B/3B MoE · latest open-weight)",
      eval_hf_model: "Qwen/Qwen4-35B-A3B",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "qwen3-4b",
      label: "Qwen3 4B Instruct (2507 · legacy open-weight)",
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "open_weight"
    },
    %{
      id: "qwen3-8b",
      label: "Qwen3 8B (legacy open-weight)",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "open_weight"
    },
    %{
      id: "qwen3-14b",
      label: "Qwen3 14B (legacy open-weight)",
      eval_hf_model: "Qwen/Qwen3-14B",
      recommended_gpu: "A100",
      kind: "open_weight"
    },
    %{
      id: "nemotron-3-nano-4b",
      label: "NVIDIA Nemotron 3 Nano 4B (legacy open-weight)",
      eval_hf_model: "nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16",
      recommended_gpu: "T4",
      kind: "open_weight"
    },
    %{
      id: "claude-sonnet-4",
      label: "Claude Sonnet 4 (direct API if keyed, else surrogate)",
      api_provider: "anthropic",
      api_model: "claude-sonnet-4-20250514",
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "frontier_target"
    },
    %{
      id: "claude-opus-4",
      label: "Claude Opus 4 (direct API if keyed, else surrogate)",
      api_provider: "anthropic",
      api_model: "claude-opus-4-20250514",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gpt-5",
      label: "GPT-5 (direct API if keyed, else surrogate)",
      api_provider: "openai",
      api_model: "gpt-5",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gpt-4o",
      label: "GPT-4o (direct API if keyed, else surrogate)",
      api_provider: "openai",
      api_model: "gpt-4o",
      eval_hf_model: "Qwen/Qwen3-4B-Instruct-2507",
      recommended_gpu: "T4",
      kind: "frontier_target"
    },
    %{
      id: "gemini-2.5-pro",
      label: "Gemini 2.5 Pro (direct API if keyed, else surrogate)",
      api_provider: "gemini",
      api_model: "gemini-2.5-pro",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    },
    %{
      id: "gemini-3-pro",
      label: "Gemini 3 Pro (direct API if keyed, else surrogate)",
      api_provider: "gemini",
      api_model: "gemini-3-pro",
      eval_hf_model: "Qwen/Qwen3-8B",
      recommended_gpu: "L4",
      kind: "frontier_target"
    }
  ]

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

  @allowed_efforts ~w(low medium high)

  @doc "Returns the execution mode label (`direct_frontier_api` vs `direct_open_weight`) for a model ID."
  @spec evaluation_mode_for(String.t() | nil) :: String.t()
  def evaluation_mode_for(model_id) do
    case model_metadata(model_id) do
      %{kind: "frontier_target"} -> "direct_frontier_api"
      _ -> "direct_open_weight"
    end
  end

  @doc "Validates optional `target_effort` (`low` | `medium` | `high`), defaulting to the model's recommended effort (`high` for frontier models)."
  @spec validate_target_effort(term(), String.t() | nil) ::
          {:ok, String.t() | nil} | {:error, atom(), String.t(), String.t()}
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
         "Choose one of: low, medium, high (or omit to default to high for frontier targets)."}
    end
  end

  def validate_target_effort(_, _model_id) do
    {:error, :invalid_target_effort, "target_effort must be a string (low, medium, or high).",
     "Pass target_effort as \"high\", \"medium\", or \"low\", or omit it."}
  end

  defp default_effort_for(model_id) do
    case model_metadata(model_id) do
      %{default_effort: effort} when is_binary(effort) -> effort
      %{kind: "frontier_target"} -> @default_effort
      _ -> nil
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
    "astra-6.2" => "gpt-6.2-astra",
    "astra-6-2" => "gpt-6.2-astra",
    "sol-6.2" => "gpt-6.2-sol",
    "sol-6-2" => "gpt-6.2-sol"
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
