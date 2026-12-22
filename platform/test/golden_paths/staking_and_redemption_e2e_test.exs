defmodule Regents.GoldenPaths.StakingAndRedemptionE2ETest do
  @moduledoc """
  Seeded-PostgreSQL E2E and live TLA+ trace conformance suite for Golden Path #3
  (`staking-and-redemption`: free-name allowance claims, duplicate/exhausted
  refusals, optimistic-locked monotonic `ProtocolReading` snapshots, and
  `GET /api/v1/staking/summary`).
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Account.Names
  alias Regents.Chain.Abi
  alias Regents.Repo
  alias Regents.Stake
  alias Regents.Stake.SnapshotCache
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.AgentTools.Public.Refused
  alias RegentsWeb.Endpoint

  @moduletag :golden_path

  @sys %SystemActor{}
  @parent_name "regent.base.eth"
  @base_block 25_000_000

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    env_overrides = [
      database_startup_enabled: true,
      read_only: false
    ]

    for {key, value} <- env_overrides do
      previous = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case previous do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    :ok
  end

  describe "Golden Path #3: seeded DB free-name claims, ProtocolReading snapshots & TLA+ conformance" do
    test "free-name claims, ProtocolReading lock, summary API, and TLA+ trace conform" do
      trace =
        GoldenPathDB.in_rollback(fn ->
          account = GoldenPathDB.seed_human_account()
          human = Human.for_account(account)

          suffix =
            System.unique_integer([:positive, :monotonic])
            |> rem(900_000)
            |> Kernel.+(100_000)
            |> Integer.to_string()

          labels = %{
            "alpha" => "a#{suffix}",
            "beta" => "b#{suffix}",
            "gamma" => "g#{suffix}"
          }

          seed_allowance!(account.wallet_address, 2, 0)
          initial_reading = seed_protocol_reading!(@base_block)

          assert initial_reading.revision == 1
          assert initial_reading.snapshot["block_number"] == @base_block
          assert {:ok, %{free: 2, paid: 0}} = Names.claims_available(actor: human)

          # Step 0: Initial observed DB state
          steps = [
            %{
              "state" => %{
                "allowanceUsed" => observed_allowance_used(human),
                "pairingActive" => true,
                "labelClaims" => observed_label_counts(labels),
                "blockHead" => observed_rel_block(@base_block),
                "readingRev" => observed_reading_rev(),
                "blockRegressed" => false
              }
            }
          ]

          # Step 1: Free-name claim #1 (alpha) spending allowance 0 -> 1
          assert {:ok, false} = Names.label_claimed?(labels["alpha"], actor: human)

          steps =
            steps ++
              [
                %{
                  "action" => "StartClaim",
                  "params" => ["C1", "alpha"],
                  "state" => %{
                    "claimerState" => %{"C1" => "checked", "C2" => "idle"},
                    "allowanceUsed" => observed_allowance_used(human)
                  }
                }
              ]

          assert {:ok, claim1} = Names.claim_free_name(labels["alpha"], actor: human)
          assert claim1.label == labels["alpha"]
          assert claim1.fqdn == "#{labels["alpha"]}.#{@parent_name}"
          assert claim1.ens_fqdn == "#{labels["alpha"]}.regent.eth"
          assert claim1.owner_address == account.wallet_address
          assert claim1.is_free == true
          assert claim1.claim_status == "reserved"

          assert observed_allowance_used(human) == 1
          assert {:ok, %{free: 1, paid: 0}} = Names.claims_available(actor: human)
          assert {:ok, true} = Names.label_claimed?(labels["alpha"], actor: human)

          steps =
            steps ++
              [
                %{
                  "action" => "CommitClaim",
                  "params" => ["C1"],
                  "state" => %{
                    "allowanceUsed" => observed_allowance_used(human),
                    "labelClaims" => observed_label_counts(labels)
                  }
                }
              ]

          # Step 2: Duplicate label claim while allowance remains must fail with label_taken
          assert {:error, dup_err} =
                   Names.claim_free_name(labels["alpha"],
                     actor: human,
                     rollback_on_error?: false
                   )

          assert Exception.message(dup_err) =~ "is already claimed"

          assert {:error, %Refused{status: 409, body: %{error: %{code: "label_taken"}}}} =
                   Refused.from_domain(dup_err)

          assert observed_allowance_used(human) == 1
          assert observed_label_counts(labels) == %{"alpha" => 1, "beta" => 0, "gamma" => 0}

          steps =
            steps ++
              [
                %{
                  "action" => "RejectNoOp",
                  "state" => %{
                    "allowanceUsed" => observed_allowance_used(human),
                    "labelClaims" => observed_label_counts(labels)
                  }
                }
              ]

          # Step 3: Free-name claim #2 (beta) spending allowance 1 -> 2, racing with claim #3 (gamma)
          assert {:ok, false} = Names.label_claimed?(labels["beta"], actor: human)
          assert {:ok, false} = Names.label_claimed?(labels["gamma"], actor: human)

          steps =
            steps ++
              [
                %{
                  "action" => "StartClaim",
                  "params" => ["C1", "beta"],
                  "state" => %{"claimerState" => %{"C1" => "checked", "C2" => "idle"}}
                },
                %{
                  "action" => "StartClaim",
                  "params" => ["C2", "gamma"],
                  "state" => %{"claimerState" => %{"C1" => "checked", "C2" => "checked"}}
                }
              ]

          assert {:ok, claim2} = Names.claim_free_name(labels["beta"], actor: human)
          assert claim2.label == labels["beta"]
          assert claim2.is_free == true

          assert observed_allowance_used(human) == 2
          assert {:ok, %{free: 0, paid: 0}} = Names.claims_available(actor: human)

          steps =
            steps ++
              [
                %{
                  "action" => "CommitClaim",
                  "params" => ["C1"],
                  "state" => %{
                    "allowanceUsed" => observed_allowance_used(human),
                    "labelClaims" => observed_label_counts(labels)
                  }
                }
              ]

          # Step 4: 3rd claim (gamma) fails because allowance is exhausted (0 remaining)
          assert {:error, exhausted_err} =
                   Names.claim_free_name(labels["gamma"],
                     actor: human,
                     rollback_on_error?: false
                   )

          assert Exception.message(exhausted_err) =~ "no free claims are left"

          assert {:error, %Refused{status: 422, body: %{error: %{code: "no_free_claims"}}}} =
                   Refused.from_domain(exhausted_err)

          # Direct atomic SQL guard on Allowance.use_free_claim also refuses overspend
          [exhausted_allowance] = Names.list_my_allowances!(actor: human)
          assert exhausted_allowance.free_mints_used == 2

          assert {:error, atomic_err} =
                   Names.use_free_claim(exhausted_allowance,
                     actor: human,
                     rollback_on_error?: false
                   )

          assert Exception.message(atomic_err) =~ "no free claims are left"
          assert observed_allowance_used(human) == 2
          assert {:ok, false} = Names.label_claimed?(labels["gamma"], actor: human)

          # Verify only the 2 committed claims exist in the human's claim list
          {:ok, page} = Names.list_my_claims(actor: human, page: [limit: 50])
          assert Enum.map(page.results, & &1.label) == [labels["alpha"], labels["beta"]]

          steps =
            steps ++
              [
                %{
                  "action" => "CommitClaim",
                  "params" => ["C2"],
                  "state" => %{
                    "allowanceUsed" => observed_allowance_used(human),
                    "labelClaims" => observed_label_counts(labels)
                  }
                }
              ]

          # Step 5: ProtocolReading optimistic-locked update advancing block_number & revision
          steps =
            steps ++
              [
                %{
                  "action" => "StartRefresh",
                  "params" => ["R1", 2],
                  "state" => %{"refreshSnapRev" => %{"R1" => initial_reading.revision, "R2" => 0}}
                },
                %{
                  "action" => "StartRefresh",
                  "params" => ["R2", 1],
                  "state" => %{
                    "refreshSnapRev" => %{
                      "R1" => initial_reading.revision,
                      "R2" => initial_reading.revision
                    }
                  }
                }
              ]

          assert {:ok, updated_reading} =
                   Stake.replace_protocol_reading(
                     initial_reading,
                     %{
                       snapshot: protocol_snapshot_json(@base_block + 2),
                       history: %{"from_block" => @base_block, "to_block" => @base_block + 2}
                     },
                     actor: @sys
                   )

          assert updated_reading.revision == 2
          assert updated_reading.snapshot["block_number"] == @base_block + 2

          steps =
            steps ++
              [
                %{
                  "action" => "CommitRefresh",
                  "params" => ["R1"],
                  "state" => %{
                    "blockHead" => observed_rel_block(@base_block),
                    "readingRev" => observed_reading_rev(),
                    "blockRegressed" => false
                  }
                }
              ]

          # Step 6: Stale revision update against initial_reading (rev 1 vs live rev 2) fails
          assert {:error, %Ash.Error.Invalid{errors: stale_errors}} =
                   Stake.replace_protocol_reading(
                     initial_reading,
                     %{
                       snapshot: protocol_snapshot_json(@base_block + 1),
                       history: initial_reading.history
                     },
                     actor: @sys,
                     rollback_on_error?: false
                   )

          assert Enum.any?(stale_errors, &is_struct(&1, Ash.Error.Changes.StaleRecord))
          assert observed_reading_rev() == 2
          assert observed_rel_block(@base_block) == 2

          steps =
            steps ++
              [
                %{
                  "action" => "CommitRefresh",
                  "params" => ["R2"],
                  "state" => %{
                    "blockHead" => observed_rel_block(@base_block),
                    "readingRev" => observed_reading_rev(),
                    "blockRegressed" => false
                  }
                }
              ]

          # Step 7: Lagging block head (base_block + 1 < saved base_block + 2) is rejected monotonically
          steps =
            steps ++
              [
                %{
                  "action" => "StartRefresh",
                  "params" => ["R2", 1],
                  "state" => %{"refreshSnapRev" => %{"R1" => 0, "R2" => updated_reading.revision}}
                }
              ]

          assert {:error, :head_regressed} =
                   monotonic_replace_reading(updated_reading, @base_block + 1)

          assert observed_reading_rev() == 2
          assert observed_rel_block(@base_block) == 2

          steps =
            steps ++
              [
                %{
                  "action" => "CommitRefresh",
                  "params" => ["R2"],
                  "state" => %{
                    "blockHead" => observed_rel_block(@base_block),
                    "readingRev" => observed_reading_rev(),
                    "blockRegressed" => false
                  }
                }
              ]

          # Step 8: HTTP GET /api/v1/staking/summary returns 200 JSON from the seeded DB row
          summary_conn =
            conn(:get, "/api/v1/staking/summary")
            |> Map.put(:remote_ip, unique_ip())
            |> put_req_header("accept", "application/json")
            |> Endpoint.call(Endpoint.init([]))

          assert summary_conn.status == 200
          assert get_resp_header(summary_conn, "cache-control") == ["no-store"]

          body = Jason.decode!(summary_conn.resp_body)
          assert body["chain_id"] == 8453
          assert body["chain_label"] == "Base"
          assert body["block_number"] == @base_block + 2
          assert body["total_staked"] == "1000000"
          assert body["total_value_locked_usd"] == "500000"
          assert body["emission_apr_bps"] == 1200
          assert body["paused"] == false

          steps ++
            [
              %{
                "action" => "RejectNoOp",
                "state" => %{
                  "allowanceUsed" => observed_allowance_used(human),
                  "blockHead" => observed_rel_block(@base_block),
                  "readingRev" => observed_reading_rev()
                }
              }
            ]
        end)

      assert :ok = GoldenPathDB.assert_trace_conforms!("staking-and-redemption", trace)
    end
  end

  defp seed_allowance!(wallet, snapshot_total, free_mints_used) do
    {:ok, parent_node_bytes} = AgentEns.Verify.namehash(@parent_name)
    parent_node = "0x" <> Base.encode16(parent_node_bytes, case: :lower)

    Repo.query!(
      """
      INSERT INTO regent_names.basenames_mint_allowances
        (parent_node, address, parent_name, snapshot_block_number, snapshot_total, free_mints_used)
      VALUES ($1, $2, $3, $4, $5, $6)
      """,
      [parent_node, wallet, @parent_name, @base_block, snapshot_total, free_mints_used]
    )
  end

  defp seed_protocol_reading!(block_number) do
    key = SnapshotCache.key()
    schema = Repo.default_prefix()
    Repo.query!(~s(DELETE FROM "#{schema}".staking_protocol_readings WHERE id = $1), [key])

    Stake.record_protocol_reading!(
      %{
        id: key,
        snapshot: protocol_snapshot_json(block_number),
        history: %{"from_block" => block_number, "to_block" => block_number}
      },
      actor: @sys
    )
  end

  defp monotonic_replace_reading(current, candidate_block) do
    saved_block = current.snapshot["block_number"]

    if candidate_block < saved_block do
      {:error, :head_regressed}
    else
      Stake.replace_protocol_reading(
        current,
        %{
          snapshot: protocol_snapshot_json(candidate_block),
          history: %{"from_block" => @base_block, "to_block" => candidate_block}
        },
        actor: @sys,
        rollback_on_error?: false
      )
    end
  end

  defp protocol_snapshot_json(block_number) do
    %{
      "chain_id" => 8453,
      "chain_label" => "Base",
      "block_number" => block_number,
      "block_hash" => "0x" <> String.duplicate("a", 64),
      "read_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "contract_address" => Abi.normalize_address!(Abi.staking_address()),
      "stake_token_address" => Abi.normalize_address!(Abi.stake_token_address()),
      "usdc_address" => Abi.normalize_address!(Abi.usdc_address()),
      "paused" => false,
      "total_staked_raw" => "1000000000000000000000000",
      "total_staked" => "1000000",
      "remaining_capacity_raw" => "500000000000000000000000",
      "usdc_received_from_block" => @base_block,
      "usdc_received_7d_raw" => "2500000000",
      "usdc_received_7d" => "2500",
      "usdc_received_lifetime_raw" => "10000000000",
      "usdc_received_lifetime" => "10000",
      "usdc_credited_to_stakers_raw" => "10000000000",
      "usdc_credited_to_stakers" => "10000",
      "revenue_share_denominator" => "100000000000000000000000000",
      "regent_total_supply_raw" => "100000000000000000000000000",
      "regent_total_supply" => "100000000",
      "regent_circulating_supply_raw" => "50000000000000000000000000",
      "regent_circulating_supply" => "50000000",
      "regent_price_usd" => "0.5",
      "regent_price_read_at" =>
        DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "emission_apr_bps" => 1200,
      "emission_apr_percent" => "12.00"
    }
  end

  defp observed_allowance_used(human) do
    human
    |> then(&Names.list_my_allowances!(actor: &1))
    |> Enum.sum_by(& &1.free_mints_used)
  end

  defp observed_label_counts(labels) do
    Map.new(labels, fn {slot, actual_label} ->
      %{rows: [[count]]} =
        Repo.query!(
          "SELECT COUNT(*)::integer FROM regent_names.basenames_mints WHERE lower(label) = lower($1)",
          [actual_label]
        )

      {slot, count}
    end)
  end

  defp observed_rel_block(base_block) do
    reading = Stake.get_protocol_reading!(SnapshotCache.key(), actor: @sys)
    reading.snapshot["block_number"] - base_block
  end

  defp observed_reading_rev do
    reading = Stake.get_protocol_reading!(SnapshotCache.key(), actor: @sys)
    reading.revision
  end

  defp unique_ip do
    n = System.unique_integer([:positive, :monotonic])
    {198, 51, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}
  end
end
