defmodule RegentsWeb.Chain.ReceiptCheck do
  @moduledoc """
  Starts or schedules a LiveComponent receipt read for one submitted wallet step.

  The first read runs immediately via `start_async/3`. Subsequent retries
  schedule a `send_update_after/4` message (`%{recheck_onchain_step: hash}`) on
  the LiveComponent instead of sleeping inside a Task process.
  """

  import Phoenix.LiveView, only: [send_update_after: 4, start_async: 3]

  alias RegentChain.Outcome

  @recheck_ms 2_000

  @doc "Starts the first receipt read immediately, or schedules a recheck timer for retries."
  def start(socket, client, %{reads: 0} = press), do: run(socket, client, press)

  def start(%{assigns: %{myself: myself}} = socket, _client, %{hash: hash, reads: reads})
      when reads > 0 and not is_nil(myself) do
    send_update_after(self(), myself, %{recheck_onchain_step: hash}, @recheck_ms)
    socket
  end

  def start(socket, client, press), do: run(socket, client, press)

  @doc "Runs one receipt check immediately via `start_async/3`."
  def run(socket, client, %{hash: hash, review: review, step: step}) do
    start_async(socket, {:onchain_step, hash}, fn ->
      Outcome.of(client, review, step, hash)
    end)
  end
end
