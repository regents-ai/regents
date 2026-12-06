defmodule Regents.Autolaunch.Chain.DeploymentLoader do
  @moduledoc false
  alias RegentChain.Address

  # Founder-supplied startup input; this path never comes from an HTTP request.
  # sobelow_skip ["Traversal.FileModule"]
  def read_json(path) when is_binary(path) do
    with true <- Path.type(path) == :absolute,
         {:ok, body} <- File.read(path),
         {:ok, decoded} when is_map(decoded) <- Jason.decode(body) do
      {:ok, decoded}
    else
      false -> {:error, :absolute_path_required}
      {:error, %Jason.DecodeError{}} -> {:error, :invalid_json}
      {:error, :enoent} -> {:error, :missing_file}
      {:error, reason} when is_atom(reason) -> {:error, reason}
      _ -> {:error, :invalid_shape}
    end
  end

  def read_json(_path), do: {:error, :absolute_path_required}

  def exact_addresses(addresses, key_sets) when is_map(addresses) do
    valid_sets =
      case key_sets do
        [first | _] when is_list(first) -> Enum.map(key_sets, &Enum.sort/1)
        keys -> [Enum.sort(keys)]
      end

    with true <- Enum.sort(Map.keys(addresses)) in valid_sets,
         true <- Enum.all?(addresses, fn {_k, v} -> valid_address?(v) end) do
      {:ok, Map.new(addresses, fn {k, v} -> {k, String.downcase(v)} end)}
    else
      _ -> {:error, :invalid_addresses}
    end
  end

  def exact_addresses(_addresses, _key_sets), do: {:error, :invalid_addresses}

  def exact_abis(abis, keys) when is_map(abis) do
    with true <- Enum.sort(Map.keys(abis)) == Enum.sort(keys),
         true <- Enum.all?(abis, fn {_k, v} -> is_list(v) and v != [] end) do
      {:ok, abis}
    else
      _ -> {:error, :invalid_abis}
    end
  end

  def exact_abis(_abis, _keys), do: {:error, :invalid_abis}
  def version_section(nil, _opts), do: {:ok, nil}

  def version_section(%{"addresses" => addresses, "abis" => abis} = section, opts)
      when map_size(section) == 2 do
    with {:ok, norm_addrs} <- exact_addresses(addresses, opts.address_keys),
         {:ok, ^abis} <- exact_abis(abis, opts.abi_keys),
         :ok <- opts.validate.(abis) do
      {:ok, opts.build.(norm_addrs, abis)}
    else
      _ -> {:error, opts.error}
    end
  end

  def version_section(_section, %{error: error}), do: {:error, error}

  def memestock_section(raw, validate, error) do
    version_section(raw, %{
      address_keys: ~w(bid_adapter hook launchpad locker),
      abi_keys: ~w(hook launchpad locker),
      validate: validate,
      error: error,
      build: fn a, abis ->
        %{
          launchpad: a["launchpad"],
          hook: a["hook"],
          locker: a["locker"],
          bid_adapter: a["bid_adapter"],
          abis: abis
        }
      end
    })
  end

  def unique_list([_ | _] = items, parse, key_fn, err) do
    parsed = Enum.map(items, parse)

    with false <- :error in parsed,
         kept = Enum.map(parsed, &elem(&1, 1)),
         keys = Enum.map(kept, key_fn),
         true <- Enum.uniq(keys) == keys do
      {:ok, kept}
    else
      _ -> {:error, err}
    end
  end

  def unique_list(_, _, _, err), do: {:error, err}

  def valid_address?(value), do: match?({:ok, _address}, Address.normalize(value))
  def unwrap!({:ok, config}, _label), do: config
  def unwrap!({:error, reason}, label), do: raise("#{label}: #{reason}")
end
