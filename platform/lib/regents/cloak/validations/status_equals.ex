defmodule Regents.Cloak.Validations.StatusEquals do
  @moduledoc """
  Atomic Ash validation ensuring the current row's `status` equals an expected
  state inside the SQL `UPDATE`, preventing double-approval or double-consume races.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  alias Ash.Error.Changes.InvalidAttribute

  @impl true
  def init(opts) do
    expected = Keyword.fetch!(opts, :expected)
    message = Keyword.fetch!(opts, :message)

    if is_binary(expected) and is_binary(message) do
      {:ok, expected: expected, message: message}
    else
      {:error, "expected and message must be strings"}
    end
  end

  @impl true
  def validate(changeset, opts, _context) do
    if changeset.data.status == opts[:expected] do
      :ok
    else
      {:error,
       InvalidAttribute.exception(
         field: :status,
         value: changeset.data.status,
         message: opts[:message]
       )}
    end
  end

  @impl true
  def atomic(_changeset, opts, _context) do
    expected = opts[:expected]
    message = opts[:message]

    {:atomic, [:status], expr(status != ^expected),
     expr(
       error(^InvalidAttribute, %{
         field: :status,
         value: status,
         message: ^message
       })
     )}
  end
end
