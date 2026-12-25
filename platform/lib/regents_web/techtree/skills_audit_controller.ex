defmodule RegentsWeb.Techtree.SkillsAuditController do
  @moduledoc """
  Public JSON & Markdown endpoints for Techtree's `skills.sh` 3-Tier Adoption
  Gate Audit:

  - `GET /api/v1/techtree/skills/audit` — filterable JSON (`tier`, `verdict`, `q`)
  - `GET /techtree/audit.md` — full Markdown report (`?download=1` supported)
  - `GET /techtree/audit.json` — raw canonical JSON snapshot
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.SkillsAudit
  alias RegentsWeb.Techtree.ExactResponse

  @md_filename "techtree-skills-sh-adoption-audit.md"
  @json_filename "techtree-skills-sh-adoption-audit.json"

  def index(conn, params) do
    snap = SkillsAudit.snapshot()
    dogfood = SkillsAudit.dogfood_snapshot()
    source = SkillsAudit.normalize_source(params["source"])
    tier = SkillsAudit.normalize_tier(params["tier"])
    verdict = SkillsAudit.normalize_verdict(params["verdict"])
    q = params |> Map.get("q", "") |> to_string() |> String.trim()

    filtered =
      SkillsAudit.filter_skills(SkillsAudit.all_skills(), %{
        "source" => source,
        "tier" => tier,
        "verdict" => verdict,
        "q" => q
      })

    conn
    |> ExactResponse.put_api_headers()
    |> put_resp_header("cache-control", "public, max-age=300")
    |> json(%{
      schema_version: snap["schema_version"],
      generated_at: snap["generated_at"],
      skills_audited: snap["skills_audited"],
      total_tier_verdict_cells: snap["total_tier_verdict_cells"],
      cumulative_skills_sh_installs: snap["cumulative_skills_sh_installs"],
      regents_dogfood: %{
        schema_version: dogfood["schema_version"],
        generated_at: dogfood["generated_at"],
        skills_audited: dogfood["skills_audited"],
        total_tier_verdict_cells: dogfood["total_tier_verdict_cells"],
        verdict_counts: dogfood["verdict_counts"]
      },
      extrapolation_policy: snap["extrapolation_policy"],
      verdict_counts: snap["verdict_counts"],
      tier_verdict_counts: snap["tier_verdict_counts"],
      key_findings: snap["key_findings"],
      filters: %{source: source, tier: tier, verdict: verdict, q: q},
      matched_count: length(filtered),
      adoption_gate_endpoint: url(~p"/api/v1/techtree/skills/check"),
      skills: filtered
    })
  end

  def markdown(conn, params) do
    conn
    |> export_headers(params, @md_filename)
    |> put_resp_content_type("text/markdown")
    |> text(SkillsAudit.markdown!())
  end

  def json_snapshot(conn, params) do
    conn
    |> export_headers(params, @json_filename)
    |> put_resp_content_type("application/json")
    |> text(SkillsAudit.json!())
  end

  defp export_headers(conn, params, filename) do
    conn =
      conn
      |> put_resp_header("cache-control", "public, max-age=300")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("x-frame-options", "DENY")
      |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'none'")

    if params["download"] in ["1", "true", "yes"] do
      put_resp_header(conn, "content-disposition", ~s(attachment; filename="#{filename}"))
    else
      conn
    end
  end
end
