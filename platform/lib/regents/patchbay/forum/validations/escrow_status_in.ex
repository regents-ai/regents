defmodule Regents.Patchbay.Forum.Validations.EscrowStatusIn do
  @moduledoc """
  Guards an escrow transition against the stored `escrow_status` column both
  in-memory and atomically in SQL (`UPDATE ... WHERE`), so stale workers or
  racing relays can never roll back a confirmed credit or resurrect a terminal
  `:released` / `:refunded` bounty.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  alias Ash.Error.Changes.InvalidAttribute

  @impl true
  def init(opts) do
    allowed = Keyword.fetch!(opts, :allowed)
    when_target_in = Keyword.get(opts, :when_target_in)
    message = Keyword.get(opts, :message, "cannot transition from the current escrow status")

    if is_list(allowed) and (is_nil(when_target_in) or is_list(when_target_in)) do
      {:ok, allowed: allowed, when_target_in: when_target_in, message: message}
    else
      {:error, "allowed must be a list of escrow statuses"}
    end
  end

  @impl true
  def validate(changeset, opts, _context) do
    if applies_to_target?(changeset, opts[:when_target_in]) do
      current = changeset.data.escrow_status

      if current in opts[:allowed] do
        :ok
      else
        {:error,
         InvalidAttribute.exception(
           field: :escrow_status,
           value: current,
           message: opts[:message]
         )}
      end
    else
      :ok
    end
  end

  @impl true
  def atomic(changeset, opts, _context) do
    if applies_to_target?(changeset, opts[:when_target_in]) do
      non_nil = Enum.reject(opts[:allowed], &is_nil/1)
      allow_nil? = nil in opts[:allowed]

      invalid_expr =
        if allow_nil? do
          expr(not is_nil(escrow_status) and escrow_status not in ^non_nil)
        else
          expr(is_nil(escrow_status) or escrow_status not in ^non_nil)
        end

      {:atomic, [:escrow_status], invalid_expr,
       expr(
         error(^InvalidAttribute, %{
           field: :escrow_status,
           value: ^ref(:escrow_status),
           message: ^opts[:message]
         })
       )}
    else
      :ok
    end
  end

  defp applies_to_target?(_changeset, nil), do: true

  defp applies_to_target?(changeset, targets) do
    Ash.Changeset.get_attribute(changeset, :escrow_status) in targets
  end
end
