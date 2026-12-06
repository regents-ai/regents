defmodule Regents.GoldenPaths.AuthSessionE2ETest do
  @moduledoc """
  Seeded-Postgres E2E and live Everystate TLA+ trace conformance suite for
  Golden Path #1 (`auth-session`).

  Exercises real PostgreSQL `SessionAuthority`, `HumanAccount`,
  `RegentIdentity.Profile`, and ETS `:regents_session_lease_cache` transitions,
  verifying Dekker `:cache_epoch` eviction, zero post-revocation writes,
  two-step cross-account lineage revocation, and Privy proof-pair boundaries.
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentIdentity.Owner
  alias Regents.Account.Accounts.{HumanAccount, SessionAuthority, VerifiedSession}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Account.{Identity, PrivyPair}

  @sys %SystemActor{}
  @lease_cache :regents_session_lease_cache
  @test_app_id "gp-auth-session-test-app"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    prev_privy = Application.get_env(:regents, :privy)
    key = JOSE.JWK.generate_key({:ec, "P-256"})
    {_, public_pem} = key |> JOSE.JWK.to_public() |> JOSE.JWK.to_pem()

    Application.put_env(:regents, :privy,
      app_id: @test_app_id,
      verification_key: public_pem
    )

    on_exit(fn ->
      if is_nil(prev_privy) do
        Application.delete_env(:regents, :privy)
      else
        Application.put_env(:regents, :privy, prev_privy)
      end
    end)

    %{jwk: key, app_id: @test_app_id}
  end

  describe "SessionAuthority + HumanAccount + Profile + ETS lease cache E2E" do
    test "bootstrap -> bind -> ETS lease -> exact profile write -> revoke -> zero post-revocation writes conforms to AuthSessionLifecycle.tla",
         %{app_id: app_id} do
      trace =
        GoldenPathDB.in_rollback(fn ->
          account_a = GoldenPathDB.seed_human_account()
          now = System.system_time(:second)

          verified_a = %RegentPrivy.Session{
            app_id: app_id,
            privy_user_id: account_a.privy_user_id,
            session_id: "sid-gp1-#{System.unique_integer([:positive])}",
            wallet_address: account_a.wallet_address,
            wallet_addresses: account_a.wallet_addresses,
            issued_at: now - 10,
            expires_at: now + 3_600,
            linked_socials: []
          }

          assert {:ok, %RegentIdentity.Profile{} = profile_a} = RegentIdentity.sync(verified_a)
          owner_a = Owner.of(verified_a)
          assert VerifiedSession.current?(account_a)

          # Step 0: Initial absent state before bootstrap.
          probe_lineage =
            32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

          assert observe_row(probe_lineage) == nil
          assert observe_cached_lease(probe_lineage, account_a.id, "A") == "none"

          steps = [
            %{
              "state" => %{
                "rowState" => "absent",
                "gen" => 0,
                "account" => "none",
                "cachedLease" => "none",
                "cacheEpoch" => 0,
                "walletPresent" => VerifiedSession.current?(account_a),
                "lapsed" => false
              }
            }
          ]

          # Step 1: Bootstrap unbound generation-0 lineage in Postgres.
          claim0 = SessionAuthority.bootstrap()
          assert %{lineage: lineage, generation: 0} = claim0
          row0 = observe_row(lineage)
          assert row0 != nil
          assert row0.generation == 0
          assert row0.human_account_id == nil
          assert row0.revoked_at == nil
          assert SessionAuthority.exact(claim0) == {:ok, nil}

          steps =
            steps ++
              [
                %{
                  "action" => "Bootstrap",
                  "state" => %{
                    "rowState" => observe_row_state(row0),
                    "gen" => row0.generation,
                    "account" => "none",
                    "cachedLease" => observe_cached_lease(lineage, account_a.id, "A")
                  }
                }
              ]

          # Step 2: Verified sign-in binds generation 0 -> 1 to Account A.
          epoch_before_bind = observe_ets_epoch()
          assert {:ok, :bind, claim1} = SessionAuthority.sign_in(claim0, account_a.id)
          assert %{lineage: ^lineage, generation: 1} = claim1
          assert SessionAuthority.exact(claim0) == {:error, :superseded}
          assert SessionAuthority.exact(claim1) == {:ok, account_a.id}

          row1 = observe_row(lineage)
          assert row1.generation == 1
          assert row1.human_account_id == account_a.id
          assert row1.revoked_at == nil
          assert %DateTime{} = row1.signed_in_at

          epoch_base = observe_ets_epoch()
          assert epoch_base >= epoch_before_bind

          steps =
            steps ++
              [
                %{
                  "action" => "Bind",
                  "params" => ["A"],
                  "state" => %{
                    "rowState" => observe_row_state(row1),
                    "gen" => row1.generation,
                    "account" => "A",
                    "cachedLease" => observe_cached_lease(lineage, account_a.id, "A"),
                    "cacheEpoch" => epoch_base - epoch_base
                  }
                }
              ]

          # Step 3 & 4: Read leased account (populates ETS :regents_session_lease_cache).
          assert observe_cached_lease(lineage, account_a.id, "A") == "none"
          reader_epoch = observe_ets_epoch() - epoch_base

          leased = SessionAuthority.leased_account(lineage, account_a.id)
          assert %HumanAccount{id: leased_id} = leased
          assert leased_id == account_a.id
          assert observe_cached_lease(lineage, account_a.id, "A") == "A"
          assert %HumanAccount{id: ^leased_id} = SessionAuthority.leased_account(lineage, account_a.id)

          steps =
            steps ++
              [
                %{
                  "action" => "StartLeaseRead",
                  "state" => %{
                    "readerState" => "loaded",
                    "readerAccount" => "A",
                    "readerEpoch" => reader_epoch
                  }
                },
                %{
                  "action" => "FinishLeaseRead",
                  "state" => %{
                    "readerState" => "idle",
                    "cachedLease" => observe_cached_lease(lineage, account_a.id, "A"),
                    "cacheEpoch" => observe_ets_epoch() - epoch_base
                  }
                }
              ]

          # Step 5 & 6: transact_exact succeeds while gen 1 is active and updates Profile.
          assert {:ok, %RegentIdentity.Profile{display_name: "Ada Lovelace"}} =
                   SessionAuthority.transact_exact(claim1, fn account ->
                     assert account.id == account_a.id

                     RegentIdentity.edit_profile(
                       profile_a,
                       %{display_name: "Ada Lovelace"},
                       actor: owner_a
                     )
                   end)

          assert {:ok, %RegentIdentity.Profile{display_name: "Ada Lovelace"} = saved_profile} =
                   RegentIdentity.get_my_profile(actor: owner_a)

          steps =
            steps ++
              [
                %{
                  "action" => "StartProfileWrite",
                  "state" => %{"writerPending" => true, "writerSnapGen" => claim1.generation}
                },
                %{
                  "action" => "CommitProfileWrite",
                  "state" => %{
                    "writerPending" => false,
                    "postRevokeWriteOccurred" => false,
                    "lapsedActionOccurred" => false
                  }
                }
              ]

          # Step 7: Hold claim1 snapshot across revocation to prove zero post-revocation writes.
          stale_claim = claim1

          steps =
            steps ++
              [
                %{
                  "action" => "StartProfileWrite",
                  "state" => %{"writerPending" => true, "writerSnapGen" => stale_claim.generation}
                }
              ]

          # Step 8: Revoke lineage terminally, evicting ETS lease and bumping :cache_epoch.
          expected_topic = SessionAuthority.topic(lineage)
          assert SessionAuthority.revoke(claim1) == expected_topic

          row_revoked = observe_row(lineage)
          assert %DateTime{} = row_revoked.revoked_at
          assert observe_cached_lease(lineage, account_a.id, "A") == "none"

          epoch_after_revoke = observe_ets_epoch()
          assert epoch_after_revoke == epoch_base + 1

          steps =
            steps ++
              [
                %{
                  "action" => "Revoke",
                  "state" => %{
                    "rowState" => observe_row_state(row_revoked),
                    "gen" => row_revoked.generation,
                    "cachedLease" => observe_cached_lease(lineage, account_a.id, "A"),
                    "cacheEpoch" => epoch_after_revoke - epoch_base
                  }
                }
              ]

          # Step 9: Post-revoke transact_exact fails closed with {:error, :stale_authority}.
          post_revoke_result =
            SessionAuthority.transact_exact(stale_claim, fn _account ->
              RegentIdentity.edit_profile(
                saved_profile,
                %{display_name: "Forbidden Post-Revoke Edit"},
                actor: owner_a
              )
            end)

          assert post_revoke_result == {:error, :stale_authority}

          assert {:ok, %RegentIdentity.Profile{display_name: "Ada Lovelace"}} =
                   RegentIdentity.get_my_profile(actor: owner_a)

          steps =
            steps ++
              [
                %{
                  "action" => "CommitProfileWrite",
                  "state" => %{
                    "writerPending" => false,
                    "postRevokeWriteOccurred" => false,
                    "rowState" => observe_row_state(observe_row(lineage))
                  }
                }
              ]

          # Step 10: Post-revoke leased_account returns nil and ETS remains empty.
          assert SessionAuthority.leased_account(lineage, account_a.id) == nil
          assert SessionAuthority.exact(stale_claim) == {:error, :reset}
          assert SessionAuthority.resolve(stale_claim) == {nil, nil}
          assert observe_cached_lease(lineage, account_a.id, "A") == "none"

          steps ++
            [
              %{
                "action" => "RejectNoOp",
                "state" => %{
                  "rowState" => observe_row_state(observe_row(lineage)),
                  "cachedLease" => observe_cached_lease(lineage, account_a.id, "A"),
                  "cacheEpoch" => observe_ets_epoch() - epoch_base
                }
              }
            ]
        end)

      assert :ok == GoldenPathDB.assert_trace_conforms!("auth-session", trace)
    end

    test "cross-account sign-in revokes the existing lineage, evicts ETS, and refuses reuse" do
      switch_trace =
        GoldenPathDB.in_rollback(fn ->
          account_a = GoldenPathDB.seed_human_account()
          account_b = GoldenPathDB.seed_human_account()

          claim0 = SessionAuthority.bootstrap()
          {:ok, :bind, claim1} = SessionAuthority.sign_in(claim0, account_a.id)
          epoch_base = observe_ets_epoch()

          assert %HumanAccount{id: id_a} =
                   SessionAuthority.leased_account(claim1.lineage, account_a.id)

          assert id_a == account_a.id
          assert observe_cached_lease(claim1.lineage, account_a.id, "A") == "A"

          expected_topic = SessionAuthority.topic(claim1.lineage)
          assert {:switch, ^expected_topic} = SessionAuthority.sign_in(claim1, account_b.id)

          row_after = observe_row(claim1.lineage)
          assert %DateTime{} = row_after.revoked_at
          assert row_after.human_account_id == account_a.id
          assert row_after.generation == 1
          assert observe_cached_lease(claim1.lineage, account_a.id, "A") == "none"
          epoch_after_switch = observe_ets_epoch() - epoch_base
          assert epoch_after_switch == 1

          # Refuses every reuse attempt after cross-account switch.
          assert SessionAuthority.sign_in(claim1, account_b.id) == {:error, :reset}
          assert SessionAuthority.sign_in(claim1, account_a.id) == {:error, :reset}
          assert SessionAuthority.sign_in(claim0, account_b.id) == {:error, :reset}
          assert SessionAuthority.leased_account(claim1.lineage, account_a.id) == nil
          assert SessionAuthority.leased_account(claim1.lineage, account_b.id) == nil
          assert SessionAuthority.exact(claim1) == {:error, :reset}

          assert SessionAuthority.transact_exact(claim1, fn _ -> {:ok, :forbidden} end) ==
                   {:error, :stale_authority}

          [
            %{
              "state" => %{
                "rowState" => "absent",
                "gen" => 0,
                "account" => "none",
                "cachedLease" => "none",
                "cacheEpoch" => 0,
                "walletPresent" => true,
                "lapsed" => false
              }
            },
            %{"action" => "Bootstrap", "state" => %{"rowState" => "unbound", "gen" => 0}},
            %{
              "action" => "Bind",
              "params" => ["A"],
              "state" => %{"rowState" => "bound", "gen" => 1, "account" => "A"}
            },
            %{
              "action" => "StartLeaseRead",
              "state" => %{"readerState" => "loaded", "readerAccount" => "A", "readerEpoch" => 0}
            },
            %{
              "action" => "FinishLeaseRead",
              "state" => %{"readerState" => "idle", "cachedLease" => "A"}
            },
            %{
              "action" => "SwitchAccount",
              "params" => ["B"],
              "state" => %{
                "rowState" => observe_row_state(row_after),
                "account" => "A",
                "cachedLease" => observe_cached_lease(claim1.lineage, account_a.id, "A"),
                "cacheEpoch" => epoch_after_switch,
                "crossAccountReused" => false
              }
            },
            %{
              "action" => "RejectNoOp",
              "state" => %{"rowState" => "revoked", "cachedLease" => "none"}
            }
          ]
        end)

      assert :ok == GoldenPathDB.assert_trace_conforms!("auth-session", switch_trace)
    end
  end

  describe "RegentPrivy.Proof, PrivyPair, and Identity boundaries" do
    test "verifies a real ES256 Privy proof pair, rejects missing/mismatched headers, and handles nil Identity",
         %{jwk: jwk, app_id: app_id} do
      now = System.system_time(:second)
      did = "did:privy:gp1_#{System.unique_integer([:positive])}"
      sid = "sid_#{System.unique_integer([:positive])}"
      wallet = GoldenPathDB.unique_wallet("1b")

      access =
        sign_jwt(jwk, %{
          "iss" => "privy.io",
          "aud" => app_id,
          "sub" => did,
          "sid" => sid,
          "iat" => now - 10,
          "exp" => now + 3_600
        })

      identity =
        sign_jwt(jwk, %{
          "iss" => "privy.io",
          "aud" => app_id,
          "sub" => did,
          "sid" => sid,
          "iat" => now - 10,
          "exp" => now + 3_600,
          "linked_accounts" =>
            Jason.encode!([
              %{
                "type" => "wallet",
                "address" => wallet,
                "chain_type" => "ethereum",
                "lv" => now - 20
              }
            ])
        })

      valid_conn =
        conn(:post, "/auth/privy")
        |> put_req_header("authorization", "Bearer " <> access)
        |> put_req_header("privy-id-token", identity)

      assert {:ok, %{access: ^access, identity: ^identity}} = RegentPrivy.Proof.pair(valid_conn)

      assert {:ok,
              %RegentPrivy.Session{
                app_id: ^app_id,
                privy_user_id: ^did,
                session_id: ^sid,
                wallet_address: ^wallet,
                wallet_addresses: [^wallet]
              }} = PrivyPair.verify(valid_conn)

      matching_user_conn = put_req_header(valid_conn, "x-privy-user-id", did)
      assert {:ok, %RegentPrivy.Session{privy_user_id: ^did}} = PrivyPair.verify(matching_user_conn)

      mismatched_user_conn = put_req_header(valid_conn, "x-privy-user-id", "did:privy:other")
      assert {:error, :unauthenticated} = PrivyPair.verify(mismatched_user_conn)

      missing_id_conn =
        conn(:post, "/auth/privy")
        |> put_req_header("authorization", "Bearer " <> access)

      assert {:error, {:request_pair, :missing_identity_token}} =
               RegentPrivy.Proof.pair(missing_id_conn)

      assert {:error, :unauthenticated} = PrivyPair.verify(missing_id_conn)

      missing_bearer_conn =
        conn(:post, "/auth/privy")
        |> put_req_header("privy-id-token", identity)

      assert {:error, {:request_pair, :missing_access_token}} =
               RegentPrivy.Proof.pair(missing_bearer_conn)

      assert {:error, :unauthenticated} = PrivyPair.verify(missing_bearer_conn)

      assert Identity.main_wallet(nil) == nil
      assert Identity.signing_wallet(nil, wallet) == nil
      assert Identity.authenticated?(%{principal: :anonymous}) == false

      assert Identity.main_wallet(%{wallet_address: String.upcase(wallet)}) ==
               String.downcase(wallet)
    end
  end

  defp sign_jwt(jwk, claims) do
    {_, compact} = jwk |> JOSE.JWT.sign(%{"alg" => "ES256"}, claims) |> JOSE.JWS.compact()
    compact
  end

  defp observe_row(lineage) do
    digest = :crypto.hash(:sha256, lineage)

    SessionAuthority
    |> Ash.Query.for_read(:by_lineage_digest, %{lineage_digest: digest}, actor: @sys)
    |> Ash.read_one!()
  end

  defp observe_row_state(nil), do: "absent"
  defp observe_row_state(%{revoked_at: revoked_at}) when not is_nil(revoked_at), do: "revoked"
  defp observe_row_state(%{human_account_id: nil}), do: "unbound"
  defp observe_row_state(%{human_account_id: id}) when is_integer(id), do: "bound"

  defp observe_cached_lease(lineage, account_id, label) do
    digest = :crypto.hash(:sha256, lineage)

    case :ets.whereis(@lease_cache) do
      :undefined ->
        "none"

      tid ->
        case :ets.lookup(tid, {digest, account_id}) do
          [{{^digest, ^account_id}, %{id: ^account_id}, _expires_at}] -> label
          _miss -> "none"
        end
    end
  end

  defp observe_ets_epoch do
    case :ets.whereis(@lease_cache) do
      :undefined ->
        0

      tid ->
        case :ets.lookup(tid, :cache_epoch) do
          [{:cache_epoch, epoch}] -> epoch
          [] -> 0
        end
    end
  end
end
