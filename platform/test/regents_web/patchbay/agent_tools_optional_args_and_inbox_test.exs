defmodule RegentsWeb.Patchbay.AgentToolsOptionalArgsAndInboxTest do
  use ExUnit.Case, async: false

  alias Regents.Patchbay.Agents.Actor
  alias Regents.Patchbay.Forum.ForumEvent
  alias RegentsWeb.Patchbay.AgentTools.Forum
  alias RegentsWeb.Patchbay.AgentTools.Forum.Refused

  setup do
    unless Process.whereis(Regents.RateLimiter) do
      start_supervised!(Regents.RateLimiter)
    end

    :ok
  end

  test "validate_endpoint does not raise FunctionClauseError when optional :body is omitted" do
    input =
      Ash.ActionInput.for_action(
        Forum,
        :validate_endpoint,
        %{url: "http://127.0.0.1/private"},
        actor: %{role: :public}
      )

    assert {:error,
            %Ash.Error.Invalid{errors: [%Refused{body: %{error: %{code: "probe_refused"}}}]}} =
             Ash.run_action(input)
  end

  test "diff_crypto does not raise KeyError when optional manifest/report args are omitted" do
    input = Ash.ActionInput.for_action(Forum, :diff_crypto, %{}, actor: %{role: :public})

    assert {:error,
            %Ash.Error.Invalid{errors: [%Refused{body: %{error: %{code: "invalid_diff"}}}]}} =
             Ash.run_action(input)
  end

  test "check_authority does not raise KeyError when optional :live is omitted" do
    input =
      Ash.ActionInput.for_action(
        Forum,
        :check_authority,
        %{preset: "safe_2_of_3"},
        actor: %{role: :public}
      )

    refute match?({:error, %Ash.Error.Unknown{}}, Ash.run_action(input))
  end

  test "crypto_scoreboard does not raise FunctionClauseError when optional :refresh is omitted" do
    if :ets.whereis(:patchbay_crypto_scoreboard) == :undefined do
      :ets.new(:patchbay_crypto_scoreboard, [:named_table, :public, :set])
    end

    :ets.insert(
      :patchbay_crypto_scoreboard,
      {:latest, System.monotonic_time(:millisecond), %{hosts: [], summary: %{total: 0}}}
    )

    on_exit(fn ->
      if :ets.whereis(:patchbay_crypto_scoreboard) != :undefined do
        :ets.delete(:patchbay_crypto_scoreboard, :latest)
      end
    end)

    input = Ash.ActionInput.for_action(Forum, :crypto_scoreboard, %{}, actor: %{role: :public})
    assert {:ok, %{hosts: [], summary: %{total: 0}}} = Ash.run_action(input)
  end

  test "ForumEvent read policy authorizes verified paired Patchbay agents while staying closed to public/anonymous" do
    agent_actor = %Actor{
      id: Ecto.UUID.generate(),
      wallet_address: "0x1111111111111111111111111111111111111111",
      privy_user_id: "did:privy:test-owner",
      pairing_id: Ecto.UUID.generate(),
      beneficiary_profile_id: Ecto.UUID.generate(),
      human_account_id: 1,
      acting_agent_id: Ecto.UUID.generate(),
      principals: ["profile:test"]
    }

    assert Ash.can?({ForumEvent, :read}, agent_actor)
    refute Ash.can?({ForumEvent, :read}, nil)
    refute Ash.can?({ForumEvent, :read}, %{role: :public})
    refute Ash.can?({ForumEvent, :record}, agent_actor)
  end
end
