defmodule Regents.Autolaunch.LaunchedDrafts do
  @moduledoc false
  alias Regents.Account.Actors.System

  @system %System{}
  @type kind :: :revstake | :memestock

  def clear(kind, account_id, name, symbol) do
    case cleared(kind, account_id, name, symbol) do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, Ash.Error.to_error_class(errors)}
    end
  end

  defp cleared(:revstake, account_id, name, symbol) do
    account_id
    |> Regents.Autolaunch.query_to_launch_draft_naming_listed_launch(name, symbol, actor: @system)
    |> Regents.Autolaunch.clear_launch_draft(actor: @system)
  end

  defp cleared(:memestock, account_id, name, symbol) do
    account_id
    |> Regents.Autolaunch.query_to_stocks_launch_draft_naming_listed_launch(name, symbol,
      actor: @system
    )
    |> Regents.Autolaunch.clear_stocks_launch_draft(actor: @system)
  end
end
