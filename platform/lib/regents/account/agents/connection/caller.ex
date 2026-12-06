defmodule Regents.Account.Agents.Connection.Caller do
  @moduledoc """
  Holds for an app its person connected here, whether it calls as itself
  (`Regents.Account.Actors.ConnectedApp`) or, once its identity is paired, as
  that agent (`Regents.Account.Actors.Agent` with its `connection`).
  """

  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "the actor is an app its person connected here"

  @impl true
  def match?(%{__struct__: Regents.Account.Actors.ConnectedApp}, _context, _opts), do: true

  def match?(%{__struct__: Regents.Account.Actors.Agent, connection: %{}}, _context, _opts),
    do: true

  def match?(_actor, _context, _opts), do: false
end
