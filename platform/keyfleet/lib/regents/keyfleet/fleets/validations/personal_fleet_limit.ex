defmodule Regents.Keyfleet.Fleets.Validations.PersonalFleetLimit do
  @moduledoc """
  Enforces the per-person active personal fleet ceiling (`max_personal_fleets/0`)
  when creating a private single-owner personal fleet.

  Runs inside the creation transaction (`before_action?: true`) and acquires a
  per-owner transaction-scoped Postgres advisory lock so concurrent requests
  (e.g. double-clicks or two paired agents creating fleets simultaneously)
  cannot bypass the 3-fleet cap.
  """
  use Ash.Resource.Validation

  alias Regents.Account.Actors.{Human, System}
  alias Regents.Keyfleet.Fleets

  @max_personal_fleets 3
  @advisory_lock_namespace 751_001

  @doc "Maximum active (non-archived) personal fleets one human account may own."
  def max_personal_fleets, do: @max_personal_fleets

  @impl true
  def validate(_changeset, _opts, %{actor: %Human{human_account_id: account_id}}) do
    acquire_owner_lock!(account_id)

    count =
      account_id
      |> Fleets.list_active_personal_for_owner!(actor: %System{})
      |> length()

    if count < @max_personal_fleets do
      :ok
    else
      {:error,
       field: :name,
       message:
         "You already own #{@max_personal_fleets} active personal fleets. Archive one before creating another."}
    end
  end

  def validate(_changeset, _opts, _context) do
    {:error,
     field: :owner_human_account_id,
     message: "sign in with a human account to create a personal fleet"}
  end

  # Intentional Repo escape hatch: Postgres has no row to lock when an owner has
  # 0 active personal fleets yet, so a transaction-scoped advisory lock serializes
  # concurrent creates for the same owner without blocking unrelated accounts.
  defp acquire_owner_lock!(account_id) do
    if Regents.Runtime.repo_started?() and Regents.Repo.in_transaction?() do
      lock_key = :erlang.phash2(account_id, 2_147_483_647)

      Regents.Repo.query!("SELECT pg_advisory_xact_lock($1, $2)", [
        @advisory_lock_namespace,
        lock_key
      ])
    end

    :ok
  end
end
