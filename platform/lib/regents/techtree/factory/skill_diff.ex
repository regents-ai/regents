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

  @doc """
  Extracts original `SKILL.md`, revised `SKILL.md`, `SKILL.md.patch`, and
  original intake case prompts from available order/project artifacts.
  """
  @spec build_for_delivery(keyword()) :: map() | nil
  def build_for_delivery(opts) when is_list(opts) do
    manifest = Keyword.get(opts, :manifest) || %{}
    material_bytes = Keyword.get(opts, :material_archive)
    package_bytes = Keyword.get(opts, :package_archive)
    live_progress = Keyword.get(opts, :live_progress) || %{}

    intake =
      if is_binary(material_bytes) do
        case Package.inspect_skills_intake(material_bytes) do
          {:ok, data} -> data
          _ -> nil
        end
      end

    package_verified =
      if is_binary(package_bytes) and
           (is_nil(manifest["selected_skill_md"]) or is_nil(manifest["original_skill_md"])) do
        case Package.read(package_bytes) do
          {:ok, verified} -> verified
          _ -> nil
        end
      end

    original_md =
      manifest["original_skill_md"] ||
        (package_verified && package_verified.original_skill_md) ||
        (intake && intake.skill_md)

    revised_md =
      manifest["selected_skill_md"] ||
        (package_verified && package_verified.selected_skill_md)

    patch_text =
      manifest["skill_patch"] ||
        (package_verified && package_verified.skill_patch)

    rationale = extract_rationale(manifest, live_progress)

    cond do
      is_binary(original_md) and is_binary(revised_md) ->
        build(original_md, revised_md, rationale: rationale)

      is_binary(patch_text) and String.trim(patch_text) != "" ->
        from_patch(patch_text, revised_md: revised_md, rationale: rationale)

      is_binary(revised_md) and String.trim(revised_md) != "" ->
        revised_only(revised_md, rationale: rationale)

      true ->
        nil
    end
  end

  @doc "Computes unified and side-by-side diffs from original and revised `SKILL.md` strings."
  @spec build(String.t(), String.t(), keyword()) :: map()
  def build(original_md, revised_md, opts \\ [])
      when is_binary(original_md) and is_binary(revised_md) do
    orig_lines = split_lines(original_md)
    rev_lines = split_lines(revised_md)
    chunks = List.myers_difference(orig_lines, rev_lines)

    {unified, side_by_side, added, removed, unchanged} = build_rows(chunks)

    orig_chars = String.length(original_md)
    rev_chars = String.length(revised_md)
    orig_tok = estimate_tokens(original_md)
    rev_tok = estimate_tokens(revised_md)

    %{
      mode: :full,
      changed?: added > 0 or removed > 0,
      original_md: original_md,
      revised_md: revised_md,
      unified_lines: Enum.take(unified, @max_render_lines),
      side_by_side_rows: Enum.take(side_by_side, @max_render_lines),
      truncated?: length(unified) > @max_render_lines,
      total_diff_lines: length(unified),
      stats: %{
        added_lines: added,
        removed_lines: removed,
        unchanged_lines: unchanged,
        original_chars: orig_chars,
        revised_chars: rev_chars,
        char_delta: rev_chars - orig_chars,
        original_tokens_est: orig_tok,
        revised_tokens_est: rev_tok,
        token_delta: rev_tok - orig_tok
      },
      rationale: Keyword.get(opts, :rationale, [])
    }
  end

  @doc "Builds a visual diff structure from a unified `SKILL.md.patch` fallback."
  @spec from_patch(String.t(), keyword()) :: map()
  def from_patch(patch_text, opts \\ []) when is_binary(patch_text) do
    lines = split_lines(patch_text)

    {unified, side_rows, added, removed, unchanged} = parse_unified_patch(lines)
    revised_md = Keyword.get(opts, :revised_md)
    rev_tok = if is_binary(revised_md), do: estimate_tokens(revised_md)

    %{
      mode: :patch,
      changed?: added > 0 or removed > 0,
      original_md: nil,
      revised_md: revised_md,
      unified_lines: Enum.take(unified, @max_render_lines),
      side_by_side_rows: Enum.take(side_rows, @max_render_lines),
      truncated?: length(unified) > @max_render_lines,
      total_diff_lines: length(unified),
      stats: %{
        added_lines: added,
        removed_lines: removed,
        unchanged_lines: unchanged,
        original_chars: nil,
        revised_chars: if(is_binary(revised_md), do: String.length(revised_md)),
        char_delta: nil,
        original_tokens_est: nil,
        revised_tokens_est: rev_tok,
        token_delta: nil
      },
      rationale: Keyword.get(opts, :rationale, [])
    }
  end

  @doc "Extracts original intake cases keyed by case ID (stem of `cases/<id>.json`)."
  @spec extract_intake_cases(binary() | nil) :: %{optional(String.t()) => map()}
  def extract_intake_cases(bytes) when is_binary(bytes) do
    case Package.inspect_skills_intake(bytes) do
      {:ok, %{cases: cases}} when is_list(cases) ->
        Map.new(cases, fn c ->
          id = c.path |> Path.basename(".json")
          {id, %{prompt: c.prompt, answer: c.answer, wrong: c.wrong, path: c.path}}
        end)

      _ ->
        %{}
    end
  end

  def extract_intake_cases(_), do: %{}

  defp revised_only(revised_md, opts) do
    lines = split_lines(revised_md)

    unified =
      lines
      |> Enum.with_index(1)
      |> Enum.map(fn {line, idx} ->
        %{kind: :eq, old_line: nil, new_line: idx, text: line}
      end)

    side =
      Enum.map(unified, fn row ->
        %{left: nil, right: %{line: row.new_line, kind: :eq, text: row.text}}
      end)

    %{
      mode: :revised_only,
      changed?: false,
      original_md: nil,
      revised_md: revised_md,
      unified_lines: Enum.take(unified, @max_render_lines),
      side_by_side_rows: Enum.take(side, @max_render_lines),
      truncated?: length(unified) > @max_render_lines,
      total_diff_lines: length(unified),
      stats: %{
        added_lines: 0,
        removed_lines: 0,
        unchanged_lines: length(lines),
        original_chars: nil,
        revised_chars: String.length(revised_md),
        char_delta: nil,
        original_tokens_est: nil,
        revised_tokens_est: estimate_tokens(revised_md),
        token_delta: nil
      },
      rationale: Keyword.get(opts, :rationale, [])
    }
  end

  defp build_rows(chunks) do
    do_build_rows(chunks, 1, 1, [], [], 0, 0, 0)
  end

  defp do_build_rows([], _old_n, _new_n, u_acc, s_acc, added, removed, unchanged) do
    {Enum.reverse(u_acc), Enum.reverse(s_acc), added, removed, unchanged}
  end

  # Pair adjacent del + ins blocks cleanly on the same side-by-side rows.
  defp do_build_rows(
         [{:del, del_lines}, {:ins, ins_lines} | rest],
         old_n,
         new_n,
         u_acc,
         s_acc,
         added,
         removed,
         unchanged
       ) do
    {u_after_del, next_old, del_entries} =
      Enum.reduce(del_lines, {u_acc, old_n, []}, fn text, {u, n, list} ->
        row = %{kind: :del, old_line: n, new_line: nil, text: text}
        {[row | u], n + 1, [%{line: n, kind: :del, text: text} | list]}
      end)

    {u_after_ins, next_new, ins_entries} =
      Enum.reduce(ins_lines, {u_after_del, new_n, []}, fn text, {u, n, list} ->
        row = %{kind: :ins, old_line: nil, new_line: n, text: text}
        {[row | u], n + 1, [%{line: n, kind: :ins, text: text} | list]}
      end)

    paired = pair_sides(Enum.reverse(del_entries), Enum.reverse(ins_entries))

    do_build_rows(
      rest,
      next_old,
      next_new,
      u_after_ins,
      Enum.reverse(paired) ++ s_acc,
      added + length(ins_lines),
      removed + length(del_lines),
      unchanged
    )
  end

  defp do_build_rows([{:eq, eq_lines} | rest], old_n, new_n, u_acc, s_acc, added, removed, unchanged) do
    {u_next, s_next, next_old, next_new} =
      Enum.reduce(eq_lines, {u_acc, s_acc, old_n, new_n}, fn text, {u, s, o, n} ->
        u_row = %{kind: :eq, old_line: o, new_line: n, text: text}

        s_row = %{
          left: %{line: o, kind: :eq, text: text},
          right: %{line: n, kind: :eq, text: text}
        }

        {[u_row | u], [s_row | s], o + 1, n + 1}
      end)

    do_build_rows(
      rest,
      next_old,
      next_new,
      u_next,
      s_next,
      added,
      removed,
      unchanged + length(eq_lines)
    )
  end

  defp do_build_rows([{:del, del_lines} | rest], old_n, new_n, u_acc, s_acc, added, removed, unchanged) do
    {u_next, s_next, next_old} =
      Enum.reduce(del_lines, {u_acc, s_acc, old_n}, fn text, {u, s, o} ->
        u_row = %{kind: :del, old_line: o, new_line: nil, text: text}
        s_row = %{left: %{line: o, kind: :del, text: text}, right: nil}
        {[u_row | u], [s_row | s], o + 1}
      end)

    do_build_rows(rest, next_old, new_n, u_next, s_next, added, removed + length(del_lines), unchanged)
  end

  defp do_build_rows([{:ins, ins_lines} | rest], old_n, new_n, u_acc, s_acc, added, removed, unchanged) do
    {u_next, s_next, next_new} =
      Enum.reduce(ins_lines, {u_acc, s_acc, new_n}, fn text, {u, s, n} ->
        u_row = %{kind: :ins, old_line: nil, new_line: n, text: text}
        s_row = %{left: nil, right: %{line: n, kind: :ins, text: text}}
        {[u_row | u], [s_row | s], n + 1}
      end)

    do_build_rows(rest, old_n, next_new, u_next, s_next, added + length(ins_lines), removed, unchanged)
  end

  defp pair_sides([], []), do: []
  defp pair_sides([l | lt], [r | rt]), do: [%{left: l, right: r} | pair_sides(lt, rt)]
  defp pair_sides([l | lt], []), do: [%{left: l, right: nil} | pair_sides(lt, [])]
  defp pair_sides([], [r | rt]), do: [%{left: nil, right: r} | pair_sides([], rt)]

  defp parse_unified_patch(lines) do
    Enum.reduce(lines, {[], [], 0, 0, 0}, fn line, {u, s, add, rem, eq} ->
      cond do
        String.starts_with?(line, "---") or String.starts_with?(line, "+++") ->
          {u, s, add, rem, eq}

        String.starts_with?(line, "@@") ->
          u_row = %{kind: :hunk, old_line: nil, new_line: nil, text: line}
          s_row = %{left: %{line: nil, kind: :hunk, text: line}, right: %{line: nil, kind: :hunk, text: line}}
          {[u_row | u], [s_row | s], add, rem, eq}

        String.starts_with?(line, "+") ->
          text = String.slice(line, 1..-1//1)
          u_row = %{kind: :ins, old_line: nil, new_line: nil, text: text}
          s_row = %{left: nil, right: %{line: nil, kind: :ins, text: text}}
          {[u_row | u], [s_row | s], add + 1, rem, eq}

        String.starts_with?(line, "-") ->
          text = String.slice(line, 1..-1//1)
          u_row = %{kind: :del, old_line: nil, new_line: nil, text: text}
          s_row = %{left: %{line: nil, kind: :del, text: text}, right: nil}
          {[u_row | u], [s_row | s], add, rem + 1, eq}

        true ->
          text = if String.starts_with?(line, " "), do: String.slice(line, 1..-1//1), else: line
          u_row = %{kind: :eq, old_line: nil, new_line: nil, text: text}

          s_row = %{
            left: %{line: nil, kind: :eq, text: text},
            right: %{line: nil, kind: :eq, text: text}
          }

          {[u_row | u], [s_row | s], add, rem, eq + 1}
      end
    end)
    |> then(fn {u, s, add, rem, eq} -> {Enum.reverse(u), Enum.reverse(s), add, rem, eq} end)
  end

  defp extract_rationale(manifest, live_progress) do
    from_rounds =
      case live_progress["rounds"] do
        rounds when is_list(rounds) ->
          rounds
          |> Enum.filter(&(&1["kept"] == true))
          |> Enum.map(fn r ->
            family = r["family"] || "revision"
            gain = if is_number(r["marginal_gain_pp"]), do: " (+#{r["marginal_gain_pp"]} pp)", else: ""
            summary = r["summary"] || "Accepted #{family} edit in round #{r["round"]}#{gain}."
            %{label: "Round #{r["round"]} · #{family}", detail: summary}
          end)

        _ ->
          []
      end

    from_selection =
      case manifest["selection"] do
        list when is_list(list) ->
          list
          |> Enum.filter(&(&1["selected"] == true or &1["outcome"] == "selected"))
          |> Enum.map(fn c ->
            note = c["summary"] || c["note"] || "Selected on choosing split (#{c["solved"]}/#{c["attempts"]})."
            %{label: to_string(c["candidate"] || "Selected revision"), detail: note}
          end)

        _ ->
          []
      end

    (from_rounds ++ from_selection)
    |> Enum.uniq_by(& &1.detail)
    |> Enum.take(6)
  end

  defp split_lines(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.split("\n")
  end

  defp estimate_tokens(text), do: max(1, div(byte_size(text) + 3, 4))
end
