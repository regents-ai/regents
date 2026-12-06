defmodule Regents.Autolaunch.AuctionFinish.Wallet do
  @moduledoc false

  alias RegentChain.Transaction

  @derive {Inspect, only: [:address]}
  @enforce_keys [:address, :private_key]
  defstruct [:address, :private_key]

  @curve_order 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141

  def configured! do
    {:ok, wallet} = new(Application.fetch_env!(:regents, :auction_finisher_key))
    wallet
  end

  def new(key) do
    with {:ok, private_key} <- private_key(key),
         {:ok, address} <- Transaction.address(private_key) do
      {:ok, %__MODULE__{address: address, private_key: private_key}}
    else
      _malformed -> {:error, :malformed_key}
    end
  end

  def private_key("0x" <> hex) when byte_size(hex) == 64 do
    case Base.decode16(hex, case: :mixed) do
      {:ok, <<number::256>> = private_key} when number > 0 and number < @curve_order ->
        {:ok, private_key}

      _malformed ->
        :error
    end
  end

  def private_key(_value), do: :error

  def sign(%__MODULE__{private_key: private_key}, %{
        chain_id: chain_id,
        nonce: nonce,
        max_priority_fee: max_priority_fee,
        max_fee: max_fee,
        gas_limit: gas_limit,
        to: to,
        data: data
      }) do
    {:ok, %{raw: raw, hash: hash}} =
      Transaction.sign(
        %{
          chain_id: chain_id,
          nonce: nonce,
          max_priority_fee_per_gas: max_priority_fee,
          max_fee_per_gas: max_fee,
          gas: gas_limit,
          to: to,
          value: 0,
          data: data
        },
        private_key
      )

    {raw, hash}
  end
end
