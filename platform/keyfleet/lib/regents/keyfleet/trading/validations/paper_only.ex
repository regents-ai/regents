defmodule Regents.Keyfleet.Trading.Validations.PaperOnly do
  @moduledoc """
  Hard non-custodial guardrail: rejects any non-paper execution mode on
  Keyfleet Trading Fleet orders (`execution_mode` must always be `:paper`).
  Live sovereign execution stays strictly on the user's own Coinbase MCP,
  Supertake, or wallet rails.
  """
  use Ash.Resource.Validation

  @impl true
  def validate(changeset, _opts, _context) do
    case Ash.Changeset.get_attribute(changeset, :execution_mode) do
      :paper ->
        :ok

      nil ->
        :ok

      other ->
        {:error,
         field: :execution_mode,
         message:
           "Live trading is prohibited in Keyfleet (#{inspect(other)} rejected). Keyfleet Trading Fleets run deterministic paper ledgers only; execute live orders on your own Coinbase MCP or personal wallet."}
    end
  end
end
