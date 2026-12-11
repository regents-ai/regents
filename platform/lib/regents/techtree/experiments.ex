defmodule Regents.Techtree.Experiments do
  @moduledoc """
  Verified Techtree Uplift Factory experiments shipped as a committed catalog
  (`priv/techtree/experiments/catalog.json`, schema `techtree.experiments.v1`).

  Each entry records one empirical proof run on disjoint held-out splits with
  its baseline and trained arms, paired statistical test, per-family or
  per-class breakdown, verification telemetry, optional `uplift-package/2`
  archive digest, and honest caveats. Every required field is validated on
  read so malformed data fails fast rather than rendering misleading numbers.
  """

  alias Regents.Techtree.Factory.PilotTrace

  @schema_version "techtree.experiments.v1"
  @tracks ~w(post_crypto core_factory)
  @lanes ~w(models environments evals skills forecasting model_climb)
  @verdicts %{"improved" => :improved, "verified" => :verified, "mixed" => :mixed}
  @verdict_strings ~w(improved verified mixed)
  @lane_labels %{
    "models" => "Models",
    "environments" => "Environments",
    "evals" => "Evals",
    "skills" => "Skills",
    "forecasting" => "Forecasting",
    "model_climb" => "Model Climb"
  }
  @arm_roles %{
    "baseline" => :baseline,
    "reference" => :reference,
    "winner" => :winner,
    "winner_secondary" => :winner_secondary
  }
  @slug ~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

  @type verdict :: :improved | :verified | :mixed
  @type arm_role :: :baseline | :reference | :winner | :winner_secondary

  @type arm :: %{
          label: String.t(),
          percent: float(),
          count: String.t(),
          note: String.t(),
          role: arm_role()
        }

  @type verification :: %{
          merge_delta: String.t(),
          prompt_alignment: String.t(),
          package_name: String.t() | nil,
          package_size: String.t(),
          package_sha256: String.t() | nil,
          evidence_url: String.t() | nil
        }

  @type t :: %{
          id: String.t(),
          campaign: String.t(),
          date: Date.t(),
          track: String.t(),
          track_label: String.t(),
          lanes: [String.t()],
          title: String.t(),
          question: String.t(),
          verdict: verdict(),
          verdict_label: String.t(),
          stat_badge: String.t(),
          stat_detail: String.t(),
          model: String.t(),
          hardware: String.t(),
          held_out_trials: non_neg_integer(),
          split_summary: String.t(),
          efficiency_summary: String.t(),
          ecosystem_targets: [String.t()],
          arms: [arm()],
          breakdown_columns: [String.t()],
          breakdown_rows: [[String.t()]],
          verification: verification(),
          caveats: [String.t()]
        }

  @type summary :: %{
          count: non_neg_integer(),
          proven_count: non_neg_integer(),
          held_out_trials: non_neg_integer(),
          post_crypto_count: non_neg_integer(),
          core_factory_count: non_neg_integer()
        }

  @doc "Path to the shipped experiments catalog JSON file."
  @spec catalog_path() :: Path.t()
  def catalog_path, do: Application.app_dir(:regents, "priv/techtree/experiments/catalog.json")

  @doc "All valid track filter slugs with display labels."
  @spec track_options() :: [{String.t(), String.t()}]
  def track_options do
    [
      {"all", "All tracks"},
      {"post_crypto", "Post-Cryptography"},
      {"core_factory", "Core 5-Lane Factory"}
    ]
  end

  @doc "All valid lane filter slugs with display labels."
  @spec lane_options() :: [{String.t(), String.t()}]
  def lane_options do
    [
      {"all", "All lanes"},
      {"models", "Models"},
      {"environments", "Environments"},
      {"evals", "Evals"},
      {"skills", "Skills"},
      {"forecasting", "Forecasting"},
      {"model_climb", "Model Climb"}
    ]
  end

  @doc "Human-readable display label for a lane slug."
  @spec lane_label(String.t()) :: String.t()
  def lane_label(lane), do: Map.get(@lane_labels, lane, String.capitalize(lane))

  @doc "Every verified experiment in the catalog, preserving catalog priority order."
  @spec list(Path.t()) :: [t()]
  def list(path \\ catalog_path()) do
    bytes = read_catalog(path)

    %{
      "schema_version" => @schema_version,
      "updated_at" => updated_at,
      "experiments" => experiments
    } = Jason.decode!(bytes)

    _ = Date.from_iso8601!(updated_at)
    true = is_list(experiments)

    parsed = Enum.map(experiments, &parse_experiment/1)
    true = length(parsed) == length(Enum.uniq_by(parsed, & &1.id))
    parsed
  end

  # Path defaults to the release's own priv/techtree/experiments/catalog.json.
  # sobelow_skip ["Traversal.FileModule"]
  defp read_catalog(path), do: File.read!(path)

  @doc "Filters experiments by track and lane."
  @spec filter([t()], String.t(), String.t()) :: [t()]
  def filter(experiments, track \\ "all", lane \\ "all") do
    experiments
    |> filter_track(track)
    |> filter_lane(lane)
  end

  @doc "Filters experiments by optional track, lane, verdict, and free-text query `q`."
  @spec search([t()], map() | keyword()) :: [t()]
  def search(experiments, opts \\ %{}) do
    opts = Map.new(opts, fn {k, v} -> {to_string(k), v} end)
    track = normalize_track(Map.get(opts, "track"))
    lane = normalize_lane(Map.get(opts, "lane"))
    verdict = normalize_verdict(Map.get(opts, "verdict"))
    query = opts |> Map.get("q") |> normalize_query()

    experiments
    |> filter(track, lane)
    |> filter_verdict(verdict)
    |> filter_query(query)
  end

  @doc "Normalizes an untrusted track parameter to a known filter key."
  @spec normalize_track(term()) :: String.t()
  def normalize_track(track) when track in @tracks, do: track
  def normalize_track(_other), do: "all"

  @doc "Normalizes an untrusted lane parameter to a known filter key."
  @spec normalize_lane(term()) :: String.t()
  def normalize_lane(lane) when lane in @lanes, do: lane
  def normalize_lane(_other), do: "all"

  @doc "Normalizes an untrusted verdict parameter to a known filter key."
  @spec normalize_verdict(term()) :: String.t()
  def normalize_verdict(verdict) when verdict in @verdict_strings, do: verdict
  def normalize_verdict(_other), do: "all"

  @doc "Aggregates headline metrics over a list of experiments."
  @spec summarize([t()]) :: summary()
  def summarize(experiments) do
    %{
      count: length(experiments),
      proven_count: Enum.count(experiments, &(&1.verdict in [:improved, :verified])),
      held_out_trials: Enum.reduce(experiments, 0, &(&1.held_out_trials + &2)),
      post_crypto_count: Enum.count(experiments, &(&1.track == "post_crypto")),
      core_factory_count: Enum.count(experiments, &(&1.track == "core_factory"))
    }
  end

  defp filter_track(experiments, "all"), do: experiments
  defp filter_track(experiments, track), do: Enum.filter(experiments, &(&1.track == track))

  defp filter_lane(experiments, "all"), do: experiments
  defp filter_lane(experiments, lane), do: Enum.filter(experiments, &(lane in &1.lanes))

  defp filter_verdict(experiments, "all"), do: experiments

  defp filter_verdict(experiments, verdict),
    do: Enum.filter(experiments, &(Atom.to_string(&1.verdict) == verdict))

  defp filter_query(experiments, nil), do: experiments

  defp filter_query(experiments, query) do
    needle = String.downcase(query)

    Enum.filter(experiments, fn exp ->
      haystack =
        [
          exp.id,
          exp.campaign,
          exp.title,
          exp.question,
          exp.model,
          exp.hardware,
          exp.split_summary,
          exp.efficiency_summary,
          exp.stat_detail,
          Enum.join(exp.lanes, " "),
          Enum.join(exp.ecosystem_targets, " ")
        ]
        |> Enum.join(" ")
        |> String.downcase()

      String.contains?(haystack, needle)
    end)
  end

  defp normalize_query(q) when is_binary(q) do
    case String.trim(q) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_query(_other), do: nil

  @doc "Builds the filtered JSON API and MCP response payload for the experiments catalog."
  @spec api_payload(map() | keyword(), String.t()) :: map()
  def api_payload(opts \\ %{}, origin \\ "") do
    opts = Map.new(opts, fn {k, v} -> {to_string(k), v} end)
    filtered = search(list(), opts)

    %{
      schema_version: @schema_version,
      filters: %{
        track: normalize_track(Map.get(opts, "track")),
        lane: normalize_lane(Map.get(opts, "lane")),
        verdict: normalize_verdict(Map.get(opts, "verdict")),
        q: opts |> Map.get("q") |> normalize_query()
      },
      summary: summarize(filtered),
      lane_options:
        Enum.map(lane_options(), fn {slug, label} ->
          %{slug: slug, label: label}
        end),
      experiments: Enum.map(filtered, &to_api_map(&1, origin))
    }
  end

  @doc "Formats one parsed experiment into a structured diff/condition/result/rerun API payload."
  @spec to_api_map(t(), String.t()) :: map()
  def to_api_map(exp, origin \\ "") do
    baseline = Enum.find(exp.arms, &(&1.role == :baseline))
    winner = Enum.find(exp.arms, &(&1.role == :winner)) || List.last(exp.arms)

    %{
      id: exp.id,
      campaign: exp.campaign,
      date: Date.to_iso8601(exp.date),
      track: exp.track,
      track_label: exp.track_label,
      lanes: exp.lanes,
      title: exp.title,
      question: exp.question,
      verdict: Atom.to_string(exp.verdict),
      verdict_label: exp.verdict_label,
      stat_badge: exp.stat_badge,
      stat_detail: exp.stat_detail,
      model: exp.model,
      hardware: exp.hardware,
      held_out_trials: exp.held_out_trials,
      condition: %{
        split_summary: exp.split_summary,
        model: exp.model,
        hardware: exp.hardware,
        held_out_trials: exp.held_out_trials,
        ecosystem_targets: exp.ecosystem_targets
      },
      diff: %{
        baseline:
          baseline && %{label: baseline.label, percent: baseline.percent, count: baseline.count},
        candidate: winner && %{label: winner.label, percent: winner.percent, count: winner.count},
        delta_percent_points:
          if(baseline && winner,
            do: Float.round(winner.percent - baseline.percent, 4),
            else: nil
          ),
        stat_badge: exp.stat_badge,
        efficiency_summary: exp.efficiency_summary
      },
      result: %{
        verdict: Atom.to_string(exp.verdict),
        verdict_label: exp.verdict_label,
        stat_detail: exp.stat_detail,
        arms:
          Enum.map(exp.arms, fn arm ->
            %{
              label: arm.label,
              percent: arm.percent,
              count: arm.count,
              note: arm.note,
              role: Atom.to_string(arm.role)
            }
          end),
        breakdown_columns: exp.breakdown_columns,
        breakdown_rows: exp.breakdown_rows,
        caveats: exp.caveats
      },
      rerun: %{
        package_name: exp.verification.package_name,
        package_size: exp.verification.package_size,
        package_sha256: exp.verification.package_sha256,
        evidence_url: exp.verification.evidence_url,
        merge_delta: exp.verification.merge_delta,
        prompt_alignment: exp.verification.prompt_alignment,
        receipt_url:
          "#{origin}/techtree/results?open=#{URI.encode_www_form(exp.id)}#experiment-#{exp.id}"
      }
    }
  end

  defp parse_experiment(raw) when is_map(raw) do
    false = contains_forbidden_cost_key?(raw)
    id = req_text!(raw, "id")
    true = Regex.match?(@slug, id)

    track = req_text!(raw, "track")
    true = track in @tracks

    lanes = Map.fetch!(raw, "lanes")
    true = is_list(lanes) and lanes != [] and Enum.all?(lanes, &(&1 in @lanes))

    held_out_trials = Map.fetch!(raw, "held_out_trials")
    true = is_integer(held_out_trials) and held_out_trials >= 0

    arms = raw |> Map.fetch!("arms") |> Enum.map(&parse_arm/1)
    true = arms != []

    breakdown_columns = req_text_list!(raw, "breakdown_columns")
    col_count = length(breakdown_columns)

    breakdown_rows =
      raw
      |> Map.fetch!("breakdown_rows")
      |> Enum.map(fn row ->
        true = is_list(row) and length(row) == col_count and Enum.all?(row, &text?/1)
        row
      end)

    %{
      id: id,
      campaign: req_text!(raw, "campaign"),
      date: Date.from_iso8601!(req_text!(raw, "date")),
      track: track,
      track_label: req_text!(raw, "track_label"),
      lanes: lanes,
      title: req_text!(raw, "title"),
      question: req_text!(raw, "question"),
      verdict: Map.fetch!(@verdicts, req_text!(raw, "verdict")),
      verdict_label: req_text!(raw, "verdict_label"),
      stat_badge: req_text!(raw, "stat_badge"),
      stat_detail: req_text!(raw, "stat_detail"),
      model: req_text!(raw, "model"),
      hardware: req_text!(raw, "hardware"),
      held_out_trials: held_out_trials,
      split_summary: req_text!(raw, "split_summary"),
      efficiency_summary: req_text!(raw, "efficiency_summary"),
      ecosystem_targets: req_text_list!(raw, "ecosystem_targets"),
      arms: arms,
      breakdown_columns: breakdown_columns,
      breakdown_rows: breakdown_rows,
      verification: parse_verification(Map.fetch!(raw, "verification")),
      caveats: req_text_list!(raw, "caveats")
    }
  end

  defp parse_arm(raw) when is_map(raw) do
    percent = Map.fetch!(raw, "percent")
    true = is_number(percent) and percent >= 0 and percent <= 100

    %{
      label: req_text!(raw, "label"),
      percent: percent / 1,
      count: req_text!(raw, "count"),
      note: req_text!(raw, "note"),
      role: Map.fetch!(@arm_roles, req_text!(raw, "role"))
    }
  end

  defp parse_verification(raw) when is_map(raw) do
    sha = Map.get(raw, "package_sha256")
    true = is_nil(sha) or Regex.match?(~r/\A[0-9a-f]{64}\z/, sha)

    evidence_url = opt_text!(raw, "evidence_url")
    true = is_nil(evidence_url) or String.starts_with?(evidence_url, "https://")

    %{
      merge_delta: req_text!(raw, "merge_delta"),
      prompt_alignment: req_text!(raw, "prompt_alignment"),
      package_name: opt_text!(raw, "package_name"),
      package_size: req_text!(raw, "package_size"),
      package_sha256: sha,
      evidence_url: evidence_url
    }
  end

  defp req_text!(map, key) do
    val = Map.fetch!(map, key)
    true = text?(val)
    val
  end

  defp opt_text!(map, key) do
    case Map.get(map, key) do
      nil ->
        nil

      val ->
        true = text?(val)
        val
    end
  end

  defp req_text_list!(map, key) do
    list = Map.fetch!(map, key)
    true = is_list(list) and list != [] and Enum.all?(list, &text?/1)
    list
  end

  defp text?(val), do: is_binary(val) and String.trim(val) != ""

  defp contains_forbidden_cost_key?(value), do: PilotTrace.contains_cost_key?(value)
end
