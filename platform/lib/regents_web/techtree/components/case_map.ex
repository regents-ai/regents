defmodule RegentsWeb.Techtree.Components.CaseMap do
  @moduledoc "Explore the public cases in a Train comparison without moving them as scores change."

  use RegentsWeb, :live_component

  alias Regents.Techtree.Train.CaseMap
  alias RegentsWeb.Components.SemanticGrid
  alias RegentsWeb.Techtree.TrainCopy, as: Copy

  @impl true
  def update(%{comparison: report, id: id}, socket) do
    socket =
      socket
      |> assign(id: id, repeats: report.repeats)
      |> assign_new(:layout, fn -> CaseMap.load(report) end)
      |> assign_new(:selected, fn -> nil end)
      |> assign_new(:filter, fn -> "all" end)
      |> assign_new(:query, fn -> "" end)
      |> assign_new(:index, fn %{layout: layout} -> layout && layout.current end)

    {:ok, socket}
  end

  @impl true
  def handle_event("select", %{"id" => id}, socket), do: {:noreply, assign(socket, :selected, id)}
  def handle_event("search", %{"query" => q}, socket), do: {:noreply, assign(socket, :query, q)}

  def handle_event("filter", %{"id" => id}, socket) do
    {:noreply, assign(socket, filter: id, selected: nil)}
  end

  def handle_event("report", %{"id" => id} = params, socket) do
    index = Enum.find_index(socket.assigns.layout.dates, &(Date.to_iso8601(&1) == id))
    {:noreply, assign(socket, index: index || socket.assigns.index, selected: params["selected"])}
  end

  def handle_event("reset", _, socket) do
    {:noreply, assign(socket, query: "", filter: "all", selected: nil)}
  end

  defp filters([_, _]), do: [{"all", "All"}, {"both", "Worse in both"}, {"reversed", "Reversed"}]

  defp filters(_),
    do: [{"all", "All"}, {"better", "Better"}, {"worse", "Worse"}, {"same", "Same"}]

  defp matches?(_, "all"), do: true
  defp matches?(item, "both"), do: item.both
  defp matches?(item, "reversed"), do: item.reversed
  defp matches?(item, filter), do: to_string(item.score.change) == filter

  defp view(assigns) do
    query = assigns.query |> String.trim() |> String.downcase() |> String.replace(~r/\s+/, "-")

    items =
      for item <- assigns.layout.items do
        score = Enum.at(item.results, assigns.index)

        label =
          "#{item.id}. Original #{score.original} of #{assigns.repeats}, revised #{score.improved} of #{assigns.repeats}."

        Map.merge(item, %{score: score, label: label, delta: score.improved - score.original})
      end

    filters =
      for {id, label} <- filters(assigns.layout.dates),
          do: {id, label, Enum.count(items, &matches?(&1, id))}

    cells =
      for item <- items do
        matches = matches?(item, assigns.filter) and String.contains?(item.id, query)
        Map.put(item, :muted, not matches)
      end

    visible = Enum.reject(cells, & &1.muted)

    selected =
      Enum.find(visible, &(&1.id == assigns.selected)) ||
        Enum.min_by(visible, &{&1.delta, &1.id}, fn -> nil end)

    links = related(selected, visible)

    assign(assigns,
      cells: cells,
      count: length(visible),
      active: selected,
      filters: filters,
      links: links,
      marks: Map.new(links, fn {symbol, _, item} -> {item.id, symbol} end)
    )
  end

  defp related(nil, _), do: []

  defp related(active, visible) do
    by_id = Map.new(visible, &{&1.id, &1})
    near = Enum.flat_map(active.near, &List.wrap(by_id[&1]))
    opposite = near |> Enum.take(2) |> Enum.find(&(&1.delta * active.delta < 0))

    other =
      Enum.find(
        visible,
        &(&1.id != active.id and &1.id not in active.near and &1.delta == active.delta)
      )

    [
      {"◇", if(opposite, do: "Similar name, opposite change", else: "Similar case name"),
       opposite || List.first(near)},
      {"○", "Same change elsewhere", other}
    ]
    |> Enum.reject(fn {_, _, item} -> is_nil(item) end)
  end

  defp date(date), do: Calendar.strftime(date, "%b %-d")
  defp heading(%{both: true}), do: "Worse in both reports"
  defp heading(%{reversed: true}), do: "Reversed direction"
  defp heading(_), do: "Selected case"

  defp title(item), do: item.id |> String.replace("-", " ") |> String.capitalize()

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <.map_view :if={@layout} {assigns} />
    </div>
    """
  end

  defp map_view(assigns) do
    assigns = view(assigns)

    ~H"""
    <div class="case-map">
      <div class="case-map__toolbar">
        <form phx-change="search" phx-submit="search" phx-target={@myself} role="search">
          <input
            type="search"
            name="query"
            value={@query}
            placeholder="Find a case"
            aria-label="Find a case"
            phx-debounce="100"
          />
        </form>
        <div role="group" aria-label="Highlight cases">
          <button
            :for={{id, label, total} <- @filters}
            type="button"
            phx-click="filter"
            phx-value-id={id}
            phx-target={@myself}
            aria-pressed={to_string(@filter == id)}
            disabled={total == 0}
          >
            {label} <span>{total}</span>
          </button>
        </div>
        <div :if={length(@layout.dates) > 1} role="group" aria-label="Report shown on map">
          <button
            :for={{day, index} <- Enum.with_index(@layout.dates)}
            type="button"
            phx-click="report"
            phx-value-id={day}
            phx-value-selected={@active && @active.id}
            phx-target={@myself}
            aria-pressed={to_string(@index == index)}
          >{date(day)}</button>
        </div>
      </div>
      <div class="case-map__body">
        <div>
          <SemanticGrid.semantic_grid
            :let={item}
            id={"#{@id}-grid"}
            label="Case map. Use arrow keys to explore."
            items={@cells}
            selected={@active && @active.id}
            on_select="select"
            target={@myself}
          >
            <span class="case-tile" data-result={item.score.change} aria-hidden="true">
              <span :if={@marks[item.id]} class="case-tile__mark">{@marks[item.id]}</span>
              <span class="case-tile__word">{item.word}</span>
              <span
                :for={count <- [item.score.original, item.score.improved]}
                class="case-tile__scores"
              >
                <i :for={n <- 1..@repeats} data-solved={to_string(n <= count)}></i>
              </span>
            </span>
          </SemanticGrid.semantic_grid>
          <div class="case-map__legend">
            <span data-result="better">Better</span>
            <span data-result="same">Same</span>
            <span data-result="worse">Worse</span>
          </div>
          <p class="train-note">Attempts solved · Original above, revised below</p>
        </div>
        <div class="case-map__detail" aria-live="polite">
          <%= if @active do %>
            <p class="eyebrow">
              {heading(@active)} · {@count} of {length(@cells)} shown
            </p>
            <h3>{title(@active)}</h3>
            <table aria-label="Attempts solved by report">
              <thead>
                <tr>
                  <th>Report</th><th>Original</th><th>Revised</th><th>Change</th>
                </tr>
              </thead>
              <tbody>
                <tr
                  :for={{score, i} <- Enum.with_index(@active.results)}
                  aria-current={to_string(i == @index)}
                >
                  <th scope="row">{date(Enum.at(@layout.dates, i))}</th>
                  <td>{score.original}/{@repeats}</td>
                  <td>{score.improved}/{@repeats}</td>
                  <td class={"train-change--#{score.change}"}>{Copy.change(score)}</td>
                </tr>
              </tbody>
            </table>
            <.link
              class="text-link case-map__responses"
              navigate={~p"/techtree/train/#{Enum.at(@layout.slugs, @index)}/cases/#{@active.id}"}
            >
              Question &amp; responses · {date(Enum.at(@layout.dates, @index))} →
            </.link>
            <button
              :for={{symbol, why, item} <- @links}
              class="case-map__link"
              type="button"
              phx-click="select"
              phx-value-id={item.id}
              phx-target={@myself}
            >
              <span aria-hidden="true">{symbol}</span>
              <span><small>{why}</small>{title(item)}</span>
              <span class={"train-change--#{item.score.change}"}>{Copy.change(item.score)}</span>
            </button>
            <a class="text-link" href={"#case-#{@active.id}"}>View {date(
              Enum.at(@layout.dates, @layout.current)
            )} table row ↓</a>
          <% else %>
            <h3>No matching cases</h3>
            <button class="text-link" type="button" phx-click="reset" phx-target={@myself}>Clear filters</button>
          <% end %>
        </div>
      </div>
      <p class="train-note">
        Cases with similar public names sit near each other. Scores never move a case.
        <span :if={length(@layout.dates) > 1}>Reversed means the revision helped on one date and hurt on the other. Dates change only the map.</span>
      </p>
    </div>
    """
  end
end
