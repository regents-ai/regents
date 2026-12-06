defmodule Regents.GoldenPaths.AutolaunchClearingLoopE2ETest do
  use ExUnit.Case, async: false

  require Ash.Query

  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Autolaunch
  alias Regents.Autolaunch.{Bid, LabProjection, LaunchesOpen, LaunchOperation, Prelaunch}
  alias Regents.Autolaunch.Token
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Autolaunch.Prelaunch, as: WebPrelaunch

  @sys %SystemActor{}

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    previous_prelaunch = Application.fetch_env(:regents, :prelaunch_read_only)

    on_exit(fn ->
      case previous_prelaunch do
        {:ok, value} -> Application.put_env(:regents, :prelaunch_read_only, value)
        :error -> Application.delete_env(:regents, :prelaunch_read_only)
      end
    end)

    :ok
  end

  describe "Golden Path #7: Autolaunch clearing loop, auction monotonicity & bid settlement" do
    test "seeded DB clearing loop enforces monotonicity, projects token on graduation, locks :returned against :claimed, and conforms to ClearingLoop.tla" do
      # Step 1 (Init): prelaunch_read_only gate refuses write routes with 503.
      Application.put_env(:regents, :prelaunch_read_only, true)
      assert Prelaunch.read_only?()
      refute LaunchesOpen.open?()

      blocked_conn =
        Plug.Test.conn(:post, "/api/v1/autolaunch/launches/prepare")
        |> WebPrelaunch.call([])

      assert blocked_conn.halted
      assert blocked_conn.status == 503

      step_init = %{
        "state" => %{
          "prelaunchReadOnly" => Prelaunch.read_only?(),
          "launchOpState" => "none",
          "auctionState" => "none",
          "tokenProjected" => false,
          "bidState" => "none"
        }
      }

      # Step 2 (OpenLaunches): disable prelaunch_read_only.
      Application.put_env(:regents, :prelaunch_read_only, false)
      refute Prelaunch.read_only?()
      assert LaunchesOpen.open?()

      step_open_launches = %{
        "action" => "OpenLaunches",
        "state" => %{
          "prelaunchReadOnly" => Prelaunch.read_only?()
        }
      }

      {claim_trace, return_trace} =
        GoldenPathDB.in_rollback(fn ->
          uniq = System.unique_integer([:positive, :monotonic])
          account = GoldenPathDB.seed_human_account()
          human = Human.for_account(account)

          draft =
            Autolaunch.create_launch_draft!(
              %{name: "Golden Path Alpha", symbol: "GPA"},
              actor: human
            )

          auction_address = GoldenPathDB.unique_wallet("aa")
          token_address = GoldenPathDB.unique_wallet("bb")
          treasury_address = GoldenPathDB.unique_wallet("cc")
          quote_address = GoldenPathDB.unique_wallet("dd")
          action_id = :crypto.hash(:sha256, "gp-launch-#{uniq}") |> Base.encode16(case: :lower)

          # Step 3 (PrepareLaunch): LaunchOperation :prepared.
          {:ok, op} =
            LaunchOperation
            |> Ash.Changeset.for_create(
              :prepare,
              %{
                action_id: action_id,
                review: %{
                  "chain" => %{"chain_id" => 8453},
                  "signer" => account.wallet_address,
                  "step" => "launch"
                },
                signer: account.wallet_address,
                step: :launch,
                human_account_id: account.id,
                launch_draft_id: draft.id
              },
              domain: Autolaunch,
              actor: @sys
            )
            |> Ash.create()

          assert op.state == :prepared

          step_prepare_launch = %{
            "action" => "PrepareLaunch",
            "state" => %{
              "launchOpState" => Atom.to_string(op.state)
            }
          }

          # Step 4 (VerifyLaunch): LaunchOperation :prepared -> :chain_verified & Auction :created.
          verified_op =
            Autolaunch.verify_launch_review!(
              op,
              %{result: %{"auction" => auction_address, "subject" => token_address}},
              actor: @sys
            )

          assert verified_op.state == :chain_verified
          assert not is_nil(verified_op.terminal_at)

          # Re-verifying a :chain_verified LaunchOperation is rejected.
          assert {:error, _} =
                   Autolaunch.verify_launch_review(verified_op, %{result: %{}}, actor: @sys)

          auction0 =
            Autolaunch.record_launch_auction!(
              %{
                kind: :agent,
                origin: :site,
                title: "Golden Path Alpha",
                summary: "Seeded clearing loop auction",
                token_symbol: "GPA",
                creator_human_account_id: account.id,
                creator_address: account.wallet_address,
                state: :created,
                chain_id: 8453,
                auction_address: auction_address,
                token_address: token_address,
                treasury_address: treasury_address,
                quote_token_address: quote_address,
                quote_token_symbol: "REGENT",
                quote_token_decimals: 18,
                current_clearing_price: "0",
                required_currency_raised: "1000000000000000000000",
                contracts_version: :v3,
                launch_id: uniq,
                start_block: 100,
                end_block: 200
              },
              actor: @sys
            )

          assert auction0.state == :created

          step_verify_launch = %{
            "action" => "VerifyLaunch",
            "state" => %{
              "launchOpState" => Atom.to_string(verified_op.state),
              "auctionState" => Atom.to_string(auction0.state)
            }
          }

          # Step 5 (AdvanceAuction -> active) + verify backward regression rejected by JoinMarketState.
          auction1 = Autolaunch.refresh_lab_market_auction!(auction0, :active, "100", actor: @sys)
          assert auction1.state == :active

          regressed_attempt =
            Autolaunch.refresh_lab_market_auction!(auction1, :created, "90", actor: @sys)

          assert regressed_attempt.state == :active

          step_auction_active = %{
            "action" => "AdvanceAuction",
            "params" => ["active"],
            "state" => %{
              "auctionState" => Atom.to_string(regressed_attempt.state)
            }
          }

          # Step 6 (PlaceBid): seed Bid 1 (claim branch) and Bid 2 (return branch) while :active.
          bid1_base = %{
            bid_id: "gp:bid1:#{uniq}",
            auction_id: auction1.id,
            owner_address: account.wallet_address,
            amount: "5000000000000000000",
            max_price: "200",
            current_clearing_price: "100",
            auction_address: auction_address,
            onchain_bid_id: "1",
            status: :active
          }

          bid2_base = %{
            bid_id: "gp:bid2:#{uniq}",
            auction_id: auction1.id,
            owner_address: GoldenPathDB.unique_wallet("ee"),
            amount: "2000000000000000000",
            max_price: "80",
            current_clearing_price: "100",
            auction_address: auction_address,
            onchain_bid_id: "2",
            status: :active
          }

          bid1_active = project_bid!(bid1_base)
          bid2_active = project_bid!(bid2_base)
          assert bid1_active.status == :active
          assert bid2_active.status == :active

          step_place_bid1 = %{
            "action" => "PlaceBid",
            "state" => %{"bidState" => Atom.to_string(bid1_active.status)}
          }

          step_place_bid2 = %{
            "action" => "PlaceBid",
            "state" => %{"bidState" => Atom.to_string(bid2_active.status)}
          }

          # Bid 2 return branch while auction is active: :active -> :returnable -> :returned,
          # then attempt :project_lab with status: :claimed -> Postgres atomic upsert_condition + Bid.forward?/2
          # MUST keep Bid 2 strictly :returned (locking in our live bug fix!).
          bid2_returnable = project_bid!(Map.put(bid2_base, :status, :returnable))
          assert read_bid!(bid2_base.bid_id).status == :returnable

          step_bid2_returnable = %{
            "action" => "TransitionBid",
            "params" => ["returnable"],
            "state" => %{"bidState" => Atom.to_string(bid2_returnable.status)}
          }

          bid2_returned =
            project_bid!(
              Map.merge(bid2_base, %{
                status: :returned,
                exited_at: DateTime.utc_now(),
                currency_refunded: bid2_base.amount,
                tokens_filled: "0"
              })
            )

          assert read_bid!(bid2_base.bid_id).status == :returned

          step_bid2_returned = %{
            "action" => "TransitionBid",
            "params" => ["returned"],
            "state" => %{
              "bidState" => Atom.to_string(bid2_returned.status),
              "everReturned" => true
            }
          }

          refute Bid.forward?(:returned, :claimed)
          refute Bid.forward?(:returned, :claimable)
          refute Bid.forward?(:returned, :awaiting_claim)

          for illegal_next <- [:claimed, :claimable, :awaiting_claim, :active] do
            assert_bid_upsert_blocked!(
              Map.merge(bid2_base, %{
                status: illegal_next,
                claimed_at: DateTime.utc_now(),
                tokens_claimed: "999"
              })
            )
          end

          bid2_after_attack = read_bid!(bid2_base.bid_id)
          assert bid2_after_attack.status == :returned
          assert is_nil(bid2_after_attack.claimed_at)

          step_bid2_reject = %{
            "action" => "RejectNoOp",
            "state" => %{
              "bidState" => Atom.to_string(bid2_after_attack.status),
              "everReturned" => true,
              "returnedThenClaimed" => bid2_after_attack.status != :returned
            }
          }

          # Step 7 (AdvanceAuction -> ended) + backward regression guard.
          auction2 =
            Autolaunch.refresh_lab_market_auction!(regressed_attempt, :ended, "125", actor: @sys)

          assert auction2.state == :ended

          still_ended =
            Autolaunch.refresh_lab_market_auction!(auction2, :active, "100", actor: @sys)

          assert still_ended.state == :ended

          # LabProjection refuses to project a Token while auction is not yet :graduated.
          assert :ok = LabProjection.project_graduated_token(still_ended)
          assert {:ok, nil} = Autolaunch.get_token_for_projection(still_ended.id, actor: @sys)

          step_auction_ended = %{
            "action" => "AdvanceAuction",
            "params" => ["ended"],
            "state" => %{
              "auctionState" => Atom.to_string(still_ended.state)
            }
          }

          # Step 8 (AdvanceAuction -> graduated) + terminal immutability guard.
          auction3 =
            Autolaunch.refresh_lab_market_auction!(still_ended, :graduated, "150", actor: @sys)

          assert auction3.state == :graduated

          for regression <- [:failed, :ended, :active, :created] do
            kept =
              Autolaunch.refresh_lab_market_auction!(auction3, regression, "150", actor: @sys)

            assert kept.state == :graduated
          end

          step_auction_graduated = %{
            "action" => "AdvanceAuction",
            "params" => ["graduated"],
            "state" => %{
              "auctionState" => Atom.to_string(auction3.state)
            }
          }

          # Step 9 (ProjectToken): Token projected on graduated auction.
          {:ok, token} =
            Token
            |> Ash.Changeset.for_create(
              :project_lab,
              %{
                auction_id: auction3.id,
                subject_id: "lab:" <> String.trim_leading(token_address, "0x"),
                name: auction3.title,
                symbol: auction3.token_symbol,
                summary: auction3.summary,
                graduated_at: DateTime.utc_now(),
                treasury_address: treasury_address
              },
              domain: Autolaunch,
              actor: @sys
            )
            |> Ash.create()

          {:ok, persisted_token} = Autolaunch.get_token_for_projection(auction3.id, actor: @sys)
          assert persisted_token.id == token.id
          assert persisted_token.auction_id == auction3.id

          step_project_token = %{
            "action" => "ProjectToken",
            "state" => %{
              "tokenProjected" => persisted_token.id == token.id
            }
          }

          # Steps 10-12: Bid 1 claim branch (:active -> :awaiting_claim -> :claimable -> :claimed).
          bid1_awaiting =
            project_bid!(
              Map.merge(bid1_base, %{
                status: :awaiting_claim,
                exited_at: DateTime.utc_now(),
                tokens_filled: "500"
              })
            )

          assert read_bid!(bid1_base.bid_id).status == :awaiting_claim

          step_bid1_awaiting = %{
            "action" => "TransitionBid",
            "params" => ["awaiting_claim"],
            "state" => %{"bidState" => Atom.to_string(bid1_awaiting.status)}
          }

          bid1_claimable =
            project_bid!(
              Map.merge(bid1_base, %{
                status: :claimable,
                exited_at: bid1_awaiting.exited_at,
                tokens_filled: "500"
              })
            )

          assert read_bid!(bid1_base.bid_id).status == :claimable

          step_bid1_claimable = %{
            "action" => "TransitionBid",
            "params" => ["claimable"],
            "state" => %{"bidState" => Atom.to_string(bid1_claimable.status)}
          }

          bid1_claimed =
            project_bid!(
              Map.merge(bid1_base, %{
                status: :claimed,
                exited_at: bid1_awaiting.exited_at,
                claimed_at: DateTime.utc_now(),
                tokens_filled: "500",
                tokens_claimed: "500"
              })
            )

          assert read_bid!(bid1_base.bid_id).status == :claimed

          step_bid1_claimed = %{
            "action" => "TransitionBid",
            "params" => ["claimed"],
            "state" => %{
              "bidState" => Atom.to_string(bid1_claimed.status),
              "returnedThenClaimed" => false
            }
          }

          # Step 13 (RejectNoOp): terminal :claimed rejects rollback to :returned or :active.
          for illegal_next <- [:returned, :returnable, :claimable, :awaiting_claim, :active] do
            assert_bid_upsert_blocked!(Map.put(bid1_base, :status, illegal_next))
          end

          bid1_final = read_bid!(bid1_base.bid_id)
          assert bid1_final.status == :claimed

          step_bid1_reject = %{
            "action" => "RejectNoOp",
            "state" => %{
              "auctionState" => Atom.to_string(auction3.state),
              "bidState" => Atom.to_string(bid1_final.status)
            }
          }

          claim_trace = [
            step_init,
            step_open_launches,
            step_prepare_launch,
            step_verify_launch,
            step_auction_active,
            step_place_bid1,
            step_auction_ended,
            step_auction_graduated,
            step_project_token,
            step_bid1_awaiting,
            step_bid1_claimable,
            step_bid1_claimed,
            step_bid1_reject
          ]

          return_trace = [
            step_init,
            step_open_launches,
            step_prepare_launch,
            step_verify_launch,
            step_auction_active,
            step_place_bid2,
            step_bid2_returnable,
            step_bid2_returned,
            step_bid2_reject
          ]

          {claim_trace, return_trace}
        end)

      assert :ok = GoldenPathDB.assert_trace_conforms!("autolaunch-clearing-loop", claim_trace)
      assert :ok = GoldenPathDB.assert_trace_conforms!("autolaunch-clearing-loop", return_trace)
    end

    test "failed auction is terminal in Postgres and rejects transition to graduated or active" do
      GoldenPathDB.in_rollback(fn ->
        uniq = System.unique_integer([:positive, :monotonic])
        account = GoldenPathDB.seed_human_account()

        auction =
          Autolaunch.record_launch_auction!(
            %{
              kind: :agent,
              origin: :site,
              title: "Failed Auction Guard",
              token_symbol: "FAIL",
              creator_human_account_id: account.id,
              creator_address: account.wallet_address,
              state: :created,
              chain_id: 8453,
              auction_address: GoldenPathDB.unique_wallet("fa"),
              token_address: GoldenPathDB.unique_wallet("fb"),
              treasury_address: GoldenPathDB.unique_wallet("fc"),
              quote_token_address: GoldenPathDB.unique_wallet("fd"),
              quote_token_symbol: "REGENT",
              quote_token_decimals: 18,
              current_clearing_price: "0",
              required_currency_raised: "500000000000000000000",
              contracts_version: :v3,
              launch_id: uniq
            },
            actor: @sys
          )

        active = Autolaunch.refresh_lab_market_auction!(auction, :active, "10", actor: @sys)
        ended = Autolaunch.refresh_lab_market_auction!(active, :ended, "10", actor: @sys)
        failed = Autolaunch.refresh_lab_market_auction!(ended, :failed, "10", actor: @sys)
        assert failed.state == :failed

        for attempted <- [:graduated, :ended, :active, :created] do
          kept = Autolaunch.refresh_lab_market_auction!(failed, attempted, "99", actor: @sys)
          assert kept.state == :failed
        end
      end)
    end
  end

  defp project_bid!(attrs) do
    Bid
    |> Ash.Changeset.for_create(:project_lab, attrs, domain: Autolaunch, actor: @sys)
    |> Ash.create!()
  end

  defp assert_bid_upsert_blocked!(attrs) do
    case Bid
         |> Ash.Changeset.for_create(:project_lab, attrs, domain: Autolaunch, actor: @sys)
         |> Ash.create() do
      {:error, _} ->
        :ok

      {:ok, %Bid{__metadata__: %{upsert_skipped: true}}} ->
        :ok

      {:ok, unexpected} ->
        flunk(
          "Expected Postgres upsert_condition to reject #{inspect(attrs.status)}, got #{inspect(unexpected)}"
        )
    end
  end

  defp read_bid!(bid_id) do
    Bid
    |> Ash.Query.for_read(:mine, %{}, domain: Autolaunch, authorize?: false)
    |> Ash.Query.filter(bid_id == ^bid_id)
    |> Ash.read_one!()
  end
end
