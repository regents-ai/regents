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
  @protocol_lane_settled "ProtocolLaneSettled(bytes32,uint256,uint256)"
  defp required do
    %{
      "stocks_launchpad" =>
        LabAbi.memestock_launchpad_required(@stocks_launch_params, @launch_record,
          e:
            {@stock_launch_created,
             [true, true, true, false, false, false, false, false, false, false]},
          e: {@creator_vesting_released, [true, true, false]},
          e:
            {"MemestockSplitterCreated(uint256,address,address,address)",
             [true, true, true, false]}
        ),
      "stocks_hook" =>
        LabAbi.memestock_hook_required(
          "settleProtocolLane(bytes32,uint256,uint256)",
          @protocol_lane_settled
        ),
      "stocks_locker" => LabAbi.common_required(:stocks_locker),
      "splitter" => LabAbi.common_required(:stocks_splitter),
      "bid_adapter" => [
        f:
          {"bidWithUsdg(address,uint256,uint128,uint256,uint256,uint256)", "nonpayable",
           ["uint256", "uint128"]},
        f: {"launchpad()", "view", ["address"]},
        f: {"usdg()", "view", ["address"]},
        e:
          {"StockBidPlaced(address,address,uint256,uint256,uint128,uint256)",
           [true, true, true, false, false, false]}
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
      "hook" =>
        LabAbi.memestock_hook_v1_required(
          "settleProtocolLane(bytes32,uint256,uint256)",
          @protocol_lane_settled
        ),
      "locker" => LabAbi.common_required(:stocks_locker)
    }
  end

  def shape(:v2), do: LabAbi.memestock_shape(:v2, @launch_fields, @protocol_lane_settled)
  def shape(:v1), do: LabAbi.memestock_shape(:v1, @v1_launch_fields, @protocol_lane_settled)
  def launch_record_words, do: length(@launch_fields)
  defdelegate record(shape, words), to: LabAbi
  def creator_vesting_released_signature, do: @creator_vesting_released
  def stocks_launch_signature, do: "launch(#{@stocks_launch_params})"
  def stock_launch_created_signature, do: @stock_launch_created
  def bid_submitted_signature, do: "BidSubmitted(uint256,address,uint256,uint128)"
  def staker_lane_settled_signature, do: "StakerLaneSettled(bytes32,address,uint256)"
  def fees_deposited_signature, do: LabAbi.fees_deposited_signature()
  def claimed_signature, do: LabAbi.claimed_signature()
  def validate(abis), do: LabAbi.validate(abis, required())
  def validate_v1(abis), do: LabAbi.validate(abis, v1_required())
end
