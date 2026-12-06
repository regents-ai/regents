defmodule Regents.Updates do
  @moduledoc """
  The email addresses visitors leave to hear when something is ready, such as
  Cloak's download (`/cloak`). The site only keeps them; nothing here sends mail,
  and no page or tool reads them back.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshPhoenix]
  import Regents.AshDomain

  resources do
    register_resource(Regents.Updates.Subscriber)
  end

  delegate_interface(Regents.Updates.Subscriber, [
    {:can_subscribe_to_updates, 1},
    {:can_subscribe_to_updates, 2},
    {:can_subscribe_to_updates, 3},
    {:can_subscribe_to_updates?, 1},
    {:can_subscribe_to_updates?, 2},
    {:can_subscribe_to_updates?, 3},
    {:changeset_to_subscribe_to_updates, 0},
    {:changeset_to_subscribe_to_updates, 1},
    {:changeset_to_subscribe_to_updates, 2},
    {:form_to_subscribe_to_updates, 0},
    {:form_to_subscribe_to_updates, 1},
    {:subscribe_to_updates, 0},
    {:subscribe_to_updates, 1},
    {:subscribe_to_updates, 2},
    {:subscribe_to_updates!, 0},
    {:subscribe_to_updates!, 1},
    {:subscribe_to_updates!, 2}
  ])
end
