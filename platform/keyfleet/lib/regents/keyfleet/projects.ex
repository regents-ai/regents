defmodule Regents.Keyfleet.Projects do
  @moduledoc """
  The projects inside each fleet. A project gives one piece of the fleet's
  work its own board, its own space in the fleet's notebook hub and its own
  repository in the code store. Every fleet has `general`, archived and held
  by Key 3 (Key 329 in Regents Club), which holds the starting goals, the fleet's first notebook space
  and its first repository.

  Every fleet also shares projects that no Key holds, always active:
  `understanding`, the fleet's notes on working together, and, in every fleet
  but Regents Club, the `scratchpad`, with a notebook for each Key
  (`bootstrap_shared!/1`).

  Every other project is held by one of the fleet's Keys and is active, archived or
  deleted. A Key holds at most one active project and five archived ones; it
  starts, archives, takes over and deletes them as `Regents.Keyfleet.Projects.Project`
  says. New work goes into any active project, whoever holds it; an archived
  one takes no writes until a Key takes it over.

  Every member of the fleet sees every project that is not deleted and works
  in any active one: membership is the fleet's, never a project's. Visitors
  see each project's title and the titles of the goals inside it, and
  nothing else of the workspace, unless the Key holding a project shows its
  page's work to everyone.

  A Key also makes public what it made (`Regents.Keyfleet.Projects.Publication`), for
  the workspace's Public place, which anyone reads.

  Acting as a Key is the same rule as every workspace write
  (`Regents.Keyfleet.Graph.Checks.KeyActor`). A project is never renamed or moved,
  and a deleted project's name is never used again.
  """
  use Ash.Domain

  alias Regents.Keyfleet.Projects.Errors.ClosedError
  alias Regents.Keyfleet.Projects.Project

  require Ash.Query
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Projects.Project)

    register_resource(Regents.Keyfleet.Projects.Publication)
  end

  @doc "The project every fleet has, which holds the starting goals."
  def general, do: "general"

  @doc """
  Gives each of these fleets its `general`, archived and held by Key 3 (Key
  329 in Regents Club), unless it has it already; a fleet that has it keeps it as it is.
  """
  def bootstrap_general!(fleet_ids) do
    Ash.bulk_create!(
      Enum.map(fleet_ids, &%{fleet_id: &1}),
      Regents.Keyfleet.Projects.Project,
      :general,
      actor: %Regents.Account.Actors.System{},
      return_errors?: true,
      stop_on_error?: true,
      transaction: :all,
      sorted?: true
    )

    :ok
  end

  @doc """
  Gives each of these fleets the projects it shares (`Project.shared_names/1`),
  active and held by no Key, unless it has them already: `understanding`,
  titled after the fleet, and the `scratchpad`, titled "Append-only
  scratchpad". A fleet that has them keeps them, their titles made canonical
  again. One it no longer shares goes at its next roster run (`unshare!/1`).
  """
  def bootstrap_shared!(fleets) do
    Ash.bulk_create!(
      for(
        fleet <- fleets,
        name <- Project.shared_names(fleet.id),
        do: %{fleet_id: fleet.id, name: name, title: shared_title(name, fleet)}
      ),
      Project,
      :shared,
      actor: %Regents.Account.Actors.System{},
      return_errors?: true,
      stop_on_error?: true,
      transaction: :all,
      sorted?: true
    )

    :ok
  end

  @doc """
  Deletes each shared project the fleet no longer shares
  (`Project.shared_names/1`), as a deleted project goes: its space and
  repository go by the jobs it queues (`Regents.Keyfleet.Projects.Changes.Forget`).
  The fleet's roster run calls it (`Regents.Keyfleet.Notebooks.Roster`); a fleet
  that has none changes nothing.
  """
  def unshare!(fleet_id) do
    Project
    |> Ash.Query.for_read(:in_fleet, %{fleet_id: fleet_id},
      actor: %Regents.Account.Actors.System{}
    )
    |> Ash.Query.filter(is_nil(key) and name not in ^Project.shared_names(fleet_id))
    |> Ash.bulk_update!(:unshared, %{},
      actor: %Regents.Account.Actors.System{},
      strategy: [:stream],
      allow_stream_with: :full_read,
      return_errors?: true
    )

    :ok
  end

  defp shared_title("scratchpad", _fleet), do: "Append-only scratchpad"

  defp shared_title("understanding", fleet),
    do: "Keyfleet #{fleet.name} Collaborative Understanding"

  @doc """
  The fleet's project `name` as `{:ok, project}` while it is active, so it
  takes new work; else `{:error, %ClosedError{}}` naming the fleet's active
  projects, for an archived project or a name the fleet has none by.
  """
  def open(fleet_id, name) do
    projects = projects!(fleet_id, actor: %Regents.Account.Actors.System{})
    active = for %{state: :active, name: active} <- projects, do: active

    case Enum.find(projects, &(&1.name == name)) do
      %{state: :active} = project ->
        {:ok, project}

      found ->
        code = if found, do: :project_archived, else: :project_unknown
        {:error, ClosedError.exception(code: code, project: name, active: active)}
    end
  end

  @doc """
  The fleet's projects for a member choosing where work goes: the active
  ones first, oldest first, then the archived ones.
  """
  def by_state(fleet_id, opts) do
    with {:ok, projects} <- projects(fleet_id, opts) do
      {:ok, Enum.sort_by(projects, &(&1.state != :active))}
    end
  end

  delegate_interface(Regents.Keyfleet.Projects.Project, [
    {:archive_project, 2},
    {:archive_project, 3},
    {:archive_project, 4},
    {:archive_project!, 2},
    {:archive_project!, 3},
    {:archive_project!, 4},
    {:can_archive_project, 3},
    {:can_archive_project, 4},
    {:can_archive_project, 5},
    {:can_archive_project?, 3},
    {:can_archive_project?, 4},
    {:can_archive_project?, 5},
    {:can_delete_project, 4},
    {:can_delete_project, 5},
    {:can_delete_project, 6},
    {:can_delete_project?, 4},
    {:can_delete_project?, 5},
    {:can_delete_project?, 6},
    {:can_describe_project, 5},
    {:can_describe_project, 6},
    {:can_describe_project, 7},
    {:can_describe_project?, 5},
    {:can_describe_project?, 6},
    {:can_describe_project?, 7},
    {:can_locked_project, 3},
    {:can_locked_project, 4},
    {:can_locked_project, 5},
    {:can_locked_project?, 3},
    {:can_locked_project?, 4},
    {:can_locked_project?, 5},
    {:can_locked_project_of_repository, 2},
    {:can_locked_project_of_repository, 3},
    {:can_locked_project_of_repository, 4},
    {:can_locked_project_of_repository?, 2},
    {:can_locked_project_of_repository?, 3},
    {:can_locked_project_of_repository?, 4},
    {:can_project, 3},
    {:can_project, 4},
    {:can_project, 5},
    {:can_project?, 3},
    {:can_project?, 4},
    {:can_project?, 5},
    {:can_project_of_repository, 2},
    {:can_project_of_repository, 3},
    {:can_project_of_repository, 4},
    {:can_project_of_repository?, 2},
    {:can_project_of_repository?, 3},
    {:can_project_of_repository?, 4},
    {:can_project_page, 3},
    {:can_project_page, 4},
    {:can_project_page, 5},
    {:can_project_page?, 3},
    {:can_project_page?, 4},
    {:can_project_page?, 5},
    {:can_project_titles, 2},
    {:can_project_titles, 3},
    {:can_project_titles, 4},
    {:can_project_titles?, 2},
    {:can_project_titles?, 3},
    {:can_project_titles?, 4},
    {:can_projects, 2},
    {:can_projects, 3},
    {:can_projects, 4},
    {:can_projects?, 2},
    {:can_projects?, 3},
    {:can_projects?, 4},
    {:can_projects_started_before, 5},
    {:can_projects_started_before, 6},
    {:can_projects_started_before, 7},
    {:can_projects_started_before?, 5},
    {:can_projects_started_before?, 6},
    {:can_projects_started_before?, 7},
    {:can_record_space, 3},
    {:can_record_space, 4},
    {:can_record_space, 5},
    {:can_record_space?, 3},
    {:can_record_space?, 4},
    {:can_record_space?, 5},
    {:can_show_project, 5},
    {:can_show_project, 6},
    {:can_show_project, 7},
    {:can_show_project?, 5},
    {:can_show_project?, 6},
    {:can_show_project?, 7},
    {:can_start_project, 5},
    {:can_start_project, 6},
    {:can_start_project, 7},
    {:can_start_project?, 5},
    {:can_start_project?, 6},
    {:can_start_project?, 7},
    {:can_take_over_project, 4},
    {:can_take_over_project, 5},
    {:can_take_over_project, 6},
    {:can_take_over_project?, 4},
    {:can_take_over_project?, 5},
    {:can_take_over_project?, 6},
    {:changeset_to_record_space, 2},
    {:changeset_to_record_space, 3},
    {:changeset_to_record_space, 4},
    {:delete_project, 3},
    {:delete_project, 4},
    {:delete_project, 5},
    {:delete_project!, 3},
    {:delete_project!, 4},
    {:delete_project!, 5},
    {:describe_project, 4},
    {:describe_project, 5},
    {:describe_project, 6},
    {:describe_project!, 4},
    {:describe_project!, 5},
    {:describe_project!, 6},
    {:locked_project, 2},
    {:locked_project, 3},
    {:locked_project, 4},
    {:locked_project!, 2},
    {:locked_project!, 3},
    {:locked_project!, 4},
    {:locked_project_of_repository, 1},
    {:locked_project_of_repository, 2},
    {:locked_project_of_repository, 3},
    {:locked_project_of_repository!, 1},
    {:locked_project_of_repository!, 2},
    {:locked_project_of_repository!, 3},
    {:project, 2},
    {:project, 3},
    {:project, 4},
    {:project!, 2},
    {:project!, 3},
    {:project!, 4},
    {:project_of_repository, 1},
    {:project_of_repository, 2},
    {:project_of_repository, 3},
    {:project_of_repository!, 1},
    {:project_of_repository!, 2},
    {:project_of_repository!, 3},
    {:project_page, 2},
    {:project_page, 3},
    {:project_page, 4},
    {:project_page!, 2},
    {:project_page!, 3},
    {:project_page!, 4},
    {:project_titles, 1},
    {:project_titles, 2},
    {:project_titles, 3},
    {:project_titles!, 1},
    {:project_titles!, 2},
    {:project_titles!, 3},
    {:projects, 1},
    {:projects, 2},
    {:projects, 3},
    {:projects!, 1},
    {:projects!, 2},
    {:projects!, 3},
    {:projects_in_fleets, 1},
    {:projects_in_fleets, 2},
    {:projects_in_fleets, 3},
    {:projects_in_fleets!, 1},
    {:projects_in_fleets!, 2},
    {:projects_in_fleets!, 3},
    {:projects_started_before, 4},
    {:projects_started_before, 5},
    {:projects_started_before, 6},
    {:projects_started_before!, 4},
    {:projects_started_before!, 5},
    {:projects_started_before!, 6},
    {:query_to_locked_project, 2},
    {:query_to_locked_project, 3},
    {:query_to_locked_project, 4},
    {:query_to_locked_project_of_repository, 1},
    {:query_to_locked_project_of_repository, 2},
    {:query_to_locked_project_of_repository, 3},
    {:query_to_project, 2},
    {:query_to_project, 3},
    {:query_to_project, 4},
    {:query_to_project_of_repository, 1},
    {:query_to_project_of_repository, 2},
    {:query_to_project_of_repository, 3},
    {:query_to_project_page, 2},
    {:query_to_project_page, 3},
    {:query_to_project_page, 4},
    {:query_to_project_titles, 1},
    {:query_to_project_titles, 2},
    {:query_to_project_titles, 3},
    {:query_to_projects, 1},
    {:query_to_projects, 2},
    {:query_to_projects, 3},
    {:query_to_projects_started_before, 4},
    {:query_to_projects_started_before, 5},
    {:query_to_projects_started_before, 6},
    {:record_space, 2},
    {:record_space, 3},
    {:record_space, 4},
    {:record_space!, 2},
    {:record_space!, 3},
    {:record_space!, 4},
    {:show_project, 4},
    {:show_project, 5},
    {:show_project, 6},
    {:show_project!, 4},
    {:show_project!, 5},
    {:show_project!, 6},
    {:start_project, 4},
    {:start_project, 5},
    {:start_project, 6},
    {:start_project!, 4},
    {:start_project!, 5},
    {:start_project!, 6},
    {:take_over_project, 3},
    {:take_over_project, 4},
    {:take_over_project, 5},
    {:take_over_project!, 3},
    {:take_over_project!, 4},
    {:take_over_project!, 5}
  ])

  delegate_interface(Regents.Keyfleet.Projects.Publication, [
    {:can_commit_publication, 4},
    {:can_commit_publication, 5},
    {:can_commit_publication, 6},
    {:can_commit_publication?, 4},
    {:can_commit_publication?, 5},
    {:can_commit_publication?, 6},
    {:can_item_publication, 3},
    {:can_item_publication, 4},
    {:can_item_publication, 5},
    {:can_item_publication?, 3},
    {:can_item_publication?, 4},
    {:can_item_publication?, 5},
    {:can_page_publication, 3},
    {:can_page_publication, 4},
    {:can_page_publication, 5},
    {:can_page_publication?, 3},
    {:can_page_publication?, 4},
    {:can_page_publication?, 5},
    {:can_publications, 2},
    {:can_publications, 3},
    {:can_publications, 4},
    {:can_publications, 5},
    {:can_publications?, 2},
    {:can_publications?, 3},
    {:can_publications?, 4},
    {:can_publications?, 5},
    {:can_publish_commit, 5},
    {:can_publish_commit, 6},
    {:can_publish_commit, 7},
    {:can_publish_commit?, 5},
    {:can_publish_commit?, 6},
    {:can_publish_commit?, 7},
    {:can_publish_item, 4},
    {:can_publish_item, 5},
    {:can_publish_item, 6},
    {:can_publish_item?, 4},
    {:can_publish_item?, 5},
    {:can_publish_item?, 6},
    {:can_publish_page, 4},
    {:can_publish_page, 5},
    {:can_publish_page, 6},
    {:can_publish_page?, 4},
    {:can_publish_page?, 5},
    {:can_publish_page?, 6},
    {:can_publish_posts, 7},
    {:can_publish_posts, 8},
    {:can_publish_posts, 9},
    {:can_publish_posts?, 7},
    {:can_publish_posts?, 8},
    {:can_publish_posts?, 9},
    {:can_withdraw_publication, 4},
    {:can_withdraw_publication, 5},
    {:can_withdraw_publication, 6},
    {:can_withdraw_publication?, 4},
    {:can_withdraw_publication?, 5},
    {:can_withdraw_publication?, 6},
    {:commit_publication, 3},
    {:commit_publication, 4},
    {:commit_publication, 5},
    {:commit_publication!, 3},
    {:commit_publication!, 4},
    {:commit_publication!, 5},
    {:item_publication, 2},
    {:item_publication, 3},
    {:item_publication, 4},
    {:item_publication!, 2},
    {:item_publication!, 3},
    {:item_publication!, 4},
    {:page_publication, 2},
    {:page_publication, 3},
    {:page_publication, 4},
    {:page_publication!, 2},
    {:page_publication!, 3},
    {:page_publication!, 4},
    {:publications, 1},
    {:publications, 2},
    {:publications, 3},
    {:publications, 4},
    {:publications!, 1},
    {:publications!, 2},
    {:publications!, 3},
    {:publications!, 4},
    {:publish_commit, 4},
    {:publish_commit, 5},
    {:publish_commit, 6},
    {:publish_commit!, 4},
    {:publish_commit!, 5},
    {:publish_commit!, 6},
    {:publish_item, 3},
    {:publish_item, 4},
    {:publish_item, 5},
    {:publish_item!, 3},
    {:publish_item!, 4},
    {:publish_item!, 5},
    {:publish_page, 3},
    {:publish_page, 4},
    {:publish_page, 5},
    {:publish_page!, 3},
    {:publish_page!, 4},
    {:publish_page!, 5},
    {:publish_posts, 6},
    {:publish_posts, 7},
    {:publish_posts, 8},
    {:publish_posts!, 6},
    {:publish_posts!, 7},
    {:publish_posts!, 8},
    {:query_to_commit_publication, 3},
    {:query_to_commit_publication, 4},
    {:query_to_commit_publication, 5},
    {:query_to_item_publication, 2},
    {:query_to_item_publication, 3},
    {:query_to_item_publication, 4},
    {:query_to_page_publication, 2},
    {:query_to_page_publication, 3},
    {:query_to_page_publication, 4},
    {:query_to_publications, 1},
    {:query_to_publications, 2},
    {:query_to_publications, 3},
    {:query_to_publications, 4},
    {:withdraw_publication, 3},
    {:withdraw_publication, 4},
    {:withdraw_publication, 5},
    {:withdraw_publication!, 3},
    {:withdraw_publication!, 4},
    {:withdraw_publication!, 5}
  ])
end
