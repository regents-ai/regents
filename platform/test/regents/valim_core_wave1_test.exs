defmodule Regents.ValimCoreWave1Test do
  use ExUnit.Case, async: false

  alias Regents.A2A
  alias Regents.Account.AccessContext
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.Human
  alias Regents.{ErrorPruner, SharedReading}
  alias Regents.OpenSea.HoldingsCache
  alias Regents.SharedReading.Heal

  describe "Ash.Scope.ToOpts for AccessContext" do
    test "converts anonymous context to nil actor" do
      opts = Ash.Scope.to_opts(AccessContext.anonymous())
      assert Keyword.get(opts, :actor) == nil
      refute Keyword.has_key?(opts, :tenant)
      refute Keyword.has_key?(opts, :authorize?)
    end

    test "converts human context to Human actor with normalized wallets" do
      account = %{
        id: 42,
        wallet_address: "0xAbCd",
        wallet_addresses: ["0xAbCd", "0xEf01"]
      }

      opts = Ash.Scope.to_opts(AccessContext.human(account))

      assert Keyword.get(opts, :actor) == %Human{
               human_account_id: 42,
               wallet_addresses: ["0xabcd", "0xef01"],
               role: :human
             }
    end
  end

  describe "SharedReading persistent_term backing" do
    test "stores large kinds in persistent_term, preserves metadata, and erases on delete" do
      key = {:hidden_sites, "valim-test"}
      on_exit(fn -> SharedReading.delete(key) end)

      payload = %{"domains" => ["example.test", "second.test"]}
      assert :ok = SharedReading.put(key, payload)

      assert {:ok, %{reading: ^payload, degraded?: false, at: %DateTime{} = first_at}} =
               SharedReading.peek(key)

      assert :persistent_term.get({SharedReading, key}) == payload
      assert "valim-test" in SharedReading.ids(:hidden_sites)

      assert :ok = SharedReading.put(key, payload)

      assert {:ok, %{reading: ^payload, degraded?: false, at: %DateTime{} = second_at}} =
               SharedReading.peek(key)

      assert DateTime.compare(second_at, first_at) in [:gt, :eq]

      assert :ok = SharedReading.degraded(key)
      assert {:ok, %{reading: ^payload, degraded?: true}} = SharedReading.peek(key)

      assert :ok = SharedReading.delete(key)
      assert :error = SharedReading.peek(key)
      assert :persistent_term.get({SharedReading, key}, :erased) == :erased
    end
  end

  describe "Oban worker uniqueness" do
    test "ErrorPruner and SharedReading.Heal declare unique options" do
      assert Keyword.get(ErrorPruner.__opts__(), :unique) == [
               period: :infinity,
               states: [:available, :scheduled, :executing, :retryable]
             ]

      assert Keyword.get(Heal.__opts__(), :unique) == [
               period: 60,
               keys: [:kind],
               states: [:available, :scheduled, :executing, :retryable]
             ]
    end
  end

  describe "A2A.Task atomic terminal-state guards" do
    test "allows transitions from non-terminal states and rejects transitions or cancels from terminal states" do
      owner = %{a2a_owner_key: "agent:test-owner", role: :agent}
      system = %{role: :system}

      {:ok, task} =
        A2A.create_task(
          %{
            context_id: "ctx-atomic-1",
            skill_id: "patchbay-triage",
            owner_key: owner.a2a_owner_key,
            state: :submitted
          },
          actor: owner
        )

      on_exit(fn -> _ = A2A.delete_task(task, actor: system) end)

      {:ok, working} = A2A.transition_task(task, %{state: :working}, actor: system)
      assert working.state == :working

      {:ok, completed} = A2A.transition_task(working, %{state: :completed}, actor: system)
      assert completed.state == :completed

      assert {:error, %Ash.Error.Invalid{}} =
               A2A.transition_task(completed, %{state: :working}, actor: system)

      assert {:error, %Ash.Error.Invalid{}} =
               A2A.cancel_task(completed, %{status_message: %{"role" => "agent"}}, actor: owner)
    end
  end

  describe "OpenSea.HoldingsCache ETS fast-path and Task.Supervisor isolation" do
    test "serves hits from ETS, invalidates cleanly, and survives crashing loaders" do
      addr = "0x" <> Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)
      counter = :counters.new(1, [])

      assert {:ok, [:nft_1]} =
               HoldingsCache.fetch(addr, fn ->
                 :counters.add(counter, 1, 1)
                 {:ok, [:nft_1]}
               end)

      assert {:ok, [:nft_1]} =
               HoldingsCache.fetch(addr, fn ->
                 :counters.add(counter, 1, 1)
                 {:ok, [:nft_2]}
               end)

      assert :counters.get(counter, 1) == 1

      assert :ok = HoldingsCache.invalidate(addr)

      assert {:ok, [:nft_2]} =
               HoldingsCache.fetch(addr, fn ->
                 :counters.add(counter, 1, 1)
                 {:ok, [:nft_2]}
               end)

      assert :counters.get(counter, 1) == 2

      crash_addr = "0x" <> Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)

      assert {:error, :unavailable} =
               HoldingsCache.fetch(crash_addr, fn -> raise "boom" end)

      assert is_pid(Process.whereis(HoldingsCache))
    end
  end

  describe "SessionAuthority PubSub invalidation" do
    test "invalidate_lineage broadcasts revocation on SessionAuthority.topic/1" do
      lineage = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
      topic = SessionAuthority.topic(lineage)
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, topic)

      assert :ok = SessionAuthority.invalidate_lineage(lineage)
      assert_receive {SessionAuthority, :revoked}
    end
  end
end
