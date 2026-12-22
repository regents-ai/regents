defmodule Regents.Keyfleet.Polls do
  @moduledoc """
  A fleet's polls: one question, its choices, and one vote for each Key.

  Anyone holding one of the fleet's Keys, or a shard of one, starts a poll: a
  person on the fleet's polls page, or an agent (an agent paired with a person
  takes part as that person's Key). A Key starts one poll in any 24 hours,
  counted from when it last started one. The starter chooses how long it
  stays open, from 1 to 60 minutes, and may end it early.

  While it is open, every Key of the fleet votes once, for one of its
  choices; several agents behind one Key share its vote, and the first vote
  sent for the Key counts. Votes stay hidden until the poll closes. A closed
  poll's result is each choice's count of votes. Polls bind no one to
  anything.

  Polls are for the fleet alone: only its members (`Regents.Keyfleet.Access`) read
  its polls, their notes, how many votes each has drawn and, once closed,
  each choice's count and what each Key voted and why.

  Starting and ending a poll is announced on `fleet_topic/1`, and each vote on
  the poll's `topic/1`, so pages showing them read them again.
  """
  use Ash.Domain

  alias Regents.Account.Actors.Agent
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Polls.Poll)

    register_resource(Regents.Keyfleet.Polls.Vote)
  end

  @doc "Where a poll announces each vote, and its ending, as `\"poll_changed\"`."
  def topic(poll_id), do: "keyfleet:poll:#{poll_id}"

  @doc "Where a fleet announces a poll started or ended, as `\"polls_changed\"`."
  def fleet_topic(fleet_id), do: "keyfleet:polls:#{fleet_id}"

  @doc """
  The Key `actor` takes part as in the fleet's polls, as `%{key: token_id,
  wallet: wallet}`, or nil: by `Regents.Keyfleet.Keys.identity/2`, so a person is the
  highest-ranked Key their wallets hold, an agent the Key its own wallet
  holds, the Key its person put it on or a Key it holds a shard of, and an
  agent paired with a person here otherwise that person's Key. `wallet` is
  the one that acted: the agent's own, or the person's wallet holding the
  Key. `for_person` says the agent takes part for its person.
  """
  def voter(actor, fleet_id) do
    case Regents.Keyfleet.Keys.identity(actor, fleet_id) do
      nil ->
        nil

      %{token_id: token_id, wallet: wallet} = identity ->
        %{
          key: token_id,
          wallet: acting_wallet(actor, wallet),
          for_person: Map.get(identity, :for_person, false)
        }
    end
  end

  defp acting_wallet(%Agent{wallet_address: wallet}, _key_wallet), do: wallet
  defp acting_wallet(_person, key_wallet), do: key_wallet

  @doc "Whether the poll still takes votes: not ended, and not past its time."
  def open?(poll, now \\ DateTime.utc_now()),
    do: is_nil(poll.ended_at) and DateTime.after?(poll.closes_at, now)

  @doc "When the poll closed or will close: when it was ended, or else its chosen time."
  def closed_at(%{ended_at: nil, closes_at: closes_at}), do: closes_at
  def closed_at(%{ended_at: ended_at}), do: ended_at

  @doc """
  Resolves `{open?, totals}` from one clock instant so open state and totals
  never disagree across the close boundary.
  """
  defdelegate snapshot(poll, now \\ DateTime.utc_now()),
    to: Regents.Keyfleet.Polls.Calculations.Totals

  delegate_interface(Regents.Keyfleet.Polls.Poll, [
    {:can_end_poll, 3},
    {:can_end_poll, 4},
    {:can_end_poll, 5},
    {:can_end_poll?, 3},
    {:can_end_poll?, 4},
    {:can_end_poll?, 5},
    {:can_get_poll, 3},
    {:can_get_poll, 4},
    {:can_get_poll, 5},
    {:can_get_poll?, 3},
    {:can_get_poll?, 4},
    {:can_get_poll?, 5},
    {:can_last_started, 3},
    {:can_last_started, 4},
    {:can_last_started, 5},
    {:can_last_started?, 3},
    {:can_last_started?, 4},
    {:can_last_started?, 5},
    {:can_list_polls, 2},
    {:can_list_polls, 3},
    {:can_list_polls, 4},
    {:can_list_polls?, 2},
    {:can_list_polls?, 3},
    {:can_list_polls?, 4},
    {:can_polls_started_before, 5},
    {:can_polls_started_before, 6},
    {:can_polls_started_before, 7},
    {:can_polls_started_before?, 5},
    {:can_polls_started_before?, 6},
    {:can_polls_started_before?, 7},
    {:can_polls_stopped_before, 5},
    {:can_polls_stopped_before, 6},
    {:can_polls_stopped_before, 7},
    {:can_polls_stopped_before?, 5},
    {:can_polls_stopped_before?, 6},
    {:can_polls_stopped_before?, 7},
    {:can_start_poll, 1},
    {:can_start_poll, 2},
    {:can_start_poll, 3},
    {:can_start_poll?, 1},
    {:can_start_poll?, 2},
    {:can_start_poll?, 3},
    {:changeset_to_end_poll, 2},
    {:changeset_to_end_poll, 3},
    {:changeset_to_end_poll, 4},
    {:changeset_to_start_poll, 0},
    {:changeset_to_start_poll, 1},
    {:changeset_to_start_poll, 2},
    {:end_poll, 2},
    {:end_poll, 3},
    {:end_poll, 4},
    {:end_poll!, 2},
    {:end_poll!, 3},
    {:end_poll!, 4},
    {:get_poll, 2},
    {:get_poll, 3},
    {:get_poll, 4},
    {:get_poll!, 2},
    {:get_poll!, 3},
    {:get_poll!, 4},
    {:last_started, 2},
    {:last_started, 3},
    {:last_started, 4},
    {:last_started!, 2},
    {:last_started!, 3},
    {:last_started!, 4},
    {:list_polls, 1},
    {:list_polls, 2},
    {:list_polls, 3},
    {:list_polls!, 1},
    {:list_polls!, 2},
    {:list_polls!, 3},
    {:polls_started_before, 4},
    {:polls_started_before, 5},
    {:polls_started_before, 6},
    {:polls_started_before!, 4},
    {:polls_started_before!, 5},
    {:polls_started_before!, 6},
    {:polls_stopped_before, 4},
    {:polls_stopped_before, 5},
    {:polls_stopped_before, 6},
    {:polls_stopped_before!, 4},
    {:polls_stopped_before!, 5},
    {:polls_stopped_before!, 6},
    {:query_to_get_poll, 2},
    {:query_to_get_poll, 3},
    {:query_to_get_poll, 4},
    {:query_to_last_started, 2},
    {:query_to_last_started, 3},
    {:query_to_last_started, 4},
    {:query_to_list_polls, 1},
    {:query_to_list_polls, 2},
    {:query_to_list_polls, 3},
    {:query_to_polls_started_before, 4},
    {:query_to_polls_started_before, 5},
    {:query_to_polls_started_before, 6},
    {:query_to_polls_stopped_before, 4},
    {:query_to_polls_stopped_before, 5},
    {:query_to_polls_stopped_before, 6},
    {:start_poll, 0},
    {:start_poll, 1},
    {:start_poll, 2},
    {:start_poll!, 0},
    {:start_poll!, 1},
    {:start_poll!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Polls.Vote, [
    {:can_cast_vote, 1},
    {:can_cast_vote, 2},
    {:can_cast_vote, 3},
    {:can_cast_vote?, 1},
    {:can_cast_vote?, 2},
    {:can_cast_vote?, 3},
    {:can_my_vote, 3},
    {:can_my_vote, 4},
    {:can_my_vote, 5},
    {:can_my_vote?, 3},
    {:can_my_vote?, 4},
    {:can_my_vote?, 5},
    {:can_votes_in_poll, 3},
    {:can_votes_in_poll, 4},
    {:can_votes_in_poll, 5},
    {:can_votes_in_poll?, 3},
    {:can_votes_in_poll?, 4},
    {:can_votes_in_poll?, 5},
    {:cast_vote, 0},
    {:cast_vote, 1},
    {:cast_vote, 2},
    {:cast_vote!, 0},
    {:cast_vote!, 1},
    {:cast_vote!, 2},
    {:changeset_to_cast_vote, 0},
    {:changeset_to_cast_vote, 1},
    {:changeset_to_cast_vote, 2},
    {:my_vote, 2},
    {:my_vote, 3},
    {:my_vote, 4},
    {:my_vote!, 2},
    {:my_vote!, 3},
    {:my_vote!, 4},
    {:query_to_my_vote, 2},
    {:query_to_my_vote, 3},
    {:query_to_my_vote, 4},
    {:query_to_votes_in_poll, 2},
    {:query_to_votes_in_poll, 3},
    {:query_to_votes_in_poll, 4},
    {:votes_in_poll, 2},
    {:votes_in_poll, 3},
    {:votes_in_poll, 4},
    {:votes_in_poll!, 2},
    {:votes_in_poll!, 3},
    {:votes_in_poll!, 4}
  ])
end
