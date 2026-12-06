defmodule Regents.Autolaunch.Chain.Permit2Abi do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.Abi

  @abi_path Application.app_dir(:regents, "priv/autolaunch/abi/permit2.json")
  @external_resource @abi_path
  @abi @abi_path |> File.read!() |> Jason.decode!()

  @address "0x000000000022d473030f116ddee9f6b43ac78ba3"
  @approve "approve(address,address,uint160,uint48)"
  @allowance "allowance(address,address,address)"
  @uint48_max Integer.pow(2, 48) - 1
  @uint160_max Integer.pow(2, 160) - 1

  @after_compile __MODULE__
  @doc false
  def __after_compile__(_env, _bytecode) do
    Abi.declared!(@abi, "function", @approve)
    Abi.declared!(@abi, "function", @allowance)
  end

  def address, do: @address

  def encode_approve(token, spender, amount, expiration)
      when amount in 1..@uint160_max and expiration in 1..@uint48_max,
      do: Call.encode(@approve, [token, spender, amount, expiration])

  def encode_allowance(owner, token, spender),
    do: Call.encode(@allowance, [owner, token, spender])

  def decode_allowance([amount, expiration, _nonce])
      when amount in 0..@uint160_max and expiration in 0..@uint48_max,
      do: {:ok, %{amount: amount, expiration: expiration}}

  def decode_allowance(_words), do: :error
end
