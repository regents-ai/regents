defmodule Regents.Techtree.Diagnostics do
  @moduledoc """
  Multi-tenant Techtree Failure Library & AST-Audited Detector Registry
  (`techtree_app.failure_cards` and `techtree_app.failure_detectors`).

  Replaces upstream AutoFA's single-profile SQLite/HTML `autofa_library_server`
  with tenant-isolated AshPostgres resources, automatic secret blocking,
  static AST safety checks on Python detector code, and strict separation
  between private customer diagnostics and opt-in public failure patterns.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Diagnostics.FailureCard)
    register_resource(Regents.Techtree.Diagnostics.FailureDetector)
  end

  delegate_interface(Regents.Techtree.Diagnostics.FailureCard, [
    {0..1, [:list_public_failure_cards, :list_my_failure_cards]},
    {1..2, [:create_failure_card, :get_failure_card, :destroy_failure_card]},
    {2..3, [:set_failure_card_visibility]}
  ])

  delegate_interface(Regents.Techtree.Diagnostics.FailureDetector, [
    {0..1, [:list_public_failure_detectors, :list_my_failure_detectors]},
    {1..2, [:create_failure_detector, :get_failure_detector, :destroy_failure_detector]},
    {2..3, [:set_failure_detector_visibility]}
  ])
end
