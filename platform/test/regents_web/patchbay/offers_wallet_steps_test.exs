defmodule RegentsWeb.Patchbay.OffersWalletStepsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias RegentsWeb.Patchbay.OffersLive.{Buy, Claim}
  alias RegentsWeb.Patchbay.OnchainSteps

  @wallet "0x1111111111111111111111111111111111111111"
  @other_wallet "0x2222222222222222222222222222222222222222"

  defp buy_socket(overrides \\ %{}) do
    campaign = %{
      id: "camp-1",
      title: "Launch campaign",
      advertiser: @wallet
    }

    assigns =
      Map.merge(
        %{
          __changed__: %{},
          id: "offers-buy",
          myself: %Phoenix.LiveComponent.CID{cid: 1},
          profile: %{id: "prof-1"},
          lease: nil,
          placement: %{placement_id: "board-top"},
          slot: %{slot: 0, lease: nil, minimum_usdc: 25_000_000},
          campaigns: [campaign],
          campaign: campaign,
          amount: "25",
          refusal: nil,
          figures: nil,
          figures_read: :read,
          presses: RegentChain.Presses.new(),
          press_note: nil
        },
        overrides
      )

    %Phoenix.LiveView.Socket{assigns: assigns}
  end

  defp claim_socket(overrides \\ %{}) do
    assigns =
      Map.merge(
        %{
          __changed__: %{},
          id: "offers-claim-1",
          myself: %Phoenix.LiveComponent.CID{cid: 2},
          profile: %{id: "prof-1"},
          lease: nil,
          wallet: @wallet,
          claimable: 10_000_000,
          read: :read,
          presses: RegentChain.Presses.new(),
          press_note: nil
        },
        overrides
      )

    %Phoenix.LiveView.Socket{assigns: assigns}
  end

  test "Buy and Claim roots carry data-onchain-prepare so presses request wallet steps" do
    buy_html = Buy.render(buy_socket().assigns) |> rendered_to_string()
    assert buy_html =~ ~s(phx-hook="OnchainSteps")
    assert buy_html =~ "data-onchain-prepare"

    claim_html = Claim.render(claim_socket().assigns) |> rendered_to_string()
    assert claim_html =~ ~s(phx-hook="OnchainSteps")
    assert claim_html =~ "data-onchain-prepare"
  end

  test "Buy step_failed without form preserves campaign and amount and renders safely" do
    socket = buy_socket()

    {:noreply, updated} =
      Buy.handle_event(
        "step_failed",
        %{"step" => "buy", "reason" => "wallet_declined"},
        socket
      )

    assert updated.assigns.campaign.id == "camp-1"
    assert updated.assigns.amount == "25"
    assert updated.assigns.press_note == ["Your wallet declined this. Nothing was sent."]

    html = Buy.render(updated.assigns) |> rendered_to_string()
    assert html =~ "Your wallet declined this. Nothing was sent."
    assert html =~ ~s(data-onchain-step="buy")
  end

  test "Buy step_failed for wallet_unavailable or step_unknown renders paying address without crashing" do
    socket = buy_socket()

    {:noreply, updated} =
      Buy.handle_event(
        "step_failed",
        %{"step" => "buy", "reason" => "step_unknown"},
        socket
      )

    assert updated.assigns.campaign.id == "camp-1"
    assert updated.assigns.amount == "25"

    html = Buy.render(updated.assigns) |> rendered_to_string()
    assert html =~ "Open it in your wallet app, then press again."
  end

  test "Patchbay OnchainSteps failure_note handles nil signer defensively" do
    parts = OnchainSteps.failure_note("step_unknown", nil, "Base")
    assert Enum.all?(parts, &is_binary/1)

    html =
      rendered_to_string(OnchainSteps.note(%{id: "note-nil", parts: parts, __changed__: %{}}))

    assert html =~ "Open the paying wallet in your wallet app"
  end

  test "Buy prepare_and_send returns blocked reply without clearing choices when admission or input blocks" do
    socket = buy_socket()

    {:reply, reply, updated} =
      Buy.handle_event(
        "prepare_and_send",
        %{
          "step" => "approve",
          "address" => @other_wallet,
          "form" => %{"campaign" => "camp-1", "amount" => "25"}
        },
        socket
      )

    assert reply == %{reason: "blocked"}
    assert updated.assigns.campaign.id == "camp-1"
    assert updated.assigns.amount == "25"
    assert is_list(updated.assigns.refusal) or is_list(updated.assigns.press_note)

    {:reply, empty_reply, empty_updated} =
      Buy.handle_event(
        "prepare_and_send",
        %{
          "step" => "approve",
          "address" => @wallet,
          "form" => %{"campaign" => "camp-1", "amount" => ""}
        },
        socket
      )

    assert empty_reply == %{reason: "blocked"}
    assert empty_updated.assigns.campaign.id == "camp-1"
    assert empty_updated.assigns.press_note == ["Enter an amount in USDC, then press again."]
  end

  test "Claim prepare_and_send returns blocked reply on wallet mismatch" do
    socket = claim_socket()

    {:reply, reply, updated} =
      Claim.handle_event(
        "prepare_and_send",
        %{"step" => "claim", "address" => @other_wallet},
        socket
      )

    assert reply == %{reason: "blocked"}
    assert is_list(updated.assigns.press_note)
  end
end
