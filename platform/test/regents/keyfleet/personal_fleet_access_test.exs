defmodule Regents.Keyfleet.PersonalFleetAccessTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Access, Fleets, Keys, Projects, Rooms}
  alias Regents.Keyfleet.Graph.Checks.KeyActor
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Keyfleet.RouteCatalog
  alias RegentsWeb.NotFoundError

  setup_all do
    GoldenPathDB.ensure_started!()
  end

  test "a newly created personal workspace belongs only to its owner, until archived" do
    owner = %Human{human_account_id: System.unique_integer([:positive])}
    outsider = %Human{human_account_id: owner.human_account_id + 1}
    route = "/keyfleet/personal/:slug/projects/:project"

    assert {:error, :checked} =
             Regents.Repo.transaction(fn ->
               fleet = Fleets.create_personal_fleet!(%{name: "Private lab"}, actor: owner)
               params = %{"slug" => fleet.slug, "project" => "general"}

               assert RouteCatalog.fetch!(route, params, owner).fleet_id == fleet.id
               assert Access.member?(owner, fleet.id)
               assert %{token_id: 1} = Keys.identity(owner, fleet.id)
               assert [%{token_id: 1, ownership_epoch: 1}] = Keys.held_keys(owner, fleet.id)
               assert %{slug: "general"} = Rooms.get_room!(fleet.id, "general", actor: owner)

               # Personal Fleet's `general` project starts active and held by Key 1 so workspace
               # writes, Playbook Step 3, and YukonSprint work immediately without 409 project_archived.
               assert {:ok, %Projects.Project{name: "general", state: :active, key: 1}} =
                        Projects.open(fleet.id, "general")

               assert {:ok, %{auth: %{chain_block: nil, key: %{token_id: 1}}}} =
                        KeyActor.command(owner, fleet.id, 1, "new-task", 5_000)

               for visitor <- [nil, outsider] do
                 assert_raise NotFoundError, fn -> RouteCatalog.fetch!(route, params, visitor) end
                 refute Access.allowed?(visitor, :read, :people_room, fleet.id)
                 assert [] = Keys.held_keys(visitor, fleet.id)

                 assert {:error,
                         %Ash.Error.Invalid{
                           errors: [%Regents.Keyfleet.Graph.Errors.UnknownFleetError{}]
                         }} =
                          Rooms.list_rooms(fleet.id, actor: visitor)

                 assert {:error, %Regents.Keyfleet.Graph.Errors.NotKeyHolderError{}} =
                          KeyActor.command(visitor, fleet.id, 1, "new-task", 5_000)
               end

               Fleets.archive_personal_fleet!(fleet, actor: owner)
               assert_raise NotFoundError, fn -> RouteCatalog.fetch!(route, params, owner) end
               refute Access.member?(owner, fleet.id)

               # Archiving an already-archived fleet is cleanly rejected.
               archived = Fleets.get_fleet!(fleet.id, actor: %Regents.Account.Actors.System{})
               assert is_nil(archived.slug)
               assert is_nil(archived.path)
               assert {:error, _} = Fleets.archive_personal_fleet(archived, actor: owner)

               # Recreating a fleet with the exact same name after archiving reuses
               # the clean URL slug/path and disambiguates the machine id cleanly.
               recreated = Fleets.create_personal_fleet!(%{name: "Private lab"}, actor: owner)
               assert recreated.slug == fleet.slug
               assert recreated.path == fleet.path
               assert recreated.id != fleet.id
               assert String.starts_with?(recreated.id, fleet.id <> "_")

               assert {:ok, %Projects.Project{name: "general", state: :active, key: 1}} =
                        Projects.open(recreated.id, "general")

               Regents.Repo.rollback(:checked)
             end)
  end

  test "duplicate active personal fleet slug returns a clean Ash validation error" do
    owner = %Human{human_account_id: 8_000_000 + System.unique_integer([:positive])}

    try do
      fleet = Fleets.create_personal_fleet!(%{name: "Dup Lab"}, actor: owner)

      assert {:error, %Ash.Error.Invalid{} = err} =
               Fleets.create_personal_fleet(%{name: "Dup Lab"}, actor: owner)

      assert Exception.message(err) =~ "already in use by another personal fleet"

      Fleets.archive_personal_fleet!(fleet, actor: owner)
    after
      Regents.Repo.query!(
        "DELETE FROM keyfleet_app.rooms WHERE fleet_id IN (SELECT id FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1)",
        [owner.human_account_id]
      )

      Regents.Repo.query!(
        "DELETE FROM keyfleet_app.projects WHERE fleet_id IN (SELECT id FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1)",
        [owner.human_account_id]
      )

      Regents.Repo.query!(
        "DELETE FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1",
        [owner.human_account_id]
      )
    end
  end

  test "batched Quotas.usage_summaries/1 isolates underscore fleet ids and clamps long slugs" do
    alias Regents.Account.Actors.System, as: SystemActor
    alias Regents.Keyfleet.Code
    alias Regents.Keyfleet.Fleets.Quotas

    owner = %Human{human_account_id: 9_876_543_210 + System.unique_integer([:positive])}

    assert {:error, :checked} =
             Regents.Repo.transaction(fn ->
               long_slug = String.duplicate("a", 50)

               fleet =
                 Fleets.create_personal_fleet!(
                   %{name: "Lab Alpha", slug: long_slug},
                   actor: owner
                 )

               assert byte_size(fleet.slug) <= 63
               assert byte_size(fleet.id) <= 63
               refute String.ends_with?(fleet.slug, "-")
               refute String.ends_with?(fleet.id, "_")

               # Record two real repos for this fleet plus a decoy that differs only
               # at underscore positions (which SQL LIKE '%_%' used to match falsely).
               decoy_id = String.replace(fleet.id, "_", "x")
               Code.record_repository!(fleet.id, "owner", actor: %SystemActor{})
               Code.record_repository!(fleet.id <> "-extra", "owner", actor: %SystemActor{})
               Code.record_repository!(decoy_id <> "-decoy", "owner", actor: %SystemActor{})

               summaries = Quotas.usage_summaries([fleet])
               assert summaries[fleet.id].code_repos_used == 2
               assert summaries[fleet.id].code_repos_limit == 3

               Regents.Repo.rollback(:checked)
             end)
  end
end
