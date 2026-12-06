defmodule Regents.Autolaunch.Chain.Rpc do
  @moduledoc false
  alias Regents.Chain.Rpc, as: ChainRpc

  @type block :: ChainRpc.block()

  def safe_block(opts \\ []), do: ChainRpc.safe_block(normalize_opts(opts))
  def latest_block(opts \\ []), do: ChainRpc.latest_block(normalize_opts(opts))
  def canonical?(block, opts \\ []), do: ChainRpc.canonical?(block, normalize_opts(opts))

  def canonical_outcome(hash, signer, to, data, safe_block, opts \\ []) do
    ChainRpc.canonical_outcome(hash, signer, to, data, safe_block, normalize_opts(opts))
  end

  def call_uint(to, data, block, opts \\ []),
    do: ChainRpc.call_uint(to, data, block, normalize_opts(opts))

  def call_bool(to, data, block, opts \\ []),
    do: ChainRpc.call_bool(to, data, block, normalize_opts(opts))

  def call_address(to, data, block, opts \\ []),
    do: ChainRpc.call_address(to, data, block, normalize_opts(opts))

  def call_words(to, data, block, count, opts \\ []),
    do: ChainRpc.call_words(to, data, block, count, normalize_opts(opts))

  def call_string(to, data, block, opts \\ []),
    do: ChainRpc.call_string(to, data, block, normalize_opts(opts))

  def call_bytes(to, data, block, opts \\ []),
    do: ChainRpc.call_bytes(to, data, block, normalize_opts(opts))

  def call_raw(to, data, block, opts \\ []),
    do: ChainRpc.call_raw(to, data, block, normalize_opts(opts))

  def request(method, params, opts \\ []),
    do: ChainRpc.request(method, params, normalize_opts(opts))

  def logs(address, topics, from, to, opts),
    do: ChainRpc.logs(address, topics, from, to, normalize_opts(opts))

  def deployment_block(address, head, opts),
    do: ChainRpc.deployment_block(address, head, normalize_opts(opts))

  defdelegate valid_hash?(hash), to: ChainRpc

  def format_units(value, decimals) when is_integer(value) and value < 0,
    do: "-" <> format_units(-value, decimals)

  def format_units(value, 0) when is_integer(value), do: Integer.to_string(value)

  def format_units(value, decimals)
      when is_integer(value) and is_integer(decimals) and decimals > 0 do
    digits = value |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")
    {whole, fraction} = String.split_at(digits, -decimals)

    case String.trim_trailing(fraction, "0") do
      "" -> whole
      trimmed -> whole <> "." <> trimmed
    end
  end

  defp normalize_opts(opts) do
    Enum.map(opts, fn
      {:rpc_url, url} -> {:url, url}
      {:expected_chain_id, id} -> {:chain_id, id}
      {:log_scope, scope} -> {:scope, scope}
      pair -> pair
    end)
  end
end
