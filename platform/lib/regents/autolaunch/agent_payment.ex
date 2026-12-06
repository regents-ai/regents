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

  @aliases Map.merge(
             %{token_not_listed: :token_not_found},
             Map.new(
               ~w(unsupported_chain subject_not_found subject_not_on_base)a,
               &{&1, :payment_not_offered}
             )
             |> Map.merge(
               Map.new(
                 ~w(subject_token_unavailable subject_splitter_unavailable subject_treasury_unavailable canonical_receiver_unavailable)a,
                 &{&1, :payment_not_open}
               )
             )
             |> Map.merge(
               Map.new(
                 ~w(splitter_subject_mismatch splitter_usdc_mismatch splitter_regent_mismatch splitter_treasury_mismatch
                    receiver_splitter_mismatch receiver_subject_mismatch receiver_usdc_mismatch receiver_regent_mismatch
                    receiver_treasury_mismatch receiver_not_canonical)a,
                 &{&1, :split_mismatch}
               )
             )
           )
  @assets %{usdc: "usdc", regent: "regent", token: "subject"}

  def enabled?, do: AgentAction.enabled?(:agent_payments)

  def code(reason),
    do:
      AgentAction.map_code(
        reason,
        [:invalid_amount, :amount_above_balance, :nothing_to_sweep],
        @aliases,
        :payment_unavailable
      )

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
        description: AgentAction.signer_desc()

      validate present(:amount), where: [argument_equals(:kind, :pay)]
      validate absent(:amount), where: [argument_equals(:kind, :sweep)]
      run fn input, %{actor: actor} -> payment_steps(input.arguments, actor) end
    end
  end

  defp payment_steps(%{token_id: id, kind: kind, asset: asset} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      with {:ok, tok} <- Token.listed(id),
           :ok <- offered_here(tok.auction),
           {:ok, r} <-
             SubjectWalletActions.review(tok.auction.id, signer, kind, %{
               "asset" => Map.fetch!(@assets, asset),
               "amount" => args[:amount]
             }) do
        sym = asset_symbol(asset, tok)

        %{asset: a, allocation: al} = f = r.facts
        shown = &%{amount: SubjectWalletActions.units(&1, a), symbol: sym}

        {:ok,
         %{
           kind: "#{kind}",
           asset: "#{asset}",
           signer: signer,
           token: %{id: tok.id, address: r.subject},
           chain: r.chain,
           steps: r.steps,
           facts: %{
             amount: %{amount: f.amount, symbol: sym},
             receiver: f.receiver,
             payment_reference: f.payment_reference,
             split: %{
               protocol: shown.(al.skim),
               stakers: shown.(al.stakers),
               treasury: shown.(al.treasury)
             }
           }
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :payment_unavailable, "agent payment")
  end

  defp asset_symbol(:token, tok), do: Token.presentation(tok).symbol
  defp asset_symbol(asset, _), do: String.upcase("#{asset}")

  defp offered_here(%{chain_id: 8453, kind: :agent}),
    do: if(Lab.chain_id() == 8453, do: :ok, else: {:error, :unsupported_chain})

  defp offered_here(_), do: {:error, :unsupported_chain}

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      forbid_unless actor_attribute_equals(:role, :agent)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end
end
