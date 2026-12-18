defmodule Regents.Autolaunch.PrelaunchPolicyTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch

  for {resource, action, feature, pairing_required} <- [
        {Autolaunch.AgentBid, :prepare, :agent_bids, false},
        {Autolaunch.AgentFinish, :prepare, :agent_finish, false},
        {Autolaunch.AgentLaunch, :prepare, :agent_launches, false},
        {Autolaunch.AgentPayment, :prepare, :agent_payments, true},
        {Autolaunch.AgentRobinhoodBid, :prepare, :agent_robinhood_bids, false},
        {Autolaunch.AgentStake, :prepare, :agent_staking, false},
        {Autolaunch.AgentSwap, :prepare, :agent_swaps, true},
        {Autolaunch.CoveredCalls.Market, :prepare_answer, :covered_calls, false}
      ] do
    test "#{inspect(resource)} requires an explicit prelaunch exit and its own authorization" do
      feature = unquote(feature)
      action = {unquote(resource), unquote(action)}
      agent = %{role: :agent}

      previous =
        Enum.map([feature, :prelaunch_read_only], &{&1, Application.fetch_env(:regents, &1)})

      on_exit(fn ->
        for {key, stored} <- previous do
          case stored do
            {:ok, value} -> Application.put_env(:regents, key, value)
            :error -> Application.delete_env(:regents, key)
          end
        end
      end)

      Application.put_env(:regents, feature, :on)
      Application.delete_env(:regents, :prelaunch_read_only)
      refute Ash.can?(action, agent, maybe_is: false)

      for closed <- [true, nil, "false"] do
        Application.put_env(:regents, :prelaunch_read_only, closed)
        refute Ash.can?(action, agent, maybe_is: false)
      end

      Application.put_env(:regents, :prelaunch_read_only, false)
      assert Ash.can?(action, agent, maybe_is: false) == unquote(!pairing_required)
      refute Ash.can?(action, nil, maybe_is: false)
      Application.put_env(:regents, feature, :off)
      refute Ash.can?(action, agent, maybe_is: false)
    end
  end
end
