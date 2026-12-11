defmodule Regents.Test.FakeReceiptVerifier do
  @moduledoc false
  @behaviour RegentPayments.ReceiptVerifier

  @impl true
  def verify_transfer(%{tx_hash: tx_hash} = request) do
    case RegentPayments.ReceiptVerifier.normalize_tx_hash(tx_hash) do
      {:ok, _normalized} ->
        case Process.get(:fake_receipt_verifier_result, :ok) do
          fun when is_function(fun, 1) -> fun.(request)
          result -> result
        end

      {:error, reason} ->
        {:error, reason}
    end
  end
end
