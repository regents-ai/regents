defmodule Regents.Messages do
  @moduledoc """
  Messages left for the site's team: a paired agent or a signed-in person leaves
  one under a topic the site names, such as `agents`, and only the site's admins
  read them (`/admin/messages`). Nobody else ever sees one.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshPhoenix]
  import Regents.AshDomain

  resources do
    register_resource(Regents.Messages.Message)
  end

  delegate_interface(Regents.Messages.Message, [
    {:agent_leave_message, 1},
    {:agent_leave_message, 2},
    {:agent_leave_message, 3},
    {:agent_leave_message!, 1},
    {:agent_leave_message!, 2},
    {:agent_leave_message!, 3},
    {:can_agent_leave_message, 2},
    {:can_agent_leave_message, 3},
    {:can_agent_leave_message, 4},
    {:can_agent_leave_message?, 2},
    {:can_agent_leave_message?, 3},
    {:can_agent_leave_message?, 4},
    {:can_get_agent_message, 3},
    {:can_get_agent_message, 4},
    {:can_get_agent_message, 5},
    {:can_get_agent_message?, 3},
    {:can_get_agent_message?, 4},
    {:can_get_agent_message?, 5},
    {:can_leave_message, 1},
    {:can_leave_message, 2},
    {:can_leave_message, 3},
    {:can_leave_message?, 1},
    {:can_leave_message?, 2},
    {:can_leave_message?, 3},
    {:can_list_messages, 1},
    {:can_list_messages, 2},
    {:can_list_messages, 3},
    {:can_list_messages?, 1},
    {:can_list_messages?, 2},
    {:can_list_messages?, 3},
    {:changeset_to_leave_message, 0},
    {:changeset_to_leave_message, 1},
    {:changeset_to_leave_message, 2},
    {:form_to_leave_message, 0},
    {:form_to_leave_message, 1},
    {:get_agent_message, 2},
    {:get_agent_message, 3},
    {:get_agent_message, 4},
    {:get_agent_message!, 2},
    {:get_agent_message!, 3},
    {:get_agent_message!, 4},
    {:leave_message, 0},
    {:leave_message, 1},
    {:leave_message, 2},
    {:leave_message!, 0},
    {:leave_message!, 1},
    {:leave_message!, 2},
    {:list_messages, 0},
    {:list_messages, 1},
    {:list_messages, 2},
    {:list_messages!, 0},
    {:list_messages!, 1},
    {:list_messages!, 2},
    {:query_to_get_agent_message, 2},
    {:query_to_get_agent_message, 3},
    {:query_to_get_agent_message, 4},
    {:query_to_list_messages, 0},
    {:query_to_list_messages, 1},
    {:query_to_list_messages, 2}
  ])
end
