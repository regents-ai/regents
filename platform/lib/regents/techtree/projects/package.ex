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

  alias Regents.Techtree.Projects.Manifest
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
         {:ok, rerun_test} <- rerun_test(manifest, files),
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
         final_cases: final_cases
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
  contents, parsed evaluation cases, and any `references/` or `collateral/`
  files so intake gates and Fileverse storage inspect the exact validated bytes.
  """
  @spec inspect_skills_intake(binary()) :: {:ok, map()} | {:error, String.t()}
  def inspect_skills_intake(bytes) when not is_binary(bytes),
    do: {:error, "The material archive must be binary."}

  def inspect_skills_intake(<<>>), do: {:error, "The material archive is empty."}

  def inspect_skills_intake(bytes) when byte_size(bytes) > @max_intake_bytes,
    do: {:error, "The material archive is over 5 MB."}

  def inspect_skills_intake(bytes) do
    with {:ok, tar} <- gunzip(bytes, @max_intake_unpacked),
         {:ok, %{entries: entries, files: files}} <- walk_tar(tar, :skills_pilot),
         true <- Enum.any?(entries, fn {_path, kind} -> kind == :file end),
         true <- map_size(files) <= 200,
         :ok <- check_pilot_files(:skills_pilot, files) do
      [skill_path] = for {path, _} <- files, Path.basename(path) == "SKILL.md", do: path
      root = if(Path.dirname(skill_path) == ".", do: "", else: Path.dirname(skill_path) <> "/")

      cases =
        for {path, raw} <- Enum.sort_by(files, &elem(&1, 0)),
            Path.dirname(path) == root <> "cases" and Path.extname(path) == ".json" and
              not String.starts_with?(Path.basename(path), "."),
            {:ok, parsed} <- [Jason.decode(raw)] do
          %{
            path: strip_root(path, root),
            prompt: String.trim(parsed["prompt"]),
            answer: parsed["answer"],
            wrong: parsed["wrong"]
          }
        end

      collateral_files =
        for {path, raw} <- Enum.sort_by(files, &elem(&1, 0)),
            rel = strip_root(path, root),
            String.starts_with?(rel, "references/") or String.starts_with?(rel, "collateral/") do
          %{
            path: rel,
            size: byte_size(raw),
            sha256: sha256(raw),
            utf8?: String.valid?(raw),
            content: if(String.valid?(raw), do: raw, else: nil)
          }
        end

      {:ok,
       %{
         sha256: sha256(bytes),
         size: byte_size(bytes),
         root: root,
         skill_md: files[skill_path],
         cases: cases,
         case_count: length(cases),
         collateral_files: collateral_files,
         has_collateral_files?: collateral_files != [],
         file_count: map_size(files),
         paths: files |> Map.keys() |> Enum.map(&strip_root(&1, root)) |> Enum.sort()
       }}
    else
      false ->
        {:error, "The material archive holds no files or exceeds 200 files."}

      {:error, _reason} = error ->
        error
    end
  end

  defp strip_root(path, ""), do: path
  defp strip_root(path, root), do: String.replace_prefix(path, root, "")

  defp check_pilot_files(:intake, _files), do: :ok

  defp check_pilot_files(:skills_pilot, files) do
    skills = for {path, _bytes} <- files, Path.basename(path) == "SKILL.md", do: path

    with [skill] <- skills,
         [_] <- Path.split(Path.dirname(skill)),
         true <- String.valid?(files[skill]) and String.trim(files[skill]) != "",
         root = if(Path.dirname(skill) == ".", do: "", else: Path.dirname(skill) <> "/"),
         true <- Enum.all?(Map.keys(files), &String.starts_with?(&1, root)),
         cases =
           for(
             {path, bytes} <- files,
             Path.dirname(path) == root <> "cases" and Path.extname(path) == ".json" and
               not String.starts_with?(Path.basename(path), "."),
             do: bytes
           ),
         [_, _, _ | _] <- cases,
         prompts = Enum.map(cases, &pilot_prompt/1),
         false <- nil in prompts,
         true <- Enum.uniq(prompts) == prompts do
      :ok
    else
      _ ->
        {:error,
         "Include SKILL.md and at least three cases/<id>.json files. Each must contain only prompt, answer and wrong text. Use distinct prompts, a nonempty answer without surrounding whitespace, and a different wrong answer."}
    end
  end

  defp check_pilot_files(lane, files), do: Regents.Techtree.Factory.Materials.check(lane, files)

  defp pilot_prompt(bytes) do
    with {:ok, %{"prompt" => prompt, "answer" => answer, "wrong" => wrong} = data} <-
           Jason.decode(bytes),
         true <- map_size(data) == 3,
         true <- is_binary(prompt) and String.trim(prompt) != "",
         true <- is_binary(answer) and answer != "" and scorer_trim(answer) == answer,
         true <- is_binary(wrong) and scorer_trim(wrong) not in ["", answer] do
      String.trim(prompt)
    else
      _ -> nil
    end
  end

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
        String.starts_with?(path, "cases/final/") and Path.extname(path) == ".json",
        {:ok, %{"prompt" => prompt} = parsed} <- [Jason.decode(raw)],
        is_binary(prompt),
        into: %{} do
      id = Path.basename(path, ".json")

      {id,
       %{
         path: path,
         prompt: String.trim(prompt),
         answer: parsed["answer"],
         wrong: parsed["wrong"]
       }}
    end
  end
end
