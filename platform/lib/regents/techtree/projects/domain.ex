defmodule Regents.Techtree.Projects do
  @moduledoc """
  The projects Techtree delivered to customers (`Regents.Techtree.Projects.Project`):
  each one holds the verified package a piece of work produced (`uplift-package/1`
  or `uplift-package/2`), its structured receipt, and its Markdown report.

  Customers read their own projects signed in or through their paired agent.
  Autonomous delivery (`deliver_project/2`) is system-actor only and validates
  every archive byte against `manifest.json` before storing.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Projects.Project)
  end

  delegate_interface(Regents.Techtree.Projects.Project, [
    {:can_deliver_project, 1},
    {:can_deliver_project, 2},
    {:can_deliver_project, 3},
    {:can_deliver_project?, 1},
    {:can_deliver_project?, 2},
    {:can_deliver_project?, 3},
    {:can_get_my_package, 2},
    {:can_get_my_package, 3},
    {:can_get_my_package, 4},
    {:can_get_my_package?, 2},
    {:can_get_my_package?, 3},
    {:can_get_my_package?, 4},
    {:can_get_my_project, 2},
    {:can_get_my_project, 3},
    {:can_get_my_project, 4},
    {:can_get_my_project?, 2},
    {:can_get_my_project?, 3},
    {:can_get_my_project?, 4},
    {:can_get_project_for_system, 2},
    {:can_get_project_for_system, 3},
    {:can_get_project_for_system, 4},
    {:can_get_project_for_system?, 2},
    {:can_get_project_for_system?, 3},
    {:can_get_project_for_system?, 4},
    {:can_list_my_projects, 1},
    {:can_list_my_projects, 2},
    {:can_list_my_projects, 3},
    {:can_list_my_projects?, 1},
    {:can_list_my_projects?, 2},
    {:can_list_my_projects?, 3},
    {:changeset_to_deliver_project, 0},
    {:changeset_to_deliver_project, 1},
    {:changeset_to_deliver_project, 2},
    {:deliver_project, 0},
    {:deliver_project, 1},
    {:deliver_project, 2},
    {:deliver_project!, 0},
    {:deliver_project!, 1},
    {:deliver_project!, 2},
    {:get_my_package, 1},
    {:get_my_package, 2},
    {:get_my_package, 3},
    {:get_my_package!, 1},
    {:get_my_package!, 2},
    {:get_my_package!, 3},
    {:get_my_project, 1},
    {:get_my_project, 2},
    {:get_my_project, 3},
    {:get_my_project!, 1},
    {:get_my_project!, 2},
    {:get_my_project!, 3},
    {:get_project_for_system, 1},
    {:get_project_for_system, 2},
    {:get_project_for_system, 3},
    {:get_project_for_system!, 1},
    {:get_project_for_system!, 2},
    {:get_project_for_system!, 3},
    {:list_my_projects, 0},
    {:list_my_projects, 1},
    {:list_my_projects, 2},
    {:list_my_projects!, 0},
    {:list_my_projects!, 1},
    {:list_my_projects!, 2},
    {:query_to_get_my_package, 1},
    {:query_to_get_my_package, 2},
    {:query_to_get_my_package, 3},
    {:query_to_get_my_project, 1},
    {:query_to_get_my_project, 2},
    {:query_to_get_my_project, 3},
    {:query_to_get_project_for_system, 1},
    {:query_to_get_project_for_system, 2},
    {:query_to_get_project_for_system, 3},
    {:query_to_list_my_projects, 0},
    {:query_to_list_my_projects, 1},
    {:query_to_list_my_projects, 2}
  ])
end
