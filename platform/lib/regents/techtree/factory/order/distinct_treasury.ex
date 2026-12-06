defmodule Regents.Techtree.Factory.Order.DistinctTreasury do
  @moduledoc false
  use Ash.Resource.Validation

  alias Regents.Techtree.Factory.PilotInvoice

  @message "Configure a refundable treasury distinct from the customer wallet."

  @impl true
  def validate(changeset, _opts, _context) do
    case PilotInvoice.treasury() do
      treasury when is_binary(treasury) and treasury != changeset.data.payer_wallet ->
        :ok

      _ ->
        {:error, field: :treasury_wallet, message: @message}
    end
  end

  @impl true
  def atomic(_changeset, _opts, _context) do
    case PilotInvoice.treasury() do
      treasury when is_binary(treasury) ->
        {:atomic, [:payer_wallet], expr(payer_wallet == ^treasury),
         expr(
           error(Ash.Error.Changes.InvalidAttribute, %{
             field: :treasury_wallet,
             value: ^treasury,
             message: ^@message
           })
         )}

      _ ->
        {:error,
         Ash.Error.Changes.InvalidAttribute.exception(
           field: :treasury_wallet,
           message: @message
         )}
    end
  end
end
