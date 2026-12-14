defmodule Regents.Cloak.TailscaleOrigin do
  @moduledoc """
  Strict validator and normalizer for Tailscale HTTPS origins (`https://*.ts.net`
  only, with no path, query, fragment, userinfo, or non-default port).
  """

  use Ash.Resource.Validation

  alias Ash.Error.Changes.InvalidAttribute

  @host_regex ~r/\A(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+ts\.net\z/
  @error_message "must be a valid https://*.ts.net origin with no path, query, or userinfo"

  @doc "Normalizes and validates a Tailscale origin string, or allows `nil`."
  @spec normalize(term()) :: {:ok, String.t() | nil} | {:error, String.t()}
  def normalize(nil), do: {:ok, nil}

  def normalize(value) when is_binary(value) do
    trimmed = String.trim(value)

    with true <- trimmed != "" and byte_size(trimmed) <= 264,
         false <- String.match?(trimmed, ~r/[\s\x00-\x1f\x7f]/),
         %URI{
           scheme: "https",
           userinfo: nil,
           host: host,
           authority: authority,
           port: 443,
           path: path,
           query: nil,
           fragment: nil
         }
         when is_binary(host) and path in [nil, ""] <- URI.parse(trimmed),
         true <- authority == host,
         downcased <- String.downcase(host),
         true <- byte_size(downcased) <= 253 and Regex.match?(@host_regex, downcased) do
      {:ok, "https://" <> downcased}
    else
      _ -> {:error, @error_message}
    end
  end

  def normalize(_other), do: {:error, @error_message}

  @impl true
  def init(opts), do: {:ok, opts}

  @impl true
  def validate(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :tailscale_origin) do
      :error ->
        :ok

      {:ok, value} ->
        case normalize(value) do
          {:ok, _normalized} ->
            :ok

          {:error, message} ->
            {:error,
             InvalidAttribute.exception(
               field: :tailscale_origin,
               value: value,
               message: message
             )}
        end
    end
  end

  @impl true
  def atomic(changeset, opts, context), do: validate(changeset, opts, context)
end
