defmodule Regents.Patchbay.Offers.Receipt do
  @moduledoc """
  A keyed commitment to the public facts of one offer delivery. Configure
  `:patchbay_offer_receipt_secret` under `:regents` to use a separate key.
  Otherwise the key is derived deterministically from the endpoint secret.
  """

  alias Regents.Patchbay.Offers

  @domain "regents.patchbay.offer_delivery.v1"
  @fields [:campaign_id, :placement_id, :slot, :surface, :context, :delivered_date]

  @spec sign_delivery(map()) :: String.t()
  def sign_delivery(payload) do
    fields = Enum.map(@fields, &{&1, fetch!(payload, &1)})
    json = Jason.encode!(Jason.OrderedObject.new([{:domain, @domain} | fields]))
    Offers.hash(key() <> json)
  end

  @spec verify_delivery(term(), term()) :: :ok | {:error, :invalid_receipt}
  def verify_delivery(payload, <<"0x", hex::binary-size(64)>> = receipt) when is_map(payload) do
    with {:ok, _} <- Base.decode16(hex, case: :lower),
         true <- Plug.Crypto.secure_compare(sign_delivery(payload), receipt) do
      :ok
    else
      _ -> {:error, :invalid_receipt}
    end
  rescue
    _error in [KeyError, Protocol.UndefinedError, Jason.EncodeError, ArgumentError] ->
      {:error, :invalid_receipt}
  end

  def verify_delivery(_, _), do: {:error, :invalid_receipt}

  defp fetch!(map, field) do
    case Map.fetch(map, field) do
      {:ok, value} -> value
      :error -> Map.fetch!(map, Atom.to_string(field))
    end
  end

  defp key do
    secret =
      Application.get_env(:regents, :patchbay_offer_receipt_secret) ||
        Application.get_env(:regents, :secret_key_base) ||
        endpoint_secret_key_base!()

    :crypto.mac(:hmac, :sha256, secret, @domain)
  end

  defp endpoint_secret_key_base! do
    endpoint_key = Module.concat(["RegentsWeb", "Endpoint"])

    case Application.get_env(:regents, endpoint_key, [])[:secret_key_base] do
      secret when is_binary(secret) and secret != "" ->
        secret

      _missing ->
        raise ArgumentError,
              "configure :patchbay_offer_receipt_secret or :secret_key_base under :regents"
    end
  end
end
