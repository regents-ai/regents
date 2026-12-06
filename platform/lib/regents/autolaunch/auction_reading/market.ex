defmodule Regents.Autolaunch.AuctionReading.Market do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :start_block, :integer, public?: true, allow_nil?: false
    attribute :end_block, :integer, public?: true, allow_nil?: false
    attribute :claim_block, :integer, public?: true
    attribute :currency_raised, :string, public?: true, allow_nil?: false
    attribute :remaining_supply, :string, public?: true
    attribute :price_quote, :string, public?: true
  end
end
