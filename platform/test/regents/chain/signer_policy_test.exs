defmodule Regents.Chain.SignerPolicyTest do
  use ExUnit.Case, async: true

  alias RegentPayments.USDC
  alias Regents.Chain.SignerPolicy
  alias Regents.Chain.SignerPolicy.ViolationError

  @escrow_contract "0x1111111111111111111111111111111111111111"
  @staking_contract "0x2222222222222222222222222222222222222222"
  @launchpad_contract "0x3333333333333333333333333333333333333333"
  @votes_contract "0x4444444444444444444444444444444444444444"
  @market_contract "0x5555555555555555555555555555555555555555"
  @attacker_contract "0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"

  describe "ABI selector verification" do
    test "every allowed selector matches ExKeccak.hash_256(signature)" do
      assert SignerPolicy.selector("credit(bytes32,address,uint96)") == "efca28f9"
      assert SignerPolicy.selector("release(bytes32,address)") == "1bbdcfd3"
      assert SignerPolicy.selector("refund(bytes32)") == "7249fbb6"
      assert SignerPolicy.selector("pushRevenue()") == "04edfd1f"
      assert SignerPolicy.selector("approve(address,uint256)") == "095ea7b3"
      assert SignerPolicy.selector("depositUSDC(uint256,bytes32,bytes32)") == "7dc6bb98"
      assert SignerPolicy.selector("migrate(address)") == "ce5494bb"
      assert SignerPolicy.selector("migrate(uint256)") == "454b0608"
      assert SignerPolicy.selector("present(uint256[])") == "7d10accd"
    end
  end

  describe ":patchbay_escrow" do
    test "allows all four PatchbayEscrow operator selectors on Base to configured contract" do
      for sig <- [
            "credit(bytes32,address,uint96)",
            "release(bytes32,address)",
            "refund(bytes32)",
            "pushRevenue()"
          ] do
        sel = Base.decode16!(SignerPolicy.selector(sig), case: :lower)

        assert :ok =
                 SignerPolicy.authorize!(:patchbay_escrow, %{
                   chain_id: 8453,
                   to: @escrow_contract,
                   data: sel <> <<0::256>>,
                   value: 0,
                   allowed_targets: [@escrow_contract]
                 })
      end
    end

    test "rejects arbitrary destination address" do
      sel = SignerPolicy.selector("release(bytes32,address)")

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @attacker_contract,
                 data: "0x" <> sel <> String.duplicate("00", 64),
                 value: 0,
                 allowed_targets: [@escrow_contract]
               })
    end

    test "rejects disallowed function selector (e.g. transferOwnership or ERC20 transfer)" do
      transfer_sel = SignerPolicy.selector("transfer(address,uint256)")

      assert_raise ViolationError, ~r/disallowed_selector/, fn ->
        SignerPolicy.authorize!(:patchbay_escrow, %{
          chain_id: 8453,
          to: @escrow_contract,
          data: "0x" <> transfer_sel <> String.duplicate("00", 64),
          value: 0,
          allowed_targets: [@escrow_contract]
        })
      end
    end

    test "rejects wrong chain_id and non-zero ETH value" do
      sel = "0x" <> SignerPolicy.selector("pushRevenue()")

      assert {:error, :disallowed_chain_id} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 1,
                 to: @escrow_contract,
                 data: sel,
                 value: 0,
                 allowed_targets: [@escrow_contract]
               })

      assert {:error, :value_exceeds_cap} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @escrow_contract,
                 data: sel,
                 value: 1,
                 allowed_targets: [@escrow_contract]
               })
    end

    test "rejects empty calldata (plain ETH transfer attempt)" do
      assert {:error, :invalid_calldata} =
               SignerPolicy.authorize(:patchbay_escrow, %{
                 chain_id: 8453,
                 to: @escrow_contract,
                 data: "0x",
                 value: 0,
                 allowed_targets: [@escrow_contract]
               })
    end
  end

  defp abi_approve(spender, amount) do
    "0x" <> hex = String.downcase(spender)
    spender_word = String.pad_leading(hex, 64, "0")
    amount_word = amount |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0")
    "0x" <> SignerPolicy.selector("approve(address,uint256)") <> spender_word <> amount_word
  end

  describe ":patchbay_fee_forward" do
    test "allows approve on Base USDC for exact staking spender and depositUSDC on staking contract, rejects swapped pairs" do
      base_usdc = String.downcase(USDC.asset())
      approve_data = abi_approve(@staking_contract, 1_000_000)
      deposit_data = "0x" <> SignerPolicy.selector("depositUSDC(uint256,bytes32,bytes32)") <> "00"

      assert :ok =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: approve_data,
                 value: 0,
                 staking_contract: @staking_contract
               })

      assert :ok =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: @staking_contract,
                 data: deposit_data,
                 value: 0,
                 staking_contract: @staking_contract
               })

      assert {:error, :disallowed_selector} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: @staking_contract,
                 data: approve_data,
                 value: 0,
                 staking_contract: @staking_contract
               })

      assert {:error, :disallowed_selector} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: deposit_data,
                 value: 0,
                 staking_contract: @staking_contract
               })
    end

    test "rejects USDC approve to an attacker spender or truncated/non-zero-padded approve calldata" do
      base_usdc = String.downcase(USDC.asset())

      assert {:error, :disallowed_spender} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: abi_approve(@attacker_contract, 1_000_000),
                 value: 0,
                 staking_contract: @staking_contract
               })

      assert {:error, :invalid_calldata} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: "0x" <> SignerPolicy.selector("approve(address,uint256)") <> "00",
                 value: 0,
                 staking_contract: @staking_contract
               })

      # Non-zero upper 12 bytes in ABI address slot must be rejected
      dirty_addr_word =
        "000000000000000000000001" <> String.trim_leading(String.downcase(@staking_contract), "0x")

      dirty_approve =
        "0x" <>
          SignerPolicy.selector("approve(address,uint256)") <>
          dirty_addr_word <> String.duplicate("00", 32)

      assert {:error, :invalid_calldata} =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: dirty_approve,
                 value: 0,
                 staking_contract: @staking_contract
               })

      # BuilderCode ERC-8021 suffix appended after the 68-byte approve calldata stays valid
      suffixed_approve = abi_approve(@staking_contract, 42) <> "deadbeef00048021"

      assert :ok =
               SignerPolicy.authorize(:patchbay_fee_forward, %{
                 chain_id: 8453,
                 to: base_usdc,
                 data: suffixed_approve,
                 value: 0,
                 staking_contract: @staking_contract
               })
    end
  end

  describe ":autolaunch_finisher" do
    test "allows migrate(address) and migrate(uint256) on Base and Robinhood Chain only" do
      for chain_id <- [8453, 4663],
          sig <- ["migrate(address)", "migrate(uint256)"] do
        assert :ok =
                 SignerPolicy.authorize(:autolaunch_finisher, %{
                   chain_id: chain_id,
                   to: @launchpad_contract,
                   data: "0x" <> SignerPolicy.selector(sig) <> String.duplicate("00", 32),
                   value: 0,
                   allowed_targets: [@launchpad_contract]
                 })
      end

      assert {:error, :disallowed_chain_id} =
               SignerPolicy.authorize(:autolaunch_finisher, %{
                 chain_id: 1,
                 to: @launchpad_contract,
                 data: "0x" <> SignerPolicy.selector("migrate(uint256)"),
                 value: 0,
                 allowed_targets: [@launchpad_contract]
               })

      assert {:error, :unconfigured_target} =
               SignerPolicy.authorize(:autolaunch_finisher, %{
                 chain_id: 8453,
                 to: @launchpad_contract,
                 data: "0x" <> SignerPolicy.selector("migrate(uint256)"),
                 value: 0
               })
    end
  end

  describe ":keyfleet_presence_timer" do
    test "allows only present(uint256[]) on fleet votes contract with 0 wei" do
      present_data =
        "0x" <> SignerPolicy.selector("present(uint256[])") <> String.duplicate("00", 32)

      assert :ok =
               SignerPolicy.authorize(:keyfleet_presence_timer, %{
                 chain_id: 8453,
                 to: @votes_contract,
                 data: present_data,
                 value: 0,
                 allowed_targets: [@votes_contract]
               })

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize(:keyfleet_presence_timer, %{
                 chain_id: 8453,
                 to: @attacker_contract,
                 data: present_data,
                 value: 0,
                 allowed_targets: [@votes_contract]
               })

      assert {:error, :disallowed_selector} =
               SignerPolicy.authorize(:keyfleet_presence_timer, %{
                 chain_id: 8453,
                 to: @votes_contract,
                 data: "0x" <> SignerPolicy.selector("claim(uint256[],address[])"),
                 value: 0,
                 allowed_targets: [@votes_contract]
               })
    end
  end

  describe "typed data and Ed25519 countersign guards" do
    test "authorizes valid EligibilityPermit typed data and rejects wrong verifyingContract" do
      valid_typed = %{
        "primaryType" => "EligibilityPermit",
        "domain" => %{
          "name" => "AgentOfferMarket",
          "version" => "1",
          "chainId" => 8453,
          "verifyingContract" => @market_contract
        }
      }

      assert :ok =
               SignerPolicy.authorize_typed_data!(:patchbay_offers_publisher, valid_typed,
                 chain_id: 8453,
                 verifying_contract: @market_contract
               )

      tampered = put_in(valid_typed, ["domain", "verifyingContract"], @attacker_contract)

      assert {:error, :disallowed_target} =
               SignerPolicy.authorize_typed_data(:patchbay_offers_publisher, tampered,
                 chain_id: 8453,
                 verifying_contract: @market_contract
               )
    end

    test "authorizes sha256 digest countersigns and rejects arbitrary payloads" do
      valid_digest = "sha256:" <> String.duplicate("a", 64)
      assert :ok = SignerPolicy.authorize_countersign!(:techtree_network, valid_digest)

      assert {:error, :invalid_digest} =
               SignerPolicy.authorize_countersign(:techtree_network, "arbitrary-transaction-blob")
    end
  end
end
