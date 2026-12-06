defmodule Regents.Patchbay.Forum.EventSecret do
  @moduledoc """
  Keeps an events subscription's signing secret encrypted at rest under a
  dedicated `:event_secret_keyring` (`primary:` plus optional `fallbacks:` for
  zero-downtime key rotation). Only the delivery worker opens it, to sign a
  webhook; it is never returned or logged.
  """

  @salt "mcp event signing secret"

  @spec seal(String.t()) :: String.t()
  def seal(secret) when is_binary(secret),
    do: Plug.Crypto.encrypt(primary_key(), @salt, secret)

  @spec open(String.t()) :: {:ok, String.t()} | {:error, :decrypt_failed}
  def open(ciphertext) when is_binary(ciphertext) do
    Enum.find_value(keyring(), {:error, :decrypt_failed}, fn key ->
      case Plug.Crypto.decrypt(key, @salt, ciphertext, max_age: :infinity) do
        {:ok, secret} when is_binary(secret) -> {:ok, secret}
        {:error, _reason} -> nil
      end
    end)
  end

  defp primary_key do
    config = Application.fetch_env!(:regents, :event_secret_keyring)
    Keyword.fetch!(config, :primary)
  end

  defp keyring do
    config = Application.fetch_env!(:regents, :event_secret_keyring)
    primary = Keyword.fetch!(config, :primary)
    fallbacks = Keyword.get(config, :fallbacks, [])
    Enum.uniq([primary | fallbacks])
  end
end
