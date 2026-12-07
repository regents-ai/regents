defmodule RegentsWeb.ReturnBriefAndWalletToolsTest do
  use ExUnit.Case, async: true

  alias Regents.Account.Actors.{Agent, ConnectedApp}
  alias RegentsWeb.AgentTools.{Account, Portfolio, Public, ReturnBrief}

  @wallet "0x0000000000000000000000000000000000000001"

  test "every recommendation includes runnable instructions and unavailable data stays unknown" do
    missing = {:error, :unavailable}
    brief = ReturnBrief.digest(missing, %{status: "unavailable"}, missing)
    assert brief.staking == %{status: "unavailable"}
    assert brief.keyfleet == %{status: "unavailable"}
    assert brief.recommended_cadence == "daily"

    assert [%{cli: "regents overview --json", mcp: mcp, webmcp: web}] =
             brief.next_actions

    assert %{tool: "regents_account_overview", arguments: %{}} = web
    assert Map.delete(mcp, :endpoint) == web
  end

  test "an available claim increases cadence; an unknown amount never suggests signing" do
    points = %{open_daily_actions: [%{site: "Keyfleet", label: "Check in"}]}
    stake = {:ok, %{position: %{wallet_claimable_usdc: "5"}, claims: %{"claim_usdc" => nil}}}
    brief = ReturnBrief.digest({:error, :unavailable}, points, stake)
    assert brief.recommended_cadence == "every_6h"

    assert Enum.map(brief.next_actions, & &1.webmcp.tool) ==
             ~w(regents_stake_position account_points regents_account_overview)
  end

  test "a fleet recommendation binds the same fleet to each transport's own input schema" do
    overview = %{
      keyfleet: %{status: "ready", needs_attention: true, primary_fleet_id: "regents_club"},
      next_steps: [],
      account: %{},
      patchbay: %{},
      techtree: %{},
      autolaunch: %{}
    }

    brief = ReturnBrief.digest({:ok, overview}, %{}, {:error, :unavailable})
    assert [fleet, _overview] = brief.next_actions
    assert fleet.cli == "regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=regents_club --json"
    assert fleet.mcp.arguments == %{input: %{fleet_id: "regents_club"}}
    assert fleet.webmcp.arguments == %{fleet_id: "regents_club"}
  end

  test "missing product and wallet readings omit counts, amounts and follow-ups" do
    missing = %{status: "unavailable"}

    fleet =
      Map.merge(missing, %{idle_keys_count: 0, needs_attention: true, primary_fleet_id: "old"})

    overview = %{
      next_steps: [],
      keyfleet: fleet,
      account: %{paired_agents_status: "unavailable", paired_agents_count: 0},
      autolaunch: Map.put(missing, :bids_count, 0),
      patchbay: Map.put(missing, :posts_count, 0),
      techtree: %{status: "ready", projects_count: 0}
    }

    stake =
      {:ok,
       %{position: %{wallet_claimable_usdc: "0"}, claims: %{"claim_usdc" => :chain_unavailable}}}

    brief = ReturnBrief.digest({:ok, overview}, missing, stake)
    assert brief.keyfleet == missing
    assert brief.paired_agents == missing
    assert brief.highlights.autolaunch == missing
    assert brief.highlights.patchbay == missing
    assert brief.highlights.techtree == %{status: "ready", projects_count: 0}
    assert brief.staking == missing
    assert brief.recommended_cadence == "daily"
    assert [%{webmcp: %{tool: "regents_account_overview"}}] = brief.next_actions
    assert :regents_return_brief in RegentsWeb.McpConnectors.allowed_tools(:workspace)
  end

  test "staked value accepts observed decimals and rejects nonfinite readings" do
    alias Regents.Stake.Facts

    assert Decimal.equal?(
             Facts.locked_value(%{total_staked: "10", regent_price_usd: 0.25}),
             Decimal.new("2.5")
           )

    assert Decimal.equal?(
             Facts.locked_value(%{total_staked: 0, regent_price_usd: Decimal.new("0.25")}),
             0
           )

    for invalid <- [nil, "NaN", "Infinity", "-Infinity", Decimal.new("NaN"), :unavailable] do
      refute Facts.locked_value(%{total_staked: invalid, regent_price_usd: "1"})
      refute Facts.locked_value(%{total_staked: "1", regent_price_usd: invalid})
    end
  end

  test "connected apps may read public data; private actions require current pairing" do
    connected_app = %ConnectedApp{principal: %{subject: "test"}}

    signed = %Agent{
      wallet_address: @wallet,
      chain_id: 8453,
      verification_method: :eoa_recovery,
      audience: "regents"
    }

    assert Ash.can?({Public, :products}, connected_app)
    assert Ash.can?({Account, :whoami}, signed)
    refute Ash.can?({Account, :return_brief}, signed)
    refute Ash.can?({Account, :return_brief}, connected_app)
    refute Ash.can?({Account, :account_connections}, nil)
  end

  test "the shared MCP validator checks argument envelopes, JSON types and action constraints" do
    resource = Account
    action = Ash.Resource.Info.action(resource, :stake_prepare_steps)
    tool = %AshAi.Tool{resource: resource, action: action, domain: RegentsWeb.AgentTools}
    input = %{"input" => %{"action" => "unstake", "amount" => "2.5"}}
    assert {:ok, ^input} = RegentsWeb.McpInputCheck.check(tool, input, %{})

    nullable = %{"input" => %{"action" => "claim_usdc", "amount" => nil}}
    assert {:ok, ^nullable} = RegentsWeb.McpInputCheck.check(tool, nullable, %{})

    for malformed <- [
          nil,
          [],
          %{"input" => nil},
          %{"input" => false},
          %{"wrong" => %{}},
          %{"input" => %{"action" => nil}},
          %{"input" => %{"action" => true}},
          %{"input" => %{"action" => "pay"}},
          %{"input" => %{"action" => "stake", "amount" => "1e30"}}
        ] do
      assert {:error, json} = RegentsWeb.McpInputCheck.check(tool, malformed, %{})
      assert %{"error" => %{"code" => "invalid_request"}} = Jason.decode!(json)
    end
  end

  test "unsigned instructions are scoped to the paired wallet and the requested operation" do
    actor = %{beneficiary_wallet_address: @wallet}

    assert {:ok, %{signer: @wallet, chain_id: 8453, steps: [withdraw]}} =
             Portfolio.stake_steps(%{action: "unstake", amount: "1"}, actor)

    wallet_steps =
      Regents.Stake.Steps.steps(@wallet, nil, %{action: "unstake", amount: "1", for_other: false})

    assert withdraw == Enum.find(wallet_steps, &(&1.step == "unstake"))
    assert withdraw.step == "unstake"
    assert withdraw.value == "0x0"
    assert String.starts_with?(withdraw.data, "0x")
    assert {:error, _} = Portfolio.stake_steps(%{action: "stake", amount: "0"}, actor)

    assert {:error, _} =
             Portfolio.stake_steps(%{action: "claim_usdc"}, %{beneficiary_wallet_address: nil})

    assert {:error, _} =
             Portfolio.redeem_steps(%{collection: "animata_i", token_id: "1000"}, actor)

    assert {:ok, %{steps: steps}} =
             Portfolio.redeem_steps(%{collection: "animata_i", token_id: "999"}, actor)

    assert steps == Regents.Redeem.Steps.steps(%{collection: "animata_i", token_id: "999"})

    assert Enum.map(steps, & &1.step) ==
             ~w(approve_nft_collection approve_exact_usdc redeem claim)
  end
end
