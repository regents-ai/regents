defmodule Regents.Techtree.Billing.Intake do
  @moduledoc """
  Lane-polymorphic `$0` preflight intake validation and deterministic `.tar.gz`
  packing for self-serve Skill Uplift (`:skills`) and Environment Uplift
  (`:environments`).

  Always runs BEFORE any x402 facilitator, EVM RPC, or Stripe Checkout API call
  so malformed requests fail cleanly with HTTP 422 at `$0` cost.
  """

  alias Regents.Techtree.Factory.SkillsX402Promo
  alias Regents.Techtree.Projects.Package

  @max_intake_bytes 5_242_880
  @max_intake_base64 4 * div(@max_intake_bytes + 2, 3) + 64
  @max_inline_text_bytes 524_288
  @max_inline_tasks 100
  @allowed_harnesses ~w(harbor openenv verifiers)
  @sha256_pattern ~r/\A[0-9a-fA-F]{64}\z/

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

  @doc "Packs a deterministic sorted list of `{path, binary}` entries into a `.tar.gz` binary."
  @spec pack_tgz([{String.t(), binary()}]) :: binary()
  def pack_tgz(entries) when is_list(entries) do
    entries
    |> Enum.sort_by(&elem(&1, 0))
    |> make_raw_tar()
    |> :zlib.gzip()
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
