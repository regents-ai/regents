defmodule Regents.Autolaunch.Stocks.LabAbi do
  @moduledoc false

  alias Regents.Autolaunch.LabAbi

  @launch_params "(string,string,string,string,string,address)"
  @launch_record "(address,address,address,address,address,uint64,uint64,uint64,uint64,uint8,bytes32,uint160,uint256,uint128,uint128,uint256,uint128,uint64,uint128,uint256)"
  @v1_launch_record "(address,address,address,address,address,uint64,uint64,uint64,uint64,uint128,uint256,uint8,bytes32,uint160,uint256,uint128,uint128,uint256,uint256,uint128)"

  @launch_fields [
    :launcher,
    :new_token,
    :stock,
    :auction,
    :splitter,
    :start_block,
    :end_block,
    :claim_block,
    :migration_block,
    :lifecycle,
    :pool_id,
    :final_sqrt_price_x96,
    :lp_token_id,
    :lp_stock_used,
    :lp_new_used,
    :new_only_token_id,
    :new_only_used,
    :vesting_start_block,
    :creator_released,
    :retired_new
  ]
  @v3_launch_fields List.replace_at(@launch_fields, 17, :vesting_start)
  @v1_launch_fields [
    :launcher,
    :new_token,
    :stock,
    :auction,
    :splitter,
    :start_block,
    :end_block,
    :claim_block,
    :migration_block,
    :required_stock_raised,
    :floor_price_q96,
    :lifecycle,
    :pool_id,
    :final_sqrt_price_x96,
    :lp_token_id,
    :lp_stock_used,
    :lp_new_used,
    :retired_new,
    :stock_only_token_id,
    :stock_only_used
  ]

  @launch_created "StockLaunchCreated(uint256,address,address,address,address,uint64,uint64,uint256,uint256,uint256)"
  @launch_graduated "StockLaunchGraduated(uint256,address,bytes32,uint160,uint256,uint128,uint128,uint256,uint128,uint256,uint256,uint256)"
  @creator_vesting_released "CreatorVestingReleased(uint256,address,uint256)"
  @splitter_created "MemestockSplitterCreated(uint256,address,address,address)"
  @bid_placed "StockBidPlaced(address,address,uint256,uint256,uint128,uint256)"
  @hook_fee_accrued "HookFeeAccrued(bytes32,uint256,uint256,uint256,uint256)"
  @v1_hook_fee_accrued "HookFeeAccrued(bytes32,uint256,uint256,uint256)"
  @creator_lane_settled "CreatorLaneSettled(bytes32,address,uint256)"
  @regent_lane_settled "RegentLaneSettled(bytes32,uint256,uint256)"
  @staker_lane_settled "StakerLaneSettled(bytes32,address,uint256)"
  @fees_deposited "FeesDeposited(uint256,address,address,address,uint256,uint256)"
  @claimed "Claimed(address,address,uint256)"

  defp required do
    %{
      "launchpad" => [
        f: {"launch(#{@launch_params})", "nonpayable", ["uint256", "address", "address"]},
        f: {"launches(uint256)", "view", [@launch_record]},
        f: {"launchIdOfAuction(address)", "view", ["uint256"]},
        f: {"launchIdOfToken(address)", "view", ["uint256"]},
        f: {"nextLaunchId()", "view", ["uint256"]},
        f: {"migrate(uint256)", "nonpayable", []},
        f: {"launchesPaused()", "view", ["bool"]},
        f: {"stockAdmission(address)", "view", ["bool", "uint8", "address"]},
        f: {"creatorReleasable(uint256)", "view", ["uint256"]},
        f: {"releaseCreatorVesting(uint256)", "nonpayable", ["uint256"]},
        f: {"hook()", "view", ["address"]},
        f: {"locker()", "view", ["address"]},
        f: {"splitterImplementation()", "view", ["address"]},
        e: {@launch_created, [true, true, true, false, false, false, false, false, false, false]},
        e:
          {@launch_graduated,
           [true, true, false, false, false, false, false, false, false, false, false, false]},
        e: {@splitter_created, [true, true, true, false]},
        e: {@creator_vesting_released, [true, true, false]}
      ],
      "bid_adapter" => [
        f:
          {"bidWithUsdc(address,uint256,uint128,uint256,uint256,uint256)", "nonpayable",
           ["uint256", "uint128"]},
        f: {"usdc()", "view", ["address"]},
        f: {"launchpad()", "view", ["address"]},
        e: {@bid_placed, [true, true, true, false, false, false]}
      ],
      "route" => [
        f: {"quoteExactIn(address,address,uint256)", "view", ["uint256"]},
        f: {"stock()", "view", ["address"]},
        f: {"usdc()", "view", ["address"]}
      ],
      "hook" => [
        f: {"launchpad()", "view", ["address"]},
        f: {"accrued(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256", "uint256"]},
        f: {"settleCreatorLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"settleStakerLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"executor()", "view", ["address"]},
        f: {"settleRegentLane(bytes32,uint256,uint256)", "nonpayable", []},
        e: {@hook_fee_accrued, [true, false, false, false, false]},
        e: {@creator_lane_settled, [true, true, false]},
        e: {@regent_lane_settled, [true, false, false]},
        e: {@staker_lane_settled, [true, true, false]}
      ],
      "locker" => LabAbi.common_required(:stocks_locker),
      "splitter" => LabAbi.common_required(:stocks_splitter),
      "auction" => LabAbi.common_required(:stocks_auction),
      "erc20" =>
        LabAbi.common_required(:erc20) ++
          [
            f: {"transfer(address,uint256)", "nonpayable", ["bool"]},
            f: {"decimals()", "view", ["uint8"]}
          ],
      "permit2" => LabAbi.common_required(:permit2)
    }
  end

  defp v1_required do
    %{
      "launchpad" => [
        f: {"launches(uint256)", "view", [@v1_launch_record]},
        f: {"launchIdOfAuction(address)", "view", ["uint256"]},
        f: {"migrate(uint256)", "nonpayable", []},
        f: {"stockAdmission(address)", "view", ["bool", "uint8", "address"]}
      ],
      "hook" => [
        f: {"accrued(bytes32)", "view", ["uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        f: {"settleStakerLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"executor()", "view", ["address"]},
        f: {"settleRegentLane(bytes32,uint256,uint256)", "nonpayable", []},
        e: {@v1_hook_fee_accrued, [true, false, false, false]},
        e: {@regent_lane_settled, [true, false, false]},
        e: {@staker_lane_settled, [true, true, false]}
      ],
      "locker" => LabAbi.common_required(:stocks_locker)
    }
  end

  def shape(:v3), do: %{shape(:v2) | record_fields: @v3_launch_fields}

  def shape(:v2),
    do: %{
      record_fields: @launch_fields,
      record_words: length(@launch_fields),
      lanes: [:creator, :regent, :stakers],
      fee_accrued: @hook_fee_accrued,
      lane_settled: %{
        creator: @creator_lane_settled,
        regent: @regent_lane_settled,
        stakers: @staker_lane_settled
      }
    }

  def shape(:v1),
    do: %{
      record_fields: @v1_launch_fields,
      record_words: length(@v1_launch_fields),
      lanes: [:regent, :stakers],
      fee_accrued: @v1_hook_fee_accrued,
      lane_settled: %{regent: @regent_lane_settled, stakers: @staker_lane_settled}
    }

  def record(%{record_fields: fields}, words) when length(words) == length(fields),
    do: fields |> Enum.zip(words) |> Map.new()

  def launch_signature, do: "launch(#{@launch_params})"
  def launch_created_signature, do: @launch_created
  def bid_placed_signature, do: @bid_placed
  def staker_lane_settled_signature, do: @staker_lane_settled
  def fees_deposited_signature, do: @fees_deposited
  def claimed_signature, do: @claimed
  def creator_vesting_released_signature, do: @creator_vesting_released
  def validate(abis), do: LabAbi.validate(abis, required())
  def validate_v1(abis), do: LabAbi.validate(abis, v1_required())

  def validate_v2(abis),
    do: LabAbi.validate(abis, Map.take(required(), ~w(launchpad hook locker)))
end
