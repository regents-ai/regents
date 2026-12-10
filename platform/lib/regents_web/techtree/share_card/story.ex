defmodule RegentsWeb.Techtree.ShareCard.Story do
  @moduledoc """
  The normalized proof story behind every shareable Techtree animated card
  (`RegentsWeb.Techtree.ShareCard.Film`) and social poster
  (`RegentsWeb.Techtree.ShareCard.Poster`).

  Only verified, successful Techtree outputs produce a share story:
  - Verified Uplift Factory experiments (`:experiment`, verdict `:improved` or `:verified`)
  - Published Climb Results (`:result`, non-withdrawn and verdict `:improved`)
  - Skill comparisons (`:train`, verdict `:improved`)
  - Delivered customer Uplift Factory projects (`:project`, non-withdrawn and
    verdict `:improved`, `:pass_bar_met`, or `:completed`)

  Published Results keep Techtree's provenance rule: the card always displays
  the verified Climb name (`RegentsWeb.Techtree.ResultNames.campaign/1`) and
  exact 3-decimal task scores, never unverified publisher labels or invented
  percentages. Delivered customer projects expose only aggregate headline
  metrics via an owner-shared cryptographic token, never package bytes,
  markdown reports, or account details.
  """

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Experiments
  alias Regents.Techtree.Network.{Query, Verdict}
  alias Regents.Techtree.Projects
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.{Format, ResultAssessment, ResultNames, Services, TrainCopy}

  @card_version "v1"
  @project_token_salt "techtree_project_share_card_v1"
  @project_success_verdicts [:improved, :pass_bar_met, :completed]

  @type kind :: :experiment | :result | :train | :project

  @type arm :: %{
          label: String.t(),
          pct: float(),
          score_text: String.t(),
          count: String.t(),
          role: :baseline | :reference | :winner | :winner_secondary
        }

  @type t :: %{
          kind: kind(),
          id: String.t(),
          cache_key: String.t(),
          verdict: atom(),
          verdict_label: String.t(),
          eyebrow: String.t(),
          period: String.t(),
          title: String.t(),
          subtitle: String.t(),
          chart_kind: :bars | :result_tasks | :receipt,
          arms: [arm()],
          pass_bar: float() | nil,
          result_chart: map() | nil,
          receipt_lines: [{String.t(), String.t()}],
          delta_pill: String.t(),
          kpi_top: {String.t(), String.t()},
          kpi_bottom: {String.t(), String.t()},
          receipt_tag: String.t(),
          source_path: String.t() | nil,
          share_path: String.t(),
          player_path: String.t(),
          poster_path: String.t(),
          video_path: String.t(),
          gif_path: String.t(),
          filename_base: String.t(),
          post_text: String.t(),
          alt: String.t(),
          raw_result_entry: map() | nil,
          private_link?: boolean()
        }

  @doc "Whether a public experiment qualifies for an animated share card."
  @spec successful_experiment?(map()) :: boolean()
  def successful_experiment?(%{verdict: verdict}), do: verdict in [:improved, :verified]
  def successful_experiment?(_), do: false

  @doc "Whether a published Climb Result qualifies for an animated share card."
  @spec successful_result?(map()) :: boolean()
  def successful_result?(%{assessment: %{} = assessment} = entry) do
    is_nil(Map.get(entry, :withdrawn_at)) and Verdict.of(assessment) == :improved
  end

  def successful_result?(_), do: false

  @doc "Whether a Skill comparison qualifies for an animated share card."
  @spec successful_comparison?(map()) :: boolean()
  def successful_comparison?(%{verdict: :improved}), do: true
  def successful_comparison?(_), do: false

  @doc "Whether a delivered customer project qualifies for an animated share card."
  @spec successful_project?(map()) :: boolean()
  def successful_project?(%{verdict: verdict, withdrawn_at: nil}),
    do: verdict in @project_success_verdicts

  def successful_project?(_), do: false

  @doc "Fetches a public share story by `:kind` (`\"experiment\"`, `\"result\"`, `\"train\"`) and `id`."
  @spec fetch_public(String.t() | kind(), String.t()) :: {:ok, t()} | :error
  def fetch_public(kind, id) when kind in ["experiment", :experiment] and is_binary(id) do
    case Enum.find(Experiments.list(), &(&1.id == id)) do
      %{} = exp -> from_experiment(exp)
      nil -> :error
    end
  end

  def fetch_public(kind, digest) when kind in ["result", :result] and is_binary(digest) do
    case Query.get_entry(digest) do
      {:ok, entry} -> from_result(entry)
      :error -> :error
    end
  end

  def fetch_public(kind, slug) when kind in ["train", :train] and is_binary(slug) do
    case Comparisons.fetch(slug) do
      {:ok, comparison} -> from_comparison(comparison)
      :error -> :error
    end
  end

  def fetch_public(_kind, _id), do: :error

  @doc "Builds a share story for a successful verified Factory experiment."
  @spec from_experiment(map()) :: {:ok, t()} | :error
  def from_experiment(exp) do
    if successful_experiment?(exp) do
      arms = select_experiment_arms(exp.arms)
      {delta_pill, kpi_top} = experiment_headline(exp, arms)
      kpi_bottom = experiment_proof_kpi(exp)
      lanes = Enum.map_join(exp.lanes, " · ", &Experiments.lane_label/1)
      share_path = "/techtree/share/experiment/#{exp.id}"
      share_url = absolute_url(share_path)

      receipt_tag =
        case exp.verification.package_sha256 do
          sha when is_binary(sha) and byte_size(sha) >= 8 ->
            "SHA-256 · #{String.slice(sha, 0, 8)}"

          _ ->
            "DISJOINT HELD-OUT"
        end

      title = clean_text(exp.title)

      subtitle =
        compact_subtitle([short_model(exp.model), Format.plural(exp.held_out_trials, "trial", "trials")])

      period =
        if Format.valid_timestamp?(exp.date),
          do: "#{exp.campaign} · #{Format.format_date(exp.date, format: "%b %Y")}",
          else: exp.campaign

      {:ok,
       %{
         kind: :experiment,
         id: exp.id,
         cache_key: "#{@card_version}:experiment:#{exp.id}",
         verdict: exp.verdict,
         verdict_label: String.upcase(exp.verdict_label),
         eyebrow: "UPLIFT FACTORY · #{String.upcase(lanes)}",
         period: period,
         title: title,
         subtitle: subtitle,
         chart_kind: :bars,
         arms: arms,
         case_counts: nil,
         pass_bar: nil,
         result_chart: nil,
         receipt_lines: [],
         delta_pill: delta_pill,
         kpi_top: kpi_top,
         kpi_bottom: kpi_bottom,
         receipt_tag: receipt_tag,
         source_path: "/techtree/results#experiment-#{exp.id}",
         share_path: share_path,
         player_path: "#{share_path}/player",
         poster_path: "#{share_path}/share.png",
         video_path: "#{share_path}/share.mp4",
         gif_path: "#{share_path}/share.gif",
         filename_base: safe_filename("techtree-#{exp.id}"),
         post_text:
           "#{truncate(title, 110)} — #{exp.verdict_label} (#{delta_pill}) on Techtree. #{share_url}",
         alt:
           "Techtree verified experiment: #{title}. Verdict: #{exp.verdict_label}, #{delta_pill}, #{elem(kpi_bottom, 1)}.",
         raw_result_entry: nil,
         private_link?: false
       }}
    else
      :error
    end
  end

  @doc "Builds a share story for a successful, non-withdrawn published Climb Result."
  @spec from_result(map()) :: {:ok, t()} | :error
  def from_result(entry) do
    if successful_result?(entry) do
      assessment = entry.assessment
      campaign = clean_text(ResultNames.campaign(entry))
      verdict_label = ResultAssessment.verdict_label(assessment)
      baseline_text = ResultAssessment.mean(assessment, :baseline)
      candidate_text = ResultAssessment.mean(assessment, :candidate)
      delta_text = ResultAssessment.mean_change(assessment)
      tasks = ResultAssessment.tasks(entry.task_deltas)
      digest = entry.bundle_digest
      share_path = "/techtree/share/result/#{digest}"
      share_url = absolute_url(share_path)

      short_digest =
        case digest do
          "sha256:" <> hex -> String.slice(hex, 0, 8)
          other -> String.slice(other, 0, 8)
        end

      {:ok,
       %{
         kind: :result,
         id: digest,
         cache_key: "#{@card_version}:result:#{digest}",
         verdict: :improved,
         verdict_label: String.upcase(verdict_label),
         eyebrow: "PUBLISHED CLIMB RESULT",
         period: Format.format_date(entry.accepted_at, format: "%b %-d, %Y"),
         title: campaign,
         subtitle:
           compact_subtitle([
             "#{entry.subject_harness} #{entry.subject_harness_version}",
             entry.subject_model,
             Format.plural(entry.task_count, "task", "tasks")
           ]),
         chart_kind: :result_tasks,
         arms: [],
         pass_bar: nil,
         result_chart: %{
           baseline_mean: entry.baseline_mean * 1.0,
           candidate_mean: entry.candidate_mean * 1.0,
           baseline_text: baseline_text,
           candidate_text: candidate_text,
           delta_text: delta_text,
           wins: assessment.wins,
           ties: assessment.ties,
           losses: assessment.losses,
           task_count: entry.task_count,
           tasks: Enum.map(tasks, & &1.outcome)
         },
         receipt_lines: [],
         delta_pill: "#{delta_text} mean",
         kpi_top: {"Mean lift", delta_text},
         kpi_bottom:
           {"Tasks", "#{assessment.wins}↑ · #{assessment.ties}= · #{assessment.losses}↓"},
         receipt_tag: "SIGNED · #{short_digest}",
         source_path: "/techtree/results/#{digest}",
         share_path: share_path,
         player_path: "#{share_path}/player",
         poster_path: "/techtree/results/#{digest}/share.png",
         video_path: "#{share_path}/share.mp4",
         gif_path: "#{share_path}/share.gif",
         filename_base: safe_filename("techtree-result-#{short_digest}"),
         post_text:
           "#{campaign} on Techtree: #{verdict_label} (#{delta_text} mean · #{assessment.wins} better / #{assessment.ties} same / #{assessment.losses} worse). #{share_url}",
         alt:
           "Techtree published Result for #{campaign}: #{verdict_label}, #{delta_text} mean across #{Format.plural(entry.task_count, "task", "tasks")}.",
         raw_result_entry: entry,
         private_link?: false
       }}
    else
      :error
    end
  end

  @doc "Builds a share story for a successful Skill comparison (`/techtree/train/:slug`)."
  @spec from_comparison(map()) :: {:ok, t()} | :error
  def from_comparison(comp) do
    if successful_comparison?(comp) do
      orig_pct = pct(comp.final.original)
      imp_pct = pct(comp.final.improved)
      delta_pts = Float.round(imp_pct - orig_pct, 1)
      delta_pill = "+#{format_float(delta_pts)} pts"
      p_text = format_p_value(comp.p_value)
      share_path = "/techtree/share/train/#{comp.slug}"
      share_url = absolute_url(share_path)

      arms = [
        %{
          label: "Original Skill",
          pct: orig_pct,
          score_text: "#{format_float(orig_pct)}%",
          count: "#{comp.final.original.solved}/#{comp.final.original.attempts}",
          role: :baseline
        },
        %{
          label: "Techtree Revised Skill",
          pct: imp_pct,
          score_text: "#{format_float(imp_pct)}%",
          count: "#{comp.final.improved.solved}/#{comp.final.improved.attempts}",
          role: :winner
        }
      ]

      title = clean_text(comp.skill.name)

      subtitle =
        compact_subtitle([
          comp.agent.model,
          "#{Format.plural(comp.split.final, "final case", "final cases")} × #{Format.int(comp.repeats)}"
        ])

      {:ok,
       %{
         kind: :train,
         id: comp.slug,
         cache_key: "#{@card_version}:train:#{comp.slug}",
         verdict: :improved,
         verdict_label: String.upcase(TrainCopy.verdict_name(comp)),
         eyebrow: "SKILL COMPARISON · HELD-OUT TEST",
         period: Format.format_date(comp.date, format: "%b %-d, %Y"),
         title: title,
         subtitle: subtitle,
         chart_kind: :bars,
         arms: arms,
         case_counts: comp.changes,
         pass_bar: nil,
         result_chart: nil,
         receipt_lines: [],
         delta_pill: delta_pill,
         kpi_top: {"Uplift", delta_pill},
         kpi_bottom: {"Proof", p_text},
         receipt_tag: "#{comp.changes.better}↑ · #{comp.changes.same}= · #{comp.changes.worse}↓",
         source_path: "/techtree/train/#{comp.slug}",
         share_path: share_path,
         player_path: "#{share_path}/player",
         poster_path: "#{share_path}/share.png",
         video_path: "#{share_path}/share.mp4",
         gif_path: "#{share_path}/share.gif",
         filename_base: safe_filename("techtree-#{comp.slug}"),
         post_text:
           "#{title} Skill uplift on Techtree: #{format_float(orig_pct)}% → #{format_float(imp_pct)}% (#{delta_pill}, #{p_text}). #{share_url}",
         alt:
           "Techtree Skill comparison for #{title}: Original #{format_float(orig_pct)}% to Revised #{format_float(imp_pct)}% (#{delta_pill}, #{p_text}).",
         raw_result_entry: nil,
         private_link?: false
       }}
    else
      :error
    end
  end

  @doc """
  Builds a share story for a successful delivered customer project.

  When `opts[:public_token]` is `true` (default), URLs point at the owner's
  opt-in signed share permalink (`/techtree/share/p/:token`) so pasting the
  link on X, Discord, Telegram, or Slack embeds the animated card without
  exposing the customer's private download package or markdown report.
  """
  @spec from_project(map(), keyword()) :: {:ok, t()} | :error
  def from_project(project, opts \\ []) do
    if successful_project?(project) do
      token = Keyword.get(opts, :token) || project_share_token(project)
      owner_mode? = Keyword.get(opts, :owner_media, false)
      share_path = "/techtree/share/p/#{token}"
      share_url = absolute_url(share_path)

      media_prefix =
        if owner_mode?,
          do: "/techtree/account/projects/#{project.id}",
          else: share_path

      {chart_kind, arms, pass_bar, receipt_lines, delta_pill, kpi_top, kpi_bottom} =
        extract_project_visuals(project)

      line_name =
        case Enum.find(Services.all() ++ Services.others(), &(&1.id == project.line)) do
          %{name: name} -> name
          nil -> project.line |> to_string() |> String.replace("_", " ") |> String.capitalize()
        end

      short_sha = String.slice(project.package_sha256, 0, 8)
      title = clean_text(project.title)
      verdict_label = project_verdict_label(project.verdict)

      {:ok,
       %{
         kind: :project,
         id: project.id,
         cache_key: "#{@card_version}:project:#{project.id}:#{short_sha}",
         verdict: project.verdict,
         verdict_label: String.upcase(verdict_label),
         eyebrow: "TECHTREE UPLIFT · #{String.upcase(line_name)}",
         period:
           if(Format.valid_timestamp?(project.delivered_at),
             do: "Delivered #{Format.format_date(project.delivered_at, format: "%b %-d, %Y")}",
             else: "Delivered"
           ),
         title: title,
         subtitle: compact_subtitle([line_name, "SHA-256 #{short_sha}"]),
         chart_kind: chart_kind,
         arms: arms,
         pass_bar: pass_bar,
         result_chart: nil,
         receipt_lines: receipt_lines,
         delta_pill: delta_pill,
         kpi_top: kpi_top,
         kpi_bottom: kpi_bottom,
         receipt_tag: "VERIFIED · #{short_sha}",
         source_path: nil,
         share_path: share_path,
         player_path: "#{share_path}/player",
         poster_path: "#{media_prefix}/share.png",
         video_path: "#{media_prefix}/share.mp4",
         gif_path: "#{media_prefix}/share.gif",
         filename_base: safe_filename("techtree-#{title}-#{short_sha}"),
         post_text:
           "#{truncate(title, 110)} — #{verdict_label} (#{delta_pill}) via Techtree Uplift Factory. #{share_url}",
         alt: "Techtree Uplift deliverable: #{title}. Verdict: #{verdict_label}, #{delta_pill}.",
         raw_result_entry: nil,
         private_link?: true
       }}
    else
      :error
    end
  end

  @doc "Signs an unforgeable share token scoped to one standing delivered project."
  @spec project_share_token(map()) :: String.t()
  def project_share_token(%{id: id, package_sha256: sha}) do
    Phoenix.Token.sign(Endpoint, @project_token_salt, %{
      "id" => id,
      "sha" => String.slice(sha, 0, 16)
    })
  end

  @doc "Resolves a signed project share token to its live non-withdrawn successful story."
  @spec fetch_project_by_token(String.t()) :: {:ok, t()} | :error
  def fetch_project_by_token(token) when is_binary(token) do
    with {:ok, %{"id" => id, "sha" => sha}} <-
           Phoenix.Token.verify(Endpoint, @project_token_salt, token, max_age: :infinity),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         %{} = project <- Projects.get_project_for_system!(uuid, actor: %SystemActor{}),
         true <- String.starts_with?(project.package_sha256, sha),
         {:ok, story} <- from_project(project, token: token) do
      {:ok, story}
    else
      _invalid -> :error
    end
  rescue
    _error -> :error
  end

  def fetch_project_by_token(_), do: :error

  @doc "Full absolute URL on the site's configured origin."
  @spec absolute_url(String.t()) :: String.t()
  def absolute_url(path) when is_binary(path) do
    origin =
      try do
        Endpoint.url()
      rescue
        RuntimeError -> "https://regents.sh"
      end

    String.trim_trailing(origin, "/") <> path
  end

  # --- Experiment extraction --------------------------------------------------

  defp select_experiment_arms(arms) do
    indexed = Enum.with_index(arms)
    baseline = Enum.find(indexed, fn {a, _} -> a.role == :baseline end)
    winner = Enum.find(indexed, fn {a, _} -> a.role == :winner end)

    chosen =
      cond do
        length(arms) <= 4 ->
          indexed

        true ->
          must = Enum.reject([baseline, winner], &is_nil/1)
          must_idxs = MapSet.new(must, &elem(&1, 1))

          others =
            indexed
            |> Enum.reject(fn {_a, idx} -> MapSet.member?(must_idxs, idx) end)
            |> Enum.sort_by(fn {a, _} -> a.percent end, :desc)
            |> Enum.take(max(4 - length(must), 0))

          (must ++ others) |> Enum.sort_by(&elem(&1, 1))
      end

    Enum.map(chosen, fn {arm, _idx} ->
      %{
        label: short_arm_label(arm.label),
        pct: clamp_pct(arm.percent),
        score_text: "#{format_float(arm.percent)}%",
        count: clean_text(arm.count),
        role: arm.role
      }
    end)
  end

  defp experiment_headline(exp, arms) do
    base = Enum.find(arms, &(&1.role == :baseline))
    win = Enum.find(arms, &(&1.role == :winner)) || Enum.max_by(arms, & &1.pct, fn -> nil end)

    cond do
      base && win && win.pct > base.pct ->
        diff = Float.round(win.pct - base.pct, 1)
        pill = "+#{format_float(diff)} pts"
        {pill, {"Uplift", pill}}

      win ->
        pill = "#{format_float(win.pct)}%"
        {pill, {"Score", pill}}

      true ->
        pill = short_stat_badge(exp.stat_badge)
        {pill, {"Result", pill}}
    end
  end

  defp experiment_proof_kpi(exp) do
    badge = short_stat_badge(exp.stat_badge)

    if badge != "" do
      {"Proof", badge}
    else
      {"Held-out", "#{format_int(exp.held_out_trials)} trials"}
    end
  end

  # --- Project extraction -----------------------------------------------------

  defp extract_project_visuals(%{line: :skills, manifest: %{"summary" => summary}})
       when is_map(summary) do
    orig = summary["original"] || %{}
    sel = summary["selected"] || %{}
    orig_pct = ratio_pct(orig["solved"], orig["attempts"])
    sel_pct = ratio_pct(sel["solved"], sel["attempts"])
    pass_bar = if is_number(summary["pass_bar"]), do: clamp_pct(summary["pass_bar"] * 100.0)
    diff = Float.round(sel_pct - orig_pct, 1)
    delta_pill = if diff >= 0, do: "+#{format_float(diff)} pts", else: "#{format_float(sel_pct)}%"

    arms = [
      %{
        label: "Before (Original)",
        pct: orig_pct,
        score_text: "#{format_float(orig_pct)}%",
        count: "#{orig["solved"] || 0}/#{orig["attempts"] || 0}",
        role: :baseline
      },
      %{
        label: "After (Selected)",
        pct: sel_pct,
        score_text: "#{format_float(sel_pct)}%",
        count: "#{sel["solved"] || 0}/#{sel["attempts"] || 0}",
        role: :winner
      }
    ]

    p_label =
      if is_number(summary["p_value"]),
        do: {"Proof", format_p_value(summary["p_value"])},
        else: {"Pass bar", "#{format_float(pass_bar || sel_pct)}%"}

    {:bars, arms, pass_bar, [], delta_pill, {"Uplift", delta_pill}, p_label}
  end

  defp extract_project_visuals(%{manifest: %{"rerun_test" => %{"scoring" => scoring}}})
       when is_map(scoring) do
    rel = scoring["relative_improvement"]
    b = scoring["baseline_score"]
    c = scoring["candidate_score"]

    cond do
      is_number(b) and is_number(c) and b >= 0 and b <= 1 and c >= 0 and c <= 1 ->
        b_pct = clamp_pct(b * 100.0)
        c_pct = clamp_pct(c * 100.0)
        delta_pill = scoring_delta_pill(rel, c_pct - b_pct)

        arms = [
          %{
            label: "Baseline",
            pct: b_pct,
            score_text: format_decimal_score(b),
            count: to_string(scoring["rule"] || "score"),
            role: :baseline
          },
          %{
            label: "Candidate",
            pct: c_pct,
            score_text: format_decimal_score(c),
            count: to_string(scoring["rule"] || "score"),
            role: :winner
          }
        ]

        proof =
          if is_number(scoring["p_value"]),
            do: {"Proof", format_p_value(scoring["p_value"])},
            else: {"Rule", to_string(scoring["rule"] || "verified")}

        {:bars, arms, nil, [], delta_pill, {"Improvement", delta_pill}, proof}

      true ->
        fallback_project_receipt(scoring)
    end
  end

  defp extract_project_visuals(project) do
    manifest = project.manifest || %{}
    rerun = manifest["rerun_test"] || %{}
    tasks = if is_list(rerun["tasks"]), do: length(rerun["tasks"]), else: nil
    cases = if is_list(rerun["cases"]), do: length(rerun["cases"]), else: nil
    files = if is_list(manifest["files"]), do: length(manifest["files"]), else: 0

    lines =
      [
        {"Verdict", project_verdict_label(project.verdict)},
        tasks && {"Verified tasks", "#{tasks} sound tasks"},
        cases && {"Held-out cases", "#{cases} cases checked"},
        {"Package files", "#{files} verified artifacts"},
        {"Integrity", "SHA-256 · #{String.slice(project.package_sha256, 0, 12)}"}
      ]
      |> Enum.reject(&is_nil/1)

    headline =
      cond do
        tasks -> "#{tasks} tasks"
        cases -> "#{cases} cases"
        true -> project_verdict_label(project.verdict)
      end

    {:receipt, [], nil, lines, project_verdict_label(project.verdict), {"Outcome", headline},
     {"Artifacts", "#{files} files"}}
  end

  defp fallback_project_receipt(scoring) do
    delta_pill =
      if is_number(scoring["relative_improvement"]),
        do: "+#{format_float(scoring["relative_improvement"] * 100.0)}%",
        else: "Verified"

    lines =
      [
        {"Scoring rule", to_string(scoring["rule"] || "proper scoring")},
        is_number(scoring["baseline_score"]) &&
          {"Baseline", format_decimal_score(scoring["baseline_score"])},
        is_number(scoring["candidate_score"]) &&
          {"Candidate", format_decimal_score(scoring["candidate_score"])},
        is_number(scoring["p_value"]) && {"Statistical test", format_p_value(scoring["p_value"])}
      ]
      |> Enum.reject(&is_nil/1)

    proof =
      if is_number(scoring["p_value"]),
        do: {"Proof", format_p_value(scoring["p_value"])},
        else: {"Status", "Verified"}

    {:receipt, [], nil, lines, delta_pill, {"Improvement", delta_pill}, proof}
  end

  defp scoring_delta_pill(rel, _diff) when is_number(rel) and rel > 0,
    do: "+#{format_float(rel * 100.0)}%"

  defp scoring_delta_pill(_rel, diff) when diff >= 0, do: "+#{format_float(diff)} pts"
  defp scoring_delta_pill(_rel, diff), do: "#{format_float(diff)} pts"

  defp project_verdict_label(:improved), do: "Improved"
  defp project_verdict_label(:pass_bar_met), do: "Bar met"
  defp project_verdict_label(:completed), do: "Verified"

  defp project_verdict_label(other),
    do: other |> to_string() |> String.replace("_", " ") |> String.capitalize()

  # --- Formatting helpers -----------------------------------------------------

  defp ratio_pct(solved, attempts)
       when is_number(solved) and is_number(attempts) and attempts > 0,
       do: clamp_pct(solved * 100.0 / attempts)

  defp ratio_pct(_, _), do: 0.0

  defp pct(%{solved: solved, attempts: attempts}) when attempts > 0,
    do: clamp_pct(solved * 100.0 / attempts)

  defp pct(_), do: 0.0

  defp clamp_pct(val), do: val |> max(0.0) |> min(100.0) |> Float.round(2)

  defp format_float(num) when is_number(num) do
    rounded = Float.round(num * 1.0, 1)

    if rounded == Float.round(rounded, 0) and rounded >= 100.0 do
      "#{trunc(rounded)}"
    else
      :erlang.float_to_binary(rounded, decimals: 1)
    end
  end

  defp format_decimal_score(num) when is_number(num),
    do: :erlang.float_to_binary(num * 1.0, decimals: 3)

  defp format_p_value(p) when is_number(p) and p < 0.0001, do: "p < 0.0001"

  defp format_p_value(p) when is_number(p) and p < 0.001,
    do: "p = #{:erlang.float_to_binary(p * 1.0, decimals: 4)}"

  defp format_p_value(p) when is_number(p),
    do: "p = #{:erlang.float_to_binary(p * 1.0, decimals: 3)}"

  defp short_stat_badge(badge) when is_binary(badge) do
    badge = clean_text(badge)

    cond do
      String.length(badge) <= 22 ->
        badge

      match = Regex.run(~r/p\s*[=<]\s*[0-9.eE+-]+/, badge) ->
        hd(match)

      match = Regex.run(~r/[+-]?\d+(?:\.\d+)?\s*(?:pp|pts|%|x)/i, badge) ->
        hd(match)

      true ->
        badge |> String.split(" · ") |> hd() |> truncate(22)
    end
  end

  defp short_stat_badge(_), do: ""

  defp short_model(model) when is_binary(model) do
    model
    |> clean_text()
    |> String.split([",", "+", "·", " ("])
    |> hd()
    |> String.trim()
    |> truncate(34)
  end

  defp short_arm_label(label) when is_binary(label) do
    label |> clean_text() |> truncate(44)
  end

  defp compact_subtitle(parts) do
    parts
    |> Enum.map(&clean_text/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" · ")
  end

  defp clean_text(text) when is_binary(text) do
    text
    |> String.replace(~r/[\p{Cc}\p{Cf}]/u, "")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  defp clean_text(_), do: ""

  defp truncate(text, max) do
    if String.length(text) <= max,
      do: text,
      else: String.trim_trailing(String.slice(text, 0, max - 1)) <> "…"
  end

  defp safe_filename(raw) do
    raw
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.slice(0, 64)
    |> String.trim("-")
  end

  defp format_int(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end
end
