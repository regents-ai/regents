defmodule Regents.Autolaunch.LabRpcUrl do
  @moduledoc false

  def public(nil), do: {:error, :missing_public_rpc}

  def public(value) do
    case admitted(value) do
      {:ok, url} -> {:ok, url}
      {:error, :rpc_not_admitted} -> {:error, :invalid_public_rpc}
    end
  end

  def admitted(value) when is_binary(value) do
    case URI.new(value) do
      {:ok, %URI{} = uri} -> admitted_uri(uri)
      {:error, _part} -> {:error, :rpc_not_admitted}
    end
  end

  def admitted(_value), do: {:error, :rpc_not_admitted}

  def public(nil, rpc_url) do
    if loopback?(rpc_url), do: {:ok, rpc_url}, else: {:error, :missing_public_rpc}
  end

  def public(value, _rpc_url) when is_binary(value) do
    with {:ok, %URI{scheme: "https"} = uri} <- URI.new(value),
         true <- bare?(uri) and host?(uri.host) do
      {:ok, URI.to_string(uri)}
    else
      _ -> {:error, :invalid_public_rpc}
    end
  end

  def public(_value, _rpc_url), do: {:error, :invalid_public_rpc}
  def loopback?(rpc_url), do: match?({:ok, %URI{host: "127.0.0.1"}}, URI.new(rpc_url))

  defp admitted_uri(%URI{scheme: "http", host: "127.0.0.1", port: port, path: path} = uri)
       when path in [nil, ""] do
    if bare?(uri) and port?(port),
      do: {:ok, "http://127.0.0.1:#{port}"},
      else: {:error, :rpc_not_admitted}
  end

  defp admitted_uri(%URI{scheme: "https", host: host} = uri) do
    if bare?(uri) and host?(host),
      do: {:ok, URI.to_string(uri)},
      else: {:error, :rpc_not_admitted}
  end

  defp admitted_uri(_uri), do: {:error, :rpc_not_admitted}
  defp bare?(%URI{userinfo: nil, query: nil, fragment: nil}), do: true
  defp bare?(_uri), do: false
  defp port?(port), do: is_integer(port) and port in 1..65_535
  defp host?(host), do: is_binary(host) and host != ""
end
