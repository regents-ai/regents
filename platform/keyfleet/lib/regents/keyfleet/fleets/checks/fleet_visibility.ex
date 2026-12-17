defmodule Regents.Keyfleet.Fleets.Checks.FleetVisibility do
  @moduledoc """
  Ash filter policy check enforcing private-fleet isolation:

    * `%System{}` sees every fleet.
    * `%Human{human_account_id: id}` sees public fleets plus their own personal fleets.
    * `%Agent{pairing: %Human{human_account_id: id}}` sees public fleets plus
      the personal fleets owned by the person they are paired with.
    * Everyone else (anonymous visitors, unpaired agents, other humans) sees
      ONLY `visibility == :public` fleets.
  """
  use Ash.Policy.FilterCheck

  import Ash.Expr

  @impl true
  def describe(_opts), do: "fleet is public or owned by the actor (or their paired person)"

  @impl true
  def filter(%{__struct__: Regents.Account.Actors.System}, _authorizer, _opts), do: true

  def filter(
        %{__struct__: Regents.Account.Actors.Human, human_account_id: id},
        _authorizer,
        _opts
      )
      when is_integer(id),
      do: expr(visibility == :public or owner_human_account_id == ^id)

  def filter(
        %{
          __struct__: Regents.Account.Actors.Agent,
          pairing: %{__struct__: Regents.Account.Actors.Human, human_account_id: id}
        },
        _authorizer,
        _opts
      )
      when is_integer(id),
      do: expr(visibility == :public or owner_human_account_id == ^id)

  def filter(_other, _authorizer, _opts), do: expr(visibility == :public)
end
