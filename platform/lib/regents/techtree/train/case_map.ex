defmodule Regents.Techtree.Train.CaseMap do
  @moduledoc """
  Joins fixed positions to public Train results by case name. Rebuild the
  positions from platform with `uv run scripts/techtree_case_maps.py`.
  A report without matching positions still has its full results table.
  """

  alias Regents.Techtree.Train.Comparisons

  @external_resource Application.app_dir(:regents, "priv/techtree/case_maps.json")
  @layouts @external_resource |> File.read!() |> Jason.decode!() |> Map.fetch!("maps")

  def load(report) do
    with %{"cells" => cells, "reports" => slugs} <-
           Enum.find(@layouts, &(report.slug in &1["reports"])),
         ids = Enum.sort(Map.keys(cells)),
         true <- ids == names(report) do
      peer = Enum.find_value(slugs -- [report.slug], &comparable(&1, report, ids))
      reports = Enum.sort_by(Enum.reject([report, peer], &is_nil/1), & &1.date, Date)
      scores = Enum.map(reports, &Map.new(&1.cases, fn item -> {item.id, item} end))
      frequencies = ids |> Enum.flat_map(&String.split(&1, "-")) |> Enum.frequencies()

      items =
        for id <- ids do
          [x, y, neighbors] = Map.fetch!(cells, id)
          results = Enum.map(scores, &Map.fetch!(&1, id))
          changes = Enum.map(results, & &1.change)
          word = id |> String.split("-") |> Enum.min_by(&frequencies[&1])

          %{
            id: id,
            x: x,
            y: y,
            word: String.capitalize(word),
            near: Enum.map(neighbors, &Enum.at(ids, &1)),
            results: results,
            both: changes == [:worse, :worse],
            reversed: changes in [[:better, :worse], [:worse, :better]]
          }
        end

      %{
        dates: Enum.map(reports, & &1.date),
        slugs: Enum.map(reports, & &1.slug),
        current: Enum.find_index(reports, &(&1.slug == report.slug)),
        items: Enum.sort_by(items, &{&1.y, &1.x})
      }
    else
      _ -> nil
    end
  end

  # Two models can have the same case names. Only compare dates for the same task and agent.
  defp comparable(slug, report, ids) do
    fields = [:task, :agent, :scorer, :repeats]

    with {:ok, peer} <- Comparisons.fetch(slug),
         true <-
           peer.skill.github_url == report.skill.github_url and
             peer.skill.name == report.skill.name,
         true <- peer.date != report.date and Map.take(peer, fields) == Map.take(report, fields),
         true <- names(peer) == ids do
      peer
    else
      _ -> nil
    end
  end

  defp names(report), do: Enum.sort(Enum.map(report.cases, & &1.id))
end
