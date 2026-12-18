defmodule RegentsWeb.Autolaunch.CoveredCallCompletionTest do
  use ExUnit.Case, async: true

  alias Phoenix.LiveView.{AsyncResult, Socket}
  alias RegentChain.Presses
  alias RegentsWeb.Autolaunch.{CoveredCallComponent, CoveredCallsLive}
  alias RegentsWeb.Read

  @signer "0x1111111111111111111111111111111111111111"
  @tx_hash "0x" <> String.duplicate("a", 64)
  @unit 1_000_000_000_000_000_000
  @expiry 1_796_900_000

  defp base_live_socket do
    %Socket{
      assigns: %{
        __changed__: %{},
        market: %{symbol: "ACME", decimals: 18},
        chain_id: 8453,
        book: AsyncResult.loading(),
        quote: %Read{},
        tab: :sell,
        selected: nil,
        bid: nil,
        linked: nil,
        done: nil,
        due: nil,
        fields: %{
          sell: %{
            "amount" => "2",
            "expiry" => nil,
            "strike" => "1",
            "custom" => "",
            "premium" => nil
          },
          bid: %{
            "amount" => "3",
            "expiry" => nil,
            "strike" => "1",
            "custom" => "",
            "premium" => nil
          }
        },
        balance: nil,
        exercise_by: nil,
        buy: "5",
        sale: "4",
        line: nil
      }
    }
  end

  defp confirm_component_action(kind, step_name, facts) do
    review = %{
      id: "rev-#{kind}",
      signer: @signer,
      chain: %{chain_id: 8453, name: "Base"},
      steps: [%{step: step_name, to: @signer, data: "0x", value: "0x0"}]
    }

    presses = Presses.remember(Presses.new(), review)

    {:ok, _entry, presses} =
      Presses.sent(presses, %{
        "review_id" => review.id,
        "step" => step_name,
        "transaction_hash" => @tx_hash
      })

    socket = %Socket{
      assigns: %{
        __changed__: %{},
        id: "cc-#{kind}",
        kind: kind,
        symbol: "ACME",
        unit: @unit,
        listing: %{id: 7, seller: @signer, filled: @unit, expiry: @expiry},
        bid: %{id: 9, bidder: @signer},
        holding: @unit,
        order: nil,
        inputs: %{"amount" => "1"},
        typed: true,
        current_human_id: 1,
        linked: nil,
        signed_in: nil,
        active: nil,
        signer: nil,
        mismatch: nil,
        notice: nil,
        prepared: nil,
        reviewed: %{facts: facts, approved: true},
        review: review,
        presses: presses,
        press_note: nil,
        approved: [],
        approves: nil,
        landed: MapSet.new(),
        openings: 1,
        reviews: %{},
        wallet: nil,
        scope: nil,
        revision: 0,
        quote: nil,
        refusal: nil,
        balance_reads: 0,
        balance_for: {nil, 0}
      }
    }

    {:noreply, _updated} =
      CoveredCallComponent.handle_async(
        {:onchain_step, @tx_hash},
        {:ok, {:ok, :confirmed}},
        socket
      )

    assert_received {:covered_calls_changed, "ACME", %{wallet: @signer}}
    assert_received {:covered_call_done, done}
    done
  end

  describe "on-chain completion handoff between CoveredCallComponent and CoveredCallsLive" do
    test "emits done.kind and updates CoveredCallsLive without crashing for list, bid, fill, sell_to_bid, and exercise" do
      cases = [
        {:list, "list", %{amount: @unit, strike_per_token: 1_500_000, expiry: @expiry},
         fn s ->
           assert s.assigns.fields.sell["amount"] == ""
           assert s.assigns.done.kind == :list
           assert s.assigns.done.title == "Listed"
         end},
        {:bid, "bid", %{amount: @unit, strike_per_token: 1_500_000, expiry: @expiry},
         fn s ->
           assert s.assigns.fields.bid["amount"] == ""
           assert s.assigns.done.kind == :bid
           assert s.assigns.done.title == "Bid placed"
         end},
        {:fill, "fill", %{amount: @unit, premium: 250_000},
         fn s ->
           assert s.assigns.buy == nil
           assert s.assigns.done.kind == :fill
           assert s.assigns.done.title == "Bought"
         end},
        {:sell_to_bid, "sell_to_bid", %{amount: @unit, receive: 240_000},
         fn s ->
           assert s.assigns.sale == ""
           assert s.assigns.done.kind == :sell_to_bid
           assert s.assigns.done.title == "Sold"
         end},
        {:exercise, "exercise", %{amount: @unit, strike: 1_500_000},
         fn s ->
           assert s.assigns.fields.sell["amount"] == "2"
           assert s.assigns.buy == "5"
           assert s.assigns.sale == "4"
           assert s.assigns.done.kind == :exercise
           assert s.assigns.done.title == "Exercised"
         end}
      ]

      for {kind, step_name, facts, check} <- cases do
        done = confirm_component_action(kind, step_name, facts)
        assert done.kind == kind
        assert is_list(done.lines) and done.lines != []

        {:noreply, updated_live} =
          CoveredCallsLive.handle_info({:covered_call_done, done}, base_live_socket())

        check.(updated_live)
      end
    end

    test "CoveredCallsLive tolerates a done payload missing :kind defensively" do
      {:noreply, updated_live} =
        CoveredCallsLive.handle_info(
          {:covered_call_done, %{title: "Done", lines: ["Confirmed"]}},
          base_live_socket()
        )

      assert updated_live.assigns.done == %{title: "Done", lines: ["Confirmed"]}
    end
  end
end
