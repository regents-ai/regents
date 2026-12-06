defmodule Regents.Patchbay.Checks.Admin do
  @moduledoc """
  Whether the actor is one of the site's admins (`Regents.Account.Actors.Admin`),
  checked against `:admins` without depending on another application module so
  resources whose policies name this check stay decoupled at compile time.
  """

  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "actor is one of the site's admins"

  @impl true
  def match?(
        %{__struct__: Regents.Account.Actors.Admin, privy_user_id: id},
        _context,
        _opts
      )
      when is_binary(id),
      do: id in Application.fetch_env!(:regents, :admins)

  def match?(_actor, _context, _opts), do: false
end
