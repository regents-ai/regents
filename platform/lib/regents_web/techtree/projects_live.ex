defmodule RegentsWeb.Techtree.ProjectsLive do
  @moduledoc """
  The account's Projects: the work Techtree's team delivered to the person
  (`Regents.Techtree.Projects.Project`), listed newest first at
  `/techtree/account/projects`, and each project's page at
  `/techtree/account/projects/:id`.

  A project's page says what the work found, in plain words: the verdict and
  the success the customer agreed to; for a Skill, its adoption card
  (`RegentsWeb.Techtree.AdoptionCard`), with a link to report the adoption on
  the order that delivered it; the original against the selected Skill
  on the final test, as figures and as two bars measured against the pass
  bar; each case, with those that got worse marked; the candidates tried; how
  the work was set up; the report; and the package to download. Everything it
  shows comes from the project's manifest, checked when the team delivered it
  on techtree.sh.

  Only a signed-in person's own projects are read: a project that is someone
  else's, was withdrawn or never was is the not-found page. Signed out, the page
  reads nothing and offers the site's sign-in, which opens this same address
  again signed in. Each read the open page makes, as it connects and on each
  move between the list and a project, spends one of its address's
  `:techtree_project_reads` (`Regents.Limits`); past it, or when the database
  can't be read (`RegentsWeb.Techtree.Outage`), the page says the projects
  couldn't be read. A Skills project's page also reads the person's orders,
  within that same read, to find the order that delivered it; when they can't
  be read the page shows the project without the adoption link.
  """

  use RegentsWeb, :live_view

  import Phoenix.HTML, only: [raw: 1]
  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Phoenix.LiveView.AsyncResult
  alias Regent.Primitives
  alias Regents.Limits
  alias Regents.Techtree.{Factory, Projects}
  alias Regents.Techtree.Factory.{Order, SkillDiff, SkillPreflight}
  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Showcase.BreakUi

  alias RegentsWeb.Techtree.{
    AdoptionCard,
    BreakUiFixtures,
    CoreComponents,
    Format,
    Layouts,
    Outage,
    Services
  }

  alias RegentsWeb.Techtree.Components.{
    AdoptionGateEvidence,
    ShareDialog,
    SkillInsights,
    UpliftProcess
  }

  alias RegentsWeb.Techtree.ShareCard.Story

  @projects_page_size 25

  @impl true
  def mount(params, session, socket) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    {:ok,
     assign(socket, client_tag: Map.fetch!(session, "client_tag"), break_ui_mode: break_ui_mode)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    mode = BreakUiFixtures.resolve_mode(params, socket)

    socket =
      assign(socket,
        page_title: "Projects",
        projects: nil,
        projects_page: Format.parse_page(params["page"]),
        project: nil,
        adoption_order_id: AsyncResult.ok(nil),
        skill_diff: nil,
        intake_cases: %{},
        skill_preflight: nil,
        order_live_progress: %{},
        diff_mode: "side_by_side",
        case_filter: "all",
        cases_page: 1,
        selected_case: nil
      )

    if BreakUi.enabled?() and mode != :demo do
      fixture_assigns =
        case socket.assigns.live_action do
          :index -> BreakUiFixtures.projects_index_assigns(mode)
          :show -> BreakUiFixtures.projects_show_assigns(mode, params["id"] || "")
        end

      {:noreply,
       socket
       |> assign(
         access_context: BreakUiFixtures.dev_access_context(socket),
         break_ui_mode: mode
       )
       |> assign(fixture_assigns)}
    else
      case Identity.human_actor(socket) do
        nil -> {:noreply, socket}
        actor -> {:noreply, load(socket, socket.assigns.live_action, actor, params)}
      end
    end
  end

  defp load(socket, :index, actor, _params), do: assign(socket, projects: projects(socket, actor))

  # A project is read for its owner only, so one that is someone else's, or
  # was withdrawn, is the not-found page, as a project that never was.
  defp load(socket, :show, actor, %{"id" => id}) do
    case project(socket, actor, id) do
      nil ->
        raise RegentsWeb.NotFoundError, "no project of yours has that id"

      :unreadable ->
        assign(socket, project: :unreadable)

      project ->
        insights = load_skill_insights(project, actor)

        socket
        |> assign(
          project: project,
          page_title: project.title,
          skill_diff: insights.skill_diff,
          intake_cases: insights.intake_cases,
          skill_preflight: insights.skill_preflight,
          order_live_progress: insights.order_live_progress
        )
        |> assign_adoption_order_id(project, actor)
    end
  end

  defp projects(socket, actor) do
    with :ok <- admit(socket),
         {:ok, projects} <- Outage.read(fn -> Projects.list_my_projects!(actor: actor) end) do
      projects
    else
      _limited_or_down -> :unreadable
    end
  end

  # The address's id is read only as a UUID; anything else is no project.
  defp project(socket, actor, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         :ok <- admit(socket),
         {:ok, project} <- Outage.read(fn -> Projects.get_my_project!(id, actor: actor) end) do
      project
    else
      :error -> nil
      _limited_or_down -> :unreadable
    end
  end

  # The pilot order that delivered a project, loaded asynchronously on connected
  # mounts so the secondary lookup never blocks dead or live render.
  defp assign_adoption_order_id(socket, %{id: project_id}, actor) do
    assign_async(
      socket,
      :adoption_order_id,
      fn -> {:ok, %{adoption_order_id: adoption_order_id(project_id, actor)}} end,
      reset: true
    )
  end

  defp assign_adoption_order_id(socket, _project, _actor),
    do: assign(socket, :adoption_order_id, AsyncResult.ok(nil))

  defp adoption_order_id(project_id, actor) do
    case Outage.read(fn -> Factory.get_order_for_project!(project_id, actor: actor) end) do
      {:ok, %{id: id}} -> id
      _none_or_down -> nil
    end
  end

  # The visit's own request is counted with the address's reads of the site.
  # Every read the open page makes after it spends one of the projects' own.
  defp admit(socket) do
    if connected?(socket),
      do: Limits.spend(:techtree_project_reads, socket.assigns.client_tag),
      else: :ok
  end

  defp load_skill_insights(%{line: :skills} = project, actor) do
    manifest = project.manifest || %{}
    artifacts = skill_artifacts(project.id, actor)
    allow_synth? = synthesized_env_for_project?(artifacts, manifest)
    intake = inspect_project_intake(artifacts.material_archive, allow_synth?)

    intake_cases =
      SkillDiff.extract_intake_cases(artifacts.material_archive,
        allow_synthesized_env: allow_synth?
      )

    final_cases = read_staged_final_cases(artifacts.staged_archive)
    live_progress = artifacts.live_progress || %{}
    runbook = normalize_string_keys(Map.get(artifacts, :runbook))

    skill_diff =
      SkillDiff.build_for_delivery(
        manifest: manifest,
        material_archive: artifacts.material_archive,
        package_archive: artifacts.staged_archive,
        live_progress: live_progress,
        allow_synthesized_env: allow_synth?
      )

    skill_preflight =
      SkillPreflight.assess(%{
        case_count: intake.case_count,
        skill_md: intake.skill_md,
        preferred_model: artifacts.preferred_model,
        target_effort: runbook["target_effort"],
        env_mode: runbook["env_mode"] || intake[:env_mode],
        case_format: runbook["case_format"] || intake[:case_format],
        repo_url: runbook["repo_url"],
        trace_count: intake[:trace_count],
        live_progress: live_progress,
        setup: manifest["setup"]
      })

    %{
      skill_diff: skill_diff,
      intake_cases: Map.merge(final_cases, intake_cases),
      skill_preflight: skill_preflight,
      order_live_progress: live_progress
    }
  end

  defp load_skill_insights(_project, _actor) do
    %{skill_diff: nil, intake_cases: %{}, skill_preflight: nil, order_live_progress: %{}}
  end

  defp inspect_project_intake(material_archive, allow_synth?) do
    case Package.inspect_skills_intake(material_archive, allow_synthesized_env: allow_synth?) do
      {:ok, info} -> info
      _ -> %{case_count: nil, skill_md: nil, env_mode: nil, case_format: nil, trace_count: nil}
    end
  end

  defp read_staged_final_cases(staged_archive) do
    case Package.read(staged_archive) do
      {:ok, %{final_cases: cases}} when is_map(cases) -> cases
      _ -> %{}
    end
  end

  defp normalize_string_keys(struct) when is_struct(struct),
    do: struct |> Map.from_struct() |> normalize_string_keys()

  defp normalize_string_keys(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {to_string(k), v} end)

  defp normalize_string_keys(_other), do: %{}

  defp synthesized_env_for_project?(artifacts, manifest) do
    Order.synthesized_env?(artifacts) or
      get_in(manifest, ["setup", "env_mode"]) == "synthesized_skill2env"
  end

  defp skill_artifacts(project_id, actor) do
    with {:ok, %{id: order_id}} <-
           Outage.read(fn -> Factory.get_order_for_project!(project_id, actor: actor) end),
         {:ok, {:ok, %{human_account_id: owner_id} = row}}
         when owner_id == actor.human_account_id <-
           Outage.read(fn -> Factory.get_order_artifacts_for_insight(order_id) end) do
      row
    else
      _ ->
        %{
          material_archive: nil,
          staged_archive: nil,
          preferred_model: nil,
          live_progress: nil,
          runbook: nil
        }
    end
  end

  @impl true
  def handle_event("set_diff_mode", %{"mode" => mode}, socket)
      when mode in ["side_by_side", "unified"] do
    {:noreply, assign(socket, :diff_mode, mode)}
  end

  def handle_event("projects_page", %{"page" => page}, socket) do
    path = projects_path(Format.parse_page(page))
    {:noreply, push_patch(socket, to: path <> "#projects-page")}
  end

  def handle_event("filter_cases", %{"filter" => filter}, socket)
      when filter in ~w(all improved regressed flaky same) do
    {:noreply, assign(socket, case_filter: filter, cases_page: 1)}
  end

  def handle_event("cases_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :cases_page, Format.parse_page(page))}
  end

  def handle_event("toggle_case", %{"case" => case_id}, socket) when is_binary(case_id) do
    next = if socket.assigns.selected_case == case_id, do: nil, else: case_id
    {:noreply, assign(socket, :selected_case, next)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp page_params(1), do: []
  defp page_params(page), do: [page: page]

  defp projects_path(page), do: ~p"/techtree/account/projects?#{page_params(page)}"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <div id="account-shell" class="account-shell">
        <.opening
          eyebrow="Account"
          title="Projects"
          line="The work our team delivered to you."
          rise={false}
          book_call={false}
        />
        <div id="route-content" class="account-shell__body">
          <article
            id={if @live_action == :index, do: "projects-page", else: "project-page"}
            class="account-page rg-utility project-page"
          >
            <Regent.Account.signed_out
              :if={not Identity.authenticated?(@access_context)}
              id={
                if @live_action == :index,
                  do: "projects-page-signed-out",
                  else: "project-page-signed-out"
              }
              reason={@signed_out_reason}
            >
              <:sign_in>
                <Primitives.button type="button" data-account-target="sign-in">
                  Sign in
                </Primitives.button>
              </:sign_in>
            </Regent.Account.signed_out>
            <.list
              :if={Identity.authenticated?(@access_context) and @live_action == :index}
              projects={@projects}
              projects_page={Map.get(assigns, :projects_page, 1)}
            />
            <.show
              :if={Identity.authenticated?(@access_context) and @live_action == :show}
              project={@project}
              projects_path={projects_path(Map.get(assigns, :projects_page, 1))}
              adoption_order_id={@adoption_order_id}
              skill_diff={@skill_diff}
              intake_cases={@intake_cases}
              skill_preflight={@skill_preflight}
              order_live_progress={@order_live_progress}
              diff_mode={@diff_mode}
              case_filter={@case_filter}
              cases_page={Map.get(assigns, :cases_page, 1)}
              selected_case={@selected_case}
            />
          </article>
        </div>
      </div>
    </Layouts.page>
    """
  end

  attr :projects, :any, required: true, doc: "the person's projects, or :unreadable"
  attr :projects_page, :integer, default: 1

  defp list(assigns) do
    pagination =
      if is_list(assigns.projects),
        do: Format.paginate(assigns.projects, assigns.projects_page, @projects_page_size),
        else: nil

    assigns = assign(assigns, :projects_pagination, pagination)

    ~H"""
    <Primitives.notice :if={@projects == :unreadable} tone="error">
      Your projects couldn’t be read. Refresh the page to try again.
    </Primitives.notice>
    <Primitives.empty_state
      :if={@projects == []}
      id="projects-empty"
      title="No projects"
      class="account-panel"
    >
      When our team finishes work for you, it shows here, to read and to download.
      <:action>
        <ul class="project-services" aria-label="Services">
          <li :for={service <- Services.all() ++ Services.others()}>
            <.link navigate={Services.path(service.id)}>{service.name}</.link>
          </li>
          <li>
            <.link navigate={~p"/techtree/account/orders"}>Orders</.link>
          </li>
          <li>
            <a href={~p"/account"}>Account overview</a>
          </li>
        </ul>
      </:action>
    </Primitives.empty_state>
    <p :if={is_list(@projects) and @projects != []} class="project-note">
      Tracking an active Uplift Factory request? <.link navigate={~p"/techtree/account/orders"}>View your orders</.link>.
    </p>
    <ol
      :if={@projects_pagination && @projects_pagination.items != []}
      id="projects-list"
      class="project-list"
    >
      <li :for={project <- @projects_pagination.items} id={"project-#{project.id}"}>
        <.link
          patch={
            ~p"/techtree/account/projects/#{project.id}?#{page_params(@projects_pagination.page)}"
          }
          class="project-list__link"
        >
          <span class="project-list__title" title={project.title}>{project.title}</span>
          <span class="project-list__meta">
            {Services.fetch!(project.line).name} · <.day at={project.delivered_at} />
          </span>
        </.link>
        <.verdict verdict={project.verdict} />
      </li>
    </ol>
    <CoreComponents.pager
      :if={@projects_pagination}
      id="projects-pager"
      pagination={@projects_pagination}
      event="projects_page"
      noun="projects"
    />
    """
  end

  attr :project, :any, required: true, doc: "the project, read for its owner, or :unreadable"
  attr :projects_path, :string, required: true

  attr :adoption_order_id, :string,
    required: true,
    doc: "the order that delivered the project, or nil"

  attr :skill_diff, :any, default: nil
  attr :intake_cases, :map, default: %{}
  attr :skill_preflight, :any, default: nil
  attr :order_live_progress, :map, default: %{}
  attr :diff_mode, :string, default: "side_by_side"
  attr :case_filter, :string, default: "all"
  attr :cases_page, :integer, default: 1
  attr :selected_case, :string, default: nil

  defp show(assigns) do
    ~H"""
    <Primitives.notice :if={@project == :unreadable} tone="error">
      This project couldn’t be read. Refresh the page to try again.
      <.link patch={@projects_path}>Back to Projects</.link>
    </Primitives.notice>
    <.project
      :if={is_map(@project)}
      project={@project}
      projects_path={@projects_path}
      adoption_order_id={@adoption_order_id.ok? && @adoption_order_id.result}
      skill_diff={@skill_diff}
      intake_cases={@intake_cases}
      skill_preflight={@skill_preflight}
      order_live_progress={@order_live_progress}
      diff_mode={@diff_mode}
      case_filter={@case_filter}
      cases_page={@cases_page}
      selected_case={@selected_case}
    />
    """
  end

  attr :project, :map, required: true
  attr :projects_path, :string, required: true
  attr :adoption_order_id, :any, default: nil
  attr :skill_diff, :any, default: nil
  attr :intake_cases, :map, default: %{}
  attr :skill_preflight, :any, default: nil
  attr :order_live_progress, :map, default: %{}
  attr :diff_mode, :string, default: "side_by_side"
  attr :case_filter, :string, default: "all"
  attr :cases_page, :integer, default: 1
  attr :selected_case, :string, default: nil

  # @report is the package's Markdown rendered with raw HTML left out and only
  # https addresses kept (report_html/1).
  # sobelow_skip ["XSS.Raw"]
  defp project(assigns) do
    manifest = assigns.project.manifest || %{}
    summary = manifest["summary"]
    rerun_test = manifest["rerun_test"]

    serve_files =
      for %{"path" => "serve/" <> _} = file <- manifest["files"] || [], do: file

    assigns =
      assign(assigns,
        manifest: manifest,
        summary: summary,
        rerun_test: rerun_test,
        baseline_diagnostic?:
          assigns.project.line == :skills and rerun_test["kind"] == "skills_baseline",
        serve_files: serve_files,
        prompt_mode: prompt_mode(rerun_test),
        original: is_map(summary) && summary["original"],
        selected: is_map(summary) && summary["selected"],
        adoption: AdoptionCard.rows(assigns.project),
        uplift_model: UpliftProcess.from_project(assigns.project),
        share_story:
          case Story.from_project(assigns.project, owner_media: true) do
            {:ok, story} -> story
            :error -> nil
          end,
        report: report_html(assigns.project.report_md)
      )

    ~H"""
    <header class="project-head">
      <.link patch={@projects_path} class="project-head__back">Projects</.link>
      <h2 id="project-title">{@project.title}</h2>
      <p class="project-head__meta">
        {Services.fetch!(@project.line).name} · Delivered <.day at={@project.delivered_at} />
      </p>
    </header>

    <section class="account-panel project-verdict" aria-labelledby="project-verdict-title">
      <div class="project-verdict__head">
        <h2 id="project-verdict-title">Verdict</h2>
        <.verdict verdict={@project.verdict} />
      </div>
      <p :if={@baseline_diagnostic?}>
        Your original Skill answered {Format.int(@rerun_test["qualification"]["solved"])} of {Format.plural(
          @rerun_test["qualification"]["attempts"],
          "qualification attempt",
          "qualification attempts"
        )} correctly.
        At 90% or higher the pilot ends after the baseline check. Keep your original Skill.
        The download includes the cases and instructions to repeat this score.
      </p>
      <p :if={!@baseline_diagnostic?}>{verdict_line(@project.line, @project.verdict)}</p>
      <dl class="project-facts">
        <div>
          <dt>Goal</dt>
          <dd class="project-goal">{@manifest["success"]}</dd>
        </div>
      </dl>
    </section>

    <section
      :if={@uplift_model}
      id="project-uplift-process"
      class="account-panel"
      aria-labelledby="project-uplift-process-title"
    >
      <h2 id="project-uplift-process-title">Uplift process</h2>
      <UpliftProcess.workbench
        id={"project-uplift-#{@project.id}"}
        model={@uplift_model}
        compact
      />
    </section>

    <section
      :if={@adoption || @adoption_order_id}
      id="project-adoption"
      class="account-panel account-details"
      aria-labelledby="project-adoption-title"
    >
      <h2 id="project-adoption-title">Adoption</h2>
      <dl :if={@adoption}>
        <div :for={row <- @adoption}>
          <dt>{row.term}</dt>
          <dd>{row.text}</dd>
        </div>
      </dl>
      <p :if={!@adoption}>
        Record your team’s adoption status and any follow-up trigger on the order that delivered this package.
      </p>
      <div :if={@adoption_order_id} class="project-download__action">
        <a
          id="project-adoption-report"
          href={~p"/techtree/account/orders/#{@adoption_order_id}" <> "#order-adoption"}
          class="rg-button rg-button--secondary"
        >
          <span class="rg-button__label">Report adoption</span>
        </a>
      </div>
    </section>

    <.model_panel :if={@project.line == :models and is_map(@rerun_test)} test={@rerun_test} />
    <.forecasting_panel
      :if={@project.line == :forecasting and is_map(@rerun_test)}
      test={@rerun_test}
    />
    <.scoring_panel
      :if={@project.line == :skills and is_map(@rerun_test) and is_map(@rerun_test["scoring"])}
      scoring={@rerun_test["scoring"]}
    />
    <.eval_panel :if={@project.line == :evals and is_map(@rerun_test)} test={@rerun_test} />
    <.environment_panel
      :if={@project.line == :environments and is_map(@rerun_test)}
      test={@rerun_test}
    />
    <.replacement_panel
      :if={is_map(@rerun_test) and is_map(@rerun_test["replacement"])}
      replacement={@rerun_test["replacement"]}
    />
    <.gate0_panel
      :if={is_map(@rerun_test) and is_map(@rerun_test["gate0"])}
      gate0={@rerun_test["gate0"]}
    />
    <.serve_panel
      :if={@project.line in [:models, :model_climb] and @serve_files != []}
      files={@serve_files}
      project_id={@project.id}
      prompt_mode={@prompt_mode}
    />

    <section
      :if={@project.line == :skills and is_map(@summary)}
      class="account-panel"
      aria-labelledby="project-comparison-title"
    >
      <h2 id="project-comparison-title">Comparison</h2>
      <p class="project-note">
        The original Skill and the selected one on the final test: {count(
          @summary["final_cases"],
          "case",
          "cases"
        )}, each run {count(@summary["repeats"], "time", "times")}.
      </p>
      <div class="project-meters" style={"--pass-bar: #{percent(@summary["pass_bar"])}%"}>
        <.meter id="project-before" label="Before" counts={@original} tone="before" />
        <.meter id="project-after" label="After" counts={@selected} tone="after" />
        <p class="project-meters__legend project-note" aria-hidden="true">
          <span class="project-meters__tick"></span> Pass bar
        </p>
      </div>
      <dl class="project-facts project-facts--row">
        <div>
          <dt>Difference</dt>
          <dd>{difference(@summary["difference"])}</dd>
        </div>
        <div>
          <dt>Certainty</dt>
          <dd>{chance(@summary["p_value"])}</dd>
        </div>
        <div>
          <dt>Pass bar</dt>
          <dd>
            {percent(@summary["pass_bar"])}%, {if @summary["pass_bar_met"],
              do: "met",
              else: "not met"}
          </dd>
        </div>
        <div>
          <dt>Worse</dt>
          <dd>{worse(@summary["regressions"])}</dd>
        </div>
      </dl>
    </section>

    <section class="account-panel project-download" aria-labelledby="project-download-title">
      <h2 id="project-download-title">Download</h2>
      <p>{package_contents(@project.line)}</p>
      <div class="project-download__action">
        <a
          id="project-download"
          href={~p"/techtree/account/projects/#{@project.id}/package"}
          class="rg-button rg-button--primary"
          download
        >
          <span class="rg-button__label">Download</span>
        </a>
        <ShareDialog.share_dialog
          :if={@share_story}
          id={"share-project-#{@project.id}"}
          story={@share_story}
          label="Share card"
        />
        <span class="project-note">{size(@project.package_size)}</span>
      </div>
      <dl class="project-facts">
        <div>
          <dt>Checksum</dt>
          <dd class="project-checksum">
            <code id="project-checksum">{@project.package_sha256}</code>
            <Primitives.copy_icon
              id="project-checksum-copy"
              text={@project.package_sha256}
              label="Copy the checksum"
            />
          </dd>
        </div>
      </dl>
      <p class="project-note">
        The checksum is the file’s SHA-256, to check the download
        <span :if={@manifest["schema"]}>
          · {@manifest["schema"]}
          <span :if={is_list(@manifest["files"])}>
            ({count(length(@manifest["files"]), "file", "files")})
          </span>
        </span>
      </p>
    </section>

    <SkillInsights.skill_diff_viewer
      :if={@project.line == :skills and @skill_diff}
      id="project-skill-diff"
      diff={@skill_diff}
      mode={@diff_mode}
    />

    <SkillInsights.env_evolution_card
      :if={
        @project.line == :skills and
          (is_map(@manifest["env_evolution"]) or is_map(@order_live_progress["env_evolution"]))
      }
      id="project-env-evolution"
      env_evolution={@manifest["env_evolution"] || @order_live_progress["env_evolution"]}
    />

    <AdoptionGateEvidence.result_card
      :if={
        is_map(@manifest["adoption_gate_v1"]) or
          is_map(@order_live_progress["adoption_gate_v1"])
      }
      id="project-adoption-gate-result"
      gate={@manifest["adoption_gate_v1"] || @order_live_progress["adoption_gate_v1"]}
    />

    <SkillInsights.specialization_verification_card
      :if={
        is_map(@manifest["specialization_verification"]) or
          is_map(@order_live_progress["specialization_verification"])
      }
      id="project-specialization-verification"
      verification={
        @manifest["specialization_verification"] ||
          @order_live_progress["specialization_verification"]
      }
    />

    <SkillInsights.case_flip_matrix
      :if={@project.line == :skills and is_list(@manifest["cases"])}
      id="project-cases"
      cases={@manifest["cases"]}
      intake_cases={@intake_cases}
      filter={@case_filter}
      page={@cases_page}
      selected_case={@selected_case}
    />

    <SkillInsights.deployment_guardrails_card
      :if={@project.line == :skills}
      id="project-skill-guardrails"
      verdict={@project.verdict}
      setup={@manifest["setup"] || %{}}
      summary={@summary || %{}}
      preflight={@skill_preflight}
      live_progress={@order_live_progress}
    />

    <section
      :if={@project.line == :skills and is_list(@manifest["selection"])}
      class="account-panel"
      aria-labelledby="project-candidates-title"
    >
      <h2 id="project-candidates-title">Candidates</h2>
      <div class="project-table" role="region" aria-labelledby="project-candidates-title" tabindex="0">
        <table id="project-candidates">
          <thead>
            <tr>
              <th scope="col">Candidate</th>
              <th scope="col">Solved</th>
              <th scope="col">Outcome</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={candidate <- @manifest["selection"]}>
              <th scope="row">{candidate_name(candidate["candidate"])}</th>
              <td class="project-table__num">
                {Format.int(candidate["solved"])} of {Format.int(candidate["attempts"])}
              </td>
              <td><.outcome candidate={candidate} /></td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>

    <section
      :if={@project.line == :skills and is_map(@manifest["setup"])}
      class="account-panel account-details"
      aria-labelledby="project-setup-title"
    >
      <h2 id="project-setup-title">Setup</h2>
      <dl>
        <div>
          <dt>Model</dt>
          <dd><bdi>{@manifest["setup"]["model"]}</bdi></dd>
        </div>
        <div :if={@manifest["setup"]["tools"] != []}>
          <dt>Tools</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={tool <- @manifest["setup"]["tools"]}>
                {Services.label(%{maker: tool["maker"], name: tool["name"]})}
                <span class="project-note">{tool["version"]}</span>
              </li>
            </ul>
          </dd>
        </div>
        <div :if={@manifest["setup"]["limits"] != %{}}>
          <dt>Settings</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={{name, value} <- Enum.sort(@manifest["setup"]["limits"])}>
                {setting(name, value)}
              </li>
            </ul>
          </dd>
        </div>
        <div>
          <dt>Split</dt>
          <dd>{split(@manifest["setup"]["split"])}</dd>
        </div>
      </dl>
    </section>

    <section class="account-panel" aria-labelledby="project-report-title">
      <h2 id="project-report-title">Report</h2>
      <div id="project-report" class="docs-prose project-report">{raw(@report)}</div>
    </section>
    """
  end

  attr :test, :map, required: true

  defp model_panel(assigns) do
    training = Map.get(assigns.test, "training") || %{}
    prompt_mode = prompt_mode(assigns.test)
    source_weights = Map.get(assigns.test, "source_weights") || %{}
    source_verified = assigns.test["source_verified"] == true
    cases = Map.get(assigns.test, "cases") || []
    settings = Map.get(assigns.test, "settings") || %{}

    assigns =
      assign(assigns,
        training: training,
        prompt_mode: prompt_mode,
        source_weights: source_weights,
        source_verified: source_verified,
        cases_count: length(cases),
        settings: settings
      )

    ~H"""
    <section class="account-panel account-details" aria-labelledby="project-model-title">
      <div class="project-verdict__head">
        <h2 id="project-model-title">Training &amp; serving contract</h2>
        <Primitives.status
          tone={if @source_verified, do: "success", else: "warning"}
          class="project-verdict__status"
        >
          {if @source_verified, do: "Source weights verified", else: "Source unverified"}
        </Primitives.status>
      </div>
      <Primitives.notice
        :if={@prompt_mode == "no_skill"}
        id="project-prompt-alignment-notice"
        tone="warning"
      >
        <strong>Prompt Alignment Law (<code>no_skill</code>):</strong>
        This adapter was trained without <code>SKILL.md</code>. Serve it with no Skill prompt at
        inference — re-attaching a Skill prompt onto a no-skill SFT adapter regresses accuracy.
      </Primitives.notice>
      <Primitives.notice
        :if={@prompt_mode == "with_skill"}
        id="project-prompt-alignment-notice"
        tone="info"
      >
        <strong>Prompt Alignment Law (<code>with_skill</code>):</strong>
        This adapter was trained with <code>SKILL.md</code> attached. Keep the exact training Skill
        prompt attached at inference.
      </Primitives.notice>
      <dl>
        <div :if={@training["mode"]}>
          <dt>Training mode</dt>
          <dd>{training_mode_label(@training)}</dd>
        </div>
        <div :if={@prompt_mode}>
          <dt>Inference prompt</dt>
          <dd><code>{@prompt_mode}</code></dd>
        </div>
        <div :if={@source_weights["repository"] || @source_weights["model"]}>
          <dt>Source weights</dt>
          <dd>
            <bdi>{@source_weights["repository"] || @source_weights["model"]}</bdi>
            <span
              :if={@source_weights["revision"]}
              class="project-note"
              title={to_string(@source_weights["revision"])}
            >
              ({String.slice(to_string(@source_weights["revision"]), 0, 12)})
            </span>
          </dd>
        </div>
        <div :if={@cases_count > 0}>
          <dt>Held-out test</dt>
          <dd>
            {count(@cases_count, "case", "cases")}
            <span :if={@test["repeats"]}>
              · {count(@test["repeats"], "repeat", "repeats")} each
            </span>
          </dd>
        </div>
        <div :if={@training["steps"] || @training["batch_size"] || @training["seq_len"]}>
          <dt>Run parameters</dt>
          <dd>
            <ul class="project-plain-list">
              <li :if={@training["steps"]}>Steps: {Format.int(@training["steps"])}</li>
              <li :if={@training["batch_size"]}>
                Batch size: {Format.int(@training["batch_size"])}
              </li>
              <li :if={@training["seq_len"]}>
                Sequence length: {Format.int(@training["seq_len"])}
              </li>
              <li :if={is_boolean(@training["thinking"])}>
                Thinking: {if @training["thinking"], do: "on", else: "off"}
              </li>
            </ul>
          </dd>
        </div>
        <div :if={@settings != %{}}>
          <dt>Evaluation settings</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={{name, value} <- Enum.sort(@settings)}>{setting(name, value)}</li>
            </ul>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :test, :map, required: true

  defp forecasting_panel(assigns) do
    assigns =
      assign(assigns,
        contract: assigns.test["signal_contract"],
        walk: assigns.test["walk_forward"]
      )

    ~H"""
    <section id="project-forecasting" class="account-panel account-details">
      <h2>Walk-forward forecast</h2>
      <dl :if={is_map(@walk)}>
        <div :if={is_integer(@walk["horizon"])}>
          <dt>Forecast horizon</dt><dd>{Format.plural(@walk["horizon"], "period", "periods")}</dd>
        </div>
        <div :if={is_integer(@walk["step_size"])}>
          <dt>Step between origins</dt><dd>
            {Format.plural(@walk["step_size"], "period", "periods")}
          </dd>
        </div>
      </dl>
      <.scoring_panel :if={is_map(@test["scoring"])} scoring={@test["scoring"]} />
    </section>
    <section
      :if={is_map(@contract)}
      id="project-signal-contract"
      class="account-panel account-details"
    >
      <h2>Signal contract</h2>
      <Primitives.status :if={is_binary(@contract["license"])} tone="success">
        Commercial license · {@contract["license"]}
      </Primitives.status>
      <dl>
        <div
          :for={
            {key, label} <- [
              {"schema", "Schema"},
              {"as_of_semantics", "As-of semantics"},
              {"model", "Model"},
              {"baseline_model", "Baseline model"},
              {"horizon", "Horizon"},
              {"freq", "Frequency"},
              {"quantiles", "Quantiles"},
              {"cutoff_ts", "Data cutoff"},
              {"weights_sha256", "Weights identifier (weights_sha256)"},
              {"split_sha256", "Split checksum (split_sha256)"}
            ]
          }
          :if={Map.has_key?(@contract, key)}
        >
          <dt>{label}</dt><dd><code>{receipt_value(@contract[key])}</code></dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :scoring, :map, required: true

  defp scoring_panel(assigns) do
    scores = assigns.scoring
    baseline = metric_scores(scores["baseline_metrics"], scores["rule"], scores["baseline_score"])

    candidate =
      metric_scores(scores["candidate_metrics"], scores["rule"], scores["candidate_score"])

    metrics =
      for metric <- ~w(brier crps wql mase),
          is_number(baseline[metric]) or is_number(candidate[metric]),
          do: {String.upcase(metric), baseline[metric], candidate[metric]}

    assigns = assign(assigns, metrics: metrics)

    ~H"""
    <section id="project-scoring" class="account-details">
      <h3>Proper scoring</h3>
      <Primitives.status :if={is_binary(@scoring["direction"])} tone="neutral">
        {@scoring["direction"]}
      </Primitives.status>
      <div :if={@metrics != []} class="project-table" tabindex="0">
        <table>
          <thead>
            <tr>
              <th scope="col">Metric</th><th scope="col">Baseline</th><th scope="col">Candidate</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{name, baseline, candidate} <- @metrics}>
              <th scope="row">{name}</th>
              <td class="project-table__num">{Format.number(baseline, 4)}</td>
              <td class="project-table__num">{Format.number(candidate, 4)}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <dl>
        <div :if={is_binary(@scoring["rule"])}>
          <dt>Primary rule</dt><dd>{@scoring["rule"]}</dd>
        </div>
        <div :if={is_number(@scoring["delta"])}>
          <dt>Score change</dt><dd>{Format.number(@scoring["delta"], 4)}</dd>
        </div>
        <div :if={is_number(@scoring["relative_improvement"])}>
          <dt>Relative improvement</dt><dd>
            {Format.fixed(@scoring["relative_improvement"] * 100.0, 2)}%
          </dd>
        </div>
        <div :if={is_integer(@scoring["n_origins"])}>
          <dt>Forecast origins</dt><dd>{Format.int(@scoring["n_origins"])}</dd>
        </div>
        <div :if={is_binary(@scoring["paired_test"])}>
          <dt>Paired test</dt><dd>
            {if @scoring["paired_test"] == "diebold_mariano_hln_hac",
              do: "Diebold–Mariano (DM-HLN, HAC)",
              else: @scoring["paired_test"]}
          </dd>
        </div>
        <div :if={is_number(@scoring["dm_stat"])}>
          <dt>DM statistic</dt><dd>{Format.number(@scoring["dm_stat"], 4)}</dd>
        </div>
        <div :if={is_number(@scoring["p_value"])}>
          <dt>p-value</dt><dd>{Format.number(@scoring["p_value"], 4)}</dd>
        </div>
      </dl>
    </section>
    """
  end

  defp metric_scores(metrics, rule, primary) do
    metrics =
      if is_map(metrics),
        do: Map.filter(metrics, fn {_key, value} -> is_number(value) end),
        else: %{}

    if is_number(primary), do: Map.put_new(metrics, rule, primary), else: metrics
  end

  defp receipt_value(value) when is_binary(value), do: value
  defp receipt_value(value), do: Jason.encode!(value)

  attr :test, :map, required: true

  defp eval_panel(assigns) do
    cases = Map.get(assigns.test, "cases") || []
    models = Map.get(assigns.test, "models") || []
    settings = Map.get(assigns.test, "settings") || %{}

    assigns =
      assign(assigns,
        cases_count: length(cases),
        models: models,
        settings: settings
      )

    ~H"""
    <section class="account-panel account-details" aria-labelledby="project-eval-title">
      <h2 id="project-eval-title">Evaluation setup</h2>
      <dl>
        <div :if={@cases_count > 0}>
          <dt>Reviewed suite</dt>
          <dd>
            {count(@cases_count, "case", "cases")}
            <span :if={@test["repeats"]}>
              · {count(@test["repeats"], "repeat", "repeats")} each
            </span>
          </dd>
        </div>
        <div :if={is_number(@test["pass_bar"])}>
          <dt>Pass bar</dt>
          <dd>{percent(@test["pass_bar"])}%</dd>
        </div>
        <div :if={@models != []}>
          <dt>Measured models</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={m <- @models}><bdi>{m["name"]}</bdi></li>
            </ul>
          </dd>
        </div>
        <div :if={@settings != %{}}>
          <dt>Settings</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={{name, value} <- Enum.sort(@settings)}>{setting(name, value)}</li>
            </ul>
          </dd>
        </div>
      </dl>
      <.scoring_panel :if={is_map(@test["scoring"])} scoring={@test["scoring"]} />
      <section :if={is_map(@test["conformance"])} id="project-conformance">
        <h3>Trace conformance · everystate-conform</h3>
        <dl>
          <div :for={{key, value} <- Enum.sort(@test["conformance"])}>
            <dt>{words(key)}</dt><dd>{receipt_value(value)}</dd>
          </div>
        </dl>
      </section>
    </section>
    """
  end

  attr :test, :map, required: true

  defp environment_panel(assigns) do
    tasks = Map.get(assigns.test, "tasks") || []
    images = Map.get(assigns.test, "images") || []
    baseline = assigns.test["baseline"]

    assigns =
      assign(assigns,
        tasks: tasks,
        images: images,
        baseline: baseline
      )

    ~H"""
    <section class="account-panel account-details" aria-labelledby="project-env-title">
      <h2 id="project-env-title">Environment soundness &amp; baseline</h2>
      <dl>
        <div>
          <dt>Sound tasks</dt>
          <dd>
            {count(length(@tasks), "verified task", "verified tasks")}
            <span :if={is_number(@test["sound_bar"])} class="project-note">
              (soundness bar {percent(@test["sound_bar"])}%)
            </span>
          </dd>
        </div>
        <div :if={@images != []}>
          <dt>Pinned offline images</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={img <- @images}><code>{img}</code></li>
            </ul>
          </dd>
        </div>
        <div :if={is_map(@baseline)}>
          <dt>Baseline run</dt>
          <dd>
            <bdi>{@baseline["model"]}</bdi>
            <span :if={@baseline["mode"]} class="project-note"> · {@baseline["mode"]}</span>
            <span :if={@baseline["repeats"]} class="project-note">
              · {count(@baseline["repeats"], "repeat", "repeats")}
            </span>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  defp training_mode_label(%{"mode" => mode} = training) do
    prime_rl? = is_map(training["versions"]) and is_binary(training["versions"]["prime-rl"])

    case {mode, prime_rl?} do
      {"rl", true} -> "GRPO RL (prime-rl)"
      {"rl", false} -> "GRPO RL"
      {"sft", true} -> "LoRA SFT (prime-rl)"
      {"sft", false} -> "LoRA SFT"
      {other, _} -> to_string(other)
    end
  end

  defp training_mode_label(other), do: to_string(other)

  attr :replacement, :map, required: true

  defp replacement_panel(assigns) do
    rep = assigns.replacement
    rec = rep["recommendation"]
    {rec_label, rec_tone, rec_note} = replacement_summary(rec)

    assigns =
      assign(assigns,
        rec_label: rec_label,
        rec_tone: rec_tone,
        rec_note: rec_note
      )

    ~H"""
    <section
      id="project-replacement"
      class="account-panel account-details"
      aria-labelledby="project-replacement-title"
    >
      <div class="project-verdict__head">
        <h2 id="project-replacement-title">Replacement economics</h2>
        <Primitives.status
          :if={@rec_label}
          tone={@rec_tone}
          class="project-verdict__status"
        >
          {@rec_label}
        </Primitives.status>
      </div>
      <p class="project-note">
        {@rec_note}
      </p>
      <dl class="project-facts project-facts--row">
        <div :if={is_binary(@replacement["current_model"])}>
          <dt>Current model</dt>
          <dd><bdi>{@replacement["current_model"]}</bdi></dd>
        </div>
        <div :if={is_number(@replacement["current_cost_per_1k_usd"])}>
          <dt>Current cost / 1k</dt>
          <dd>{format_usd(@replacement["current_cost_per_1k_usd"])}</dd>
        </div>
        <div :if={is_number(@replacement["proposed_cost_per_1k_usd"])}>
          <dt>Specialist cost / 1k</dt>
          <dd>{format_usd(@replacement["proposed_cost_per_1k_usd"])}</dd>
        </div>
        <div :if={is_number(@replacement["speedup_x"])}>
          <dt>Speedup</dt>
          <dd>{format_multiplier(@replacement["speedup_x"])}×</dd>
        </div>
        <div :if={is_number(@replacement["token_reduction_x"])}>
          <dt>Token reduction</dt>
          <dd>{format_multiplier(@replacement["token_reduction_x"])}× fewer</dd>
        </div>
        <div :if={is_number(@replacement["monthly_savings_usd"])}>
          <dt>Est. monthly savings</dt>
          <dd>{format_usd_whole(@replacement["monthly_savings_usd"])}/mo</dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :gate0, :map, required: true

  defp gate0_panel(assigns) do
    gate0 = assigns.gate0
    candidates = Enum.filter(gate0["candidates"] || [], &is_map/1)

    {status_label, status_tone} =
      cond do
        gate0["cheaper_option_sufficient"] == true -> {"Cheaper model / Skill sufficient", "info"}
        gate0["qualified"] == true -> {"Training qualified", "success"}
        true -> {"Reviewed", "neutral"}
      end

    assigns =
      assign(assigns,
        candidates: candidates,
        status_label: status_label,
        status_tone: status_tone
      )

    ~H"""
    <section
      id="project-gate0"
      class="account-panel"
      aria-labelledby="project-gate0-title"
    >
      <div class="project-verdict__head">
        <h2 id="project-gate0-title">Gate 0 qualification</h2>
        <Primitives.status tone={@status_tone} class="project-verdict__status">
          {@status_label}
        </Primitives.status>
      </div>
      <p class="project-note">
        Cheaper off-the-shelf models and Skill options checked before committing GPU training budget.
      </p>
      <div
        :if={@candidates != []}
        class="project-table"
        role="region"
        aria-labelledby="project-gate0-title"
        tabindex="0"
      >
        <table id="project-gate0-candidates">
          <thead>
            <tr>
              <th scope="col">Candidate</th>
              <th scope="col">Mode</th>
              <th scope="col">Pass rate</th>
              <th scope="col">Cost / 1k</th>
              <th scope="col">Latency</th>
              <th scope="col">Notes</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={candidate <- @candidates}>
              <th scope="row"><bdi>{candidate["name"] || "—"}</bdi></th>
              <td>
                <code :if={is_binary(candidate["mode"])}>{candidate["mode"]}</code>
                <span :if={!is_binary(candidate["mode"])} class="project-note">—</span>
              </td>
              <td>{format_rate(candidate["pass_rate"])}</td>
              <td>{format_usd(candidate["cost_per_1k_usd"])}</td>
              <td>{format_seconds(candidate["latency_s"])}</td>
              <td><span class="project-note">{candidate["notes"] || "—"}</span></td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
    """
  end

  attr :files, :list, required: true
  attr :project_id, :string, required: true
  attr :prompt_mode, :string, default: nil

  defp serve_panel(assigns) do
    cli_command =
      "regents call techtree_account_project_package --scope techtree -a id=#{assigns.project_id} --json"

    assigns = assign(assigns, cli_command: cli_command)

    ~H"""
    <section
      id="project-serve"
      class="account-panel account-details"
      aria-labelledby="project-serve-title"
    >
      <div class="project-verdict__head">
        <h2 id="project-serve-title">Monday-morning deployment</h2>
        <Primitives.status tone="success" class="project-verdict__status">
          {count(length(@files), "serve file", "serve files")}
        </Primitives.status>
      </div>
      <p class="project-note">
        Ready-to-run serving configs bundled inside <code>serve/</code>.
        <span :if={@prompt_mode}>
          Keep inference aligned with <code>{@prompt_mode}</code>.
        </span>
      </p>
      <dl>
        <div>
          <dt>Bundled files</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={file <- @files}>
                <code>{file["path"]}</code>
                <span :if={is_integer(file["size_bytes"])} class="project-note">
                  · {size(file["size_bytes"])}
                </span>
                <span :if={serve_file_note(file["path"])} class="project-note">
                  — {serve_file_note(file["path"])}
                </span>
              </li>
            </ul>
          </dd>
        </div>
        <div>
          <dt>Verify &amp; download via CLI</dt>
          <dd class="project-checksum">
            <code id="project-serve-cli">{@cli_command}</code>
            <Primitives.copy_icon
              id="project-serve-cli-copy"
              text={@cli_command}
              label="Copy the CLI download command"
            />
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  defp prompt_mode(%{"inference_prompt_mode" => mode}) when is_binary(mode) and mode != "",
    do: mode

  defp prompt_mode(%{"training" => %{"inference_prompt_mode" => mode}})
       when is_binary(mode) and mode != "",
       do: mode

  defp prompt_mode(_other), do: nil

  @default_replacement_note "Proposed specialist compared against your current model on cost, throughput, and token budget."

  defp replacement_summary("replace_with_specialist"),
    do: {"Replace with specialist", "success", @default_replacement_note}

  defp replacement_summary("use_cheaper_model"),
    do: {"Use cheaper model", "info", @default_replacement_note}

  defp replacement_summary("keep_current"),
    do: {"Keep current", "neutral", @default_replacement_note}

  defp replacement_summary(other) when is_binary(other) do
    trimmed = String.trim(other)

    cond do
      trimmed == "" ->
        {nil, "neutral", @default_replacement_note}

      String.length(trimmed) <= 32 and not String.contains?(trimmed, " ") ->
        {words(trimmed), "neutral", @default_replacement_note}

      true ->
        {label, tone} = classify_replacement_prose(String.downcase(trimmed))
        {label, tone, trimmed}
    end
  end

  defp replacement_summary(_other), do: {nil, "neutral", @default_replacement_note}

  defp classify_replacement_prose(lower) do
    cond do
      String.contains?(lower, "do not deploy") or String.contains?(lower, "keep current") ->
        {"Keep current", "neutral"}

      String.contains?(lower, "cheaper") and String.contains?(lower, "sufficient") ->
        {"Use cheaper model", "info"}

      String.contains?(lower, "deploy") or String.contains?(lower, "replace") ->
        {"Replace with specialist", "success"}

      true ->
        {"Reviewed", "neutral"}
    end
  end

  defp serve_file_note("serve/vllm.sh"), do: "local OpenAI-compatible vLLM launch script"
  defp serve_file_note("serve/merge_lora.py"), do: "merge LoRA adapter into standalone weights"

  defp serve_file_note("serve/prime_deploy.toml"),
    do: "Prime Intellect Model Factory deploy config"

  defp serve_file_note("serve/check_prompt_mode.py"),
    do: "smoke test verifying Prompt Alignment Law"

  defp serve_file_note("serve/openshell_policy.yaml"),
    do: "OpenShell sandbox policy shipped with served specialist"

  defp serve_file_note("serve/nemoclaw_run.sh"),
    do: "NemoClaw sandboxed serving launcher"

  defp serve_file_note(_path), do: nil

  defp format_usd(value), do: Format.usd(value, subdollar_3?: true)

  defp format_usd_whole(value) when is_number(value) do
    sign = if value < 0, do: "-", else: ""
    sign <> "$" <> Format.int(round(abs(value)))
  end

  defp format_usd_whole(_other), do: "—"

  defp format_multiplier(value) when is_number(value), do: Format.fixed(value, 1)
  defp format_multiplier(_other), do: "—"

  defp format_rate(value) when is_number(value) and value >= 0 and value <= 1,
    do: Format.fixed(Format.clamp_pct(value * 100.0), 1) <> "%"

  defp format_rate(value) when is_number(value),
    do: Format.fixed(Format.clamp_pct(value), 1) <> "%"

  defp format_rate(_other), do: "—"

  defp format_seconds(value) when is_number(value),
    do: Format.fixed(value, 2) <> " s"

  defp format_seconds(_other), do: "—"

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :counts, :map, required: true
  attr :tone, :string, required: true

  # One row: its name, its bar against the pass bar, and its figures as text.
  defp meter(assigns) do
    assigns = assign(assigns, share: share(assigns.counts))

    ~H"""
    <div id={@id} class={["project-meter", "project-meter--#{@tone}"]}>
      <span class="project-meter__label">{@label}</span>
      <span class="project-meter__track" aria-hidden="true">
        <span class="project-meter__fill" style={"inline-size: #{@share}%"}></span>
      </span>
      <span class="project-meter__figure">
        {Format.int(@counts["solved"])} of {Format.int(@counts["attempts"])}
        <span class="project-note">{round(@share)}%</span>
      </span>
    </div>
    """
  end

  attr :verdict, :atom, required: true

  # A project's verdict as a calm status.
  defp verdict(assigns) do
    ~H"""
    <Primitives.status tone={verdict_tone(@verdict)} class="project-verdict__status">
      {verdict_name(@verdict)}
    </Primitives.status>
    """
  end

  attr :candidate, :map, required: true

  defp outcome(assigns) do
    ~H"""
    <Primitives.status :if={@candidate["selected"]} tone="success">Selected</Primitives.status>
    <Primitives.status :if={@candidate["refused"]} tone="warning">Refused</Primitives.status>
    <span :if={not @candidate["selected"] and not @candidate["refused"]} class="project-note">
      Not selected
    </span>
    """
  end

  attr :at, DateTime, required: true

  defp day(assigns) do
    ~H"""
    <%= if Format.valid_timestamp?(@at) do %>
      <time datetime={DateTime.to_iso8601(@at)}>{Format.format_date(@at)}</time>
    <% else %>
      <span>—</span>
    <% end %>
    """
  end

  @doc "A verdict's name, as every page and answer gives it."
  @spec verdict_name(atom()) :: String.t()
  def verdict_name(:improved), do: "Improved"
  def verdict_name(:inconclusive), do: "No clear difference"
  def verdict_name(:not_improved), do: "Not improved"
  def verdict_name(:pass_bar_met), do: "Pass bar met"
  def verdict_name(:pass_bar_not_met), do: "Pass bar not met"
  def verdict_name(:completed), do: "Completed"
  def verdict_name(:insufficient_tasks), do: "Too few sound tasks"

  defp verdict_tone(verdict) when verdict in [:improved, :pass_bar_met, :completed], do: "success"
  defp verdict_tone(_verdict), do: "neutral"

  defp verdict_line(:skills, :improved),
    do: "The selected Skill did better than the original on the final test."

  defp verdict_line(:skills, :inconclusive),
    do: "The final test found no clear difference between the selected Skill and the original."

  defp verdict_line(:skills, :not_improved),
    do: "The selected Skill did not do better than the original on the final test."

  defp verdict_line(:evals, :pass_bar_met), do: "The baseline met the agreed pass bar."

  defp verdict_line(:evals, :pass_bar_not_met),
    do: "The baseline fell short of the agreed pass bar."

  defp verdict_line(:environments, :completed),
    do: "The environment passed its task checks and ran a baseline."

  defp verdict_line(:environments, :insufficient_tasks),
    do: "Too few tasks passed their checks to run a baseline."

  defp verdict_line(:models, :improved),
    do: "The trained model met the improvement bar on held-out cases."

  defp verdict_line(:models, :inconclusive),
    do: "The held-out test did not establish a difference."

  defp verdict_line(:models, :not_improved),
    do: "The trained model fell short of the improvement bar."

  defp verdict_line(:forecasting, :improved),
    do: "The forecast beat the baseline on the held-out walk-forward test."

  defp verdict_line(:forecasting, :inconclusive),
    do: "The walk-forward test found no clear difference."

  defp verdict_line(:forecasting, :not_improved),
    do: "The forecast fell short of the agreed improvement bar."

  defp verdict_line(:model_climb, :improved),
    do: "The climbed model artifact beat the pinned parent baseline under its signed proof."

  defp verdict_line(:model_climb, :inconclusive),
    do: "The climb proof did not establish a clear difference over the parent baseline."

  defp verdict_line(:model_climb, :not_improved),
    do: "The climbed model artifact fell short of the parent baseline release gate."

  defp package_contents(:forecasting),
    do: "The forecast report, data, and instructions to rerun the walk-forward comparison."

  defp package_contents(:skills),
    do:
      "One compressed file with the report, your original and selected Skill, the final test’s cases and the steps to run the test again."

  defp package_contents(:evals),
    do: "The report, the reviewed evaluation and how to run it again."

  defp package_contents(:environments),
    do: "The report, any sound tasks and how to check them again."

  defp package_contents(:models),
    do: "The report, trained adapter, recipe, held-out test, and any bundled serving scripts."

  defp package_contents(:model_climb),
    do:
      "The report, signed Model Climb proof, benchmark rerun instructions, and any bundled artifact or serving files."

  # The share of attempts solved, as a percentage of the bar's length.
  defp share(%{"solved" => solved, "attempts" => attempts}),
    do: Format.share_pct(solved, attempts)

  defp share(_), do: 0.0

  defp percent(share) when is_number(share), do: round(Format.clamp_pct(share * 100))
  defp percent(_), do: 0

  # The difference in cases solved, after against before, in words.
  defp difference(0), do: "No change"
  defp difference(difference) when difference > 0, do: "+#{Format.int(difference)} solved"
  defp difference(difference), do: "−#{Format.int(abs(difference))} solved"

  defp chance(nil), do: "Not measured"

  defp chance(p_value),
    do: if(AdoptionCard.beyond_chance?(p_value), do: "Beyond chance", else: "Could be chance")

  defp worse(0), do: "No cases"
  defp worse(1), do: "1 case"
  defp worse(cases), do: "#{Format.int(cases)} cases"

  defp count(number, one, many), do: Format.plural(number, one, many)

  defp candidate_name("original"), do: "Original"
  defp candidate_name("rewrite"), do: "Rewrite"
  defp candidate_name("skillopt"), do: "SkillOpt"

  # A setting as a person reads it: `max_turns` 1 is "Max turns: 1", and a
  # count of seconds says so, `time_limit_seconds` 480 being "Time limit: 480 seconds".
  defp setting(name, value) do
    case String.replace_suffix(name, "_seconds", "") do
      ^name ->
        formatted = if is_number(value), do: Format.number(value, 4), else: value
        "#{words(name)}: #{formatted}"

      base ->
        unit =
          cond do
            is_integer(value) -> Format.plural(value, "second", "seconds")
            is_number(value) -> "#{Format.number(value, 2)} seconds"
            true -> "#{value} seconds"
          end

        "#{words(base)}: #{unit}"
    end
  end

  defp words(name), do: name |> String.replace("_", " ") |> String.capitalize()

  defp split(split),
    do:
      "#{count(split["working"], "case", "cases")} to improve the Skill, #{Format.int(split["selection"])} to choose a candidate, #{Format.int(split["final"])} for the final test"

  # A size in bytes as a person reads it.
  defp size(bytes), do: Format.bytes(bytes)

  # The report is Markdown the factory wrote, stored with the project. It is
  # rendered with raw HTML left out (`RegentBlog.markdown/1`: MDEx with
  # `unsafe: false`, which also drops javascript:, vbscript:, file: and data:
  # addresses), then every link and picture keeps its address only when it is
  # https with a host: any other link is drawn as its words alone, and any other
  # picture is dropped rather than emitting a broken empty `<img>`.
  defp report_html(nil), do: ""

  defp report_html(markdown) do
    {html, _contents} = RegentBlog.markdown(markdown)

    html
    |> Floki.parse_fragment!()
    |> Floki.traverse_and_update(&https_addresses_only/1)
    |> Floki.raw_html()
  end

  defp https_addresses_only({"img", attributes, _children}) do
    src =
      Enum.find_value(attributes, fn
        {"src", value} when is_binary(value) -> String.trim(value)
        _ -> nil
      end)

    if is_binary(src) and https?(src) do
      attributes =
        if List.keymember?(attributes, "data-img-fallback", 0) do
          attributes
        else
          attributes ++ [{"data-img-fallback", "hide"}]
        end

      {"img", attributes, []}
    else
      nil
    end
  end

  defp https_addresses_only({tag, attributes, children}) do
    attributes =
      Enum.reject(attributes, fn {name, value} ->
        name in ["href", "src"] and not https?(value)
      end)

    {tag, attributes, children}
  end

  defp https_addresses_only(node), do: node

  defp https?(address) do
    case URI.parse(address) do
      %URI{scheme: "https", host: host} when is_binary(host) and host != "" -> true
      _other -> false
    end
  end
end
