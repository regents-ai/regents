defmodule RegentsWeb.Autolaunch.OnchainCalls do
  @moduledoc false
  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [send_update_after: 4, start_async: 3]
  alias Regents.Autolaunch.Chain.Calls
  alias RegentsWeb.Autolaunch.OnchainSteps

  @recheck_ms 2_000
  @read_limit 90
  @kept 8

  def init(socket), do: assign(socket, atomic: nil, batches: [])

  def atomic(
        %{assigns: %{review: %{id: id}}} = socket,
        %{"review_id" => id, "atomic" => false, "refused" => true}
      ) do
    assign(socket,
      atomic: nil,
      press_note: "Your wallet can send these steps one at a time. Continue with the next step."
    )
  end

  def atomic(%{assigns: %{review: %{id: id}}} = socket, %{"review_id" => id, "atomic" => atomic})
      when is_boolean(atomic),
      do: assign(socket, atomic: if(atomic, do: id))

  def atomic(socket, _params), do: socket
  def offered?(%{review: nil}), do: false

  def offered?(%{review: review, atomic: atomic, batches: batches, presses: presses}) do
    atomic == review.id and
      (Enum.any?(batches, &(&1.review.id == review.id)) or
         Enum.all?(review.steps, &is_nil(OnchainSteps.entry(presses, review, &1.step))))
  end

  def newest(batches, %{id: id}), do: Enum.find(batches, &(&1.review.id == id))
  def state(nil), do: :ready
  def state(%{outcome: :failed}), do: :ready
  def state(%{outcome: outcome}) when outcome in [:sent, :unconfirmed], do: :sent
  def state(%{outcome: :pending, reads: reads}) when reads >= @read_limit, do: :stalled
  def state(%{outcome: :pending}), do: :sent
  def state(%{outcome: outcome}) when outcome in [:confirmed, :nothing], do: :done
  def state(%{outcome: :reverted}), do: :reverted
  def state(%{outcome: :not_this_step}), do: :other

  def sent(
        %{assigns: %{review: %{id: id} = review}} = socket,
        %{"review_id" => id, "calls_id" => calls_id},
        proof
      )
      when is_binary(calls_id) and byte_size(calls_id) in 1..1024 and is_map(proof) do
    entry = %{id: calls_id, review: review, proof: proof, hash: nil, outcome: :sent, reads: 0}

    assign(socket,
      batches:
        Enum.take([entry | Enum.reject(socket.assigns.batches, &(&1.id == calls_id))], @kept),
      press_note: nil
    )
  end

  def sent(socket, _params, _proof), do: socket

  def landed(socket, %{"calls_id" => calls_id, "transaction_hash" => hash})
      when is_binary(hash) do
    if Regex.match?(~r/\A0x[0-9a-fA-F]{64}\z/, hash) do
      with_entry(socket, calls_id, [:sent, :unconfirmed], fn entry ->
        entry = %{entry | hash: String.downcase(hash), outcome: :pending, reads: 0}
        {entry, &check(&1, entry)}
      end)
    else
      socket
    end
  end

  def landed(socket, _params), do: socket

  def failed(socket, %{"calls_id" => calls_id}),
    do: with_entry(socket, calls_id, [:sent], &{%{&1 | outcome: :failed}, nil})

  def failed(socket, _params), do: socket

  def unconfirmed(socket, %{"calls_id" => calls_id}),
    do: with_entry(socket, calls_id, [:sent], &{%{&1 | outcome: :unconfirmed}, nil})

  def unconfirmed(socket, _params), do: socket

  def check_again(socket, hash) do
    case Enum.find(socket.assigns.batches, &(&1.hash == hash and state(&1) == :stalled)) do
      nil ->
        socket

      entry ->
        with_entry(socket, entry.id, [:pending], fn entry ->
          entry = %{entry | reads: 0}
          {entry, &check(&1, entry)}
        end)
    end
  end

  def follows?(batches, hash), do: Enum.any?(batches, &(&1.hash == hash))

  def checked(socket, calls_id, result, confirmed, reverted) do
    answer =
      case result do
        {:ok, answer} -> answer
        {:exit, _reason} -> :unanswered
      end

    with_entry(socket, calls_id, [:pending], fn entry ->
      entry = %{entry | outcome: outcome(answer), reads: entry.reads + 1}

      cond do
        entry.outcome == :pending and entry.reads < @read_limit ->
          {entry, &check(&1, entry)}

        entry.outcome == :confirmed ->
          {entry, &(&1 |> OnchainSteps.refresh_chain(entry) |> confirmed.(entry))}

        entry.outcome == :nothing ->
          {entry, &confirmed.(&1, entry)}

        entry.outcome == :reverted ->
          {entry, &reverted.(&1, entry)}

        true ->
          {entry, nil}
      end
    end)
  end

  defp outcome({:ok, outcome}) when outcome in [:pending, :confirmed, :nothing, :reverted],
    do: outcome

  defp outcome({:error, :not_this_step}), do: :not_this_step
  defp outcome(_unanswered), do: :pending

  defp with_entry(socket, calls_id, outcomes, change) do
    case Enum.find(socket.assigns.batches, &(&1.id == calls_id and &1.outcome in outcomes)) do
      nil ->
        socket

      entry ->
        {entry, next} = change.(entry)
        batches = Enum.map(socket.assigns.batches, &if(&1.id == calls_id, do: entry, else: &1))
        socket = assign(socket, batches: batches)
        if next, do: next.(socket), else: socket
    end
  end

  def recheck(socket, calls_id) do
    case Enum.find(socket.assigns.batches, &(&1.id == calls_id and &1.outcome == :pending)) do
      nil -> socket
      entry -> run_check(socket, entry)
    end
  end

  defp check(socket, %{reads: 0} = entry), do: run_check(socket, entry)

  defp check(%{assigns: %{myself: myself}} = socket, %{id: calls_id, reads: reads})
       when reads > 0 and not is_nil(myself) do
    send_update_after(self(), myself, %{recheck_onchain_calls: calls_id}, @recheck_ms)
    socket
  end

  defp check(socket, entry), do: run_check(socket, entry)

  defp run_check(socket, %{id: calls_id, hash: hash, review: review, proof: proof}) do
    start_async(socket, {:onchain_calls, calls_id}, fn ->
      Calls.outcome(review, hash, proof)
    end)
  end
end
