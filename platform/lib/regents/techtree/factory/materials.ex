defmodule Regents.Techtree.Factory.Materials do
  @moduledoc false

  alias Regents.Techtree.Factory.{ForecastMaterials, Offer}

  def check(:environments, files) do
    skill =
      case material_root(files, "SKILL.md") do
        {:ok, root} -> files[root <> "SKILL.md"]
        :error -> nil
      end

    if (is_nil(skill) or text?(skill)) and not Enum.any?(files, &external_source?/1),
      do: :ok,
      else: {:error, Offer.details(:environments, nil).intake}
  end

  def check(:agent_bench, files) do
    has_text_setup? =
      Enum.any?(files, fn {_path, bytes} -> text?(bytes) end)

    if has_text_setup? and not Enum.any?(files, &external_source?/1),
      do: :ok,
      else:
        {:error,
         "Include at least one non-empty UTF-8 personal agent setup file (INSTRUCTIONS.md, SOUL.md, AGENTS.md, RULES.md, CLAUDE.md, SKILL.md, or tool_policy.json) without submodules, Git LFS pointers, or secrets."}
  end

  def check(:trace_autofa, files) do
    has_traces? =
      Enum.any?(files, fn {path, bytes} ->
        ext = Path.extname(path)
        ext in [".jsonl", ".json", ".txt", ".parquet", ".yaml", ".yml"] and byte_size(bytes) > 0
      end)

    if has_traces? and not Enum.any?(files, &external_source?/1),
      do: :ok,
      else:
        {:error,
         "Include at least one non-empty Harbor, NeMo Gym, nemo-relay/1, Verifiers, or JSONL trace file without submodules, Git LFS pointers, or secrets."}
  end

  def check(:codebase_rl, files) do
    has_request? =
      Enum.any?(files, fn {path, bytes} ->
        Path.basename(path) == "request.json" and byte_size(bytes) > 0 and text?(bytes)
      end)

    if has_request? and not Enum.any?(files, &external_source?/1),
      do: :ok,
      else:
        {:error,
         "Include a valid codebase-rl/request.json specifying repo_url, model_tier, and compute_disclosure_accepted: true without submodules, Git LFS pointers, or secrets."}
  end

  def check(lane, files) do
    with {:ok, root} <- material_root(files, "description.md"),
         true <- text?(files[root <> "description.md"]),
         true <- valid?(lane, files, root) do
      :ok
    else
      _ -> {:error, Offer.details(lane, nil).intake}
    end
  end

  defp external_source?({name, bytes}) do
    Path.basename(name) == ".gitmodules" or
      String.starts_with?(bytes, "version https://git-lfs.github.com/spec/v1")
  end

  defp material_root(files, name) do
    if Map.has_key?(files, name) do
      {:ok, ""}
    else
      case Map.keys(files) |> Enum.map(&(Path.split(&1) |> hd())) |> Enum.uniq() do
        [dir] -> {:ok, dir <> "/"}
        _ -> :error
      end
    end
  end

  defp valid?(:forecasting, files, root),
    do: ForecastMaterials.valid?(files[root <> "series.csv"])

  defp valid?(lane, files, root) do
    prompts =
      for {path, bytes} <- files,
          Path.dirname(path) == root <> "cases",
          Path.extname(path) == ".json",
          do: prompt(lane, bytes)

    length(prompts) >= min_cases(lane) and nil not in prompts and Enum.uniq(prompts) == prompts
  end

  defp min_cases(:evals), do: 10
  defp min_cases(:models), do: 30
  defp min_cases(:model_climb), do: 3

  defp prompt(lane, bytes) do
    with {:ok, %{"prompt" => prompt, "answer" => answer} = obj} <- Jason.decode(bytes),
         true <- map_size(obj) == 2 and text?(prompt) and text?(answer),
         true <- trim(answer) == answer and fits?(lane, prompt, answer) do
      trim(prompt)
    else
      _ -> nil
    end
  end

  defp fits?(:evals, _, _), do: true
  defp fits?(:model_climb, _, _), do: true

  defp fits?(:models, prompt, answer),
    do:
      fits_codepoints?(prompt, 8000) and fits_codepoints?(answer, 2000) and
        not String.contains?(answer, ["\n", "\r"])

  defp fits_codepoints?("", _), do: true
  defp fits_codepoints?(_, 0), do: false

  defp fits_codepoints?(<<_::utf8, rest::binary>>, available),
    do: fits_codepoints?(rest, available - 1)

  defp trim(value), do: String.replace(value, ~r/\A[\s\x1C-\x1F]+|[\s\x1C-\x1F]+\z/u, "")

  defp text?(value), do: is_binary(value) and String.valid?(value) and trim(value) != ""
end
