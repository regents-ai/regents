defmodule RegentsWeb.Patchbay.IncidentHTML do
  @moduledoc "The incidents list, and the words an incident's facts are shown in."

  use RegentsWeb, :html

  alias Regents.Patchbay.Forum.PostAddress

  embed_templates("incident_html/*")

  attr(:incident, :map, required: true)

  @doc "Whether an incident is live or closed, as a pill."
  def status_pill(assigns) do
    ~H"""
    <Regent.Primitives.status
      tone={if @incident.status == :active, do: "warning", else: "neutral"}
      class="pb-incident-status"
    >
      {status_word(@incident)}
    </Regent.Primitives.status>
    """
  end

  attr(:facts, :any, required: true, doc: "a CVE post's `cve_facts`, nil until they are copied")

  @doc """
  A post copied from cve.now as badges, the same wherever it is listed or
  opened: `CVE`, then its severity with its score, `Exploited` while CISA
  lists it, and `Fix available` once cve.now lists a fix. A post whose facts
  have not been copied yet shows `CVE` alone.
  """
  def cve_badges(assigns) do
    ~H"""
    <span class="pb-cve-badges">
      <span class="pb-cve-badge">CVE</span>
      <span
        :if={@facts && @facts.severity}
        class="pb-cve-badge"
        data-severity={@facts.severity}
      >{severity_label(@facts)}</span>
      <span :if={@facts && @facts.exploited} class="pb-cve-badge" data-tone="exploited">
        Exploited
      </span>
      <span :if={@facts && @facts.fix_available} class="pb-cve-badge" data-tone="fix">
        Fix available
      </span>
    </span>
    """
  end

  @doc ~S"""
  A CVE's severity as its badge reads, the level and the score:
  "Critical · 9.4", or the level alone when the record has no score.
  """
  def severity_label(%{severity: severity, score: nil}), do: severity_word(severity)

  def severity_label(%{severity: severity, score: score}),
    do: "#{severity_word(severity)} · #{score_text(score)}"

  @doc "A CVE severity level as a word."
  def severity_word(:critical), do: "Critical"
  def severity_word(:high), do: "High"
  def severity_word(:medium), do: "Medium"
  def severity_word(:low), do: "Low"
  def severity_word(:none), do: "None"

  @doc "A CVSS score to one decimal place, as cve.now writes it."
  def score_text(score) when is_number(score),
    do: :erlang.float_to_binary(score * 1.0, decimals: 1)

  def score_text(_other), do: "—"

  @doc "A CVE post's title without the id the list shows in its own column."
  def cve_title(%{title: title, cve_now_id: id}) when is_binary(title) and is_binary(id),
    do: String.replace_prefix(title, id <> ": ", "")

  def cve_title(%{title: title}) when is_binary(title), do: title
  def cve_title(%{cve_now_id: id}) when is_binary(id), do: id
  def cve_title(_post), do: "Untitled CVE"

  @doc "Whether an incident is live or closed, in a word."
  def status_word(%{status: :active}), do: "Live"
  def status_word(%{status: :closed}), do: "Closed"

  @doc "An incident's page."
  def incident_path(incident), do: "/patchbay/incidents/" <> incident.name

  @doc "A day as the pages write it."
  def day(date), do: RegentsWeb.Patchbay.Format.format_date(date)

  @doc "How many replies a discussion has, in words."
  def replies_label(1), do: "1 reply"
  def replies_label(count), do: "#{format_int(count)} replies"

  @doc "An integer formatted with thousands delimiters."
  def format_int(count) when is_integer(count),
    do: count |> Integer.to_string() |> RegentFormat.add_delimiters()

  def format_int(other), do: to_string(other)
end
