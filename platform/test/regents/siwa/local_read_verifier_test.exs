defmodule Regents.Siwa.LocalReadVerifierTest do
  use ExUnit.Case, async: false

  alias Elixir.Siwa.{HybridRequestAuth, LocalSigner, PostQuantum, RequestAuth}
  alias Regents.Siwa, as: SiwaDomain
  alias Regents.Siwa.{LocalReadVerifier, SiteLeasePolicy}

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
    assert schedule.worker_module_name == Regents.Siwa.SiteLeasePolicy.Workers.SyncAll

    # Authorization denies non-System actors by default
    assert {:error, %Ash.Error.Forbidden{}} =
             SiwaDomain.list_site_lease_policies(actor: %{id: "random-user"})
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
end
