defmodule RegentsWeb.Techtree.AgentAccountController do
  @moduledoc """
  The current paired agent's reads of the projects Techtree's team delivered to
  its person, as their Projects pages show them
  (`RegentsWeb.Techtree.ProjectsLive`), with where to download each package:
  `/api/v1/techtree/account/projects`, `/:id` and `/:id/package`, behind the
  site's paired-agent check (`RegentsWeb.Account.PairedAgent`), which refuses
  as it does on every agent address. When the database can't be read
  (`RegentsWeb.Techtree.Outage`) each answers 503 `unavailable`.
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Projects

  alias RegentsWeb.Techtree.{
    AdoptionCard,
    ExactResponse,
    Outage,
    ProjectPackageController,
    ProjectsLive
  }

  # The person's projects, newest first.
  def projects(conn, _params) do
    case Outage.read(fn -> Projects.list_my_projects!(actor: conn.assigns.actor) end) do
      {:ok, projects} -> private_json(conn, %{projects: Enum.map(projects, &listed/1)})
      :database_down -> unavailable(conn)
    end
  end

  # One of the person's projects, with all its page shows.
  def project(conn, %{"id" => id}),
    do: own(conn, id, &Projects.get_my_project!/2, &private_json(&1, whole(&2)))

  # One of the person's projects' package: streams raw application/gzip by default,
  # or returns structured JSON metadata (matching Hosted MCP techtree_account_project_package)
  # when the caller requests Accept: application/json (no query string needed).
  def package(conn, %{"id" => id}) do
    if wants_package_json?(conn) do
      own(conn, id, &ProjectPackageController.read_package/2, fn conn, project ->
        payload =
          RegentsWeb.Techtree.AgentTools.Account.build_package_metadata(
            project,
            conn.assigns.actor,
            false
          )

        private_json(conn, payload)
      end)
    else
      own(
        conn,
        id,
        &ProjectPackageController.read_package/2,
        &ProjectPackageController.send_package/2
      )
    end
  end

  defp wants_package_json?(conn) do
    accept = conn |> get_req_header("accept") |> Enum.join(",") |> String.downcase()

    String.contains?(accept, "application/json") and
      not String.contains?(accept, "application/gzip")
  end

  # The address's id is read only as a UUID; anything else is no project.
  defp own(conn, id, read, answer) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %{} = project} <- Outage.read(fn -> read.(id, actor: conn.assigns.actor) end) do
      answer.(conn, project)
    else
      :database_down -> unavailable(conn)
      _missing -> project_not_found(conn)
    end
  end

  @doc "Canonical summary projection of a delivered Techtree project."
  @spec listed(map()) :: map()
  def listed(project) do
    %{
      id: project.id,
      title: project.title,
      service: project.line,
      verdict: project.verdict,
      verdict_name: ProjectsLive.verdict_name(project.verdict),
      delivered_at: project.delivered_at,
      url: url(~p"/techtree/account/projects/#{project.id}")
    }
  end

  @doc "Canonical full projection of a delivered Techtree project (`uplift-package/1` and `/2`)."
  @spec whole(map()) :: map()
  def whole(project) do
    manifest = project.manifest || %{}
    rerun_test = manifest["rerun_test"]

    serve_files =
      (manifest["files"] || [])
      |> Enum.map(& &1["path"])
      |> Enum.filter(&(is_binary(&1) and String.starts_with?(&1, "serve/")))

    prompt_mode =
      if is_map(rerun_test) do
        rerun_test["inference_prompt_mode"] ||
          get_in(rerun_test, ["training", "inference_prompt_mode"])
      end

    adoption_rows = AdoptionCard.rows(project)

    project
    |> listed()
    |> Map.merge(%{
      schema: manifest["schema"],
      success: manifest["success"],
      summary: manifest["summary"] && Map.delete(manifest["summary"], "cost_cents"),
      cases: manifest["cases"],
      selection: manifest["selection"],
      setup: manifest["setup"],
      adoption: adoption_rows,
      adoption_md: manifest["adoption_md"],
      skill_patch: manifest["skill_patch"],
      env_evolution: manifest["env_evolution"],
      specialization_verification: manifest["specialization_verification"],
      adoption_gate_v1: manifest["adoption_gate_v1"],
      deployment_recommendation: deployment_recommendation(project, adoption_rows),
      rerun_test: rerun_test,
      scoring: if(is_map(rerun_test), do: rerun_test["scoring"]),
      signal_contract: if(is_map(rerun_test), do: rerun_test["signal_contract"]),
      inference_prompt_mode: prompt_mode,
      serve_files: serve_files,
      files: manifest["files"],
      report_md: project.report_md,
      download_url: url(~p"/techtree/account/projects/#{project.id}/package"),
      package: %{
        size_bytes: project.package_size,
        sha256: project.package_sha256,
        url: url(~p"/api/v1/techtree/account/projects/#{project.id}/package"),
        browser_download_url: url(~p"/techtree/account/projects/#{project.id}/package")
      }
    })
  end

  defp deployment_recommendation(
         %{manifest: %{"specialization_verification" => %{} = sv}} = project,
         adoption_rows
       ) do
    cond do
      Regents.Techtree.Projects.SpecializationVerification.hard_vetoed?(sv) ->
        reason = get_in(sv, ["auditor", "veto_reason"]) || "flagged by independent auditor"
        "Do NOT deploy: blocked by independent auditor (#{reason})."

      Regents.Techtree.Projects.SpecializationVerification.baseline_retained?(sv) ->
        reason =
          get_in(sv, ["strategy_provenance", "retention_reason"]) || "did not beat baseline"

        "Keep your untuned baseline: #{reason}."

      true ->
        deployment_recommendation(
          Map.put(
            project,
            :manifest,
            Map.delete(project.manifest, "specialization_verification")
          ),
          adoption_rows
        )
    end
  end

  defp deployment_recommendation(%{line: :skills, verdict: verdict}, adoption_rows) do
    version_row =
      is_list(adoption_rows) &&
        Enum.find_value(adoption_rows, fn %{term: t, text: txt} -> if t == "Version", do: txt end)

    cond do
      is_binary(version_row) and String.starts_with?(version_row, "Keep your original Skill") ->
        "Do NOT deploy a replacement Skill: #{version_row} (verdict: #{verdict})."

      is_binary(version_row) ->
        version_row

      verdict == :improved ->
        "Use the revised Skill in selected/SKILL.md."

      true ->
        "Do NOT deploy a replacement Skill: keep your original Skill (verdict: #{verdict})."
    end
  end

  defp deployment_recommendation(%{line: :model_climb, verdict: :improved}, _rows),
    do:
      "Verified uplift under signed Model Climb proof; review report_md and proof.model-climb.v1alpha1.json before promoting."

  defp deployment_recommendation(%{verdict: :improved}, _rows),
    do:
      "Verified improvement on held-out evaluation; review report_md and rerun_test before deploying."

  defp deployment_recommendation(%{line: :evals, verdict: verdict}, _rows)
       when verdict in [:pass_bar_met, :pass_bar_not_met],
       do:
         "Evaluation suite verified (#{verdict}); install eval/ and rerun/customer_test.py into your release gate."

  defp deployment_recommendation(%{line: :environments, verdict: :completed}, _rows),
    do: "Environment soundness verified; load tasks/ into your Harbor or RL runner."

  defp deployment_recommendation(%{verdict: verdict}, _rows),
    do:
      "Verdict is #{verdict}; keep your existing baseline until a verified improvement is measured."

  defp project_not_found(conn),
    do:
      ExactResponse.send_error(
        conn,
        404,
        :project_not_found,
        "Your person has no project with that id.",
        "List their projects at #{url(~p"/api/v1/techtree/account/projects")}."
      )

  defp private_json(conn, answer),
    do: conn |> put_resp_header("cache-control", "no-store") |> json(answer)

  defp unavailable(conn),
    do:
      ExactResponse.send_error(
        conn,
        503,
        :unavailable,
        "That could not be reached right now.",
        "Try again in a moment."
      )
end
