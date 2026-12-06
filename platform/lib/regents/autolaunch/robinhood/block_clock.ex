defmodule Regents.Autolaunch.Robinhood.BlockClock do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.LabAbi

  @arb_sys "0x0000000000000000000000000000000000000064"

  def read(block, opts),
    do: Rpc.call_uint(@arb_sys, LabAbi.selector("arbBlockNumber()"), block, opts)
end
