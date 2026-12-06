defmodule Regents.Autolaunch.Trade.StockPool do
  @moduledoc false
  alias RegentChain.Address

  @usdc "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  @usdc_bytes Address.decode(@usdc) |> elem(1)
  @clone_prefix "3d602d80600a3d3981f3363d3d373d3d3d363d73"
  @clone_suffix "5af43d82803e903d91602b57fd5bf3"
  @meta_factory "0x9cb220581b91b0c83223012fe69688b92ad07a76"
  @meta_factory_bytes Address.decode(@meta_factory) |> elem(1)
  @meta_init_hash (@clone_prefix <> "1642634c8cb1c9f1b84c9a1a08534f8c3f4e89f8" <> @clone_suffix)
                  |> Base.decode16!(case: :lower)
                  |> ExKeccak.hash_256()

  @v3_factory "0xf8f2eb4940cfe7d13603dddd87f123820fc061ef"
  @v3_factory_bytes Address.decode(@v3_factory) |> elem(1)
  @v3_init_hash (@clone_prefix <> "c770898522d2a9c8da7a10d63989b6b58305b665" <> @clone_suffix)
                |> Base.decode16!(case: :lower)
                |> ExKeccak.hash_256()

  @deployments [
    %{
      factory: @meta_factory,
      factory_bytes: @meta_factory_bytes,
      init_hash: @meta_init_hash,
      venue: "Aerodrome Slipstream MetaDEX"
    },
    %{
      factory: @v3_factory,
      factory_bytes: @v3_factory_bytes,
      init_hash: @v3_init_hash,
      venue: "Aerodrome Slipstream V3"
    }
  ]

  def verified(%{"chain_id" => 8453, "decimals" => 8, "token_address" => token, "pools" => pools}) do
    for {:ok, stock} <- [Address.decode(token)],
        %{factory: factory, factory_bytes: factory_bytes, init_hash: init_hash, venue: venue} <-
          @deployments,
        spacing <- [1, 10],
        expected = create2_address(factory_bytes, init_hash, stock, @usdc_bytes, spacing),
        pool <- pools,
        pool["kind"] == "contract" and pool["quote_address"] == @usdc,
        pool["identifier"] == expected,
        match?({amount, ""} when amount > 0, Float.parse(pool["liquidity_usd"] || "")),
        do:
          {expected,
           %{
             "tick_spacing" => spacing,
             "factory" => factory,
             "venue" => venue
           }}
  end

  def verified(_row), do: []

  def meta_address(token_a, token_b, spacing)
      when is_binary(token_a) and is_binary(token_b) and is_integer(spacing) and spacing > 0 do
    with {:ok, bytes_a} <- Address.decode(token_a),
         {:ok, bytes_b} <- Address.decode(token_b),
         true <- bytes_a != bytes_b do
      {:ok, create2_address(@meta_factory_bytes, @meta_init_hash, bytes_a, bytes_b, spacing)}
    else
      _invalid -> :error
    end
  end

  def meta_address(_token_a, _token_b, _spacing), do: :error

  defp create2_address(factory_bytes, init_hash, bytes_a, bytes_b, spacing) do
    [token0, token1] = Enum.sort([bytes_a, bytes_b])
    salt = ExKeccak.hash_256(<<0::96, token0::binary, 0::96, token1::binary, spacing::256>>)

    <<_::96, address::binary-size(20)>> =
      ExKeccak.hash_256(<<0xFF, factory_bytes::binary, salt::binary, init_hash::binary>>)

    Address.encode(address)
  end
end
