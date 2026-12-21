defmodule Regents.Siwa.LocalReadVerifierTest do
  use ExUnit.Case, async: false

  alias Elixir.Siwa.{HybridRequestAuth, LocalSigner, PostQuantum, RequestAuth}
  alias Regents.Siwa, as: SiwaDomain
  alias Regents.Siwa.{LeaseStateSync, LocalReadVerifier, SiteLeasePolicy}

  setup_all do
    if Process.whereis(LocalReadVerifier) == nil do
      start_supervised!(LocalReadVerifier)
    end

    :ok
  end

  setup do
    LocalReadVerifier.clear!()
    :ok
  end

  defp new_wallet do
    priv = :crypto.strong_rand_bytes(32)
    {:ok, <<4, xy::binary-size(64)>>} = ExSecp256k1.create_public_key(priv)
    <<_::binary-size(12), addr_bytes::binary-size(20)>> = ExKeccak.hash_256(xy)
    addr = "0x" <> Base.encode16(addr_bytes, case: :lower)

    signer =
      LocalSigner.from_private_key(
        "0x" <> Base.encode16(priv, case: :lower),
        "0x04" <> Base.encode16(xy, case: :lower),
        address: addr
      )

    {addr, signer}
  end

  defp future_iso(seconds) do
    DateTime.utc_now()
    |> DateTime.add(seconds, :second)
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  test "AshOban scheduled action & Ash policies are explicitly configured on SiteLeasePolicy" do
    schedules = AshOban.Info.oban_scheduled_actions(SiteLeasePolicy)
    assert [schedule] = schedules
    assert schedule.name == :sync_all
    assert schedule.action == :sync_all
    assert schedule.queue == :siwa_leases
    assert schedule.cron == "* * * * *"
    assert schedule.max_attempts == 3
    assert schedule.worker_module_name == Regents.Siwa.SiteLeasePolicy.Workers.SyncAll

    # Authorization denies non-System actors by default
    assert {:error, %Ash.Error.Forbidden{}} =
             SiwaDomain.list_site_lease_policies(actor: %{id: "random-user"})
  end

  test "LeaseStateSync retries transient transport/5xx errors without retrying auth failures" do
    opts = LeaseStateSync.default_http_opts("sk_test_secret")
    retry_fn = Keyword.fetch!(opts, :retry)
    req = Req.new(url: "https://siwa.regents.sh/api/shared/siwa/lease-state")

    assert Keyword.get(opts, :max_retries) == 2
    assert Keyword.get(opts, :receive_timeout) == 5_000
    assert {:delay, 250} = retry_fn.(req, %Req.TransportError{reason: :closed})
    assert {:delay, 250} = retry_fn.(req, %Req.TransportError{reason: :timeout})
    assert {:delay, 250} = retry_fn.(req, %Req.Response{status: 503})
    assert false == retry_fn.(req, %Req.Response{status: 401})
    assert false == retry_fn.(req, %Req.Response{status: 403})
  end

  test "ecc_only: verifies leased reads locally with secp256k1 and blocks 8A forged sigs, path tampers, replays, and POSTs" do
    {addr, signer} = new_wallet()
    subject = "eip155:8453:#{addr}"
    receipt = "fake.ecc.receipt"
    session = %{receipt: receipt, key_id: addr, wallet_address: addr, chain_id: 8453}

    agent_data = %{
      "verified" => true,
      "subject" => subject,
      "walletAddress" => addr,
      "keyId" => addr,
      "chainId" => 8453,
      "verificationMethod" => "eoa_recovery",
      "effectivePolicy" => "ecc_only",
      "policyVersion" => "pv_1",
      "leaseExpiresAt" => future_iso(60),
      "principal" => %{"audience" => "regents"}
    }

    assert :ok == LocalReadVerifier.cache_lease(agent_data, receipt, "regents.sh")

    # Smart wallets must NEVER be cached
    assert :ignored ==
             LocalReadVerifier.cache_lease(
               Map.put(agent_data, "verificationMethod", "erc1271"),
               "smart.receipt",
               "regents.sh"
             )

    # 1. Valid freshly signed GET verifies locally
    {:ok, req1} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/me", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:ok, %{"subject" => ^subject, "verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(req1, "regents")

    # 2. Replaying exact same GET headers is rejected locally (409)
    assert {:error, {409, "request_replayed", _}} =
             LocalReadVerifier.verify_leased_read(req1, "regents")

    # 3. 8A regression: same receipt + forged signature MUST be rejected (401)
    {:ok, req2} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/me", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    forged =
      put_in(
        req2.headers["x-siwa-signature"],
        "sig1=:" <> Base.encode64(:binary.copy(<<0>>, 65)) <> ":"
      )

    assert {:error, {401, "signature_invalid", _}} =
             LocalReadVerifier.verify_leased_read(forged, "regents")

    # 4. Path tamper with valid signature for /a replayed against /secret MUST be rejected (401)
    {:ok, req3} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/a", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    tampered = %{req3 | path: "/api/secret"}

    assert {:error, {401, "signature_invalid", _}} =
             LocalReadVerifier.verify_leased_read(tampered, "regents")

    # 5. Writes (POST) always miss so they go to remote http-verify
    {:ok, post_req} =
      RequestAuth.sign_request(
        %{method: "POST", path: "/api/write", authority: "regents.sh", body: "{}", headers: %{}},
        session,
        signer
      )

    assert :miss == LocalReadVerifier.verify_leased_read(post_req, "regents")
  end

  test "SIWA v3 hybrid_both: verifies secp256k1 + OTP ML-DSA-65 locally, blocks downgrades & Ash-synced denylist" do
    assert PostQuantum.supported?()
    {addr, signer} = new_wallet()
    {:ok, pq} = PostQuantum.generate_keypair()
    subject = "eip155:8453:#{addr}"
    receipt = "fake.pq.receipt"
    session = %{receipt: receipt, key_id: addr, wallet_address: addr, chain_id: 8453}

    agent_data = %{
      "verified" => true,
      "subject" => subject,
      "walletAddress" => addr,
      "keyId" => addr,
      "chainId" => 8453,
      "verificationMethod" => "eoa_recovery",
      "effectivePolicy" => "hybrid_both",
      "pqKeyId" => pq.pq_key_id,
      "pqPublicKey" => Base.url_encode64(pq.public_key, padding: false),
      "policyVersion" => "pv_v1",
      "leaseExpiresAt" => future_iso(60),
      "agentBook" => %{"humanId" => "human_abc", "agentCount" => 1},
      "principal" => %{"audience" => "regents"}
    }

    # Mismatched pqPublicKey / pqKeyId must fail closed and refuse caching
    assert :ignored ==
             LocalReadVerifier.cache_lease(
               Map.put(agent_data, "pqKeyId", "mldsa65:wrong"),
               receipt,
               "regents.sh"
             )

    assert :ok == LocalReadVerifier.cache_lease(agent_data, receipt, "regents.sh")

    # 1. Valid hybrid_both GET verifies BOTH secp256k1 and ML-DSA-65 locally
    {:ok, hybrid_req} =
      HybridRequestAuth.sign_request(
        %{method: "GET", path: "/api/pq-read", authority: "regents.sh", headers: %{}},
        session,
        policy: :hybrid_both,
        ecc_signer: signer,
        pq_private_key: pq.private_key,
        pq_key_id: pq.pq_key_id
      )

    assert {:ok, %{"effectivePolicy" => "hybrid_both", "verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(hybrid_req, "regents")

    # 2. Replay of hybrid GET is refused locally
    assert {:error, {409, "request_replayed", _}} =
             LocalReadVerifier.verify_leased_read(hybrid_req, "regents")

    # 3. Downgrade attempt (hybrid_both agent presenting ecc_only) MUST be refused
    {:ok, downgrade_req} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/pq-read", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:error, {401, code, _}} =
             LocalReadVerifier.verify_leased_read(downgrade_req, "regents")

    assert code in ["algorithm_downgrade_refused", "pq_signature_required"]

    # 4. Ash policy snapshot blocking the humanId refuses cached reads immediately with 403
    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_v1",
      require_pq_hybrid: true,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: ["human_abc"]
    })

    {:ok, hybrid_req2} =
      HybridRequestAuth.sign_request(
        %{method: "GET", path: "/api/pq-read-2", authority: "regents.sh", headers: %{}},
        session,
        policy: :hybrid_both,
        ecc_signer: signer,
        pq_private_key: pq.private_key,
        pq_key_id: pq.pq_key_id
      )

    assert {:error, {403, "agent_blocked", _}} =
             LocalReadVerifier.verify_leased_read(hybrid_req2, "regents")

    # 5. Re-caching under pv_v1 then bumping policy_version to pv_v2 immediately evicts stale leases
    assert :ok == LocalReadVerifier.cache_lease(agent_data, receipt, "regents.sh")

    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_v2",
      require_pq_hybrid: true,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: []
    })

    assert :miss == LocalReadVerifier.verify_leased_read(hybrid_req2, "regents")
  end

  test "missing or empty x-siwa-receipt always returns :miss (never false)" do
    req_missing = %{
      method: "GET",
      path: "/api/agents/v1/me",
      authority: "regents.sh",
      headers: %{}
    }

    req_empty = %{
      method: "GET",
      path: "/api/agents/v1/me",
      authority: "regents.sh",
      headers: %{"x-siwa-receipt" => ""}
    }

    assert :miss == LocalReadVerifier.verify_leased_read(req_missing, "regents")
    assert :miss == LocalReadVerifier.verify_leased_read(req_empty, "regents")
  end

  test "replay table exhaustion fails closed without wiping unexpired nonces, while sweeping expired ones" do
    {addr, signer} = new_wallet()
    subject = "eip155:8453:#{addr}"
    receipt = "fake.cap.receipt"
    session = %{receipt: receipt, key_id: addr, wallet_address: addr, chain_id: 8453}

    agent_data = %{
      "verified" => true,
      "subject" => subject,
      "walletAddress" => addr,
      "keyId" => addr,
      "chainId" => 8453,
      "verificationMethod" => "eoa_recovery",
      "effectivePolicy" => "ecc_only",
      "policyVersion" => "pv_cap",
      "leaseExpiresAt" => future_iso(60),
      "principal" => %{"audience" => "regents"}
    }

    assert :ok == LocalReadVerifier.cache_lease(agent_data, receipt, "regents.sh")

    {:ok, req_used} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/me", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:ok, %{"verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(req_used, "regents")

    # Fill the local replay table to @max_replays (50_000) with unexpired sentinel entries.
    future_s = System.system_time(:second) + 120

    fill_entries =
      for i <- 1..50_000 do
        {"sentinel-unexpired-#{i}", future_s}
      end

    :ets.insert(:regents_siwa_read_replays, fill_entries)

    # 1. Existing unexpired replay nonce MUST remain intact and return 409 (never wiped!).
    assert {:error, {409, "request_replayed", _}} =
             LocalReadVerifier.verify_leased_read(req_used, "regents")

    # 2. A fresh GET when replay table is full of unexpired entries fails closed with :miss
    #    (delegating to remote http-verify instead of wiping the replay table).
    {:ok, req_fresh} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/fresh", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert :miss == LocalReadVerifier.verify_leased_read(req_fresh, "regents")

    # 3. Replacing sentinels with expired entries allows capacity reclamation via sweep.
    past_s = System.system_time(:second) - 10

    expired_entries =
      for i <- 1..50_000 do
        {"sentinel-unexpired-#{i}", past_s}
      end

    :ets.insert(:regents_siwa_read_replays, expired_entries)

    assert {:ok, %{"verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(req_fresh, "regents")
  end

  test "nil policyVersion leases are invalidated on snapshot arrival, blocked_humans is case-insensitive, and PubSub syncs snapshots" do
    unless Process.whereis(Regents.PubSub) do
      start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
    end

    # Ensure LocalReadVerifier is subscribed to PubSub even if started earlier
    Phoenix.PubSub.subscribe(Regents.PubSub, LocalReadVerifier.policy_topic())

    {addr, signer} = new_wallet()
    subject = "eip155:8453:#{addr}"
    receipt = "fake.nilpv.receipt"
    session = %{receipt: receipt, key_id: addr, wallet_address: addr, chain_id: 8453}

    agent_data = %{
      "verified" => true,
      "subject" => subject,
      "walletAddress" => addr,
      "keyId" => addr,
      "chainId" => 8453,
      "verificationMethod" => "eoa_recovery",
      "effectivePolicy" => "ecc_only",
      "policyVersion" => nil,
      "leaseExpiresAt" => future_iso(60),
      "agentBook" => %{"humanId" => "Human_MixedCase_42", "agentCount" => 1},
      "principal" => %{"audience" => "regents"}
    }

    assert :ok == LocalReadVerifier.cache_lease(agent_data, receipt, "regents.sh")

    # Snapshot with a real policy_version MUST evict leases cached with policy_version: nil
    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_real",
      require_pq_hybrid: false,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: []
    })

    {:ok, req1} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/me", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert :miss == LocalReadVerifier.verify_leased_read(req1, "regents")

    # Mixed-case blocked_humans ("human_mixedcase_42") MUST block "Human_MixedCase_42"
    assert :ok ==
             LocalReadVerifier.cache_lease(
               Map.put(agent_data, "policyVersion", "pv_real"),
               receipt,
               "regents.sh"
             )

    send(
      Process.whereis(LocalReadVerifier),
      {:siwa_policy_snapshot,
       %{
         audience: "regents",
         policy_version: "pv_real",
         require_pq_hybrid: false,
         require_agent_book: false,
         require_erc8004: false,
         blocked_subjects: [],
         blocked_humans: ["  human_mixedcase_42  "]
       }}
    )

    # Sync with GenServer mailbox before verifying
    _ = :sys.get_state(LocalReadVerifier)

    {:ok, req2} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/agents/v1/me2", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:error, {403, "agent_blocked", _}} =
             LocalReadVerifier.verify_leased_read(req2, "regents")
  end

  test "SM-12: audience isolation, PQ upgrade eviction before policy gate, case-insensitive human denylist, and replay table never wipes unexpired entries" do
    assert PostQuantum.supported?()
    {addr, signer} = new_wallet()
    {:ok, pq} = PostQuantum.generate_keypair()
    subject = "eip155:8453:#{addr}"
    receipt = "fake.sm12.receipt"
    session = %{receipt: receipt, key_id: addr, wallet_address: addr, chain_id: 8453}

    ecc_data = %{
      "verified" => true,
      "subject" => subject,
      "walletAddress" => addr,
      "keyId" => addr,
      "chainId" => 8453,
      "verificationMethod" => "eoa_recovery",
      "effectivePolicy" => "ecc_only",
      "policyVersion" => "pv_1",
      "leaseExpiresAt" => future_iso(60),
      "agentBook" => %{"humanId" => "0xAbCdEf1234", "agentCount" => 1},
      "principal" => %{"audience" => "regents"}
    }

    assert :ok == LocalReadVerifier.cache_lease(ecc_data, receipt, "regents.sh")

    # 1. Cross-audience probe returns :miss and MUST NOT delete the cached lease for "regents".
    {:ok, req1} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/one", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert :miss == LocalReadVerifier.verify_leased_read(req1, "other-audience")

    assert {:ok, %{"verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(req1, "regents")

    # 2. If site enables require_pq_hybrid and agent sends a fresh PQ request while ecc_only lease is cached,
    #    LocalReadVerifier MUST evict the stale ecc_only lease and return :miss (not 403 site_policy_pq_required).
    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_1",
      require_pq_hybrid: true,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: []
    })

    {:ok, upgraded_req} =
      HybridRequestAuth.sign_request(
        %{method: "GET", path: "/api/two", authority: "regents.sh", headers: %{}},
        session,
        policy: :hybrid_both,
        ecc_signer: signer,
        pq_private_key: pq.private_key,
        pq_key_id: pq.pq_key_id
      )

    assert :miss == LocalReadVerifier.verify_leased_read(upgraded_req, "regents")

    # 3. Case-insensitive humanId denylist blocks "0xAbCdEf1234" when snapshot blocks "0xabcdef1234".
    assert :ok == LocalReadVerifier.cache_lease(ecc_data, receipt, "regents.sh")

    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_1",
      require_pq_hybrid: false,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: ["0XABCDEF1234"]
    })

    {:ok, req2} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/three", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:error, {403, "agent_blocked", _}} =
             LocalReadVerifier.verify_leased_read(req2, "regents")

    # 4. Replay table saturation MUST fail closed (:miss) and NEVER wipe unexpired replay markers.
    LocalReadVerifier.put_policy_snapshot(%{
      audience: "regents",
      policy_version: "pv_1",
      require_pq_hybrid: false,
      require_agent_book: false,
      require_erc8004: false,
      blocked_subjects: [],
      blocked_humans: []
    })

    assert :ok == LocalReadVerifier.cache_lease(ecc_data, receipt, "regents.sh")

    {:ok, req3} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/four", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert {:ok, %{"verifiedLocally" => true}} =
             LocalReadVerifier.verify_leased_read(req3, "regents")

    future_exp = System.system_time(:second) + 300
    filler = for i <- 1..50_000, do: {{"flood", i}, future_exp}
    :ets.insert(:regents_siwa_read_replays, filler)

    # Replaying req3 under saturation STILL refuses with 409 (unexpired marker was NOT wiped!).
    assert {:error, {409, "request_replayed", _}} =
             LocalReadVerifier.verify_leased_read(req3, "regents")

    # A brand-new request fails closed to :miss (delegating replay check to remote http-verify).
    {:ok, req4} =
      RequestAuth.sign_request(
        %{method: "GET", path: "/api/five", authority: "regents.sh", headers: %{}},
        session,
        signer
      )

    assert :miss == LocalReadVerifier.verify_leased_read(req4, "regents")
  end
end
