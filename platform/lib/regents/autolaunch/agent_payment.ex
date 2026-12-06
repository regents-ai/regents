defmodule Regents.Autolaunch.AgentPayment.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentPayment do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{AgentAction, Lab, SubjectWalletActions, Token}
  alias Regents.Autolaunch.AgentPayment.Refused

  @codes %{
    authentication_required: :authentication_required,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    token_not_listed: :token_not_found,
    invalid_amount: :invalid_amount,
    unsupported_chain: :payment_not_offered,
    subject_not_found: :payment_not_offered,
    subject_not_on_base: :payment_not_offered,
    subject_token_unavailable: :payment_not_open,
    subject_splitter_unavailable: :payment_not_open,
    subject_treasury_unavailable: :payment_not_open,
    canonical_receiver_unavailable: :payment_not_open,
    splitter_subject_mismatch: :split_mismatch,
    splitter_usdc_mismatch: :split_mismatch,
    splitter_regent_mismatch: :split_mismatch,
    splitter_treasury_mismatch: :split_mismatch,
    receiver_splitter_mismatch: :split_mismatch,
    receiver_subject_mismatch: :split_mismatch,
    receiver_usdc_mismatch: :split_mismatch,
    receiver_regent_mismatch: :split_mismatch,
    receiver_treasury_mismatch: :split_mismatch,
    receiver_not_canonical: :split_mismatch,
    amount_above_balance: :amount_above_balance,
    nothing_to_sweep: :nothing_to_sweep,
    chain_unavailable: :chain_unavailable
  }

  @assets %{usdc: "usdc", regent: "regent", token: "subject"}

  def enabled?, do: AgentAction.enabled?(:agent_payments)
  def code(reason), do: Map.get(@codes, reason, :payment_unavailable)

  actions do
    action :prepare, :map do
      description "One payment into, or sweep into, a listed token's revenue split, for a wallet of the paired agent's person."

      argument :token_id, :uuid,
        allow_nil?: false,
        description: "The token's id exactly as autolaunch_tokens lists it."

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: [:pay, :sweep]],
        description:
          "pay to pay the amount named into the token's revenue split, or sweep to route everything of the asset already waiting at its payment address into the split."

      argument :asset, :atom,
        allow_nil?: false,
        constraints: [one_of: [:usdc, :regent, :token]],
        description: "usdc for USDC, regent for REGENT, or token for the token itself."

      argument :amount, :string,
        constraints: [allow_empty?: true, trim?: false, max_length: 128],
        description:
          "For pay only, and needed there: how much of the asset to pay, as a decimal with no more decimal places than the asset has. Leave it out for sweep."

      argument :signer, :string,
        constraints: [max_length: 128],
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      validate present(:amount), where: [argument_equals(:kind, :pay)]
      validate absent(:amount), where: [argument_equals(:kind, :sweep)]
      run fn input, %{actor: actor} -> payment_steps(input.arguments, actor) end
    end
  end

  defp payment_steps(%{token_id: id, kind: kind, asset: asset} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _account, signer ->
      with {:ok, token} <- Token.listed(id),
           :ok <- offered_here(token.auction),
           {:ok, reviewed} <-
             SubjectWalletActions.review(token.auction.id, signer, kind, %{
               "asset" => Map.fetch!(@assets, asset),
               "amount" => args[:amount]
             }) do
        sym = asset_symbol(asset, token)
        %{asset: a, allocation: alloc} = f = reviewed.facts
        shown = &%{amount: SubjectWalletActions.units(&1, a), symbol: sym}

        {:ok,
         %{
           kind: Atom.to_string(kind),
           asset: Atom.to_string(asset),
           signer: signer,
           token: %{id: token.id, address: reviewed.subject},
           chain: reviewed.chain,
           steps: reviewed.steps,
           facts: %{
             amount: %{amount: f.amount, symbol: sym},
             receiver: f.receiver,
             payment_reference: f.payment_reference,
             split: %{
               protocol: shown.(alloc.skim),
               stakers: shown.(alloc.stakers),
               treasury: shown.(alloc.treasury)
             }
           }
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :payment_unavailable, "agent payment")
  end

  defp asset_symbol(:token, token), do: Token.presentation(token).symbol
  defp asset_symbol(:usdc, _), do: "USDC"
  defp asset_symbol(:regent, _), do: "REGENT"

  defp offered_here(%{chain_id: 8453, kind: :agent}),
    do: if(Lab.chain_id() == 8453, do: :ok, else: {:error, :unsupported_chain})

  defp offered_here(_), do: {:error, :unsupported_chain}

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      forbid_unless actor_attribute_equals(:role, :agent)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy always() do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
