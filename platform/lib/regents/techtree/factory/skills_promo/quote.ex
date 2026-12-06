defmodule Regents.Techtree.Factory.SkillsPromo.Quote do
  @moduledoc false
  use Ash.Resource.Change

  alias Regents.Techtree.Factory.SkillsPromo

  @impl true
  def change(changeset, _opts, context), do: SkillsPromo.quote(changeset, context)

  @impl true
  def atomic(changeset, _opts, _context) do
    case SkillsPromo.quote_attributes(changeset) do
      {:ok, atomics} ->
        {:atomic, atomics}

      {:error, field, message} ->
        {:error, Ash.Error.Changes.InvalidAttribute.exception(field: field, message: message)}
    end
  end
end
