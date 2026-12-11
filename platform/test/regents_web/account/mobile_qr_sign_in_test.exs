defmodule RegentsWeb.Account.MobileQrSignInTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.MobileQrChallenge
  alias Regents.Account.Actors.{Agent, Human, System}
  alias RegentsWeb.Account.{AccountLive, MobileQrController}

  @alice %Human{
    human_account_id: 301,
    wallet_addresses: ["0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db"]
  }
  @bob %Human{
    human_account_id: 402,
    wallet_addresses: ["0x1111111111111111111111111111111111111111"]
  }
  @agent %Agent{
    wallet_address: "0x9fa152b0eadbfe9a7c5c0a8e1d11784f22669a3e",
    audience: "regents",
    verification_method: :eoa_recovery,
    chain_id: 8453
  }
  @system %System{}

  describe "MobileQrChallenge web sign-in lifecycle" do
    test "enforces System-only issuance/claim, biometric approval, owner lock after decision, and single-use claim" do
      claim_token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
      claim_digest = :crypto.hash(:sha256, claim_token)

      # Only System actor may issue a web login challenge
      assert Accounts.can_issue_web_mobile_qr_challenge?(
               @system,
               "https://regents.sh",
               claim_digest
             )

      for forbidden <- [nil, @alice, @agent] do
        refute Accounts.can_issue_web_mobile_qr_challenge?(
                 forbidden,
                 "https://regents.sh",
                 claim_digest
               )
      end

      {:ok, challenge} =
        Accounts.issue_web_mobile_qr_challenge(
          "https://regents.sh",
          claim_digest,
          %{device_name: "Chrome on macOS", ttl_seconds: 180},
          actor: @system
        )

      assert challenge.mode == :web_sign_in
      assert challenge.human_account_id == nil
      assert challenge.status == :pending

      # Pending web sign-in challenge can be fetched by an authenticated mobile Human
      assert {:ok, %MobileQrChallenge{challenge_id: cid}} =
               Accounts.get_mobile_qr_challenge(challenge.challenge_id, actor: @alice)

      assert cid == challenge.challenge_id

      # Cannot claim before approval
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.claim_mobile_qr_challenge(challenge, actor: @system)

      # Biometric verification is still mandatory
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.confirm_mobile_qr_challenge(challenge, :approve, false, actor: @alice)

      # Alice approves with biometrics
      assert {:ok, approved} =
               Accounts.confirm_mobile_qr_challenge(
                 challenge,
                 :approve,
                 true,
                 %{device_name: "Sean iPhone"},
                 actor: @alice
               )

      assert approved.status == :approved
      assert approved.approved_human_account_id == @alice.human_account_id
      assert approved.human_account_id == @alice.human_account_id

      # Once approved by Alice, Bob can no longer see or touch it
      assert {:ok, nil} = Accounts.get_mobile_qr_challenge(approved.challenge_id, actor: @bob)

      # System claims single-use; replay fails
      assert {:ok, claimed} = Accounts.claim_mobile_qr_challenge(approved, actor: @system)
      assert %DateTime{} = claimed.claimed_at

      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.claim_mobile_qr_challenge(claimed, actor: @system)
    end
  end

  describe "MobileQrController endpoints" do
    test "issues a canonical /qr-auth URL, guards polling with claim header, and completes device_link" do
      create_conn =
        conn(:post, "/auth/mobile-qr/challenges")
        |> put_req_header("accept", "application/json")
        |> put_req_header("user-agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X) Chrome/131.0")
        |> assign(:current_human_account, %{id: @alice.human_account_id})
        |> MobileQrController.call(MobileQrController.init(:create))

      assert create_conn.status == 201
      body = Jason.decode!(create_conn.resp_body)

      challenge_id = body["challenge"]["challengeId"]
      claim_token = body["claimToken"]
      qr_url = body["qrUrl"]

      assert String.starts_with?(challenge_id, "qr_")
      assert body["mode"] == "device_link"
      assert is_binary(claim_token) and byte_size(claim_token) >= 32
      assert qr_url =~ "/qr-auth?"
      assert qr_url =~ "challengeId=#{challenge_id}"
      assert qr_url =~ "target=regents_web"
      refute qr_url =~ claim_token

      # Missing or wrong claim token returns 404 (no enumeration)
      unauth_poll =
        %{
          conn(:get, "/auth/mobile-qr/challenges/#{challenge_id}")
          | params: %{"challenge_id" => challenge_id}
        }
        |> put_req_header("accept", "application/json")
        |> MobileQrController.call(MobileQrController.init(:show))

      assert unauth_poll.status == 404

      wrong_poll =
        %{
          conn(:get, "/auth/mobile-qr/challenges/#{challenge_id}")
          | params: %{"challenge_id" => challenge_id}
        }
        |> put_req_header("accept", "application/json")
        |> put_req_header("x-mobile-qr-claim", "wrong-secret")
        |> MobileQrController.call(MobileQrController.init(:show))

      assert wrong_poll.status == 404

      # Valid claim token polls pending challenge
      ok_poll =
        %{
          conn(:get, "/auth/mobile-qr/challenges/#{challenge_id}")
          | params: %{"challenge_id" => challenge_id}
        }
        |> put_req_header("accept", "application/json")
        |> put_req_header("x-mobile-qr-claim", claim_token)
        |> MobileQrController.call(MobileQrController.init(:show))

      assert ok_poll.status == 200
      assert %{"challenge" => %{"status" => "pending"}} = Jason.decode!(ok_poll.resp_body)

      # Approve as Alice
      {:ok, stored} = Accounts.get_mobile_qr_challenge(challenge_id, actor: @alice)

      {:ok, _approved} =
        Accounts.confirm_mobile_qr_challenge(stored, :approve, true, actor: @alice)

      # Complete succeeds once for Alice and rejects replay
      complete_conn =
        %{
          conn(:post, "/auth/mobile-qr/complete")
          | params: %{"challengeId" => challenge_id, "claimToken" => claim_token}
        }
        |> put_req_header("accept", "application/json")
        |> assign(:current_human_account, %{id: @alice.human_account_id})
        |> MobileQrController.call(MobileQrController.init(:complete))

      assert complete_conn.status == 200
      assert %{"ok" => true, "linked" => true} = Jason.decode!(complete_conn.resp_body)

      replay_conn =
        %{
          conn(:post, "/auth/mobile-qr/complete")
          | params: %{"challengeId" => challenge_id, "claimToken" => claim_token}
        }
        |> put_req_header("accept", "application/json")
        |> assign(:current_human_account, %{id: @alice.human_account_id})
        |> MobileQrController.call(MobileQrController.init(:complete))

      assert replay_conn.status == 409
    end

    test "router exposes /qr-auth, /auth/mobile-qr/*, and /api/v1/mobile/qr-auth/approve" do
      routes = RegentsWeb.Router.__routes__()

      for {verb, path} <- [
            {:get, "/qr-auth"},
            {:post, "/cookie-consent"},
            {:post, "/auth/mobile-qr/challenges"},
            {:get, "/auth/mobile-qr/challenges/:challenge_id"},
            {:post, "/auth/mobile-qr/complete"},
            {:post, "/api/v1/mobile/qr-auth/approve"}
          ] do
        assert Enum.any?(routes, &(&1.verb == verb and &1.path == path)),
               "expected route #{verb} #{path}"
      end
    end
  end

  describe "AccountLive.profile Mobile QR UI" do
    test "renders Sign in with Mobile QR CTA and panel when signed out" do
      html =
        render_component(&AccountLive.profile/1, %{
          account: nil,
          signed_out_reason: :signed_out,
          account_control: %AccountControl{kind: :sign_in, label: "Sign in", profile_path: nil}
        })

      assert html =~ "Sign in with Mobile QR"
      assert html =~ ~s(id="account-mobile-qr")
      assert html =~ ~s(phx-hook="MobileQrSignIn")
      assert html =~ "Show Sign-In QR"
    end

    test "renders Mobile QR shortcut and panel when signed in" do
      html =
        render_component(&AccountLive.profile/1, %{
          account: %{
            id: 1,
            display_name: "Sean",
            wallet_addresses: ["0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db"]
          },
          signed_out_reason: :signed_out,
          account_control: %AccountControl{
            kind: :signed_in,
            label: "Sean",
            profile_path: "/account",
            wallet: "0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db",
            ens_name: nil,
            avatar_src: nil
          }
        })

      assert html =~ ~s(id="account-hero")
      assert html =~ "Mobile QR"
      assert html =~ ~s(id="account-mobile-qr")
      assert html =~ "Sign in with Mobile QR"
      assert html =~ "Show Sign-In QR"
    end
  end
end
