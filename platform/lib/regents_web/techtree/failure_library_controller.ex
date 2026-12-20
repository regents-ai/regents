defmodule RegentsWeb.Techtree.FailureLibraryController do
  @moduledoc """
  Public & tenant-aware JSON API for Techtree's Failure Library & AST-Audited
  Detector Registry:

  - `GET /api/v1/techtree/failures` — lists curated public failure cards plus
    opt-in public DB failure cards (and the signed-in human's private cards when
    authenticated), filterable by `fault_family`, `leaf_code`, `harness`, `q`.
  - `GET /api/v1/techtree/detectors` — lists curated public AST-audited Python
    detectors plus opt-in public DB detectors (and the signed-in human's private
    detectors), filterable by `leaf_code` and `q`.
  """

  use RegentsWeb, :controller

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Techtree.Diagnostics
  alias Regents.Techtree.Diagnostics.Ingest
  alias RegentsWeb.Techtree.{ExactResponse, Outage}

  @autofa_attribution %{
    engine: "NVIDIA AutoFA (Apache-2.0 code; CC-BY-4.0 docs/prompts/taxonomy)",
    upstream_repo: "https://github.com/NVIDIA/AutoFA",
    pinned_commit: "70980d4e42882adb6a7b264117b4305f4369a1cc",
    taxonomy:
      "Scale AI Interaction-Centric Agent Failure Taxonomy v1 (53 leaves across 4 fault families, arXiv:2607.28802, CC-BY-4.0)"
  }

  def index(conn, params) do
    actor = resolve_human_actor(conn.assigns)
    cards = list_cards(params, actor)

    conn
    |> ExactResponse.put_api_headers()
    |> put_resp_header("vary", "Authorization, Cookie")
    |> put_resp_header(
      "cache-control",
      if(actor, do: "private, no-store", else: "public, max-age=60")
    )
    |> json(%{
      schema: "techtree.failure_library.v1",
      count: length(cards),
      attribution: @autofa_attribution,
      filters: %{
        fault_family: clean_filter(params["fault_family"]),
        leaf_code: clean_filter(params["leaf_code"]),
        harness: clean_filter(params["harness"]),
        q: clean_filter(params["q"])
      },
      diagnosis_endpoint: url(~p"/api/v1/techtree/trace-diagnosis"),
      cards: cards
    })
  end

  def detectors(conn, params) do
    actor = resolve_human_actor(conn.assigns)
    items = list_detectors(params, actor)

    conn
    |> ExactResponse.put_api_headers()
    |> put_resp_header("vary", "Authorization, Cookie")
    |> put_resp_header(
      "cache-control",
      if(actor, do: "private, no-store", else: "public, max-age=60")
    )
    |> json(%{
      schema: "techtree.failure_detectors.v1",
      count: length(items),
      attribution: @autofa_attribution,
      filters: %{
        leaf_code: clean_filter(params["leaf_code"]),
        q: clean_filter(params["q"])
      },
      detectors: items
    })
  end

  @doc false
  @spec list_cards(map(), term()) :: [map()]
  def list_cards(params, actor \\ nil) do
    db_public =
      case Outage.read(fn -> Diagnostics.list_public_failure_cards() end) do
        {:ok, {:ok, rows}} -> Enum.map(rows, &serialize_card/1)
        _ -> []
      end

    db_mine =
      case normalize_human_actor(actor) do
        %Human{} = human ->
          case Outage.read(fn -> Diagnostics.list_my_failure_cards(actor: human) end) do
            {:ok, {:ok, rows}} -> Enum.map(rows, &serialize_card/1)
            _ -> []
          end

        _ ->
          []
      end

    (db_mine ++ db_public ++ Ingest.public_showcase_cards())
    |> Enum.uniq_by(& &1.id)
    |> filter_cards_list(params)
  end

  @doc false
  @spec list_detectors(map(), term()) :: [map()]
  def list_detectors(params, actor \\ nil) do
    db_public =
      case Outage.read(fn -> Diagnostics.list_public_failure_detectors() end) do
        {:ok, {:ok, rows}} -> Enum.map(rows, &serialize_detector/1)
        _ -> []
      end

    db_mine =
      case normalize_human_actor(actor) do
        %Human{} = human ->
          case Outage.read(fn -> Diagnostics.list_my_failure_detectors(actor: human) end) do
            {:ok, {:ok, rows}} -> Enum.map(rows, &serialize_detector/1)
            _ -> []
          end

        _ ->
          []
      end

    (db_mine ++ db_public ++ Ingest.public_showcase_detectors())
    |> Enum.uniq_by(& &1.id)
    |> filter_detectors_list(params)
  end

  @doc false
  @spec filter_cards_list([map()], map()) :: [map()]
  def filter_cards_list(cards, params), do: filter_cards(cards, params)

  @doc false
  @spec filter_detectors_list([map()], map()) :: [map()]
  def filter_detectors_list(detectors, params), do: filter_detectors(detectors, params)

  defp serialize_card(card) do
    %{
      id: card.id,
      visibility: card.visibility,
      source: "verified_run",
      taxonomy_id: card.taxonomy_id,
      leaf_code: card.leaf_code,
      fault_family: card.fault_family,
      title: card.title,
      summary_md: card.summary_md,
      harness: card.harness,
      benchmark: card.benchmark,
      model_under_test: card.model_under_test,
      severity: card.severity,
      observed_rate: card.observed_rate,
      sample_size: card.sample_size,
      cheating_status: card.cheating_status,
      recommended_lane: card.recommended_lane,
      autofa_commit: card.autofa_commit,
      evidence_meta: card.evidence_meta || %{}
    }
  end

  defp serialize_detector(det) do
    %{
      id: det.id,
      visibility: det.visibility,
      source: "verified_run",
      detector_slug: det.detector_slug,
      leaf_code: det.leaf_code,
      name: det.name,
      description: det.description,
      detector_kind: det.detector_kind,
      source_code: det.source_code,
      source_sha256: det.source_sha256,
      precision_score: det.precision_score,
      recall_score: det.recall_score,
      f1_score: det.f1_score
    }
  end

  defp filter_cards(cards, params) do
    norm = normalize_param_keys(params)
    family = clean_filter(norm["fault_family"])
    leaf = clean_filter(norm["leaf_code"])
    harness = clean_filter(norm["harness"])
    q = clean_filter(norm["q"])

    Enum.filter(cards, fn card ->
      matches_exact?(card.fault_family, family) and
        matches_exact?(card.leaf_code, leaf) and
        matches_exact?(card.harness, harness) and
        matches_query?(
          [card.title, card.summary_md, card.leaf_code, card.benchmark, card.harness],
          q
        )
    end)
  end

  defp filter_detectors(detectors, params) do
    norm = normalize_param_keys(params)
    leaf = clean_filter(norm["leaf_code"])
    q = clean_filter(norm["q"])

    Enum.filter(detectors, fn det ->
      matches_exact?(det.leaf_code, leaf) and
        matches_query?([det.name, det.description, det.leaf_code, det.detector_slug], q)
    end)
  end

  defp normalize_param_keys(params) when is_map(params) do
    Map.new(params, fn {k, v} -> {to_string(k), v} end)
  end

  defp normalize_param_keys(_), do: %{}

  defp matches_exact?(_actual, nil), do: true
  defp matches_exact?(_actual, "all"), do: true

  defp matches_exact?(actual, expected) when is_binary(actual) and is_binary(expected),
    do: String.downcase(actual) == String.downcase(expected)

  defp matches_exact?(_, _), do: false

  defp matches_query?(_fields, nil), do: true

  defp matches_query?(fields, query) do
    needle = String.downcase(query)

    Enum.any?(fields, fn
      val when is_binary(val) -> String.contains?(String.downcase(val), needle)
      _ -> false
    end)
  end

  defp clean_filter(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp clean_filter(_), do: nil

  defp resolve_human_actor(%{actor: actor}), do: normalize_human_actor(actor)

  defp resolve_human_actor(%{current_human_account: %{id: id}}) when is_integer(id),
    do: %Human{human_account_id: id}

  defp resolve_human_actor(_), do: nil

  defp normalize_human_actor(%Human{} = human), do: human

  defp normalize_human_actor(%Agent{pairing: :paired, human_account_id: id})
       when is_integer(id),
       do: %Human{human_account_id: id}

  defp normalize_human_actor(_), do: nil
end
