defmodule Regents.Autolaunch.LabRpc do
  @moduledoc false
  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi}

  def current(required_addresses \\ []) do
    with {:ok, config} <- Lab.current(),
         opts = opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         :ok <- live_contracts(config, required_addresses, block, opts),
         do: {:ok, config, block, opts}
  end

  def opts(config, scope \\ "autolaunch local lab"),
    do: [expected_chain_id: config.chain_id, log_scope: scope]

  def uint(c, k, sig, args, blk, opts),
    do: Rpc.call_uint(Lab.address!(c, k), data(c, k, sig, args), blk, opts)

  def bool(c, k, sig, args, blk, opts),
    do: Rpc.call_bool(Lab.address!(c, k), data(c, k, sig, args), blk, opts)

  def address(c, k, sig, args, blk, opts),
    do: Rpc.call_address(Lab.address!(c, k), data(c, k, sig, args), blk, opts)

  def words(c, k, sig, args, n, blk, opts),
    do: Rpc.call_words(Lab.address!(c, k), data(c, k, sig, args), blk, n, opts)

  def call_uint(c, addr, abi, sig, args, blk, opts),
    do: abi_uint(addr, Lab.abi!(c, abi), sig, args, blk, opts)

  def call_words(c, addr, abi, sig, args, n, blk, opts),
    do: abi_words(addr, Lab.abi!(c, abi), sig, args, n, blk, opts)

  def abi_uint(addr, abi, sig, args, blk, opts),
    do: Rpc.call_uint(addr, LabAbi.encode(abi, sig, args), blk, opts)

  def abi_bool(addr, abi, sig, args, blk, opts),
    do: Rpc.call_bool(addr, LabAbi.encode(abi, sig, args), blk, opts)

  def abi_address(addr, abi, sig, args, blk, opts),
    do: Rpc.call_address(addr, LabAbi.encode(abi, sig, args), blk, opts)

  def abi_words(addr, abi, sig, args, n, blk, opts),
    do: Rpc.call_words(addr, LabAbi.encode(abi, sig, args), blk, n, opts)

  def abi_step(name, to, abi, sig, args), do: Review.step(name, to, LabAbi.encode(abi, sig, args))

  def erc20_approve(_name, _token, _spender, amount, allowance) when allowance >= amount, do: []

  def erc20_approve(name, token, spender, amount, _allowance),
    do: [Review.step(name, token, Abi.encode_erc20("approve", [spender, amount]))]

  def ensure_contract(addr, blk, opts) do
    case Rpc.request("eth_getCode", [addr, %{blockHash: blk.hash, requireCanonical: true}], opts) do
      {:ok, "0x" <> code} when code != "" -> :ok
      {:ok, _} -> {:error, :lab_contract_missing}
      {:error, reason} -> {:error, reason}
    end
  end

  def outcome(opts, signer, %{"to" => to, "data" => data}, hash) do
    with {:ok, blk} <- Rpc.latest_block(opts),
         do: Rpc.canonical_outcome(hash, signer, to, data, blk, opts)
  end

  def block_from_logs(logs) when is_list(logs) do
    case logs |> Enum.map(& &1["blockHash"]) |> Enum.uniq() do
      [h] when is_binary(h) ->
        if Rpc.valid_hash?(h),
          do: {:ok, %{hash: String.downcase(h)}},
          else: {:error, :invalid_receipt}

      _ ->
        {:error, :invalid_receipt}
    end
  end

  defp live_contracts(c, keys, blk, opts) do
    Enum.reduce_while(keys, :ok, fn k, :ok ->
      case ensure_contract(Lab.address!(c, k), blk, opts) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  defp data(c, k, sig, args), do: LabAbi.encode(Lab.abi!(c, abi(k)), sig, args)
  defp abi(:regent), do: "token"
  defp abi(k) when k in [:factory, :strategy, :permit2], do: Atom.to_string(k)

  def public_rpc(nil), do: {:error, :missing_public_rpc}

  def public_rpc(v) do
    case admitted_rpc(v) do
      {:ok, url} -> {:ok, url}
      {:error, _} -> {:error, :invalid_public_rpc}
    end
  end

  def public_rpc(nil, rpc),
    do: if(loopback?(rpc), do: {:ok, rpc}, else: {:error, :missing_public_rpc})

  def public_rpc(v, _) when is_binary(v) do
    with {:ok, %URI{scheme: "https", host: h} = u} <- URI.new(v),
         true <- bare?(u) and is_binary(h) and h != "",
         do: {:ok, URI.to_string(u)},
         else: (_ -> {:error, :invalid_public_rpc})
  end

  def public_rpc(_, _), do: {:error, :invalid_public_rpc}

  def admitted_rpc(v) when is_binary(v) do
    case URI.new(v) do
      {:ok, %URI{scheme: "http", host: "127.0.0.1", port: p, path: path} = u}
      when path in [nil, ""] and is_integer(p) and p in 1..65_535 ->
        if bare?(u), do: {:ok, "http://127.0.0.1:#{p}"}, else: {:error, :rpc_not_admitted}

      {:ok, %URI{scheme: "https", host: h} = u} when is_binary(h) and h != "" ->
        if bare?(u), do: {:ok, URI.to_string(u)}, else: {:error, :rpc_not_admitted}

      _ ->
        {:error, :rpc_not_admitted}
    end
  end

  def admitted_rpc(_), do: {:error, :rpc_not_admitted}
  def loopback?(rpc), do: match?({:ok, %URI{host: "127.0.0.1"}}, URI.new(rpc))
  defp bare?(%URI{userinfo: nil, query: nil, fragment: nil}), do: true
  defp bare?(_), do: false
end
