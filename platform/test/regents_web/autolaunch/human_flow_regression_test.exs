defmodule RegentsWeb.Autolaunch.HumanFlowRegressionTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Regents.Account.AccessContext
  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Autolaunch.WalletXray
  alias RegentsWeb.Autolaunch.{ApiError, CreatorConnectionsComponent, OnchainSteps, Prelaunch}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, LaunchTrust, ShareDialog}
  alias RegentsWeb.Endpoint

  test "signed_in_wallet/1 returns nil cleanly for a signed-in human without a linked wallet" do
    ctx = %AccessContext{
      principal: {:human, %{id: 42, wallet_address: nil, wallet_addresses: []}},
      capabilities: MapSet.new()
    }

    assert AutolaunchHelpers.signed_in_wallet(ctx) == nil

    ctx_valid = %AccessContext{
      principal:
        {:human,
         %{
           id: 42,
           wallet_address: "0x1111111111111111111111111111111111111111",
           wallet_addresses: ["0x1111111111111111111111111111111111111111"]
         }},
      capabilities: MapSet.new()
    }

    assert AutolaunchHelpers.signed_in_wallet(ctx_valid) ==
             "0x1111111111111111111111111111111111111111"
  end

  test "CreatorConnectionsComponent connect_ens does not crash when :access_context assign is absent" do
    socket = %Phoenix.LiveView.Socket{
      endpoint: Endpoint,
      assigns: %{
        __changed__: %{},
        current_human_id: 99,
        session_lease: nil,
        resolving: false,
        notice: nil,
        ens_error: nil,
        ens_name: ""
      }
    }

    {:noreply, updated} =
      CreatorConnectionsComponent.handle_event("connect_ens", %{"name" => "alice.eth"}, socket)

    assert updated.assigns.ens_name == "alice.eth"
    assert updated.assigns.notice =~ "ENS refresh started"
  end

  test "OnchainSteps allows direct browser-wallet signing for walletless signed-in humans and renders non-garbled failure copy" do
    active = "0x2222222222222222222222222222222222222222"

    assert OnchainSteps.direct_signer(%{assigns: %{linked: [], active: active}}) == active
    assert OnchainSteps.shown_wallet([], nil, active) == active

    note_no_active = OnchainSteps.failure_note("wallet_unavailable", [], nil, "Base")
    refute note_no_active =~ "signed in with ,"
    assert note_no_active =~ "Connect a wallet"

    mismatch = OnchainSteps.mismatch_note([], active)
    refute mismatch =~ "Switch to ."
    assert mismatch =~ "no linked wallet"
  end

  test "ShareDialog extracts wallet from AccountControl :wallet field" do
    control = %AccountControl{
      kind: :signed_in,
      label: "0x3333…3333",
      profile_path: "/account",
      wallet: "0x3333333333333333333333333333333333333333"
    }

    html =
      render_component(&ShareDialog.share_market/1,
        id: "test-share",
        kind: :covered_calls,
        subject: "NVDA",
        account_control: control
      )

    assert html =~ "My calls"
    assert html =~ "0x3333333333333333333333333333333333333333"
  end

  test "ApiError hints and LaunchTrust supply_rows use canonical /autolaunch prefixed routes" do
    for code <- [
          "not_found",
          "estimate_not_offered",
          "unknown_listing",
          "expiry_not_offered",
          "unknown_series",
          "unknown_product"
        ] do
      payload = ApiError.body(code, "test")
      hint = payload.error.hint

      refute hint =~
               ~r{/api/(?:v1|agent/v1)/(?:auctions|tokens|covered-calls|after-hour-stocks|earn)/}

      assert hint =~ "/api/v1/autolaunch/"
    end

    rows = LaunchTrust.supply_rows(%{token_symbol: "TEST", kind: :agent})
    assert rows.explained_at == "/autolaunch/how-it-works"
  end

  test "Prelaunch allows legitimate read events on MarketPageLive, RegentLive, LaunchesLive, PortfolioLive and gates LaunchBuilderLive" do
    src =
      File.read!(Path.expand("../../../lib/regents_web/autolaunch/prelaunch.ex", __DIR__))

    assert Code.ensure_loaded?(Prelaunch)
    assert src =~ "trade reload_pool refresh_balances retry_snapshot"
    assert src =~ "RegentsWeb.Autolaunch.RegentLive => ~w(reload switch_tab)"
    assert src =~ "RegentsWeb.Autolaunch.LaunchesLive => ~w(filter load-more retry)"
    assert src =~ "refresh switch_tab scan_wallet"
    assert src =~ "socket.view == RegentsWeb.Autolaunch.LaunchBuilderLive"
  end

  test "Autolaunch JS registers autolaunch:fill, phx:autolaunch:focus, and guards prepare_and_send" do
    index_ts =
      File.read!(Path.expand("../../../assets/js/autolaunch/index.ts", __DIR__))

    steps_ts =
      File.read!(Path.expand("../../../assets/js/hooks/onchain_steps.ts", __DIR__))

    assert index_ts =~ ~S[addEventListener("autolaunch:fill"]
    assert index_ts =~ ~S[addEventListener("phx:autolaunch:focus"]
    assert steps_ts =~ ~S[this.el.hasAttribute("data-onchain-prepare")]
    assert Code.ensure_loaded?(WalletXray)
  end
end
