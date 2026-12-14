defmodule Regents.Cloak.Crypto do
  @moduledoc """
  Pure cryptographic helpers for Cloak device-link challenges, PKCE S256,
  Ed25519 request-proof verification, and device session token hashing.
  """

  @short_code_alphabet ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
  @short_code_alphabet_size length(@short_code_alphabet)

  @doc "Generates an unguessable URL-safe device-link challenge ID."
  @spec generate_link_id() :: String.t()
  def generate_link_id do
    "lnk_" <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
  end

  @doc "Generates an 8-character human-readable short code (`XXXX-XXXX`)."
  @spec generate_short_code() :: String.t()
  def generate_short_code do
    bytes = :crypto.strong_rand_bytes(8)

    chars =
      for <<byte <- bytes>> do
        Enum.at(@short_code_alphabet, rem(byte, @short_code_alphabet_size))
      end

    {left, right} = Enum.split(chars, 4)
    List.to_string(left) <> "-" <> List.to_string(right)
  end

  @doc "Generates a canonical linked device identifier (`dev_<hex>`)."
  @spec generate_device_id() :: String.t()
  def generate_device_id do
    "dev_" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
  end

  @doc "Generates a 256-bit bearer session token for a linked Cloak device."
  @spec generate_session_token() :: String.t()
  def generate_session_token do
    "clk_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
  end

  @doc """
  Generates an unmatchable placeholder token hash stored on a pre-created
  `LinkedDevice` between approval and single-use `/poll` consumption.
  """
  @spec generate_pending_token_hash() :: String.t()
  def generate_pending_token_hash do
    "pending:" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
  end

  @doc "Computes the lowercase SHA-256 hex digest of a device session token."
  @spec hash_session_token(String.t()) :: String.t()
  def hash_session_token(token) when is_binary(token) do
    :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)
  end

  @doc "Returns true when `value` is a base64url no-pad binary of `expected_bytes`."
  @spec valid_b64_url_bytes?(term(), pos_integer()) :: boolean()
  def valid_b64_url_bytes?(value, expected_bytes \\ 32)

  def valid_b64_url_bytes?(value, expected_bytes) when is_binary(value) do
    case Base.url_decode64(value, padding: false) do
      {:ok, decoded} -> byte_size(decoded) == expected_bytes
      :error -> false
    end
  end

  def valid_b64_url_bytes?(_value, _expected_bytes), do: false

  @doc "Validates a 43-character base64url no-pad PKCE S256 challenge."
  @spec valid_pkce_challenge?(term()) :: boolean()
  def valid_pkce_challenge?(value) when is_binary(value) do
    byte_size(value) == 43 and valid_b64_url_bytes?(value, 32)
  end

  def valid_pkce_challenge?(_value), do: false

  @doc """
  Verifies an RFC 7636 PKCE S256 verifier against its stored challenge using
  constant-time equality.
  """
  @spec verify_pkce_s256?(term(), term()) :: boolean()
  def verify_pkce_s256?(verifier, challenge)
      when is_binary(verifier) and is_binary(challenge) do
    if byte_size(verifier) in 43..128 and byte_size(challenge) == 43 do
      computed = Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)
      :crypto.hash_equals(computed, challenge)
    else
      false
    end
  end

  def verify_pkce_s256?(_verifier, _challenge), do: false

  @doc """
  Verifies an Ed25519 signature over `cloak-regents-link-v1:<link_id>:<pkce_verifier>`
  using base64url no-pad 32-byte public key and 64-byte signature encodings.
  """
  @spec verify_ed25519_link_signature?(term(), term(), term(), term()) :: boolean()
  def verify_ed25519_link_signature?(link_id, pkce_verifier, sig_b64_url, pub_key_b64_url)
      when is_binary(link_id) and is_binary(pkce_verifier) and is_binary(sig_b64_url) and
             is_binary(pub_key_b64_url) do
    with {:ok, pub_key} when byte_size(pub_key) == 32 <-
           Base.url_decode64(pub_key_b64_url, padding: false),
         {:ok, signature} when byte_size(signature) == 64 <-
           Base.url_decode64(sig_b64_url, padding: false) do
      message = "cloak-regents-link-v1:" <> link_id <> ":" <> pkce_verifier
      :crypto.verify(:eddsa, :none, message, signature, [pub_key, :ed25519])
    else
      _ -> false
    end
  end

  def verify_ed25519_link_signature?(_link_id, _verifier, _sig, _pub), do: false
end
