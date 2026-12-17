defmodule RegentsWeb.Techtree.TrainLive.Case do
  @moduledoc "One demonstration question with the agent's original and revised results."

  use RegentsWeb, :live_view

  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.Layouts
  alias RegentsWeb.Techtree.TrainCopy, as: Copy

  @impl true
  def mount(params, _session, socket) do
    item = fetch!(params)
    {:ok, assign(socket, Map.put(item, :page_title, "#{item.id} · #{item.report.skill.name}"))}
  end

  defp fetch!(%{"slug" => slug, "case_id" => id}) do
    case Comparisons.fetch_case(slug, id) do
      {:ok, item} -> item
      :error -> raise RegentsWeb.NotFoundError, "no comparison case has that name"
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide>
      <div class="train train-case">
        <p class="back-link">
          <.link navigate={~p"/techtree/train/#{@report.slug}" <> "#case-#{@id}"}>
            ← {@report.skill.name} results
          </.link>
        </p>
        <header class="page-heading">
          <p class="eyebrow">{@report.agent.name} · {Copy.date(@report.date)}</p>
          <h1>{String.capitalize(String.replace(@id, "-", " "))}</h1>
        </header>
        <div class="train-case__body">
          <section class="train-lead" aria-labelledby="question">
            <h2 id="question">Question</h2>
            <pre class="train-case__question">{@question}</pre>
          </section>
          <section class="train-lead" aria-labelledby="responses">
            <h2 id="responses">Agent responses</h2>
            <div class="train-case__answer">
              <h3>Expected answer</h3>
              <code>{@expected}</code>
            </div>
            <p class="train-note">
              {note(@sides)}
            </p>
            <div :for={side <- @sides} class="train-case__side">
              <h3>{side.label} <span>{Copy.solved(side.solved, @report.repeats)} passed</span></h3>
              <ul :if={side.replies != []}>
                <li :for={reply <- side.replies} data-passed={to_string(reply.passed)}>
                  <strong>{verdict(reply)}</strong>
                  <code :if={reply.text != ""}>{reply.text}</code>
                  <em :if={reply.text == ""}>No answer returned</em>
                </li>
              </ul>
              <p :if={side.replies == []}>{@report.repeats - side.solved} failed</p>
            </div>
          </section>
        </div>
      </div>
    </Layouts.page>
    """
  end

  defp verdict(%{passed: true}), do: "Pass"
  defp verdict(%{passed: false}), do: "Fail"

  defp note([%{replies: []} | _]),
    do:
      "This run saved counts only. Each passing reply matched the expected answer exactly. The text of failed replies is unavailable."

  defp note(_sides), do: "Only an exact match passes."

  defp markdown_reply(reply) do
    text = if reply.text == "", do: "No answer returned", else: "`#{reply.text}`"
    "- #{verdict(reply)} · #{text}"
  end

  @doc "The same case for clients requesting Markdown."
  def markdown(params) do
    %{id: id, report: report, question: question, expected: expected, sides: sides} =
      fetch!(params)

    results =
      Enum.map_join(sides, "\n\n", fn side ->
        replies = Enum.map_join(side.replies, "\n", &markdown_reply/1)

        "### #{side.label} · #{Copy.solved(side.solved, report.repeats)} passed\n\n#{replies}"
      end)

    """
    # #{id}

    [#{report.skill.name} results](#{url(~p"/techtree/train/#{report.slug}")}#case-#{id}) · #{report.agent.name} · #{Copy.date(report.date)}

    ## Question

    #{question}

    ## Agent responses

    Expected answer · `#{expected}`

    #{note(sides)}

    #{results}
    """
  end
end
