defmodule RegentsWeb.StakeRedeemOnchainPrepareTest do
  @moduledoc """
  Regression tests for R02: Stake and Redeem panels carry `data-onchain-prepare`
  so clicks made before the server review catches up with the form ask
  `prepare_and_send` for fresh steps, and a stale Approve press on Stake after
  the amount drops below allowance resolves to the current primary step.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentChain.Review
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Redeem.Steps, as: RedeemSteps
  alias Regents.Stake.Steps, as: StakeSteps
  alias RegentsWeb.Redeem.RedeemLive
  alias RegentsWeb.Stake.StakeActions

  @signer "0x1111111111111111111111111111111111112222"
  @one_regent 1_000_000_000_000_000_000

  defp account do
    %HumanAccount{
      id: 42,
      privy_user_id: "did:privy:stake-redeem-prepare-test",
      wallet_address: @signer,
      wallet_addresses: [@signer]
    }
  end

  defp staking_snapshot(allowance_tokens) do
    %{
      wallet_block_number: 1,
      wallet_block_hash: "0x" <> String.duplicate("0", 64),
      wallet_address: @signer,
      wallet_stake_balance: "500",
      wallet_stake_balance_raw: Integer.to_string(500 * @one_regent),
      wallet_token_balance: "2000",
      wallet_token_balance_raw: Integer.to_string(2000 * @one_regent),
      wallet_stake_allowance_raw: Integer.to_string(allowance_tokens * @one_regent),
      wallet_claimable_usdc: "0",
      wallet_claimable_usdc_raw: "0",
      wallet_usdc_balance: "0",
      wallet_usdc_balance_raw: "0",
      wallet_usdc_credited_raw: "0",
      wallet_usdc_claimed_raw: "0",
      wallet_usdc_residual_raw: "0",
      wallet_claimable_regent: "0",
      wallet_claimable_regent_raw: "0",
      wallet_funded_claimable_regent: "0",
      wallet_funded_claimable_regent_raw: "0",
      paused: false,
      read_at: DateTime.utc_now(),
      remaining_capacity_raw: Integer.to_string(10_000 * @one_regent),
      usdc_rewards_balance_raw: "0"
    }
  end

  defp base_socket do
    %Phoenix.LiveView.Socket{
      endpoint: RegentsWeb.Endpoint,
      assigns: %{__changed__: %{}, flash: %{}},
      private: %{live_temp: %{}, lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  defp mounted_stake_socket(allowance_tokens) do
    {:ok, socket} = StakeActions.mount(base_socket())

    {:ok, socket} =
      StakeActions.update(
        %{
          id: "stake-actions",
          lease: nil,
          account: account(),
          staking: staking_snapshot(allowance_tokens),
          status: :ready,
          wallet: @signer,
          notice: nil,
          reading: false
        },
        socket
      )

    {:noreply, socket} =
      StakeActions.handle_event("onchain_active_wallet", %{"address" => @signer}, socket)

    socket
  end

  defp mounted_redeem_socket do
    {:ok, socket} = RedeemLive.mount(base_socket())

    {:ok, socket} =
      RedeemLive.update(
        %{
          id: "redeem-page",
          lease: nil,
          account: account(),
          wallet: @signer,
          collection: "animata_i",
          token_id: "1",
          status: :ready,
          step: :ready,
          redemption: nil,
          overview: %{
            animata_i_redeemed: 0,
            animata_ii_redeemed: 0,
            total_redeemed: 0,
            total_supply: 1998
          },
          notice: nil,
          reading: false,
          owned: nil,
          owned_status: :idle,
          owned_collectibles: %{status: :idle, animata: [], regents_club: []},
          owned_collectibles_limit: 12
        },
        socket
      )

    {:noreply, socket} =
      RedeemLive.handle_event("onchain_active_wallet", %{"address" => @signer}, socket)

    socket
  end

  describe "optional stake funding" do
    test "uses exact approval and retains the local stake and allowance policy" do
      socket = mounted_stake_socket(0)
      form = %{"action" => "stake", "amount" => "3000", "for_other" => "false", "receiver" => ""}
      {:noreply, socket} = StakeActions.handle_event("change", form, socket)
      %{staking: snapshot, review: review} = socket.assigns
      funding = StakeSteps.funding_review(review, snapshot)
      assert funding.stake == Review.find(review, "stake")
      assert funding.signer == @signer
      assert funding.approval.data != Review.find(review, "approve").data

      approval =
        RegentChain.Call.encode("approve(address,uint256)", [
          Regents.Chain.Abi.staking_address(),
          3000 * @one_regent
        ])

      assert funding.approval ==
               Review.step("approve", Regents.Chain.Abi.stake_token_address(), approval)

      html = render_component(&StakeActions.render/1, Map.put(socket.assigns, :myself, nil))
      assert html =~ ~s(phx-hook="StakeFunding")
      assert html =~ ~s(data-onchain-step="approve")

      refute StakeSteps.funding_review(review, %{snapshot | paused: true})
      refute StakeSteps.funding_review(review, %{snapshot | remaining_capacity_raw: "1"})
      refute StakeSteps.funding_review(nil, snapshot)
    end

    test "a different receiver must be acknowledged again" do
      socket = mounted_stake_socket(500)
      other = "0x2222222222222222222222222222222222222222"
      form = %{"action" => "stake", "amount" => "10", "for_other" => "true", "receiver" => other}
      {:noreply, socket} = StakeActions.handle_event("change", form, socket)
      refute StakeSteps.funding_review(socket.assigns.review, socket.assigns.staking)

      acknowledged = Map.merge(form, %{"_target" => ["acknowledged"], "acknowledged" => "true"})
      {:noreply, socket} = StakeActions.handle_event("change", acknowledged, socket)
      funding = StakeSteps.funding_review(socket.assigns.review, socket.assigns.staking)
      assert funding.stake == Review.find(socket.assigns.review, "stake")
      data = RegentChain.Call.encode("stake(uint256,address)", [10 * @one_regent, other])
      assert funding.stake == Review.step("stake", Regents.Chain.Abi.staking_address(), data)

      changed = %{form | "receiver" => @signer}
      {:noreply, socket} = StakeActions.handle_event("change", changed, socket)
      refute StakeSteps.funding_review(socket.assigns.review, socket.assigns.staking)
    end
  end

  describe "StakeActions data-onchain-prepare and stale Approve handling" do
    test "renders data-onchain-prepare on the OnchainSteps root section" do
      socket = mounted_stake_socket(500)
      html = render_component(&StakeActions.render/1, Map.put(socket.assigns, :myself, nil))

      assert html =~ ~s(phx-hook="OnchainSteps")
      assert html =~ "data-onchain-prepare"
      refute html =~ ~s(phx-hook="StakeFunding")
    end

    test "prepare_and_send builds a fresh review for updated form values" do
      socket = mounted_stake_socket(500)

      {:noreply, socket} =
        StakeActions.handle_event(
          "change",
          %{"action" => "stake", "amount" => "100", "for_other" => "false", "receiver" => ""},
          socket
        )

      assert socket.assigns.review.inputs["amount"] == "100"

      {:reply, %{review: fresh_review, send: send_step}, updated} =
        StakeActions.handle_event(
          "prepare_and_send",
          %{
            "form" => %{
              "action" => "stake",
              "amount" => "1000",
              "for_other" => "false",
              "receiver" => ""
            },
            "step" => "stake"
          },
          socket
        )

      assert fresh_review.inputs["amount"] == "1000"
      assert send_step == "approve"
      assert Review.find(fresh_review, "approve") != nil
      assert Review.find(fresh_review, "stake") != nil

      expected_stake =
        StakeSteps.steps(@signer, staking_snapshot(500), %{
          action: "stake",
          amount: "1000",
          for_other: false,
          receiver: "",
          acknowledged: nil
        })
        |> Enum.find(&(&1.step == "stake"))

      assert Review.find(fresh_review, "stake").data == expected_stake.data
      assert updated.assigns.amount == "1000"
    end

    test "stale Approve press after amount drops under allowance sends the current stake step" do
      socket = mounted_stake_socket(500)

      # Initial form requires approval (1000 > 500 allowance)
      {:noreply, socket} =
        StakeActions.handle_event(
          "change",
          %{"action" => "stake", "amount" => "1000", "for_other" => "false", "receiver" => ""},
          socket
        )

      assert Review.find(socket.assigns.review, "approve") != nil

      # User presses Approve while form still needs approval -> sends approve
      {:reply, %{review: approve_review, send: "approve"}, _socket} =
        StakeActions.handle_event(
          "prepare_and_send",
          %{
            "form" => %{
              "action" => "stake",
              "amount" => "1000",
              "for_other" => "false",
              "receiver" => ""
            },
            "step" => "approve"
          },
          socket
        )

      assert Review.find(approve_review, "approve") != nil

      # User drops amount to 100 (<= 500 allowance) and clicks stale Approve before DOM updates
      {:reply, %{review: stake_review, send: send_step}, _socket} =
        StakeActions.handle_event(
          "prepare_and_send",
          %{
            "form" => %{
              "action" => "stake",
              "amount" => "100",
              "for_other" => "false",
              "receiver" => ""
            },
            "step" => "approve"
          },
          socket
        )

      assert send_step == "stake"
      assert stake_review.inputs["amount"] == "100"
      assert Review.find(stake_review, "approve") == nil
      assert Review.find(stake_review, "stake") != nil
    end
  end

  describe "RedeemLive data-onchain-prepare freshness" do
    test "renders data-onchain-prepare and prepare_and_send rebuilds calldata for current form selection" do
      socket = mounted_redeem_socket()
      html = render_component(&RedeemLive.render/1, Map.put(socket.assigns, :myself, nil))

      assert html =~ ~s(phx-hook="OnchainSteps")
      assert html =~ "data-onchain-prepare"
      assert socket.assigns.review.inputs == %{"collection" => "animata_i", "token_id" => "1"}

      {:reply, %{review: fresh_review, send: "redeem"}, updated} =
        RedeemLive.handle_event(
          "prepare_and_send",
          %{
            "form" => %{"collection" => "animata_ii", "token_id" => "42"},
            "step" => "redeem"
          },
          socket
        )

      assert fresh_review.inputs == %{"collection" => "animata_ii", "token_id" => "42"}
      assert updated.assigns.selection == %{collection: "animata_ii", token_id: "42"}

      expected_redeem =
        RedeemSteps.steps(%{collection: "animata_ii", token_id: "42"})
        |> Enum.find(&(&1.step == "redeem"))

      stale_redeem =
        RedeemSteps.steps(%{collection: "animata_i", token_id: "1"})
        |> Enum.find(&(&1.step == "redeem"))

      fresh_step = Review.find(fresh_review, "redeem")
      assert fresh_step.data == expected_redeem.data
      refute fresh_step.data == stale_redeem.data
    end
  end
end
