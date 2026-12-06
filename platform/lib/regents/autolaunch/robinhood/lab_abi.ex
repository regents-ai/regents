defmodule Regents.Autolaunch.Robinhood.LabAbi do
  @moduledoc false

  alias Regents.Autolaunch.LabAbi

  @stocks_launch_params "((string,string,string,string,string),address)"
  @launch_record "(address,address,address,address,uint64,uint64,uint64,uint64,uint8,bytes32,uint160,address,uint256,uint128,uint128,uint256,uint128,uint64,uint128,uint256)"
  @v1_launch_record "(address,address,address,address,uint64,uint64,uint64,uint64,uint128,uint256,uint8,bytes32,uint160,address,uint256,uint128,uint128,uint256)"

  @launch_fields [
    :launcher,
    :new_token,
    :currency,
    :auction,
    :start_block,
    :end_block,
    :claim_block,
    :migration_block,
    :lifecycle,
    :pool_id,
    :final_sqrt_price_x96,
    :splitter,
    :lp_token_id,
    :lp_currency_used,
    :lp_new_used,
    :new_only_token_id,
    :new_only_used,
    :vesting_start_block,
    :creator_released,
    :retired_new
  ]
  @v1_launch_fields [
    :launcher,
    :new_token,
    :currency,
    :auction,
    :start_block,
    :end_block,
    :claim_block,
    :migration_block,
    :required_stock_raised,
    :floor_price_q96,
    :lifecycle,
    :pool_id,
    :final_sqrt_price_x96,
    :splitter,
    :lp_token_id,
    :lp_currency_used,
    :lp_new_used,
    :retired_new
  ]

  @stock_launch_created "StockLaunchCreated(uint256,address,address,address,address,uint64,uint64,uint128,uint128,uint128)"
  @creator_vesting_released "CreatorVestingReleased(uint256,address,uint256)"
  @splitter_created "MemestockSplitterCreated(uint256,address,address,address)"
  @stock_bid_placed "StockBidPlaced(address,address,uint256,uint256,uint128,uint256)"
  @bid_submitted "BidSubmitted(uint256,address,uint256,uint128)"
  @hook_fee_accrued "HookFeeAccrued(bytes32,uint256,uint256,uint256,uint256)"
  @v1_hook_fee_accrued "HookFeeAccrued(bytes32,uint256,uint256,uint256)"
  @creator_lane_settled "CreatorLaneSettled(bytes32,address,uint256)"
  @protocol_lane_settled "ProtocolLaneSettled(bytes32,uint256,uint256)"
  @staker_lane_settled "StakerLaneSettled(bytes32,address,uint256)"
  @fees_deposited "FeesDeposited(uint256,address,address,address,uint256,uint256)"
  @claimed "Claimed(address,address,uint256)"

  defp required do
    %{
      "stocks_launchpad" => [
        f: {"launch(#{@stocks_launch_params})", "nonpayable", ["uint256", "address", "address"]},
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
        e:
          {@stock_launch_created,
           [true, true, true, false, false, false, false, false, false, false]},
        e: {@creator_vesting_released, [true, true, false]},
        e: {@splitter_created, [true, true, true, false]}
      ],
      "stocks_hook" => [
        f: {"launchpad()", "view", ["address"]},
        f: {"accrued(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256", "uint256"]},
        f: {"settleCreatorLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"settleStakerLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"executor()", "view", ["address"]},
        f: {"settleProtocolLane(bytes32,uint256,uint256)", "nonpayable", []},
        e: {@hook_fee_accrued, [true, false, false, false, false]},
        e: {@creator_lane_settled, [true, true, false]},
        e: {@protocol_lane_settled, [true, false, false]},
        e: {@staker_lane_settled, [true, true, false]}
      ],
      "stocks_locker" => LabAbi.common_required(:stocks_locker),
      "splitter" => LabAbi.common_required(:stocks_splitter),
      "bid_adapter" => [
        f:
          {"bidWithUsdg(address,uint256,uint128,uint256,uint256,uint256)", "nonpayable",
           ["uint256", "uint128"]},
        f: {"launchpad()", "view", ["address"]},
        f: {"usdg()", "view", ["address"]},
        e: {@stock_bid_placed, [true, true, true, false, false, false]}
      ],
      "stock_route" => [f: {"quoteExactIn(address,address,uint256)", "view", ["uint256"]}],
      "auction" => LabAbi.common_required(:full_auction),
      "erc20" =>
        LabAbi.common_required(:erc20) ++
          [f: {"decimals()", "view", ["uint8"]}, f: {"symbol()", "view", ["string"]}]
    }
  end

  defp v1_required do
    %{
      "launchpad" => [
        f: {"launches(uint256)", "view", [@v1_launch_record]},
        f: {"launchIdOfAuction(address)", "view", ["uint256"]},
        f: {"nextLaunchId()", "view", ["uint256"]},
        f: {"migrate(uint256)", "nonpayable", []},
        f: {"stockAdmission(address)", "view", ["bool", "uint8", "address"]},
        f: {"stockRecords(uint256)", "view", ["(uint256,uint128)"]}
      ],
      "hook" => [
        f: {"accrued(bytes32)", "view", ["uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        f: {"settleStakerLane(bytes32)", "nonpayable", ["uint256"]},
        f: {"executor()", "view", ["address"]},
        f: {"settleProtocolLane(bytes32,uint256,uint256)", "nonpayable", []},
        e: {@v1_hook_fee_accrued, [true, false, false, false]},
        e: {@protocol_lane_settled, [true, false, false]},
        e: {@staker_lane_settled, [true, true, false]}
      ],
      "locker" => LabAbi.common_required(:stocks_locker)
    }
  end

  def shape(:v2),
    do: %{
      record_fields: @launch_fields,
      record_words: length(@launch_fields),
      lanes: [:creator, :regent, :stakers],
      fee_accrued: @hook_fee_accrued,
      lane_settled: %{
        creator: @creator_lane_settled,
        regent: @protocol_lane_settled,
        stakers: @staker_lane_settled
      }
    }

  def shape(:v1),
    do: %{
      record_fields: @v1_launch_fields,
      record_words: length(@v1_launch_fields),
      lanes: [:regent, :stakers],
      fee_accrued: @v1_hook_fee_accrued,
      lane_settled: %{regent: @protocol_lane_settled, stakers: @staker_lane_settled}
    }

  def launch_record_words, do: length(@launch_fields)

  def record(%{record_fields: fields}, words) when length(words) == length(fields),
    do: fields |> Enum.zip(words) |> Map.new()

  def creator_vesting_released_signature, do: @creator_vesting_released
  def stocks_launch_signature, do: "launch(#{@stocks_launch_params})"
  def stock_launch_created_signature, do: @stock_launch_created
  def bid_submitted_signature, do: @bid_submitted
  def staker_lane_settled_signature, do: @staker_lane_settled
  def fees_deposited_signature, do: @fees_deposited
  def claimed_signature, do: @claimed
  def validate(abis), do: LabAbi.validate(abis, required())
  def validate_v1(abis), do: LabAbi.validate(abis, v1_required())
end
