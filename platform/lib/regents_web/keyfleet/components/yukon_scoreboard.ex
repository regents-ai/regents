defmodule RegentsWeb.Keyfleet.Components.YukonScoreboard do
  @moduledoc """
  Fleet-scoped Yukon benchmark scoreboard widget pairing live public
  `eigenlabs/mlxfast-inkling2-mini` (`mlx.fast`) frontier standings with this
  fleet's ActiveGraph `dead_end` and `finding` counts.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.TelemetryCard

  attr :id, :string, required: true
  attr :board, :map, required: true
  attr :fleet_counts, :map, default: nil
  attr :fleet_id, :string, default: nil
  attr :compact, :boolean, default: false

  def panel(assigns) do
    leaders =
      assigns.board
      |> Map.get(:leaders, [])
      |> Enum.take(if(assigns.compact, do: 3, else: 5))

    assigns =
      assign(assigns,
        leaders: leaders,
        frontier_bars: frontier_bars(assigns.board)
      )

    ~H"""
    <section
      id={@id}
      class={if(@compact, do: "fleet-panel", else: "kf-influencer__quote")}
      data-card-tone="2"
      phx-hook="TelemetryDeck"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="kf-activate__step-head">
        <h3 id={"#{@id}-title"}>Yukon Scoreboard · {@board.label}</h3>
        <div class="rg-tcard__top">
          <span class="kf-activate__badge" data-telemetry-count>
            {frontier_badge(@board)}
          </span>
          <TelemetryCard.glyph kind={:triad} />
        </div>
      </div>

      <TelemetryCard.bar_track
        :if={@frontier_bars}
        rows={@frontier_bars}
        label={"Yukon frontier speedup for #{@board.label}"}
      />

      <p class="kf-activate__note">
        <code>{@board.benchmark}</code>
        · baseline {format_x(@board.baseline_score)} · promotion floor +{@board.min_bips} bps
        <span :if={@board.status == :live}>
          · {@board.promoted_count} promoted / {@board.total_submissions} total submissions
        </span>
      </p>

      <div :if={@fleet_counts} id={"#{@id}-fleet-counts"} class="kf-activate__actions">
        <span class="kf-activate__badge">Dead ends: {@fleet_counts.dead_ends}</span>
        <span class="kf-activate__badge">Findings: {@fleet_counts.findings}</span>
        <span class="kf-activate__badge">Tasks: {@fleet_counts.tasks}</span>
        <span class="kf-activate__badge">Goals: {@fleet_counts.goals}</span>
      </div>

      <p :if={is_nil(@fleet_counts)} class="kf-activate__note">
        Join this fleet with a Key (or sign in to a Personal Fleet) to pair live frontier scores
        with this fleet's ActiveGraph <code>dead_end</code> and <code>finding</code> counts.
      </p>

      <div :if={@leaders != []} class="kf-influencer__table-wrap">
        <table id={"#{@id}-table"} class="kf-influencer__table">
          <thead>
            <tr>
              <th scope="col">#</th>
              <th scope="col">Solver</th>
              <th scope="col">Score</th>
              <th :if={!@compact} scope="col">Decode</th>
              <th :if={!@compact} scope="col">Prefill</th>
              <th :if={!@compact} scope="col">Model / Harness</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @leaders}>
              <td>#{row.rank}</td>
              <td><bdi>{row.solver}</bdi></td>
              <td>{format_x(row.score)}</td>
              <td :if={!@compact}>{format_x(row.decode_speedup)}</td>
              <td :if={!@compact}>{format_x(row.prefill_speedup)}</td>
              <td :if={!@compact}>{model_harness(row)}</td>
            </tr>
          </tbody>
        </table>
      </div>

      <p :if={@leaders == [] and @board.status == :unavailable} class="kf-activate__note">
        Live Yukon leaderboard temporarily unreachable — check
        <a href="https://www.yukon.org/mlxfast" rel="noopener noreferrer">yukon.org/mlxfast</a>
        or run <code>regents yukon status</code>
        locally.
      </p>

      <div class="kf-activate__actions">
        <a
          href="https://www.yukon.org/mlxfast"
          rel="noopener noreferrer"
          class="rg-button rg-button--quiet"
        >
          <span class="rg-button__label">Open yukon.org/mlxfast</span>
        </a>
        <a href="/docs/keyfleet/yukon" class="rg-button rg-button--quiet">
          <span class="rg-button__label">Anti-Basin Playbook</span>
        </a>
        <a href="/keyfleet/skills/yukon/SKILL.md" class="rg-button rg-button--quiet">
          <span class="rg-button__label">regents-yukon SKILL.md</span>
        </a>
      </div>
    </section>
    """
  end

  defp frontier_bars(%{status: :live, frontier_score: score, baseline_score: base})
       when is_number(score) and is_number(base) and score > 0 and base > 0 do
    ceiling = max(score, base) * 1.0

    [
      %{
        label: "Baseline",
        value: format_x(base),
        pct: Float.round(base / ceiling * 100, 1),
        highlight?: false
      },
      %{
        label: "Frontier",
        value: format_x(score),
        pct: Float.round(score / ceiling * 100, 1),
        highlight?: true
      }
    ]
  end

  defp frontier_bars(_board), do: nil

  defp frontier_badge(%{status: :live, frontier_score: score, frontier_gain_bps: bps})
       when is_number(score) and is_integer(bps) do
    "Frontier #{format_x(score)} (+#{bps} bps)"
  end

  defp frontier_badge(%{status: :live, frontier_score: score}) when is_number(score) do
    "Frontier #{format_x(score)}"
  end

  defp frontier_badge(%{status: :unavailable}), do: "Frontier offline"
  defp frontier_badge(_board), do: "Live on connect"

  defp format_x(n) when is_number(n), do: :erlang.float_to_binary(n * 1.0, decimals: 4) <> "x"
  defp format_x(_other), do: "—"

  defp model_harness(%{model: m, harness: h}) do
    case Enum.filter([m, h], &(is_binary(&1) and &1 != "")) do
      [] -> "—"
      parts -> Enum.join(parts, " / ")
    end
  end
end
