defmodule Regents.Keyfleet.Trading.Changes.StampActorKey do
  @moduledoc """
  Resolves the acting Key (`token_id`, `author_wallet`, `acting_agent_wallet`,
  `beneficiary_privy_user_id`) from the calling actor (`Human` or paired `Agent`)
  on Trading Fleet creates and updates.
  """
  use Ash.Resource.Change

  alias Regents.Account.Actors.Agent
  alias Regents.Keyfleet.Keys

  @impl true
  def change(changeset, opts, %{actor: actor}) do
    key_field = Keyword.get(opts, :key_field, :token_id)
    wallet_field = Keyword.get(opts, :wallet_field, :author_wallet)
    stamp_agent_wallet? = Keyword.get(opts, :stamp_agent_wallet?, true)

    fleet_id =
      Ash.Changeset.get_attribute(changeset, :fleet_id) || Map.get(changeset.data, :fleet_id)

    case Keys.identity(actor, fleet_id) do
      %{token_id: token_id, wallet: wallet} ->
        attrs =
          %{key_field => token_id}
          |> maybe_put(wallet_field, wallet)
          |> maybe_put_agent_fields(actor, stamp_agent_wallet?)

        Ash.Changeset.force_change_attributes(changeset, attrs)

      nil ->
        Ash.Changeset.add_error(changeset,
          field: key_field,
          message: "must hold a Key (or be paired with a Key holder) in this fleet"
        )
    end
  end

  defp maybe_put(map, nil, _val), do: map
  defp maybe_put(map, field, val), do: Map.put(map, field, val)

  defp maybe_put_agent_fields(map, %Agent{wallet_address: wallet}, true) do
    Map.put(map, :acting_agent_wallet, wallet)
  end

  defp maybe_put_agent_fields(map, _actor, _stamp?), do: map
end
