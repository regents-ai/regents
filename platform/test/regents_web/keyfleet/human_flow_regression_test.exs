defmodule RegentsWeb.Keyfleet.HumanFlowRegressionTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Fleets, Keys, Rooms}
  alias Regents.Keyfleet.Rooms.Validations.IssuedKey
  alias Regents.Test.GoldenPathDB

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  test "synthetic_personal_wallet/1 always emits lowercase 40-hex-char EVM address even for hex A-F account IDs" do
    for id <- [10, 15, 26, 255, 43_981, 0xABCDEF] do
      wallet = Keys.synthetic_personal_wallet(id)

      assert wallet =~ ~r/\A0x[0-9a-f]{40}\z/,
             "Expected lowercase hex wallet for #{id}, got #{wallet}"

      actor = %Human{human_account_id: id, wallet_addresses: []}
      assert Rooms.sender_wallets(actor) == [wallet]
    end
  end

  test "IssuedKey validation permits Key 1 on Personal and Influencer Fleets and refuses unissued Keys" do
    for {fleet_id, token_id} <- [{"pf_demo", 1}, {"inf_creator", 1}] do
      changeset =
        Ash.Changeset.for_create(
          Regents.Keyfleet.Rooms.Mute,
          :mute,
          %{fleet_id: fleet_id, token_id: token_id},
          actor: %Human{human_account_id: 10, wallet_addresses: []}
        )

      assert :ok == IssuedKey.validate(changeset, [], %{})
    end

    for {fleet_id, token_id} <- [{"pf_demo", 2}, {"inf_creator", 42_000}] do
      bad =
        Ash.Changeset.for_create(
          Regents.Keyfleet.Rooms.Mute,
          :mute,
          %{fleet_id: fleet_id, token_id: token_id},
          actor: %Human{human_account_id: 10, wallet_addresses: []}
        )

      assert {:error, _} = IssuedKey.validate(bad, [], %{})
    end
  end

  test "Keys.held_summary/3 recognizes Personal Fleet owners even without a linked wallet" do
    GoldenPathDB.in_rollback(fn ->
      account = GoldenPathDB.seed_human_account()
      actor = %Human{human_account_id: account.id, wallet_addresses: []}

      {:ok, fleet} =
        Fleets.create_personal_fleet(%{name: "Held Summary Regression"}, actor: actor)

      assert %{first: 1, token_ids: [1], count: 1} = Keys.held_summary(actor, fleet.id, 5)
    end)
  end
end
