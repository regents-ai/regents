defmodule RegentsWeb.Cloak.TrioApiTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Cloak
  alias Regents.Cloak.{DeviceLinkChallenge, MachinePass}
  alias Regents.Repo
  alias Regents.Test.GoldenPathDB

  @sys %SystemActor{}
  @test_app_id "trio-cloak-test-app"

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

  describe "PKCE + Ed25519 Cloak Desktop device-link lifecycle" do
    test "start -> pending poll -> mobile biometric gate -> approve -> single-use consume -> summary -> revoke",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        bob = GoldenPathDB.seed_human_account()
        keys = generate_device_keys()

        # 1. Start device-link challenge
        start_conn =
          json_request(:post, "/api/v1/cloak/device-link/start", %{
            "deviceLabel" => "Sean's MacBook Pro",
            "platform" => "macos",
            "cloakVersion" => "0.9.5",
            "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
            "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
            "pkceChallengeS256" => keys.pkce_challenge,
            "requestedScopes" => ["account:read", "directory:read"],
            "tailscaleOrigin" => "https://Seans-Mac.tail1234.ts.net",
            "fingerprint" => "sha256:device-fp-01"
          })

        assert start_conn.status == 200
        assert get_resp_header(start_conn, "cache-control") == ["private, no-store"]

        %{
          "linkId" => link_id,
          "shortCode" => short_code,
          "qrUrl" => qr_url,
          "pollIntervalSeconds" => 2,
          "expiresAtUnix" => expires_at_unix
        } = Jason.decode!(start_conn.resp_body)

        assert String.starts_with?(link_id, "lnk_")
        assert Regex.match?(~r/\A[A-Z2-9]{4}-[A-Z2-9]{4}\z/, short_code)
        assert qr_url == "https://regents.sh/device-link/" <> link_id
        assert is_integer(expires_at_unix)

        sig = sign_link_poll(link_id, keys.pkce_verifier, keys.signing_priv)

        # 2. Poll while pending
        pending_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => sig
          })

        assert pending_conn.status == 200

        assert %{"status" => "pending", "expiresAtUnix" => ^expires_at_unix} =
                 Jason.decode!(pending_conn.resp_body)

        # 3. Inspect challenge by shortCode via Privy mobile bearer
        show_conn =
          json_request(:get, "/api/v1/cloak/device-link/#{short_code}", nil,
            privy: {jwk, app_id, alice}
          )

        assert show_conn.status == 200

        %{
          "challenge" => %{
            "linkId" => ^link_id,
            "shortCode" => ^short_code,
            "status" => "pending",
            "tailscaleOrigin" => "https://seans-mac.tail1234.ts.net"
          }
        } = Jason.decode!(show_conn.resp_body)

        # 4. Mobile approval without biometricVerified fails closed with 403
        no_bio_conn =
          json_request(
            :post,
            "/api/v1/cloak/device-link/#{link_id}/decision",
            %{"decision" => "approve", "biometricVerified" => false},
            privy: {jwk, app_id, alice}
          )

        assert no_bio_conn.status == 403

        assert %{"error" => "biometric_verification_required"} =
                 Jason.decode!(no_bio_conn.resp_body)

        # 5. Mobile approval with biometricVerified succeeds
        approve_conn =
          json_request(
            :post,
            "/api/v1/cloak/device-link/#{link_id}/decision",
            %{
              "decision" => "approve",
              "biometricVerified" => true,
              "deviceName" => "Sean Mac Studio"
            },
            privy: {jwk, app_id, alice}
          )

        assert approve_conn.status == 200

        %{
          "challenge" => %{
            "status" => "approved",
            "deviceLabel" => "Sean Mac Studio",
            "deviceName" => "Sean Mac Studio"
          },
          "linkedDevice" => %{"deviceId" => device_id, "label" => "Sean Mac Studio"}
        } = Jason.decode!(approve_conn.resp_body)

        # 6. Replay decision fails with 409
        replay_decision_conn =
          json_request(
            :post,
            "/api/v1/cloak/device-link/#{link_id}/decision",
            %{"decision" => "approve", "biometricVerified" => true},
            privy: {jwk, app_id, alice}
          )

        assert replay_decision_conn.status == 409

        # 7. Unrelated human (Bob) cannot inspect Alice's approved challenge
        bob_show_conn =
          json_request(:get, "/api/v1/cloak/device-link/#{link_id}", nil,
            privy: {jwk, app_id, bob}
          )

        assert bob_show_conn.status == 404

        # 8. First approved poll consumes challenge strictly once and returns deviceSessionToken
        consume_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => sig
          })

        assert consume_conn.status == 200

        %{
          "status" => "approved",
          "deviceId" => ^device_id,
          "deviceSessionToken" => device_token,
          "sessionExpiresAtUnix" => session_expires_at,
          "account" => %{
            "privyUserId" => alice_did,
            "linkedWallets" => linked_wallets,
            "linkedDevices" => linked_devices
          }
        } = Jason.decode!(consume_conn.resp_body)

        assert alice_did == alice.privy_user_id
        assert is_binary(device_token) and byte_size(device_token) >= 40
        assert is_integer(session_expires_at)
        assert Enum.all?(linked_wallets, &(&1["readOnly"] == true))
        assert Enum.any?(linked_devices, &(&1["deviceId"] == device_id))

        # 9. Replay poll returns consumed without issuing another token
        replay_poll_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => sig
          })

        assert replay_poll_conn.status == 200

        assert %{"status" => "consumed"} =
                 decoded_replay = Jason.decode!(replay_poll_conn.resp_body)

        refute Map.has_key?(decoded_replay, "deviceSessionToken")

        # 10. Linked device reads /account/summary with readOnly wallets
        summary_conn =
          json_request(:get, "/api/v1/cloak/account/summary", nil, bearer: device_token)

        assert summary_conn.status == 200

        %{
          "privyUserId" => ^alice_did,
          "linkedWallets" => summary_wallets,
          "linkedDevices" => summary_devices
        } = Jason.decode!(summary_conn.resp_body)

        assert length(summary_wallets) >= 1
        assert Enum.all?(summary_wallets, &(&1["readOnly"] == true))
        assert Enum.any?(summary_devices, &(&1["deviceId"] == device_id))

        # 11. Revoke linked device -> /account/summary returns 401 immediately
        revoke_conn =
          json_request(:post, "/api/v1/cloak/device-link/revoke", %{}, bearer: device_token)

        assert revoke_conn.status == 200
        assert %{"ok" => true} = Jason.decode!(revoke_conn.resp_body)

        revoked_summary_conn =
          json_request(:get, "/api/v1/cloak/account/summary", nil, bearer: device_token)

        assert revoked_summary_conn.status == 401
      end)
    end

    test "rejects expired links (410), bad PKCE/Ed25519 proofs (403), and non-.ts.net tailscaleOrigin (422)",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        keys = generate_device_keys()

        # Non-.ts.net origins must all fail with 422
        for bad_origin <- [
              "https://evil.example.com",
              "http://mac.tail123.ts.net",
              "https://ts.net",
              "https://mac.tail123.ts.net/path",
              "https://mac.tail123.ts.net?foo=bar",
              "https://user:pass@mac.tail123.ts.net",
              "https://mac.tail123.ts.net:8443",
              "https://mac.ts.net.attacker.com"
            ] do
          bad_start =
            json_request(:post, "/api/v1/cloak/device-link/start", %{
              "deviceLabel" => "Bad Origin Device",
              "platform" => "macos",
              "cloakVersion" => "0.9.5",
              "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
              "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
              "pkceChallengeS256" => keys.pkce_challenge,
              "tailscaleOrigin" => bad_origin
            })

          assert bad_start.status == 422,
                 "expected 422 for tailscaleOrigin=#{inspect(bad_origin)}"
        end

        # Start valid challenge and test bad PKCE and bad Ed25519 signature
        start_conn =
          json_request(:post, "/api/v1/cloak/device-link/start", %{
            "deviceLabel" => "Mac Mini",
            "platform" => "macos",
            "cloakVersion" => "0.9.5",
            "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
            "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
            "pkceChallengeS256" => keys.pkce_challenge
          })

        %{"linkId" => link_id} = Jason.decode!(start_conn.resp_body)
        valid_sig = sign_link_poll(link_id, keys.pkce_verifier, keys.signing_priv)

        # Wrong PKCE verifier -> 403
        wrong_verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

        bad_pkce_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => wrong_verifier,
            "deviceSignatureB64Url" => valid_sig
          })

        assert bad_pkce_conn.status == 403

        # Wrong Ed25519 signature (signed by different key) -> 403
        other_keys = generate_device_keys()
        bad_sig = sign_link_poll(link_id, keys.pkce_verifier, other_keys.signing_priv)

        bad_sig_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => bad_sig
          })

        assert bad_sig_conn.status == 403

        # Expired challenge created directly via Ash domain action -> 410 on poll & decision
        {:ok, %DeviceLinkChallenge{} = expired} =
          Cloak.start_device_link_challenge(
            %{
              device_label: "Expired Mac",
              platform: "macos",
              cloak_version: "0.9.5",
              device_signing_pub_key_b64_url: keys.signing_pub_b64,
              device_box_pub_key_b64_url: keys.box_pub_b64,
              pkce_challenge_s256: keys.pkce_challenge,
              expires_at_override: DateTime.add(DateTime.utc_now(), -30, :second)
            },
            actor: @sys
          )

        expired_sig = sign_link_poll(expired.link_id, keys.pkce_verifier, keys.signing_priv)

        expired_poll_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => expired.link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => expired_sig
          })

        assert expired_poll_conn.status == 410
        assert %{"status" => "expired"} = Jason.decode!(expired_poll_conn.resp_body)

        expired_decision_conn =
          json_request(
            :post,
            "/api/v1/cloak/device-link/#{expired.link_id}/decision",
            %{"decision" => "approve", "biometricVerified" => true},
            privy: {jwk, app_id, alice}
          )

        assert expired_decision_conn.status == 410
      end)
    end
  end

  describe "directory never-wake, signed machine pass, presence, inbox, and mobile account" do
    test "directory never wakes sleeping CloudRuntime, backgroundPoll pass returns 409, explicit open returns signed pass",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        bob = GoldenPathDB.seed_human_account()

        {alice_device_id, alice_device_token} = link_desktop_for_account(alice, jwk, app_id)
        alice_sprite_id = seed_cloud_runtime!(alice, "alice-sleeping-sprite", "sleeping")
        bob_sprite_id = seed_cloud_runtime!(bob, "bob-sleeping-sprite", "sleeping")

        # Directory read returns sleeping sprite from Postgres only (wakeOnOpenOnly: true)
        dir_conn =
          json_request(:get, "/api/v1/cloak/directory", nil, privy: {jwk, app_id, alice})

        assert dir_conn.status == 200

        %{
          "privyUserId" => privy_did,
          "desktopActiveAtKeyboard" => false,
          "cloakDesktops" => desktops,
          "cloudSprites" => sprites,
          "siwaAgents" => agents
        } = Jason.decode!(dir_conn.resp_body)

        assert privy_did == alice.privy_user_id
        assert Enum.any?(desktops, &(&1["deviceId"] == alice_device_id))
        assert is_list(agents)

        assert [
                 %{
                   "id" => ^alice_sprite_id,
                   "spriteName" => "alice-sleeping-sprite",
                   "status" => "sleeping",
                   "wakeOnOpenOnly" => true
                 }
               ] = sprites

        # Background poll refuses to mint a pass for sleeping cloud sprite (409 machine_asleep)
        bg_pass_conn =
          json_request(
            :post,
            "/api/v1/cloak/directory/machines/#{alice_sprite_id}/pass",
            %{"targetKind" => "cloud_sprite", "backgroundPoll" => true},
            privy: {jwk, app_id, alice}
          )

        assert bg_pass_conn.status == 409
        assert %{"error" => "machine_asleep"} = Jason.decode!(bg_pass_conn.resp_body)

        # Explicit user open (backgroundPoll: false) mints 300s HMAC-SHA256 signed machine pass
        open_pass_conn =
          json_request(
            :post,
            "/api/v1/cloak/directory/machines/#{alice_sprite_id}/pass",
            %{"targetKind" => "cloud_sprite", "backgroundPoll" => false},
            bearer: alice_device_token
          )

        assert open_pass_conn.status == 200

        %{
          "passToken" => pass_token,
          "machineId" => ^alice_sprite_id,
          "targetKind" => "cloud_sprite",
          "endpointUrl" => "https://alice-sleeping-sprite.sprites.dev",
          "status" => "sleeping",
          "ttlSeconds" => 300,
          "expiresAtUnix" => exp_unix
        } = Jason.decode!(open_pass_conn.resp_body)

        secret = RegentsWeb.Endpoint.config(:secret_key_base)
        assert {:ok, claims} = MachinePass.verify(pass_token, secret)
        assert claims["sub"] == alice.privy_user_id
        assert claims["humanAccountId"] == alice.id
        assert claims["machineId"] == alice_sprite_id
        assert claims["targetKind"] == "cloud_sprite"
        assert claims["exp"] == exp_unix

        # Cross-account isolation: Alice cannot mint a pass for Bob's sprite (404)
        cross_pass_conn =
          json_request(
            :post,
            "/api/v1/cloak/directory/machines/#{bob_sprite_id}/pass",
            %{"targetKind" => "cloud_sprite", "backgroundPoll" => false},
            privy: {jwk, app_id, alice}
          )

        assert cross_pass_conn.status == 404
      end)
    end

    test "presence suppresses mobile push on unified inbox and enforces atomic owner-only ack",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        bob = GoldenPathDB.seed_human_account()
        {device_id, device_token} = link_desktop_for_account(alice, jwk, app_id)

        # 1. Invalid tailscaleOrigin on presence fails with 422
        bad_presence =
          json_request(
            :post,
            "/api/v1/cloak/presence",
            %{"activeAtKeyboard" => true, "tailscaleOrigin" => "https://evil.com/x"},
            bearer: device_token
          )

        assert bad_presence.status == 422

        # 2. Record inbox item while desktop is NOT active at keyboard -> push NOT suppressed
        inbox_before =
          json_request(
            :post,
            "/api/v1/cloak/inbox",
            %{
              "kind" => "cloak_approval",
              "approvalKind" => "privacy_pools_v2",
              "externalId" => "ext-approval-1",
              "machineId" => device_id,
              "machineName" => "Sean Mac Studio",
              "title" => "Shielded withdrawal",
              "summary" => "Approve 50 USDC withdrawal on Base."
            },
            bearer: device_token
          )

        assert inbox_before.status == 201

        %{
          "suppressMobilePush" => false,
          "item" => %{"id" => item_id_1, "pushSuppressedReason" => nil, "status" => "pending"}
        } = Jason.decode!(inbox_before.resp_body)

        # 3. Mark desktop active at keyboard via /presence
        presence_conn =
          json_request(
            :post,
            "/api/v1/cloak/presence",
            %{
              "activeAtKeyboard" => true,
              "idleSeconds" => 2,
              "tailscaleOrigin" => "https://sean-studio.tail99.ts.net",
              "fingerprint" => "sha256:updated-fp"
            },
            bearer: device_token
          )

        assert presence_conn.status == 200

        assert %{"ok" => true, "activeAtKeyboard" => true, "suppressMobilePush" => true} =
                 Jason.decode!(presence_conn.resp_body)

        # 4. Recording a new inbox item while desktop is active suppresses mobile push
        inbox_suppressed =
          json_request(
            :post,
            "/api/v1/cloak/inbox",
            %{
              "kind" => "cloak_approval",
              "approvalKind" => "secret_tripwire",
              "externalId" => "ext-approval-2",
              "machineId" => device_id,
              "machineName" => "Sean Mac Studio",
              "title" => "Secret tripwire",
              "summary" => "Blocked outbound credential in CloakDoor."
            },
            bearer: device_token
          )

        assert inbox_suppressed.status == 201

        %{
          "suppressMobilePush" => true,
          "item" => %{
            "id" => item_id_2,
            "pushSuppressedReason" => "desktop_keyboard_active",
            "status" => "pending"
          }
        } = Jason.decode!(inbox_suppressed.resp_body)

        # 5. GET /api/v1/cloak/inbox reports desktopActiveAtKeyboard: true and lists items
        list_conn =
          json_request(:get, "/api/v1/cloak/inbox", nil, privy: {jwk, app_id, alice})

        assert list_conn.status == 200

        %{"desktopActiveAtKeyboard" => true, "items" => items} =
          Jason.decode!(list_conn.resp_body)

        assert Enum.map(items, & &1["id"]) |> MapSet.new() == MapSet.new([item_id_1, item_id_2])

        # 6. Cross-account ack by Bob returns 404
        bob_ack =
          json_request(
            :post,
            "/api/v1/cloak/inbox/#{item_id_1}/ack",
            %{"status" => "approved"},
            privy: {jwk, app_id, bob}
          )

        assert bob_ack.status == 404

        # 7. Owner ack succeeds atomically, and replay fails with 409
        ack_conn =
          json_request(
            :post,
            "/api/v1/cloak/inbox/#{item_id_1}/ack",
            %{"status" => "approved"},
            privy: {jwk, app_id, alice}
          )

        assert ack_conn.status == 200

        assert %{"item" => %{"id" => ^item_id_1, "status" => "approved"}} =
                 Jason.decode!(ack_conn.resp_body)

        replay_ack =
          json_request(
            :post,
            "/api/v1/cloak/inbox/#{item_id_1}/ack",
            %{"status" => "rejected"},
            privy: {jwk, app_id, alice}
          )

        assert replay_ack.status == 409

        # 8. GET /api/v1/mobile/account matches mobileAccount.ts schema and includes active pairedDevices
        mobile_conn =
          json_request(:get, "/api/v1/mobile/account", nil, privy: {jwk, app_id, alice})

        assert mobile_conn.status == 200

        %{
          "account" => %{
            "handle" => handle,
            "privyUserId" => mobile_did,
            "primarySmartAccount" => primary_wallet,
            "linkedWallets" => mobile_wallets,
            "pairedDevices" => paired_devices
          }
        } = Jason.decode!(mobile_conn.resp_body)

        assert String.starts_with?(handle, "@")
        assert mobile_did == alice.privy_user_id
        assert primary_wallet == alice.wallet_address

        assert Enum.all?(mobile_wallets, fn w ->
                 MapSet.new(Map.keys(w)) ==
                   MapSet.new(["address", "label", "kind", "chainId", "isPrimary"]) and
                   w["kind"] in ["smart_account", "embedded", "external", "agent", "hardware"]
               end)

        assert [
                 %{
                   "id" => ^device_id,
                   "deviceId" => ^device_id,
                   "kind" => "cloak_mac",
                   "tailscaleOrigin" => "https://sean-studio.tail99.ts.net",
                   "fingerprint" => "sha256:updated-fp",
                   "activeAtKeyboard" => true
                 }
               ] = paired_devices
      end)
    end

    test "browser session approval endpoint works with CSRF and /device-link/:linkId renders cleanly" do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        keys = generate_device_keys()

        start_conn =
          json_request(:post, "/api/v1/cloak/device-link/start", %{
            "deviceLabel" => "Browser Approved Mac",
            "platform" => "macos",
            "cloakVersion" => "0.9.5",
            "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
            "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
            "pkceChallengeS256" => keys.pkce_challenge
          })

        %{"linkId" => link_id} = Jason.decode!(start_conn.resp_body)

        # Signed-out GET /device-link/:linkId renders page with sign-in control
        page_conn =
          conn(:get, "/device-link/#{link_id}")
          |> put_req_header("accept", "text/html")
          |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

        assert page_conn.status == 200
        assert page_conn.resp_body =~ "Device Link"
        assert page_conn.resp_body =~ "Sign in"

        # Bind a real SessionAuthority browser session
        claim0 = SessionAuthority.bootstrap()
        {:ok, :bind, bound_claim} = SessionAuthority.sign_in(claim0, alice.id)
        session_map = SessionAuthority.session(bound_claim)

        # Browser GET /api/v1/cloak/device-link/:linkId succeeds with session cookie
        browser_get =
          conn(:get, "/api/v1/cloak/device-link/#{link_id}")
          |> put_req_header("accept", "application/json")
          |> init_test_session(session_map)
          |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

        assert browser_get.status == 200
        assert %{"challenge" => %{"linkId" => ^link_id}} = Jason.decode!(browser_get.resp_body)

        # Browser POST decision WITHOUT CSRF token fails closed with 401
        no_csrf_post =
          conn(:post, "/api/v1/cloak/device-link/#{link_id}/decision", %{
            "decision" => "approve"
          })
          |> put_req_header("accept", "application/json")
          |> init_test_session(session_map)
          |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

        assert no_csrf_post.status == 401

        # Browser POST decision WITH valid CSRF token approves without biometricVerified
        Plug.CSRFProtection.delete_csrf_token()
        csrf_token = Plug.CSRFProtection.get_csrf_token()
        csrf_state = Plug.CSRFProtection.dump_state()

        csrf_post =
          conn(:post, "/api/v1/cloak/device-link/#{link_id}/decision", %{
            "decision" => "approve"
          })
          |> put_req_header("accept", "application/json")
          |> put_req_header("x-csrf-token", csrf_token)
          |> init_test_session(Map.put(session_map, "_csrf_token", csrf_state))
          |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

        assert csrf_post.status == 200
        assert %{"challenge" => %{"status" => "approved"}} = Jason.decode!(csrf_post.resp_body)
      end)
    end

    test "enforces fail-closed Ash policies, deny flow, cloak_desktop pass, and rate limits", %{
      jwk: jwk,
      app_id: app_id
    } do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        keys = generate_device_keys()

        agent = %Agent{
          wallet_address: "0x9fa152b0eadbfe9a7c5c0a8e1d11784f22669a3e",
          audience: "regents",
          verification_method: :eoa_recovery,
          chain_id: 8453
        }

        # Fail-closed Ash policies refuse nil and Agent actors
        for forbidden <- [nil, agent] do
          refute Cloak.can_start_device_link_challenge?(forbidden)
          refute Cloak.can_register_linked_device?(forbidden)
          refute Cloak.can_record_inbox_item?(forbidden)
        end

        # Deny flow does not require biometricVerified and returns status: "denied" on poll
        deny_start =
          json_request(:post, "/api/v1/cloak/device-link/start", %{
            "deviceLabel" => "Denied Mac",
            "platform" => "macos",
            "cloakVersion" => "0.9.5",
            "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
            "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
            "pkceChallengeS256" => keys.pkce_challenge
          })

        %{"linkId" => deny_link_id} = Jason.decode!(deny_start.resp_body)

        deny_conn =
          json_request(
            :post,
            "/api/v1/cloak/device-link/#{deny_link_id}/decision",
            %{"decision" => "deny"},
            privy: {jwk, app_id, alice}
          )

        assert deny_conn.status == 200

        assert %{"challenge" => %{"status" => "denied"}, "linkedDevice" => nil} =
                 Jason.decode!(deny_conn.resp_body)

        deny_sig = sign_link_poll(deny_link_id, keys.pkce_verifier, keys.signing_priv)

        denied_poll =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => deny_link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => deny_sig
          })

        assert denied_poll.status == 200
        assert %{"status" => "denied"} = Jason.decode!(denied_poll.resp_body)

        # Cloak Desktop signed pass issuance returns normalized tailscaleOrigin & verifiable pass
        {device_id, _device_token} = link_desktop_for_account(alice, jwk, app_id)

        desktop_pass_conn =
          json_request(
            :post,
            "/api/v1/cloak/directory/machines/#{device_id}/pass",
            %{"targetKind" => "cloak_desktop", "backgroundPoll" => false},
            privy: {jwk, app_id, alice}
          )

        assert desktop_pass_conn.status == 200

        %{
          "passToken" => desktop_pass_token,
          "machineId" => ^device_id,
          "targetKind" => "cloak_desktop",
          "endpointUrl" => "https://sean-studio.tail99.ts.net",
          "ttlSeconds" => 300
        } = Jason.decode!(desktop_pass_conn.resp_body)

        secret = RegentsWeb.Endpoint.config(:secret_key_base)
        assert {:ok, claims} = MachinePass.verify(desktop_pass_token, secret)
        assert claims["machineId"] == device_id
        assert claims["targetKind"] == "cloak_desktop"

        # Rate limiter enforces budget on unauthenticated /device-link/start per client IP
        limit = Application.fetch_env!(:regents, :limits)[:cloak_device_link_start][:limit]
        isolated_ip = {198, 51, 100, 77}

        for _i <- 1..limit do
          c =
            conn(:post, "/api/v1/cloak/device-link/start", "{}")
            |> Map.put(:remote_ip, isolated_ip)
            |> put_req_header("content-type", "application/json")
            |> put_req_header("accept", "application/json")
            |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

          assert c.status in [200, 422]
        end

        limited =
          conn(:post, "/api/v1/cloak/device-link/start", "{}")
          |> Map.put(:remote_ip, isolated_ip)
          |> put_req_header("content-type", "application/json")
          |> put_req_header("accept", "application/json")
          |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))

        assert limited.status == 429
        assert get_resp_header(limited, "retry-after") != []
      end)
    end
  end

  defp link_desktop_for_account(account, jwk, app_id) do
    keys = generate_device_keys()

    start_conn =
      json_request(:post, "/api/v1/cloak/device-link/start", %{
        "deviceLabel" => "Sean Mac Studio",
        "platform" => "macos",
        "cloakVersion" => "0.9.5",
        "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
        "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
        "pkceChallengeS256" => keys.pkce_challenge,
        "tailscaleOrigin" => "https://sean-studio.tail99.ts.net",
        "fingerprint" => "sha256:initial-fp"
      })

    %{"linkId" => link_id} = Jason.decode!(start_conn.resp_body)

    approve_conn =
      json_request(
        :post,
        "/api/v1/cloak/device-link/#{link_id}/decision",
        %{"decision" => "approve", "biometricVerified" => true},
        privy: {jwk, app_id, account}
      )

    assert approve_conn.status == 200

    sig = sign_link_poll(link_id, keys.pkce_verifier, keys.signing_priv)

    poll_conn =
      json_request(:post, "/api/v1/cloak/device-link/poll", %{
        "linkId" => link_id,
        "pkceVerifier" => keys.pkce_verifier,
        "deviceSignatureB64Url" => sig
      })

    assert poll_conn.status == 200
    %{"deviceId" => device_id, "deviceSessionToken" => token} = Jason.decode!(poll_conn.resp_body)
    {device_id, token}
  end

  defp seed_cloud_runtime!(account, sprite_name, provider_status) do
    human = Human.for_account(account)
    slug = "regent-#{System.unique_integer([:positive])}"

    {:ok, regent} =
      Regents.Account.Formation.form_regent(slug, "Test Regent", %{}, actor: human)

    runtime_id = Ash.UUID.generate()
    now = DateTime.utc_now()

    Repo.query!(
      """
      INSERT INTO regents_app.cloud_runtimes
        (id, provider_sprite_id, sprite_name, url, provider_status, observed_at, human_account_id, regent_id, inserted_at, updated_at)
      VALUES
        ($1, $2, $3, $4, $5, $6, $7, $8, $9, $9)
      """,
      [
        Ecto.UUID.dump!(runtime_id),
        "spr_" <> sprite_name,
        sprite_name,
        "https://#{sprite_name}.sprites.dev",
        provider_status,
        now,
        account.id,
        Ecto.UUID.dump!(regent.id),
        now
      ]
    )

    runtime_id
  end

  defp json_request(method, path, body, opts \\ []) do
    conn =
      case body do
        nil ->
          conn(method, path)

        map ->
          conn(method, path, Jason.encode!(map))
          |> put_req_header("content-type", "application/json")
      end

    conn =
      conn
      |> put_req_header("accept", "application/json")
      |> maybe_attach_auth(opts)

    RegentsWeb.Endpoint.call(conn, RegentsWeb.Endpoint.init([]))
  end

  defp maybe_attach_auth(conn, opts) do
    cond do
      privy = Keyword.get(opts, :privy) ->
        {jwk, app_id, account} = privy
        {access, identity} = build_privy_pair(jwk, app_id, account)

        conn
        |> put_req_header("authorization", "Bearer " <> access)
        |> put_req_header("privy-id-token", identity)
        |> put_req_header("x-privy-user-id", account.privy_user_id)

      bearer = Keyword.get(opts, :bearer) ->
        put_req_header(conn, "authorization", "Bearer " <> bearer)

      true ->
        conn
    end
  end

  defp build_privy_pair(jwk, app_id, account) do
    now = System.system_time(:second)
    sid = "sid_#{System.unique_integer([:positive])}"

    access =
      sign_jwt(jwk, %{
        "iss" => "privy.io",
        "aud" => app_id,
        "sub" => account.privy_user_id,
        "sid" => sid,
        "iat" => now - 10,
        "exp" => now + 3_600
      })

    identity =
      sign_jwt(jwk, %{
        "iss" => "privy.io",
        "aud" => app_id,
        "sub" => account.privy_user_id,
        "sid" => sid,
        "iat" => now - 10,
        "exp" => now + 3_600,
        "linked_accounts" =>
          Jason.encode!([
            %{
              "type" => "wallet",
              "address" => account.wallet_address,
              "chain_type" => "ethereum",
              "lv" => now - 20
            }
          ])
      })

    {access, identity}
  end

  defp sign_jwt(jwk, claims) do
    {_, compact} = jwk |> JOSE.JWT.sign(%{"alg" => "ES256"}, claims) |> JOSE.JWS.compact()
    compact
  end

  defp generate_device_keys do
    {signing_pub, signing_priv} = :crypto.generate_key(:eddsa, :ed25519)
    box_pub = :crypto.strong_rand_bytes(32)
    pkce_verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    pkce_challenge = Base.url_encode64(:crypto.hash(:sha256, pkce_verifier), padding: false)

    %{
      signing_pub_b64: Base.url_encode64(signing_pub, padding: false),
      signing_priv: signing_priv,
      box_pub_b64: Base.url_encode64(box_pub, padding: false),
      pkce_verifier: pkce_verifier,
      pkce_challenge: pkce_challenge
    }
  end

  defp sign_link_poll(link_id, pkce_verifier, signing_priv) do
    msg = "cloak-regents-link-v1:" <> link_id <> ":" <> pkce_verifier
    sig = :crypto.sign(:eddsa, :none, msg, [signing_priv, :ed25519])
    Base.url_encode64(sig, padding: false)
  end
end
