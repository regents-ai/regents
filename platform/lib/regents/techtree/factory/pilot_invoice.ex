defmodule Regents.Techtree.Factory.PilotInvoice do
  @moduledoc """
  Frozen USDC payment and refund terms for prepaid factory work. A sponsor
  relays the wallet's EIP-3009 authorization. Each order and direction has its
  own nonce that Base USDC accepts once, including across relayers and retries.
  """
  alias RegentChain.{Abi, Event}
  alias Regents.Chain.Abi, as: ChainAbi
  alias Regents.Chain.{Address, Rpc}
  alias Regents.Techtree.Factory.{Order, PaymentRails}

  @domain_types Enum.map(
                  [
                    {"name", "string"},
                    {"version", "string"},
                    {"chainId", "uint256"},
                    {"verifyingContract", "address"}
                  ],
                  fn {name, type} -> %{name: name, type: type} end
                )
  @transfer_types Enum.map(
                    [
                      {"from", "address"},
                      {"to", "address"},
                      {"value", "uint256"},
                      {"validAfter", "uint256"},
                      {"validBefore", "uint256"},
                      {"nonce", "bytes32"}
                    ],
                    fn {name, type} -> %{name: name, type: type} end
                  )
  @zero "0x" <> String.duplicate("0", 40)
  @authorization "AuthorizationUsed(address,bytes32)"
  @transfer "Transfer(address,address,uint256)"

  def treasury do
    case Address.normalize(Application.get_env(:regents, :techtree_pilot_treasury)) do
      {:ok, address} ->
        if address not in [@zero, String.downcase(ChainAbi.usdc_address())], do: address

      :error ->
        nil
    end
  end

  def details(%{state: :intake}), do: nil

  def details(order) do
    if Order.pilot?(order) and not Order.stripe_rail?(order) do
      rail_for_direction(
        order,
        :charge,
        order.payer_wallet,
        order.treasury_wallet,
        order.accepted_max_cents,
        charge_status(order)
      )
    end
  end

  defp charge_status(%{paid_at: %DateTime{}}), do: "paid"
  defp charge_status(%{state: :cancelled}), do: "cancelled"
  defp charge_status(_), do: "awaiting_payment"

  def refund(%{state: state, paid_at: paid_at, refund_cents: cents} = order)
      when state in [:delivered, :failed, :cancelled] and not is_nil(paid_at) and
             is_integer(cents) and cents > 0 do
    if Order.pilot?(order) and not Order.stripe_rail?(order) do
      rail_for_direction(
        order,
        :refund,
        order.treasury_wallet,
        order.payer_wallet,
        cents,
        if(order.refunded_at, do: "refunded", else: "due")
      )
    end
  end

  def refund(_), do: nil

  defp rail_for_direction(order, direction, from, to, cents, status) do
    case PaymentRails.parse_rail_from_reference(Map.get(order, :payment_reference)) do
      {:stripe, _} ->
        nil

      {:tempo, rail_meta} ->
        rail_terms(order, direction, from, to, cents, status, rail_meta, nil)

      {:arc, rail_meta} ->
        rail_terms(
          order,
          direction,
          from,
          to,
          cents,
          status,
          rail_meta,
          PaymentRails.arc_signing_domain()
        )

      :base ->
        terms(order, direction, from, to, cents, status)
    end
  end

  defp rail_terms(order, direction, from, to, cents, status, rail_meta, signing_domain) do
    nonce =
      "0x" <>
        Base.encode16(:crypto.hash(:sha256, "#{order.offer}:#{order.id}:#{direction}"),
          case: :lower
        )

    amount = cents * 10_000

    typed =
      if is_map(signing_domain) do
        expiry =
          DateTime.utc_now() |> DateTime.to_unix() |> div(3600) |> then(&((&1 + 24) * 3600))

        %{
          "domain" => %{
            "name" => signing_domain["name"],
            "version" => signing_domain["version"],
            "chainId" => rail_meta.chain_id,
            "verifyingContract" => rail_meta.asset
          },
          "primaryType" => "TransferWithAuthorization",
          "types" => %{
            "EIP712Domain" => @domain_types,
            "TransferWithAuthorization" => @transfer_types
          },
          "message" => %{
            "from" => from,
            "to" => to,
            "value" => Integer.to_string(amount),
            "validAfter" => "0",
            "validBefore" => Integer.to_string(expiry),
            "nonce" => nonce
          }
        }
      end

    %{
      status: status,
      from: from,
      to: to,
      nonce: nonce,
      reference: nonce,
      amount_usdc_micro: amount,
      rail: rail_meta.rail,
      network: rail_meta.network,
      chain_id: rail_meta.chain_id,
      asset: rail_meta.asset,
      usdc: rail_meta.asset,
      typed_data: typed
    }
  end

  defp terms(order, direction, from, to, cents, status) do
    nonce =
      "0x" <>
        Base.encode16(:crypto.hash(:sha256, "#{order.offer}:#{order.id}:#{direction}"),
          case: :lower
        )

    amount = cents * 10_000
    usdc = ChainAbi.usdc_address() |> String.downcase()
    # A new signature after expiry uses the same nonce, so only one can land.
    domain = %{
      "name" => "USD Coin",
      "version" => "2",
      "chainId" => 8453,
      "verifyingContract" => usdc
    }

    expiry = DateTime.utc_now() |> DateTime.to_unix() |> div(3600) |> then(&((&1 + 24) * 3600))

    message = %{
      "from" => from,
      "to" => to,
      "value" => Integer.to_string(amount),
      "validAfter" => "0",
      "validBefore" => Integer.to_string(expiry),
      "nonce" => nonce
    }

    typed = %{
      "domain" => domain,
      "primaryType" => "TransferWithAuthorization",
      "types" => %{
        "EIP712Domain" => @domain_types,
        "TransferWithAuthorization" => @transfer_types
      },
      "message" => message
    }

    %{
      status: status,
      from: from,
      to: to,
      nonce: nonce,
      reference: nonce,
      amount_usdc_micro: amount,
      chain_id: 8453,
      usdc: usdc,
      typed_data: typed
    }
  end

  def sealed_charge(order, signature, expiry) do
    with true <- is_integer(expiry) or is_binary(expiry),
         %{typed_data: typed} <- details(order),
         true <- is_binary(signature) and Regex.match?(~r/\A0x[[:xdigit:]]{130}\z/, signature),
         {seconds, ""} <- Integer.parse(to_string(expiry)),
         now = System.system_time(:second),
         true <- seconds > now and seconds <= now + 86_400,
         typed = put_in(typed, ["message", "validBefore"], Integer.to_string(seconds)),
         {:ok, digest} <- X402.EIP3009.eip712_digest(typed["domain"], typed["message"]),
         {:ok, signer} <- X402.EIP3009.recover_signer(digest, signature),
         true <- Address.equal?(signer, order.payer_wallet) do
      data = %{typed_data: typed, signature: signature}
      {:ok, Phoenix.Token.encrypt(secret(), "techtree-pilot-charge:" <> order.id, data)}
    else
      _ -> {:error, "The signature does not match this order’s payment authorization."}
    end
  end

  def open_charge(
        %{payment_authorization: sealed, state: :awaiting_payment, paid_at: nil} = order
      )
      when is_binary(sealed) do
    case Phoenix.Token.decrypt(secret(), "techtree-pilot-charge:" <> order.id, sealed,
           max_age: 86_400
         ) do
      {:ok, %{typed_data: %{"message" => %{"validBefore" => expiry}}} = charge} ->
        if String.to_integer(expiry) > System.system_time(:second), do: charge

      _ ->
        nil
    end
  end

  def open_charge(_order), do: nil

  defp secret, do: Application.fetch_env!(:regents, RegentsWeb.Endpoint)[:secret_key_base]

  def verify(%{rail: "tempo_mpp"} = terms, tx_hash) do
    case PaymentRails.verify_tempo_transfer_hash(
           tx_hash,
           terms.from,
           terms.to,
           terms.amount_usdc_micro
         ) do
      {:ok, receipt} -> {:ok, receipt}
      {:error, _reason} -> {:error, "No matching, confirmed Tempo USDC.e transfer was found."}
    end
  end

  def verify(%{rail: rail} = terms, tx_hash) when rail in ["arc_x402", "arc_usdc"] do
    case PaymentRails.verify_arc_transfer_hash(
           tx_hash,
           terms.from,
           terms.to,
           terms.amount_usdc_micro
         ) do
      {:ok, receipt} -> {:ok, receipt}
      {:error, _reason} -> {:error, "No matching, confirmed Arc USDC transfer was found."}
    end
  end

  def verify(%{rail: rail}, _tx_hash) when rail not in [nil, "base"] do
    {:error,
     "Automated on-chain receipt verification supports Base Mainnet only (order rail is #{rail})."}
  end

  def verify(%{} = terms, tx_hash) do
    with {:ok, hash} <- Abi.hash(tx_hash),
         {:ok, head} <- Rpc.safe_block(),
         {:ok, %{"status" => "0x1", "logs" => logs, "transactionHash" => receipt_hash} = receipt} <-
           Rpc.request("eth_getTransactionReceipt", [hash]),
         {:ok, ^hash} <- Abi.hash(receipt_hash),
         {:ok, sponsor} <- Address.normalize(receipt["from"]),
         true <- sponsor != terms.from,
         {:ok, number} <- Abi.quantity(receipt["blockNumber"]),
         {:ok, block_hash} <- Abi.hash(receipt["blockHash"]),
         true <- number <= head.number,
         {:ok, true} <- Rpc.canonical?(%{number: number, hash: block_hash}),
         {:ok, index} <- transfer_log(logs, terms) do
      {:ok, %{hash: hash, log_index: index}}
    else
      _ -> {:error, "No matching, confirmed sponsored USDC transfer was found."}
    end
  end

  def verify(_, _), do: {:error, "No payment is due for this order."}

  # Base USDC emits AuthorizationUsed followed immediately by Transfer. Pair the
  # events inside this token so another operation in a batch cannot lend its amount.
  defp transfer_log(logs, terms) when is_list(logs) do
    logs
    |> Enum.filter(&Address.equal?(&1["address"], terms.usdc))
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find_value(:error, fn [authorization, transfer] ->
      with {:ok, {[authorizer, nonce], []}} <-
             Event.one([authorization], @authorization, terms.usdc, 2, 0),
           {:ok, from} <- Event.address(authorizer),
           true <- from == terms.from,
           {:ok, bytes} <- Abi.bytes(terms.nonce),
           true <- nonce == :binary.decode_unsigned(bytes),
           {:ok, {[^authorizer, recipient], [amount]}} <-
             Event.one([transfer], @transfer, terms.usdc, 2, 1),
           {:ok, to} <- Event.address(recipient),
           true <- to == terms.to and amount == terms.amount_usdc_micro,
           {:ok, index} <- Abi.quantity(transfer["logIndex"]) do
        {:ok, index}
      else
        _ -> nil
      end
    end)
  end

  defp transfer_log(_, _), do: :error
end
