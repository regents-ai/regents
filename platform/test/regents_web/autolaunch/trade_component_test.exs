defmodule RegentsWeb.Autolaunch.TradeComponentTest do
  use ExUnit.Case, async: false

  alias Phoenix.LiveView.Socket
  alias RegentChain.Presses
  alias RegentsWeb.Autolaunch.TradeComponent

  setup do
    previous = Application.fetch_env(:regents, :prelaunch_read_only)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:regents, :prelaunch_read_only, value)
        :error -> Application.delete_env(:regents, :prelaunch_read_only)
      end
    end)

    :ok
  end

  defp base_socket do
    %Socket{
      assigns: %{__changed__: %{}, myself: %Phoenix.LiveComponent.CID{cid: 1}},
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}, live_temp: %{}}
    }
  end

  defp sample_assigns(overrides \\ %{}) do
    Map.merge(
      %{
        id: "trade-wallet-panel",
        chain: :base,
        sell: "USDC",
        buy: "NVDAc",
        amount: "10",
        slippage_bps: 50,
        quote_ready?: true,
        session_lease: nil,
        current_human_id: 1
      },
      overrides
    )
  end

  test "refresh_funds from OnchainSteps is handled without crashing" do
    {:ok, socket} = TradeComponent.mount(base_socket())
    {:ok, socket} = TradeComponent.update(sample_assigns(), socket)

    assert {:noreply, ^socket} =
             TradeComponent.handle_event("refresh_funds", %{"address" => nil}, socket)
  end

  test "single-player Base Trade stays open during prelaunch_read_only and supports direct connected wallets" do
    Application.put_env(:regents, :prelaunch_read_only, true)
    wallet = "0x1111111111111111111111111111111111111111"

    {:ok, socket} = TradeComponent.mount(base_socket())
    {:ok, socket} = TradeComponent.update(sample_assigns(%{current_human_id: nil}), socket)
    socket = Phoenix.Component.assign(socket, linked: nil, active: wallet)

    html =
      socket.assigns
      |> TradeComponent.render()
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    refute html =~ "Swapping opens soon"
    assert html =~ "Review swap steps"
  end

  test "changing amount, slippage, or active wallet closes an open review and clears stale notices" do
    Application.put_env(:regents, :prelaunch_read_only, false)
    w1 = "0x1111111111111111111111111111111111111111"
    w2 = "0x3333333333333333333333333333333333333333"

    {:ok, socket} = TradeComponent.mount(base_socket())
    {:ok, socket} = TradeComponent.update(sample_assigns(), socket)

    review = %{
      id: "rev-1",
      signer: w1,
      chain: %{name: "Base", chain_id: 8453},
      steps: [%{step: "token_approval"}, %{step: "swap"}]
    }

    open_socket =
      Phoenix.Component.assign(socket,
        linked: [w1, w2],
        active: w1,
        review: review,
        reviewed: %{quote: %{sell: %{symbol: "USDC"}, buy: %{symbol: "NVDAc"}}},
        notice: "Not enough USDC"
      )

    {:ok, after_amt} = TradeComponent.update(sample_assigns(%{amount: "1000"}), open_socket)
    assert is_nil(after_amt.assigns.review)
    assert is_nil(after_amt.assigns.notice)

    {:ok, after_slip} = TradeComponent.update(sample_assigns(%{slippage_bps: 300}), open_socket)
    assert is_nil(after_slip.assigns.review)
    assert is_nil(after_slip.assigns.notice)

    {:ok, after_unready} = TradeComponent.update(sample_assigns(%{quote_ready?: false}), open_socket)
    assert is_nil(after_unready.assigns.review)

    {:noreply, after_wallet} =
      TradeComponent.handle_event("onchain_active_wallet", %{"address" => w2}, open_socket)

    assert is_nil(after_wallet.assigns.review)
  end

  for {step, failed} <- [
        {"usdg_approval", "The USDG approval reverted."},
        {"swap_hop_2", "The second swap reverted."}
      ] do
    test "a reverted #{step} after the stock sale requires a fresh USDG quote" do
      hash = "0x" <> String.duplicate("1", 64)

      steps =
        Enum.map(~w(token_approval swap_hop_1 usdg_approval swap_hop_2), fn step ->
          %{step: step, kind: "transaction"}
        end)

      review = %{id: "stock-rotation", steps: steps}
      presses = Presses.remember(Presses.new(), review)

      {:ok, _, presses} =
        Presses.sent(presses, %{
          "review_id" => review.id,
          "step" => unquote(step),
          "transaction_hash" => hash
        })

      socket =
        Phoenix.Component.assign(%Socket{},
          id: "trade-wallet-panel",
          review: review,
          reviewed: %{quote: %{buy: %{symbol: "TSLA"}}},
          landed: MapSet.new(["token_approval", "swap_hop_1"]),
          openings: 1,
          presses: presses
        )

      assert {:noreply, recovered} =
               TradeComponent.handle_async({:onchain_step, hash}, {:ok, {:ok, :reverted}}, socket)

      assert is_nil(recovered.assigns.review)
      assert is_nil(recovered.assigns.reviewed)
      assert recovered.assigns.notice =~ "The first swap settled into USDG."
      assert recovered.assigns.notice =~ unquote(failed)
      assert recovered.assigns.notice =~ "fresh USDG → TSLA quote"
      assert [%{outcome: :reverted}] = Presses.shown(recovered.assigns.presses)
      assert {:noreply, ^recovered} = TradeComponent.handle_event("close_review", %{}, recovered)
      assert {:noreply, ^recovered} = TradeComponent.handle_event("review", %{}, recovered)
    end
  end
end
