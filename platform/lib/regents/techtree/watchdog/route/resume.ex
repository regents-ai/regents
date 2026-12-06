defmodule Regents.Techtree.Watchdog.Route.Resume do
  @moduledoc """
  Turns a paused route back on, but only under a proven host, so a route can
  never be active while its host is unproven.
  """

  use Ash.Resource.Change

  alias Regents.Account.Actors.System
  alias Regents.Techtree.Watchdog

  @impl true
  def change(changeset, _opts, context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      # Lock the parent host FOR SHARE via the Watchdog domain as the System
      # actor so concurrent ownership revocation linearizes under READ COMMITTED
      # while keeping Ash policy authorization active.
      case Watchdog.lock_host_for_share(changeset.data.host_id,
             actor: %System{},
             tenant: context.tenant
           ) do
        {:ok, %{ownership_state: :verified}} ->
          Ash.Changeset.force_change_attribute(changeset, :state, :active)

        _unverified_host ->
          Ash.Changeset.add_error(changeset,
            field: :state,
            message: "Prove the site is yours first, then turn this address on."
          )
      end
    end)
  end
end
