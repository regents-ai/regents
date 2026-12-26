defmodule Regents.Techtree.Projects.Package do
  @moduledoc """
  Hardened single-pass in-memory reader and verifier for Techtree project archives:

  - Delivery packages (`read/1`, `read/2`): one gzipped tar produced by Uplift
    Factory (`uplift-package/1` for binary Skills or `uplift-package/2` for
    continuous Skills, Evals, Environments, Models and Forecasting), up to 128 MiB compressed / 256 MiB unpacked, one
    gzip stream with verified CRC-32/length trailer, at most 2,000 entries,
    plain files and folders inside one top-level lowercase-hyphenated directory
    (no links, devices, root paths, `..`, or duplicate paths), strict
    `manifest.json` verification, exact per-file size + SHA-256 verification,
    UTF-8 `report.md` (<= 1 MiB), and parsed `rerun/test.json` for
    `uplift-package/2`.
  - Intake material archives (`check_intake_archive/1`): bounded <= 5 MiB
    compressed / <= 25 MiB unpacked single-stream `.tar.gz` uploaded with a
    Factory order before `OrderBridge` claims it, with secret, private-key,
    VCS, and macOS metadata filtering matching `regents-cli`.

  Tar headers are walked in a single pass with zero-copy sub-binary slicing for
  extracted payloads (supporting POSIX USTAR, PAX extended headers, and GNU
  LongName entries) while verifying 512-byte header checksums.
  """

  alias Regents.Techtree.Factory.{AdoptionGate, PilotTrace}
  alias Regents.Techtree.Projects.{Manifest, SpecializationVerification}
  alias Regents.Techtree.Projects.Package.Verified

  # 128 MiB compressed / 256 MiB unpacked for 4B–8B LoRA adapter handovers.
  @max_bytes 134_217_728
  @max_unpacked 268_435_456
  @max_intake_bytes 5_242_880
  @max_intake_unpacked 26_214_400
  @max_entries 2_000
  @max_report 1_048_576
  @max_rerun_test 524_288
  @max_pax_header 65_536
  @folder ~r/\A[a-z0-9-]+\z/
  @zero_block :binary.copy(<<0>>, 512)

  # Matches regents-cli `orders.py` and uplift-factory `Job.Material` exactly.
  @disallowed_parts MapSet.new([
                      ".DS_Store",
                      ".git",
                      ".ssh",
                      ".venv",
                      "__MACOSX",
                      "__pycache__",
                      ".netrc"
                    ])
  @secret_part ~r/\A(\._.*|\.env(\.(?!example\z|sample\z|template\z).+|rc)?|id_(rsa|dsa|ecdsa|ed25519)|.*\.(pem|key|p12|pfx))\z/i

  @type t :: Verified.t()

  @doc "The maximum compressed size of a delivered project package, in bytes (128 MiB)."
  @spec max_bytes() :: pos_integer()
  def max_bytes, do: @max_bytes

  @doc "The maximum compressed size of an order intake archive, in bytes (5 MiB)."
  @spec max_intake_bytes() :: pos_integer()
  def max_intake_bytes, do: @max_intake_bytes

  @doc """
  Extracts regular file entries from a gzipped tar archive into a
  `%{relative_path => binary()}` map using the bounded single-pass reader
  (enforcing compressed size, unpacked size, entry count, and path safety).
  """
  @spec extract_files(binary(), keyword()) ::
          {:ok, %{String.t() => binary()}} | {:error, String.t()}
  def extract_files(bytes, opts \\ [])

  def extract_files(bytes, _opts) when not is_binary(bytes),
    do: {:error, "The package must be binary."}

  def extract_files(bytes, opts) do
    max_bytes = Keyword.get(opts, :max_bytes, @max_bytes)
    max_unpacked = Keyword.get(opts, :max_unpacked, @max_unpacked)
    mode = Keyword.get(opts, :mode, :extract)

    if byte_size(bytes) > max_bytes do
      {:error, "The archive exceeds its compressed size limit."}
    else
      with {:ok, tar} <- gunzip(bytes, max_unpacked),
           {:ok, %{files: files}} <- walk_tar(tar, mode) do
        {:ok, files}
      end
    end
  end

  @doc """
  Reads and strictly verifies a delivered `uplift-package/1` or `uplift-package/2`
  tarball.

  Options:
  - `:expected_sha256` — checked alongside decompression. A mismatch cancels the read before tar parsing.
  - `:expected_line` — verifies `manifest["line"]` matches the ordered lane.
  """
  @spec read(binary(), keyword()) :: {:ok, Verified.t()} | {:error, String.t()}
  def read(bytes, opts \\ [])

  def read(bytes, _opts) when not is_binary(bytes), do: {:error, "The package must be binary."}

  def read(bytes, _opts) when byte_size(bytes) > @max_bytes,
    do: {:error, "The package is over 128 MB."}

  def read(bytes, opts) do
    expected_sha = Keyword.get(opts, :expected_sha256)
    expected_line = Keyword.get(opts, :expected_line)

    with {:ok, tar, actual_sha} <- checked_gunzip(bytes, expected_sha),
         {:ok, %{entries: entries, files: raw_files}} <- walk_tar(tar, :extract),
         {:ok, folder} <- folder(entries),
         files <- strip_folder(raw_files, folder),
         {:ok, json} <- fetch(files, "manifest.json"),
         {:ok, manifest} <- Manifest.parse(json),
         line <- Manifest.line(manifest),
         :ok <- check_expected_line(line, expected_line),
         :ok <-
           check_order(files["rerun/order.json"], opts[:expected_order_id], manifest["job_id"]),
         :ok <- listed(manifest["files"], Map.delete(files, "manifest.json")),
         {:ok, report} <- report(files["report.md"]),
         {:ok, adoption_md} <- optional_utf8(files["ADOPTION.md"], "ADOPTION.md"),
         {:ok, skill_patch} <- optional_utf8(files["SKILL.md.patch"], "SKILL.md.patch"),
         {:ok, original_skill_md} <-
           optional_utf8(files["original/SKILL.md"], "original/SKILL.md"),
         {:ok, selected_skill_md} <-
           optional_utf8(
             files["selected/SKILL.md"] || files["SKILL.md"],
             "selected/SKILL.md"
           ),
         final_cases <- extract_final_cases(files),
         {:ok, env_evolution} <- extract_env_evolution(files),
         {:ok, adoption_gate} <- AdoptionGate.extract_from_files(files),
         {:ok, rerun_test} <- rerun_test(manifest, files),
         {:ok, spec_verif} <-
           SpecializationVerification.extract_and_verify(files, rerun_test, manifest["verdict"]),
         :ok <- check_model_adapter_requirement(line, files, spec_verif),
         :ok <- check_receipt(line, rerun_test),
         :ok <- check_managed(line, manifest, rerun_test, files, opts),
         :ok <- check_qualification(manifest, rerun_test, files, opts) do
      {:ok,
       %Verified{
         manifest: manifest,
         rerun_test: rerun_test,
         report: report,
         sha256: actual_sha,
         size: byte_size(bytes),
         bytes: bytes,
         line: line,
         adoption_md: adoption_md,
         skill_patch: skill_patch,
         original_skill_md: original_skill_md,
         selected_skill_md: selected_skill_md,
         final_cases: final_cases,
         env_evolution: env_evolution,
         specialization_verification: spec_verif,
         adoption_gate: adoption_gate
       }}
    end
  end

  @doc "Validates a customer material archive uploaded with a Factory order (<= 5 MiB)."
  @spec check_intake_archive(binary()) ::
          {:ok, %{sha256: String.t(), size: pos_integer()}} | {:error, String.t()}
  def check_intake_archive(bytes, mode \\ :intake)

  def check_intake_archive(bytes, _mode) when not is_binary(bytes) or byte_size(bytes) == 0,
    do: {:error, "The material archive is empty."}

  def check_intake_archive(bytes, _mode) when byte_size(bytes) > @max_intake_bytes,
    do: {:error, "The material archive is over 5 MB."}

  def check_intake_archive(bytes, mode)
      when mode in [
             :intake,
             :skills_pilot,
             :skills_pilot_synthesized,
             :agent_bench,
             :trace_autofa,
             :codebase_rl,
             :evals,
             :environments,
             :models,
             :forecasting,
             :model_climb
           ] do
    read_mode = if mode == :intake, do: :intake, else: :skills_pilot

    with {:ok, tar} <- gunzip(bytes, @max_intake_unpacked),
         {:ok, %{entries: entries, files: files}} <- walk_tar(tar, read_mode),
         true <- Enum.any?(entries, fn {_path, kind} -> kind == :file end),
         :ok <- check_pilot_files(mode, files) do
      {:ok, %{sha256: sha256(bytes), size: byte_size(bytes)}}
    else
      false -> {:error, "The material archive holds no files."}
      {:error, _reason} = error -> error
    end
  end

  @doc """
  Validates a Skills intake archive and returns its verified digest, `SKILL.md`
  contents, parsed evaluation cases (classic 3-field or `Skill2Env` rubric
  checks), optional `traces/*.jsonl` (`NeMo-Relay`), optional `env_request.json`
  (`synthesized_skill2env`), and any `references/` or `collateral/` files so
  intake gates and Fileverse storage inspect the exact validated bytes.
  """
  @spec inspect_skills_intake(binary(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def inspect_skills_intake(bytes, opts \\ [])

  def inspect_skills_intake(bytes, _opts) when not is_binary(bytes),
    do: {:error, "The material archive must be binary."}

  def inspect_skills_intake(<<>>, _opts), do: {:error, "The material archive is empty."}

  def inspect_skills_intake(bytes, _opts) when byte_size(bytes) > @max_intake_bytes,
    do: {:error, "The material archive is over 5 MB."}

  def inspect_skills_intake(bytes, opts) do
    allow_synth? = Keyword.get(opts, :allow_synthesized_env, false)
    allow_gate? = Keyword.get(opts, :allow_adoption_gate, false)

    with {:ok, tar} <- gunzip(bytes, @max_intake_unpacked),
         {:ok, %{entries: entries, files: files}} <- walk_tar(tar, :skills_pilot),
         true <- Enum.any?(entries, fn {_path, kind} -> kind == :file end),
         true <- map_size(files) <= 200,
         :ok <- check_skills_pilot_files(files, allow_synth?, allow_gate?) do
      {:ok, build_skills_intake_inspection(bytes, files, allow_synth?, allow_gate?)}
    else
      false ->
        {:error, "The material archive holds no files or exceeds 200 files."}

      {:error, _reason} = error ->
        error
    end
  end

  defp build_skills_intake_inspection(bytes, files, allow_synth?, allow_gate?) do
    [skill_path] = for {path, _} <- files, Path.basename(path) == "SKILL.md", do: path
    root = archive_root(skill_path)
    sorted_files = Enum.sort_by(files, &elem(&1, 0))
    env_request = parse_env_request(files[root <> "env_request.json"])
    gate_request = parse_env_request(files[root <> "adoption_gate_request.json"])
    proposed_skill_md = files[root <> "PROPOSED_SKILL.md"]
    cases = inspect_intake_cases(sorted_files, root)
    collateral_files = inspect_collateral_files(sorted_files, root)
    trace_files = inspect_trace_files(sorted_files, root)

    gate_meta =
      resolve_intake_gate_meta(
        allow_gate?,
        gate_request,
        proposed_skill_md,
        cases,
        allow_synth?,
        env_request
      )

    %{
      sha256: sha256(bytes),
      size: byte_size(bytes),
      root: root,
      skill_md: files[skill_path],
      proposed_skill_md: proposed_skill_md,
      skill_mode: gate_meta.skill_mode,
      gate_tier: gate_meta.gate_tier,
      target_harness: gate_meta.target_harness,
      adoption_gate_request: gate_request,
      cases: cases,
      case_count: length(cases),
      intervene_count: Enum.count(cases, &(&1[:kind] == "intervene")),
      back_off_count: Enum.count(cases, &(&1[:kind] == "back_off")),
      case_format: classify_case_format(cases, gate_meta.env_mode),
      env_mode: gate_meta.env_mode,
      env_request: env_request,
      collateral_files: collateral_files,
      has_collateral_files?: collateral_files != [],
      trace_files: trace_files,
      trace_count: Enum.reduce(trace_files, 0, &(&1.records + &2)),
      has_traces?: trace_files != [],
      file_count: map_size(files),
      paths: files |> Map.keys() |> Enum.map(&strip_root(&1, root)) |> Enum.sort()
    }
  end

  defp resolve_intake_gate_meta(
         allow_gate?,
         gate_request,
         proposed_skill_md,
         cases,
         allow_synth?,
         env_request
       ) do
    if adoption_gate_archive?(allow_gate?, gate_request, proposed_skill_md) do
      gate_tier = normalize_intake_tier(gate_request)

      %{
        skill_mode: "adoption_gate",
        gate_tier: gate_tier,
        target_harness: normalize_intake_harness(gate_request),
        env_mode: AdoptionGate.env_mode_for_tier(gate_tier)
      }
    else
      synth_declared? =
        allow_synth? or
          (is_map(env_request) and env_request["env_mode"] == "synthesized_skill2env")

      %{
        skill_mode: "uplift",
        gate_tier: nil,
        target_harness: nil,
        env_mode: resolve_intake_env_mode(cases, synth_declared?)
      }
    end
  end

  defp adoption_gate_archive?(allow_gate?, gate_request, proposed_raw) do
    allow_gate? or is_map(gate_request) or non_blank_binary?(proposed_raw)
  end

  defp non_blank_binary?(value) when is_binary(value), do: String.trim(value) != ""
  defp non_blank_binary?(_), do: false

  defp normalize_intake_tier(%{"gate_tier" => raw}) do
    case AdoptionGate.normalize_tier(raw) do
      {:ok, tier} -> tier
      _ -> "standard"
    end
  end

  defp normalize_intake_tier(_), do: "standard"

  defp normalize_intake_harness(%{"target_harness" => raw}) do
    case AdoptionGate.validate_target_harness(raw) do
      {:ok, harness} -> harness
      _ -> AdoptionGate.default_harness()
    end
  end

  defp normalize_intake_harness(_), do: AdoptionGate.default_harness()

  defp archive_root(skill_path) do
    case Path.dirname(skill_path) do
      "." -> ""
      dir -> dir <> "/"
    end
  end

  defp inspect_intake_cases(sorted_files, root) do
    cases_dir = root <> "cases"

    for {path, raw} <- sorted_files,
        Path.dirname(path) == cases_dir and Path.extname(path) == ".json" and
          not String.starts_with?(Path.basename(path), "."),
        {:ok, parsed} <- [Jason.decode(raw)] do
      format_inspected_case(strip_root(path, root), parsed)
    end
  end

  defp inspect_collateral_files(sorted_files, root) do
    for {path, raw} <- sorted_files,
        rel = strip_root(path, root),
        String.starts_with?(rel, "references/") or String.starts_with?(rel, "collateral/") do
      utf8? = String.valid?(raw)

      %{
        path: rel,
        size: byte_size(raw),
        sha256: sha256(raw),
        utf8?: utf8?,
        content: if(utf8?, do: raw, else: nil)
      }
    end
  end

  defp inspect_trace_files(sorted_files, root) do
    for {path, raw} <- sorted_files,
        rel = strip_root(path, root),
        String.starts_with?(rel, "traces/") and Path.extname(rel) in [".jsonl", ".json"] do
      %{
        path: rel,
        size: byte_size(raw),
        sha256: sha256(raw),
        records: count_non_blank_lines(raw)
      }
    end
  end

  defp count_non_blank_lines(raw) do
    if String.valid?(raw) do
      raw
      |> String.split("\n", trim: true)
      |> Enum.count(&(String.trim(&1) != ""))
    else
      0
    end
  end

  defp resolve_intake_env_mode(_cases, true), do: "synthesized_skill2env"
  defp resolve_intake_env_mode([], _synth?), do: "synthesized_skill2env"
  defp resolve_intake_env_mode(_cases, _synth?), do: "supplied_cases"

  defp strip_root(path, ""), do: path
  defp strip_root(path, root), do: String.replace_prefix(path, root, "")

  defp check_pilot_files(:intake, _files), do: :ok
  defp check_pilot_files(:skills_pilot, files), do: check_skills_pilot_files(files, false)

  defp check_pilot_files(:skills_pilot_synthesized, files),
    do: check_skills_pilot_files(files, true)

  defp check_pilot_files(lane, files), do: Regents.Techtree.Factory.Materials.check(lane, files)

  defp check_skills_pilot_files(files, allow_synthesized_env?, allow_adoption_gate? \\ false) do
    with {:ok, root} <- validate_single_skill_root(files),
         cases = collect_case_bytes(files, root),
         env_req = parse_env_request(files[root <> "env_request.json"]),
         gate_req = parse_env_request(files[root <> "adoption_gate_request.json"]),
         proposed_raw = files[root <> "PROPOSED_SKILL.md"],
         gate_declared? = adoption_gate_archive?(allow_adoption_gate?, gate_req, proposed_raw),
         :ok <- validate_adoption_gate_proposed(gate_declared?, proposed_raw),
         synth_declared? = synth_allowed?(allow_synthesized_env?, gate_declared?, env_req),
         :ok <- validate_skills_cases_or_synth(cases, synth_declared?) do
      :ok
    else
      _ ->
        {:error,
         "Include SKILL.md and either at least three cases/<id>.json files (classic {prompt, answer, wrong} or Skill2Env {prompt, checks}), OR opt into Skill2Env auto-synthesis (synthesize_env: true / env_request.json), OR include PROPOSED_SKILL.md for Skill Adoption Gate."}
    end
  end

  defp validate_single_skill_root(files) do
    skills = for {path, _bytes} <- files, Path.basename(path) == "SKILL.md", do: path

    with [skill] <- skills,
         [_] <- Path.split(Path.dirname(skill)),
         true <- String.valid?(files[skill]) and String.trim(files[skill]) != "",
         root = archive_root(skill),
         true <- Enum.all?(Map.keys(files), &String.starts_with?(&1, root)) do
      {:ok, root}
    else
      _ -> :error
    end
  end

  defp collect_case_bytes(files, root) do
    cases_dir = root <> "cases"

    for {path, bytes} <- files,
        Path.dirname(path) == cases_dir and Path.extname(path) == ".json" and
          not String.starts_with?(Path.basename(path), "."),
        do: bytes
  end

  defp synth_allowed?(allow_synth?, gate_declared?, env_req) do
    allow_synth? or gate_declared? or
      (is_map(env_req) and env_req["env_mode"] == "synthesized_skill2env")
  end

  defp validate_adoption_gate_proposed(false, _proposed), do: :ok

  defp validate_adoption_gate_proposed(true, proposed)
       when is_binary(proposed) do
    if String.valid?(proposed) and String.trim(proposed) != "", do: :ok, else: :error
  end

  defp validate_adoption_gate_proposed(true, _proposed), do: :error

  defp validate_skills_cases_or_synth([], true), do: :ok

  defp validate_skills_cases_or_synth(cases, true) when is_list(cases) do
    prompts = Enum.map(cases, &pilot_prompt/1)
    if nil not in prompts and Enum.uniq(prompts) == prompts, do: :ok, else: :error
  end

  defp validate_skills_cases_or_synth([_, _, _ | _] = cases, false) do
    prompts = Enum.map(cases, &pilot_prompt/1)
    if nil not in prompts and Enum.uniq(prompts) == prompts, do: :ok, else: :error
  end

  defp validate_skills_cases_or_synth(_cases, _synth?), do: :error

  defp parse_env_request(raw) when is_binary(raw) and byte_size(raw) <= 65_536 do
    case Jason.decode(raw) do
      {:ok, %{} = map} -> map
      _ -> nil
    end
  end

  defp parse_env_request(_), do: nil

  defp format_inspected_case(rel_path, %{"prompt" => prompt, "checks" => checks} = parsed)
       when is_list(checks) do
    %{
      path: rel_path,
      format: "rubric_checks",
      kind: normalize_inspected_kind(parsed["kind"]),
      prompt: String.trim(prompt),
      checks: checks,
      checks_count: length(checks),
      category: parsed["category"],
      oracle_response: parsed["oracle_response"],
      nop_response: parsed["nop_response"],
      answer: parsed["answer"],
      wrong: parsed["wrong"]
    }
  end

  defp format_inspected_case(rel_path, %{"prompt" => prompt} = parsed) do
    %{
      path: rel_path,
      format: "binary_exact",
      kind: normalize_inspected_kind(parsed["kind"]),
      prompt: String.trim(prompt),
      answer: parsed["answer"],
      wrong: parsed["wrong"]
    }
  end

  defp normalize_inspected_kind(kind) do
    case AdoptionGate.normalize_case_kind(kind) do
      {:ok, normalized} -> normalized
      _ -> nil
    end
  end

  defp classify_case_format([], "synthesized_skill2env"), do: "synthesized"

  defp classify_case_format(cases, env_mode) do
    cond do
      AdoptionGate.adoption_gate_env_mode?(env_mode) ->
        "paired_contrast"

      Enum.any?(cases, &(&1[:kind] in ["intervene", "back_off"])) ->
        "paired_contrast"

      cases == [] ->
        "binary_exact"

      true ->
        formats = cases |> Enum.map(&Map.get(&1, :format, "binary_exact")) |> Enum.uniq()

        case formats do
          [single] -> single
          _ -> "mixed"
        end
    end
  end

  defp pilot_prompt(bytes) do
    case Jason.decode(bytes) do
      {:ok, %{"prompt" => prompt, "answer" => answer, "wrong" => wrong} = data} ->
        extra_keys = Map.keys(data) -- ["prompt", "answer", "wrong", "kind", "id"]

        if extra_keys == [] and valid_optional_case_kind?(data["kind"]) do
          binary_case_prompt(prompt, answer, wrong)
        end

      {:ok, %{"prompt" => prompt, "checks" => [_ | _] = checks} = data} ->
        if valid_optional_case_kind?(data["kind"]) do
          rubric_case_prompt(prompt, checks)
        end

      _ ->
        nil
    end
  end

  defp valid_optional_case_kind?(kind) do
    match?({:ok, _}, AdoptionGate.normalize_case_kind(kind))
  end

  defp binary_case_prompt(prompt, answer, wrong) do
    if valid_prompt?(prompt) and valid_answer_pair?(answer, wrong),
      do: String.trim(prompt)
  end

  defp rubric_case_prompt(prompt, checks) do
    if valid_prompt?(prompt) and Enum.all?(checks, &valid_rubric_check?/1),
      do: String.trim(prompt)
  end

  defp valid_prompt?(prompt), do: is_binary(prompt) and String.trim(prompt) != ""

  defp valid_answer_pair?(answer, wrong) do
    is_binary(answer) and answer != "" and scorer_trim(answer) == answer and
      is_binary(wrong) and scorer_trim(wrong) not in ["", answer]
  end

  defp valid_rubric_check?(%{"type" => type} = check)
       when is_binary(type) and type != "" and map_size(check) >= 2,
       do: true

  defp valid_rubric_check?(_), do: false

  # Python's str.strip in the factory also strips the four ASCII information separators.
  defp scorer_trim(text), do: String.replace(text, ~r/\A[\s\x1C-\x1F]+|[\s\x1C-\x1F]+\z/u, "")

  @doc "The sha256 of `bytes`, in lowercase hex."
  @spec sha256(binary()) :: String.t()
  def sha256(bytes), do: :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

  @doc "Returns true if a path segment is disallowed in intake archives (secrets, VCS, macOS metadata)."
  @spec disallowed_intake_part?(String.t()) :: boolean()
  def disallowed_intake_part?(part) when is_binary(part) do
    MapSet.member?(@disallowed_parts, part) or Regex.match?(@secret_part, part)
  end

  defp checked_gunzip(bytes, expected_sha) do
    task = Regents.BoundedTask.start(fn -> gunzip(bytes, @max_unpacked) end)
    actual_sha = sha256(bytes)

    case check_expected_sha(actual_sha, expected_sha) do
      :ok ->
        case Regents.BoundedTask.await(task, :infinity) do
          {:ok, {:ok, tar}} -> {:ok, tar, actual_sha}
          {:ok, {:error, _reason} = error} -> error
          {:exit, _reason} -> {:error, "The package isn't a gzipped file, or it is cut short."}
        end

      error ->
        Regents.BoundedTask.cancel(task)
        error
    end
  end

  defp check_expected_sha(_actual, nil), do: :ok
  defp check_expected_sha(actual, expected) when actual == expected, do: :ok

  defp check_expected_sha(_actual, _expected),
    do: {:error, "The package bytes do not match the declared sha256."}

  defp check_expected_line(_actual, nil), do: :ok
  defp check_expected_line(actual, expected) when actual == expected, do: :ok

  defp check_expected_line(actual, expected),
    do:
      {:error,
       "Delivered package line (#{actual}) does not match the ordered lane (#{expected})."}

  defp gunzip(bytes, _max_unpacked) when byte_size(bytes) < 18,
    do: {:error, "The package isn't a gzipped file, or it is cut short."}

  defp gunzip(bytes, max_unpacked) do
    z = :zlib.open()

    try do
      # Gzip mode verifies CRC-32 and ISIZE. Reject any input past the first stream.
      :ok = :zlib.inflateInit(z, 31, :error)
      inflate(z, :zlib.safeInflate(z, bytes), [], 0, max_unpacked)
    rescue
      ErlangError -> {:error, "The package isn't a gzipped file, or it is cut short."}
    after
      :zlib.close(z)
    end
  end

  defp inflate(z, {state, out}, pieces, size, max_unpacked) do
    size = size + IO.iodata_length(out)

    cond do
      size > max_unpacked ->
        {:error, "The package unpacks past its size limit."}

      state == :finished ->
        :ok = :zlib.inflateEnd(z)
        {:ok, IO.iodata_to_binary(Enum.reverse([out | pieces]))}

      true ->
        inflate(z, :zlib.safeInflate(z, []), [out | pieces], size, max_unpacked)
    end
  end

  # Single-pass POSIX/USTAR/PAX/GNU-LongName tar walker with zero-copy sub-binary slicing.
  defp walk_tar(tar, mode) do
    state = %{
      entries: %{},
      files: %{},
      count: 0,
      global_pax: %{},
      next_pax: %{},
      next_longname: nil,
      mode: mode
    }

    walk_blocks(tar, 0, byte_size(tar), state)
  end

  defp walk_blocks(_tar, offset, total, state) when offset == total do
    {:ok, %{entries: state.entries, files: state.files}}
  end

  defp walk_blocks(_tar, offset, total, _state) when total - offset < 512 do
    {:error, "The package isn't a tar file."}
  end

  defp walk_blocks(tar, offset, total, state) do
    header = binary_part(tar, offset, 512)

    if header == @zero_block do
      {:ok, %{entries: state.entries, files: state.files}}
    else
      with :ok <- verify_header_checksum(header),
           {:ok, typeflag, raw_name, raw_size} <- parse_header(header),
           data_offset <- offset + 512,
           {:ok, size} <- resolve_size(typeflag, raw_size, state),
           :ok <- check_data_bounds(data_offset, size, total),
           next_offset <- data_offset + padded_size(size),
           {:ok, next_state} <-
             handle_tar_entry(tar, typeflag, raw_name, data_offset, size, state) do
        walk_blocks(tar, next_offset, total, next_state)
      end
    end
  end

  defp verify_header_checksum(header) do
    stored_raw = binary_part(header, 148, 8)

    with {:ok, stored} <- parse_octal(stored_raw) do
      prefix_sum = sum_bytes(binary_part(header, 0, 148), 0)
      suffix_sum = sum_bytes(binary_part(header, 156, 356), 0)
      # The 8-byte checksum field counts as 8 ASCII spaces (0x20 * 8 = 256).
      computed = prefix_sum + 256 + suffix_sum

      if computed == stored, do: :ok, else: {:error, "The package isn't a tar file."}
    end
  end

  defp sum_bytes(<<b, rest::binary>>, acc), do: sum_bytes(rest, acc + b)
  defp sum_bytes(<<>>, acc), do: acc

  defp parse_header(header) do
    name_part = trim_nul(binary_part(header, 0, 100))
    size_field = binary_part(header, 124, 12)
    typeflag = :binary.at(header, 156)
    magic = binary_part(header, 257, 6)
    prefix_part = if magic == "ustar\0", do: trim_nul(binary_part(header, 345, 155)), else: ""

    raw_name =
      case {prefix_part, name_part} do
        {"", name} -> name
        {prefix, name} -> prefix <> "/" <> name
      end

    with {:ok, size} <- parse_size(size_field) do
      {:ok, typeflag, raw_name, size}
    end
  end

  defp resolve_size(typeflag, raw_size, _state) when typeflag in [?x, ?g, ?L], do: {:ok, raw_size}

  defp resolve_size(_typeflag, raw_size, state) do
    pax_size = Map.get(state.next_pax, "size") || Map.get(state.global_pax, "size")

    case pax_size do
      nil ->
        {:ok, raw_size}

      val ->
        case Integer.parse(val) do
          {n, ""} when n >= 0 -> {:ok, n}
          _other -> {:error, "The package isn't a tar file."}
        end
    end
  end

  defp check_data_bounds(data_offset, size, total) when data_offset + size <= total, do: :ok

  defp check_data_bounds(_data_offset, _size, _total),
    do: {:error, "The package isn't a tar file."}

  defp padded_size(0), do: 0
  defp padded_size(size), do: div(size + 511, 512) * 512

  defp handle_tar_entry(_tar, ?x, _raw_name, _data_offset, size, _state)
       when size > @max_pax_header,
       do: {:error, "The package isn't a tar file."}

  defp handle_tar_entry(tar, ?x, _raw_name, data_offset, size, state) do
    with {:ok, attrs} <- parse_pax(binary_part(tar, data_offset, size)) do
      {:ok, %{state | next_pax: Map.merge(state.next_pax, attrs)}}
    end
  end

  defp handle_tar_entry(_tar, ?g, _raw_name, _data_offset, size, _state)
       when size > @max_pax_header,
       do: {:error, "The package isn't a tar file."}

  defp handle_tar_entry(tar, ?g, _raw_name, data_offset, size, state) do
    with {:ok, attrs} <- parse_pax(binary_part(tar, data_offset, size)) do
      {:ok, %{state | global_pax: Map.merge(state.global_pax, attrs)}}
    end
  end

  defp handle_tar_entry(_tar, ?L, _raw_name, _data_offset, size, _state)
       when size > @max_pax_header,
       do: {:error, "The package isn't a tar file."}

  defp handle_tar_entry(tar, ?L, _raw_name, data_offset, size, state) do
    long_name = tar |> binary_part(data_offset, size) |> trim_nul()
    {:ok, %{state | next_longname: long_name}}
  end

  defp handle_tar_entry(tar, typeflag, raw_name, data_offset, size, state) do
    count = state.count + 1

    if count > @max_entries do
      {:error, "The package holds more than 2,000 entries."}
    else
      effective_name =
        Map.get(state.next_pax, "path") ||
          state.next_longname ||
          Map.get(state.global_pax, "path") ||
          raw_name

      kind = classify_typeflag(typeflag, effective_name)

      with {:ok, path} <- validate_entry_path(effective_name, state.mode),
           {:ok, entries, files} <-
             record_tar_entry(
               state.entries,
               state.files,
               path,
               kind,
               tar,
               data_offset,
               size,
               state.mode
             ) do
        {:ok,
         %{
           state
           | entries: entries,
             files: files,
             count: count,
             next_pax: %{},
             next_longname: nil
         }}
      end
    end
  end

  defp classify_typeflag(?5, _name), do: :directory
  defp classify_typeflag(?2, _name), do: :symlink
  defp classify_typeflag(?1, _name), do: :hard_link

  defp classify_typeflag(flag, name) when flag in [0, ?0] do
    if String.ends_with?(name, "/"), do: :directory, else: :regular
  end

  defp classify_typeflag(_other, _name), do: :other

  defp record_tar_entry(entries, files, "", _kind, _tar, _data_offset, _size, _mode),
    do: {:ok, entries, files}

  defp record_tar_entry(entries, files, path, :directory, _tar, _data_offset, _size, _mode),
    do: {:ok, Map.put_new(entries, path, :folder), files}

  defp record_tar_entry(_entries, _files, path, kind, _tar, _data_offset, _size, _mode)
       when kind in [:symlink, :hard_link],
       do: {:error, "The package holds a link, #{path}. Only files are allowed."}

  defp record_tar_entry(_entries, _files, path, :other, _tar, _data_offset, _size, _mode),
    do: {:error, "The package holds #{path}, which isn't a file."}

  defp record_tar_entry(entries, files, path, :regular, tar, data_offset, size, mode) do
    if Map.has_key?(entries, path) do
      {:error, "The package holds #{path} twice."}
    else
      next_entries = Map.put(entries, path, :file)

      next_files =
        if mode in [:extract, :skills_pilot],
          do: Map.put(files, path, binary_part(tar, data_offset, size)),
          else: files

      {:ok, next_entries, next_files}
    end
  end

  defp validate_entry_path(raw, mode) do
    if String.valid?(raw) do
      normalized = normalize_path(raw)
      check_path_safety(normalized, raw, mode)
    else
      {:error, "The package holds a name that isn't UTF-8."}
    end
  end

  defp normalize_path(raw) do
    raw
    |> String.trim_trailing("/")
    |> strip_leading_dot_slashes()
  end

  defp strip_leading_dot_slashes("./" <> rest), do: strip_leading_dot_slashes(rest)
  defp strip_leading_dot_slashes("."), do: ""
  defp strip_leading_dot_slashes(other), do: other

  defp check_path_safety("", _raw, _mode), do: {:ok, ""}

  defp check_path_safety(path, raw, mode) do
    parts = String.split(path, "/")

    cond do
      String.contains?(raw, <<0>>) ->
        {:error, "The package holds a path with a NUL byte."}

      String.starts_with?(raw, "/") ->
        {:error, "The package holds #{path}, a path from the root of a disk."}

      String.contains?(raw, "\\") ->
        {:error, "The package holds #{path}, which uses a backslash."}

      ".." in parts ->
        {:error, "The package holds #{path}, a path that leaves the package."}

      mode in [:intake, :skills_pilot] and Enum.any?(parts, &disallowed_intake_part?/1) ->
        {:error,
         "The material archive contains a sensitive or disallowed entry (#{path}); remove secrets, private keys, .git, and macOS metadata before uploading."}

      true ->
        {:ok, path}
    end
  end

  defp parse_pax(bin), do: parse_pax_records(bin, %{})

  defp parse_pax_records(<<>>, acc), do: {:ok, acc}

  defp parse_pax_records(bin, acc) do
    case :binary.match(bin, " ") do
      {space_pos, 1} when space_pos > 0 ->
        len_str = binary_part(bin, 0, space_pos)

        with {record_len, ""} when record_len > space_pos + 1 and record_len <= byte_size(bin) <-
               Integer.parse(len_str),
             record <- binary_part(bin, space_pos + 1, record_len - space_pos - 1),
             true <- String.ends_with?(record, "\n"),
             body <- binary_part(record, 0, byte_size(record) - 1),
             [key, value] <- String.split(body, "=", parts: 2) do
          rest = binary_part(bin, record_len, byte_size(bin) - record_len)
          parse_pax_records(rest, Map.put(acc, key, value))
        else
          _other -> {:error, "The package isn't a tar file."}
        end

      _other ->
        {:error, "The package isn't a tar file."}
    end
  end

  # Handles standard ASCII octal AND GNU/POSIX base-256 unsigned sizes.
  defp parse_size(<<128, rest::binary-size(11)>>) do
    {:ok, :binary.decode_unsigned(rest, :big)}
  end

  defp parse_size(field), do: parse_octal(field)

  defp parse_octal(field) do
    cleaned =
      field
      |> trim_nul()
      |> String.trim()

    case cleaned do
      "" ->
        {:ok, 0}

      digits ->
        case Integer.parse(digits, 8) do
          {n, ""} when n >= 0 -> {:ok, n}
          _other -> {:error, "The package isn't a tar file."}
        end
    end
  end

  defp trim_nul(bin) do
    case :binary.match(bin, <<0>>) do
      {pos, 1} -> binary_part(bin, 0, pos)
      :nomatch -> bin
    end
  end

  defp folder(entries) do
    paths = entries |> Map.keys() |> Enum.sort()

    case Enum.find(paths, &(entries[&1] == :file and top(&1) == &1)) do
      nil ->
        paths |> Enum.map(&top/1) |> Enum.uniq() |> one_folder()

      loose ->
        {:error,
         "The package holds #{loose} outside a folder. Everything in it sits in one folder."}
    end
  end

  defp one_folder([]), do: {:error, "The package is empty."}

  defp one_folder([first, second | _more]) do
    {:error,
     "The package holds #{first} and #{second} at its top level. Everything in it sits in one folder."}
  end

  defp one_folder([folder]) do
    if folder =~ @folder,
      do: {:ok, folder},
      else:
        {:error,
         "The package's folder is #{folder}. Its name may use only lower-case letters, digits and hyphens."}
  end

  defp top(path), do: path |> String.split("/", parts: 2) |> hd()

  defp strip_folder(files, folder) do
    prefix = folder <> "/"
    Map.new(files, fn {path, bytes} -> {String.replace_prefix(path, prefix, ""), bytes} end)
  end

  defp fetch(files, path) do
    case Map.fetch(files, path) do
      {:ok, bytes} -> {:ok, bytes}
      :error -> {:error, "The package has no #{path}."}
    end
  end

  defp listed(listed, files) do
    by_path = Map.new(listed, &{&1["path"], &1})

    cond do
      unlisted = files |> Map.keys() |> Enum.sort() |> Enum.find(&(not Map.has_key?(by_path, &1))) ->
        {:error, "The package holds #{unlisted}, which manifest.json doesn't list."}

      missing = Enum.find(listed, &(not Map.has_key?(files, &1["path"]))) ->
        {:error, "manifest.json lists #{missing["path"]}, which the package doesn't hold."}

      other = Enum.find(listed, &(byte_size(files[&1["path"]]) != &1["size_bytes"])) ->
        {:error, "#{other["path"]} isn't the size manifest.json gives."}

      other = Enum.find(listed, &(sha256(files[&1["path"]]) != &1["sha256"])) ->
        {:error, "#{other["path"]} doesn't match its sha256 in manifest.json."}

      true ->
        :ok
    end
  end

  defp report(bytes) when byte_size(bytes) > @max_report, do: {:error, "report.md is over 1 MB."}

  defp report(bytes) do
    if String.valid?(bytes), do: {:ok, bytes}, else: {:error, "report.md isn't UTF-8 text."}
  end

  defp optional_utf8(nil, _name), do: {:ok, nil}

  defp optional_utf8(bytes, name) when byte_size(bytes) > @max_report,
    do: {:error, "#{name} is over 1 MB."}

  defp optional_utf8(bytes, name) do
    if String.valid?(bytes), do: {:ok, bytes}, else: {:error, "#{name} isn't UTF-8 text."}
  end

  defp check_order(_bytes, nil, _job), do: :ok

  defp check_order(bytes, order, job) do
    with true <- is_binary(bytes) and byte_size(bytes) <= 512,
         {:ok, %{"order_id" => ^order, "job_id" => ^job}} <-
           Manifest.decode_unique(bytes, "rerun/order.json") do
      :ok
    else
      _ -> {:error, "The package belongs to a different order or has no matching order receipt."}
    end
  end

  defp check_model_adapter_requirement(:models, files, spec_verif) do
    has_adapter? =
      Map.has_key?(files, "adapter/adapter_config.json") and
        Map.has_key?(files, "adapter/adapter_model.safetensors")

    has_plan? =
      Map.has_key?(files, "plan/rl.toml") or
        (Map.has_key?(files, "plan/sft.toml") and Map.has_key?(files, "plan/dataset/train.jsonl"))

    cond do
      SpecializationVerification.baseline_retained?(spec_verif) ->
        :ok

      not has_adapter? ->
        {:error,
         "Models packages without adapter weights require verified specialization_verification with baseline_retained: true."}

      not has_plan? ->
        {:error,
         "In manifest.json, files must list plan/rl.toml or both plan/sft.toml and plan/dataset/train.jsonl."}

      true ->
        :ok
    end
  end

  defp check_model_adapter_requirement(_line, _files, _spec_verif), do: :ok

  defp check_managed(:model_climb, manifest, receipt, files, _opts) do
    Regents.Techtree.Projects.ManagedReceipt.check(
      :model_climb,
      manifest["verdict"],
      receipt,
      files
    )
  end

  defp check_managed(line, manifest, receipt, files, opts) do
    if opts[:managed_lane?] == true and line in [:evals, :environments, :models, :forecasting],
      do:
        Regents.Techtree.Projects.ManagedReceipt.check(line, manifest["verdict"], receipt, files),
      else: :ok
  end

  defp check_receipt(
         :forecasting,
         %{"kind" => "forecasting", "signal_contract" => %{"license" => license}}
       )
       when license in ["Apache-2.0", "MIT", "BSD-3-Clause"],
       do: :ok

  defp check_receipt(:forecasting, %{"signal_contract" => %{} = _contract}),
    do: {:error, "Forecasting signal_contract.license must be Apache-2.0, MIT, or BSD-3-Clause."}

  defp check_receipt(:forecasting, %{"signal_contract" => _other}),
    do: {:error, "Forecasting signal_contract must be an object."}

  defp check_receipt(:forecasting, %{"kind" => "forecasting"}),
    do:
      {:error,
       "Forecasting rerun/test.json must include signal_contract.license (Apache-2.0, MIT, or BSD-3-Clause)."}

  defp check_receipt(:forecasting, _),
    do: {:error, "Forecasting rerun/test.json must have kind forecasting."}

  defp check_receipt(:skills, nil), do: :ok

  defp check_receipt(:skills, %{"kind" => "skills_baseline"}), do: :ok

  defp check_receipt(:skills, %{"scoring" => %{"rule" => rule}}) when rule in ["brier", "crps"],
    do: :ok

  defp check_receipt(:skills, _),
    do: {:error, "Continuous Skills packages must use Brier or CRPS scoring."}

  defp check_receipt(:model_climb, %{"kind" => "model_climb"}), do: :ok

  defp check_receipt(:model_climb, _),
    do: {:error, "Model Climb rerun/test.json must have kind model_climb."}

  defp check_receipt(_, _), do: :ok

  # The diagnostic stops before any rewrite. A finished comparison must instead
  # document a starting score below the cutoff before it can determine a fee.
  defp check_qualification(
         %{"line" => "skills", "verdict" => verdict},
         %{"kind" => "skills_baseline"} = test,
         files,
         _opts
       ) do
    with {:ok, solved, attempts, ids} <- qualification_counts(test["qualification"]),
         true <- verdict == "not_improved" and 10 * solved >= 9 * attempts,
         true <-
           Map.has_key?(files, "original/SKILL.md") and
             Map.has_key?(files, "rerun/customer_test.py"),
         true <- Enum.all?(ids, &Map.has_key?(files, "rerun/qualification/#{&1}.json")) do
      :ok
    else
      _ ->
        {:error,
         "The baseline diagnostic must include a rerunnable original score of at least 90% on the qualification cases."}
    end
  end

  defp check_qualification(manifest, _test, files, opts) do
    if Keyword.get(opts, :skills_pilot?, false) do
      with %{"schema" => "uplift-package/1", "line" => "skills"} <- manifest,
           {:ok, json} <- Map.fetch(files, "rerun/qualification.json"),
           true <- byte_size(json) <= @max_rerun_test,
           {:ok, evidence} <- Manifest.decode_unique(json, "rerun/qualification.json"),
           {:ok, solved, attempts, _ids} <- qualification_counts(evidence),
           true <- 10 * solved < 9 * attempts do
        :ok
      else
        _ ->
          {:error,
           "A pilot comparison requires a recorded starting score below 90% on the qualification cases."}
      end
    else
      :ok
    end
  end

  defp qualification_counts(%{
         "scope" => "working",
         "solved" => solved,
         "attempts" => attempts,
         "threshold_percent" => 90,
         "case_ids" => [_ | _] = ids
       })
       when is_integer(solved) and is_integer(attempts) and solved >= 0 and solved <= attempts do
    if attempts == 3 * length(ids) and length(ids) == MapSet.size(MapSet.new(ids)) and
         Enum.all?(ids, &(is_binary(&1) and &1 != "")) do
      {:ok, solved, attempts, ids}
    else
      :error
    end
  end

  defp qualification_counts(_), do: :error

  defp rerun_test(%{"schema" => "uplift-package/2", "line" => line}, files) do
    case Map.get(files, "rerun/test.json") do
      nil ->
        {:error, "The package has no rerun/test.json."}

      bytes when byte_size(bytes) > @max_rerun_test ->
        {:error, "rerun/test.json is over 512 KB."}

      bytes ->
        case decode_receipt(bytes, line) do
          {:error, reason} when is_binary(reason) -> {:error, reason}
          {:ok, %{} = test_config} -> {:ok, test_config}
          _other -> {:error, "rerun/test.json isn't a valid JSON object."}
        end
    end
  end

  defp rerun_test(_manifest, _files), do: {:ok, nil}
  # A duplicate license or enclosing contract has no unambiguous commercial terms.
  defp decode_receipt(bytes, line) when line in ["forecasting", "model_climb"],
    do: Manifest.decode_unique(bytes, "rerun/test.json")

  defp decode_receipt(bytes, _line), do: Jason.decode(bytes)

  defp extract_final_cases(files) when is_map(files) do
    for {path, raw} <- files,
        (String.starts_with?(path, "cases/final/") or
           String.starts_with?(path, "env/final/frozen_final/")) and
          Path.extname(path) == ".json",
        {:ok, %{"prompt" => prompt} = parsed} <- [Jason.decode(raw)],
        is_binary(prompt),
        into: %{} do
      id = Path.basename(path, ".json")

      base = %{
        path: path,
        prompt: String.trim(prompt),
        answer: parsed["answer"],
        wrong: parsed["wrong"]
      }

      enriched =
        if is_list(parsed["checks"]) do
          Map.merge(base, %{
            format: "rubric_checks",
            checks_count: length(parsed["checks"]),
            category: parsed["category"],
            oracle_response: parsed["oracle_response"]
          })
        else
          base
        end

      {id, enriched}
    end
  end

  defp extract_env_evolution(files) when is_map(files) do
    env_entries =
      for {path, raw} <- files,
          String.starts_with?(path, "env/initial/") or String.starts_with?(path, "env/final/"),
          do: {path, raw}

    case env_entries do
      [] -> {:ok, nil}
      entries -> build_env_evolution(files, entries)
    end
  end

  defp build_env_evolution(files, env_entries) do
    with :ok <- check_env_files_no_cost_leaks(env_entries),
         {:ok, initial_manifest} <-
           decode_optional_env_json(
             files["env/initial/env_manifest.json"],
             "env/initial/env_manifest.json"
           ),
         {:ok, final_manifest} <-
           decode_optional_env_json(
             files["env/final/env_manifest.json"],
             "env/final/env_manifest.json"
           ),
         {:ok, initial_eval} <-
           decode_optional_env_json(
             files["env/initial/skillevaluator_report.json"],
             "env/initial/skillevaluator_report.json"
           ),
         {:ok, final_eval} <-
           decode_optional_env_json(
             files["env/final/skillevaluator_report.json"],
             "env/final/skillevaluator_report.json"
           ),
         :ok <- verify_frozen_final_immutability(initial_manifest, final_manifest) do
      {:ok,
       assemble_env_evolution(
         initial_manifest,
         final_manifest,
         initial_eval,
         final_eval,
         extract_regression_probes(files)
       )}
    end
  end

  defp assemble_env_evolution(initial_manifest, final_manifest, initial_eval, final_eval, probes) do
    init_sha = map_field(initial_manifest, "frozen_final_sha256")
    final_sha = map_field(final_manifest, "frozen_final_sha256")

    %{
      "schema" =>
        map_field(final_manifest, "schema") ||
          map_field(initial_manifest, "schema") ||
          "techtree.skill-env.v1",
      "initial" => initial_manifest,
      "final" => final_manifest,
      "frozen_final_sha256" => final_sha || init_sha,
      "frozen_final_untouched" => frozen_final_untouched(init_sha, final_sha, final_manifest),
      "skillevaluator_score_before" =>
        map_field(initial_manifest, "skillevaluator_score") ||
          map_field(final_manifest, "skillevaluator_score_before") ||
          map_field(initial_eval, "overall_score"),
      "skillevaluator_score_after" =>
        map_field(final_manifest, "skillevaluator_score_after") ||
          map_field(final_eval, "overall_score"),
      "regression_probes_added" =>
        map_field(final_manifest, "regression_probes_added") || length(probes),
      "regression_probes" => probes
    }
  end

  defp map_field(map, key) when is_map(map), do: Map.get(map, key)
  defp map_field(_other, _key), do: nil

  defp frozen_final_untouched(init_sha, final_sha, final_manifest)
       when is_binary(init_sha) and is_binary(final_sha) do
    init_sha == final_sha and map_field(final_manifest, "frozen_final_untouched") != false
  end

  defp frozen_final_untouched(_init_sha, _final_sha, %{"frozen_final_untouched" => untouched})
       when is_boolean(untouched),
       do: untouched

  defp frozen_final_untouched(_init_sha, _final_sha, _final_manifest), do: nil

  defp decode_optional_env_json(nil, _path), do: {:ok, nil}

  defp decode_optional_env_json(raw, path)
       when is_binary(raw) and byte_size(raw) <= @max_rerun_test do
    case Jason.decode(raw) do
      {:ok, %{} = map} -> {:ok, map}
      _ -> {:error, "#{path} isn't a valid JSON object."}
    end
  end

  defp decode_optional_env_json(_raw, path), do: {:error, "#{path} is over 512 KB."}

  defp check_env_files_no_cost_leaks(env_entries) do
    Enum.reduce_while(env_entries, :ok, &check_env_entry_cost_leak/2)
  end

  defp check_env_entry_cost_leak({path, raw}, :ok) do
    if Path.extname(path) == ".json" and json_has_cost_leak?(raw) do
      {:halt, {:error, "#{path} exposes internal cost or CU telemetry."}}
    else
      {:cont, :ok}
    end
  end

  defp json_has_cost_leak?(raw) do
    case Jason.decode(raw) do
      {:ok, decoded} -> has_internal_cost_key?(decoded)
      _ -> false
    end
  end

  defp has_internal_cost_key?(map) when is_map(map) do
    PilotTrace.contains_cost_key?(map) or
      Enum.any?(map, fn {k, v} ->
        lower = k |> to_string() |> String.downcase()

        lower in ["cogs", "cu_spent", "api_usd", "total_api_usd", "colab_cu"] or
          String.contains?(lower, "cogs") or
          has_internal_cost_key?(v)
      end)
  end

  defp has_internal_cost_key?(list) when is_list(list),
    do: Enum.any?(list, &has_internal_cost_key?/1)

  defp has_internal_cost_key?(_), do: false

  defp verify_frozen_final_immutability(
         %{"frozen_final_sha256" => init_sha},
         %{"frozen_final_sha256" => final_sha} = final_manifest
       )
       when is_binary(init_sha) and is_binary(final_sha) do
    cond do
      init_sha != final_sha ->
        {:error,
         "Coupled environment frozen_final_sha256 changed between Initial Env and Final Env."}

      final_manifest["frozen_final_untouched"] == false ->
        {:error, "Coupled environment reported frozen_final_untouched as false."}

      true ->
        :ok
    end
  end

  defp verify_frozen_final_immutability(_initial, %{"frozen_final_untouched" => false}) do
    {:error, "Coupled environment reported frozen_final_untouched as false."}
  end

  defp verify_frozen_final_immutability(_initial, _final), do: :ok

  defp extract_regression_probes(files) do
    files
    |> Enum.filter(fn {path, _raw} ->
      String.starts_with?(path, "env/final/regression_probes/") and Path.extname(path) == ".json"
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.take(50)
    |> Enum.flat_map(fn {path, raw} ->
      case Jason.decode(raw) do
        {:ok, %{} = parsed} ->
          [
            %{
              "id" => parsed["id"] || Path.basename(path, ".json"),
              "path" => path,
              "category" => parsed["category"] || "boundary_regression",
              "targeted_rule" => parsed["targeted_rule"] || parsed["rule"],
              "prompt" =>
                if(is_binary(parsed["prompt"]),
                  do: String.slice(String.trim(parsed["prompt"]), 0, 280)
                ),
              "checks_count" =>
                if(is_list(parsed["checks"]), do: length(parsed["checks"]), else: 0)
            }
          ]

        _ ->
          []
      end
    end)
  end
end
