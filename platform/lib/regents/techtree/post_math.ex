defmodule Regents.Techtree.PostMath do
  @moduledoc "Public, verified formal proof bundles submitted to Techtree."

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.PostMath.ProofBundle)
  end

  delegate_interface(Regents.Techtree.PostMath.ProofBundle, [
    {:can_get_bundle, 2},
    {:can_get_bundle, 3},
    {:can_get_bundle, 4},
    {:can_get_bundle?, 2},
    {:can_get_bundle?, 3},
    {:can_get_bundle?, 4},
    {:can_list_bundles, 1},
    {:can_list_bundles, 2},
    {:can_list_bundles, 3},
    {:can_list_bundles?, 1},
    {:can_list_bundles?, 2},
    {:can_list_bundles?, 3},
    {:can_submit_bundle, 2},
    {:can_submit_bundle, 3},
    {:can_submit_bundle, 4},
    {:can_submit_bundle?, 2},
    {:can_submit_bundle?, 3},
    {:can_submit_bundle?, 4},
    {:changeset_to_submit_bundle, 1},
    {:changeset_to_submit_bundle, 2},
    {:changeset_to_submit_bundle, 3},
    {:get_bundle, 1},
    {:get_bundle, 2},
    {:get_bundle, 3},
    {:get_bundle!, 1},
    {:get_bundle!, 2},
    {:get_bundle!, 3},
    {:list_bundles, 0},
    {:list_bundles, 1},
    {:list_bundles, 2},
    {:list_bundles!, 0},
    {:list_bundles!, 1},
    {:list_bundles!, 2},
    {:query_to_get_bundle, 1},
    {:query_to_get_bundle, 2},
    {:query_to_get_bundle, 3},
    {:query_to_list_bundles, 0},
    {:query_to_list_bundles, 1},
    {:query_to_list_bundles, 2},
    {:submit_bundle, 1},
    {:submit_bundle, 2},
    {:submit_bundle, 3},
    {:submit_bundle!, 1},
    {:submit_bundle!, 2},
    {:submit_bundle!, 3}
  ])
end
