defmodule Regents.Autolaunch.Chain.NameResolver do
  @moduledoc false
  alias RegentChain.{Address, Call}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Lab

  @cache :autolaunch_stocks_assets
  @ttl_ms :timer.minutes(5)
  @zero_address "0x0000000000000000000000000000000000000000"
  @basenames_l2_resolver "0xc6d566a56a1aff6508b41f6c90ff131615583bcd"

  @doc "Returns true when the trimmed input looks like an ENS (.eth) or Base Basename (.base.eth)."
  def name?(raw) when is_binary(raw) do
    down = raw |> String.trim() |> String.downcase()
    byte_size(down) > 4 and String.ends_with?(down, ".eth")
  end

  def name?(_), do: false

  @doc "Resolves a 0x address, .base.eth Basename, or .eth ENS name to `%{address, name}`."
  def resolve(raw, opts \\ [])

  def resolve(raw, opts) when is_binary(raw) do
    clean = String.trim(raw)

    cond do
      clean == "" ->
        {:error, :invalid_address}

      match?({:ok, _}, Address.normalize(clean)) ->
        {:ok, addr} = Address.normalize(clean)

        if addr == @zero_address,
          do: {:error, :invalid_address},
          else: {:ok, %{address: addr, name: nil}}

      String.ends_with?(String.downcase(clean), ".base.eth") ->
        resolve_cached(String.downcase(clean), opts, &resolve_basename(&1, opts[:rpc_opts]))

      String.ends_with?(String.downcase(clean), ".eth") ->
        resolve_cached(String.downcase(clean), opts, &resolve_mainnet_ens/1)

      true ->
        {:error, :invalid_address}
    end
  end

  def resolve(_, _), do: {:error, :invalid_address}

  @doc "Resolves a 0x address, .base.eth Basename, or .eth ENS name directly to a lowercase 0x address."
  def resolve_address(raw, opts \\ []) do
    with {:ok, %{address: addr}} <- resolve(raw, opts), do: {:ok, addr}
  end

  defp resolve_cached(name, opts, resolver) do
    case maybe_cached(name, opts) do
      {:ok, addr} ->
        {:ok, %{address: addr, name: name}}

      :miss ->
        case resolver.(name) do
          {:ok, %{address: addr} = resolved} ->
            maybe_put_cached(name, addr)
            {:ok, resolved}

          error ->
            error
        end
    end
  end

  defp resolve_basename(name, rpc_opts) do
    with {:ok, opts} <- base_rpc_opts(rpc_opts),
         {:ok, node} <- AgentEns.Verify.namehash(name),
         node_hex = "0x" <> Base.encode16(node, case: :lower),
         {:ok, blk} <- Rpc.latest_block(opts),
         {:ok, addr} <-
           Rpc.call_address(
             @basenames_l2_resolver,
             Call.encode("addr(bytes32)", [node_hex]),
             blk,
             opts
           ),
         true <- addr != @zero_address do
      {:ok, %{address: addr, name: name}}
    else
      _ -> {:error, :ens_unavailable}
    end
  end

  defp base_rpc_opts(opts) when is_list(opts) and opts != [], do: {:ok, opts}

  defp base_rpc_opts(_) do
    with {:ok, lab} <- Lab.current(), do: {:ok, Lab.rpc_opts(lab)}
  end

  defp resolve_mainnet_ens(name) do
    case Application.get_env(:regents, :ethereum_read_rpc_url) do
      url when is_binary(url) and url != "" ->
        case AgentEns.read_name(%{
               ens_name: name,
               chain_id: 1,
               rpc_url: url,
               rpc_module: AgentEns.Internal.RPC,
               text_keys: [],
               include_contenthash?: false
             }) do
          {:ok, %{eth_address: addr}} when is_binary(addr) and addr != @zero_address ->
            {:ok, %{address: String.downcase(addr), name: name}}

          _ ->
            {:error, :ens_unavailable}
        end

      _ ->
        {:error, :ens_unavailable}
    end
  rescue
    _ -> {:error, :ens_unavailable}
  end

  defp maybe_cached(name, opts) do
    if Keyword.get(opts, :fresh, false) or not cache_alive?() do
      :miss
    else
      case Cachex.get(@cache, {:name_resolver, name}) do
        {:ok, addr} when is_binary(addr) -> {:ok, addr}
        _ -> :miss
      end
    end
  end

  defp maybe_put_cached(name, addr) do
    if cache_alive?() do
      Cachex.put(@cache, {:name_resolver, name}, addr, ttl: @ttl_ms)
    end

    :ok
  end

  defp cache_alive?, do: not is_nil(Process.whereis(@cache))
end
