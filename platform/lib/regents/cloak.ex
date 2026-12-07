defmodule Regents.Cloak do
  @moduledoc """
  Cloak's Ash domain for interactive guides and typed guide-choice
  configuration rendered at `/cloak/guides` and `/cloak/guides/:slug`.
  """
  use Boundary,
    top_level?: true,
    deps: [Regents],
    exports: [Guide, GuideOptions]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Cloak.Guide)
    register_resource(Regents.Cloak.GuideOptions)
  end

  delegate_interface(Regents.Cloak.Guide, [
    {:list_guides, 0..1},
    {:list_guides!, 0..1},
    {:get_guide, 1..2},
    {:get_guide!, 1..2}
  ])

  delegate_interface(Regents.Cloak.GuideOptions, [
    {:configure_guide_options, 0..2},
    {:configure_guide_options!, 0..2},
    {:changeset_to_configure_guide_options, 0..2}
  ])

  @doc "Always `:ok`: Cloak guide metadata is embedded and always available (`Regents.Products.health/0`)."
  def health, do: :ok
end
