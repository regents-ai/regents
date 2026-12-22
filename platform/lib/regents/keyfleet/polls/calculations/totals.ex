defmodule Regents.Keyfleet.Polls.Calculations.Totals do
  @moduledoc """
  A closed poll's result as the fleet's members read it: each choice's count of votes, in
  the order the choices were listed, without who voted. Nil while the poll is
  open, so no one sees which way it leans before it closes.
  """
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: [:choices, :vote_choices, :closes_at, :ended_at]

  @impl true
  def calculate(polls, _opts, context) do
    now = Map.get(context.source_context || %{}, :polls_now) || DateTime.utc_now()
    Enum.map(polls, &if(Regents.Keyfleet.Polls.open?(&1, now), do: nil, else: tally(&1)))
  end

  @doc """
  Resolves `{open?, totals}` from a single clock instant so a poll that crosses
  its close boundary between query and render never presents as closed with nil
  totals or open with non-nil totals.
  """
  def snapshot(poll, now \\ DateTime.utc_now()) do
    cond do
      is_list(poll.totals) ->
        {false, poll.totals}

      Regents.Keyfleet.Polls.open?(poll, now) ->
        {true, nil}

      is_list(Map.get(poll, :vote_choices)) ->
        {false, tally(poll)}

      true ->
        {false, nil}
    end
  end

  @doc "Counts each choice's votes in the order the choices were listed."
  def tally(poll) do
    counts = Enum.frequencies(poll.vote_choices)
    Enum.map(poll.choices, &%{choice: &1, votes: Map.get(counts, &1, 0)})
  end
end
