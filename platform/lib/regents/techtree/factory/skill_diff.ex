defmodule Regents.Techtree.Factory.SkillDiff do
  @moduledoc """
  Pure-Elixir line-level `SKILL.md` diff and edit-rationale extractor for
  delivered Skill Uplift packages.

  Computes both unified and side-by-side diffs directly via `List.myers_difference/2`
  when original and revised `SKILL.md` texts are available, and gracefully falls
  back to parsing `SKILL.md.patch` for legacy archives where only the unified
  patch is stored in `project.manifest`.
  """

  alias Regents.Techtree.Projects.Package

  @max_render_lines 600
  @hunk_header ~r/\A@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/

  @doc """
  Extracts original `SKILL.md`, revised `SKILL.md`, `SKILL.md.patch`, and
  original intake case prompts from available order/project artifacts.
  """
  @spec build_for_delivery(keyword()) :: map() | nil
  def build_for_delivery(opts) when is_list(opts) do
    manifest = Keyword.get(opts, :manifest) || %{}
    intake_opts = [allow_synthesized_env: Keyword.get(opts, :allow_synthesized_env, false)]
    intake = read_intake(Keyword.get(opts, :material_archive), intake_opts)
    package = read_package(Keyword.get(opts, :package_archive), manifest)

    original = manifest["original_skill_md"] || package.original_skill_md || intake.skill_md
    revised = manifest["selected_skill_md"] || package.selected_skill_md
    patch = manifest["skill_patch"] || package.skill_patch
    rationale = extract_rationale(manifest, Keyword.get(opts, :live_progress) || %{})

    delivery_diff(original, revised, patch, rationale)
  end

  defp read_intake(bytes, opts) do
    case Package.inspect_skills_intake(bytes, opts) do
      {:ok, intake} -> intake
      _ -> %{skill_md: nil, cases: []}
    end
  end

  defp read_package(bytes, manifest) do
    with true <- is_binary(bytes),
         true <- is_nil(manifest["selected_skill_md"]) or is_nil(manifest["original_skill_md"]),
         {:ok, package} <- Package.read(bytes) do
      package
    else
      _ -> %{original_skill_md: nil, selected_skill_md: nil, skill_patch: nil}
    end
  end

  defp delivery_diff(original, revised, _patch, rationale)
       when is_binary(original) and is_binary(revised),
       do: build(original, revised, rationale: rationale)

  defp delivery_diff(_original, revised, patch, rationale) do
    cond do
      is_binary(patch) and String.trim(patch) != "" ->
        from_patch(patch, revised_md: revised, rationale: rationale)

      is_binary(revised) and String.trim(revised) != "" ->
        revised_only(revised, rationale: rationale)

      true ->
        nil
    end
  end

  @doc "Computes unified and side-by-side diffs from original and revised `SKILL.md` strings."
  @spec build(String.t(), String.t(), keyword()) :: map()
  def build(original_md, revised_md, opts \\ [])
      when is_binary(original_md) and is_binary(revised_md) do
    chunks = List.myers_difference(split_lines(original_md), split_lines(revised_md))

    {rows, _} =
      Enum.flat_map_reduce(chunks, {1, 1}, fn {kind, lines}, numbers ->
        Enum.map_reduce(lines, numbers, &number_line(kind, &1, &2))
      end)

    result(:full, original_md, revised_md, rows, opts)
  end

  @doc "Builds a visual diff structure from a unified `SKILL.md.patch` fallback."
  @spec from_patch(String.t(), keyword()) :: map()
  def from_patch(patch_text, opts \\ []) when is_binary(patch_text) do
    rows = patch_text |> split_lines() |> parse_patch_lines()
    result(:patch, nil, Keyword.get(opts, :revised_md), rows, opts)
  end

  @doc "Extracts original intake cases keyed by case ID (stem of `cases/<id>.json`)."
  @spec extract_intake_cases(binary() | nil, keyword()) :: %{optional(String.t()) => map()}
  def extract_intake_cases(bytes, opts \\ []) do
    bytes
    |> read_intake(opts)
    |> Map.get(:cases)
    |> list_or_empty()
    |> Map.new(fn c ->
      id = Path.basename(c.path, ".json")
      {id, %{prompt: c.prompt, answer: c.answer, wrong: c.wrong, path: c.path}}
    end)
  end

  defp revised_only(revised_md, opts) do
    rows =
      revised_md
      |> split_lines()
      |> Enum.with_index(fn text, offset -> row(:eq, text, nil, offset + 1) end)

    result(:revised_only, nil, revised_md, rows, opts)
  end

  defp result(mode, original, revised, rows, opts) do
    counts = Enum.frequencies_by(rows, & &1.kind)
    total = length(rows)
    {original_chars, original_tokens} = text_size(original)
    {revised_chars, revised_tokens} = text_size(revised)

    %{
      mode: mode,
      changed?: Map.has_key?(counts, :ins) or Map.has_key?(counts, :del),
      original_md: original,
      revised_md: revised,
      unified_lines: Enum.take(rows, @max_render_lines),
      side_by_side_rows: Enum.take(side_rows(mode, rows), @max_render_lines),
      truncated?: total > @max_render_lines,
      total_diff_lines: total,
      stats: %{
        added_lines: Map.get(counts, :ins, 0),
        removed_lines: Map.get(counts, :del, 0),
        unchanged_lines: Map.get(counts, :eq, 0),
        original_chars: original_chars,
        revised_chars: revised_chars,
        char_delta: if(original_chars, do: revised_chars - original_chars),
        original_tokens_est: original_tokens,
        revised_tokens_est: revised_tokens,
        token_delta: if(original_tokens, do: revised_tokens - original_tokens)
      },
      rationale: Keyword.get(opts, :rationale, [])
    }
  end

  defp row(kind, text, old_line \\ nil, new_line \\ nil),
    do: %{kind: kind, text: text, old_line: old_line, new_line: new_line}

  defp number_line(:eq, text, {old, new}), do: {row(:eq, text, old, new), {old + 1, new + 1}}
  defp number_line(:del, text, {old, new}), do: {row(:del, text, old), {old + 1, new}}
  defp number_line(:ins, text, {old, new}), do: {row(:ins, text, nil, new), {old, new + 1}}

  defp parse_patch_lines(lines) do
    {rows, _state} = Enum.flat_map_reduce(lines, :header, &parse_patch_line/2)
    rows
  end

  defp parse_patch_line("@@" <> _ = line, _state),
    do: {[row(:hunk, line)], parse_hunk_state(line)}

  defp parse_patch_line("diff --git " <> _, _state), do: {[], :header}
  defp parse_patch_line("--- " <> _, :header), do: {[], :header}
  defp parse_patch_line("---\t" <> _, :header), do: {[], :header}
  defp parse_patch_line("+++ " <> _, :header), do: {[], :header}
  defp parse_patch_line("+++\t" <> _, :header), do: {[], :header}

  defp parse_patch_line("+" <> rest, {:hunk, old_rem, new_rem}),
    do: {[row(:ins, rest)], advance_hunk(old_rem, max(new_rem - 1, 0))}

  defp parse_patch_line("-" <> rest, {:hunk, old_rem, new_rem}),
    do: {[row(:del, rest)], advance_hunk(max(old_rem - 1, 0), new_rem)}

  defp parse_patch_line(" " <> rest, {:hunk, old_rem, new_rem}),
    do: {[row(:eq, rest)], advance_hunk(max(old_rem - 1, 0), max(new_rem - 1, 0))}

  defp parse_patch_line("\\" <> _ = line, {:hunk, _old_rem, _new_rem} = state),
    do: {[row(:eq, line)], state}

  defp parse_patch_line("", {:hunk, old_rem, new_rem}) when old_rem > 0 and new_rem > 0,
    do: {[row(:eq, "")], advance_hunk(old_rem - 1, new_rem - 1)}

  defp parse_patch_line("+" <> rest, {:hunk, :unbounded}),
    do: {[row(:ins, rest)], {:hunk, :unbounded}}

  defp parse_patch_line("-" <> rest, {:hunk, :unbounded}),
    do: {[row(:del, rest)], {:hunk, :unbounded}}

  defp parse_patch_line(" " <> rest, {:hunk, :unbounded}),
    do: {[row(:eq, rest)], {:hunk, :unbounded}}

  defp parse_patch_line(line, {:hunk, :unbounded}),
    do: {[row(:eq, line)], {:hunk, :unbounded}}

  defp parse_patch_line("+" <> rest, :header), do: {[row(:ins, rest)], :header}
  defp parse_patch_line("-" <> rest, :header), do: {[row(:del, rest)], :header}
  defp parse_patch_line(" " <> rest, :header), do: {[row(:eq, rest)], :header}
  defp parse_patch_line("", :header), do: {[], :header}
  defp parse_patch_line(line, :header), do: {[row(:eq, line)], :header}

  defp parse_hunk_state(line) do
    case Regex.run(@hunk_header, line) do
      [_, _old_start, old_count, _new_start, new_count] ->
        advance_hunk(parse_hunk_count(old_count), parse_hunk_count(new_count))

      [_, _old_start, old_count, _new_start] ->
        advance_hunk(parse_hunk_count(old_count), 1)

      _ ->
        {:hunk, :unbounded}
    end
  end

  defp parse_hunk_count(""), do: 1
  defp parse_hunk_count(str), do: String.to_integer(str)

  defp advance_hunk(0, 0), do: :header
  defp advance_hunk(old_rem, new_rem), do: {:hunk, old_rem, new_rem}

  # Replacements can span the unified display limit. Pair only full diffs before truncating.
  defp side_rows(:full, rows), do: Stream.unfold({[], rows}, &next_pair/1)
  defp side_rows(:patch, rows), do: Stream.map(rows, &side_row/1)
  defp side_rows(:revised_only, rows), do: Stream.map(rows, &%{left: nil, right: right(&1)})

  # Pair pending deletions with immediately following insertions, in order.
  defp next_pair({[del | pending], [%{kind: :ins} = ins | rest]}),
    do: {%{left: left(del), right: right(ins)}, {pending, rest}}

  defp next_pair({[del | pending], rest}), do: {side_row(del), {pending, rest}}

  defp next_pair({[], [%{kind: :del} | _] = rows}) do
    {removed, rest} = Enum.split_while(rows, &(&1.kind == :del))
    next_pair({removed, rest})
  end

  defp next_pair({[], [line | rest]}), do: {side_row(line), {[], rest}}
  defp next_pair({[], []}), do: nil

  defp side_row(%{kind: :ins} = line), do: %{left: nil, right: right(line)}
  defp side_row(%{kind: :del} = line), do: %{left: left(line), right: nil}
  defp side_row(line), do: %{left: left(line), right: right(line)}

  defp left(line), do: %{line: line.old_line, kind: line.kind, text: line.text}
  defp right(line), do: %{line: line.new_line, kind: line.kind, text: line.text}

  defp extract_rationale(manifest, live_progress) do
    rounds =
      live_progress["rounds"]
      |> list_or_empty()
      |> Enum.filter(&(&1["kept"] == true))
      |> Enum.map(&round_reason/1)

    selection =
      manifest["selection"]
      |> list_or_empty()
      |> Enum.filter(&(&1["selected"] == true or &1["outcome"] == "selected"))
      |> Enum.map(&selection_reason/1)

    (rounds ++ selection)
    |> Enum.uniq_by(& &1.detail)
    |> Enum.take(6)
  end

  defp list_or_empty(value) when is_list(value), do: value
  defp list_or_empty(_), do: []

  defp round_reason(round) do
    family = round["family"] || "revision"
    gain = round["marginal_gain_pp"]
    suffix = if is_number(gain), do: " (+#{gain} pp)", else: ""
    summary = round["summary"] || "Accepted #{family} edit in round #{round["round"]}#{suffix}."
    %{label: "Round #{round["round"]} · #{family}", detail: summary}
  end

  defp selection_reason(candidate) do
    note =
      candidate["summary"] || candidate["note"] ||
        "Selected on choosing split (#{candidate["solved"]}/#{candidate["attempts"]})."

    %{label: to_string(candidate["candidate"] || "Selected revision"), detail: note}
  end

  defp split_lines(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.split("\n")
  end

  defp text_size(text) when is_binary(text),
    do: {String.length(text), max(1, div(byte_size(text) + 3, 4))}

  defp text_size(_), do: {nil, nil}
end
