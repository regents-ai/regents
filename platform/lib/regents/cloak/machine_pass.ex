defmodule Regents.Cloak.MachinePass do
  @moduledoc """
  Short-lived (300s TTL) HMAC-SHA256 signed machine passes authorizing explicit
  open/connect sessions to a human-owned Cloak Desktop or Cloud Sprite machine.
  """

  @salt "regents-cloak-machine-pass-v1"
  @ttl_seconds 300

  @doc "Default machine pass TTL in seconds."
  @spec ttl_seconds() :: pos_integer()
  def ttl_seconds, do: @ttl_seconds

  @doc """
  Mints a signed base64url JSON + HMAC-SHA256 machine pass token bound to the
  supplied `secret_key_base`.
  """
  @spec mint(map(), String.t(), keyword()) :: %{
          pass_token: String.t(),
          claims: map(),
          expires_at_unix: integer(),
          ttl_seconds: pos_integer()
        }
  def mint(params, secret_key_base, opts \\ [])
      when is_map(params) and is_binary(secret_key_base) and byte_size(secret_key_base) > 0 do
    ttl = Keyword.get(opts, :ttl_seconds, @ttl_seconds)
    iat = Keyword.get(opts, :now_unix, System.system_time(:second))
    exp = iat + ttl
    jti = "mp_" <> Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)

    claims = %{
      "sub" => Map.fetch!(params, :sub),
      "humanAccountId" => Map.fetch!(params, :human_account_id),
      "machineId" => Map.fetch!(params, :machine_id),
      "targetKind" => Map.fetch!(params, :target_kind),
      "endpointUrl" => Map.get(params, :endpoint_url),
      "iat" => iat,
      "exp" => exp,
      "jti" => jti
    }

    payload_b64 = claims |> Jason.encode!() |> Base.url_encode64(padding: false)
    sig_b64 = sign_payload(payload_b64, secret_key_base)

    %{
      pass_token: payload_b64 <> "." <> sig_b64,
      claims: claims,
      expires_at_unix: exp,
      ttl_seconds: ttl
    }
  end

  @doc """
  Verifies a machine pass token signature and expiration timestamp.
  """
  @spec verify(term(), String.t(), keyword()) ::
          {:ok, map()} | {:error, :invalid_token | :expired}
  def verify(token, secret_key_base, opts \\ [])

  def verify(token, secret_key_base, opts)
      when is_binary(token) and is_binary(secret_key_base) and byte_size(secret_key_base) > 0 do
    now = Keyword.get(opts, :now_unix, System.system_time(:second))

    with [payload_b64, sig_b64] <- String.split(token, ".", parts: 2),
         expected <- sign_payload(payload_b64, secret_key_base),
         true <-
           byte_size(sig_b64) == byte_size(expected) and :crypto.hash_equals(expected, sig_b64),
         {:ok, raw_json} <- Base.url_decode64(payload_b64, padding: false),
         {:ok, %{"exp" => exp} = claims} when is_integer(exp) <- Jason.decode(raw_json) do
      if exp > now, do: {:ok, claims}, else: {:error, :expired}
    else
      _ -> {:error, :invalid_token}
    end
  end

  def verify(_token, _secret_key_base, _opts), do: {:error, :invalid_token}

  defp sign_payload(payload_b64, secret_key_base) do
    signing_key = :crypto.mac(:hmac, :sha256, secret_key_base, @salt)

    :hmac
    |> :crypto.mac(:sha256, signing_key, payload_b64)
    |> Base.url_encode64(padding: false)
  end
end
