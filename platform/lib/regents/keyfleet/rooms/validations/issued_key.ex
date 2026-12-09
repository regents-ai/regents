defmodule Regents.Keyfleet.Rooms.Validations.IssuedKey do
  @moduledoc """
  The request names a key its fleet has issued, as far as the fleet's key
  history has been read. Keys are numbered from 1 in the order they are sold
  and never burned, so every number up to the highest one read is a key. A key
  sold moments ago is refused as unknown until its sale has been read.

  The key is the `token_id` argument, or the one `argument:` names, which may
  hold a list of keys; the first one not issued is refused. A changeset may
  name the fleet and the key as the record's own fields instead.
  """
  use Ash.Resource.Validation

  alias Regents.Keyfleet.Rooms.Errors.KeyUnknownError

  @impl true
  def supports(_opts), do: [Ash.Changeset, Ash.Query]

  @impl true
  def validate(input, opts, _context) do
    fleet_id = Ash.Subject.get_argument_or_attribute(input, :fleet_id)

    token_ids =
      Ash.Subject.get_argument_or_attribute(input, Keyword.get(opts, :argument, :token_id))

    case first_unissued(fleet_id, List.wrap(token_ids)) do
      nil -> :ok
      token_id -> {:error, KeyUnknownError.exception(fleet_id: fleet_id, token_id: token_id)}
    end
  end

  defp first_unissued("inf_" <> _ = fleet_id, token_ids) do
    Enum.find(token_ids, fn token_id ->
      not (is_integer(token_id) and
             Regents.Keyfleet.Keys.influencer_token_issued?(fleet_id, token_id))
    end)
  end

  defp first_unissued(fleet_id, token_ids) do
    max_issued = max_issued_key(fleet_id)
    Enum.find(token_ids, &(&1 < 1 or &1 > max_issued))
  end

  defp max_issued_key("pf_" <> _), do: 1

  defp max_issued_key(fleet_id) do
    {:ok, minted} = Regents.Keyfleet.Chain.minted(fleet_id)
    minted
  end
end
