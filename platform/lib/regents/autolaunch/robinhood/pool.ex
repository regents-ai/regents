defmodule Regents.Autolaunch.Robinhood.Pool do
  @moduledoc false

  alias Regents.Autolaunch.Pool

  @type t :: map()

  defdelegate read(auction, read_opts \\ []), to: Pool, as: :read_robinhood

  defdelegate read_at(auction, config, block, opts, read_opts \\ []),
    to: Pool,
    as: :read_robinhood_at

  defdelegate swap_source(auction, config, block, opts), to: Pool, as: :robinhood_swap_source
  defdelegate graduated(config, block, opts), to: Pool, as: :robinhood_graduated
  defdelegate regent_lane(launch, config, block, opts), to: Pool, as: :robinhood_regent_lane
end
