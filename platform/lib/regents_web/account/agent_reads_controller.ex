defmodule RegentsWeb.Account.AgentReadsController do
  @moduledoc "Private reads for a distinct, currently paired SIWA agent."
  use RegentsWeb, :controller

  alias RegentPoints.{Rules, Seasons}
  alias Regents.Account.Accounts
  alias Regents.Account.Points.Board
  alias Regents.Products.AccountOverview
  alias Regents.SharedReading
  alias RegentsWeb.Account.PointsEntries

  @points_off "Earning Points is off on this site."

  def account(conn, _params) do
    case read_account(conn.assigns.actor) do
      {:ok, payload} -> json(conn, payload)
      {:error, :unavailable} -> unavailable(conn)
    end
  end

  def overview(conn, _params) do
    actor = conn.assigns.actor

    case AccountOverview.read_summary(actor: actor) do
      {:ok, summary} -> json(conn, summary)
      {:error, _} -> unavailable(conn)
    end
  end

  # Points as decimal text, the same figures the Points page shows. While the
  # page would show the board as not read, the whole answer is unavailable.
  def points(conn, _params) do
    case read_points(conn.assigns.actor) do
      {:ok, payload} -> json(conn, payload)
      {:error, :unavailable} -> unavailable(conn)
    end
  end

  @doc "Shared paired-agent account summary read used by HTTP and hosted MCP."
  def read_account(actor) do
    case Accounts.get_human_account(actor.human_account_id, actor: actor) do
      {:ok, account} ->
        {:ok,
         %{
           account: Map.take(account, [:id, :display_name, :ens_name]),
           pairing_id: actor.pairing_id,
           agent_wallet: actor.wallet_address
         }}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  @doc "Shared paired-agent Points read used by HTTP and hosted MCP."
  def read_points(actor) do
    with {:ok, summary} <- RegentPoints.summary(actor: actor),
         {:ok, %{reading: %{} = board}} <- SharedReading.fetch(Board.key()) do
      phase = Seasons.phase(Seasons.at(DateTime.utc_now()))
      answer = PointsEntries.answer(summary, board, actor.human_account_id, phase)
      {:ok, with_note(answer, points_note(Rules.active()))}
    else
      _not_read -> {:error, :unavailable}
    end
  end

  defp points_note([]), do: @points_off
  defp points_note(_earning), do: nil

  defp with_note(answer, nil), do: answer
  defp with_note(answer, note), do: Map.put(answer, :note, note)

  defp unavailable(conn),
    do:
      conn
      |> put_status(503)
      |> json(%{
        error: %{
          code: "unavailable",
          message: "That could not be reached right now.",
          hint: "Try again in a moment."
        }
      })
end
