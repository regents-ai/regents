defmodule Regents.Keyfleet.TradingTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.{Agent, Human, System}
  alias Regents.Keyfleet.{Chain, Fleets, Keys, Trading}
  alias Regents.Keyfleet.Trading.{PaperMath, Take}
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer

  @wallet_1 "0x0000000000000000000000000000000000000101"
  @wallet_2 "0x0000000000000000000000000000000000000202"
  @agent_wallet_1 "0x0000000000000000000000000000000000000a01"
  @agent_wallet_2 "0x0000000000000000000000000000000000000a02"

  setup_all do
    started_repo? = ensure_test_repo!()
    started_pubsub? = ensure_pubsub!()

    on_exit(fn ->
      if started_repo? do
        try do
          if pid = Process.whereis(Regents.Repo), do: GenServer.stop(pid)
        catch
          :exit, _ -> :ok
        end
      end

      if started_pubsub? do
        try do
          if pid = Process.whereis(Regents.PubSub), do: Supervisor.stop(pid)
        catch
          :exit, _ -> :ok
        end
      end
    end)

    :ok
  end

  defp ensure_pubsub! do
    if Process.whereis(Regents.PubSub) do
      false
    else
      {:ok, _} = Supervisor.start_link([{Phoenix.PubSub, name: Regents.PubSub}], strategy: :one_for_one)
      true
    end
  end

  defp ensure_test_repo! do
    if Process.whereis(Regents.Repo) do
      migrate_keyfleet!()
      false
    else
      db_name = Elixir.System.get_env("REGENTS_TRADING_TEST_DB", "regents_p1_trading_core_test")
      user = Elixir.System.get_env("USER") || "postgres"

      repo_opts = [
        username: user,
        password: nil,
        hostname: "127.0.0.1",
        port: 5432,
        database: db_name,
        pool_size: 5
      ]

      case Ecto.Adapters.Postgres.storage_up(repo_opts) do
        :ok -> :ok
        {:error, :already_up} -> :ok
        {:error, reason} -> raise "failed to ensure test DB #{db_name}: #{inspect(reason)}"
      end

      Application.put_env(:regents, Regents.Repo, repo_opts)
      {:ok, _pid} = Regents.Repo.start_link(repo_opts)
      migrate_keyfleet!()
      true
    end
  end

  defp migrate_keyfleet! do
    Regents.Release.prepare_database!(Regents.Repo)
    Fleets.bootstrap_catalog!()
    :ok
  end

  defp in_rollback(fun) do
    assert {:error, :checked} =
             Regents.Repo.transaction(
               fn ->
                 fun.()
                 Regents.Repo.rollback(:checked)
               end,
               timeout: 60_000
             )
  end

  defp attach_key!(fleet_id, token_id, wallet, seq) do
    if is_nil(Chain.get_cursor!(fleet_id, actor: %System{})) do
      cursor = Chain.open_cursor!(%{fleet_id: fleet_id, next_block: 1}, actor: %System{})

      cursor
      |> Ash.Changeset.for_update(
        :advance,
        %{
          next_block: 200,
          head_block: 200,
          head_block_hash: "0x" <> String.duplicate("a", 64),
          observed_at: DateTime.utc_now()
        },
        actor: %System{}
      )
      |> Ash.update!()
    end

    hex =
      seq
      |> Integer.to_string(16)
      |> String.downcase()
      |> String.pad_leading(64, "0")

    Keys.record_epoch!(
      %{
        fleet_id: fleet_id,
        token_id: token_id,
        ownership_epoch: 1,
        owner_wallet: wallet,
        block_number: 100 + seq,
        block_hash: "0x" <> hex,
        transaction_hash: "0x" <> hex,
        log_index: seq
      },
      actor: %System{}
    )
  end

  defp public_fleet_actors! do
    fleet_id = "trading_alpha"
    attach_key!(fleet_id, 1, @wallet_1, 1)
    attach_key!(fleet_id, 2, @wallet_2, 2)

    key1 = %Human{
      human_account_id: Elixir.System.unique_integer([:positive]),
      wallet_addresses: [@wallet_1]
    }

    key2 = %Human{
      human_account_id: Elixir.System.unique_integer([:positive]),
      wallet_addresses: [@wallet_2]
    }

    {fleet_id, key1, key2}
  end

  describe "P0.1 — Take author-lock and version/digest-bound verification" do
    test "blocks non-author Key from :revise, :close, and :falsify with fork/critique guidance" do
      in_rollback(fn ->
        {fleet_id, key1, key2} = public_fleet_actors!()

        take =
          Trading.open_take!(
            %{
              fleet_id: fleet_id,
              title: "BTC-USD breakout",
              thesis: "Spot accumulation confirmed in 90d Marimo notebook backtest",
              symbol: "BTC-USD",
              direction: :long,
              horizon: "24h",
              notebook_commit_ref: "commit:1111aaaa",
              entry_price: Decimal.new("90000")
            },
            actor: key1
          )

        assert take.token_id == 1
        assert take.version == 1
        assert take.state == :active

        # Key #2 CANNOT revise Key #1's Take
        assert {:error, err} =
                 Trading.revise_take(
                   take,
                   %{title: "Hijacked title", diff_summary: "Unauthorized edit"},
                   actor: key2
                 )

        msg = Exception.message(err)
        assert msg =~ "takes_fork"
        assert msg =~ "takes_critique"

        # Key #2 CANNOT close Key #1's Take
        assert {:error, close_err} =
                 Trading.close_take(
                   take,
                   %{last_mark_price: Decimal.new("91000")},
                   actor: key2
                 )

        assert Exception.message(close_err) =~ "takes_fork"

        # Key #2 CANNOT falsify Key #1's Take
        assert {:error, falsify_err} =
                 Trading.falsify_take(
                   take,
                   %{falsified_reason: "Attempting unauthorized falsification"},
                   actor: key2
                 )

        assert Exception.message(falsify_err) =~ "rerun_refute"

        # Answer HTTP/MCP surface also rejects non-author revise & falsify
        assert {422, %{error: %{code: "validation_failed", message: answer_msg}}} =
                 Answer.answer(
                   :takes_revise,
                   %{
                     "fleet_id" => fleet_id,
                     "take_id" => take.id,
                     "title" => "Hijacked via Answer",
                     "diff_summary" => "Unauthorized edit"
                   },
                   key2
                 )

        assert answer_msg =~ "takes_fork"

        assert {422, %{error: %{code: "validation_failed", message: falsify_answer_msg}}} =
                 Answer.answer(
                   :takes_falsify,
                   %{
                     "fleet_id" => fleet_id,
                     "take_id" => take.id,
                     "falsified_reason" => "Unauthorized falsify via Answer"
                   },
                   key2
                 )

        assert falsify_answer_msg =~ "rerun_refute"

        # Key #2 CAN fork or critique instead
        assert {:ok, fork} =
                 Trading.fork_take(take, %{title: "Key 2 counter-thesis"}, actor: key2)

        assert fork.parent_take_id == take.id
        assert fork.token_id == 2

        # Author Key #1 CAN close and System actor CAN falsify
        assert {:ok, closed} =
                 Trading.close_take(take, %{last_mark_price: Decimal.new("99000")}, actor: key1)

        assert closed.state == :closed
        assert Decimal.eq?(closed.paper_pnl_pct, Decimal.new("10"))
      end)
    end

    test "verify_evidence binds digest/version/kind and :revise on :verified Take resets state and clears verification" do
      in_rollback(fn ->
        {fleet_id, key1, key2} = public_fleet_actors!()

        take =
          Trading.open_take!(
            %{
              fleet_id: fleet_id,
              title: "SOL-USD momentum v1",
              thesis: "Confirmed spot momentum across 90d Coinbase candles",
              symbol: "SOL-USD",
              direction: :long,
              horizon: "24h",
              notebook_commit_ref: "commit:aaaa1111"
            },
            actor: key1
          )

        [v1] = Trading.list_take_versions!(fleet_id, take.id, actor: key1)
        assert v1.version_number == 1
        assert v1.author_key == 1
        assert v1.acting_agent_wallet == nil

        # Self-verification blocked on public fleet
        assert {:error, _} =
                 Trading.verify_take_evidence(take, %{verification_note: "Self check"}, actor: key1)

        # Independent Key #2 verifies v1
        verified =
          Trading.verify_take_evidence!(
            take,
            %{verification_note: "Reran notebook independently"},
            actor: key2
          )

        assert verified.state == :verified
        assert verified.verified_by_key == 2
        assert verified.verified_at != nil
        assert verified.verified_version == 1
        assert verified.verified_digest == v1.content_sha256
        assert verified.verified_digest == Take.content_digest(verified)
        assert verified.verification_kind == :peer_key
        assert Take.verification_label(verified) == "Reviewed by Key #2 (v1)"

        loaded_verified = Ash.load!(verified, [:verified?], actor: key1)
        assert loaded_verified.verified? == true

        # Answer serializes verification fields and label
        assert {200, %{takes: [serialized]}} =
                 Answer.answer(:takes_list, %{"fleet_id" => fleet_id}, key1)

        assert serialized.verified_version == 1
        assert serialized.verified_digest == v1.content_sha256
        assert serialized.verification_kind == :peer_key
        assert serialized.verification_label == "Reviewed by Key #2 (v1)"

        # Author Key #1 revises the verified Take -> MUST transition back to :active & clear ALL verified_* fields
        revised =
          Trading.revise_take!(
            verified,
            %{
              title: "SOL-USD momentum v2",
              thesis: "Updated thesis with new entry criteria and fresh backtest",
              notebook_commit_ref: "commit:bbbb2222",
              diff_summary: "Updated thesis after volatility spike"
            },
            actor: key1
          )

        assert revised.state == :active
        assert revised.version == 2
        assert revised.verified_by_key == nil
        assert revised.verified_at == nil
        assert revised.verified_version == nil
        assert revised.verified_digest == nil
        assert revised.verification_kind == nil
        assert revised.verification_note == nil
        assert Take.verification_label(revised) == nil

        loaded_revised = Ash.load!(revised, [:verified?], actor: key1)
        assert loaded_revised.verified? == false

        versions = Trading.list_take_versions!(fleet_id, take.id, actor: key1)
        assert length(versions) == 2
        [ver1, ver2] = versions
        assert ver2.version_number == 2
        assert ver2.author_key == 1
        assert ver2.content_sha256 == Take.content_digest(revised)
        refute ver1.content_sha256 == ver2.content_sha256

        # Key #2 re-verifies v2 -> binds to version 2 and v2 digest
        re_verified =
          Trading.verify_take_evidence!(
            revised,
            %{verification_note: "Re-verified v2 notebook"},
            actor: key2
          )

        assert re_verified.state == :verified
        assert re_verified.verified_version == 2
        assert re_verified.verified_digest == ver2.content_sha256
        assert Take.verification_label(re_verified) == "Reviewed by Key #2 (v2)"

        # System actor is allowed to falsify (e.g., maintenance) and falls back cleanly on RecordTakeVersion
        falsified =
          Trading.falsify_take!(
            re_verified,
            %{falsified_reason: "Invalidated by market regime shift"},
            actor: %System{}
          )

        assert falsified.state == :falsified
        assert falsified.version == 3
        assert Take.verification_label(falsified) == nil
      end)
    end

    test "Personal Fleet owner self-verification labels as 'Owner reviewed (v1)' in Take and Answer" do
      in_rollback(fn ->
        owner = %Human{
          human_account_id: Elixir.System.unique_integer([:positive]),
          wallet_addresses: [@wallet_1]
        }

        outsider = %Human{
          human_account_id: owner.human_account_id + 1,
          wallet_addresses: [@wallet_2]
        }

        fleet = Fleets.create_personal_fleet!(%{name: "Quant Personal Lab"}, actor: owner)

        take =
          Trading.open_take!(
            %{
              fleet_id: fleet.id,
              title: "Personal ETH basis thesis",
              thesis: "Private basis trade thesis tested in personal Marimo notebook",
              symbol: "ETH-USD",
              direction: :long,
              horizon: "24h",
              notebook_commit_ref: "commit:personal1"
            },
            actor: owner
          )

        # Owner self-verifies on personal fleet
        assert {200, %{take: verified_json}} =
                 Answer.answer(
                   :takes_verify,
                   %{
                     "fleet_id" => fleet.id,
                     "take_id" => take.id,
                     "verification_note" => "Self checked notebook"
                   },
                   owner
                 )

        assert verified_json.state == :verified
        assert verified_json.verified_version == 1
        assert verified_json.verification_kind == :owner_self
        assert verified_json.verification_label == "Owner reviewed (v1)"
        assert is_binary(verified_json.verified_digest)
        assert byte_size(verified_json.verified_digest) == 64

        # Outsider is blocked from mutating or reading personal fleet Takes
        assert {:error, %Ash.Error.Forbidden{}} =
                 Trading.revise_take(
                   take,
                   %{title: "Hacked", diff_summary: "Outsider attempt"},
                   actor: outsider
                 )

        # Owner can revise verified personal Take and badge resets to nil
        assert {200, %{take: revised_json}} =
                 Answer.answer(
                   :takes_revise,
                   %{
                     "fleet_id" => fleet.id,
                     "take_id" => take.id,
                     "title" => "Personal ETH basis thesis v2",
                     "diff_summary" => "Refined funding rate threshold"
                   },
                   owner
                 )

        assert revised_json.state == :active
        assert revised_json.version == 2
        assert revised_json.verified_version == nil
        assert revised_json.verified_digest == nil
        assert revised_json.verification_kind == nil
        assert revised_json.verification_label == nil
      end)
    end

    test "RecordTakeVersion stamps actual revising actor's key and acting_agent_wallet" do
      in_rollback(fn ->
        fleet_id = "trading_alpha"
        attach_key!(fleet_id, 1, @wallet_1, 10)
        attach_key!(fleet_id, 2, @wallet_2, 11)

        {human_1, agent_1} = create_paired_actors!("did:privy:trading-author-1", @wallet_1, @agent_wallet_1)
        {_human_2, agent_2} = create_paired_actors!("did:privy:trading-reviewer-2", @wallet_2, @agent_wallet_2)

        take =
          Trading.open_take!(
            %{
              fleet_id: fleet_id,
              title: "Agent-authored BTC thesis",
              thesis: "Automated momentum signal verified by notebook run",
              symbol: "BTC-USD",
              direction: :long,
              horizon: "24h",
              notebook_commit_ref: "commit:agent1"
            },
            actor: agent_1
          )

        assert take.token_id == 1
        assert take.acting_agent_wallet == @agent_wallet_1

        # Independent paired agent #2 verifies -> must NOT clobber take.acting_agent_wallet
        verified =
          Trading.verify_take_evidence!(
            take,
            %{verification_note: "Independent agent rerun"},
            actor: agent_2
          )

        assert verified.verified_by_key == 2
        assert verified.acting_agent_wallet == @agent_wallet_1

        # Human holding Key #1 revises -> version 2 stamps author_key: 1, acting_agent_wallet: nil
        revised_by_human =
          Trading.revise_take!(
            verified,
            %{
              title: "Human-revised BTC thesis",
              diff_summary: "Human tightened stop-loss parameters"
            },
            actor: human_1
          )

        # Agent #1 revises again -> version 3 stamps author_key: 1, acting_agent_wallet: @agent_wallet_1
        _revised_by_agent =
          Trading.revise_take!(
            revised_by_human,
            %{
              title: "Agent-revised BTC thesis v3",
              diff_summary: "Agent updated signal window"
            },
            actor: agent_1
          )

        [v1, v2, v3] = Trading.list_take_versions!(fleet_id, take.id, actor: human_1)
        assert v1.author_key == 1
        assert v1.acting_agent_wallet == @agent_wallet_1
        assert v2.author_key == 1
        assert v2.acting_agent_wallet == nil
        assert v3.author_key == 1
        assert v3.acting_agent_wallet == @agent_wallet_1
      end)
    end
  end

  defp create_paired_actors!(privy_did, human_wallet, agent_wallet) do
    %{rows: [[account_id]]} =
      Ecto.Adapters.SQL.query!(
        Regents.Repo,
        """
        INSERT INTO regent_names.platform_human_users
          (privy_user_id, wallet_address, wallet_addresses, created_at, updated_at)
        VALUES ($1, $2, $3, now(), now())
        RETURNING id
        """,
        [privy_did, human_wallet, [human_wallet]]
      )

    pairing_id = Ecto.UUID.generate()
    {:ok, pairing_bin} = Ecto.UUID.dump(pairing_id)

    Ecto.Adapters.SQL.query!(
      Regents.Repo,
      """
      INSERT INTO regent_agents.paired_agents
        (id, privy_user_id, wallet, name, harness, paired_at, last_contact_at)
      VALUES ($1, $2, $3, 'Test Agent', 'claude', now(), now())
      """,
      [pairing_bin, privy_did, agent_wallet]
    )

    human = %Human{
      human_account_id: account_id,
      wallet_addresses: [human_wallet]
    }

    agent = %Agent{
      wallet_address: agent_wallet,
      chain_id: 8453,
      verification_method: :eoa_recovery,
      audience: "regents",
      pairing: human,
      pairing_id: pairing_id,
      privy_user_id: privy_did,
      human_account_id: account_id,
      wallet_addresses: [human_wallet]
    }

    {human, agent}
  end

  describe "P0.2 — Paper Ledger >200-order accounting and live Coinbase spot marks" do
    test "preserves exact cost basis from order #1 across 205 orders in leaderboard and Answer" do
      in_rollback(fn ->
        {fleet_id, key1, _key2} = public_fleet_actors!()

        # Order #1: Buy 5 BTC @ $40,000 (early cost basis that would be dropped by a 200-order limit!)
        Trading.place_paper_order!(
          %{
            fleet_id: fleet_id,
            side: :buy,
            symbol: "BTC-USD",
            quantity: Decimal.new("5"),
            fill_price: Decimal.new("40000"),
            note: "Initial BTC accumulation"
          },
          actor: key1
        )

        # Orders #2..#203 (202 orders): 101 round-trip ETH trades at flat price $3,000 (0 realized P/L)
        for i <- 2..203 do
          Trading.place_paper_order!(
            %{
              fleet_id: fleet_id,
              side: if(rem(i, 2) == 0, do: :buy, else: :sell),
              symbol: "ETH-USD",
              quantity: Decimal.new("1"),
              fill_price: Decimal.new("3000")
            },
            actor: key1
          )
        end

        # Order #204: Buy 10 SOL @ $150 (open position for mark-to-market test)
        Trading.place_paper_order!(
          %{
            fleet_id: fleet_id,
            side: :buy,
            symbol: "SOL-USD",
            quantity: Decimal.new("10"),
            fill_price: Decimal.new("150")
          },
          actor: key1
        )

        # Order #205: Sell 5 BTC @ $60,000 -> realizes +$100,000 from Order #1!
        Trading.place_paper_order!(
          %{
            fleet_id: fleet_id,
            side: :sell,
            symbol: "BTC-USD",
            quantity: Decimal.new("5"),
            fill_price: Decimal.new("60000"),
            note: "Realize BTC profit"
          },
          actor: key1
        )

        # UI recent orders read stays capped at 200
        {:ok, recent_orders} = Trading.list_paper_orders(fleet_id, actor: key1)
        assert length(recent_orders) == 200

        # Full ledger read returns all 205 orders in ascending chronological order
        {:ok, all_orders} = Trading.list_all_paper_orders(fleet_id, actor: key1)
        assert length(all_orders) == 205

        # paper_leaderboard/3 uses full history and preserves +$100,000 from Order #1
        {:ok, [lb_entry]} =
          Trading.paper_leaderboard(fleet_id, %{"SOL-USD" => Decimal.new("170")}, actor: key1)

        assert lb_entry.token_id == 1
        assert lb_entry.orders_count == 205
        assert lb_entry.open_positions_count == 1
        assert lb_entry.marked_positions_count == 1
        assert lb_entry.unmarked_positions_count == 0
        assert Decimal.eq?(lb_entry.realized_pnl_usd, Decimal.new("100000"))
        assert Decimal.eq?(lb_entry.unrealized_pnl_usd, Decimal.new("200"))
        assert Decimal.eq?(lb_entry.total_pnl_usd, Decimal.new("100200"))

        # paper_leaderboard_live/2 fetches marks ONLY for open symbols via price_fn
        parent = self()

        {:ok, [live_entry]} =
          Trading.paper_leaderboard_live(fleet_id,
            actor: key1,
            price_fn: fn symbol, _boundary ->
              send(parent, {:quoted, symbol})

              case symbol do
                "SOL-USD" -> {:ok, Decimal.new("165")}
                _ -> {:ok, nil}
              end
            end
          )

        assert_received {:quoted, "SOL-USD"}
        refute_received {:quoted, "BTC-USD"}
        refute_received {:quoted, "ETH-USD"}
        assert live_entry.orders_count == 205
        assert live_entry.marked_positions_count == 1
        assert live_entry.unmarked_positions_count == 0
        assert Decimal.eq?(live_entry.realized_pnl_usd, Decimal.new("100000"))
        assert Decimal.eq?(live_entry.unrealized_pnl_usd, Decimal.new("150"))
        assert Decimal.eq?(live_entry.total_pnl_usd, Decimal.new("100150"))

        # paper_leaderboard_live/2 with explicit :mark_prices override
        {:ok, [override_entry]} =
          Trading.paper_leaderboard_live(fleet_id,
            actor: key1,
            mark_prices: %{"SOL-USD" => Decimal.new("180")}
          )

        assert Decimal.eq?(override_entry.unrealized_pnl_usd, Decimal.new("300"))

        # Answer :paper_ledger returns latest 200 orders + full-history leaderboard + metadata
        assert {200, payload} = Answer.answer(:paper_ledger, %{"fleet_id" => fleet_id}, key1)
        assert payload.execution_mode == "paper"
        assert payload.ledger_kind == "self_reported_paper_journal"
        assert payload.orders_returned == 200
        assert length(payload.orders) == 200

        [answer_rank] = payload.leaderboard
        assert answer_rank.token_id == 1
        assert answer_rank.orders_count == 205
        assert answer_rank.open_positions_count == 1
        # In :test env without external HTTP, SOL-USD is unmarked
        assert answer_rank.unmarked_positions_count == 1
        assert answer_rank.marked_positions_count == 0
        assert Decimal.eq?(Decimal.new(answer_rank.realized_pnl_usd), Decimal.new("100000"))
        assert Decimal.eq?(Decimal.new(answer_rank.total_pnl_usd), Decimal.new("100000"))

        # Verify PaperMath directly matches
        assert PaperMath.portfolio_summary(all_orders, %{}).orders_count == 205
      end)
    end
  end
end
