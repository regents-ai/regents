defmodule Regents.Autolaunch.Options.Config do
  @moduledoc false

  alias Regents.Autolaunch.Chain.Abi
  alias Regents.Autolaunch.CoveredCalls.Deployment, as: V2Deployment

  @base_chain_id 8453
  @default_greek_url "https://api00.greek.fi"
  # Greek SDK 37f68876, generated/deployments.ts. Verified on Base at 71640213.
  @base_factory "0x999999999999c45b20e740009ae8aa33ddc50d55"
  @legacy_factory "0x9999999999906a9a5b3cfb1151ac6812b3042191"
  @indicative_max_age_s 15
  @native_max_age_s 300
  @address_re ~r/\A0x[0-9a-fA-F]{40}\z/

  def enabled?, do: flag?(:autolaunch_options)
  def greek_enabled?, do: enabled?() and flag?(:autolaunch_options_greek)
  def greek_writes_enabled?, do: enabled?() and flag?(:autolaunch_options_greek_writes)
  def greek_buyback_enabled?, do: enabled?() and flag?(:autolaunch_options_greek_buyback)
  def greek_settlement_enabled?, do: enabled?() and flag?(:autolaunch_options_greek_settlement)
  def greek_create_enabled?, do: enabled?() and flag?(:autolaunch_options_greek_create)
  def r3_book_enabled?, do: enabled?() and flag?(:autolaunch_options_r3_book)

  def base_chain_id, do: @base_chain_id
  def usdc_address, do: Abi.usdc_address() |> String.downcase()
  def indicative_max_age_s, do: @indicative_max_age_s
  def native_max_age_s, do: @native_max_age_s
  def fixture_path, do: Application.get_env(:regents, :autolaunch_options_fixture_path)

  def base_url do
    case Application.get_env(:regents, :autolaunch_options_greek_url, @default_greek_url) do
      url when is_binary(url) and url != "" -> String.trim_trailing(url, "/")
      _other -> @default_greek_url
    end
  end

  def greek_factory_version(@base_factory), do: "Greek v1.4"
  def greek_factory_version(@legacy_factory), do: "Greek v1.3"
  def greek_factory_version(_address), do: "Unknown"

  def active_factories,
    do: address_list(:autolaunch_options_greek_active_factories, [@base_factory])

  def retired_factories,
    do: address_list(:autolaunch_options_greek_retired_factories, [@legacy_factory])

  def admitted_assets do
    case Application.get_env(:regents, :autolaunch_options_admitted_assets, %{}) do
      assets when is_map(assets) -> normalize_admitted_assets(assets)
      _other -> %{}
    end
  end

  def admitted_asset?(@base_chain_id, address) when is_binary(address) do
    case normalize_address(address) do
      {:ok, normalized} -> Map.has_key?(admitted_assets(), normalized) or v2_asset?(normalized)
      :error -> false
    end
  end

  def admitted_asset?(_chain_id, _address), do: false

  def flags_snapshot do
    %{
      enabled: enabled?(),
      greek: greek_enabled?(),
      greek_writes: greek_writes_enabled?(),
      greek_buyback: greek_buyback_enabled?(),
      greek_settlement: greek_settlement_enabled?(),
      greek_create: greek_create_enabled?(),
      r3_book: r3_book_enabled?()
    }
  end

  def normalize_address(value) when is_binary(value) do
    if Regex.match?(@address_re, value), do: {:ok, String.downcase(value)}, else: :error
  end

  def normalize_address(_value), do: :error

  def downcase_address(value) when is_binary(value), do: String.downcase(value)
  def downcase_address(_value), do: nil

  def stringify_keys(%_struct{} = value), do: value

  def stringify_keys(map) when is_map(map) do
    Map.new(map, fn
      {key, val} when is_atom(key) -> {Atom.to_string(key), stringify_keys(val)}
      {key, val} -> {key, stringify_keys(val)}
    end)
  end

  def stringify_keys(list) when is_list(list), do: Enum.map(list, &stringify_keys/1)
  def stringify_keys(value), do: value

  defp flag?(key), do: Application.get_env(:regents, key, :off) == :on

  defp address_list(key, defaults) do
    case Application.get_env(:regents, key, defaults) do
      items when is_list(items) ->
        for item <- items, is_binary(item), item != "", uniq: true, do: String.downcase(item)

      _other ->
        []
    end
  end

  defp normalize_admitted_assets(assets) do
    for {addr, meta} <- assets,
        {:ok, normalized} <- [normalize_address(addr)],
        {:ok, entry} <- [normalize_asset_meta(meta)],
        into: %{} do
      {normalized, entry}
    end
  end

  defp normalize_asset_meta(%{symbol: symbol, decimals: decimals})
       when is_binary(symbol) and symbol != "" and is_integer(decimals) and decimals >= 0,
       do: {:ok, %{symbol: symbol, decimals: decimals}}

  defp normalize_asset_meta(%{"symbol" => symbol, "decimals" => decimals})
       when is_binary(symbol) and symbol != "" and is_integer(decimals) and decimals >= 0,
       do: {:ok, %{symbol: symbol, decimals: decimals}}

  defp normalize_asset_meta(_meta), do: :error

  defp v2_asset?(normalized) do
    case V2Deployment.current() do
      {:ok, %{chain_id: @base_chain_id, markets: markets}} ->
        Enum.any?(markets, &(String.downcase(&1.stock) == normalized))

      _other ->
        false
    end
  end
end
