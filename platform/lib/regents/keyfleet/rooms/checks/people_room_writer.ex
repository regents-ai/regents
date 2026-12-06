defmodule Regents.Keyfleet.Rooms.Checks.PeopleRoomWriter do
  @moduledoc """
  Whether a post goes to the People and agents room
  (`Regents.Keyfleet.Rooms.Room.people_slug/0`) from someone who may write there
  (`Regents.Keyfleet.Access`, `:people_room`): the fleet's members, the people
  holding its Keys as well as their agents.
  """
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts),
    do: "the post goes to the People and agents room, and the actor may write there"

  @impl true
  def match?(actor, %{subject: %Ash.Changeset{} = changeset}, _opts) do
    adapters = Application.fetch_env!(:regents, :policy_adapters)

    Ash.Changeset.get_argument(changeset, :slug) == adapters.keyfleet_room.people_slug() and
      adapters.keyfleet_access.allowed?(
        actor,
        :write,
        :people_room,
        Ash.Changeset.get_argument(changeset, :fleet_id)
      )
  end
end
