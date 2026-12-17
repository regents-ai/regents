defmodule Regents.Keyfleet.Atlas do
  @moduledoc """
  The fleet's work over time, from the whole swarm down to one thing: every
  change to an item of the workspace and every notebook made or saved,
  counted as it happens into buckets of time, and read at three levels.

  ## What is counted

  A change is one touch of one thing at one time, as one Key or as nobody's
  (`Regents.Keyfleet.Atlas.Count`): an item made or patched in the graph, counted as
  its page is copied (`Regents.Keyfleet.Graph.Projection`, with `Regents.Keyfleet.Atlas.Fill`
  counting what came before), and a notebook made or saved, counted as the
  fleet's hub is read each hour (`Regents.Keyfleet.Atlas.ReadHub`). A thing's
  `kind` is its item type (goal, task, finding and the rest) or `"notebook"`
  (`Regents.Keyfleet.Atlas.Source`); its project is the one it is in.

  Buckets are calendar periods in UTC (`Regents.Keyfleet.Atlas.Span`): an hour, a day,
  a week from Monday, a month and a year. Every change is added to its bucket
  of every span, so a read of a span is a read of that span's own rows and
  never sums finer ones: the things changed in a day and the Keys at work in
  a week are counted exactly, which no sum of hours could give.

  ## The three levels

    1. `swarm/5`: for each bucket of a span in a stretch of time, the changes,
       the things changed and the Keys at work, per project and kind, or
       summed over either (`by:`). At most 1,000 buckets a read. Each answer
       is `%{at, project, kind, changes, things, actors}`.

    2. `most_active/4`: the things of one window (the bucket of a span that
       holds `at`) with the most changes first, then the most Keys, a page at
       a time (keyset, `after:`).

    3. `newest_things/4`: the things of one window, the one changed last
       first, a page at a time.

  Both of the last two answer `Regents.Keyfleet.Atlas.Thing`s, each with `thing`
  (the item's or notebook's id), `kind`, `project`, `changes` and `actors` in
  the window, `last_at` and `last_key` (its last change and as which Key),
  and, loaded on request, `title` and `space` (the notebook's space in the
  hub, which its link opens in). Each narrows to `source:` (graph or
  notebook), `project:` and `kind:`.

  All three are read as the fleet's workspace is: by its members only
  (`Regents.Keyfleet.Access.Check`). Everything else here is the system's.
  """
  use Ash.Domain

  alias Regents.Keyfleet.Atlas
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Atlas.Bucket)

    register_resource(Regents.Keyfleet.Atlas.Thing)

    register_resource(Regents.Keyfleet.Atlas.Notebook)
  end

  @doc "Where a fleet's Atlas says it has counted more, which only its members hear."
  def topic(fleet_id), do: "keyfleet:fleet:#{fleet_id}:atlas"

  @doc "Says on `topic/1` that the fleet's Atlas has counted more."
  def changed(fleet_id),
    do: Phoenix.PubSub.broadcast(Regents.PubSub, topic(fleet_id), {:atlas_changed, fleet_id})

  @doc """
  Takes the fleet's counted graph work away, as its log starts over
  (`Regents.Keyfleet.Graph.Projection`) with a new cursor that has counted nothing.
  """
  def forget_graph(fleet_id) do
    for resource <- [Atlas.Thing, Atlas.Bucket] do
      resource
      |> Ash.Query.for_read(:of_graph, %{fleet_id: fleet_id},
        actor: %Regents.Account.Actors.System{}
      )
      |> Ash.bulk_destroy!(:forget, %{},
        actor: %Regents.Account.Actors.System{},
        strategy: [:atomic],
        return_errors?: true
      )
    end

    :ok
  end

  delegate_interface(Regents.Keyfleet.Atlas.Bucket, [
    {:can_count_buckets, 1},
    {:can_count_buckets, 2},
    {:can_count_buckets, 3},
    {:can_count_buckets?, 1},
    {:can_count_buckets?, 2},
    {:can_count_buckets?, 3},
    {:changeset_to_count_buckets, 0},
    {:changeset_to_count_buckets, 1},
    {:changeset_to_count_buckets, 2},
    {:count_buckets, 0},
    {:count_buckets, 1},
    {:count_buckets, 2},
    {:count_buckets!, 0},
    {:count_buckets!, 1},
    {:count_buckets!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Atlas.Thing, [
    {:can_count_things, 1},
    {:can_count_things, 2},
    {:can_count_things, 3},
    {:can_count_things?, 1},
    {:can_count_things?, 2},
    {:can_count_things?, 3},
    {:can_existing_things, 4},
    {:can_existing_things, 5},
    {:can_existing_things, 6},
    {:can_existing_things?, 4},
    {:can_existing_things?, 5},
    {:can_existing_things?, 6},
    {:can_most_active, 4},
    {:can_most_active, 5},
    {:can_most_active, 6},
    {:can_most_active?, 4},
    {:can_most_active?, 5},
    {:can_most_active?, 6},
    {:can_newest_things, 4},
    {:can_newest_things, 5},
    {:can_newest_things, 6},
    {:can_newest_things?, 4},
    {:can_newest_things?, 5},
    {:can_newest_things?, 6},
    {:can_swarm, 5},
    {:can_swarm, 6},
    {:can_swarm, 7},
    {:can_swarm?, 5},
    {:can_swarm?, 6},
    {:can_swarm?, 7},
    {:changeset_to_count_things, 0},
    {:changeset_to_count_things, 1},
    {:changeset_to_count_things, 2},
    {:count_things, 0},
    {:count_things, 1},
    {:count_things, 2},
    {:count_things!, 0},
    {:count_things!, 1},
    {:count_things!, 2},
    {:existing_things, 3},
    {:existing_things, 4},
    {:existing_things, 5},
    {:existing_things!, 3},
    {:existing_things!, 4},
    {:existing_things!, 5},
    {:most_active, 3},
    {:most_active, 4},
    {:most_active, 5},
    {:most_active!, 3},
    {:most_active!, 4},
    {:most_active!, 5},
    {:newest_things, 3},
    {:newest_things, 4},
    {:newest_things, 5},
    {:newest_things!, 3},
    {:newest_things!, 4},
    {:newest_things!, 5},
    {:query_to_existing_things, 3},
    {:query_to_existing_things, 4},
    {:query_to_existing_things, 5},
    {:query_to_most_active, 3},
    {:query_to_most_active, 4},
    {:query_to_most_active, 5},
    {:query_to_newest_things, 3},
    {:query_to_newest_things, 4},
    {:query_to_newest_things, 5},
    {:swarm, 4},
    {:swarm, 5},
    {:swarm, 6},
    {:swarm!, 4},
    {:swarm!, 5},
    {:swarm!, 6}
  ])

  delegate_interface(Regents.Keyfleet.Atlas.Notebook, [
    {:can_keep_notebooks, 1},
    {:can_keep_notebooks, 2},
    {:can_keep_notebooks, 3},
    {:can_keep_notebooks?, 1},
    {:can_keep_notebooks?, 2},
    {:can_keep_notebooks?, 3},
    {:can_last_updated_notebook, 3},
    {:can_last_updated_notebook, 4},
    {:can_last_updated_notebook, 5},
    {:can_last_updated_notebook?, 3},
    {:can_last_updated_notebook?, 4},
    {:can_last_updated_notebook?, 5},
    {:can_notebooks_with_ids, 3},
    {:can_notebooks_with_ids, 4},
    {:can_notebooks_with_ids, 5},
    {:can_notebooks_with_ids?, 3},
    {:can_notebooks_with_ids?, 4},
    {:can_notebooks_with_ids?, 5},
    {:changeset_to_keep_notebooks, 0},
    {:changeset_to_keep_notebooks, 1},
    {:changeset_to_keep_notebooks, 2},
    {:keep_notebooks, 0},
    {:keep_notebooks, 1},
    {:keep_notebooks, 2},
    {:keep_notebooks!, 0},
    {:keep_notebooks!, 1},
    {:keep_notebooks!, 2},
    {:last_updated_notebook, 2},
    {:last_updated_notebook, 3},
    {:last_updated_notebook, 4},
    {:last_updated_notebook!, 2},
    {:last_updated_notebook!, 3},
    {:last_updated_notebook!, 4},
    {:notebooks_with_ids, 2},
    {:notebooks_with_ids, 3},
    {:notebooks_with_ids, 4},
    {:notebooks_with_ids!, 2},
    {:notebooks_with_ids!, 3},
    {:notebooks_with_ids!, 4},
    {:query_to_last_updated_notebook, 2},
    {:query_to_last_updated_notebook, 3},
    {:query_to_last_updated_notebook, 4},
    {:query_to_notebooks_with_ids, 2},
    {:query_to_notebooks_with_ids, 3},
    {:query_to_notebooks_with_ids, 4}
  ])
end
