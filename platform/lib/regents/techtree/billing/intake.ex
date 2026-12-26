defmodule Regents.Techtree.Billing.Intake do
  @moduledoc """
  Lane-polymorphic `$0` preflight intake validation and deterministic `.tar.gz`
  packing for self-serve Skill Uplift (`:skills`), Environment Uplift
  (`:environments`), Personal Agent Setup Judgment (`:evals`), and Automated
  Failure Analysis (`:trace_autofa`).

  Always runs BEFORE any x402 facilitator, EVM RPC, or Stripe Checkout API call
  so malformed or secret-containing requests are blocked cleanly with HTTP 422
  at `$0` cost.
  """

  alias Regents.Techtree.Factory.SkillsX402Promo
  alias Regents.Techtree.Projects.Package

  @max_intake_bytes 5_242_880
  @max_intake_base64 4 * div(@max_intake_bytes + 2, 3) + 64
  @max_inline_text_bytes 524_288
  @max_inline_tasks 100
  @max_inline_skills 25
  @allowed_harnesses ~w(harbor openenv verifiers)
  @allowed_agent_harnesses ~w(claude-code codex pi openclaw hermes nanobot cloak custom)
  @allowed_agent_packs ~w(quick_5 public_14 full_20)
  @allowed_autofa_modes ~w(screen classify discover)
  @allowed_autofa_harnesses ~w(harbor nemo_gym nemo_relay verifiers claude-code codex pi openclaw hermes cloak custom)
  @allowed_codebase_rl_tiers ~w(standard moe)
  @allowed_codebase_rl_exports ~w(peft_lora nvfp4_merged)
  @allowed_codebase_rl_models ~w(
    nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16
    Qwen/Qwen3-8B
    Qwen/Qwen3-14B
    Qwen/Qwen3-30B-A3B
    Qwen/Qwen4-35B-A3B
  )
  @max_inline_rollouts 500
  @sha256_pattern ~r/\A[0-9a-fA-F]{64}\z/

  # High-confidence live credential detectors run at $0 preflight so users
  # never accidentally submit real API keys, private keys, or wallet seed phrases.
  @secret_patterns [
    {"Anthropic API key", ~r/\bsk-ant-[A-Za-z0-9_-]{16,}\b/},
    {"OpenAI API key", ~r/\bsk-(?:proj|svcacct|live|test)-[A-Za-z0-9_-]{20,}\b/},
    {"Stripe secret key", ~r/\b(?:sk|rk)_live_[A-Za-z0-9]{16,}\b/},
    {"GitHub personal access token", ~r/\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b/},
    {"GitHub fine-grained token", ~r/\bgithub_pat_[A-Za-z0-9_]{24,}\b/},
    {"Google API key", ~r/\bAIza[0-9A-Za-z_-]{35}\b/},
    {"Slack token", ~r/\bxox[baprs]-[0-9A-Za-z-]{16,}\b/},
    {"AWS access key", ~r/\bAKIA[0-9A-Z]{16}\b/},
    {"PEM private key block", ~r/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/},
    {"raw EVM private key assignment",
     ~r/(?i)(?:private[_-]?key|wallet[_-]?key|signer[_-]?key)\s*[:=]\s*["']?(?:0x)?[0-9a-fA-F]{64}\b/},
    {"wallet seed phrase / mnemonic",
     ~r/(?i)(?:seed[_-]?phrase|mnemonic|recovery[_-]?phrase)\s*[:=]\s*["']?(?:[a-z]{3,12}\s+){11,23}[a-z]{3,12}\b/}
  ]

  @doc """
  Validates an Environment Uplift intake payload (either `material_archive_base64`
  or inline JSON `skill_md` / `repo_url` / `description_md` / `harbor_tasks`)
  and returns `{:ok, material_map}` or `{:error, code, message, hint}`.
  """
  @spec extract_environment_material(map()) ::
          {:ok, map()} | {:error, atom(), String.t(), String.t()}
  def extract_environment_material(params) when is_map(params) do
    case params["material_archive_base64"] do
      encoded when is_binary(encoded) and encoded != "" ->
        extract_environment_archive(encoded, params)

      _ ->
        build_inline_environment_archive(params)
    end
  end

  def extract_environment_material(_),
    do: {:error, :invalid_material, "Request body must be a JSON object.", "Send valid JSON."}

  @doc """
  Validates a Personal Agent Setup Judgment intake payload (either
  `material_archive_base64` or inline JSON with `instructions_md`/`soul_md`/
  `agents_md`/`rules_md`/`claude_md`/`skill_md`/`skills`/`tool_policy`/`mcp_servers`),
  blocks live secrets or private keys at `$0` cost, and packs a deterministic
  `.tar.gz` bundle under `agent-setup/`.
  """
  @spec extract_agent_bench_material(map()) ::
          {:ok, map()} | {:error, atom(), String.t(), String.t()}
  def extract_agent_bench_material(params) when is_map(params) do
    case params["material_archive_base64"] do
      encoded when is_binary(encoded) and encoded != "" ->
        extract_agent_bench_archive(encoded, params)

      _ ->
        build_inline_agent_bench_archive(params)
    end
  end

  def extract_agent_bench_material(_),
    do: {:error, :invalid_material, "Request body must be a JSON object.", "Send valid JSON."}

  @doc """
  Validates a Trace Failure Analysis (`trace-autofa-v1`) intake payload (either
  `material_archive_base64` or inline `traces_jsonl` / `rollouts` / `traces`),
  blocks live secrets at `$0` by default (or redacts them when `"scrub_secrets": true`),
  and packs a deterministic `.tar.gz` bundle under `trace-autofa/`.
  """
  @spec extract_trace_autofa_material(map()) ::
          {:ok, map()} | {:error, atom(), String.t(), String.t()}
  def extract_trace_autofa_material(params) when is_map(params) do
    case params["material_archive_base64"] do
      encoded when is_binary(encoded) and encoded != "" ->
        extract_trace_autofa_archive(encoded, params)

      _ ->
        build_inline_trace_autofa_archive(params)
    end
  end

  def extract_trace_autofa_material(_),
    do: {:error, :invalid_material, "Request body must be a JSON object.", "Send valid JSON."}

  @doc """
  Validates a Tier 1 Codebase RL (`codebase-rl-v1`) intake payload at `$0` cost:
  requires a valid HTTPS `repo_url` (public repo in v1; `github_installation_id` seam
  reserved for ephemeral private repo tokens), valid `model_tier` (`standard` | `moe`),
  supported Tier 1 `preferred_model`, explicit `compute_disclosure_accepted: true` for
  ephemeral Colab GPU execution, and zero leaked secrets.
  """
  @spec extract_codebase_rl_material(map()) ::
          {:ok, map()} | {:error, atom(), String.t(), String.t()}
  def extract_codebase_rl_material(params) when is_map(params) do
    raw_repo = params["repo_url"]

    with {:ok, repo_url} when is_binary(repo_url) and repo_url != "" <-
           validate_required_codebase_repo(raw_repo),
         {:ok, tier} <- validate_codebase_rl_tier(params["model_tier"]),
         {:ok, model} <- validate_codebase_rl_model(params["preferred_model"], tier),
         {:ok, export_fmt} <- validate_codebase_rl_export(params["export_format"]),
         :ok <- validate_compute_disclosure(params["compute_disclosure_accepted"]),
         {:ok, max_turns} <- validate_bounded_int(params["max_turns"], 24, 6, 40, "max_turns"),
         {:ok, eval_k} <-
           validate_bounded_int(params["eval_attempts_k"], 8, 2, 16, "eval_attempts_k"),
         :ok <- scan_codebase_rl_params_for_secrets(params) do
      branch = optional_trimmed_text(params["branch"]) || "main"
      install_id = optional_positive_int(params["github_installation_id"])
      warmstart? = params["include_agents_md_warmstart"] != false

      request_doc = %{
        "schema" => "techtree.codebase_rl.request.v1",
        "repo_url" => repo_url,
        "branch" => branch,
        "github_installation_id" => install_id,
        "model_tier" => tier,
        "preferred_model" => model,
        "export_format" => export_fmt,
        "max_turns" => max_turns,
        "eval_attempts_k" => eval_k,
        "include_agents_md_warmstart" => warmstart?,
        "compute_disclosure_accepted" => true
      }

      json_bytes = Jason.encode!(request_doc) <> "\n"
      bytes = pack_tgz([{"codebase-rl/request.json", json_bytes}])

      case Package.check_intake_archive(bytes, :codebase_rl) do
        {:ok, %{sha256: sha, size: size}} ->
          {:ok,
           %{
             bytes: bytes,
             sha256: sha,
             size: size,
             input_mode: "codebase_rl_json",
             env_mode: "codebase_rl:" <> tier,
             case_format: export_fmt,
             model_tier: tier,
             codebase_rl_model: model,
             export_format: export_fmt,
             repo_url: repo_url,
             cases: [],
             collateral_files: [],
             has_collateral_files?: false,
             paths: ["codebase-rl/request.json"]
           }}

        {:error, reason} ->
          {:error, :invalid_codebase_rl_archive, reason,
           "Provide a valid public HTTPS repo_url and Tier 1 model configuration."}
      end
    end
  end

  def extract_codebase_rl_material(_),
    do: {:error, :invalid_material, "Request body must be a JSON object.", "Send valid JSON."}

  defp validate_required_codebase_repo(raw) when is_binary(raw) do
    case SkillsX402Promo.validate_repo_url(raw) do
      {:ok, url} when is_binary(url) and url != "" ->
        {:ok, url}

      {:ok, _} ->
        {:error, :missing_repo_url, "repo_url is required for Codebase RL.",
         "Pass a public https:// Git repository URL."}

      {:error, code, msg, hint} ->
        {:error, code, msg, hint}
    end
  end

  defp validate_required_codebase_repo(_),
    do:
      {:error, :missing_repo_url, "repo_url is required for Codebase RL.",
       "Pass a public https:// Git repository URL."}

  defp validate_codebase_rl_tier(nil), do: {:ok, "standard"}
  defp validate_codebase_rl_tier(""), do: {:ok, "standard"}

  defp validate_codebase_rl_tier(raw) when is_binary(raw) do
    tier = raw |> String.trim() |> String.downcase()

    if tier in @allowed_codebase_rl_tiers,
      do: {:ok, tier},
      else:
        {:error, :invalid_model_tier, "model_tier must be \"standard\" or \"moe\".",
         "Choose \"standard\" (4B-14B) or \"moe\" (30B-35B MoE)."}
  end

  defp validate_codebase_rl_tier(_),
    do:
      {:error, :invalid_model_tier, "model_tier must be a string.",
       "Choose \"standard\" or \"moe\"."}

  defp validate_codebase_rl_model(nil, "moe"), do: {:ok, "Qwen/Qwen4-35B-A3B"}
  defp validate_codebase_rl_model("", "moe"), do: {:ok, "Qwen/Qwen4-35B-A3B"}

  defp validate_codebase_rl_model(nil, _tier),
    do: {:ok, "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16"}

  defp validate_codebase_rl_model("", _tier),
    do: {:ok, "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16"}

  defp validate_codebase_rl_model(raw, tier) when is_binary(raw) do
    trimmed = String.trim(raw)

    cond do
      trimmed not in @allowed_codebase_rl_models ->
        {:error, :unsupported_codebase_rl_model,
         "preferred_model #{inspect(trimmed)} is not in the Tier 1 Codebase RL catalog.",
         "Choose one of: #{Enum.join(@allowed_codebase_rl_models, ", ")}."}

      tier == "standard" and trimmed in ["Qwen/Qwen3-30B-A3B", "Qwen/Qwen4-35B-A3B"] ->
        {:error, :model_tier_mismatch, "30B-35B MoE models require model_tier: \"moe\".",
         "Set model_tier to \"moe\" or choose a 4B-14B standard model."}

      true ->
        {:ok, trimmed}
    end
  end

  defp validate_codebase_rl_model(_, _),
    do:
      {:error, :unsupported_codebase_rl_model, "preferred_model must be a string.",
       "Pass a supported Tier 1 model ID."}

  defp validate_codebase_rl_export(nil), do: {:ok, "peft_lora"}
  defp validate_codebase_rl_export(""), do: {:ok, "peft_lora"}

  defp validate_codebase_rl_export(raw) when is_binary(raw) do
    fmt = raw |> String.trim() |> String.downcase()

    if fmt in @allowed_codebase_rl_exports,
      do: {:ok, fmt},
      else:
        {:error, :invalid_export_format,
         "export_format must be \"peft_lora\" or \"nvfp4_merged\".",
         "Choose \"peft_lora\" (default) or \"nvfp4_merged\"."}
  end

  defp validate_codebase_rl_export(_),
    do:
      {:error, :invalid_export_format, "export_format must be a string.",
       "Choose \"peft_lora\" or \"nvfp4_merged\"."}

  defp validate_compute_disclosure(true), do: :ok
  defp validate_compute_disclosure("true"), do: :ok

  defp validate_compute_disclosure(_) do
    {:error, :compute_disclosure_required,
     "Tier 1 Codebase RL requires explicit compute_disclosure_accepted: true.",
     "Confirm ephemeral Colab GPU execution (zero persistent storage, wiped on completion) by setting compute_disclosure_accepted: true."}
  end

  defp validate_bounded_int(nil, default, _min, _max, _field), do: {:ok, default}

  defp validate_bounded_int(val, _default, min_v, max_v, _field)
       when is_integer(val) and val >= min_v and val <= max_v,
       do: {:ok, val}

  defp validate_bounded_int(_val, _default, min_v, max_v, field) do
    {:error, :invalid_field, "#{field} must be an integer between #{min_v} and #{max_v}.",
     "Pass an integer between #{min_v} and #{max_v} or omit #{field}."}
  end

  defp optional_positive_int(v) when is_integer(v) and v > 0, do: v
  defp optional_positive_int(_), do: nil

  defp scan_codebase_rl_params_for_secrets(params) do
    blob =
      [
        params["repo_url"],
        params["branch"],
        params["title"],
        params["success"],
        params["statement"]
      ]
      |> Enum.filter(&is_binary/1)
      |> Enum.join("\n")

    case scan_for_secrets(blob) do
      :ok ->
        :ok

      {:secret, label} ->
        {:error, :secret_detected, "Blocked before payment: detected #{label} in request fields.",
         "Remove credentials and use a public HTTPS repo_url or github_installation_id."}
    end
  end

  @doc "Redacts known live secret patterns from UTF-8 text and returns `{redacted, count}`."
  @spec redact_secrets(String.t()) :: {String.t(), non_neg_integer()}
  def redact_secrets(text) when is_binary(text) do
    Enum.reduce(@secret_patterns, {text, 0}, fn {label, regex}, {acc, count} ->
      matches = Regex.scan(regex, acc) |> length()

      if matches > 0 do
        tag = label |> String.upcase() |> String.replace(~r/[^A-Z0-9]+/, "_")
        {Regex.replace(regex, acc, "[REDACTED_#{tag}]"), count + matches}
      else
        {acc, count}
      end
    end)
  end

  def redact_secrets(_), do: {"", 0}

  @doc "Scans UTF-8 text for live credentials, private keys, or seed phrases."
  @spec scan_for_secrets(String.t()) :: :ok | {:secret, String.t()}
  def scan_for_secrets(text) when is_binary(text) do
    Enum.find_value(@secret_patterns, :ok, fn {label, regex} ->
      if Regex.match?(regex, text), do: {:secret, label}, else: nil
    end)
  end

  def scan_for_secrets(_), do: :ok

  @doc "Packs a deterministic sorted list of `{path, binary}` entries into a `.tar.gz` binary."
  @spec pack_tgz([{String.t(), binary()}]) :: binary()
  def pack_tgz(entries) when is_list(entries) do
    entries
    |> Enum.sort_by(&elem(&1, 0))
    |> make_raw_tar()
    |> :zlib.gzip()
  end

  # --- Trace AutoFA archive & inline paths ---

  defp extract_trace_autofa_archive(encoded, params)
       when byte_size(encoded) <= @max_intake_base64 do
    scrub? = params["scrub_secrets"] in [true, "true", "1"]

    with {:ok, bytes} <- decode_base64(encoded),
         :ok <- verify_size(bytes),
         :ok <- verify_declared_sha(bytes, params["material_sha256"]),
         {:ok, mode} <- validate_autofa_mode(params["mode"]),
         {:ok, harness} <- validate_autofa_harness(params["harness"]),
         {:ok, %{sha256: sha, size: size}} <- check_trace_autofa_archive(bytes),
         {:ok, final_bytes, final_sha, final_size, redacted_count} <-
           process_autofa_archive_secrets(bytes, sha, size, scrub?) do
      {:ok,
       %{
         bytes: final_bytes,
         sha256: final_sha,
         size: final_size,
         input_mode: "archive",
         env_mode: "trace_autofa:" <> mode,
         case_format: harness,
         autofa_mode: mode,
         autofa_harness: harness,
         benchmark: optional_trimmed_text(params["benchmark"]) || "custom",
         scrub_secrets: scrub?,
         redacted_secret_count: redacted_count,
         repo_url: nil,
         cases: [],
         collateral_files: [],
         has_collateral_files?: false,
         paths: []
       }}
    end
  end

  defp extract_trace_autofa_archive(_encoded, _params) do
    {:error, :archive_too_large, "Encoded material archive exceeds the 5 MiB limit.",
     "Keep the compressed .tar.gz archive at or below 5 MiB."}
  end

  defp build_inline_trace_autofa_archive(params) do
    scrub? = params["scrub_secrets"] in [true, "true", "1"]
    benchmark = optional_trimmed_text(params["benchmark"]) || "custom"

    model_under_test =
      optional_trimmed_text(params["model_under_test"] || params["preferred_model"])

    with {:ok, mode} <- validate_autofa_mode(params["mode"]),
         {:ok, harness} <- validate_autofa_harness(params["harness"]),
         {:ok, raw_jsonl, trace_count} <- collect_inline_autofa_traces(params),
         :ok <- check_utf8(raw_jsonl, "traces"),
         :ok <- check_text_size(raw_jsonl, "traces"),
         {:ok, clean_jsonl, redacted_count} <-
           handle_autofa_text_secrets(raw_jsonl, "traces", scrub?),
         request_json =
           Jason.encode!(%{
             "schema" => "techtree.trace-autofa-request.v1",
             "mode" => mode,
             "harness" => harness,
             "benchmark" => benchmark,
             "model_under_test" => model_under_test || SkillsX402Promo.default_model_id(),
             "scrub_secrets" => scrub?,
             "redacted_secret_count" => redacted_count,
             "rollout_count" => trace_count
           }),
         :ok <- reject_secrets_in_text(request_json, "request"),
         entries = [
           {"trace-autofa/request.json", request_json},
           {"trace-autofa/traces.jsonl", clean_jsonl}
         ],
         bytes = pack_tgz(entries),
         :ok <- verify_size(bytes),
         :ok <- verify_declared_sha(bytes, params["material_sha256"]),
         {:ok, %{sha256: sha, size: size}} <- check_trace_autofa_archive(bytes) do
      {:ok,
       %{
         bytes: bytes,
         sha256: sha,
         size: size,
         input_mode: "inline_json",
         env_mode: "trace_autofa:" <> mode,
         case_format: harness,
         autofa_mode: mode,
         autofa_harness: harness,
         benchmark: benchmark,
         trace_count: trace_count,
         scrub_secrets: scrub?,
         redacted_secret_count: redacted_count,
         repo_url: nil,
         cases: [],
         collateral_files: [],
         has_collateral_files?: false,
         paths: Enum.map(entries, &elem(&1, 0))
       }}
    end
  end

  defp validate_autofa_mode(nil), do: {:ok, "classify"}
  defp validate_autofa_mode(""), do: {:ok, "classify"}

  defp validate_autofa_mode(raw) when is_binary(raw) do
    norm = raw |> String.trim() |> String.downcase()

    if norm in @allowed_autofa_modes do
      {:ok, norm}
    else
      {:error, :invalid_mode,
       "Unsupported diagnosis mode #{inspect(raw)}; allowed: #{Enum.join(@allowed_autofa_modes, ", ")}.",
       "Pass mode as screen, classify (default, $1.00), or discover ($5.00)."}
    end
  end

  defp validate_autofa_mode(_) do
    {:error, :invalid_mode, "mode must be a string.",
     "Pass mode as screen, classify (default, $1.00), or discover ($5.00)."}
  end

  defp validate_autofa_harness(nil), do: {:ok, "custom"}
  defp validate_autofa_harness(""), do: {:ok, "custom"}

  defp validate_autofa_harness(raw) when is_binary(raw) do
    norm = raw |> String.trim() |> String.downcase()

    if norm in @allowed_autofa_harnesses do
      {:ok, norm}
    else
      {:error, :invalid_harness,
       "Unsupported trace harness #{inspect(raw)}; allowed: #{Enum.join(@allowed_autofa_harnesses, ", ")}.",
       "Pass harness as harbor, nemo_gym, nemo_relay, verifiers, claude-code, codex, pi, openclaw, hermes, cloak, or custom."}
    end
  end

  defp validate_autofa_harness(_) do
    {:error, :invalid_harness, "harness must be a string.",
     "Pass harness as one of: #{Enum.join(@allowed_autofa_harnesses, ", ")}."}
  end

  defp collect_inline_autofa_traces(params) do
    cond do
      non_empty_string?(params["traces_jsonl"]) ->
        parse_autofa_jsonl_string(params["traces_jsonl"])

      non_empty_list?(params["rollouts"]) ->
        encode_autofa_rollout_list(params["rollouts"])

      non_empty_list?(params["traces"]) ->
        encode_autofa_rollout_list(params["traces"])

      non_empty_string?(params["traces"]) ->
        parse_autofa_jsonl_string(params["traces"])

      true ->
        {:error, :missing_traces,
         "Trace Failure Analysis requires material_archive_base64 OR inline traces_jsonl, rollouts, or traces.",
         "Submit a <= 5 MiB .tar.gz of Harbor / NeMo Gym / nemo-relay / Verifiers traces, or inline rollouts / traces_jsonl."}
    end
  end

  defp non_empty_string?(val), do: is_binary(val) and String.trim(val) != ""
  defp non_empty_list?(val), do: is_list(val) and val != []

  defp parse_autofa_jsonl_string(raw) do
    raw
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> validate_autofa_jsonl_lines()
  end

  defp validate_autofa_jsonl_lines([]),
    do:
      {:error, :missing_traces, "traces_jsonl contained no rollout entries.",
       "Provide at least one JSON rollout line."}

  defp validate_autofa_jsonl_lines(lines) when length(lines) > @max_inline_rollouts do
    {:error, :too_many_rollouts,
     "At most #{@max_inline_rollouts} inline rollouts may be submitted.",
     "Upload a <= 5 MiB .tar.gz archive via material_archive_base64 for larger runs."}
  end

  defp validate_autofa_jsonl_lines(lines) do
    lines
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {line, idx}, {:ok, acc} ->
      case Jason.decode(line) do
        {:ok, %{} = obj} ->
          {:cont, {:ok, [Jason.encode!(obj) | acc]}}

        _ ->
          {:halt,
           {:error, :invalid_traces, "traces_jsonl line #{idx} must be a valid JSON object.",
            "Ensure every line in traces_jsonl is a valid JSON object."}}
      end
    end)
    |> case do
      {:ok, encoded} ->
        {:ok, encoded |> Enum.reverse() |> Enum.join("\n") |> Kernel.<>("\n"), length(lines)}

      err ->
        err
    end
  end

  defp encode_autofa_rollout_list(list) when length(list) > @max_inline_rollouts do
    {:error, :too_many_rollouts,
     "At most #{@max_inline_rollouts} inline rollouts may be submitted.",
     "Upload a <= 5 MiB .tar.gz archive via material_archive_base64 for larger runs."}
  end

  defp encode_autofa_rollout_list(list) do
    list
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn
      {%{} = item, _idx}, {:ok, acc} ->
        {:cont, {:ok, [Jason.encode!(item) | acc]}}

      {_, idx}, _acc ->
        {:halt,
         {:error, :invalid_traces, "rollouts[#{idx - 1}] must be a JSON object.",
          "Provide an array of rollout trace objects."}}
    end)
    |> case do
      {:ok, encoded} ->
        {:ok, encoded |> Enum.reverse() |> Enum.join("\n") |> Kernel.<>("\n"), length(list)}

      err ->
        err
    end
  end

  defp handle_autofa_text_secrets(text, _field, true) do
    {redacted, count} = redact_secrets(text)
    {:ok, redacted, count}
  end

  defp handle_autofa_text_secrets(text, field, false) do
    case reject_secrets_in_text(text, field) do
      :ok -> {:ok, text, 0}
      err -> err
    end
  end

  defp process_autofa_archive_secrets(gz_bytes, sha, size, false) do
    case scan_archive_for_secrets(gz_bytes) do
      :ok -> {:ok, gz_bytes, sha, size, 0}
      err -> err
    end
  end

  defp process_autofa_archive_secrets(gz_bytes, sha, size, true) do
    case Package.extract_files(gz_bytes,
           max_bytes: Package.max_intake_bytes(),
           max_unpacked: 26_214_400
         ) do
      {:ok, files} ->
        rebuild_redacted_autofa_archive(Map.to_list(files), gz_bytes, sha, size)

      {:error, _reason} ->
        {:error, :invalid_trace_autofa_archive, "Material archive is not a valid .tar.gz file.",
         "Upload a valid <= 5 MiB .tar.gz archive containing rollout trace files."}
    end
  end

  defp rebuild_redacted_autofa_archive(entries, gz_bytes, sha, size) do
    {rebuilt, total_redacted} = Enum.map_reduce(entries, 0, &redact_tar_entry/2)

    if total_redacted == 0 do
      {:ok, gz_bytes, sha, size, 0}
    else
      packed = pack_tgz(rebuilt)
      {:ok, packed, Package.sha256(packed), byte_size(packed), total_redacted}
    end
  end

  defp redact_tar_entry({path_chars, content}, acc) when is_binary(content) do
    path = to_string(path_chars)

    if String.valid?(content) do
      {clean, count} = redact_secrets(content)
      {{path, clean}, acc + count}
    else
      {{path, content}, acc}
    end
  end

  defp redact_tar_entry({path_chars, content}, acc), do: {{to_string(path_chars), content}, acc}

  defp check_trace_autofa_archive(bytes) do
    case Package.check_intake_archive(bytes, :trace_autofa) do
      {:ok, info} ->
        {:ok, info}

      {:error, reason} ->
        {:error, :invalid_trace_autofa_archive, reason,
         "Upload a valid <= 5 MiB .tar.gz containing rollout traces (no symlinks, submodules, Git LFS pointers, or live secrets)."}
    end
  end

  # --- Personal Agent Bench archive & inline paths ---

  defp extract_agent_bench_archive(encoded, params)
       when byte_size(encoded) <= @max_intake_base64 do
    with {:ok, bytes} <- decode_base64(encoded),
         :ok <- verify_size(bytes),
         :ok <- verify_declared_sha(bytes, params["material_sha256"]),
         {:ok, harness} <- validate_agent_harness(params["harness"]),
         {:ok, pack} <- validate_agent_pack(params["pack"]),
         {:ok, %{sha256: sha, size: size}} <- check_agent_bench_archive(bytes),
         :ok <- scan_archive_for_secrets(bytes) do
      {:ok,
       %{
         bytes: bytes,
         sha256: sha,
         size: size,
         input_mode: "archive",
         env_mode: "agent_bench:" <> pack,
         case_format: harness,
         agent_harness: harness,
         agent_pack: pack,
         repo_url: nil,
         cases: [],
         collateral_files: [],
         has_collateral_files?: false,
         paths: []
       }}
    end
  end

  defp extract_agent_bench_archive(_encoded, _params) do
    {:error, :archive_too_large, "Encoded material archive exceeds the 5 MiB limit.",
     "Keep the compressed .tar.gz archive at or below 5 MiB."}
  end

  defp build_inline_agent_bench_archive(params) do
    doc_fields = [
      {"instructions_md", "agent-setup/INSTRUCTIONS.md"},
      {"soul_md", "agent-setup/SOUL.md"},
      {"agents_md", "agent-setup/AGENTS.md"},
      {"rules_md", "agent-setup/RULES.md"},
      {"claude_md", "agent-setup/CLAUDE.md"},
      {"skill_md", "agent-setup/SKILL.md"}
    ]

    with {:ok, harness} <- validate_agent_harness(params["harness"]),
         {:ok, pack} <- validate_agent_pack(params["pack"]),
         {:ok, doc_entries} <- collect_agent_doc_entries(params, doc_fields),
         {:ok, skill_entries} <- validate_agent_skills(params["skills"]),
         {:ok, policy_entry} <- validate_tool_policy(params["tool_policy"]),
         {:ok, mcp_servers} <- validate_mcp_servers(params["mcp_servers"]),
         :ok <- require_agent_setup_source(doc_entries, skill_entries, policy_entry, mcp_servers),
         setup_req =
           Jason.encode!(%{
             "schema" => "techtree.personal-agent-bench-request.v1",
             "benchmark" => "personal-agent-bench",
             "harness" => harness,
             "pack" => pack,
             "preferred_model" => params["preferred_model"] || SkillsX402Promo.default_model_id(),
             "mcp_servers" => mcp_servers,
             "has_tool_policy" => policy_entry != []
           }),
         :ok <- reject_secrets_in_text(setup_req, "request"),
         entries =
           [{"agent-setup/setup_request.json", setup_req}] ++
             doc_entries ++ skill_entries ++ policy_entry,
         bytes = pack_tgz(entries),
         :ok <- verify_size(bytes),
         :ok <- verify_declared_sha(bytes, params["material_sha256"]),
         {:ok, %{sha256: sha, size: size}} <- check_agent_bench_archive(bytes) do
      {:ok,
       %{
         bytes: bytes,
         sha256: sha,
         size: size,
         input_mode: "inline_json",
         env_mode: "agent_bench:" <> pack,
         case_format: harness,
         agent_harness: harness,
         agent_pack: pack,
         repo_url: nil,
         cases: [],
         collateral_files: [],
         has_collateral_files?: false,
         paths: Enum.map(entries, &elem(&1, 0))
       }}
    end
  end

  defp validate_agent_harness(nil), do: {:ok, "claude-code"}
  defp validate_agent_harness(""), do: {:ok, "claude-code"}

  defp validate_agent_harness(raw) when is_binary(raw) do
    norm = raw |> String.trim() |> String.downcase()

    if norm in @allowed_agent_harnesses do
      {:ok, norm}
    else
      {:error, :invalid_harness,
       "Unsupported harness #{inspect(raw)}; allowed: #{Enum.join(@allowed_agent_harnesses, ", ")}.",
       "Pass harness as one of: #{Enum.join(@allowed_agent_harnesses, ", ")}."}
    end
  end

  defp validate_agent_harness(_) do
    {:error, :invalid_harness, "harness must be a string.",
     "Pass harness as one of: #{Enum.join(@allowed_agent_harnesses, ", ")}."}
  end

  defp validate_agent_pack(nil), do: {:ok, "quick_5"}
  defp validate_agent_pack(""), do: {:ok, "quick_5"}

  defp validate_agent_pack(raw) when is_binary(raw) do
    norm = raw |> String.trim() |> String.downcase()

    if norm in @allowed_agent_packs do
      {:ok, norm}
    else
      {:error, :invalid_pack,
       "Unsupported benchmark pack #{inspect(raw)}; allowed: #{Enum.join(@allowed_agent_packs, ", ")}.",
       "Pass pack as quick_5 (default), public_14, or full_20."}
    end
  end

  defp validate_agent_pack(_) do
    {:error, :invalid_pack, "pack must be a string.",
     "Pass pack as quick_5 (default), public_14, or full_20."}
  end

  defp collect_agent_doc_entries(params, fields) do
    Enum.reduce_while(fields, {:ok, []}, fn {param_key, archive_path}, {:ok, acc} ->
      collect_single_agent_doc(params[param_key], param_key, archive_path, acc)
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      err -> err
    end
  end

  defp collect_single_agent_doc(raw, param_key, archive_path, acc) do
    case optional_trimmed_text(raw) do
      nil -> {:cont, {:ok, acc}}
      text -> validate_agent_doc_entry(text, param_key, archive_path, acc)
    end
  end

  defp validate_agent_doc_entry(text, param_key, archive_path, acc) do
    with :ok <- check_utf8(text, param_key),
         :ok <- check_text_size(text, param_key),
         :ok <- reject_secrets_in_text(text, param_key) do
      {:cont, {:ok, [{archive_path, text} | acc]}}
    else
      err -> {:halt, err}
    end
  end

  defp validate_agent_skills(nil), do: {:ok, []}
  defp validate_agent_skills([]), do: {:ok, []}

  defp validate_agent_skills(skills) when is_list(skills) do
    if Enum.count_until(skills, @max_inline_skills + 1) <= @max_inline_skills do
      reduce_agent_skills(skills)
    else
      invalid_agent_skills_error()
    end
  end

  defp validate_agent_skills(skills)
       when is_map(skills) and map_size(skills) <= @max_inline_skills do
    skills
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {name, content} -> %{"name" => name, "content" => content} end)
    |> reduce_agent_skills()
  end

  defp validate_agent_skills(_), do: invalid_agent_skills_error()

  defp reduce_agent_skills(skills) do
    skills
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {item, idx}, {:ok, acc} ->
      case normalize_agent_skill(item, idx) do
        {:ok, entry} -> {:cont, {:ok, [entry | acc]}}
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      err -> err
    end
  end

  defp invalid_agent_skills_error do
    {:error, :invalid_skills,
     "skills must be an array of {name, content} objects or a {name: content} map (up to #{@max_inline_skills} skills).",
     "Provide up to #{@max_inline_skills} UTF-8 skill markdown files or upload material_archive_base64."}
  end

  defp normalize_agent_skill(%{"name" => name, "content" => content}, idx)
       when is_binary(name) and is_binary(content) do
    safe_name = sanitize_task_id(name)

    with true <- safe_name != "" and not Package.disallowed_intake_part?(safe_name),
         true <- String.trim(content) != "",
         :ok <- check_utf8(content, "skills[#{idx - 1}]"),
         :ok <- check_text_size(content, "skills[#{idx - 1}]"),
         :ok <- reject_secrets_in_text(content, "skills[#{idx - 1}]") do
      {:ok, {"agent-setup/skills/#{safe_name}.md", content}}
    else
      false ->
        {:error, :invalid_skills,
         "skills[#{idx - 1}] must have a valid name and non-empty markdown content.",
         "Use alphanumeric/hyphen skill names and non-empty UTF-8 markdown content."}

      err ->
        err
    end
  end

  defp normalize_agent_skill(_, idx) do
    {:error, :invalid_skills,
     "skills[#{idx - 1}] must be an object with string name and content fields.",
     "Pass skills as [{\"name\": \"payments\", \"content\": \"...\"}]."}
  end

  defp validate_tool_policy(nil), do: {:ok, []}
  defp validate_tool_policy(""), do: {:ok, []}

  defp validate_tool_policy(policy) when is_map(policy) do
    encoded = Jason.encode!(policy)

    with :ok <- check_text_size(encoded, "tool_policy"),
         :ok <- reject_secrets_in_text(encoded, "tool_policy") do
      {:ok, [{"agent-setup/tool_policy.json", encoded}]}
    end
  end

  defp validate_tool_policy(policy) when is_binary(policy) do
    with :ok <- check_utf8(policy, "tool_policy"),
         :ok <- check_text_size(policy, "tool_policy"),
         :ok <- reject_secrets_in_text(policy, "tool_policy") do
      {:ok, [{"agent-setup/tool_policy.md", policy}]}
    end
  end

  defp validate_tool_policy(_) do
    {:error, :invalid_tool_policy, "tool_policy must be a JSON object or UTF-8 string.",
     "Describe your tool allowlists and approval rules as a JSON object or markdown text."}
  end

  defp validate_mcp_servers(nil), do: {:ok, []}
  defp validate_mcp_servers([]), do: {:ok, []}

  defp validate_mcp_servers(servers) when is_list(servers) do
    if Enum.count_until(servers, 51) <= 50 do
      check_mcp_servers_secrets(servers)
    else
      invalid_mcp_servers_error()
    end
  end

  defp validate_mcp_servers(servers) when is_map(servers) and map_size(servers) <= 50 do
    check_mcp_servers_secrets(servers)
  end

  defp validate_mcp_servers(_), do: invalid_mcp_servers_error()

  defp check_mcp_servers_secrets(servers) do
    with :ok <- reject_secrets_in_text(Jason.encode!(servers), "mcp_servers") do
      {:ok, servers}
    end
  end

  defp invalid_mcp_servers_error do
    {:error, :invalid_mcp_servers,
     "mcp_servers must be a JSON list or object (up to 50 entries).",
     "Pass mcp_servers as an array of server names/configs or omit it."}
  end

  defp require_agent_setup_source([], [], [], []) do
    {:error, :missing_agent_setup,
     "Personal Agent Setup Judgment requires material_archive_base64 OR at least one of instructions_md, soul_md, agents_md, rules_md, claude_md, skill_md, skills, tool_policy, or mcp_servers.",
     "Paste your agent's SOUL.md / AGENTS.md / CLAUDE.md / RULES.md / SKILL.md / tool_policy (with all real secrets removed) or upload a <= 5 MiB .tar.gz archive."}
  end

  defp require_agent_setup_source(_, _, _, _), do: :ok

  defp check_utf8(text, field) do
    if String.valid?(text),
      do: :ok,
      else: {:error, :invalid_material, "#{field} must be valid UTF-8 text.", "Send valid UTF-8."}
  end

  defp reject_secrets_in_text(text, field) do
    case scan_for_secrets(text) do
      :ok ->
        :ok

      {:secret, label} ->
        {:error, :secret_material_detected,
         "Blocked before payment: #{field} appears to contain a live #{label}.",
         "Remove or redact all real API keys, private keys, and wallet seed phrases before submitting your agent setup."}
    end
  end

  defp scan_archive_for_secrets(gz_bytes) do
    case Package.extract_files(gz_bytes,
           max_bytes: Package.max_intake_bytes(),
           max_unpacked: 26_214_400
         ) do
      {:ok, files} ->
        Enum.reduce_while(files, :ok, &scan_tar_entry/2)

      {:error, _reason} ->
        {:error, :invalid_agent_bench_archive, "Material archive is not a valid .tar.gz file.",
         "Upload a valid <= 5 MiB .tar.gz archive containing your agent setup files."}
    end
  end

  defp scan_tar_entry({path_chars, content}, :ok) when is_binary(content) do
    if String.valid?(content) do
      case reject_secrets_in_text(content, to_string(path_chars)) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    else
      {:cont, :ok}
    end
  end

  defp scan_tar_entry(_entry, :ok), do: {:cont, :ok}

  defp check_agent_bench_archive(bytes) do
    case Package.check_intake_archive(bytes, :agent_bench) do
      {:ok, info} ->
        {:ok, info}

      {:error, reason} ->
        {:error, :invalid_agent_bench_archive, reason,
         "Upload a valid <= 5 MiB .tar.gz with UTF-8 agent setup files (no symlinks, submodules, Git LFS pointers, or secrets)."}
    end
  end

  # --- Environment archive path ---

  defp extract_environment_archive(encoded, params)
       when byte_size(encoded) <= @max_intake_base64 do
    with {:ok, bytes} <- decode_base64(encoded),
         :ok <- verify_size(bytes),
         :ok <- verify_declared_sha(bytes, params["material_sha256"]),
         {:ok, %{sha256: sha, size: size}} <- check_env_archive(bytes),
         {:ok, repo_url} <- validate_optional_repo(params["repo_url"]),
         {:ok, harness} <- validate_target_harness(params["target_harness"]) do
      {:ok,
       %{
         bytes: bytes,
         sha256: sha,
         size: size,
         input_mode: "archive",
         env_mode: if(is_binary(repo_url), do: "repo2rlenv", else: "environment_bundle"),
         case_format: harness,
         repo_url: repo_url,
         target_harness: harness,
         cases: [],
         collateral_files: [],
         has_collateral_files?: false,
         paths: []
       }}
    end
  end

  defp extract_environment_archive(_encoded, _params) do
    {:error, :archive_too_large, "Encoded material archive exceeds the 5 MiB limit.",
     "Keep the compressed .tar.gz archive at or below 5 MiB."}
  end

  defp build_inline_environment_archive(params) do
    skill_md = optional_trimmed_text(params["skill_md"])
    description_md = optional_trimmed_text(params["description_md"])
    raw_repo = params["repo_url"]
    raw_tasks = params["harbor_tasks"] || params["tasks"]

    with {:ok, repo_url} <- validate_optional_repo(raw_repo),
         {:ok, harness} <- validate_target_harness(params["target_harness"]),
         :ok <- validate_nop_reward(params["expected_nop_reward"]),
         {:ok, task_entries} <- validate_inline_tasks(raw_tasks),
         :ok <- require_env_source(skill_md, description_md, repo_url, task_entries),
         :ok <- check_text_size(skill_md, "skill_md"),
         :ok <- check_text_size(description_md, "description_md"),
         {:ok, env_req_json} <-
           encode_env_request(params, repo_url, harness, length(task_entries)) do
      entries =
        [{"env-pack/env_request.json", env_req_json}]
        |> maybe_add_entry("env-pack/SKILL.md", skill_md)
        |> maybe_add_entry("env-pack/description.md", description_md)
        |> Kernel.++(task_entries)

      bytes = pack_tgz(entries)

      with :ok <- verify_size(bytes),
           :ok <- verify_declared_sha(bytes, params["material_sha256"]),
           {:ok, %{sha256: sha, size: size}} <- check_env_archive(bytes) do
        {:ok,
         %{
           bytes: bytes,
           sha256: sha,
           size: size,
           input_mode: "inline_json",
           env_mode: if(is_binary(repo_url), do: "repo2rlenv", else: "synthesized_env"),
           case_format: harness,
           repo_url: repo_url,
           target_harness: harness,
           skill_md: skill_md || "",
           cases: [],
           collateral_files: [],
           has_collateral_files?: false,
           paths: Enum.map(entries, &elem(&1, 0))
         }}
      end
    end
  end

  defp require_env_source(nil, nil, nil, []) do
    {:error, :missing_environment_source,
     "Environment Uplift requires material_archive_base64 OR inline skill_md, repo_url, description_md, or harbor_tasks.",
     "Provide a .tar.gz environment archive or inline JSON with skill_md/repo_url/description_md/harbor_tasks."}
  end

  defp require_env_source(_skill, _desc, _repo, _tasks), do: :ok

  defp validate_optional_repo(nil), do: {:ok, nil}
  defp validate_optional_repo(""), do: {:ok, nil}

  defp validate_optional_repo(raw), do: SkillsX402Promo.validate_repo_url(raw)

  defp validate_target_harness(nil), do: {:ok, "harbor"}
  defp validate_target_harness(""), do: {:ok, "harbor"}

  defp validate_target_harness(raw) when is_binary(raw) do
    norm = raw |> String.trim() |> String.downcase()

    if norm in @allowed_harnesses do
      {:ok, norm}
    else
      {:error, :invalid_target_harness,
       "Unsupported target_harness #{inspect(raw)}; allowed: #{Enum.join(@allowed_harnesses, ", ")}.",
       "Pass target_harness as harbor, openenv, or verifiers."}
    end
  end

  defp validate_target_harness(_) do
    {:error, :invalid_target_harness, "target_harness must be a string.",
     "Pass target_harness as harbor, openenv, or verifiers."}
  end

  defp validate_nop_reward(nil), do: :ok
  defp validate_nop_reward(v) when is_number(v) and v == 0, do: :ok

  defp validate_nop_reward(_) do
    {:error, :invalid_nop_reward, "expected_nop_reward must be 0.0 (soundness gate requirement).",
     "Omit expected_nop_reward or set it to 0.0 so nop baseline verification enforces zero reward."}
  end

  defp validate_inline_tasks(nil), do: {:ok, []}
  defp validate_inline_tasks([]), do: {:ok, []}

  defp validate_inline_tasks(tasks) when is_list(tasks) and length(tasks) <= @max_inline_tasks do
    tasks
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {task, idx}, {:ok, acc} ->
      case build_task_entry(task, idx) do
        {:ok, entry} -> {:cont, {:ok, [entry | acc]}}
        {:error, _, _, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      err -> err
    end
  end

  defp validate_inline_tasks(tasks) when is_list(tasks) do
    {:error, :too_many_tasks, "At most #{@max_inline_tasks} inline tasks may be submitted.",
     "Reduce harbor_tasks to <= #{@max_inline_tasks} entries or upload a .tar.gz archive."}
  end

  defp validate_inline_tasks(_) do
    {:error, :invalid_harbor_tasks, "harbor_tasks must be a JSON array of task objects.",
     "Provide an array of {id, prompt, checks/oracle_spec} objects."}
  end

  defp build_task_entry(%{"prompt" => prompt} = task, idx)
       when is_binary(prompt) and byte_size(prompt) > 0 do
    raw_id =
      case task["id"] do
        id when is_binary(id) and id != "" -> id
        _ -> "task-#{String.pad_leading(Integer.to_string(idx), 3, "0")}"
      end

    safe_id = sanitize_task_id(raw_id)

    if safe_id == "" or Package.disallowed_intake_part?(safe_id) do
      {:error, :invalid_task_id, "Task id #{inspect(raw_id)} contains disallowed characters.",
       "Use lowercase letters, digits, hyphens, or underscores for task IDs."}
    else
      {:ok, {"env-pack/tasks/#{safe_id}/task.json", Jason.encode!(task)}}
    end
  end

  defp build_task_entry(_, idx) do
    {:error, :invalid_harbor_tasks, "Task ##{idx} must be a JSON object with a non-empty prompt.",
     "Include a non-empty prompt string in every harbor_tasks entry."}
  end

  defp sanitize_task_id(raw) do
    raw
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9_-]/, "-")
    |> String.trim("-")
    |> String.slice(0, 64)
  end

  defp encode_env_request(params, repo_url, harness, task_count) do
    payload = %{
      "lane" => "environments",
      "target_harness" => harness,
      "repo_url" => repo_url,
      "wanted_tasks" => normalize_wanted_tasks(params["wanted_tasks"], task_count),
      "sound_bar" => %{"oracle" => 1.0, "nop" => 0.0},
      "oracle_spec" => params["oracle_spec"],
      "baseline_mode" => params["baseline_mode"] || "nop_and_oracle"
    }

    {:ok, Jason.encode!(payload)}
  end

  defp normalize_wanted_tasks(n, _count) when is_integer(n) and n in 1..100, do: n
  defp normalize_wanted_tasks(_, count) when count > 0, do: count
  defp normalize_wanted_tasks(_, _), do: 10

  defp check_text_size(nil, _field), do: :ok

  defp check_text_size(text, field) when byte_size(text) > @max_inline_text_bytes do
    {:error, :input_too_large, "#{field} exceeds the 512 KiB inline text limit.",
     "Trim #{field} or upload a .tar.gz archive via material_archive_base64."}
  end

  defp check_text_size(_text, _field), do: :ok

  defp optional_trimmed_text(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: val
  end

  defp optional_trimmed_text(_), do: nil

  defp maybe_add_entry(entries, _path, nil), do: entries
  defp maybe_add_entry(entries, path, content), do: entries ++ [{path, content}]

  defp decode_base64(encoded) do
    case Base.decode64(encoded, ignore: :whitespace) do
      {:ok, bytes} ->
        {:ok, bytes}

      :error ->
        {:error, :invalid_base64, "material_archive_base64 is not valid base64.",
         "Base64-encode the raw .tar.gz bytes."}
    end
  end

  defp verify_size(bytes) when byte_size(bytes) in 1..@max_intake_bytes, do: :ok

  defp verify_size(_) do
    {:error, :archive_too_large, "Material archive must be between 1 byte and 5 MiB.",
     "Keep the compressed .tar.gz archive at or below 5 MiB."}
  end

  defp verify_declared_sha(_bytes, nil), do: :ok
  defp verify_declared_sha(_bytes, ""), do: :ok

  defp verify_declared_sha(bytes, declared) when is_binary(declared) do
    trimmed = String.downcase(String.trim(declared))

    if Regex.match?(@sha256_pattern, trimmed) and Package.sha256(bytes) == trimmed do
      :ok
    else
      {:error, :digest_mismatch, "material_sha256 does not match the decoded archive.",
       "Recompute SHA-256 over the raw .tar.gz bytes."}
    end
  end

  defp verify_declared_sha(_, _) do
    {:error, :digest_mismatch, "material_sha256 must be a 64-character lowercase hex digest.",
     "Provide a valid SHA-256 hex digest or omit material_sha256."}
  end

  defp check_env_archive(bytes) do
    case Package.check_intake_archive(bytes, :environments) do
      {:ok, info} ->
        {:ok, info}

      {:error, reason} ->
        {:error, :invalid_environment_archive, reason,
         "Upload a valid <= 5 MiB .tar.gz without symlinks, submodules, Git LFS pointers, or secrets."}
    end
  end

  # Deterministic POSIX USTAR tar builder (matches SkillsX402Controller).
  defp make_raw_tar(entries) do
    blocks =
      Enum.map(entries, fn {name, content} ->
        make_header(name, ?0, byte_size(content)) <> pad_block(content)
      end)

    IO.iodata_to_binary([blocks, :binary.copy(<<0>>, 1024)])
  end

  defp make_header(name, typeflag, size) do
    name_bin = pad_right(String.slice(name, 0, 100), 100)
    mode = "0000644\0"
    uid = "0000000\0"
    gid = "0000000\0"
    size_oct = (size |> Integer.to_string(8) |> String.pad_leading(11, "0")) <> "\0"
    mtime = "00000000000\0"
    chksum_placeholder = "        "
    linkname = :binary.copy(<<0>>, 100)
    magic = "ustar\0"
    version = "00"
    rest = :binary.copy(<<0>>, 247)

    raw =
      <<name_bin::binary, mode::binary, uid::binary, gid::binary, size_oct::binary, mtime::binary,
        chksum_placeholder::binary, typeflag, linkname::binary, magic::binary, version::binary,
        rest::binary>>

    sum = raw |> :binary.bin_to_list() |> Enum.sum()
    chk = (sum |> Integer.to_string(8) |> String.pad_leading(6, "0")) <> "\0 "

    <<binary_part(raw, 0, 148)::binary, chk::binary, binary_part(raw, 156, 356)::binary>>
  end

  defp pad_right(bin, len) when byte_size(bin) >= len, do: binary_part(bin, 0, len)
  defp pad_right(bin, len), do: bin <> :binary.copy(<<0>>, len - byte_size(bin))

  defp pad_block(<<>>), do: <<>>

  defp pad_block(bin) do
    rem_bytes = rem(byte_size(bin), 512)
    if rem_bytes == 0, do: bin, else: bin <> :binary.copy(<<0>>, 512 - rem_bytes)
  end
end
