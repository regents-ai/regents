defmodule RegentsWeb.Techtree.ValimAshLiveviewRefactorTest do
  use ExUnit.Case, async: true

  alias Phoenix.LiveView.Socket
  alias Regents.Account.Actors.{Agent, Human, System}
  alias Regents.Techtree.Factory.{Order, SkillsPromo}
  alias Regents.Techtree.Network.{ContributorAddress, PublicationEntry, PublicationEvent}
  alias Regents.Techtree.Watchdog.{Host, Route}
  alias RegentsWeb.Techtree.WatchdogLive

  describe "Techtree Ash System policies & zero authorize?: false" do
    test "ContributorAddress strictly forbids nil, Human, and Agent reads and authorizes System" do
      human = %Human{human_account_id: 42, wallet_addresses: []}

      agent = %Agent{
        role: :agent,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        human_account_id: 42,
        privy_user_id: "did:privy:test",
        wallet_address: "0x1111111111111111111111111111111111111111"
      }

      refute Ash.can?({ContributorAddress, :read}, nil)

      refute Ash.can?(
               {ContributorAddress, :for_address, %{contributor_address_unverified: "0x0"}},
               human
             )

      refute Ash.can?(
               {ContributorAddress, :for_address, %{contributor_address_unverified: "0x0"}},
               agent
             )

      assert Ash.can?(
               {ContributorAddress, :for_address, %{contributor_address_unverified: "0x0"}},
               %System{}
             )
    end

    test "PublicationEntry and PublicationEvent allow public reads and restrict writes to System" do
      human = %Human{human_account_id: 42, wallet_addresses: []}

      assert Ash.can?({PublicationEntry, :read}, nil)
      assert Ash.can?({PublicationEvent, :read}, nil)

      refute Ash.can?({PublicationEntry, :record}, nil)
      refute Ash.can?({PublicationEntry, :record}, human)
      assert Ash.can?({PublicationEntry, :record}, %System{})

      refute Ash.can?(
               {PublicationEvent, :record, %{publication_entry_id: Ecto.UUID.generate()}},
               human
             )

      assert Ash.can?(
               {PublicationEvent, :record, %{publication_entry_id: Ecto.UUID.generate()}},
               %System{}
             )
    end

    test "Watchdog Host and Route System-scoped read actions authorize System" do
      assert Ash.can?({Host, :for_account, %{human_account_id: 7}}, %System{})
      assert Ash.can?({Host, :for_share}, %System{})
      assert Ash.can?({Route, :for_account, %{human_account_id: 7}}, %System{})
      refute Ash.can?({Host, :for_account, %{human_account_id: 7}}, nil)
      refute Ash.can?({Route, :for_account, %{human_account_id: 7}}, nil)
    end
  end

  describe "Order atomic update actions" do
    test "send_pilot_invoice and quote_skills_promo require atomic execution" do
      assert Ash.Resource.Info.action(Order, :send_pilot_invoice).require_atomic? == true
      assert Ash.Resource.Info.action(Order, :quote_skills_promo).require_atomic? == true
    end

    test "SkillsPromo.Quote.atomic/3 validates Stripe Payment Links and computes atomic attributes" do
      valid =
        Order
        |> struct(offer: Order.skills_promo_offer())
        |> Ash.Changeset.for_update(
          :quote_skills_promo,
          %{stripe_payment_link: "https://buy.stripe.com/test_abc123", amount_cents: 4500},
          authorize?: false
        )

      assert {:atomic,
              %{
                stripe_payment_link: "https://buy.stripe.com/test_abc123",
                accepted_max_cents: 4500,
                diagnostic_fee_cents: 2000
              }} = SkillsPromo.Quote.atomic(valid, [], %{})

      invalid =
        Order
        |> struct(offer: Order.skills_promo_offer())
        |> Ash.Changeset.for_update(
          :quote_skills_promo,
          %{stripe_payment_link: "https://evil.example/link", amount_cents: 4500},
          authorize?: false
        )

      assert {:error, %Ash.Error.Changes.InvalidAttribute{field: :stripe_payment_link}} =
               SkillsPromo.Quote.atomic(invalid, [], %{})
    end
  end

  describe "WatchdogLive disconnected mount PubSub guard" do
    test "dead mount does not subscribe to Phoenix.PubSub even when signed-in session assigns exist" do
      socket = %Socket{
        private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}},
        assigns: %{
          __changed__: %{},
          access_context: nil,
          signed_out_reason: nil
        }
      }

      assert {:ok, mounted} = WatchdogLive.mount(%{}, %{}, socket)
      assert mounted.assigns.subscribed_topic == nil
      assert mounted.assigns.routes_read.state == :idle
    end
  end
end
