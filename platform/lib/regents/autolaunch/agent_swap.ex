defmodule Regents.Autolaunch.AgentSwap.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown
  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentSwap do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{AgentAction, Lab, SwapActions, Token}
  alias Regents.Autolaunch.AgentSwap.Refused

  @passthrough ~w(protection_out_of_range swap_not_open amount_above_balance quote_unavailable)a
  @aliases %{
    token_not_listed: :token_not_found,
    unsupported_chain: :swap_not_offered,
    amount_required: :invalid_amount,
    invalid_decimal: :invalid_amount,
    amount_not_representable: :invalid_amount,
    amount_too_large: :invalid_amount,
    invalid_chain_response: :chain_unavailable
  }
  @typed [allow_empty?: true, trim?: false, max_length: 128]

  def enabled?, do: AgentAction.enabled?(:agent_swaps)
  def code(reason), do: AgentAction.map_code(reason, @passthrough, @aliases, :swap_unavailable)

  actions do
    action :prepare, :map do
      description "One buy or sell of a token the site lists, for a wallet of the paired agent's person."

      argument :token_id, :uuid,
        allow_nil?: false,
        description: "The token's id exactly as autolaunch_tokens lists it."

      argument :direction, :atom,
        allow_nil?: false,
        constraints: [one_of: [:buy, :sell]],
        description:
          "buy to spend the pool's currency on the token, or sell to spend the token for the pool's currency."

      argument :amount, :string,
        allow_nil?: false,
        constraints: @typed,
        description:
          "How much this wallet spends, as a decimal: of the pool's currency for buy, of the token for sell."

      argument :protection, :string,
        constraints: @typed,
        description:
          "Price protection in percent, a number from 1 to 10: how far below today's quote the trade may settle. Omit it for 6."

      argument :signer, :string,
        constraints: [max_length: 128],
        description: AgentAction.signer_desc()

      run fn input, %{actor: actor} -> swap_steps(input.arguments, actor) end
    end
  end

  defp swap_steps(%{token_id: id, direction: dir, amount: amount} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      with {:ok, tok} <- Token.listed(id),
           :ok <- base_chain(tok.auction),
           {:ok, r} <-
             SwapActions.review(
               %{
                 launch: %{chain: :base, auction: tok.auction},
                 direction: dir,
                 amount: amount,
                 protection: args[:protection] || SwapActions.default_protection()
               },
               signer
             ),
           :ok <- same_chain(r, tok.auction) do
        f = r.facts

        {:ok,
         %{
           direction: "#{dir}",
           signer: signer,
           token: %{id: tok.id, address: r.context.token},
           chain: r.chain,
           block: r.block,
           expires_at: DateTime.from_unix!(r.expires_at),
           steps: r.steps,
           facts: %{
             pay: %{amount: f.pay, symbol: f.sell_symbol},
             receive: %{amount: f.receive, symbol: f.buy_symbol},
             minimum: %{amount: f.minimum, symbol: f.buy_symbol},
             protection: f.protection,
             fees: f.fees
           }
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :swap_unavailable, "agent swap")
  end

  defp base_chain(%{chain_id: 8453}),
    do: if(Lab.chain_id() == 8453, do: :ok, else: {:error, :unsupported_chain})

  defp base_chain(_), do: {:error, :unsupported_chain}
  defp same_chain(%{chain: %{chain_id: cid}}, %{chain_id: cid}), do: :ok
  defp same_chain(_, _), do: {:error, :review_network_mismatch}

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      forbid_unless actor_attribute_equals(:role, :agent)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end
end
