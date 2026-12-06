defmodule Regents.Autolaunch.AgentStake.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentStake do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{AgentAction, Token}
  alias Regents.Autolaunch.AgentStake.Refused
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.StakeActions

  @codes %{
    authentication_required: :authentication_required,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    token_not_listed: :token_not_found,
    amount_required: :invalid_amount,
    invalid_decimal: :invalid_amount,
    amount_not_representable: :invalid_amount,
    amount_too_large: :invalid_amount,
    amount_above_stake: :amount_above_stake,
    nothing_to_stake: :nothing_to_stake,
    chain_unavailable: :chain_unavailable
  }

  def enabled?, do: AgentAction.enabled?(:agent_staking)
  def code(reason), do: Map.get(@codes, reason, :stake_unavailable)

  actions do
    action :prepare, :map do
      description "One staking action's wallet steps on a token the site lists, stake, unstake or claim, for a wallet of the paired agent's person."

      argument :token_id, :uuid,
        allow_nil?: false,
        description: "The token's id exactly as autolaunch_tokens lists it."

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: [:stake, :unstake, :claim]],
        description:
          "stake to stake this wallet's whole balance of the token, unstake to unstake the amount named, or claim to claim everything this wallet has waiting."

      argument :amount, :string,
        constraints: [allow_empty?: true, trim?: false],
        description:
          "For unstake only, and needed there: how much of the token to unstake, as a decimal with at most 18 decimal places. Leave it out for stake and claim."

      argument :signer, :string,
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      validate present(:amount), where: [argument_equals(:kind, :unstake)]
      validate absent(:amount), where: [argument_in(:kind, [:stake, :claim])]
      run fn input, %{actor: actor} -> __MODULE__.stake_steps(input.arguments, actor) end
    end
  end

  def stake_steps(%{token_id: id, kind: kind} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _account, signer ->
      with {:ok, token} <- Token.listed(id),
           {:ok, %{position: pos, context: ctx} = r} <-
             StakeActions.review(
               %{
                 kind: kind,
                 launch: %{chain: chain_name(token.auction), auction: token.auction},
                 amount: args[:amount]
               },
               signer
             ) do
        {:ok,
         %{
           kind: Atom.to_string(kind),
           signer: signer,
           token: %{id: token.id, address: ctx.token},
           chain: r.chain,
           block: r.block,
           steps: r.steps,
           facts: %{
             balance: %{amount: pos.balance.shown, symbol: ctx.token_symbol},
             staked: %{amount: pos.staked.shown, symbol: ctx.token_symbol},
             claimable: [
               %{amount: pos.claimable.dollar.shown, symbol: ctx.dollar_symbol},
               %{amount: pos.claimable.token.shown, symbol: ctx.token_symbol},
               %{amount: pos.claimable.stock.shown, symbol: ctx.currency_symbol}
             ]
           }
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :stake_unavailable, "agent stake")
  end

  defp chain_name(%{chain_id: cid}), do: if(RobinhoodLab.chain?(cid), do: :robinhood, else: :base)

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always() do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
