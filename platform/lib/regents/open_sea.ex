defmodule Regents.OpenSea do
  @moduledoc "Server-side OpenSea owned-collectible lookup."
  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.OpenSea.Holdings)
  end

  delegate_interface(Regents.OpenSea.Holdings, [
    {:can_fetch_owned_collectibles, 2},
    {:can_fetch_owned_collectibles, 3},
    {:can_fetch_owned_collectibles, 4},
    {:can_fetch_owned_collectibles?, 2},
    {:can_fetch_owned_collectibles?, 3},
    {:can_fetch_owned_collectibles?, 4},
    {:fetch_owned_collectibles, 1},
    {:fetch_owned_collectibles, 2},
    {:fetch_owned_collectibles, 3},
    {:fetch_owned_collectibles!, 1},
    {:fetch_owned_collectibles!, 2},
    {:fetch_owned_collectibles!, 3}
  ])
end
