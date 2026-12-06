defmodule Regents.Checks.Admin do
  @moduledoc """
  The actor is one of the site's admins: the team actor the admin pages act as
  (`Regents.Account.Actors.Admin`), whose account the site's `:admins` setting names.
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
