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
  @bid_placed "StockBidPlaced(address,address,uint256,uint256,uint128,uint256)"
  @regent_lane_settled "RegentLaneSettled(bytes32,uint256,uint256)"
  defp required do
    %{
      "launchpad" =>
        LabAbi.memestock_launchpad_required(@launch_params, @launch_record,
          e:
            {@launch_created, [true, true, true, false, false, false, false, false, false, false]},
          e:
            {@launch_graduated,
             [true, true, false, false, false, false, false, false, false, false, false, false]},
          e:
            {"MemestockSplitterCreated(uint256,address,address,address)",
             [true, true, true, false]},
          e: {@creator_vesting_released, [true, true, false]}
        ),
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
      "hook" =>
        LabAbi.memestock_hook_required(
          "settleRegentLane(bytes32,uint256,uint256)",
          @regent_lane_settled
        ),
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
      "hook" =>
        LabAbi.memestock_hook_v1_required(
          "settleRegentLane(bytes32,uint256,uint256)",
          @regent_lane_settled
        ),
      "locker" => LabAbi.common_required(:stocks_locker)
    }
  end

  def shape(:v3), do: %{shape(:v2) | record_fields: @v3_launch_fields}
  def shape(:v2), do: LabAbi.memestock_shape(:v2, @launch_fields, @regent_lane_settled)
  def shape(:v1), do: LabAbi.memestock_shape(:v1, @v1_launch_fields, @regent_lane_settled)
  defdelegate record(shape, words), to: LabAbi
  def launch_signature, do: "launch(#{@launch_params})"
  def launch_created_signature, do: @launch_created
  def bid_placed_signature, do: @bid_placed
  def staker_lane_settled_signature, do: "StakerLaneSettled(bytes32,address,uint256)"
  def fees_deposited_signature, do: LabAbi.fees_deposited_signature()
  def claimed_signature, do: LabAbi.claimed_signature()
  def creator_vesting_released_signature, do: @creator_vesting_released
  def validate(abis), do: LabAbi.validate(abis, required())
  def validate_v1(abis), do: LabAbi.validate(abis, v1_required())

  def validate_v2(abis),
    do: LabAbi.validate(abis, Map.take(required(), ~w(launchpad hook locker)))
end
