defmodule Regents.Cloak do
  @moduledoc """
  Cloak's Ash domain for interactive guides, typed guide-choice configuration,
  verified `cloak-bench/1` hardware benchmark submissions rendered under
  `/cloak/guides` and `/cloak/benchmarks`, PKCE + Ed25519 device-link
  challenges, linked devices, presence tracking, and unified Trio inbox items.
  """
  use Boundary,
    top_level?: true,
    deps: [Regents],
    exports: [
      Benchmarks,
      BenchmarkSubmission,
      Crypto,
      DeviceLinkChallenge,
      Guide,
      GuideOptions,
      InboxItem,
      LinkedDevice,
      MachinePass,
      Manifest,
      TailscaleOrigin,
      TrioWorkflows
    ]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Cloak.BenchmarkSubmission)
    register_resource(Regents.Cloak.Guide)
    register_resource(Regents.Cloak.GuideOptions)
    register_resource(Regents.Cloak.DeviceLinkChallenge)
    register_resource(Regents.Cloak.LinkedDevice)
    register_resource(Regents.Cloak.InboxItem)
  end

  delegate_interface(Regents.Cloak.BenchmarkSubmission, [
    {:list_benchmark_submissions, 0..1},
    {:list_benchmark_submissions!, 0..1},
    {:get_benchmark_submission, 1..2},
    {:get_benchmark_submission_by_sha256, 1..2},
    {:record_benchmark_submission, 1..2}
  ])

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

  delegate_interface(Regents.Cloak.DeviceLinkChallenge, [
    {:start_device_link_challenge, 0..2},
    {:start_device_link_challenge!, 0..2},
    {:can_start_device_link_challenge?, 1..3},
    {:get_device_link_by_link_id, 1..3},
    {:get_device_link_by_link_id!, 1..3},
    {:get_device_link_by_short_code, 1..3},
    {:get_device_link_by_short_code!, 1..3},
    {:approve_device_link_challenge, 2..4},
    {:approve_device_link_challenge!, 2..4},
    {:can_approve_device_link_challenge?, 3..5},
    {:deny_device_link_challenge, 1..3},
    {:deny_device_link_challenge!, 1..3},
    {:consume_device_link_challenge, 1..3},
    {:consume_device_link_challenge!, 1..3}
  ])

  delegate_interface(Regents.Cloak.LinkedDevice, [
    {:register_linked_device, 0..2},
    {:register_linked_device!, 0..2},
    {:can_register_linked_device?, 1..3},
    {:get_linked_device_by_token_hash, 1..3},
    {:get_linked_device_by_token_hash!, 1..3},
    {:get_linked_device_by_id, 1..3},
    {:get_linked_device_by_id!, 1..3},
    {:get_linked_device_by_device_id, 1..3},
    {:get_linked_device_by_device_id!, 1..3},
    {:list_linked_devices_for_human, 0..2},
    {:list_linked_devices_for_human!, 0..2},
    {:activate_linked_device_session, 3..5},
    {:activate_linked_device_session!, 3..5},
    {:update_linked_device_presence, 2..4},
    {:update_linked_device_presence!, 2..4},
    {:revoke_linked_device, 1..3},
    {:revoke_linked_device!, 1..3}
  ])

  delegate_interface(Regents.Cloak.InboxItem, [
    {:record_inbox_item, 0..2},
    {:record_inbox_item!, 0..2},
    {:can_record_inbox_item?, 1..3},
    {:list_inbox_items_for_human, 2..4},
    {:list_inbox_items_for_human!, 2..4},
    {:get_inbox_item_by_id, 1..3},
    {:get_inbox_item_by_id!, 1..3},
    {:acknowledge_inbox_item, 2..4},
    {:acknowledge_inbox_item!, 2..4}
  ])

  @doc "`:ok` when the site's database answers (`Regents.Products.health/0`)."
  def health do
    if Regents.Health.database_ready?(), do: :ok, else: {:error, :database_unavailable}
  end
end
