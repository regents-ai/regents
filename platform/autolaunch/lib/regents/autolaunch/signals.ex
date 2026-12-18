defmodule Regents.Autolaunch.Signals do
  @moduledoc false
  use Ash.Signals

  signals do
    signal :launch_recorded do
      argument :auction_id, :uuid, allow_nil?: false
    end

    signal :token_graduated do
      argument :token_id, :uuid, allow_nil?: false
    end

    signal :bid_recorded do
      argument :position_id, :uuid, allow_nil?: false
    end

    signal :trade_recorded do
      argument :token_id, :uuid, allow_nil?: false
      argument :transaction_hash, :string, allow_nil?: false
      argument :log_index, :integer, allow_nil?: false
    end

    signal :stake_recorded do
      argument :stake_id, :uuid, allow_nil?: false
    end

    signal :covered_call_recorded do
      argument :sale_id, :uuid, allow_nil?: false
    end
  end
end
