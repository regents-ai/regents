defmodule RegentsWeb.Techtree.RunsLive.Index do
  @moduledoc """
  Every run somebody has published, newest arrival first.

  This page is a log and not a table of standings, and the difference is the
  whole design of it. Entries are ordered by when they landed, newest first,
  and by nothing else. There is no position number, no "best", no control that
  would reorder them, and no way for a reader to ask for one — because an
  ordering is a ranking whatever it is called, and the Climb these runs belong
  to says in its own manifest that it has no leaderboard.

  Everything on a row was recomputed from bytes that verify, with one named
  exception. The publisher is the fingerprint of the key that signed the
  bundle; the agent and the model are what the campaign pinned; the scores come
  from a signed report whose own digest was checked. The exception is the
  Skill's name and GitHub link, which the publisher may send beside the signed
  bundle rather than inside it. Nothing checks them, so a row that shows either
  says, in its own words, that the publisher gave it and that it was not
  checked. Both are short labels of a fixed shape, never a sentence, which is
  why there is nothing on this page to moderate.

  Scores are rounded to three decimal places and otherwise shown as recorded.
  Each Climb's page says how its tasks are scored, so no mean is turned into a
  percentage here and no bar pretends to know where the scale ends.

  Filters narrow the log and never hide any of it by default. Each one offers
  every value the filters before it leave, plus "All", and an address that
  chooses nothing shows every Result. The page says how many Results match out
  of how many there are.

  The page repeats nothing typed into its address. An address it cannot read
  says so; one naming a selection with no Results names only the parts this
  site recognises.

  A withdrawn run keeps its row and says so. Withdrawal is an event appended to
  the log rather than a hole punched in it, and a log that quietly dropped its
  withdrawn entries would be a log with gaps nothing explained.

  The log did not open empty: this project's own certification runs went on it
  first, through the same address as everybody else's. The page says so in one
  sentence of its own. It is not said on a row, and it deliberately cannot be:
  a row carries only what was signed, so a badge reading "ours" would be the
  one unverifiable claim on a page whose whole point is that it has none. A
  sentence the page makes about itself is a different kind of thing — a reader
  can weigh who is saying it, which is exactly what they cannot do with a
  label sitting on somebody's result.

  The page reads one keyset page at a time, twenty-five by default, newest
  first, and the next page holds the entries that arrived before it — the same
  rule the read endpoint follows, so the two cannot disagree about what "the
  next page" means.

  The page says what the checking was and what it was not. This site checked
  that a receipt is internally consistent and signed by the key it names. It
  did not watch the run and did not repeat it. Both halves are on the page,
  because only one of them is a page about evidence.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Regents.Techtree.Catalog.Query, as: Catalog
  alias Regents.Techtree.Catalog.Route
  alias Regents.Techtree.Experiments
  alias Regents.Techtree.Network
  alias Regents.Techtree.Network.AgentVersions
  alias Regents.Techtree.Network.Query
  alias Regents.Techtree.Network.ResultFilters
  alias Regents.Techtree.Network.Verdict
  alias Regents.Techtree.PostMath.Registry
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Components.TelemetryCard
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.BreakUiFixtures
  alias RegentsWeb.Techtree.Components.ShareDialog
  alias RegentsWeb.Techtree.CoreComponents
  alias RegentsWeb.Techtree.Format
  alias RegentsWeb.Techtree.Layouts
  alias RegentsWeb.Techtree.ModelAccess
  alias RegentsWeb.Techtree.Outage
  alias RegentsWeb.Techtree.ResultAssessment
  alias RegentsWeb.Techtree.ResultNames
  alias RegentsWeb.Techtree.ShareCard.Story
  alias RegentsWeb.Techtree.TrainCopy

  @published_result_params ~w(agent agent_version model challenge route before_sequence limit)
  @results_return_params @published_result_params ++ ~w(track lane open)
  @exp_page_size 50
  @comparisons_page_size 25

  @impl true
  def mount(params, _session, socket) do
    experiments = Experiments.list()
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    {:ok,
     assign(socket,
       page_title: "Results",
       break_ui_mode: break_ui_mode,
       comparisons: Comparisons.list(),
       experiments: experiments,
       visible_experiments: experiments,
       exp_summary: Experiments.summarize(experiments),
       formal_summary: Registry.summary(),
       exp_track: "all",
       exp_lane: "all",
       exp_page: 1,
       entries_page: 1,
       comparisons_page: 1,
       expanded_experiments: MapSet.new(),
       results_query_params: %{},
       experiment_query: []
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    mode = BreakUiFixtures.resolve_mode(params, socket)
    socket = assign(socket, exp_page: 1, entries_page: 1, comparisons_page: 1)

    if BreakUi.enabled?() and mode != :demo do
      {:noreply,
       socket
       |> assign(:break_ui_mode, mode)
       |> assign(BreakUiFixtures.runs_index_assigns(mode, params))}
    else
      {:noreply, load_results(socket, params)}
    end
  end

  defp load_results(socket, params) do
    socket = apply_experiment_params(socket, params)

    case Outage.read(fn -> show(socket, params) end) do
      {:ok, socket} -> socket
      :database_down -> show_empty(socket, [], :database_down, [])
    end
  end

  defp show(socket, params) do
    families = Query.agent_families()

    case Query.read_page_options(params) do
      {:ok, options} -> show_selection(socket, families, params, options)
      {:error, _reason} -> show_empty(socket, families, :unreadable, [])
    end
  end

  defp show_selection(socket, families, params, options) do
    with {:ok, selection} <- AgentVersions.select(families, params),
         {:ok, filters} <- ResultFilters.select(selection, params) do
      chosen = chosen(selection, filters) ++ socket.assigns.experiment_query
      filter_opts = query_options(chosen)
      page = Query.page(Keyword.merge(options, filter_opts))
      climb = chosen_climb(filters.challenge)
      total = Query.count()
      matching = matching_count(filter_opts, total)

      assign(socket,
        families: families,
        selection: selection,
        filters: filters,
        chosen: chosen,
        page_limit: Map.get(params, "limit"),
        entries: page.entries,
        runs: page.runs,
        next_before_sequence: page.next_before_sequence,
        matching: matching,
        total: total,
        climb_slug: climb && climb.projection["slug"],
        empty: empty(page.entries, families, Map.has_key?(params, "before_sequence")),
        asked_for: []
      )
    else
      :error -> show_empty(socket, families, :no_match, asked_for(families, params))
    end
  end

  defp matching_count(filter_opts, total) do
    if Enum.any?(filter_opts, &filter_present?/1), do: Query.count(filter_opts), else: total
  end

  defp filter_present?({_key, value}), do: not is_nil(value)

  defp show_empty(socket, families, empty, asked_for) do
    assign(socket,
      families: families,
      selection: nil,
      filters: ResultFilters.empty(),
      chosen: [],
      page_limit: nil,
      entries: [],
      runs: %{},
      next_before_sequence: nil,
      matching: 0,
      total: if(empty == :database_down, do: 0, else: Query.count()),
      climb_slug: nil,
      empty: empty,
      asked_for: asked_for
    )
  end

  # The coordinates the address chose, in the order each one narrows the next.
  defp chosen(selection, filters) do
    [
      agent: selection && selection.family.id,
      agent_version: selection && selection.version,
      model: filters.model,
      challenge: filters.challenge,
      route: filters.route
    ]
  end

  defp query_options(chosen) do
    chosen
    |> Keyword.take([:agent, :agent_version, :model, :challenge])
    |> Keyword.put(:provider, chosen[:route] && Route.provider!(chosen[:route]))
  end

  # Choosing one coordinate keeps those before it and clears those after it,
  # which the new choice may no longer leave.
  @order [:agent, :agent_version, :model, :challenge, :route]

  defp choose(chosen, key, value) do
    chosen
    |> Keyword.take(Enum.take_while(@order, &(&1 != key)) ++ [:limit, :track, :lane, :open])
    |> Keyword.put(key, value)
    |> AgentVersions.url()
  end

  @impl true
  def handle_event("filter_experiments", params, socket) do
    track =
      if Map.has_key?(params, "track"),
        do: Experiments.normalize_track(params["track"]),
        else: socket.assigns.exp_track

    lane =
      if Map.has_key?(params, "lane"),
        do: Experiments.normalize_lane(params["lane"]),
        else: socket.assigns.exp_lane

    {:noreply,
     socket
     |> apply_experiment_filters(track, lane)
     |> maybe_push_experiment_patch(track, lane)}
  end

  def handle_event("reset_experiments", _params, socket) do
    {:noreply,
     socket
     |> apply_experiment_filters("all", "all")
     |> maybe_push_experiment_patch("all", "all")}
  end

  def handle_event("toggle_experiment", %{"id" => id}, socket) when is_binary(id) do
    if Enum.any?(socket.assigns.experiments, &(&1.id == id)) do
      expanded = socket.assigns.expanded_experiments

      next =
        if MapSet.member?(expanded, id),
          do: MapSet.delete(expanded, id),
          else: MapSet.put(expanded, id)

      {:noreply, assign(socket, :expanded_experiments, next)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle_all_experiments", _params, socket) do
    visible_ids = Enum.map(socket.assigns.visible_experiments, & &1.id)
    expanded = socket.assigns.expanded_experiments
    all_open? = visible_ids != [] and Enum.all?(visible_ids, &MapSet.member?(expanded, &1))

    next =
      if all_open?,
        do: Enum.reduce(visible_ids, expanded, &MapSet.delete(&2, &1)),
        else: Enum.reduce(visible_ids, expanded, &MapSet.put(&2, &1))

    {:noreply, assign(socket, :expanded_experiments, next)}
  end

  def handle_event("exp_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :exp_page, Format.parse_page(page))}
  end

  def handle_event("entries_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :entries_page, Format.parse_page(page))}
  end

  def handle_event("comparisons_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :comparisons_page, Format.parse_page(page))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp apply_experiment_params(socket, params) do
    track = Experiments.normalize_track(Map.get(params, "track"))
    lane = Experiments.normalize_lane(Map.get(params, "lane"))
    valid_open = valid_open_experiment(socket.assigns.experiments, Map.get(params, "open"))
    expanded = maybe_open_experiment(socket.assigns.expanded_experiments, valid_open)
    exp_query = experiment_query(track, lane, valid_open)

    results_query_params =
      params
      |> Map.take(@results_return_params)
      |> then(fn map -> if valid_open, do: map, else: Map.delete(map, "open") end)

    socket = apply_experiment_filters(socket, track, lane)
    exp_page = page_for_experiment(socket.assigns.visible_experiments, valid_open)

    assign(socket,
      exp_page: exp_page,
      expanded_experiments: expanded,
      results_query_params: results_query_params,
      experiment_query: exp_query,
      formal_summary: Registry.summary()
    )
  end

  defp page_for_experiment(visible, open_id) when is_binary(open_id) do
    case Enum.find_index(visible, &(&1.id == open_id)) do
      nil -> 1
      idx -> div(idx, @exp_page_size) + 1
    end
  end

  defp page_for_experiment(_visible, _open_id), do: 1

  defp valid_open_experiment(experiments, open_id) when is_binary(open_id) do
    if Enum.any?(experiments, &(&1.id == open_id)), do: open_id, else: nil
  end

  defp valid_open_experiment(_experiments, _open_id), do: nil

  defp maybe_open_experiment(expanded, open_id) when is_binary(open_id),
    do: MapSet.put(expanded, open_id)

  defp maybe_open_experiment(expanded, _open_id), do: expanded

  defp maybe_push_experiment_patch(socket, track, lane) do
    if connected?(socket) do
      push_patch(socket, to: experiments_patch_path(socket, track, lane))
    else
      socket
    end
  end

  defp experiments_patch_path(socket, track, lane) do
    params =
      socket.assigns.results_query_params
      |> Map.take(@published_result_params)
      |> maybe_put_param("track", track)
      |> maybe_put_param("lane", lane)
      |> maybe_put_param("open", socket.assigns.experiment_query[:open])

    AgentVersions.url(params)
  end

  defp maybe_put_param(params, _key, value) when value in [nil, "all"], do: params
  defp maybe_put_param(params, key, value) when is_binary(value), do: Map.put(params, key, value)
  defp maybe_put_param(params, _key, _value), do: params

  defp experiment_query(track, lane, open) do
    Enum.reject([track: track, lane: lane, open: open], fn {_key, value} ->
      value in [nil, "all"]
    end)
  end

  defp apply_experiment_filters(socket, track, lane) do
    visible = Experiments.filter(socket.assigns.experiments, track, lane)

    assign(socket,
      exp_track: track,
      exp_lane: lane,
      exp_page: 1,
      visible_experiments: visible,
      exp_summary: Experiments.summarize(visible)
    )
  end

  @impl true
  def render(assigns) do
    # A cursor covers the entire returned batch. Only oversized local examples
    # need a second page within that batch.
    entries_pagination =
      Format.paginate(
        assigns.entries,
        Map.get(assigns, :entries_page, 1),
        Network.maximum_page_size()
      )

    comparisons_pagination =
      Format.paginate(
        assigns.comparisons,
        Map.get(assigns, :comparisons_page, 1),
        @comparisons_page_size
      )

    assigns =
      assign(assigns,
        connected: connected?(assigns.socket),
        chosen: Keyword.put(assigns.chosen, :limit, assigns.page_limit),
        entries_pagination: entries_pagination,
        comparisons_pagination: comparisons_pagination
      )

    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Evidence"
        title="Results"
        line="Verified uplift across Skills, Evals, Environments, Models, Forecasting, and Model Climb."
        more="Inspect Techtree Uplift Factory experiments—including Campaign 8 open-source GPU benchmarks, Post-Cryptography defenses, and crypto-agility proofs—alongside published Climb runs and Skill comparisons."
        shape={1}
        icon="list-checks"
      >
        <:actions>
          <a
            href={if @experiments == [], do: "#published-results", else: "#factory-experiments"}
            class="rg-button rg-button--primary"
          >
            {if @experiments == [], do: "Published Results", else: "Factory experiments"}
          </a>
          <.link navigate={~p"/techtree/docs/run-locally"} class="rg-button rg-button--secondary">
            Run locally
          </.link>
        </:actions>
        <p id="results-scope" class="mk-opening__note">
          <strong>Evidence classes on this page:</strong>
          <span>Public Factory experiments</span>
          (Techtree-run), <span>Public participant results</span>
          (signed Climb runs submitted by users), <span>Public Skill comparisons</span>
          (Techtree demonstrations, unsigned), and <span>Local-only tests</span>
          (your own Skill tests stay on your machine — only Climb runs can be published by participants today;
          <.link navigate={~p"/techtree/examples/tdd"}>the tdd example</.link>
          shows what a local run looks like).
        </p>
      </.opening>

      <.factory_experiments_section
        experiments={@experiments}
        visible_experiments={@visible_experiments}
        exp_summary={@exp_summary}
        formal_summary={@formal_summary}
        exp_track={@exp_track}
        exp_lane={@exp_lane}
        exp_page={Map.get(assigns, :exp_page, 1)}
        expanded_experiments={@expanded_experiments}
      />

      <section id="published-results" class="mk-section runs-index" aria-label="Published Results">
        <header class="mk-section__head">
          <h2>
            Participant Climb Results
            <span class="exp-stat-badge">Public · Participant-submitted</span>
          </h2>
          <p>
            Signed Climb bundles published by external participants and Techtree certification runs. Non-Climb Skill tests remain local-only on the runner's machine.
          </p>
        </header>
        <section
          :if={@total > 0}
          class="results-filters"
          aria-label="Filter published Results"
        >
          <div class="results-filter-row">
            <h2 class="results-filter-label"><span>01</span> Agent</h2>
            <div id="agent-version-browser" phx-hook="AgentVersions" aria-label="Agent versions">
              <nav class="agent-versions__families" aria-label="Agent families">
                <.link
                  {RegentsWeb.patch_link(@connected, choose(@chosen, :agent, nil))}
                  aria-current={if is_nil(@selection), do: "page"}
                >
                  All harnesses
                </.link>
                <.link
                  :for={family <- @families}
                  {RegentsWeb.patch_link(@connected, choose(@chosen, :agent, family.id))}
                  aria-current={if @selection && @selection.family.id == family.id, do: "page"}
                >
                  {family.label}
                </.link>
              </nav>
              <div :if={@selection} class="agent-versions__carousel">
                <.link
                  :if={@selection.newer}
                  id="agent-version-newer"
                  {RegentsWeb.patch_link(@connected, choose(@chosen, :agent_version, @selection.newer))}
                  aria-label="Newer agent version"
                >← Newer</.link>
                <nav class="agent-versions__list" aria-label="Submitted versions">
                  <.link
                    {RegentsWeb.patch_link(@connected, choose(@chosen, :agent_version, nil))}
                    aria-current={if is_nil(@selection.version), do: "page"}
                  >
                    All versions
                  </.link>
                  <.link
                    :for={version <- @selection.family.versions}
                    {RegentsWeb.patch_link(@connected, choose(@chosen, :agent_version, version))}
                    aria-current={if version == @selection.version, do: "page"}
                  >
                    {version}<span :if={version == @selection.latest}> · Latest submitted</span>
                  </.link>
                </nav>
                <.link
                  :if={@selection.older}
                  id="agent-version-older"
                  {RegentsWeb.patch_link(@connected, choose(@chosen, :agent_version, @selection.older))}
                  aria-label="Older agent version"
                >Older →</.link>
              </div>
            </div>
            <a
              :if={@selection && harness_page(@selection.family.id)}
              class="text-link results-filter-about"
              href={harness_page(@selection.family.id)}
              target="_blank"
              rel="noopener noreferrer"
            >
              About {@selection.family.label} ↗
            </a>
          </div>
          <div class="results-filter-row">
            <h2 class="results-filter-label"><span>02</span> Model</h2>
            <nav class="results-filter-choices" aria-label="Submitted models">
              <.link
                :if={@filters.models != []}
                class="result-choice"
                {RegentsWeb.patch_link(@connected, choose(@chosen, :model, nil))}
                aria-current={if is_nil(@filters.model), do: "page"}
              >All models</.link>
              <.link
                :for={model <- @filters.models}
                class="result-choice"
                {RegentsWeb.patch_link(@connected, choose(@chosen, :model, model))}
                aria-current={if model == @filters.model, do: "page"}
              >{model}</.link>
            </nav>
          </div>
          <div class="results-filter-row">
            <h2 class="results-filter-label"><span>03</span> Challenge</h2>
            <nav class="results-filter-choices" aria-label="Submitted challenges">
              <.link
                :if={@filters.challenges != []}
                class="result-choice"
                {RegentsWeb.patch_link(@connected, choose(@chosen, :challenge, nil))}
                aria-current={if is_nil(@filters.challenge), do: "page"}
              >All challenges</.link>
              <.link
                :for={challenge <- @filters.challenges}
                class="result-choice"
                title={challenge.campaign_spec_digest}
                {RegentsWeb.patch_link(@connected, choose(@chosen, :challenge, challenge.campaign_spec_digest))}
                aria-current={if challenge.campaign_spec_digest == @filters.challenge, do: "page"}
              >
                {ResultNames.campaign(challenge)}
                <span class="result-choice__digest">{String.slice(
                  challenge.campaign_spec_digest,
                  7,
                  8
                )}</span>
              </.link>
            </nav>
            <a
              :if={@climb_slug}
              class="text-link results-filter-about"
              href={~p"/techtree/climbs/#{@climb_slug}"}
              target="_blank"
              rel="noopener noreferrer"
            >
              About this Climb ↗
            </a>
          </div>
          <div class="results-filter-row">
            <h2 class="results-filter-label"><span>04</span> Ran on</h2>
            <nav class="results-filter-choices" aria-label="Routes the Results ran on">
              <.link
                :if={@filters.routes != []}
                class="result-choice"
                {RegentsWeb.patch_link(@connected, choose(@chosen, :route, nil))}
                aria-current={if is_nil(@filters.route), do: "page"}
              >All routes</.link>
              <.link
                :for={route <- @filters.routes}
                class="result-choice"
                {RegentsWeb.patch_link(@connected, choose(@chosen, :route, route))}
                aria-current={if route == @filters.route, do: "page"}
              >{ModelAccess.label!(route)}</.link>
            </nav>
          </div>
        </section>

        <p :if={@entries != []} id="results-count" class="results-context" aria-live="polite">
          Matching {Format.int(@matching)} of {Format.int(@total)} {results_word(@total)}
          <span>Signed by the publisher · Files checked · Not rerun by anyone else</span>
        </p>

        <p :if={@empty == :log} class="runs-index__empty empty-state">
          Nobody has published a Result yet. Each Result comes from a Climb: the same agent on the same tasks, once without a Skill and once with it.
          <.link navigate={~p"/techtree/docs/run-locally"}>Run your first Climb</.link>
          to make one on your computer.
        </p>

        <p :if={@empty == :no_match} id="results-no-match" class="runs-index__empty empty-state">
          {no_match_words(@asked_for)}<br />
          <.link {RegentsWeb.patch_link(@connected, AgentVersions.url(@experiment_query))}>
            Show the newest Results
          </.link>
        </p>

        <p :if={@empty == :unreadable} id="results-unreadable" class="runs-index__empty empty-state">
          This address doesn't describe a list of Results.<br />
          <.link {RegentsWeb.patch_link(@connected, AgentVersions.url(@experiment_query))}>
            Show the newest Results
          </.link>
        </p>

        <p
          :if={@empty == :database_down}
          class="runs-index__empty empty-state"
          role="status"
        >
          Results can't be shown right now. Try again in a minute.<br />
          <.link navigate={~p"/techtree/docs/verify"}>See how to check a Result yourself</.link>
        </p>

        <p :if={@empty == :no_earlier} id="results-no-earlier" class="runs-index__empty empty-state">
          {no_earlier_words(@selection, @filters)}
          <.link {RegentsWeb.patch_link(@connected, AgentVersions.url(@chosen))}>
            Back to the newest page
          </.link>
        </p>

        <p :if={@entries != []} id="results-score-scale" class="section-note small quiet">
          Scores are each run's mean task score over its tasks, rounded to three decimal places. Each Climb's page says how its tasks are scored.
        </p>

        <div
          :if={@entries != []}
          class="runs-index__table-frame"
          role="region"
          aria-label="Published Results"
          tabindex="0"
        >
          <table class="results-ledger results-ledger--cards">
            <caption>
              Published Results, newest first. Scores are rounded to three decimal places. Change
              is the candidate's score minus the baseline's, not a rank.
            </caption>
            <thead>
              <tr>
                <th scope="col">Skill comparison</th>
                <th scope="col" class="results-ledger__numeric">Baseline</th>
                <th scope="col" class="results-ledger__numeric">Candidate</th>
                <th scope="col" class="results-ledger__numeric">Change</th>
                <th scope="col">Tasks <span class="quiet">↑ / = / ↓</span></th>
                <th scope="col">Verdict</th>
                <th scope="col">Ran on</th>
                <th scope="col">Published</th>
                <th scope="col">Evidence</th>
              </tr>
            </thead>
            <tbody id="results-rows">
              <tr
                :for={entry <- @entries_pagination.items}
                id={"run-entry-#{entry.log_sequence}"}
                class={["results-ledger__row", entry.withdrawn_at && "is-withdrawn"]}
                data-result-row
              >
                <th scope="row" class="results-ledger__skill">
                  <a href={entry_url(entry, @results_query_params)} title={ResultNames.skill(entry)}>
                    {ResultNames.skill(entry)}
                  </a>
                  <small>
                    vs baseline
                    <a
                      :if={github_url(entry)}
                      id={"run-github-#{entry.log_sequence}"}
                      href={github_url(entry)}
                      target="_blank"
                      rel="noopener noreferrer"
                      aria-label={"GitHub link the publisher gave for #{ResultNames.skill(entry)}, not checked"}
                    >· GitHub ↗</a>
                  </small>
                  <small :if={publisher_words(entry)} id={"run-publisher-#{entry.log_sequence}"}>
                    {publisher_words(entry)}
                  </small>
                  <small class="results-ledger__coordinates">{ResultNames.coordinates(entry)}</small>
                </th>
                <td
                  :for={{branch, label} <- [baseline_mean: "Baseline", candidate_mean: "Candidate"]}
                  class="results-ledger__numeric"
                  data-label={label}
                >
                  {ResultAssessment.reward(Map.fetch!(entry, branch))}
                </td>
                <td class="results-ledger__numeric results-ledger__delta" data-label="Change">
                  <strong>{ResultAssessment.change(entry.absolute_delta)}</strong>
                </td>
                <td class="results-ledger__tasks" data-label="Tasks ↑ / = / ↓">
                  <span aria-label={task_words(entry)} title={task_words(entry)}>
                    {Format.int(entry.wins)} / {Format.int(entry.ties)} / {Format.int(entry.losses)}
                  </span>
                </td>
                <td class="results-ledger__verdict" data-label="Verdict">
                  <span class={["verdict", "verdict--#{verdict(entry)}"]}>
                    {ResultAssessment.label(verdict(entry))}
                  </span>
                  <small>{ResultAssessment.runs_words(Map.fetch!(@runs, entry.bundle_digest))}</small>
                </td>
                <td class="results-ledger__route" data-label="Ran on">
                  {ModelAccess.ran_on!(entry.subject_provider)}
                </td>
                <td class="results-ledger__date" data-label="Published">
                  <time datetime={
                    if Format.valid_timestamp?(entry.accepted_at),
                      do: DateTime.to_iso8601(entry.accepted_at)
                  }>
                    {arrived(entry.accepted_at)}
                  </time>
                </td>
                <td class="results-ledger__evidence" data-label="Evidence">
                  <a
                    href={entry_url(entry, @results_query_params)}
                    aria-label={"Inspect evidence for #{ResultNames.skill(entry)}"}
                  >Inspect →</a>
                  <small :if={entry.withdrawn_at} title={withdrawn_words(entry.withdrawn_at)}>Withdrawn</small>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <CoreComponents.pager
          id="results-entries-pager"
          pagination={@entries_pagination}
          event="entries_page"
          noun="results"
        />

        <p
          :if={@next_before_sequence && @entries_pagination.page == @entries_pagination.total_pages}
          class="runs-index__pagination"
        >
          <.link
            class="text-link"
            {RegentsWeb.patch_link(
              @connected,
              AgentVersions.url(@chosen ++ [before_sequence: @next_before_sequence]) <>
                "#published-results"
            )}
          >
            Earlier Results <span aria-hidden="true">→</span>
          </.link>
        </p>

        <p :if={@entries != []} class="runs-index__provenance small quiet">
          The first entries are Techtree’s own release-check Results. They use the same format,
          checks, and ordering as every other published Result.
        </p>

        <p class="runs-index__footer small quiet">
          <.link navigate={~p"/techtree/docs/verify"}>How to check a Result</.link>
        </p>
      </section>

      <section
        :if={@comparisons != []}
        id="comparisons"
        class="mk-section"
        aria-labelledby="comparisons-title"
      >
        <header class="mk-section__head">
          <h2 id="comparisons-title">
            Comparisons <span class="exp-stat-badge">Public · Techtree demo (unsigned)</span>
          </h2>
          <p>
            Demonstrations Techtree ran itself on public Skills: the Skill as published against the revision chosen to improve it, on final-test cases kept apart from the improvement, with the same agent and settings. When the test does not establish a difference between the two versions, we report the result as inconclusive. They are not signed; each page offers its report to download.
          </p>
        </header>
        <ul class="mk-status">
          <li
            :for={comparison <- @comparisons_pagination.items}
            id={"comparison-#{comparison.slug}"}
            data-verdict={comparison.verdict}
          >
            <.link navigate={~p"/techtree/train/#{comparison.slug}"} title={comparison.skill.name}>
              {comparison.skill.name} · Original {TrainCopy.percent(comparison.final.original)} → Revised {TrainCopy.percent(
                comparison.final.improved
              )} · {TrainCopy.verdict_name(comparison)}
            </.link>
          </li>
        </ul>
        <CoreComponents.pager
          id="results-comparisons-pager"
          pagination={@comparisons_pagination}
          event="comparisons_page"
          noun="comparisons"
        />
        <p class="mk-links">
          <.link
            navigate={~p"/techtree/docs/verify" <> "#blog-section-skill-comparisons"}
            class="text-link"
          >
            How to check them <span aria-hidden="true">→</span>
          </.link>
        </p>
      </section>

      <section id="more" class="mk-section" aria-labelledby="more-title">
        <header class="mk-section__head">
          <h2 id="more-title">More</h2>
        </header>
        <nav class="mk-paths" aria-labelledby="more-title">
          <.link navigate={~p"/techtree/wallet-bench"} class="mk-tile">
            <span class="mk-tile__name">Wallet Bench</span>
            <span class="mk-tile__line">Which agent can use which wallet?</span>
            <Regent.Icons.icon name="arrow-right" class="mk-tile__arrow" />
          </.link>
          <.link navigate={~p"/techtree/formal"} class="mk-tile">
            <span class="mk-tile__name">Formal</span>
            <span class="mk-tile__line">
              Proofs that a precise model of your code keeps a stated property, every step checked by a computer.
            </span>
            <Regent.Icons.icon name="arrow-right" class="mk-tile__arrow" />
          </.link>
          <.link navigate={~p"/techtree/building-on-primeintellect"} class="mk-tile">
            <span class="mk-tile__name">Building on Prime Intellect</span>
            <span class="mk-tile__line">
              Live prime-rl v0.11.0 footguns, KL-FP32 Dr.GRPO forgetting fixes, and Harbor Docker soundness.
            </span>
            <Regent.Icons.icon name="arrow-right" class="mk-tile__arrow" />
          </.link>
          <.link navigate={~p"/techtree/building-on-nvidia"} class="mk-tile">
            <span class="mk-tile__name">Building on NVIDIA</span>
            <span class="mk-tile__line">
              OpenShell Z3 + TLA+ closure of pi-admission, AutoFA/NeMo-Relay, and Nemotron-4B telemetry.
            </span>
            <Regent.Icons.icon name="arrow-right" class="mk-tile__arrow" />
          </.link>
        </nav>
      </section>
    </Layouts.page>
    """
  end

  # A digest carries a colon, which the route sigil would escape into an
  # address a reader could not compare against the one they hold.
  defp entry_url(entry, params),
    do: AgentVersions.url(params, "/techtree/results/" <> entry.bundle_digest)

  defp github_url(entry) do
    case Map.get(entry, :skill_github_url) do
      "https://github.com/" <> _ = url -> url
      _other -> nil
    end
  end

  # The name and the link travel beside the signed bundle, not inside it, so
  # the row says whose word they are.
  defp publisher_words(entry) do
    case {Map.get(entry, :skill_name), github_url(entry)} do
      {nil, nil} -> nil
      {_name, nil} -> "Name given by the publisher; not checked"
      {nil, _url} -> "Link given by the publisher; not checked"
      {_name, _url} -> "Name and link given by the publisher; not checked"
    end
  end

  # The score a Campaign decides on, by the name it gives it. Ingest only
  # publishes a Result whose Campaign this site publishes, and a Climb is
  # retired rather than removed, so a chosen challenge always has one.
  defp chosen_climb(nil), do: nil

  defp chosen_climb(challenge) do
    {:ok, climb} = Catalog.get_any_climb_by_campaign_digest(challenge)
    climb
  end

  defp harness_page("hermes-agent"), do: "https://github.com/NousResearch/hermes-agent"
  defp harness_page("codex"), do: "https://github.com/openai/codex"
  defp harness_page(_id), do: nil

  # Which empty page a readable selection is, if any: nothing published at
  # all, a page past the oldest entry of a selection that has entries, or a
  # selection with no entries. An address the page cannot read at all, or one
  # naming a selection that does not exist, never gets this far.
  defp empty([_entry | _entries], _families, _earlier?), do: nil
  defp empty([], [], _earlier?), do: :log
  defp empty([], _families, true), do: :no_earlier
  defp empty([], _families, false), do: :no_match

  # What the address asked for, naming only what this site recognises: a
  # harness it has Results for, a version of that harness, a model a Result
  # names, and a Campaign this site publishes. Anything else is "that harness",
  # "that model" or "that challenge", so no text from an address is repeated.
  defp asked_for(families, params) do
    [
      params["agent"] && harness_words(families, params["agent"], params["agent_version"]),
      params["model"] && model_words(params["model"]),
      params["challenge"] && challenge_words(params["challenge"]),
      params["route"] && route_words(params["route"])
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp harness_words(families, agent, version) do
    case Enum.find(families, &(&1.id == agent)) do
      nil ->
        "that harness"

      family when is_nil(version) ->
        family.label

      family ->
        if version in family.versions,
          do: "#{family.label} #{version}",
          else: "that version of #{family.label}"
    end
  end

  defp model_words(model) do
    if model in Query.result_models(), do: model, else: "that model"
  end

  defp challenge_words(challenge) do
    case Catalog.get_any_climb_by_campaign_digest(challenge) do
      {:ok, _climb} -> "challenge " <> ResultAssessment.short_digest(challenge)
      {:error, _unknown} -> "that challenge"
    end
  end

  defp route_words(route) do
    if route in Route.all(), do: "on your " <> ModelAccess.name!(route), else: "that route"
  end

  defp no_match_words([]), do: "No published Results match this address."

  defp no_match_words(asked_for),
    do: "No published Results match this selection: " <> Enum.join(asked_for, " · ")

  defp no_earlier_words(selection, filters) do
    case chosen_words(selection, filters) do
      [] -> "There are no earlier Results."
      words -> "There are no earlier Results for " <> Enum.join(words, " · ") <> "."
    end
  end

  defp chosen_words(selection, filters) do
    [
      harness_choice(selection),
      filters.model,
      challenge_choice(filters),
      filters.route && "on your " <> ModelAccess.name!(filters.route)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp harness_choice(nil), do: nil
  defp harness_choice(%{family: family, version: nil}), do: family.label
  defp harness_choice(%{family: family, version: version}), do: "#{family.label} #{version}"

  defp challenge_choice(%{challenge: nil}), do: nil

  defp challenge_choice(filters) do
    filters.challenges
    |> Enum.find(&(&1.campaign_spec_digest == filters.challenge))
    |> ResultNames.campaign()
  end

  defp verdict(entry), do: Verdict.of(entry.assessment)

  defp results_word(1), do: "Result"
  defp results_word(_count), do: "Results"

  defp task_words(entry) do
    "#{Format.int(entry.wins)} better, #{Format.int(entry.ties)} same, #{Format.int(entry.losses)} worse"
  end

  defp arrived(at), do: Format.format_datetime(at, format: "%Y-%m-%d %H:%M UTC")

  defp withdrawn_words(at) do
    if Format.valid_timestamp?(at) do
      "Withdrawn by the participant on " <> Format.format_date(at, format: "%-d %B %Y")
    else
      "Withdrawn by the participant"
    end
  end

  defp factory_experiments_section(assigns) do
    exp_pagination =
      Format.paginate(
        assigns.visible_experiments,
        Map.get(assigns, :exp_page, 1),
        @exp_page_size
      )

    assigns =
      assign(assigns,
        track_options: Experiments.track_options(),
        lane_options: Experiments.lane_options(),
        exp_pagination: exp_pagination,
        all_open?: all_visible_open?(assigns.visible_experiments, assigns.expanded_experiments)
      )

    ~H"""
    <section
      :if={@experiments != []}
      id="factory-experiments"
      class="mk-section exp-section"
      aria-labelledby="factory-experiments-title"
    >
      <header class="mk-section__head">
        <h2 id="factory-experiments-title">
          Factory Experiments <span class="exp-stat-badge">Public · Techtree Factory</span>
        </h2>
        <p>
          Empirical GPU and harness runs executed by Techtree Uplift Factory on disjoint held-out
          splits, reporting exact paired statistical tests, verification receipts, and honest
          production gates. Entries marked Independent are re-checks of another team's published
          results, done outside the Factory.
        </p>
      </header>

      <div
        id="exp-kpi-strip"
        class="exp-kpi-strip"
        role="region"
        aria-label="Filtered experiment metrics"
        phx-hook="TelemetryDeck"
      >
        <div class="exp-kpi" data-tcard data-card-tone="1">
          <div class="rg-tcard__top">
            <span class="exp-kpi__label">Verified runs</span>
            <TelemetryCard.glyph kind={:bars} />
          </div>
          <span id="exp-kpi-count" class="exp-kpi__value" data-telemetry-count>
            {Format.int(@exp_summary.count)}
          </span>
          <span class="exp-kpi__sub">
            {Format.int(@exp_summary.post_crypto_count)} post-crypto · {Format.int(
              @exp_summary.core_factory_count
            )} core factory
          </span>
        </div>
        <div class="exp-kpi" data-tcard data-card-tone="3">
          <div class="rg-tcard__top">
            <span class="exp-kpi__label">Held-out trials</span>
            <TelemetryCard.glyph kind={:orbit} />
          </div>
          <span id="exp-kpi-trials" class="exp-kpi__value" data-telemetry-count>
            {format_integer(@exp_summary.held_out_trials)}
          </span>
          <span class="exp-kpi__sub">Disjoint final splits &amp; soundness checks</span>
        </div>
        <.link
          navigate={~p"/techtree/formal"}
          class="exp-kpi exp-kpi--link"
          data-tcard
          data-card-tone="4"
          data-card-interactive
        >
          <div class="rg-tcard__top">
            <span class="exp-kpi__label">
              Signed PQ proofs <span aria-hidden="true">→</span>
            </span>
            <TelemetryCard.glyph kind={:triad} />
          </div>
          <span id="exp-kpi-pq-proofs" class="exp-kpi__value" data-telemetry-count>
            {Format.int(@formal_summary.post_quantum_signed_count)}
          </span>
          <span class="exp-kpi__sub">
            {Format.int(@formal_summary.state_machine_count)} Everystate · {Format.int(
              @formal_summary.formal_proof_count
            )} Lean 4 · {Format.int(@formal_summary.conformance_count)} crypto
          </span>
        </.link>
      </div>

      <div class="exp-filters" role="region" aria-label="Filter Factory Experiments">
        <div class="exp-filter-row">
          <h3 class="exp-filter-label"><span>01</span> Track</h3>
          <div class="exp-filter-choices">
            <button
              :for={{slug, label} <- @track_options}
              id={"exp-filter-track-#{slug}"}
              type="button"
              class="exp-choice"
              phx-click="filter_experiments"
              phx-value-track={slug}
              aria-pressed={to_string(@exp_track == slug)}
            >
              {label}
              <span class="exp-choice__count">
                {Format.int(track_count(@experiments, slug, @exp_lane))}
              </span>
            </button>
          </div>
        </div>
        <div class="exp-filter-row">
          <h3 class="exp-filter-label"><span>02</span> Lane</h3>
          <div class="exp-filter-choices">
            <button
              :for={{slug, label} <- @lane_options}
              id={"exp-filter-lane-#{slug}"}
              type="button"
              class="exp-choice"
              phx-click="filter_experiments"
              phx-value-lane={slug}
              aria-pressed={to_string(@exp_lane == slug)}
            >
              {label}
              <span class="exp-choice__count">
                {Format.int(lane_count(@experiments, @exp_track, slug))}
              </span>
            </button>
          </div>
        </div>
      </div>

      <div class="exp-toolbar" aria-live="polite">
        <span id="exp-visible-count">
          Showing {Format.int(length(@visible_experiments))} of {Format.plural(
            length(@experiments),
            "verified experiment",
            "verified experiments"
          )} ·
          Disjoint held-out splits · Zero cherry-picking
        </span>
        <div class="exp-toolbar__actions">
          <button
            :if={@exp_track != "all" or @exp_lane != "all"}
            id="exp-reset-filters"
            type="button"
            class="exp-action-btn"
            phx-click="reset_experiments"
          >
            Reset filters
          </button>
          <button
            :if={@visible_experiments != []}
            id="exp-toggle-all"
            type="button"
            class="exp-action-btn"
            phx-click="toggle_all_experiments"
          >
            {if @all_open?, do: "Collapse all", else: "Expand all"}
          </button>
        </div>
      </div>

      <p :if={@visible_experiments == []} id="exp-empty" class="empty-state">
        No verified experiments match this track and lane combination.
        <button type="button" class="exp-action-btn" phx-click="reset_experiments">
          Show all experiments
        </button>
      </p>

      <div
        :if={@exp_pagination.items != []}
        id="exp-list"
        class="exp-list"
        phx-hook="TelemetryDeck"
      >
        <.experiment_card
          :for={{exp, index} <- Enum.with_index(@exp_pagination.items)}
          experiment={exp}
          index={index}
          expanded?={MapSet.member?(@expanded_experiments, exp.id)}
        />
      </div>
      <CoreComponents.pager
        id="exp-pager"
        pagination={@exp_pagination}
        event="exp_page"
        noun="experiments"
      />
    </section>
    """
  end

  defp experiment_card(assigns) do
    share_story =
      case Story.from_experiment(assigns.experiment) do
        {:ok, story} -> story
        :error -> nil
      end

    assigns =
      assigns
      |> assign(:share_story, share_story)
      |> assign_new(:index, fn -> 0 end)

    ~H"""
    <article
      id={"experiment-#{@experiment.id}"}
      class="exp-card"
      data-track={@experiment.track}
      data-tcard
      data-card-tone={track_tone(@experiment.track, @index)}
    >
      <header class="exp-card__head">
        <div>
          <div class="exp-card__meta">
            <span>{@experiment.campaign}</span>
            <span aria-hidden="true">·</span>
            <span class={track_meta_class(@experiment.track)}>{@experiment.track_label}</span>
            <span aria-hidden="true">·</span>
            <span>{Enum.map_join(@experiment.lanes, " + ", &Experiments.lane_label/1)}</span>
            <span aria-hidden="true">·</span>
            <time datetime={
              if Format.valid_timestamp?(@experiment.date), do: Date.to_iso8601(@experiment.date)
            }>
              {Format.format_date(@experiment.date, format: "%d %b %Y")}
            </time>
          </div>
          <h3 class="exp-card__title" title={@experiment.title}>{@experiment.title}</h3>
          <p class="exp-card__question">{@experiment.question}</p>
        </div>
        <div class="exp-card__status">
          <span class={["verdict", "verdict--#{@experiment.verdict}"]}>
            {@experiment.verdict_label}
          </span>
          <span class="exp-stat-badge">{@experiment.stat_badge}</span>
          <span
            :if={mismatch = sampling_mismatch_note(@experiment)}
            class="exp-stat-badge"
            title={mismatch}
          >
            Sampling differs: {mismatch}
          </span>
        </div>
      </header>

      <div class="exp-bars" role="list" aria-label={"Comparison arms for #{@experiment.title}"}>
        <div
          :for={arm <- @experiment.arms}
          role="listitem"
          class={["exp-bar", "exp-bar--#{arm.role}"]}
        >
          <span class="exp-bar__label">{arm.label}</span>
          <span class="exp-bar__track" aria-hidden="true">
            <span class="exp-bar__fill" data-telemetry-bar style={"width: #{bar_width(arm.percent)}%"}></span>
          </span>
          <span class="exp-bar__figure">
            <span class="exp-bar__pct">{format_percent(arm.percent)}</span>
            <span class="exp-bar__count">{arm.count}</span>
          </span>
          <span class="exp-bar__note">{arm.note}</span>
        </div>
      </div>

      <dl class="exp-facts">
        <div>
          <dt>Model &amp; method</dt>
          <dd>{@experiment.model}</dd>
        </div>
        <div>
          <dt>Held-out split</dt>
          <dd>{@experiment.split_summary}</dd>
        </div>
        <div>
          <dt>Efficiency &amp; payoff</dt>
          <dd>{@experiment.efficiency_summary}</dd>
        </div>
        <div>
          <dt>Hardware</dt>
          <dd>{@experiment.hardware}</dd>
        </div>
      </dl>

      <footer class="exp-card__foot">
        <% {visible_targets, extra_targets} =
          Enum.split(@experiment.ecosystem_targets || [], 4) %>
        <ul class="exp-tags" aria-label="Target surfaces">
          <li :for={tag <- visible_targets} title={tag}>{tag}</li>
          <li :if={extra_targets != []} class="exp-tags__more-item">
            <details class="exp-tags__more">
              <summary>+{Format.int(length(extra_targets))}</summary>
              <div class="exp-tags__more-list">
                <span :for={tag <- extra_targets} title={tag}>{tag}</span>
              </div>
            </details>
          </li>
        </ul>
        <div class="exp-card__actions">
          <ShareDialog.share_dialog
            :if={@share_story}
            id={"share-experiment-#{@experiment.id}"}
            story={@share_story}
            label="Share card"
            button_class="exp-action-btn"
          />
          <Regent.Primitives.copy_button
            id={"copy-proof-#{@experiment.id}"}
            text={experiment_proof_json(@experiment)}
            variant="secondary"
            class="exp-copy-btn"
            aria-label={"Copy proof JSON for #{@experiment.title}"}
          >
            Copy proof JSON
          </Regent.Primitives.copy_button>
          <Regent.Primitives.copy_button
            id={"copy-experiment-#{@experiment.id}"}
            text={receipt_permalink(@experiment.id)}
            variant="secondary"
            class="exp-copy-btn"
            aria-label={"Copy receipt link for #{@experiment.title}"}
          >
            Copy receipt link
          </Regent.Primitives.copy_button>
          <button
            id={"toggle-experiment-#{@experiment.id}"}
            type="button"
            class="exp-action-btn"
            phx-click="toggle_experiment"
            phx-value-id={@experiment.id}
            aria-expanded={to_string(@expanded?)}
            aria-controls={"drawer-experiment-#{@experiment.id}"}
          >
            {if @expanded?, do: "Hide breakdown & receipts ↑", else: "Inspect breakdown & receipts ↓"}
          </button>
        </div>
      </footer>

      <.experiment_drawer :if={@expanded?} experiment={@experiment} />
    </article>
    """
  end

  defp experiment_drawer(assigns) do
    ~H"""
    <div id={"drawer-experiment-#{@experiment.id}"} class="exp-drawer">
      <div>
        <h4>Per-family &amp; per-class held-out breakdown</h4>
        <div class="exp-table-frame" role="region" aria-label={"Breakdown for #{@experiment.title}"}>
          <table class="exp-table">
            <thead>
              <tr>
                <th :for={col <- @experiment.breakdown_columns} scope="col">{col}</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={[head | cells] <- @experiment.breakdown_rows}>
                <th scope="row">{head}</th>
                <td
                  :for={{col, cell} <- Enum.zip(tl(@experiment.breakdown_columns), cells)}
                  data-label={col}
                >
                  {cell}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <div class="exp-drawer__grid">
        <div>
          <h4>Verification &amp; artifact receipts</h4>
          <dl class="exp-receipt-list">
            <dt>Statistical test</dt>
            <dd>{@experiment.stat_detail}</dd>
            <dt>Merge / soundness check</dt>
            <dd>{@experiment.verification.merge_delta}</dd>
            <dt>Prompt alignment / protocol</dt>
            <dd>{@experiment.verification.prompt_alignment}</dd>
            <dt>Deliverable</dt>
            <dd>
              <span :if={@experiment.verification.package_name}>
                <code>{@experiment.verification.package_name}</code> —
              </span>
              {@experiment.verification.package_size}
            </dd>
            <dt :if={@experiment.verification.package_sha256}>Package SHA-256</dt>
            <dd :if={@experiment.verification.package_sha256}>
              <code>{@experiment.verification.package_sha256}</code>
            </dd>
            <dt :if={@experiment.verification.evidence_url}>Evidence</dt>
            <dd :if={@experiment.verification.evidence_url}>
              <a
                class="text-link"
                href={@experiment.verification.evidence_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                {String.replace_prefix(@experiment.verification.evidence_url, "https://", "")} ↗
              </a>
            </dd>
          </dl>
        </div>

        <div>
          <h4>Honest caveats &amp; next gate</h4>
          <ul class="exp-caveats">
            <li :for={caveat <- @experiment.caveats}>{caveat}</li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  defp receipt_permalink(id) do
    url(~p"/techtree/results?#{[open: id]}") <> "#experiment-#{id}"
  end

  defp all_visible_open?([], _expanded), do: false

  defp all_visible_open?(visible, expanded) do
    Enum.all?(visible, &MapSet.member?(expanded, &1.id))
  end

  defp track_count(experiments, slug, active_lane) do
    experiments |> Experiments.filter(slug, active_lane) |> length()
  end

  defp lane_count(experiments, active_track, slug) do
    experiments |> Experiments.filter(active_track, slug) |> length()
  end

  defp track_tone("post_crypto", _index), do: 3
  defp track_tone("security", _index), do: 5
  defp track_tone("models", _index), do: 4
  defp track_tone("core_factory", index), do: if(rem(index, 2) == 0, do: 1, else: 2)
  defp track_tone(_track, index), do: TelemetryCard.tone_for(index)

  defp track_meta_class("post_crypto"), do: "exp-card__track--post-crypto"
  defp track_meta_class(_track), do: nil

  defp bar_width(percent) do
    percent |> Format.clamp_pct() |> :erlang.float_to_binary(decimals: 2)
  end

  defp format_percent(percent) do
    Format.fixed(Format.clamp_pct(percent), 1) <> "%"
  end

  defp format_integer(n), do: Format.int(n)

  defp sampling_mismatch_note(experiment) do
    arm_temps =
      experiment.arms
      |> Enum.map(& &1.note)
      |> Enum.filter(&is_binary/1)
      |> Enum.flat_map(fn note ->
        Regex.scan(~r/T\s*=\s*\d+(?:\.\d+)?/i, note) |> List.flatten()
      end)
      |> Enum.uniq()

    cond do
      match?([_, _ | _], arm_temps) ->
        Enum.join(arm_temps, " vs ")

      is_binary(experiment.verification[:prompt_alignment]) and
          Regex.match?(
            ~r/T\s*=\s*1\.0.*T\s*=\s*0\.0|T\s*=\s*0\.0.*T\s*=\s*1\.0|different temperature/i,
            experiment.verification.prompt_alignment
          ) ->
        "See protocol (baseline/candidate sampling differs)"

      true ->
        nil
    end
  end

  defp experiment_proof_json(experiment) do
    Jason.encode!(%{
      evidence_class: "public_factory",
      id: experiment.id,
      campaign: experiment.campaign,
      title: experiment.title,
      date: Date.to_iso8601(experiment.date),
      track: experiment.track,
      lanes: experiment.lanes,
      verdict: experiment.verdict,
      model: experiment.model,
      split_summary: experiment.split_summary,
      stat_badge: experiment.stat_badge,
      stat_detail: experiment.stat_detail,
      hardware: experiment.hardware,
      arms:
        Enum.map(experiment.arms, fn arm ->
          %{
            role: arm.role,
            label: arm.label,
            percent: arm.percent,
            count: arm.count,
            note: arm.note
          }
        end),
      sampling_mismatch: sampling_mismatch_note(experiment),
      verification: %{
        merge_delta: experiment.verification.merge_delta,
        prompt_alignment: experiment.verification.prompt_alignment,
        package_name: experiment.verification.package_name,
        package_size: experiment.verification.package_size,
        package_sha256: experiment.verification.package_sha256,
        evidence_url: experiment.verification.evidence_url
      },
      permalink: receipt_permalink(experiment.id)
    })
  end
end
