defmodule Regents.Chain.NameResolver do
  @moduledoc """
  Shared forward and verified reverse EVM name resolution across all Regents apps.

  Supports:
  - `0x...` hex addresses (zero-I/O fast path, rejects zero address)
  - Base L2 Basenames (`*.base.eth`) via the pinned Base L2 Resolver and ReverseRegistrar
  - Ethereum mainnet ENS (`*.eth`) via `AgentEns` when `:ethereum_read_rpc_url` is set

  Reverse lookups (`reverse_basename/2`) always perform a forward ownership check on the
  exact same pinned Base block so no wallet can spoof a name it does not own.
  """

  alias RegentChain.{Address, Call}
  alias Regents.Chain.Address, as: ChainAddress
  alias Regents.Chain.Rpc

  @cache :regents_public_read_cache
  @ttl_ms :timer.minutes(5)
  @negative_ttl_ms :timer.seconds(15)
  @zero_address "0x0000000000000000000000000000000000000000"
  @basenames_l2_resolver "0xc6d566a56a1aff6508b41f6c90ff131615583bcd"
  @basenames_l2_reverse_registrar "0x79ea96012eea67a83431f1701b3dff7e37f9e282"

  @doc "Pinned Base mainnet L2 Resolver contract for `.base.eth` Basenames."
  @spec basenames_l2_resolver() :: String.t()
  def basenames_l2_resolver, do: @basenames_l2_resolver

  @doc "Pinned Base mainnet L2 ReverseRegistrar contract for `.base.eth` primary names."
  @spec basenames_l2_reverse_registrar() :: String.t()
  def basenames_l2_reverse_registrar, do: @basenames_l2_reverse_registrar

  @doc "Returns true when the trimmed input looks like an ENS (`.eth`) or Base Basename (`.base.eth`)."
  @spec name?(term()) :: boolean()
  def name?(raw) when is_binary(raw) do
    down = raw |> String.trim() |> String.downcase()
    byte_size(down) > 4 and String.ends_with?(down, ".eth")
  end

  def name?(_), do: false

  @doc "Returns true when the trimmed input looks like a Base Basename (`.base.eth`)."
  @spec basename?(term()) :: boolean()
  def basename?(raw) when is_binary(raw) do
    down = raw |> String.trim() |> String.downcase()
    byte_size(down) > 9 and String.ends_with?(down, ".base.eth")
  end

  def basename?(_), do: false

  @doc "Resolves a `0x` address, `.base.eth` Basename, or `.eth` ENS name to `%{address, name}`."
  @spec resolve(term(), keyword()) ::
          {:ok, %{address: String.t(), name: String.t() | nil}}
          | {:error, :invalid_address | :ens_unavailable}
  def resolve(raw, opts \\ [])

  def resolve(raw, opts) when is_binary(raw) do
    clean = String.trim(raw)
    down = String.downcase(clean)

    cond do
      clean == "" ->
        {:error, :invalid_address}

      match?({:ok, _}, Address.normalize(clean)) ->
        normalize_hex(clean)

      byte_size(down) > 9 and String.ends_with?(down, ".base.eth") ->
        resolve_cached(down, opts, &resolve_basename(&1, opts[:rpc_opts]))

      byte_size(down) > 4 and String.ends_with?(down, ".eth") ->
        resolve_cached(down, opts, &resolve_mainnet_ens/1)

      true ->
        {:error, :invalid_address}
    end
  end

  def resolve(_, _), do: {:error, :invalid_address}

  @doc "Resolves a `0x` address, `.base.eth` Basename, or `.eth` ENS name directly to a lowercase `0x` address."
  @spec resolve_address(term(), keyword()) ::
          {:ok, String.t()} | {:error, :invalid_address | :ens_unavailable}
  def resolve_address(raw, opts \\ []) do
    with {:ok, %{address: addr}} <- resolve(raw, opts), do: {:ok, addr}
  end

  @doc """
  Resolves a signing wallet input with strict EIP-55 checksum verification for mixed-case
  hex addresses (via `Regents.Chain.Address.normalize_wallet/1`) plus `.base.eth` Basename
  and `.eth` ENS fallback, returning `{:error, :invalid_wallet}` on any invalid or
  unresolvable value.
  """
  @spec resolve_wallet(term(), keyword()) :: {:ok, String.t()} | {:error, :invalid_wallet}
  def resolve_wallet(raw, opts \\ [])

  def resolve_wallet(raw, opts) when is_binary(raw) do
    case ChainAddress.normalize_wallet(raw) do
      {:ok, addr} -> {:ok, addr}
      {:error, :invalid_wallet} -> resolve_named_wallet(raw, opts)
    end
  end

  def resolve_wallet(_raw, _opts), do: {:error, :invalid_wallet}

  defp resolve_named_wallet(raw, opts) do
    if name?(raw) do
      case resolve_address(raw, opts) do
        {:ok, addr} -> {:ok, addr}
        {:error, _} -> {:error, :invalid_wallet}
      end
    else
      {:error, :invalid_wallet}
    end
  end

  @doc """
  Reads and forward-verifies the Base L2 primary Basename (`*.base.eth`) for a `0x` wallet.

  Returns `{:ok, basename}` when a reverse record exists AND forward resolution on the exact
  same Base block confirms the same wallet owns it, `{:ok, nil}` when no verified primary
  Basename is set (or a spoofed reverse record fails forward verification), and
  `{:error, :ens_unavailable}` when the Base RPC is unconfigured or unreachable.
  """
  @spec reverse_basename(term(), keyword()) ::
          {:ok, String.t() | nil} | {:error, :invalid_address | :ens_unavailable}
  def reverse_basename(wallet, opts \\ [])

  def reverse_basename(wallet, opts) when is_binary(wallet) do
    case normalize_hex(String.trim(wallet)) do
      {:ok, %{address: addr}} ->
        reverse_basename_cached(addr, opts)

      {:error, :invalid_address} ->
        {:error, :invalid_address}
    end
  end

  def reverse_basename(_, _), do: {:error, :invalid_address}

  defp normalize_hex(clean) do
    case Address.normalize(clean) do
      {:ok, @zero_address} -> {:error, :invalid_address}
      {:ok, addr} -> {:ok, %{address: addr, name: nil}}
      :error -> {:error, :invalid_address}
    end
  end

  defp resolve_cached(name, opts, resolver) do
    case cache_get({:chain_name_resolver, :forward, name}, opts) do
      {:hit, :not_found} ->
        {:error, :ens_unavailable}

      {:hit, addr} when is_binary(addr) ->
        {:ok, %{address: addr, name: name}}

      :miss ->
        case resolver.(name) do
          {:ok, %{address: addr} = resolved} ->
            cache_put({:chain_name_resolver, :forward, name}, addr, @ttl_ms)
            {:ok, resolved}

          {:error, :not_found} ->
            cache_put({:chain_name_resolver, :forward, name}, :not_found, @negative_ttl_ms)
            {:error, :ens_unavailable}

          error ->
            error
        end
    end
  end

  defp reverse_basename_cached(addr, opts) do
    key = {:chain_name_resolver, :reverse_basename, addr}

    case cache_get(key, opts) do
      {:hit, :none} ->
        {:ok, nil}

      {:hit, name} when is_binary(name) ->
        {:ok, name}

      :miss ->
        case fetch_verified_reverse_basename(addr, opts[:rpc_opts]) do
          {:ok, nil} ->
            cache_put(key, :none, @negative_ttl_ms)
            {:ok, nil}

          {:ok, name} when is_binary(name) ->
            cache_put(key, name, @ttl_ms)
            {:ok, name}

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
           ) do
      if addr == @zero_address,
        do: {:error, :not_found},
        else: {:ok, %{address: addr, name: name}}
    else
      _ -> {:error, :ens_unavailable}
    end
  end

  defp fetch_verified_reverse_basename(addr, rpc_opts) do
    with {:ok, opts} <- base_rpc_opts(rpc_opts),
         {:ok, blk} <- Rpc.latest_block(opts),
         {:ok, <<reverse_node::binary-size(32)>>} <-
           Rpc.call_raw(
             @basenames_l2_reverse_registrar,
             Call.encode("node(address)", [addr]),
             blk,
             opts
           ),
         reverse_hex = "0x" <> Base.encode16(reverse_node, case: :lower),
         {:ok, claimed} <-
           Rpc.call_string(
             @basenames_l2_resolver,
             Call.encode("name(bytes32)", [reverse_hex]),
             blk,
             opts
           ) do
      verify_claimed_basename(String.trim(claimed), addr, blk, opts)
    else
      _ -> {:error, :ens_unavailable}
    end
  end

  defp verify_claimed_basename("", _addr, _blk, _opts), do: {:ok, nil}

  defp verify_claimed_basename(claimed, addr, blk, opts) do
    down = String.downcase(claimed)

    with true <- basename?(down),
         {:ok, node} <- AgentEns.Verify.namehash(down),
         node_hex = "0x" <> Base.encode16(node, case: :lower),
         {:ok, forward_addr} <-
           Rpc.call_address(
             @basenames_l2_resolver,
             Call.encode("addr(bytes32)", [node_hex]),
             blk,
             opts
           ) do
      if forward_addr == addr, do: {:ok, down}, else: {:ok, nil}
    else
      false -> {:ok, nil}
      _ -> {:error, :ens_unavailable}
    end
  end

  defp base_rpc_opts(opts) when is_list(opts) and opts != [] do
    normalized = normalize_rpc_opts(opts)

    if Keyword.get(normalized, :url) || non_empty_base_rpc_url() do
      {:ok, normalized}
    else
      {:error, :ens_unavailable}
    end
  end

  defp base_rpc_opts(_) do
    case non_empty_base_rpc_url() do
      url when is_binary(url) -> {:ok, [url: url, chain_id: 8453]}
      nil -> {:error, :ens_unavailable}
    end
  end

  defp non_empty_base_rpc_url do
    case Application.get_env(:regents, :base_read_rpc_url) do
      url when is_binary(url) and url != "" -> url
      _ -> nil
    end
  end

  defp normalize_rpc_opts(opts) do
    Enum.map(opts, fn
      {:rpc_url, url} -> {:url, url}
      {:expected_chain_id, id} -> {:chain_id, id}
      {:log_scope, scope} -> {:scope, scope}
      pair -> pair
    end)
  end

  defp resolve_mainnet_ens(name) do
    case Application.get_env(:regents, :ethereum_read_rpc_url) do
      url when is_binary(url) and url != "" ->
        read_mainnet_ens(name, url)

      _ ->
        {:error, :ens_unavailable}
    end
  rescue
    _ -> {:error, :ens_unavailable}
  end

  defp read_mainnet_ens(name, url) do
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

      {:ok, _no_address} ->
        {:error, :not_found}

      _ ->
        {:error, :ens_unavailable}
    end
  end

  defp cache_get(key, opts) do
    if Keyword.get(opts, :fresh, false) or not cache_alive?() do
      :miss
    else
      case Cachex.get(@cache, key) do
        {:ok, nil} -> :miss
        {:ok, value} -> {:hit, value}
        _ -> :miss
      end
    end
  end

  defp cache_put(key, value, ttl_ms) do
    if cache_alive?() do
      Cachex.put(@cache, key, value, ttl: ttl_ms)
    end

    :ok
  end

  @doc "Clears cached forward and reverse name entries (primarily for tests)."
  @spec clear_cache() :: :ok
  def clear_cache do
    if cache_alive?() do
      Cachex.clear(@cache)
    end

    :ok
  end

  defp cache_alive?, do: not is_nil(Process.whereis(@cache))
end
