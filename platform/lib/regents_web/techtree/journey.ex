defmodule RegentsWeb.Techtree.Journey do
  @moduledoc """
  Techtree's landing page: the scroll journey after the hero and the demo that closes it.

  The journey's picture is one test bench, built up chapter by chapter from a published
  comparison: a tile per case, the agent with the Skill slotted in as a cartridge, the
  scorer's gate with a pip per repeat, and the two gauges. Every figure on it is the
  comparison's own, in the site's words (`RegentsWeb.Techtree.TrainCopy`).
  `assets/js/techtree/journey.ts` plays it; `assets/css/marketing/techtree_journey.css`
  lays out each chapter's still.
  """

  use Phoenix.Component

  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Components.Journey
  alias RegentsWeb.Techtree.TrainCopy

  # Tiles per row in the bench's tray.
  @columns 12

  @doc """
  The records the journey and its demo draw, read once when the page opens: the
  published comparisons whose verdict is Improved, newest first. The journey tells its
  story with the newest; every comparison stays on Results.
  """
  def reading do
    [told | _] = comparisons = Enum.filter(Comparisons.list(), &(&1.verdict == :improved))
    %{comparisons: comparisons, told: told}
  end

  attr :reading, :map, required: true
  attr :id, :string, default: "process"
  attr :title, :string, default: "Process"
  attr :lede, :string, default: "Every project runs in the same six steps."

  @doc "The Process section: six chapters beside the bench."
  def story(assigns) do
    ~H"""
    <Journey.story
      id={@id}
      hook="TechtreeJourney"
      title={@title}
      lede={@lede}
      class="ttj-palette ttj-journey"
    >
      <:chapter index="01" title="Intake">
        <p>You bring real examples of the work, and the failures you already know about.</p>
      </:chapter>
      <:chapter index="02" title="Success">
        <p>
          We agree what better means, how it is scored and the budget cap, before anything runs.
        </p>
      </:chapter>
      <:chapter index="03" title="Baseline">
        <p>
          We measure what you run today, several times over, and set the cases for the final test aside.
        </p>
      </:chapter>
      <:chapter index="04" title="Improve">
        <p>
          We make one change, to a Skill, an eval, an environment or a model, within the limits agreed up front.
        </p>
        <div class="ttj-services">
          <a :for={{name, href} <- services()} class="go" href={href}>
            {name} <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="05" title="Final test">
        <p>We test the revision on held-out cases using the same setup as the baseline.</p>
      </:chapter>
      <:chapter index="06" title="Handover">
        <p>
          You keep the result, a report of what changed and what it costs to run, and one command that reruns the test.
        </p>
      </:chapter>
      <:stage>
        <Journey.gpu_stage id={"#{@id}-field"} scene="techtree" />
        <.bench comparison={@reading.told} />
      </:stage>
    </Journey.story>
    """
  end

  defp services do
    [
      {"Skills", "/techtree/services/skills"},
      {"Evals", "/techtree/services/evals"},
      {"Environments", "/techtree/services/environments"},
      {"Models", "/techtree/services/models"}
    ]
  end

  attr :comparison, :map, required: true

  # The bench as it stands after Intake. The stylesheet draws each later chapter's
  # still from it, and the story plays from it.
  defp bench(assigns) do
    %{comparison: comparison} = assigns
    groups = groups(comparison)

    assigns =
      assign(assigns,
        groups: groups,
        tiles: tiles(comparison, groups),
        rows: rows(Enum.sum_by(groups, & &1.count)),
        grouped_rows: Enum.sum_by(groups, & &1.rows),
        choices: choices(comparison)
      )

    ~H"""
    <RegentsWeb.Techtree.Components.Landscape.landscape />
    <div class="ttj">
      <div class="ttj-progress" aria-hidden="true">
        <span :for={i <- 1..6} style={"--filled: var(--s#{i}, 1)"}><i></i></span>
      </div>
      <svg class="ttj-wires ttj-wires--wide" viewBox="0 0 768 576" aria-hidden="true">
        <Journey.wire name="feed" d="M258 223 C 286 223, 296 223, 324 223" comet />
        <Journey.wire name="judge" d="M398 223 C 430 223, 452 223, 486 223" comet />
        <Journey.wire name="original" d="M570 223 C 592 223, 586 179, 606 179" comet />
        <Journey.wire name="revised" d="M570 223 C 592 223, 586 259, 606 259" comet />
      </svg>
      <svg class="ttj-wires ttj-wires--narrow" viewBox="0 0 360 340" aria-hidden="true">
        <Journey.wire name="feed" d="M159 121 C 178 121, 172 64, 192 64" comet />
        <Journey.wire name="judge" d="M216 88 L 216 100" comet />
        <Journey.wire name="original" d="M216 180 L 216 190" comet />
        <Journey.wire name="revised" d="M216 180 C 216 186, 306 184, 306 190" comet />
      </svg>

      <%!-- First, so the tray and the cartridge it gathers are drawn over it. --%>
      <div class="ttj-pack">
        <Journey.lit />
        <span class="ttj-label">Handover</span>
        <span class="ttj-sheet">
          <span class="ttj-sheet__line"></span>
          <span class="ttj-sheet__line"></span>
          <span class="ttj-sheet__line"></span>
          <span class="ttj-label">Report</span>
          <svg class="ttj-seal" aria-hidden="true"><use href="#mark-crown" /></svg>
        </span>
      </div>

      <p class="ttj-tray-head">
        <span class="ttj-label">Cases</span>
        <span class="ttj-tally" data-count>{@rows.count}</span>
      </p>
      <div
        class="ttj-tray"
        style={"--rows: #{@rows.rows}; --grouped-rows: #{@grouped_rows}; --groups: #{length(@groups)}"}
      >
        <p
          :for={group <- @groups}
          class="ttj-group"
          data-group={group.name}
          style={"--g: #{group.g}; --before: #{group.before}"}
        >
          <span class="ttj-label">{group.label}</span>
          <span class="ttj-tally">{group.count}</span>
        </p>
        <span
          :for={tile <- @tiles}
          class="ttj-tile"
          data-group={tile.group}
          data-change={tile.change}
          style={"--x: #{tile.x}; --y: #{tile.y}; --gx: #{tile.gx}; --gy: #{tile.gy}; --g: #{tile.g}"}
        >
          <span class="ttj-tile__flash"></span>
          <span :if={tile.change} class="ttj-tile__mark"></span>
        </span>
        <span
          class="ttj-cover"
          style={"--g: #{length(@groups) - 1}; --before: #{List.last(@groups).before}; --held: #{List.last(@groups).rows}"}
        >
          <span class="ttj-label">Held back</span>
        </span>
      </div>

      <Journey.cube class="ttj-cube" />
      <span class="ttj-cartridge ttj-cartridge--original">
        <span class="ttj-cartridge__label">{@comparison.skill.name}</span>
      </span>
      <span class="ttj-cartridge ttj-cartridge--revised">
        <Journey.lit />
        <span class="ttj-cartridge__label">{@comparison.skill.name}</span>
      </span>
      <p class="ttj-agent">{@comparison.agent.name}</p>

      <div class="ttj-gate">
        <Journey.lit />
        <span class="ttj-pips">
          <span :for={_repeat <- 1..@comparison.repeats} class="ttj-pip">
            <span class="ttj-pip__on"></span>
          </span>
        </span>
      </div>
      <p class="ttj-gate-name">{@comparison.scorer.name}</p>

      <div class="ttj-gauge ttj-gauge--original">
        <span class="ttj-label">Original</span>
        <span class="ttj-gauge__figures">
          <span class="ttj-gauge__figure ttj-gauge__figure--start">
            <strong>{TrainCopy.percent(@comparison.start.original)}</strong>
            <span>{TrainCopy.count(@comparison.start.original)}</span>
          </span>
          <span class="ttj-gauge__figure ttj-gauge__figure--final">
            <strong>{TrainCopy.percent(@comparison.final.original)}</strong>
            <span>{TrainCopy.count(@comparison.final.original)}</span>
          </span>
        </span>
        <span class="ttj-meter">
          <span
            class="ttj-meter__fill"
            style={"--start: #{share(@comparison.start.original)}; --final: #{share(@comparison.final.original)}"}
          ></span>
        </span>
      </div>
      <div class="ttj-gauge ttj-gauge--revised">
        <span class="ttj-label">Revised</span>
        <span class="ttj-gauge__figures">
          <span class="ttj-gauge__figure ttj-gauge__figure--final">
            <strong>{TrainCopy.percent(@comparison.final.improved)}</strong>
            <span>{TrainCopy.count(@comparison.final.improved)}</span>
          </span>
        </span>
        <span class="ttj-meter">
          <span class="ttj-meter__fill" style={"--final: #{share(@comparison.final.improved)}"}></span>
        </span>
      </div>
      <p class="ttj-verdict"><Journey.lit />{TrainCopy.verdict_name(@comparison)}</p>

      <div class="ttj-bars">
        <span class="ttj-label">Choosing</span>
        <span
          :for={{name, side, chosen?} <- @choices}
          class="ttj-bar"
          data-chosen={chosen?}
          style={"--share: #{share(side)}"}
        >
          <span class="ttj-bar__track">
            <span class="ttj-bar__fill"><Journey.lit :if={chosen?} /></span>
          </span>
          <span class="ttj-bar__name">{name}</span>
          <span class="ttj-bar__figure">{TrainCopy.percent(side)}</span>
        </span>
      </div>

      <span class="ttj-key"><Regent.Icons.icon name="rotate-ccw" class="icon" />Rerun</span>
    </div>
    """
  end

  # The comparison's cases, split as they were before anything ran, each group with the
  # rows of tiles before it and its own.
  defp groups(%{split: split}) do
    [{:working, "Working"}, {:choosing, "Choosing"}, {:final, "Final test"}]
    |> Enum.with_index()
    |> Enum.map_reduce(0, fn {{name, label}, g}, before ->
      count = Map.fetch!(split, name)

      group = %{
        name: name,
        label: label,
        count: count,
        g: g,
        before: before,
        rows: rows(count).rows
      }

      {group, before + group.rows}
    end)
    |> elem(0)
  end

  # One tile per case: its place in the whole tray, and its place in its group. A
  # final-test tile carries its case's change.
  defp tiles(%{cases: cases}, groups) do
    changes = %{final: Enum.map(cases, & &1.change)}

    groups
    |> Enum.flat_map(fn group ->
      changes
      |> Map.get(group.name, List.duplicate(nil, group.count))
      |> Enum.with_index(fn change, k ->
        %{
          group: group.name,
          g: group.g,
          change: change,
          gx: rem(k, @columns),
          gy: group.before + div(k, @columns)
        }
      end)
    end)
    |> Enum.with_index(fn tile, i ->
      Map.merge(tile, %{x: rem(i, @columns), y: div(i, @columns)})
    end)
  end

  defp rows(count), do: %{count: count, rows: div(count + @columns - 1, @columns)}

  # The three versions tried on the choosing cases, and which was chosen.
  defp choices(%{choosing: choosing, selected: selected}) do
    [
      {"Original", choosing.original, false},
      {"Rewrite", choosing.rewrite, selected == :rewrite},
      {"Revision", choosing.revision, selected == :revision}
    ]
  end

  # A share of attempts solved, for the stylesheet to scale a bar by.
  defp share(%{solved: solved, attempts: attempts}),
    do: :erlang.float_to_binary(solved / attempts, decimals: 4)
end
