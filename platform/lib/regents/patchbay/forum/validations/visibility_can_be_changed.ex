defmodule Regents.Patchbay.Forum.Validations.VisibilityCanBeChanged do
  @moduledoc """
  Protects canonical incident threads, CLI `/errors/<code>` help targets, and
  threads carrying live escrowed bounties from being hidden (`:quarantined`) or
  removed (`:redacted`). Restoring visibility to `:published` is always allowed.

  Enforced both in-memory and atomically in SQL (`UPDATE ... WHERE`), matching
  `Report :set_visibility`'s `require_atomic?(true)` contract.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  alias Ash.Error.Changes.InvalidAttribute
  alias Regents.Patchbay.Forum.Types.EscrowStatus

  @held_statuses EscrowStatus.held_statuses()

  @incident_message "canonical incident threads cannot be hidden or removed"
  @error_link_message "error help targets cannot be hidden or removed"
  @bounty_message "threads with live escrowed bounties cannot be hidden or removed"

  @doc "Protected visibility refusal messages, for moderation UI presentation."
  @spec messages() :: [String.t()]
  def messages, do: [@incident_message, @error_link_message, @bounty_message]

  @impl true
  def validate(changeset, _opts, _context) do
    case hiding_target(changeset) do
      nil -> :ok
      target -> check_record(changeset.data, target)
    end
  end

  @impl true
  def atomic(changeset, _opts, _context) do
    case hiding_target(changeset) do
      nil ->
        :ok

      target ->
        link_ids = error_link_ids()

        checks = [
          {:atomic, [:visibility, :incident], expr(not is_nil(incident)),
           expr(
             error(^InvalidAttribute, %{
               field: :visibility,
               value: ^target,
               message: ^@incident_message
             })
           )},
          {:atomic, [:visibility, :escrow_status],
           expr(not is_nil(escrow_status) and escrow_status in ^@held_statuses),
           expr(
             error(^InvalidAttribute, %{
               field: :visibility,
               value: ^target,
               message: ^@bounty_message
             })
           )}
        ]

        if link_ids == [] do
          checks
        else
          checks ++
            [
              {:atomic, [:visibility, :id], expr(id in ^link_ids),
               expr(
                 error(^InvalidAttribute, %{
                   field: :visibility,
                   value: ^target,
                   message: ^@error_link_message
                 })
               )}
            ]
        end
    end
  end

  defp check_record(record, target) do
    cond do
      not is_nil(record.incident) ->
        refuse(target, @incident_message)

      record.id in error_link_ids() ->
        refuse(target, @error_link_message)

      record.escrow_status in @held_statuses ->
        refuse(target, @bounty_message)

      true ->
        :ok
    end
  end

  defp hiding_target(changeset) do
    case Ash.Changeset.get_attribute(changeset, :visibility) do
      target when target in [:quarantined, :redacted] -> target
      _other -> nil
    end
  end

  defp error_link_ids do
    :regents
    |> Application.get_env(:error_links, %{})
    |> Map.values()
    |> Enum.filter(&match?({:ok, _}, Ecto.UUID.cast(&1)))
    |> Enum.uniq()
  end

  defp refuse(target, message) do
    {:error,
     InvalidAttribute.exception(
       field: :visibility,
       value: target,
       message: message
     )}
  end
end
