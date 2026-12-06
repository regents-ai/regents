defmodule Regents.A2A.Validations.NotTerminalState do
  @moduledoc """
  Atomic Ash validation ensuring an A2A task is not already in a terminal state.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  @terminal_states [:completed, :failed, :canceled, :rejected]

  @impl true
  def init(opts) do
    if is_binary(opts[:message]) do
      {:ok, opts}
    else
      {:error, "message must be a string"}
    end
  end

  @impl true
  def validate(changeset, opts, _context) do
    if changeset.data.state in @terminal_states do
      {:error, field: :state, message: opts[:message]}
    else
      :ok
    end
  end

  @impl true
  def atomic(_changeset, opts, _context) do
    message = opts[:message]

    {:atomic, [:state], expr(state in ^@terminal_states),
     expr(
       error(Ash.Error.Changes.InvalidAttribute, %{
         field: :state,
         value: state,
         message: ^message
       })
     )}
  end
end
