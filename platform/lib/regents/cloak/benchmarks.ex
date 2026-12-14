defmodule Regents.Cloak.Benchmarks do
  @moduledoc """
  Pure verifier, privacy sanitizer, statistical aggregator, and machine-profile
  builder for `cloak-bench/1` local AI hardware benchmarks.

  Supports PostgreSQL persistence via `Regents.Cloak.BenchmarkSubmission` when
  `Regents.Repo` is started, and an ETS write store fallback when `Regents.Repo`
  is disabled in DB-less test/dev environments, merged cleanly alongside clearly
  labeled `curated_reference` baseline snapshots.
  """

  alias Regents.Cloak.BenchmarkSubmission
  alias Regents.{EtsOwner, Runtime}

  @schema_version "cloak-bench/1"
  @max_payload_bytes 32_768
  @mem_table :cloak_benchmark_submissions_mem

  @speed_mem_suite_seed "cloak-bench/suite/speed-mem-v1/prompt-512-max-256-temp-0"
  @tool_call_suite_seed "cloak-bench/suite/tool-call-v1/cases-12-json-schema-strict"
  @coding_suite_seed "cloak-bench/suite/coding-smoke-v1/tasks-10-patch-check"
  @whisper_suite_seed "cloak-bench/suite/whisper-local-v1/audio-60s-wer"

  @speed_mem_digest :crypto.hash(:sha256, @speed_mem_suite_seed) |> Base.encode16(case: :lower)
  @tool_call_digest :crypto.hash(:sha256, @tool_call_suite_seed) |> Base.encode16(case: :lower)
  @coding_digest :crypto.hash(:sha256, @coding_suite_seed) |> Base.encode16(case: :lower)
  @whisper_digest :crypto.hash(:sha256, @whisper_suite_seed) |> Base.encode16(case: :lower)

  @hex64_regex ~r/\A[0-9a-f]{64}\z/
  @slug_regex ~r/\A[a-z0-9][a-z0-9-]{1,79}\z/
  @control_char_regex ~r/[\x{0000}-\x{001F}\x{007F}-\x{009F}\x{FFFE}\x{FFFF}]/u
  @ipv4_regex ~r/(?:^|[^\d.])(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:[^\d.]|$)/
  @serial_regex ~r/(?i)(?:\bserial(?:[_\s-]*number)?\b|\bhardware[_\s-]*uuid\b|\bioplatformuuid\b|\bdevice[_\s-]*serial\b)/
  @max_featured_machines 12

  @path_markers ["/Users/", "/home/", "C:\\Users\\", "c:\\users\\", "/var/folders/", "~/"]
  @secret_markers ["sk-", "ghp_", "gho_", "AKIA", "xoxb-", "-----BEGIN ", "Bearer ", "bearer "]

  @allowed_envelope_keys MapSet.new(~w(schema payload_canonical_json payload_sha256 signature))
  @allowed_sig_keys MapSet.new(~w(algorithm public_key_b64 signature_b64))
  @allowed_payload_keys MapSet.new(
                          ~w(recorded_at machine_slug hardware model runtime suite metrics attribution)
                        )
  @allowed_hardware_keys MapSet.new(
                           ~w(chip chip_family ram_gib gpu_vram_gib os os_version arch form_factor)
                         )
  @allowed_model_keys MapSet.new(
                        ~w(id display_name maker quantization weights_sha256 adapter_name draft_model)
                      )
  @allowed_runtime_keys MapSet.new(
                          ~w(engine engine_version cloak_version cloak_channel setup_label)
                        )
  @allowed_suite_keys MapSet.new(~w(id version digest_sha256 category used_for))
  @allowed_metrics_keys MapSet.new(
                          ~w(headline_value headline_numeric headline_unit decode_tok_s prefill_tok_s ttft_ms peak_ram_gb context_tokens duration_ms cases_ok cases_total tokens_used thermal_state thinking_enabled)
                        )
  @allowed_attribution_keys MapSet.new(~w(anonymous handle x_handle source_url))

  @allowed_os ~w(macOS Windows Linux)
  @allowed_arch ~w(arm64 x86_64)
  @allowed_categories ~w(generation_speed tool_calling coding_agent transcription embeddings vision reasoning custom)
  @allowed_thermal_states ~w(nominal fair serious critical unknown)

  @tier_rank %{
    "community_corroborated" => 4,
    "cloak_signed" => 3,
    "curated_reference" => 2,
    "self_reported" => 1
  }

  @curated_slug_hardware %{
    "apple-m5-pro-64gb" => %{
      chip: "Apple M5 Pro",
      chip_family: "M5 Pro",
      ram_gib: 64,
      os: "macOS",
      arch: "arm64"
    },
    "apple-m4-max-128gb" => %{
      chip: "Apple M4 Max",
      chip_family: "M4 Max",
      ram_gib: 128,
      os: "macOS",
      arch: "arm64"
    },
    "linux-rtx-5090-32gb" => %{
      chip: "NVIDIA RTX 5090",
      chip_family: "RTX 5090",
      ram_gib: 64,
      os: "Linux",
      arch: "x86_64"
    },
    "apple-m3-pro-36gb" => %{
      chip: "Apple M3 Pro",
      chip_family: "M3 Pro",
      ram_gib: 36,
      os: "macOS",
      arch: "arm64"
    }
  }

  @doc "Schema identifier for `cloak-bench/1` envelopes."
  @spec schema_version() :: String.t()
  def schema_version, do: @schema_version

  @doc "Pinned deterministic suite digest for built-in V1 benchmark suites."
  @spec suite_digest(String.t()) :: String.t() | nil
  def suite_digest("speed-mem-v1"), do: @speed_mem_digest
  def suite_digest("tool-call-v1"), do: @tool_call_digest
  def suite_digest("coding-smoke-v1"), do: @coding_digest
  def suite_digest("whisper-local-v1"), do: @whisper_digest
  def suite_digest(_other), do: nil

  @doc "Metadata for the pinned V1 suites shared with Cloak Desktop and `cloak bench` CLI."
  @spec suites() :: [map()]
  def suites do
    [
      %{
        id: "speed-mem-v1",
        version: "1.0.0",
        category: "generation_speed",
        used_for: "Text generation",
        digest_sha256: @speed_mem_digest,
        seed: @speed_mem_suite_seed,
        summary:
          "Deterministic 512-token reasoning prompt (temp=0, max=256) measuring decode tok/s, TTFT, and peak RAM."
      },
      %{
        id: "tool-call-v1",
        version: "1.0.0",
        category: "tool_calling",
        used_for: "Tool calling",
        digest_sha256: @tool_call_digest,
        seed: @tool_call_suite_seed,
        summary:
          "12 deterministic single-turn tool selection & strict JSON argument extraction cases with optional LoRA/adapter diffing."
      }
    ]
  end

  @doc "Computes lowercase hex SHA-256 over binary bytes."
  @spec sha256_hex(binary()) :: String.t()
  def sha256_hex(bytes) when is_binary(bytes) do
    :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
  end

  @doc """
  Encodes a map into deterministic canonical JSON with recursively sorted keys.
  Useful for generating cross-language test vectors alongside Swift and Rust.
  """
  @spec canonical_json(term()) :: String.t()
  def canonical_json(term) do
    term
    |> canonicalize_term()
    |> Jason.encode!()
  end

  @doc """
  Signs a payload map with a 32-byte Ed25519 private seed, returning a complete
  `cloak-bench/1` wire envelope ready for `verify_envelope/1` or `POST /api/v1/cloak/benchmarks`.
  """
  @spec sign_envelope(map(), binary()) :: map()
  def sign_envelope(payload_map, priv_seed)
      when is_map(payload_map) and is_binary(priv_seed) and byte_size(priv_seed) == 32 do
    {pub_bytes, _priv} = :crypto.generate_key(:eddsa, :ed25519, priv_seed)
    canonical = canonical_json(payload_map)
    digest = sha256_hex(canonical)
    signing_input = @schema_version <> ":" <> digest
    sig_bytes = :crypto.sign(:eddsa, :none, signing_input, [priv_seed, :ed25519])

    %{
      "schema" => @schema_version,
      "payload_canonical_json" => canonical,
      "payload_sha256" => digest,
      "signature" => %{
        "algorithm" => "ed25519",
        "public_key_b64" => Base.url_encode64(pub_bytes, padding: false),
        "signature_b64" => Base.url_encode64(sig_bytes, padding: false)
      }
    }
  end

  @doc """
  Verifies a `cloak-bench/1` wire envelope fail-closed:
  schema version, byte size limit, canonical SHA-256 digest, strict key allowlist,
  privacy leak scan, required fields & numeric bounds, and optional Ed25519 signature.
  """
  @spec verify_envelope(term()) :: {:ok, map()} | {:error, term()}
  def verify_envelope(envelope) when is_map(envelope) do
    with :ok <- validate_envelope_frame(envelope),
         {:ok, payload} <- decode_and_check_payload(envelope),
         {:ok, normalized} <- validate_payload_sections(payload),
         {:ok, sig_meta} <- verify_signature(envelope, normalized) do
      {:ok,
       Map.merge(normalized, %{
         schema_version: @schema_version,
         payload_sha256: envelope["payload_sha256"],
         payload_canonical_json: envelope["payload_canonical_json"],
         evidence_tier: sig_meta.evidence_tier,
         signer_key_id: sig_meta.signer_key_id,
         public_key_b64: sig_meta.public_key_b64,
         signature_b64: sig_meta.signature_b64
       })}
    end
  end

  def verify_envelope(_other), do: {:error, :invalid_envelope}

  @doc "Verifies and persists a `cloak-bench/1` envelope to Postgres or the DB-less ETS store."
  @spec submit_envelope(map()) :: {:ok, map()} | {:error, term()}
  def submit_envelope(envelope) do
    with {:ok, attrs} <- verify_envelope(envelope) do
      persist_submission(attrs)
    end
  end

  @doc "Lists all live/stored submissions merged with curated reference baselines."
  @spec list_all_submissions() :: [map()]
  def list_all_submissions do
    stored = load_stored_submissions()
    stored_hashes = MapSet.new(stored, & &1.payload_sha256)

    curated =
      curated_submissions()
      |> Enum.reject(&MapSet.member?(stored_hashes, &1.payload_sha256))

    stored ++ curated
  end

  @doc "Fetches a single full submission by UUID or curated reference id (direct PK lookup on DB)."
  @spec get_submission(String.t()) :: {:ok, map()} | {:error, :not_found}
  def get_submission(id) when is_binary(id) and id != "" do
    case fetch_stored_submission_by_id(id) do
      {:ok, sub} ->
        {:ok, sub}

      :not_found ->
        case Enum.find(curated_submissions(), &(&1.id == id)) do
          nil -> {:error, :not_found}
          sub -> {:ok, sub}
        end
    end
  end

  def get_submission(_other), do: {:error, :not_found}

  @doc """
  Hydrates `payload_canonical_json`, `public_key_b64`, and `signature_b64` on a
  summary submission when omitted by list queries.
  """
  @spec hydrate_submission(map()) :: map()
  def hydrate_submission(%{payload_canonical_json: json} = sub)
      when is_binary(json) and json != "" do
    sub
  end

  def hydrate_submission(%{id: id} = sub) when is_binary(id) do
    case get_submission(id) do
      {:ok, full} -> full
      {:error, :not_found} -> sub
    end
  end

  def hydrate_submission(sub), do: sub

  @doc "Hydrates `profile.selected_submission` with full canonical receipt bytes when needed."
  @spec hydrate_profile_receipt(map()) :: map()
  def hydrate_profile_receipt(%{selected_submission: selected} = profile) when is_map(selected) do
    %{profile | selected_submission: hydrate_submission(selected)}
  end

  def hydrate_profile_receipt(profile), do: profile

  @doc "Clears the DB-less ETS store (for deterministic test isolation)."
  @spec reset_memory_store() :: :ok
  def reset_memory_store do
    case :ets.whereis(@mem_table) do
      :undefined ->
        :ok

      tid ->
        :ets.delete_all_objects(tid)
        :ok
    end
  end

  @doc "Aggregates all live + curated submissions with optional filter params."
  @spec leaderboard(map()) :: map()
  def leaderboard(filters \\ %{}) when is_map(filters) do
    aggregate_leaderboard(list_all_submissions(), filters)
  end

  @doc """
  Aggregates benchmark submissions by `(chip_family, ram_gib, model_display_name,
  quantization, engine, suite_id)`, computing median + p25/p75 IQR, Tukey IQR
  outlier quarantine, and automatic `community_corroborated` promotion at >= 3
  distinct `signer_key_id` values.
  """
  @spec aggregate_leaderboard([map()], map()) :: map()
  def aggregate_leaderboard(submissions, filters \\ %{})
      when is_list(submissions) and is_map(filters) do
    norm_filters = normalize_filters(filters)

    include_self? =
      norm_filters.tier in ["self_reported", "all"] or norm_filters.include_self_reported

    eligible =
      Enum.filter(submissions, fn sub ->
        (include_self? or sub.evidence_tier != "self_reported") and
          matches_pre_filters?(sub, norm_filters)
      end)

    groups =
      eligible
      |> Enum.group_by(&group_key/1)
      |> Enum.map(fn {_key, rows} -> summarize_group(rows) end)
      |> Enum.filter(&matches_tier_filter?(&1, norm_filters.tier))
      |> Enum.sort_by(fn g ->
        {-Map.get(@tier_rank, g.evidence_tier, 0), -g.distinct_signers, -g.median_numeric}
      end)

    %{
      rows: groups,
      filters: norm_filters,
      facets: build_facets(submissions),
      stats: %{
        total_submissions: length(submissions),
        matching_groups: length(groups),
        corroborated_groups: Enum.count(groups, &(&1.evidence_tier == "community_corroborated")),
        signed_submissions: Enum.count(submissions, &(&1.evidence_tier == "cloak_signed")),
        curated_submissions: Enum.count(submissions, &(&1.evidence_tier == "curated_reference"))
      }
    }
  end

  @doc """
  Builds a Pratik-style Machine Showcase profile for a `machine_slug` or single
  submission `id`, grouped into `task_benchmarks`, `generation_speed`, and
  `head_to_head` runs with honest trust metadata.
  """
  @spec machine_profile(String.t(), [map()] | nil) :: {:ok, map()} | {:error, :not_found}
  def machine_profile(id_or_slug, submissions \\ nil)

  def machine_profile(id_or_slug, submissions) when is_binary(id_or_slug) and id_or_slug != "" do
    pool = submissions || list_all_submissions()

    case resolve_machine_target(id_or_slug, pool) do
      {:ok, machine_slug, selected, machine_rows} ->
        {:ok, build_machine_profile(machine_slug, selected, machine_rows)}

      {:error, :not_found} ->
        {:error, :not_found}
    end
  end

  def machine_profile(_other, _submissions), do: {:error, :not_found}

  @doc "Returns featured machine profiles for the `/cloak/benchmarks` showcase strip."
  @spec featured_machines([map()] | nil) :: [map()]
  def featured_machines(submissions \\ nil) do
    pool = submissions || list_all_submissions()

    pool
    |> Enum.reject(&(&1.evidence_tier == "self_reported"))
    |> Enum.map(& &1.machine_slug)
    |> Enum.uniq()
    |> Enum.map(fn slug ->
      {:ok, profile} = machine_profile(slug, pool)
      profile
    end)
    |> Enum.sort_by(&featured_sort_key/1)
    |> Enum.take(@max_featured_machines)
  end

  defp featured_sort_key(profile) do
    trust = profile.trust_summary

    bucket =
      cond do
        trust.curated_count > 0 -> 0
        trust.corroborated? -> 1
        true -> 2
      end

    {bucket, -trust.distinct_signers, -profile.benchmark_count, profile.machine_slug}
  end

  @doc "Formats a human-readable error message for API 422 JSON responses."
  @spec format_error(term()) :: {String.t(), String.t()}
  def format_error(:invalid_envelope),
    do: {"invalid_envelope", "Request body must be a JSON object matching cloak-bench/1."}

  def format_error(:invalid_schema),
    do: {"invalid_schema", "Field `schema` must equal \"cloak-bench/1\"."}

  def format_error(:payload_too_large),
    do: {"payload_too_large", "Canonical payload exceeds 32,768 UTF-8 bytes."}

  def format_error(:invalid_payload),
    do: {"invalid_payload", "Field `payload_canonical_json` must be a non-empty JSON string."}

  def format_error(:payload_digest_mismatch),
    do:
      {"payload_digest_mismatch",
       "`payload_sha256` does not match SHA-256 of `payload_canonical_json`."}

  def format_error(:invalid_payload_json),
    do: {"invalid_payload_json", "`payload_canonical_json` must decode to a JSON object."}

  def format_error(:invalid_signature),
    do: {"invalid_signature", "Ed25519 signature verification failed."}

  def format_error(:missing_cloak_version),
    do:
      {"missing_cloak_version",
       "Signed submissions must include a non-empty `runtime.cloak_version`."}

  def format_error(:duplicate_submission),
    do:
      {"duplicate_submission",
       "A benchmark submission with this `payload_sha256` already exists."}

  def format_error({:unknown_field, field}),
    do: {"unknown_field", "Unexpected field `#{field}` is not allowed in cloak-bench/1."}

  def format_error({:privacy_violation, kind}),
    do:
      {"privacy_violation",
       "Payload rejected by privacy sanitizer (#{kind}). Remove local paths, secrets, IPs, or device serials."}

  def format_error({:suite_digest_mismatch, suite_id}),
    do:
      {"suite_digest_mismatch",
       "Field `suite.digest_sha256` does not match the pinned digest for built-in suite `#{suite_id}`."}

  def format_error({:machine_slug_mismatch, slug}),
    do:
      {"machine_slug_mismatch",
       "Hardware fields do not match the canonical hardware profile reserved for `#{slug}`."}

  def format_error({:invalid_field, field, detail}),
    do: {"invalid_field", "Invalid field `#{field}`: #{detail}"}

  def format_error(_other),
    do: {"invalid_submission", "Benchmark submission failed validation."}

  # --- Envelope & Payload Validation ---

  defp validate_envelope_frame(envelope) do
    with :ok <- check_allowed_keys(envelope, @allowed_envelope_keys),
         :ok <- check_schema(envelope["schema"]),
         :ok <- check_payload_string(envelope["payload_canonical_json"]) do
      check_payload_digest(envelope["payload_canonical_json"], envelope["payload_sha256"])
    end
  end

  defp check_schema(@schema_version), do: :ok
  defp check_schema(_), do: {:error, :invalid_schema}

  defp check_payload_string(raw) when is_binary(raw) and byte_size(raw) > @max_payload_bytes,
    do: {:error, :payload_too_large}

  defp check_payload_string(raw) when is_binary(raw) and byte_size(raw) > 0, do: :ok
  defp check_payload_string(_), do: {:error, :invalid_payload}

  defp check_payload_digest(raw, digest) when is_binary(digest) do
    if Regex.match?(@hex64_regex, digest) and sha256_hex(raw) == digest do
      :ok
    else
      {:error, :payload_digest_mismatch}
    end
  end

  defp check_payload_digest(_raw, _digest), do: {:error, :payload_digest_mismatch}

  defp decode_and_check_payload(%{"payload_canonical_json" => raw}) do
    with {:ok, decoded} when is_map(decoded) <- Jason.decode(raw),
         :ok <- check_allowed_keys(decoded, @allowed_payload_keys),
         :ok <- scan_privacy(decoded) do
      {:ok, decoded}
    else
      {:ok, _non_map} -> {:error, :invalid_payload_json}
      {:error, %Jason.DecodeError{}} -> {:error, :invalid_payload_json}
      {:error, reason} -> {:error, reason}
    end
  end

  defp check_allowed_keys(map, allowed_set) do
    case Enum.find(Map.keys(map), &(not MapSet.member?(allowed_set, &1))) do
      nil -> :ok
      unknown -> {:error, {:unknown_field, to_string(unknown)}}
    end
  end

  defp scan_privacy(term) when is_map(term) do
    Enum.reduce_while(term, :ok, fn {_k, v}, :ok ->
      case scan_privacy(v) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp scan_privacy(term) when is_list(term) do
    Enum.reduce_while(term, :ok, fn v, :ok ->
      case scan_privacy(v) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp scan_privacy(term) when is_binary(term) do
    cond do
      Enum.any?(@path_markers, &String.contains?(term, &1)) ->
        {:error, {:privacy_violation, :local_path}}

      Enum.any?(@secret_markers, &String.contains?(term, &1)) ->
        {:error, {:privacy_violation, :secret_token}}

      Regex.match?(@ipv4_regex, term) ->
        {:error, {:privacy_violation, :ip_address}}

      Regex.match?(@serial_regex, term) ->
        {:error, {:privacy_violation, :device_serial}}

      true ->
        :ok
    end
  end

  defp scan_privacy(_other), do: :ok

  defp validate_payload_sections(payload) do
    with {:ok, recorded_at} <- validate_recorded_at(payload["recorded_at"]),
         {:ok, machine_slug} <- validate_slug(payload["machine_slug"]),
         {:ok, hw} <- validate_hardware(payload["hardware"]),
         :ok <- validate_curated_slug_hardware(machine_slug, hw),
         {:ok, model} <- validate_model(payload["model"]),
         {:ok, runtime} <- validate_runtime(payload["runtime"]),
         {:ok, suite} <- validate_suite(payload["suite"]),
         {:ok, metrics} <- validate_metrics(payload["metrics"]),
         {:ok, attr} <- validate_attribution(payload["attribution"]) do
      {:ok,
       %{
         recorded_at: recorded_at,
         machine_slug: machine_slug
       }
       |> Map.merge(hw)
       |> Map.merge(model)
       |> Map.merge(runtime)
       |> Map.merge(suite)
       |> Map.merge(metrics)
       |> Map.merge(attr)}
    end
  end

  defp validate_curated_slug_hardware(machine_slug, hw) do
    case Map.get(@curated_slug_hardware, machine_slug) do
      nil ->
        :ok

      canonical ->
        if same_text?(hw.chip, canonical.chip) and
             same_text?(hw.chip_family, canonical.chip_family) and
             hw.ram_gib == canonical.ram_gib and
             hw.os == canonical.os and
             hw.arch == canonical.arch do
          :ok
        else
          {:error, {:machine_slug_mismatch, machine_slug}}
        end
    end
  end

  defp same_text?(left, right) when is_binary(left) and is_binary(right) do
    String.downcase(String.trim(left)) == String.downcase(String.trim(right))
  end

  defp same_text?(_, _), do: false

  defp validate_recorded_at(val) when is_binary(val) do
    case DateTime.from_iso8601(val) do
      {:ok, dt, _offset} -> {:ok, dt}
      _ -> {:error, {:invalid_field, "recorded_at", "must be an ISO 8601 UTC timestamp"}}
    end
  end

  defp validate_recorded_at(_),
    do: {:error, {:invalid_field, "recorded_at", "must be an ISO 8601 UTC timestamp"}}

  defp validate_slug(val) when is_binary(val) do
    if Regex.match?(@slug_regex, val) do
      {:ok, val}
    else
      {:error, {:invalid_field, "machine_slug", "must match lowercase alphanumeric slug format"}}
    end
  end

  defp validate_slug(_),
    do: {:error, {:invalid_field, "machine_slug", "must be a non-empty slug string"}}

  defp validate_hardware(hw) when is_map(hw) do
    with :ok <- check_allowed_keys(hw, @allowed_hardware_keys),
         {:ok, chip} <- req_str(hw, "chip", 120),
         {:ok, chip_family} <- req_str(hw, "chip_family", 80),
         {:ok, ram_gib} <- req_int_range(hw, "ram_gib", 4, 2048),
         {:ok, gpu_vram_gib} <- opt_int_range(hw, "gpu_vram_gib", 1, 2048),
         {:ok, os} <- req_enum(hw, "os", @allowed_os),
         {:ok, os_version} <- opt_str(hw, "os_version", 64),
         {:ok, arch} <- req_enum(hw, "arch", @allowed_arch),
         {:ok, form_factor} <- opt_str(hw, "form_factor", 80) do
      {:ok,
       %{
         chip: chip,
         chip_family: chip_family,
         ram_gib: ram_gib,
         gpu_vram_gib: gpu_vram_gib,
         os: os,
         os_version: os_version,
         arch: arch,
         form_factor: form_factor
       }}
    end
  end

  defp validate_hardware(_),
    do: {:error, {:invalid_field, "hardware", "must be an object"}}

  defp validate_model(model) when is_map(model) do
    with :ok <- check_allowed_keys(model, @allowed_model_keys),
         {:ok, id} <- req_str(model, "id", 200),
         {:ok, display_name} <- req_str(model, "display_name", 120),
         {:ok, maker} <- opt_str(model, "maker", 80),
         {:ok, quantization} <- opt_str(model, "quantization", 48),
         {:ok, weights_sha256} <- opt_hex64(model, "weights_sha256"),
         {:ok, adapter_name} <- opt_str(model, "adapter_name", 120),
         {:ok, draft_model} <- opt_str(model, "draft_model", 120) do
      {:ok,
       %{
         model_id: id,
         model_display_name: display_name,
         model_maker: maker,
         quantization: quantization,
         weights_sha256: weights_sha256,
         adapter_name: adapter_name,
         draft_model: draft_model
       }}
    end
  end

  defp validate_model(_),
    do: {:error, {:invalid_field, "model", "must be an object"}}

  defp validate_runtime(rt) when is_map(rt) do
    with :ok <- check_allowed_keys(rt, @allowed_runtime_keys),
         {:ok, engine} <- req_str(rt, "engine", 64),
         {:ok, engine_version} <- opt_str(rt, "engine_version", 64),
         {:ok, cloak_version} <- opt_str(rt, "cloak_version", 64),
         {:ok, cloak_channel} <- opt_str(rt, "cloak_channel", 48),
         {:ok, setup_label} <- opt_str(rt, "setup_label", 160) do
      {:ok,
       %{
         engine: engine,
         engine_version: engine_version,
         cloak_version: cloak_version,
         cloak_channel: cloak_channel,
         setup_label: setup_label
       }}
    end
  end

  defp validate_runtime(_),
    do: {:error, {:invalid_field, "runtime", "must be an object"}}

  defp validate_suite(suite) when is_map(suite) do
    with :ok <- check_allowed_keys(suite, @allowed_suite_keys),
         {:ok, id} <- req_str(suite, "id", 80),
         {:ok, version} <- req_str(suite, "version", 32),
         {:ok, digest} <- req_hex64(suite, "digest_sha256"),
         :ok <- validate_pinned_suite_digest(id, digest),
         {:ok, category} <- req_enum(suite, "category", @allowed_categories),
         {:ok, used_for} <- req_str(suite, "used_for", 80) do
      {:ok,
       %{
         suite_id: id,
         suite_version: version,
         suite_digest_sha256: digest,
         suite_category: category,
         suite_used_for: used_for
       }}
    end
  end

  defp validate_suite(_),
    do: {:error, {:invalid_field, "suite", "must be an object"}}

  defp validate_pinned_suite_digest(id, digest) do
    case suite_digest(id) do
      nil -> :ok
      expected when expected == digest -> :ok
      _expected -> {:error, {:suite_digest_mismatch, id}}
    end
  end

  defp validate_metrics(m) when is_map(m) do
    with :ok <- check_allowed_keys(m, @allowed_metrics_keys),
         {:ok, headline_value} <- req_str(m, "headline_value", 64),
         {:ok, headline_numeric} <- req_float_range(m, "headline_numeric", 0.0, 1_000_000.0),
         {:ok, headline_unit} <- req_str(m, "headline_unit", 32),
         {:ok, perf} <- validate_metric_perf(m),
         {:ok, cases} <- validate_metric_cases(m),
         {:ok, thermal_state} <- req_enum(m, "thermal_state", @allowed_thermal_states),
         {:ok, thinking_enabled} <- opt_bool(m, "thinking_enabled", false) do
      {:ok,
       Map.merge(perf, cases)
       |> Map.merge(%{
         headline_value: headline_value,
         headline_numeric: headline_numeric,
         headline_unit: headline_unit,
         thermal_state: thermal_state,
         thinking_enabled: thinking_enabled
       })}
    end
  end

  defp validate_metrics(_),
    do: {:error, {:invalid_field, "metrics", "must be an object"}}

  defp validate_metric_perf(m) do
    with {:ok, decode_tok_s} <- opt_float_range(m, "decode_tok_s", 0.01, 5000.0),
         {:ok, prefill_tok_s} <- opt_float_range(m, "prefill_tok_s", 0.01, 100_000.0),
         {:ok, ttft_ms} <- opt_int_range(m, "ttft_ms", 0, 600_000),
         {:ok, peak_ram_gb} <- req_float_range(m, "peak_ram_gb", 0.05, 2048.0),
         {:ok, context_tokens} <- opt_int_range(m, "context_tokens", 1, 10_000_000),
         {:ok, duration_ms} <- req_int_range(m, "duration_ms", 10, 86_400_000) do
      {:ok,
       %{
         decode_tok_s: decode_tok_s,
         prefill_tok_s: prefill_tok_s,
         ttft_ms: ttft_ms,
         peak_ram_gb: peak_ram_gb,
         context_tokens: context_tokens,
         duration_ms: duration_ms
       }}
    end
  end

  defp validate_metric_cases(m) do
    with {:ok, cases_ok} <- opt_int_range(m, "cases_ok", 0, 10_000),
         {:ok, cases_total} <- opt_int_range(m, "cases_total", 1, 10_000),
         {:ok, tokens_used} <- opt_int_range(m, "tokens_used", 0, 100_000_000),
         :ok <- validate_cases_consistency(cases_ok, cases_total) do
      {:ok, %{cases_ok: cases_ok, cases_total: cases_total, tokens_used: tokens_used}}
    end
  end

  defp validate_cases_consistency(nil, _total), do: :ok

  defp validate_cases_consistency(_ok, nil),
    do: {:error, {:invalid_field, "cases_total", "required when cases_ok is provided"}}

  defp validate_cases_consistency(ok, total) when ok <= total, do: :ok

  defp validate_cases_consistency(_ok, _total),
    do: {:error, {:invalid_field, "cases_ok", "cannot exceed cases_total"}}

  defp validate_attribution(nil) do
    {:ok,
     %{
       anonymous: true,
       attribution_handle: nil,
       attribution_x_handle: nil,
       attribution_source_url: nil
     }}
  end

  defp validate_attribution(attr) when is_map(attr) do
    with :ok <- check_allowed_keys(attr, @allowed_attribution_keys),
         {:ok, anonymous} <- opt_bool(attr, "anonymous", true),
         {:ok, handle} <- opt_str(attr, "handle", 64),
         {:ok, x_handle} <- opt_str(attr, "x_handle", 64),
         {:ok, source_url} <- opt_url(attr, "source_url") do
      {:ok,
       %{
         anonymous: anonymous,
         attribution_handle: handle,
         attribution_x_handle: x_handle,
         attribution_source_url: source_url
       }}
    end
  end

  defp validate_attribution(_),
    do: {:error, {:invalid_field, "attribution", "must be an object or null"}}

  defp verify_signature(%{"signature" => nil}, _normalized), do: unsigned_meta()

  defp verify_signature(envelope, _normalized) when not is_map_key(envelope, "signature"),
    do: unsigned_meta()

  defp verify_signature(
         %{"signature" => sig, "payload_sha256" => digest},
         %{cloak_version: cloak_version}
       )
       when is_map(sig) do
    with :ok <- check_allowed_keys(sig, @allowed_sig_keys),
         true <- sig["algorithm"] == "ed25519",
         {:ok, pub_bytes} <- decode_b64_exact(sig["public_key_b64"], 32),
         {:ok, sig_bytes} <- decode_b64_exact(sig["signature_b64"], 64),
         true <-
           :crypto.verify(
             :eddsa,
             :none,
             @schema_version <> ":" <> digest,
             sig_bytes,
             [pub_bytes, :ed25519]
           ) do
      if is_binary(cloak_version) and String.trim(cloak_version) != "" do
        {:ok,
         %{
           evidence_tier: "cloak_signed",
           signer_key_id: sha256_hex(pub_bytes),
           public_key_b64: sig["public_key_b64"],
           signature_b64: sig["signature_b64"]
         }}
      else
        {:error, :missing_cloak_version}
      end
    else
      _ -> {:error, :invalid_signature}
    end
  end

  defp verify_signature(_envelope, _normalized), do: {:error, :invalid_signature}

  defp unsigned_meta do
    {:ok,
     %{
       evidence_tier: "self_reported",
       signer_key_id: nil,
       public_key_b64: nil,
       signature_b64: nil
     }}
  end

  defp decode_b64_exact(raw, expected_len) when is_binary(raw) do
    case Base.url_decode64(raw, padding: false) do
      {:ok, bytes} when byte_size(bytes) == expected_len -> {:ok, bytes}
      _ -> :error
    end
  end

  defp decode_b64_exact(_, _), do: :error

  # --- Primitive Field Validators ---

  defp req_str(map, key, max_len) do
    case Map.get(map, key) do
      val when is_binary(val) ->
        trimmed = String.trim(val)

        cond do
          Regex.match?(@control_char_regex, val) ->
            {:error, {:invalid_field, key, "must not contain control characters"}}

          trimmed != "" and String.length(trimmed) <= max_len ->
            {:ok, trimmed}

          true ->
            {:error, {:invalid_field, key, "must be a non-empty string up to #{max_len} chars"}}
        end

      _ ->
        {:error, {:invalid_field, key, "must be a non-empty string"}}
    end
  end

  defp opt_str(map, key, max_len) do
    case Map.get(map, key) do
      nil ->
        {:ok, nil}

      val when is_binary(val) ->
        trimmed = String.trim(val)

        cond do
          Regex.match?(@control_char_regex, val) ->
            {:error, {:invalid_field, key, "must not contain control characters"}}

          trimmed == "" ->
            {:ok, nil}

          String.length(trimmed) <= max_len ->
            {:ok, trimmed}

          true ->
            {:error, {:invalid_field, key, "exceeds #{max_len} chars"}}
        end

      _ ->
        {:error, {:invalid_field, key, "must be a string or null"}}
    end
  end

  defp opt_url(map, key) do
    case opt_str(map, key, 256) do
      {:ok, nil} ->
        {:ok, nil}

      {:ok, url} ->
        case URI.parse(url) do
          %URI{scheme: scheme, host: host}
          when scheme in ["http", "https"] and is_binary(host) and host != "" ->
            {:ok, url}

          _ ->
            {:error, {:invalid_field, key, "must be an http(s) URL"}}
        end

      err ->
        err
    end
  end

  defp req_enum(map, key, allowed) do
    case Map.get(map, key) do
      val when is_binary(val) ->
        if val in allowed do
          {:ok, val}
        else
          {:error, {:invalid_field, key, "must be one of #{Enum.join(allowed, ", ")}"}}
        end

      _ ->
        {:error, {:invalid_field, key, "must be one of #{Enum.join(allowed, ", ")}"}}
    end
  end

  defp req_hex64(map, key) do
    case Map.get(map, key) do
      val when is_binary(val) ->
        if Regex.match?(@hex64_regex, val) do
          {:ok, val}
        else
          {:error, {:invalid_field, key, "must be a 64-char lowercase hex SHA-256"}}
        end

      _ ->
        {:error, {:invalid_field, key, "must be a 64-char lowercase hex SHA-256"}}
    end
  end

  defp opt_hex64(map, key) do
    case Map.get(map, key) do
      nil -> {:ok, nil}
      "" -> {:ok, nil}
      _ -> req_hex64(map, key)
    end
  end

  defp req_int_range(map, key, min_val, max_val) do
    case Map.get(map, key) do
      val when is_integer(val) and val >= min_val and val <= max_val ->
        {:ok, val}

      _ ->
        {:error, {:invalid_field, key, "must be an integer in #{min_val}..#{max_val}"}}
    end
  end

  defp opt_int_range(map, key, min_val, max_val) do
    case Map.get(map, key) do
      nil -> {:ok, nil}
      _ -> req_int_range(map, key, min_val, max_val)
    end
  end

  defp req_float_range(map, key, min_val, max_val) do
    case Map.get(map, key) do
      val when is_number(val) and val >= min_val and val <= max_val ->
        {:ok, val * 1.0}

      _ ->
        {:error, {:invalid_field, key, "must be a number in #{min_val}..#{max_val}"}}
    end
  end

  defp opt_float_range(map, key, min_val, max_val) do
    case Map.get(map, key) do
      nil -> {:ok, nil}
      _ -> req_float_range(map, key, min_val, max_val)
    end
  end

  defp opt_bool(map, key, default) do
    case Map.get(map, key) do
      nil -> {:ok, default}
      val when is_boolean(val) -> {:ok, val}
      _ -> {:error, {:invalid_field, key, "must be a boolean"}}
    end
  end

  defp canonicalize_term(map) when is_map(map) do
    entries =
      map
      |> Enum.map(fn {k, v} -> {to_string(k), canonicalize_term(v)} end)
      |> Enum.sort_by(&elem(&1, 0))

    Jason.OrderedObject.new(entries)
  end

  defp canonicalize_term(list) when is_list(list), do: Enum.map(list, &canonicalize_term/1)
  defp canonicalize_term(other), do: other

  # --- Storage Layer (AshPostgres + DB-less ETS fallback) ---

  defp persist_submission(attrs) do
    if Runtime.repo_started?() do
      persist_to_db(attrs)
    else
      persist_to_ets(attrs)
    end
  end

  defp persist_to_db(attrs) do
    case BenchmarkSubmission.record_benchmark_submission(attrs) do
      {:ok, record} ->
        {:ok, submission_from_struct(record)}

      {:error, _err} ->
        case BenchmarkSubmission.get_benchmark_submission_by_sha256(attrs.payload_sha256) do
          {:ok, _existing} -> {:error, :duplicate_submission}
          _ -> {:error, :persist_failed}
        end
    end
  end

  defp persist_to_ets(attrs) do
    tid = EtsOwner.ensure_table(@mem_table, [:named_table, :public, :set, read_concurrency: true])

    duplicate? =
      :ets.tab2list(tid)
      |> Enum.any?(fn {_id, row} -> row.payload_sha256 == attrs.payload_sha256 end)

    if duplicate? do
      {:error, :duplicate_submission}
    else
      now = DateTime.utc_now()
      id = Ash.UUID.generate()

      record =
        attrs
        |> Map.put(:id, id)
        |> Map.put(:inserted_at, now)
        |> Map.put(:updated_at, now)

      :ets.insert(tid, {id, record})
      {:ok, record}
    end
  end

  defp fetch_stored_submission_by_id(id) do
    if Runtime.repo_started?() do
      fetch_db_submission_by_id(id)
    else
      fetch_ets_submission_by_id(id)
    end
  end

  defp fetch_db_submission_by_id(id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %BenchmarkSubmission{} = record} <-
           BenchmarkSubmission.get_benchmark_submission(uuid) do
      {:ok, submission_from_struct(record)}
    else
      _ -> :not_found
    end
  end

  defp fetch_ets_submission_by_id(id) do
    with tid when tid != :undefined <- :ets.whereis(@mem_table),
         [{^id, record}] <- :ets.lookup(tid, id) do
      {:ok, record}
    else
      _ -> :not_found
    end
  end

  defp load_stored_submissions do
    if Runtime.repo_started?() do
      case BenchmarkSubmission.list_recent_benchmark_submissions() do
        {:ok, %Ash.Page.Keyset{results: rows}} -> Enum.map(rows, &submission_from_struct/1)
        {:ok, rows} when is_list(rows) -> Enum.map(rows, &submission_from_struct/1)
        _ -> []
      end
    else
      case :ets.whereis(@mem_table) do
        :undefined ->
          []

        tid ->
          :ets.tab2list(tid)
          |> Enum.map(&elem(&1, 1))
          |> Enum.sort_by(& &1.inserted_at, {:desc, DateTime})
      end
    end
  end

  defp submission_from_struct(%BenchmarkSubmission{} = sub) do
    sub
    |> Map.from_struct()
    |> Map.delete(:__meta__)
    |> Map.delete(:__metadata__)
    |> Map.new(fn
      {k, %Ash.NotLoaded{}} -> {k, nil}
      {k, v} -> {k, v}
    end)
  end

  # --- Aggregation & Tukey IQR Fence ---

  defp normalize_filters(filters) do
    str_filters = Map.new(filters, fn {k, v} -> {to_string(k), v} end)

    %{
      chip: clean_filter(Map.get(str_filters, "chip")),
      ram_gib: parse_int_filter(Map.get(str_filters, "ram_gib")),
      os: clean_filter(Map.get(str_filters, "os")),
      category: clean_filter(Map.get(str_filters, "category")),
      model: clean_filter(Map.get(str_filters, "model")),
      tier: clean_filter(Map.get(str_filters, "tier")),
      include_self_reported: truthy_filter?(Map.get(str_filters, "include_self_reported"))
    }
  end

  defp clean_filter(nil), do: nil
  defp clean_filter(""), do: nil
  defp clean_filter("all"), do: nil

  defp clean_filter(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      "all" -> nil
      clean -> clean
    end
  end

  defp clean_filter(_), do: nil

  defp parse_int_filter(val) when is_integer(val) and val > 0, do: val

  defp parse_int_filter(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n > 0 -> n
      _ -> nil
    end
  end

  defp parse_int_filter(_), do: nil

  defp truthy_filter?(val), do: val in [true, "true", "1", "yes"]

  defp matches_pre_filters?(sub, filters) do
    matches_text?(sub.chip, filters.chip, sub.chip_family) and
      matches_ram?(sub.ram_gib, filters.ram_gib) and
      matches_exact?(sub.os, filters.os) and
      matches_exact?(sub.suite_category, filters.category) and
      matches_text?(sub.model_display_name, filters.model, sub.model_id)
  end

  defp matches_text?(_primary, nil, _secondary), do: true

  defp matches_text?(primary, needle, secondary) do
    q = String.downcase(needle)

    String.contains?(String.downcase(primary || ""), q) or
      String.contains?(String.downcase(secondary || ""), q)
  end

  defp matches_ram?(_ram, nil), do: true
  defp matches_ram?(ram, target), do: ram == target

  defp matches_exact?(_actual, nil), do: true
  defp matches_exact?(actual, expected), do: String.downcase(actual) == String.downcase(expected)

  defp matches_tier_filter?(_group, nil), do: true
  defp matches_tier_filter?(_group, "all"), do: true

  defp matches_tier_filter?(group, "cloak_signed") do
    group.evidence_tier in ["cloak_signed", "community_corroborated"]
  end

  defp matches_tier_filter?(group, tier), do: group.evidence_tier == tier

  defp group_key(sub) do
    {
      sub.chip_family,
      sub.ram_gib,
      sub.model_display_name,
      sub.quantization || "",
      sub.engine,
      sub.suite_id,
      sub.suite_digest_sha256
    }
  end

  defp summarize_group(rows) do
    {inliers, outliers} = partition_tukey_outliers(rows)
    active = if inliers == [], do: rows, else: inliers

    values = active |> Enum.map(& &1.headline_numeric) |> Enum.sort()
    p25 = percentile(values, 0.25)
    median = percentile(values, 0.50)
    p75 = percentile(values, 0.75)

    peak_rams = active |> Enum.map(& &1.peak_ram_gb) |> Enum.sort()
    median_ram = percentile(peak_rams, 0.50)

    decode_vals = active |> Enum.map(& &1.decode_tok_s) |> Enum.reject(&is_nil/1) |> Enum.sort()
    median_decode = if decode_vals == [], do: nil, else: percentile(decode_vals, 0.50)

    ttft_vals = active |> Enum.map(& &1.ttft_ms) |> Enum.reject(&is_nil/1) |> Enum.sort()
    median_ttft = if ttft_vals == [], do: nil, else: round(percentile(ttft_vals, 0.50))

    distinct_signers =
      active
      |> Enum.map(& &1.signer_key_id)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> length()

    tier = resolve_group_tier(active, distinct_signers)
    rep = pick_representative(active, median)

    %{
      group_id: group_id(rep),
      representative_id: rep.id,
      machine_slug: rep.machine_slug,
      chip: rep.chip,
      chip_family: rep.chip_family,
      ram_gib: rep.ram_gib,
      gpu_vram_gib: rep.gpu_vram_gib,
      os: rep.os,
      arch: rep.arch,
      form_factor: rep.form_factor,
      model_id: rep.model_id,
      model_display_name: rep.model_display_name,
      model_maker: rep.model_maker,
      quantization: rep.quantization,
      adapter_name: rep.adapter_name,
      engine: rep.engine,
      setup_label: rep.setup_label || default_setup_label(rep),
      suite_id: rep.suite_id,
      suite_digest_sha256: rep.suite_digest_sha256,
      suite_category: rep.suite_category,
      suite_used_for: rep.suite_used_for,
      headline_unit: rep.headline_unit,
      median_numeric: Float.round(median * 1.0, 2),
      p25_numeric: Float.round(p25 * 1.0, 2),
      p75_numeric: Float.round(p75 * 1.0, 2),
      median_display: format_metric(median, rep.headline_unit, rep),
      iqr_display: format_iqr(p25, p75, rep.headline_unit),
      median_peak_ram_gb: Float.round(median_ram * 1.0, 1),
      median_decode_tok_s: if(median_decode, do: Float.round(median_decode * 1.0, 1)),
      median_ttft_ms: median_ttft,
      evidence_tier: tier,
      sample_count: length(rows),
      inlier_count: length(active),
      quarantined_count: length(outliers),
      outlier_ids: Enum.map(outliers, & &1.id),
      distinct_signers: distinct_signers,
      cloak_deep_link: cloak_deep_link(rep.model_id, rep.suite_id)
    }
  end

  defp partition_tukey_outliers([_, _, _, _ | _] = rows) do
    sorted = rows |> Enum.map(& &1.headline_numeric) |> Enum.sort()
    q1 = percentile(sorted, 0.25)
    q3 = percentile(sorted, 0.75)
    iqr = max(q3 - q1, 0.0)
    low = q1 - 1.5 * iqr
    high = q3 + 1.5 * iqr

    Enum.split_with(rows, fn row ->
      row.headline_numeric >= low and row.headline_numeric <= high
    end)
  end

  defp partition_tukey_outliers(rows), do: {rows, []}

  defp percentile([], _p), do: 0.0
  defp percentile([single], _p), do: single * 1.0

  defp percentile(sorted, p) do
    n = length(sorted)
    pos = p * (n - 1)
    lo = trunc(Float.floor(pos))
    hi = trunc(Float.ceil(pos))
    lo_val = Enum.at(sorted, lo) * 1.0
    hi_val = Enum.at(sorted, hi) * 1.0

    if lo == hi do
      lo_val
    else
      lo_val + (pos - lo) * (hi_val - lo_val)
    end
  end

  defp resolve_group_tier(_rows, distinct_signers) when distinct_signers >= 3,
    do: "community_corroborated"

  defp resolve_group_tier(rows, _distinct_signers) do
    rows
    |> Enum.map(& &1.evidence_tier)
    |> Enum.max_by(&Map.get(@tier_rank, &1, 0), fn -> "self_reported" end)
  end

  defp pick_representative(rows, median) do
    Enum.min_by(rows, fn row ->
      {-Map.get(@tier_rank, row.evidence_tier, 0), abs(row.headline_numeric - median)}
    end)
  end

  defp group_id(rep) do
    digest_tag = String.slice(rep.suite_digest_sha256 || "", 0, 8)

    "#{rep.machine_slug}-#{rep.suite_id}-#{digest_tag}-#{slugify(rep.model_display_name)}-#{slugify(rep.engine)}"
  end

  defp default_setup_label(sub) do
    [sub.engine, sub.quantization, sub.draft_model, sub.adapter_name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  defp format_metric(val, "tok/s", _rep), do: "#{Float.round(val * 1.0, 1)} tok/s"
  defp format_metric(val, "x RT", _rep), do: "#{Float.round(val * 1.0, 1)}x RT"

  defp format_metric(_val, "cases", %{cases_ok: ok, cases_total: total})
       when is_integer(ok) and is_integer(total) do
    "#{ok}/#{total}"
  end

  defp format_metric(val, "%", _rep), do: "#{Float.round(val * 1.0, 1)}%"
  defp format_metric(val, unit, _rep), do: "#{Float.round(val * 1.0, 1)} #{unit}"

  defp format_iqr(p25, p75, unit) do
    if abs(p75 - p25) < 0.05 do
      "#{Float.round(p25 * 1.0, 1)} #{unit}"
    else
      "#{Float.round(p25 * 1.0, 1)}–#{Float.round(p75 * 1.0, 1)} #{unit}"
    end
  end

  defp cloak_deep_link(model_id, suite_id) do
    "cloak://benchmarks/run?model=" <>
      URI.encode_www_form(model_id) <> "&suite=" <> URI.encode_www_form(suite_id)
  end

  defp build_facets(submissions) do
    %{
      chips: submissions |> Enum.map(& &1.chip_family) |> Enum.uniq() |> Enum.sort(),
      ram_tiers: submissions |> Enum.map(& &1.ram_gib) |> Enum.uniq() |> Enum.sort(),
      oses: submissions |> Enum.map(& &1.os) |> Enum.uniq() |> Enum.sort(),
      categories: submissions |> Enum.map(& &1.suite_category) |> Enum.uniq() |> Enum.sort(),
      models: submissions |> Enum.map(& &1.model_display_name) |> Enum.uniq() |> Enum.sort()
    }
  end

  # --- Machine Profile (Pratik-style Showcase Grouping) ---

  defp resolve_machine_target(id_or_slug, pool) do
    case Enum.find(pool, &(&1.id == id_or_slug)) do
      %{} = selected ->
        same_machine = Enum.filter(pool, &(&1.machine_slug == selected.machine_slug))
        {:ok, selected.machine_slug, selected, same_machine}

      nil ->
        case Enum.filter(pool, &(&1.machine_slug == id_or_slug)) do
          [] -> {:error, :not_found}
          rows -> {:ok, id_or_slug, pick_machine_anchor(rows), rows}
        end
    end
  end

  defp pick_machine_anchor(rows) do
    case Enum.find(rows, &(&1.evidence_tier == "curated_reference")) do
      %{} = curated ->
        curated

      nil ->
        non_self = Enum.reject(rows, &(&1.evidence_tier == "self_reported"))
        candidates = if non_self == [], do: rows, else: non_self
        Enum.min_by(candidates, &{row_timestamp_us(&1), &1.id})
    end
  end

  defp row_timestamp_us(row) do
    case row[:inserted_at] || row[:recorded_at] do
      %DateTime{} = dt -> DateTime.to_unix(dt, :microsecond)
      _ -> 0
    end
  end

  defp build_machine_profile(machine_slug, selected, rows) do
    visible =
      case selected.evidence_tier do
        "self_reported" -> rows
        _ -> Enum.reject(rows, &(&1.evidence_tier == "self_reported"))
      end

    display_rows = if visible == [], do: rows, else: visible

    header_anchor =
      Enum.find(rows, &(&1.evidence_tier == "curated_reference")) ||
        pick_machine_anchor(display_rows)

    {gen_rows, task_rows} =
      Enum.split_with(display_rows, &(&1.suite_category == "generation_speed"))

    task_sorted = Enum.sort_by(task_rows, &{-&1.headline_numeric, &1.model_display_name})
    gen_sorted = Enum.sort_by(gen_rows, &{-&1.headline_numeric, &1.model_display_name})
    head_to_head = build_head_to_head(display_rows)

    distinct_signers =
      display_rows
      |> Enum.map(& &1.signer_key_id)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> length()

    signed_count = Enum.count(display_rows, &(&1.evidence_tier == "cloak_signed"))
    curated_count = Enum.count(display_rows, &(&1.evidence_tier == "curated_reference"))
    self_reported_count = Enum.count(display_rows, &(&1.evidence_tier == "self_reported"))

    form = header_anchor.form_factor || "#{header_anchor.os} Machine"
    count = length(display_rows)

    headline_banner =
      "#{count} #{if(count == 1, do: "BENCHMARK", else: "BENCHMARKS")}. ONE #{String.upcase(form)}."

    %{
      id: selected.id,
      machine_slug: machine_slug,
      headline_banner: headline_banner,
      machine_title: "#{header_anchor.chip} · #{header_anchor.ram_gib} GB",
      subtitle: build_machine_subtitle(header_anchor),
      hardware: %{
        chip: header_anchor.chip,
        chip_family: header_anchor.chip_family,
        ram_gib: header_anchor.ram_gib,
        gpu_vram_gib: header_anchor.gpu_vram_gib,
        os: header_anchor.os,
        os_version: header_anchor.os_version,
        arch: header_anchor.arch,
        form_factor: header_anchor.form_factor
      },
      selected_submission: selected,
      submissions: display_rows,
      benchmark_count: count,
      task_benchmarks: task_sorted,
      generation_speed: gen_sorted,
      head_to_head: head_to_head,
      evidence_tier: resolve_group_tier(display_rows, distinct_signers),
      trust_summary: %{
        signed_count: signed_count,
        curated_count: curated_count,
        self_reported_count: self_reported_count,
        distinct_signers: distinct_signers,
        corroborated?: distinct_signers >= 3
      },
      signed_count: signed_count,
      permalink: "/cloak/benchmarks/#{selected.id}",
      machine_permalink: "/cloak/benchmarks/#{machine_slug}",
      card_png_url: "/cloak/benchmarks/card/#{selected.id}.png",
      poster_png_url: "/cloak/benchmarks/card/#{selected.id}.png?format=poster"
    }
  end

  defp build_machine_subtitle(sub) do
    mem =
      if is_integer(sub.gpu_vram_gib) do
        "#{sub.ram_gib} GB RAM · #{sub.gpu_vram_gib} GB VRAM"
      else
        "#{sub.ram_gib} GB unified"
      end

    os_str = if sub.os_version, do: "#{sub.os} #{sub.os_version}", else: sub.os
    "#{sub.chip} · #{mem} · #{os_str} · #{sub.arch}"
  end

  defp build_head_to_head(rows) do
    rows
    |> Enum.group_by(&{&1.model_display_name, &1.suite_id, &1.suite_digest_sha256})
    |> Enum.flat_map(fn {{model_name, suite_id, _digest}, group} ->
      distinct_setups = Enum.uniq_by(group, &(&1.setup_label || default_setup_label(&1)))

      case distinct_setups do
        [_, _ | _] ->
          [best, baseline | _] = Enum.sort_by(distinct_setups, & &1.headline_numeric, :desc)
          delta_pct = compute_delta_pct(best.headline_numeric, baseline.headline_numeric)

          [
            %{
              model_display_name: model_name,
              suite_id: suite_id,
              suite_used_for: best.suite_used_for,
              winner_setup: best.setup_label || default_setup_label(best),
              winner_value: best.headline_value,
              baseline_setup: baseline.setup_label || default_setup_label(baseline),
              baseline_value: baseline.headline_value,
              delta_label: format_delta(delta_pct)
            }
          ]

        _ ->
          []
      end
    end)
  end

  defp compute_delta_pct(best, baseline) when baseline > 0 do
    (best - baseline) / baseline * 100.0
  end

  defp compute_delta_pct(_best, _baseline), do: 0.0

  defp format_delta(pct) when pct > 0.05, do: "+#{Float.round(pct, 1)}%"
  defp format_delta(pct) when pct < -0.05, do: "#{Float.round(pct, 1)}%"
  defp format_delta(_pct), do: "0.0%"

  defp slugify(text) do
    text
    |> to_string()
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
  end

  # --- Curated Reference Baselines (clearly labeled `curated_reference`) ---

  @doc "Embedded curated reference snapshots clearly labeled `curated_reference`."
  @spec curated_submissions() :: [map()]
  def curated_submissions do
    [
      curated_row(
        "ref-m5-pro-qwen4-speed-splash",
        ~U[2026-12-12 18:00:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "mlx-community/Qwen4-35B-A3B-4bit",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: "Splash + RadixArk"
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Splash + RadixArk"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "121.2 tok/s",
          headline_numeric: 121.2,
          headline_unit: "tok/s",
          decode_tok_s: 121.2,
          prefill_tok_s: 890.4,
          ttft_ms: 210,
          peak_ram_gb: 22.4,
          context_tokens: 512,
          duration_ms: 14_820,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m5-pro-qwen4-speed-base",
        ~U[2026-12-12 17:45:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "mlx-community/Qwen4-35B-A3B-4bit",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Standard decode"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "89.6 tok/s",
          headline_numeric: 89.6,
          headline_unit: "tok/s",
          decode_tok_s: 89.6,
          prefill_tok_s: 842.0,
          ttft_ms: 245,
          peak_ram_gb: 22.1,
          context_tokens: 512,
          duration_ms: 18_420,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m5-pro-inkling-speed",
        ~U[2026-12-12 17:30:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "thinking-machines/Inkling-2-Mini-MLX-4bit",
          model_display_name: "Inkling 2 Mini",
          model_maker: "Thinking Machines",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Built-in Cloak runtime"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "104.8 tok/s",
          headline_numeric: 104.8,
          headline_unit: "tok/s",
          decode_tok_s: 104.8,
          prefill_tok_s: 1120.5,
          ttft_ms: 140,
          peak_ram_gb: 8.9,
          context_tokens: 512,
          duration_ms: 11_240,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m5-pro-qwen4-tools-lora",
        ~U[2026-12-12 17:15:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "mlx-community/Qwen4-35B-A3B-4bit",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: "tool-strict-lora-v1",
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit + tool-strict-lora-v1"
        },
        %{
          suite_id: "tool-call-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @tool_call_digest,
          suite_category: "tool_calling",
          suite_used_for: "Tool calling"
        },
        %{
          headline_value: "12/12",
          headline_numeric: 100.0,
          headline_unit: "%",
          decode_tok_s: 91.8,
          prefill_tok_s: 810.0,
          ttft_ms: 230,
          peak_ram_gb: 22.1,
          context_tokens: 2048,
          duration_ms: 24_600,
          cases_ok: 12,
          cases_total: 12,
          tokens_used: 3840,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m5-pro-qwen4-tools-base",
        ~U[2026-12-12 17:00:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "mlx-community/Qwen4-35B-A3B-4bit",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Base weights"
        },
        %{
          suite_id: "tool-call-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @tool_call_digest,
          suite_category: "tool_calling",
          suite_used_for: "Tool calling"
        },
        %{
          headline_value: "11/12",
          headline_numeric: 91.7,
          headline_unit: "%",
          decode_tok_s: 94.2,
          prefill_tok_s: 830.0,
          ttft_ms: 220,
          peak_ram_gb: 21.8,
          context_tokens: 2048,
          duration_ms: 23_900,
          cases_ok: 11,
          cases_total: 12,
          tokens_used: 3790,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m5-pro-whisper-turbo",
        ~U[2026-12-12 16:45:00.000000Z],
        "apple-m5-pro-64gb",
        %{
          chip: "Apple M5 Pro",
          chip_family: "M5 Pro",
          ram_gib: 64,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "Mac mini"
        },
        %{
          model_id: "mlx-community/whisper-large-v3-turbo",
          model_display_name: "Whisper Large v3 Turbo",
          model_maker: "OpenAI",
          quantization: "fp16",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX fp16 · Local Voice Notes"
        },
        %{
          suite_id: "whisper-local-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @whisper_digest,
          suite_category: "transcription",
          suite_used_for: "Voice transcription"
        },
        %{
          headline_value: "28.4x RT",
          headline_numeric: 28.4,
          headline_unit: "x RT",
          decode_tok_s: nil,
          prefill_tok_s: nil,
          ttft_ms: 90,
          peak_ram_gb: 2.1,
          context_tokens: nil,
          duration_ms: 2110,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: nil,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m4-max-qwen38-speed",
        ~U[2026-12-12 16:15:00.000000Z],
        "apple-m4-max-128gb",
        %{
          chip: "Apple M4 Max",
          chip_family: "M4 Max",
          ram_gib: 128,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "MacBook Pro"
        },
        %{
          model_id: "mlx-community/Qwen3.8-72B-Instruct-4bit",
          model_display_name: "Qwen3.8-72B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Unified 128 GB"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "42.6 tok/s",
          headline_numeric: 42.6,
          headline_unit: "tok/s",
          decode_tok_s: 42.6,
          prefill_tok_s: 390.2,
          ttft_ms: 410,
          peak_ram_gb: 46.2,
          context_tokens: 512,
          duration_ms: 28_900,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m4-max-qwen38-tools",
        ~U[2026-12-12 16:00:00.000000Z],
        "apple-m4-max-128gb",
        %{
          chip: "Apple M4 Max",
          chip_family: "M4 Max",
          ram_gib: 128,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "MacBook Pro"
        },
        %{
          model_id: "mlx-community/Qwen3.8-72B-Instruct-4bit",
          model_display_name: "Qwen3.8-72B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Strict JSON schema"
        },
        %{
          suite_id: "tool-call-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @tool_call_digest,
          suite_category: "tool_calling",
          suite_used_for: "Tool calling"
        },
        %{
          headline_value: "12/12",
          headline_numeric: 100.0,
          headline_unit: "%",
          decode_tok_s: 41.1,
          prefill_tok_s: 378.0,
          ttft_ms: 430,
          peak_ram_gb: 46.8,
          context_tokens: 2048,
          duration_ms: 52_100,
          cases_ok: 12,
          cases_total: 12,
          tokens_used: 3910,
          thermal_state: "fair"
        }
      ),
      curated_row(
        "ref-m4-max-inkling-speed",
        ~U[2026-12-12 15:45:00.000000Z],
        "apple-m4-max-128gb",
        %{
          chip: "Apple M4 Max",
          chip_family: "M4 Max",
          ram_gib: 128,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.2",
          arch: "arm64",
          form_factor: "MacBook Pro"
        },
        %{
          model_id: "thinking-machines/Inkling-2-Mini-MLX-4bit",
          model_display_name: "Inkling 2 Mini",
          model_maker: "Thinking Machines",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Built-in Cloak runtime"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "74.4 tok/s",
          headline_numeric: 74.4,
          headline_unit: "tok/s",
          decode_tok_s: 74.4,
          prefill_tok_s: 920.0,
          ttft_ms: 165,
          peak_ram_gb: 8.8,
          context_tokens: 512,
          duration_ms: 15_400,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-linux-rtx5090-qwen4-speed",
        ~U[2026-12-12 15:20:00.000000Z],
        "linux-rtx-5090-32gb",
        %{
          chip: "NVIDIA RTX 5090",
          chip_family: "RTX 5090",
          ram_gib: 64,
          gpu_vram_gib: 32,
          os: "Linux",
          os_version: "Ubuntu 24.04",
          arch: "x86_64",
          form_factor: "Linux Workstation"
        },
        %{
          model_id: "Qwen/Qwen4-35B-A3B-GGUF",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "Q4_K_M",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "llama.cpp",
          engine_version: "b4980",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "linux",
          setup_label: "llama.cpp CUDA · Q4_K_M"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "186.4 tok/s",
          headline_numeric: 186.4,
          headline_unit: "tok/s",
          decode_tok_s: 186.4,
          prefill_tok_s: 2640.0,
          ttft_ms: 95,
          peak_ram_gb: 21.6,
          context_tokens: 512,
          duration_ms: 9420,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-linux-rtx5090-qwen4-tools",
        ~U[2026-12-12 15:00:00.000000Z],
        "linux-rtx-5090-32gb",
        %{
          chip: "NVIDIA RTX 5090",
          chip_family: "RTX 5090",
          ram_gib: 64,
          gpu_vram_gib: 32,
          os: "Linux",
          os_version: "Ubuntu 24.04",
          arch: "x86_64",
          form_factor: "Linux Workstation"
        },
        %{
          model_id: "Qwen/Qwen4-35B-A3B-GGUF",
          model_display_name: "Qwen4-35B-A3B",
          model_maker: "Alibaba",
          quantization: "Q4_K_M",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "llama.cpp",
          engine_version: "b4980",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "linux",
          setup_label: "llama.cpp CUDA · Q4_K_M"
        },
        %{
          suite_id: "tool-call-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @tool_call_digest,
          suite_category: "tool_calling",
          suite_used_for: "Tool calling"
        },
        %{
          headline_value: "11/12",
          headline_numeric: 91.7,
          headline_unit: "%",
          decode_tok_s: 178.2,
          prefill_tok_s: 2480.0,
          ttft_ms: 105,
          peak_ram_gb: 21.9,
          context_tokens: 2048,
          duration_ms: 16_120,
          cases_ok: 11,
          cases_total: 12,
          tokens_used: 3810,
          thermal_state: "nominal"
        }
      ),
      curated_row(
        "ref-m3-pro-qwen35-speed",
        ~U[2026-12-12 14:30:00.000000Z],
        "apple-m3-pro-36gb",
        %{
          chip: "Apple M3 Pro",
          chip_family: "M3 Pro",
          ram_gib: 36,
          gpu_vram_gib: nil,
          os: "macOS",
          os_version: "26.1",
          arch: "arm64",
          form_factor: "MacBook Pro"
        },
        %{
          model_id: "mlx-community/Qwen3.5-9B-Instruct-4bit",
          model_display_name: "Qwen3.5-9B",
          model_maker: "Alibaba",
          quantization: "4-bit",
          adapter_name: nil,
          draft_model: nil
        },
        %{
          engine: "MLX",
          engine_version: "0.24.0",
          cloak_version: "0.11.0-beta.1",
          cloak_channel: "macos",
          setup_label: "MLX 4-bit · Local rewriter + chat"
        },
        %{
          suite_id: "speed-mem-v1",
          suite_version: "1.0.0",
          suite_digest_sha256: @speed_mem_digest,
          suite_category: "generation_speed",
          suite_used_for: "Text generation"
        },
        %{
          headline_value: "54.2 tok/s",
          headline_numeric: 54.2,
          headline_unit: "tok/s",
          decode_tok_s: 54.2,
          prefill_tok_s: 510.0,
          ttft_ms: 190,
          peak_ram_gb: 6.4,
          context_tokens: 512,
          duration_ms: 19_200,
          cases_ok: nil,
          cases_total: nil,
          tokens_used: 1024,
          thermal_state: "nominal"
        }
      )
    ]
  end

  defp curated_row(id, recorded_at, machine_slug, hw, model, rt, suite, metrics) do
    payload = %{
      "attribution" => %{
        "anonymous" => true,
        "handle" => "regents-reference",
        "source_url" => nil,
        "x_handle" => nil
      },
      "hardware" => %{
        "arch" => hw.arch,
        "chip" => hw.chip,
        "chip_family" => hw.chip_family,
        "form_factor" => hw.form_factor,
        "gpu_vram_gib" => hw.gpu_vram_gib,
        "os" => hw.os,
        "os_version" => hw.os_version,
        "ram_gib" => hw.ram_gib
      },
      "machine_slug" => machine_slug,
      "metrics" => %{
        "cases_ok" => metrics.cases_ok,
        "cases_total" => metrics.cases_total,
        "context_tokens" => metrics.context_tokens,
        "decode_tok_s" => metrics.decode_tok_s,
        "duration_ms" => metrics.duration_ms,
        "headline_numeric" => metrics.headline_numeric,
        "headline_unit" => metrics.headline_unit,
        "headline_value" => metrics.headline_value,
        "peak_ram_gb" => metrics.peak_ram_gb,
        "prefill_tok_s" => metrics.prefill_tok_s,
        "thermal_state" => metrics.thermal_state,
        "thinking_enabled" => false,
        "tokens_used" => metrics.tokens_used,
        "ttft_ms" => metrics.ttft_ms
      },
      "model" => %{
        "adapter_name" => model.adapter_name,
        "display_name" => model.model_display_name,
        "draft_model" => model.draft_model,
        "id" => model.model_id,
        "maker" => model.model_maker,
        "quantization" => model.quantization,
        "weights_sha256" => nil
      },
      "recorded_at" => DateTime.to_iso8601(recorded_at),
      "runtime" => %{
        "cloak_channel" => rt.cloak_channel,
        "cloak_version" => rt.cloak_version,
        "engine" => rt.engine,
        "engine_version" => rt.engine_version,
        "setup_label" => rt.setup_label
      },
      "suite" => %{
        "category" => suite.suite_category,
        "digest_sha256" => suite.suite_digest_sha256,
        "id" => suite.suite_id,
        "used_for" => suite.suite_used_for,
        "version" => suite.suite_version
      }
    }

    canonical = canonical_json(payload)
    digest = sha256_hex(canonical)

    %{
      id: id,
      schema_version: @schema_version,
      evidence_tier: "curated_reference",
      payload_sha256: digest,
      payload_canonical_json: canonical,
      signer_key_id: nil,
      public_key_b64: nil,
      signature_b64: nil,
      recorded_at: recorded_at,
      machine_slug: machine_slug,
      weights_sha256: nil,
      thinking_enabled: false,
      anonymous: true,
      attribution_handle: "regents-reference",
      attribution_x_handle: nil,
      attribution_source_url: nil,
      inserted_at: recorded_at,
      updated_at: recorded_at
    }
    |> Map.merge(hw)
    |> Map.merge(model)
    |> Map.merge(rt)
    |> Map.merge(suite)
    |> Map.merge(metrics)
  end
end
