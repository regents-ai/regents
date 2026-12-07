defmodule Regents.Cloak.Guide do
  @moduledoc """
  Embedded Ash resource representing an interactive Regents Cloak guide exposed
  under `/cloak/guides` and `/cloak/guides/:slug`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    authorizers: [Ash.Policy.Authorizer]

  policies do
    policy always() do
      authorize_if always()
    end
  end

  @guides [
    %{
      slug: "privacy-pools-v2-per-tx-tor",
      title: "Running Privacy Pools v2 in Regents Cloak (With Fresh Tor Circuits Per Tx)",
      short_title: "Privacy Pools v2 over Per-Tx Tor",
      subtitle:
        "Install Cloak with zero account required, lock on isolated per-transaction Tor circuits, shield assets into Privacy Pools v2, and verify your privacy setup with an in-app audit.",
      category: "Private Money · Tor",
      reading_minutes: 6,
      badge: "Interactive · Beta",
      published_on: ~D[2026-12-07],
      summary:
        "Step-by-step interactive walkthrough covering Homebrew or DMG installation, global Anon only Tor circuit isolation, creating vs. importing vs. hardware-backing a wallet, funding on Base / Ethereum / Sepolia, pre-warming Groth16 circuits, bulk ASP sync, relayed private withdrawals, and live Privacy Audit verification.",
      interactive_choices: [
        "Homebrew vs. Signed DMG",
        "Global Anon Only vs. Per-Wallet Tor + Multi-RPC Quorum",
        "New Wallet vs. Import 12 Words vs. Viewing Key vs. Ledger / Trezor",
        "Base vs. Ethereum vs. Sepolia + Asset Minimums",
        "LaTeX Cryptographic Proofs"
      ],
      supports_math?: true
    }
  ]

  attributes do
    attribute :slug, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :short_title, :string, allow_nil?: false, public?: true
    attribute :subtitle, :string, allow_nil?: false, public?: true
    attribute :category, :string, allow_nil?: false, public?: true
    attribute :reading_minutes, :integer, allow_nil?: false, public?: true
    attribute :badge, :string, allow_nil?: false, public?: true
    attribute :published_on, :date, allow_nil?: false, public?: true
    attribute :summary, :string, allow_nil?: false, public?: true

    attribute :interactive_choices, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true

    attribute :supports_math?, :boolean, allow_nil?: false, default: false, public?: true
  end

  actions do
    action :list_guides, {:array, :struct} do
      constraints items: [instance_of: __MODULE__]

      run fn _input, _context ->
        {:ok, Enum.map(@guides, &struct!(__MODULE__, &1))}
      end
    end

    action :get_guide, :struct do
      constraints instance_of: __MODULE__

      argument :slug, :string do
        allow_nil? false
      end

      run fn input, _context ->
        case Enum.find(@guides, &(&1.slug == input.arguments.slug)) do
          nil -> {:error, :not_found}
          guide -> {:ok, struct!(__MODULE__, guide)}
        end
      end
    end
  end

  code_interface do
    define :list_guides, action: :list_guides
    define :get_guide, action: :get_guide, args: [:slug]
  end
end
