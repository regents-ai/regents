defmodule RegentsWeb.Cloak.TrioApiTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Cloak
  alias Regents.Cloak.{DeviceLinkChallenge, InboxItem, MachinePass, TrioWorkflows}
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

        assert [_ | _] = summary_wallets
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

        # 9. Bearer-only Privy access token (without Privy-Id-Token, used by iOS/Android apps)
        #    also resolves /api/v1/mobile/account with pairedDevices intact.
        {bearer_access, _identity} = build_privy_pair(jwk, app_id, alice)

        mobile_bearer_conn =
          json_request(:get, "/api/v1/mobile/account", nil, bearer: bearer_access)

        assert mobile_bearer_conn.status == 200

        assert %{
                 "account" => %{
                   "privyUserId" => ^mobile_did,
                   "pairedDevices" => [%{"id" => ^device_id, "deviceId" => ^device_id}]
                 }
               } = Jason.decode!(mobile_bearer_conn.resp_body)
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

  describe "R29 inbox effective-expiry filtering and pagination" do
    test "filters pending and expired items by effective expiry before sorting and pagination",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        human = Human.for_account(alice)
        {device_id, device_token} = link_desktop_for_account(alice, jwk, app_id)

        now = DateTime.utc_now()
        future_iso = now |> DateTime.add(3_600, :second) |> DateTime.to_iso8601()
        past_iso = now |> DateTime.add(-120, :second) |> DateTime.to_iso8601()

        # 1. Record two actionable pending items first (older timestamps than expired items below)
        pending_no_expiry_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "cloak_approval",
            "approvalKind" => "wallet_transfer",
            "externalId" => "r29-pending-no-expiry",
            "machineId" => device_id,
            "title" => "Pending without expiry",
            "summary" => "Never expires."
          })

        pending_future_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "cloak_approval",
            "approvalKind" => "wallet_transfer",
            "externalId" => "r29-pending-future",
            "machineId" => device_id,
            "title" => "Pending future expiry",
            "summary" => "Expires in 1 hour.",
            "expiresAt" => future_iso
          })

        # 2. Record decided items (approved with past expires_at, rejected, acknowledged)
        approved_past_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "cloak_approval",
            "approvalKind" => "wallet_transfer",
            "externalId" => "r29-approved-past-expiry",
            "machineId" => device_id,
            "title" => "Approved before expiry",
            "summary" => "Decided before expiration.",
            "expiresAt" => future_iso
          })

        assert json_request(
                 :post,
                 "/api/v1/cloak/inbox/#{approved_past_id}/ack",
                 %{"status" => "approved"},
                 privy: {jwk, app_id, alice}
               ).status == 200

        Repo.query!(
          "UPDATE regents_app.cloak_inbox_items SET expires_at = $1 WHERE id = $2",
          [DateTime.add(now, -60, :second), Ecto.UUID.dump!(approved_past_id)]
        )

        rejected_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "cloak_approval",
            "approvalKind" => "wallet_transfer",
            "externalId" => "r29-rejected",
            "machineId" => device_id,
            "title" => "Rejected item",
            "summary" => "Explicitly rejected."
          })

        assert json_request(
                 :post,
                 "/api/v1/cloak/inbox/#{rejected_id}/ack",
                 %{"status" => "rejected"},
                 privy: {jwk, app_id, alice}
               ).status == 200

        acknowledged_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "keyfleet_routine",
            "externalId" => "r29-acknowledged",
            "machineId" => device_id,
            "title" => "Acknowledged routine",
            "summary" => "Explicitly acknowledged."
          })

        assert json_request(
                 :post,
                 "/api/v1/cloak/inbox/#{acknowledged_id}/ack",
                 %{"status" => "acknowledged"},
                 privy: {jwk, app_id, alice}
               ).status == 200

        # 3. Record 3 naturally-expired items (stored status="pending", expires_at in the past)
        #    and 1 explicitly-stored status="expired" item AFTER the actionable pending items
        #    so they sort newer and would crowd out actionable pending items under limit=1/2.
        expired_pending_ids =
          for idx <- 1..3 do
            record_inbox_via_api!(device_token, %{
              "kind" => "cloak_approval",
              "approvalKind" => "spend_cap_override",
              "externalId" => "r29-expired-pending-#{idx}",
              "machineId" => device_id,
              "title" => "Expired pending #{idx}",
              "summary" => "Naturally expired pending item #{idx}.",
              "expiresAt" => past_iso
            })
          end

        explicit_expired_id =
          record_inbox_via_api!(device_token, %{
            "kind" => "cloak_approval",
            "approvalKind" => "spend_cap_override",
            "externalId" => "r29-explicit-expired",
            "machineId" => device_id,
            "title" => "Explicit expired status",
            "summary" => "Stored with status expired."
          })

        Repo.query!(
          "UPDATE regents_app.cloak_inbox_items SET status = 'expired' WHERE id = $1",
          [Ecto.UUID.dump!(explicit_expired_id)]
        )

        # Spread inserted_at deterministically so ORDER BY inserted_at DESC is strict
        ordered_ids =
          [
            pending_no_expiry_id,
            pending_future_id,
            approved_past_id,
            rejected_id,
            acknowledged_id
          ] ++ expired_pending_ids ++ [explicit_expired_id]

        ordered_ids
        |> Enum.with_index(1)
        |> Enum.each(fn {id, idx} ->
          ts = DateTime.add(now, idx - 20, :second)

          Repo.query!(
            "UPDATE regents_app.cloak_inbox_items SET inserted_at = $1 WHERE id = $2",
            [ts, Ecto.UUID.dump!(id)]
          )
        end)

        # status=pending&limit=1 returns the newest actionable pending item (not crowded out by newer expired rows)
        pending_page_1 =
          json_request(:get, "/api/v1/cloak/inbox?status=pending&limit=1", nil,
            privy: {jwk, app_id, alice}
          )

        assert pending_page_1.status == 200

        assert %{"items" => [%{"id" => ^pending_future_id, "status" => "pending"}]} =
                 Jason.decode!(pending_page_1.resp_body)

        # status=pending&limit=2 returns strictly the 2 actionable pending items, none labeled expired
        pending_page_2 =
          json_request(:get, "/api/v1/cloak/inbox?status=pending&limit=2", nil,
            privy: {jwk, app_id, alice}
          )

        assert pending_page_2.status == 200
        %{"items" => pending_items} = Jason.decode!(pending_page_2.resp_body)
        assert Enum.map(pending_items, & &1["id"]) == [pending_future_id, pending_no_expiry_id]
        assert Enum.all?(pending_items, &(&1["status"] == "pending"))

        # status=expired includes both naturally-expired pending rows and explicit expired rows
        expired_all =
          json_request(:get, "/api/v1/cloak/inbox?status=expired&limit=50", nil,
            privy: {jwk, app_id, alice}
          )

        assert expired_all.status == 200
        %{"items" => expired_items} = Jason.decode!(expired_all.resp_body)

        expected_expired_order = [explicit_expired_id | Enum.reverse(expired_pending_ids)]
        assert Enum.map(expired_items, & &1["id"]) == expected_expired_order
        assert Enum.all?(expired_items, &(&1["status"] == "expired"))

        # status=expired&limit=2 paginates strictly within expired items
        expired_page =
          json_request(:get, "/api/v1/cloak/inbox?status=expired&limit=2", nil,
            privy: {jwk, app_id, alice}
          )

        assert expired_page.status == 200
        %{"items" => expired_page_items} = Jason.decode!(expired_page.resp_body)
        assert Enum.map(expired_page_items, & &1["id"]) == Enum.take(expected_expired_order, 2)
        assert Enum.all?(expired_page_items, &(&1["status"] == "expired"))

        # Decided statuses remain exact and unaffected by past expires_at
        for {filter, expected_id} <- [
              {"approved", approved_past_id},
              {"rejected", rejected_id},
              {"acknowledged", acknowledged_id}
            ] do
          conn =
            json_request(:get, "/api/v1/cloak/inbox?status=#{filter}", nil,
              privy: {jwk, app_id, alice}
            )

          assert conn.status == 200

          assert %{"items" => [%{"id" => ^expected_id, "status" => ^filter}]} =
                   Jason.decode!(conn.resp_body)
        end

        # Unfiltered inbox returns all items with consistent effective statuses
        all_conn =
          json_request(:get, "/api/v1/cloak/inbox?limit=50", nil, privy: {jwk, app_id, alice})

        assert all_conn.status == 200
        %{"items" => all_items} = Jason.decode!(all_conn.resp_body)
        status_by_id = Map.new(all_items, &{&1["id"], &1["status"]})

        assert status_by_id[pending_no_expiry_id] == "pending"
        assert status_by_id[pending_future_id] == "pending"
        assert status_by_id[approved_past_id] == "approved"
        assert status_by_id[rejected_id] == "rejected"
        assert status_by_id[acknowledged_id] == "acknowledged"
        assert status_by_id[explicit_expired_id] == "expired"
        assert Enum.all?(expired_pending_ids, &(status_by_id[&1] == "expired"))

        # Exact boundary check: expires_at == as_of is treated as expired in both query and present/2
        {:ok, boundary_item} = Cloak.get_inbox_item_by_id(pending_future_id, actor: human)
        boundary_time = boundary_item.expires_at

        {:ok, pending_at_boundary} =
          Cloak.list_inbox_items_for_human("pending", 50, %{as_of: boundary_time}, actor: human)

        {:ok, expired_at_boundary} =
          Cloak.list_inbox_items_for_human("expired", 50, %{as_of: boundary_time}, actor: human)

        refute Enum.any?(pending_at_boundary, &(&1.id == pending_future_id))
        assert Enum.any?(expired_at_boundary, &(&1.id == pending_future_id))
        assert InboxItem.present(boundary_item, boundary_time).status == "expired"
      end)
    end
  end

  describe "R30 device-link session handoff resilience" do
    test "returns 200 with valid deviceSessionToken when post-activation linked-devices summary read fails",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        {link_id, keys, device_id} = start_and_approve_device_link!(alice, jwk, app_id)
        sig = sign_link_poll(link_id, keys.pkce_verifier, keys.signing_priv)

        prev_devices_loader = Application.get_env(:regents, :cloak_linked_devices_loader)

        Application.put_env(:regents, :cloak_linked_devices_loader, fn _human ->
          {:error, :simulated_post_activation_read_failure}
        end)

        {poll_conn, log_output} =
          try do
            with_log(fn ->
              json_request(:post, "/api/v1/cloak/device-link/poll", %{
                "linkId" => link_id,
                "pkceVerifier" => keys.pkce_verifier,
                "deviceSignatureB64Url" => sig
              })
            end)
          after
            restore_env(:cloak_linked_devices_loader, prev_devices_loader)
          end

        assert poll_conn.status == 200

        %{
          "status" => "approved",
          "deviceId" => ^device_id,
          "deviceSessionToken" => device_token,
          "sessionExpiresAtUnix" => session_expires_at,
          "account" => %{
            "privyUserId" => alice_did,
            "linkedDevices" => [%{"deviceId" => ^device_id}]
          }
        } = Jason.decode!(poll_conn.resp_body)

        assert alice_did == alice.privy_user_id
        assert is_binary(device_token) and byte_size(device_token) >= 40
        assert is_integer(session_expires_at)
        assert log_output =~ "linked-devices summary read failed"
        refute log_output =~ device_token

        # The delivered token immediately authenticates subsequent requests
        summary_conn =
          json_request(:get, "/api/v1/cloak/account/summary", nil, bearer: device_token)

        assert summary_conn.status == 200
        assert %{"privyUserId" => ^alice_did} = Jason.decode!(summary_conn.resp_body)

        # Replay poll still sees consumed without issuing a second token
        replay_conn =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => sig
          })

        assert replay_conn.status == 200
        assert %{"status" => "consumed"} = decoded_replay = Jason.decode!(replay_conn.resp_body)
        refute Map.has_key?(decoded_replay, "deviceSessionToken")
      end)
    end

    test "leaves challenge unconsumed on pre-activation owner-account failure so retry succeeds, and degrades nonfatally on post-activation owner read failure",
         %{jwk: jwk, app_id: app_id} do
      GoldenPathDB.in_rollback(fn ->
        alice = GoldenPathDB.seed_human_account()
        {link_id, keys, device_id} = start_and_approve_device_link!(alice, jwk, app_id)
        sig = sign_link_poll(link_id, keys.pkce_verifier, keys.signing_priv)

        # 1. Pre-activation account-read failure returns 503 WITHOUT consuming the challenge
        prev_owner_loader = Application.get_env(:regents, :cloak_owner_account_loader)

        Application.put_env(:regents, :cloak_owner_account_loader, fn _account_id ->
          {:error, :simulated_pre_consume_account_outage}
        end)

        failed_poll =
          try do
            json_request(:post, "/api/v1/cloak/device-link/poll", %{
              "linkId" => link_id,
              "pkceVerifier" => keys.pkce_verifier,
              "deviceSignatureB64Url" => sig
            })
          after
            restore_env(:cloak_owner_account_loader, prev_owner_loader)
          end

        assert failed_poll.status == 503
        assert %{"error" => "account_unavailable"} = Jason.decode!(failed_poll.resp_body)

        # Challenge is still approved (not consumed), so retry succeeds and delivers the token
        {:ok, %DeviceLinkChallenge{status: "approved"}} =
          Cloak.get_device_link_by_link_id(link_id, actor: @sys)

        retry_poll =
          json_request(:post, "/api/v1/cloak/device-link/poll", %{
            "linkId" => link_id,
            "pkceVerifier" => keys.pkce_verifier,
            "deviceSignatureB64Url" => sig
          })

        assert retry_poll.status == 200

        %{
          "status" => "approved",
          "deviceId" => ^device_id,
          "deviceSessionToken" => retry_token
        } = Jason.decode!(retry_poll.resp_body)

        assert json_request(:get, "/api/v1/cloak/account/summary", nil, bearer: retry_token).status ==
                 200

        # 2. If owner account read fails AFTER activation commits, handoff still succeeds with minimal summary
        {link_id_2, _keys_2, device_id_2} = start_and_approve_device_link!(alice, jwk, app_id)

        {:ok, %DeviceLinkChallenge{} = challenge_2} =
          Cloak.get_device_link_by_link_id(link_id_2, actor: @sys)

        # Clear in-memory approved_by_human_account_id so owner lookup happens post-activation
        unpreloaded_challenge = %{challenge_2 | approved_by_human_account_id: nil}

        {result, log_output} =
          with_log(fn ->
            TrioWorkflows.consume_device_link(unpreloaded_challenge,
              owner_account_loader: fn _id ->
                {:error, :simulated_post_activation_account_error}
              end
            )
          end)

        assert {:ok,
                %{
                  device: %{device_id: ^device_id_2},
                  device_session_token: fallback_token,
                  account_summary: %{
                    privyUserId: fallback_did,
                    handle: fallback_handle,
                    displayName: nil,
                    linkedDevices: [%{deviceId: ^device_id_2}]
                  }
                }} = result

        assert fallback_did == alice.privy_user_id
        assert fallback_handle == "@regent-#{alice.id}"
        assert log_output =~ "account summary read failed"
        refute log_output =~ fallback_token

        assert json_request(:get, "/api/v1/cloak/account/summary", nil, bearer: fallback_token).status ==
                 200
      end)
    end
  end

  defp record_inbox_via_api!(device_token, payload) do
    conn = json_request(:post, "/api/v1/cloak/inbox", payload, bearer: device_token)
    assert conn.status == 201
    %{"item" => %{"id" => id}} = Jason.decode!(conn.resp_body)
    id
  end

  defp start_and_approve_device_link!(account, jwk, app_id) do
    keys = generate_device_keys()

    start_conn =
      json_request(:post, "/api/v1/cloak/device-link/start", %{
        "deviceLabel" => "Resilient Mac",
        "platform" => "macos",
        "cloakVersion" => "0.9.5",
        "deviceSigningPubKeyB64Url" => keys.signing_pub_b64,
        "deviceBoxPubKeyB64Url" => keys.box_pub_b64,
        "pkceChallengeS256" => keys.pkce_challenge
      })

    assert start_conn.status == 200
    %{"linkId" => link_id} = Jason.decode!(start_conn.resp_body)

    approve_conn =
      json_request(
        :post,
        "/api/v1/cloak/device-link/#{link_id}/decision",
        %{"decision" => "approve", "biometricVerified" => true},
        privy: {jwk, app_id, account}
      )

    assert approve_conn.status == 200
    %{"linkedDevice" => %{"deviceId" => device_id}} = Jason.decode!(approve_conn.resp_body)
    {link_id, keys, device_id}
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, value), do: Application.put_env(:regents, key, value)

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
