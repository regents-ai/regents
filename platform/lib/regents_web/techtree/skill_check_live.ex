defmodule RegentsWeb.Techtree.SkillCheckLive do
  @moduledoc """
  One Techtree Skill Check result at `/techtree/skill-check`: the same tasks run
  by the same agent without the Skill and with it.

  With no address the page shows the bundled example. With `?src=` it shows the
  result file kept at that address on GitHub (`Regents.Techtree.SkillCheck.open/1`),
  read once the page has connected, so the page never waits on GitHub to draw.
  A failed import shows a reason and no score. Only the default page
  displays the example.

  Every name and sentence on the page comes from the result file and is shown as
  plain text. The page shows no money. The same address answers Markdown
  (`markdown/1`) from the same reading (`reading/1`).
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]
  import RegentsWeb.Techtree.CoreComponents, only: [definition_list: 1]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Techtree.SkillCheck
  alias Regents.Techtree.SkillCheck.Result
  alias RegentsWeb.Techtree.Format
  alias RegentsWeb.Techtree.Layouts
  alias RegentsWeb.Techtree.ResultAssessment

  @check_url "https://github.com/regents-ai/regents/tree/main/techtree/skill-check"
  @intro "A preliminary check inspects files. It runs no Climb. Open a Forge comparison to see measured scores."
  @not_opened "Could not open the link. Use the raw HTTPS address of a GitHub file or gist."
  @not_a_result "Could not read this comparison. Open the original comparison.json saved by Forge."
  @held_out_note "Kept back while the Skill was revised. This part decides."
  @study_note "Open while the Skill was revised."
  @unchecked_note "Shown as the file states it. Techtree has not checked it."

  @type reading :: %{result: Result.t(), source: String.t()} | {:error, String.t()}

  @impl true
  def mount(params, _session, socket) do
    src = address(params)

    {:ok,
     socket
     |> assign(page_title: "Skill Check", check_url: @check_url, intro: @intro, src: src)
     |> read(src)}
  end

  # The page takes no presses; one sent by hand changes nothing.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp read(socket, nil), do: assign(socket, :reading, AsyncResult.ok(reading(nil)))

  defp read(socket, src),
    do: assign_async(socket, :reading, fn -> {:ok, %{reading: reading(src)}} end)

  @doc "Only an absent address requests the example."
  @spec address(map()) :: String.t() | nil
  def address(%{"src" => src}) when is_binary(src), do: src
  def address(%{"src" => _invalid}), do: ""
  def address(_params), do: nil

  @doc "Read the example or a linked comparison, with a reason on failure."
  @spec reading(String.t() | nil) :: reading()
  def reading(nil), do: %{result: SkillCheck.example(), source: "Example"}

  def reading(src) do
    case SkillCheck.open(src) do
      {:ok, result, host} -> %{result: result, source: host}
      {:error, :not_opened} -> {:error, @not_opened}
      {:error, :not_a_result} -> {:error, @not_a_result}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Result"
        title="Skill Check"
        line={@intro}
        shape={1}
        icon="clipboard-check"
        book_call={false}
      >
        <:actions>
          <a
            id="skill-check-get"
            href={@check_url}
            class="rg-button rg-button--secondary"
            target="_blank"
            rel="noopener noreferrer"
          >
            Get the check
          </a>
        </:actions>
      </.opening>

      <div class="mk-section">
        <form
          id="skill-check-form"
          class="skill-check-form"
          action={~p"/techtree/skill-check"}
          method="get"
        >
          <Regent.Primitives.field :let={f} id="skill-check-src" label="Address">
            <input
              id={f.id}
              name="src"
              type="url"
              value={@src}
              maxlength="2048"
              placeholder="https://raw.githubusercontent.com/…"
              autocomplete="off"
              spellcheck="false"
              aria-describedby={f.described_by}
              aria-invalid={f.aria_invalid}
              required
            />
            <:hint>Raw GitHub or gist link to comparison.json.</:hint>
          </Regent.Primitives.field>
          <Regent.Primitives.button id="skill-check-open" type="submit">Open</Regent.Primitives.button>
        </form>
      </div>

      <Regent.Primitives.waiting
        id="skill-check-result"
        state={waiting_state(@reading)}
        class="mk-section skill-check"
      >
        <%= case @reading.result do %>
          <% {:error, message} -> %>
            <Regent.Primitives.notice id="skill-check-notice" tone="warning">
              {message}
            </Regent.Primitives.notice>
            <a href={~p"/techtree/skill-check"} class="text-link">View example</a>
          <% %{result: result, source: source} -> %>
            <.result result={result} source={source} />
        <% end %>
      </Regent.Primitives.waiting>
    </Layouts.page>
    """
  end

  attr :result, :map, required: true
  attr :source, :string, required: true

  defp result(assigns) do
    assigns = assign(assigns, :sides, sides(assigns.result))

    ~H"""
    <section
      id="skill-check-verdict"
      class={["assessment", "assessment--#{verdict_class(@result.verdict)}"]}
      aria-labelledby="skill-check-name"
    >
      <p class="eyebrow">{@source} · {date(@result.created_at)}</p>
      <h2 id="skill-check-name">{@result.skill.name}</h2>
      <p><.verdict verdict={@result.verdict} /></p>
      <p class="assessment__reason">{@result.summary}</p>
      <p id="skill-check-unchecked" class="section-note">{unchecked_note()}</p>
    </section>

    <section id="skill-check-scores" class="mk-section">
      <h2>Scores</h2>
      <.part_scores sides={@sides} part={overall(@result)} />
      <p class="assessment__means">{attempts(@result.repetitions)}</p>
    </section>

    <section id="skill-check-held-out" class="mk-section">
      <h2>Held-out</h2>
      <p class="section-note">{held_out_note()}</p>
      <p><.verdict verdict={@result.held_out.verdict} /></p>
      <.part_scores sides={@sides} part={@result.held_out} />
    </section>

    <section id="skill-check-study" class="mk-section">
      <h2>Study</h2>
      <p class="section-note">{study_note()}</p>
      <p><.verdict verdict={@result.study.verdict} /></p>
      <.part_scores sides={@sides} part={@result.study} />
    </section>

    <section id="skill-check-tasks" class="mk-section">
      <h2>Tasks</h2>
      <div
        id="skill-check-task-table"
        class="tasks skill-check__tasks"
        role="region"
        aria-label="Task results, scroll sideways for all scores"
        tabindex="0"
      >
        <p class="tasks__row tasks__head" aria-hidden="true">
          <span>Task</span>
          <span>Part</span>
          <span class="tasks__number">Attempt</span>
          <span class="tasks__number">{@sides.baseline_head}</span>
          <span class="tasks__number">{@sides.candidate_head}</span>
          <span>Result</span>
        </p>
        <p :if={@result.tasks == []} class="empty-state tasks__empty">No tasks in this result.</p>
        <ol :if={@result.tasks != []} id="skill-check-task-list">
          <li :for={task <- @result.tasks} class="tasks__row">
            <span class="tasks__task"><strong>{task.task_id}</strong></span>
            <span><span class="offscreen">Part </span>{part_label(task.part)}</span>
            <span class="tasks__number">
              <span class="offscreen">Attempt </span>{task.attempt}
            </span>
            <span class="tasks__number">
              <span class="offscreen">{@sides.baseline} </span>{side_score(task.baseline)}
            </span>
            <span class="tasks__number">
              <span class="offscreen">{@sides.candidate} </span>{side_score(task.candidate)}
            </span>
            <span>
              <Regent.Primitives.status tone={pair_tone(task.result)} class="badge">
                {pair_label(task.result)}
              </Regent.Primitives.status>
            </span>
          </li>
        </ol>
      </div>
    </section>

    <section id="skill-check-effort" class="mk-section">
      <h2>Effort</h2>
      <.definition_list>
        <:fact :for={{term, value} <- effort()} term={term}>
          {pair(@sides, value.(@result.baseline), value.(@result.candidate))}
        </:fact>
      </.definition_list>
    </section>

    <section id="skill-check-limits" class="mk-section">
      <h2>Limits</h2>
      <div class="skill-check__limits">
        <div :for={{id, title, lines} <- limits(@result)} id={"skill-check-#{id}"}>
          <h3>{title}</h3>
          <ul :if={lines != []} class="needs">
            <li :for={line <- lines}>{line}</li>
          </ul>
          <p :if={lines == []} class="quiet">None</p>
        </div>
      </div>
    </section>

    <section id="skill-check-records" class="mk-section">
      <h2>Records</h2>
      <p>
        <Regent.Primitives.status tone={setup_tone(@result.controlled)} class="badge">
          {setup_label(@result.controlled)}
        </Regent.Primitives.status>
      </p>
      <.definition_list>
        <:fact :for={{id, term, value} <- records(@result)} term={term}>
          <span :if={value} class="skill-check__record">
            <code title={value}>{short_id(value)}</code>
            <Regent.Primitives.copy_icon
              id={"skill-check-copy-#{id}"}
              text={value}
              label={"Copy #{term}"}
            />
          </span>
          <span :if={is_nil(value)}>None</span>
        </:fact>
      </.definition_list>
    </section>
    """
  end

  attr :sides, :map, required: true
  attr :part, :map, required: true

  defp part_scores(assigns) do
    ~H"""
    <p class="assessment__outcome">
      <strong>{change(@part.mean_delta)}</strong> · {tally(@part.counts)}
    </p>
    <p class="assessment__means">
      {pair(@sides, score(@part.baseline_mean_reward), score(@part.candidate_mean_reward))}
    </p>
    <p class="assessment__means">{graded(@part.counts)}</p>
    """
  end

  attr :verdict, :atom, required: true

  defp verdict(assigns) do
    ~H"""
    <Regent.Primitives.status tone={verdict_tone(@verdict)} class="badge">
      {verdict_label(@verdict)}
    </Regent.Primitives.status>
    """
  end

  @doc "The reading as Markdown, the page's words in the page's order."
  @spec markdown(reading()) :: String.t()
  def markdown({:error, message}), do: "# Skill Check\n\n#{@intro}\n\n#{message}\n"

  def markdown(%{result: result, source: source}) do
    sides = Map.new(sides(result), fn {side, words} -> {side, inline(words)} end)

    """
    # Skill Check

    #{@intro}

    Source: #{source}. #{unchecked_note()}

    - Skill: #{inline(result.skill.name)}
    - Verdict: #{verdict_label(result.verdict)}
    - Date: #{date(result.created_at)}
    - Summary: #{inline(result.summary)}

    ## Scores

    #{part_markdown(sides, overall(result))}
    - #{attempts(result.repetitions)}

    ## Held-out

    #{held_out_note()}

    - Verdict: #{verdict_label(result.held_out.verdict)}
    #{part_markdown(sides, result.held_out)}

    ## Study

    #{study_note()}

    - Verdict: #{verdict_label(result.study.verdict)}
    #{part_markdown(sides, result.study)}

    ## Tasks

    #{tasks_markdown(sides, result.tasks)}

    ## Effort

    #{effort_markdown(sides, result)}

    ## Limits
    #{limits_markdown(result)}
    ## Records

    - Setup: #{setup_label(result.controlled)}
    #{records_markdown(result)}
    """
  end

  defp part_markdown(sides, part) do
    """
    - Change: #{change(part.mean_delta)}
    - #{sides.baseline}: #{score(part.baseline_mean_reward)}
    - #{sides.candidate}: #{score(part.candidate_mean_reward)}
    - Tasks: #{tally(part.counts)}
    - #{graded(part.counts)}\
    """
  end

  defp tasks_markdown(_sides, []), do: "No tasks in this result."

  defp tasks_markdown(sides, tasks) do
    Enum.map_join(tasks, "\n", fn task ->
      "- #{inline(task.task_id)} (#{part_label(task.part)}, attempt #{task.attempt}): " <>
        "#{sides.baseline} #{side_score(task.baseline)}, " <>
        "#{sides.candidate} #{side_score(task.candidate)}. #{pair_label(task.result)}."
    end)
  end

  defp effort_markdown(sides, result) do
    Enum.map_join(effort(), "\n", fn {term, value} ->
      "- #{term}: #{pair(sides, value.(result.baseline), value.(result.candidate))}"
    end)
  end

  defp limits_markdown(result) do
    Enum.map_join(limits(result), "", fn {_id, title, lines} ->
      "\n### #{title}\n\n#{lines_markdown(lines)}\n"
    end)
  end

  defp lines_markdown([]), do: "None"
  defp lines_markdown(lines), do: Enum.map_join(lines, "\n", &"- #{inline(&1)}")

  defp records_markdown(result) do
    Enum.map_join(records(result), "\n", fn
      {_id, term, nil} -> "- #{term}: None"
      {_id, term, value} -> "- #{term}: #{inline(value)}"
    end)
  end

  # Text from the file stays on its own line in Markdown, so it can never start
  # a heading or a list item of its own.
  defp inline(text), do: String.replace(text, ~r/\s+/u, " ")

  defp held_out_note, do: @held_out_note
  defp study_note, do: @study_note
  defp unchecked_note, do: @unchecked_note

  defp waiting_state(%AsyncResult{ok?: true}), do: :ready
  defp waiting_state(%AsyncResult{failed: nil}), do: :loading
  defp waiting_state(%AsyncResult{}), do: :error

  defp sides(%{baseline_skill: nil}),
    do: %{
      baseline: "Without the Skill",
      candidate: "With the Skill",
      baseline_head: "Without",
      candidate_head: "With"
    }

  defp sides(%{baseline_skill: baseline, skill: skill}),
    do: %{
      baseline: "With #{baseline.name}",
      candidate: "With #{skill.name}",
      baseline_head: "Baseline",
      candidate_head: "Candidate"
    }

  defp overall(result),
    do: %{
      mean_delta: result.mean_delta,
      baseline_mean_reward: result.baseline.mean_reward,
      candidate_mean_reward: result.candidate.mean_reward,
      counts: result.counts
    }

  defp effort,
    do: [
      {"Time", &Format.duration_elapsed(&1.agent_seconds)},
      {"Model calls", &Format.int(&1.api_calls)},
      {"Tokens", &Format.int(&1.total_tokens)}
    ]

  defp limits(result),
    do: [
      {"unproven", "Unproven", result.not_established},
      {"regressions", "Regressions", Enum.map(result.regressions, &regression_line/1)},
      {"differences", "Differences", result.violations}
    ]

  defp records(%{records: records} = result),
    do: [
      {"skill", "Skill", result.skill.digest},
      {"baseline-skill", "Baseline Skill", baseline_digest(result.baseline_skill)},
      {"task-set", "Task set", records.collection_id},
      {"set-fingerprint", "Set fingerprint", records.collection_digest},
      {"task-list", "Task list", records.membership_digest},
      {"comparison", "Comparison", records.comparison_id},
      {"baseline-run", "Baseline run", records.baseline_run_id},
      {"candidate-run", "Candidate run", records.candidate_run_id},
      {"baseline-setup", "Baseline setup", records.baseline_setup},
      {"candidate-setup", "Candidate setup", records.candidate_setup}
    ]

  defp baseline_digest(nil), do: nil
  defp baseline_digest(%{digest: digest}), do: digest

  defp pair(sides, baseline, candidate),
    do: "#{sides.baseline} #{baseline} · #{sides.candidate} #{candidate}"

  defp tally(counts),
    do:
      "#{Format.int(counts.wins)} better, #{Format.int(counts.ties)} same, " <>
        "#{Format.int(counts.losses)} worse, #{Format.int(counts.unresolved)} unresolved"

  defp graded(counts),
    do: "Graded: #{Format.int(counts.graded)} of #{Format.int(counts.planned)}"

  defp attempts(1), do: "Attempts: 1 per task"
  defp attempts(repetitions), do: "Attempts: #{Format.int(repetitions)} per task"

  defp regression_line(%{task_id: task_id, attempts_lost: lost, attempts_won: []}),
    do: "#{task_id}: lost #{attempt_words(lost)}"

  defp regression_line(%{task_id: task_id, attempts_lost: lost, attempts_won: won}),
    do: "#{task_id}: lost #{attempt_words(lost)}, won #{attempt_words(won)}"

  defp attempt_words([attempt]), do: "attempt #{attempt}"

  defp attempt_words(attempts) do
    {first, [last]} = Enum.split(attempts, -1)
    "attempts #{Enum.join(first, ", ")} and #{last}"
  end

  defp score(nil), do: "—"
  defp score(reward), do: ResultAssessment.reward(reward)

  defp change(nil), do: "—"
  defp change(delta), do: ResultAssessment.change(delta)

  defp side_score(%{reward: nil, outcome: outcome}), do: outcome_label(outcome)
  defp side_score(%{reward: reward}), do: score(reward)

  defp outcome_label(:agent_timed_out), do: "Timed out"
  defp outcome_label(:agent_failed), do: "Failed"
  defp outcome_label(:outputs_rejected), do: "Rejected"
  defp outcome_label(:verifier_timed_out), do: "Check timed out"
  defp outcome_label(:no_verdict), do: "Ungraded"
  defp outcome_label(:graded), do: "—"
  defp outcome_label(nil), do: "—"

  defp part_label(:held_out), do: "Held-out"
  defp part_label(:study), do: "Study"
  defp part_label(nil), do: "—"

  defp verdict_label(:mixed), do: "Mixed"
  defp verdict_label(:inconclusive), do: "Inconclusive"
  defp verdict_label(verdict), do: ResultAssessment.label(verdict)

  defp verdict_tone(:improved), do: "success"
  defp verdict_tone(:regressed), do: "error"
  defp verdict_tone(:no_difference), do: "neutral"
  defp verdict_tone(:mixed), do: "warning"
  defp verdict_tone(:inconclusive), do: "warning"

  defp verdict_class(:inconclusive), do: "not_enough_evidence"
  defp verdict_class(verdict), do: Atom.to_string(verdict)

  defp pair_label(:win), do: "Better"
  defp pair_label(:loss), do: "Worse"
  defp pair_label(:tie), do: "Same"
  defp pair_label(:unresolved), do: "Unresolved"

  defp pair_tone(:win), do: "success"
  defp pair_tone(:loss), do: "error"
  defp pair_tone(:tie), do: "neutral"
  defp pair_tone(:unresolved), do: "warning"

  defp setup_label(true), do: "Same apart from the Skill"
  defp setup_label(false), do: "Differs beyond the Skill"

  defp setup_tone(true), do: "success"
  defp setup_tone(false), do: "warning"

  defp date(created_at), do: Format.format_date(created_at, allow_future?: true)

  # A long id keeps its prefix and the first and last four characters after it.
  defp short_id(id) do
    {prefix, tail} =
      case Regex.run(~r/\A(.*[:_])([^:_]*)\z/su, id) do
        [_id, prefix, tail] -> {prefix, tail}
        nil -> {"", id}
      end

    if String.length(tail) > 12,
      do: prefix <> String.slice(tail, 0, 4) <> "…" <> String.slice(tail, -4, 4),
      else: id
  end
end
