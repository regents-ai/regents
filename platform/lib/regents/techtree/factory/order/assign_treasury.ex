defmodule Regents.Techtree.Factory.Order.AssignTreasury do
  @moduledoc false
  use Ash.Resource.Change

  alias Regents.Techtree.Factory.PilotInvoice

  @impl true
  def change(changeset, _opts, _context) do
    case PilotInvoice.treasury() do
      treasury when is_binary(treasury) ->
        Ash.Changeset.force_change_attribute(changeset, :treasury_wallet, treasury)

      _ ->
        changeset
    end
  end

  @impl true
  def atomic(_changeset, _opts, _context) do
    case PilotInvoice.treasury() do
      treasury when is_binary(treasury) -> {:atomic, %{treasury_wallet: treasury}}
      _ -> :ok
    end
  end
end
