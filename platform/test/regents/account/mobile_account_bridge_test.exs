defmodule Regents.Account.MobileAccountBridgeTest do
  use ExUnit.Case, async: false

  alias Regents.Account.{Accounts, Agents}
  alias Regents.Account.Accounts.{MobileAccountBridge, MobileQrChallenge}
  alias Regents.Account.Actors.{Admin, Agent, ConnectedApp, Human, System}

  @alice %Human{
    human_account_id: 101,
    wallet_addresses: ["0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db"]
  }
  @bob %Human{
    human_account_id: 202,
    wallet_addresses: ["0x1111111111111111111111111111111111111111"]
  }
  @agent %Agent{
    wallet_address: "0x9fa152b0eadbfe9a7c5c0a8e1d11784f22669a3e",
    audience: "regents",
    verification_method: :eoa_recovery,
    chain_id: 8453
  }
  @connected_app %ConnectedApp{principal: %{subject: "app-1"}}
  @admin %Admin{privy_user_id: "did:privy:admin"}
  @system %System{}

  describe "fail-closed Ash policies" do
    test "MobileAccountBridge authorizes only Human actors" do
      assert Accounts.can_read_mobile_account_summary?(@alice, nil)

      for forbidden_actor <- [nil, @agent, @connected_app, @admin, @system] do
        refute Accounts.can_read_mobile_account_summary?(forbidden_actor, nil)
      end
    end

    test "PairedPersonWallet read_for_human_account authorizes only System actor" do
      assert Agents.can_paired_wallets_for_account?(@system, 101)

      for forbidden_actor <- [nil, @alice, @agent, @connected_app, @admin] do
        refute Agents.can_paired_wallets_for_account?(forbidden_actor, 101)
      end
    end

    test "MobileQrChallenge issue authorizes only Human actors" do
      assert Accounts.can_issue_mobile_qr_challenge?(@alice, :regents_web, "https://regents.sh")

      for forbidden_actor <- [nil, @agent, @connected_app, @admin, @system] do
        refute Accounts.can_issue_mobile_qr_challenge?(
                 forbidden_actor,
                 :regents_web,
                 "https://regents.sh"
               )
      end
    end
  end

  describe "MobileAccountBridge.build_summary/3" do
    test "builds unified summary with handle precedence, Keyfleet Key badge, and deduplicated wallets" do
      account = %{
        id: 101,
        privy_user_id: "did:privy:alice",
        display_name: "Alice Regent",
        ens_name: "alice.regents.eth",
        wallet_address: "0x4B0897b0513fdC7C541B6d9D7E929C4e5364D2dB",
        wallet_addresses: [
          "0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db",
          "0x2222222222222222222222222222222222222222"
        ]
      }

      paired_wallets = [
        %{
          agent_wallet: "0x9fa152B0EAdbFe9A7c5C0a8e1D11784f22669a3e",
          wallet: "0x4b0897b0513fdc7c541b6d9d7e929c4e5364d2db",
          human_account_id: 101
        },
        %{
          agent_wallet: "0x9fa152B0EAdbFe9A7c5C0a8e1D11784f22669a3e",
          wallet: "0x3333333333333333333333333333333333333333",
          human_account_id: 101
        }
      ]

      keyfleet_key = %{
        id: "genesis:42",
        label: "Genesis #42",
        verified: true,
        fingerprint: "KF-42"
      }

      summary = MobileAccountBridge.build_summary(account, paired_wallets, keyfleet_key)

      assert summary.handle == "@alice.regents.eth"
      assert summary.displayName == "Alice Regent"
      assert summary.privyUserId == "did:privy:alice"
      assert summary.keyfleetKey == keyfleet_key
      assert summary.primarySmartAccount == "0x4B0897b0513fdC7C541B6d9D7E929C4e5364D2dB"
      assert summary.source == "regents_bridge"

      # Primary + 1 extra account wallet + 1 extra paired wallet + 1 agent wallet = 4 unique addresses
      assert length(summary.linkedWallets) == 4
      assert Enum.at(summary.linkedWallets, 0).isPrimary == true
      assert Enum.at(summary.linkedWallets, 0).kind == "smart_account"
      assert Enum.any?(summary.linkedWallets, &(&1.kind == "agent"))
      assert length(summary.pairedAgentWallets) == 2
    end

    test "falls back to display_name slug then deterministic @regent-<id> handle" do
      with_display =
        MobileAccountBridge.build_summary(
          %{id: 7, privy_user_id: "did:privy:7", display_name: "Sean Labs"},
          []
        )

      assert with_display.handle == "@sean-labs"
      assert with_display.keyfleetKey == nil

      with_id_only =
        MobileAccountBridge.build_summary(
          %{id: 7, privy_user_id: "did:privy:7"},
          []
        )

      assert with_id_only.handle == "@regent-7"
    end
  end

  describe "MobileQrChallenge lifecycle" do
    test "enforces owner binding, biometric gate, single-use, and expiry" do
      {:ok, challenge} =
        Accounts.issue_mobile_qr_challenge(
          :regents_web,
          "https://regents.sh",
          %{device_name: "Safari Mac", location_hint: "New York", ttl_seconds: 120},
          actor: @alice
        )

      assert String.starts_with?(challenge.challenge_id, "qr_")
      assert challenge.status == :pending
      assert challenge.human_account_id == @alice.human_account_id

      # Owner can read it; another human gets nil (filtered by Ash policy)
      assert {:ok, %MobileQrChallenge{challenge_id: cid}} =
               Accounts.get_mobile_qr_challenge(challenge.challenge_id, actor: @alice)

      assert cid == challenge.challenge_id
      assert {:ok, nil} = Accounts.get_mobile_qr_challenge(challenge.challenge_id, actor: @bob)

      # Non-owner cannot confirm (Ash policy forbids)
      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.confirm_mobile_qr_challenge(challenge, :approve, true, actor: @bob)

      # Agent actor cannot confirm (Ash policy forbids)
      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.confirm_mobile_qr_challenge(challenge, :approve, true, actor: @agent)

      # Approve without biometric verification fails closed
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.confirm_mobile_qr_challenge(challenge, :approve, false, actor: @alice)

      # Approve with biometric verification succeeds
      assert {:ok, approved} =
               Accounts.confirm_mobile_qr_challenge(
                 challenge,
                 :approve,
                 true,
                 %{device_name: "Sean Mac Studio"},
                 actor: @alice
               )

      assert approved.status == :approved
      assert approved.biometric_verified == true
      assert approved.device_name == "Sean Mac Studio"
      assert %DateTime{} = approved.approved_at

      # Single-use: replaying confirm fails
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.confirm_mobile_qr_challenge(approved, :approve, true, actor: @alice)
    end

    test "rejects invalid origin URLs and reports expired challenges cleanly" do
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.issue_mobile_qr_challenge(:cloak_mac, "javascript:alert(1)", actor: @alice)

      {:ok, challenge} =
        Accounts.issue_mobile_qr_challenge(:cloak_mac, "https://cloak.local", actor: @alice)

      future = DateTime.add(challenge.expires_at, 5, :second)
      presented = MobileQrChallenge.present(challenge, future)
      assert presented.status == "expired"

      # Deny succeeds without biometric verification
      assert {:ok, denied} =
               Accounts.confirm_mobile_qr_challenge(challenge, :deny, false, actor: @alice)

      assert denied.status == :denied
      assert denied.approved_at == nil
    end
  end
end
